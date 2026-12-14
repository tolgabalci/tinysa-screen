import AVFoundation
import AppKit
import TinySAKit

/// The peaks' sounds (Settings › Peaks › Peak sounds, Volume, Peak enter sound and Peak leave sound): every label that
/// comes on the live picture plays the enter sound and every one that goes the leave sound, never in Replay or a
/// recording, when and how decided by `PeakSoundQueue`, at the chosen volume (`PeakSoundVolume`) under the Mac's own.
///
/// The sounds are the ones `Resources/Sounds/sounds.json` lists (`PeakSoundList`): the Mac's own, read from its sound
/// files by name, and the app's own beside it, a sound with versions playing one of them each time.
/// `scripts/build-app.sh` copies the folder into the app. They play through an audio engine of their own, each voice
/// with its own playback rate, for the pitch's nudge: NSSound can't change a sound's rate.
@MainActor
final class PeakSounds {
  static let shared = PeakSounds()

  /// The app's Resources/Sounds: the app's own, or in a debug build run bare the repository's.
  static var folder: URL? {
    if let own = Bundle.main.resourceURL?.appendingPathComponent("Sounds"),
      FileManager.default.fileExists(atPath: own.appendingPathComponent("sounds.json").path)
    {
      return own
    }
    #if DEBUG
      return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Sounds")
    #else
      return nil
    #endif
  }

  /// Every sound offered, read once.
  static let list: PeakSoundList = {
    guard let folder, let list = try? PeakSoundList(contentsOf: folder.appendingPathComponent("sounds.json")) else {
      return PeakSoundList(sounds: [])
    }
    return list
  }()

  /// The files of a sound's versions (one for most), empty for none or a name the list doesn't have.
  static func files(of name: String) -> [URL] {
    guard let found = list.sound(named: name) else { return [] }
    if let system = found.system { return [URL(fileURLWithPath: "/System/Library/Sounds/\(system).aiff")] }
    guard let folder else { return [] }
    return (found.versions ?? found.file.map { [$0] } ?? []).map { folder.appendingPathComponent($0) }
  }

  /// One format for every sound, so any plays on any voice.
  private static let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
  private static var buffers: [URL: AVAudioPCMBuffer] = [:]

  /// A sound file's samples in `format`, read once.
  static func buffer(_ url: URL) -> AVAudioPCMBuffer? {
    if let had = buffers[url] { return had }
    guard let file = try? AVAudioFile(forReading: url),
      let read = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
      (try? file.read(into: read)) != nil,
      let converter = AVAudioConverter(from: read.format, to: format)
    else { return nil }
    let frames = AVAudioFrameCount((Double(read.frameLength) * format.sampleRate / read.format.sampleRate).rounded(.up))
    guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames + 1024) else { return nil }
    var given = false
    var problem: NSError?
    converter.convert(to: out, error: &problem) { _, status in
      if given {
        status.pointee = .endOfStream
        return nil
      }
      given = true
      status.pointee = .haveData
      return read
    }
    guard problem == nil, out.frameLength > 0 else { return nil }
    buffers[url] = out
    return out
  }

  /// A sound as the queue takes it: its name, whether it's sonar, and how long each version lasts.
  static func queued(_ name: String) -> PeakSoundQueue.Sound? {
    let durations = files(of: name).compactMap { buffer($0).map { Double($0.frameLength) / format.sampleRate } }
    guard !durations.isEmpty else { return nil }
    return PeakSoundQueue.Sound(name: name, sonar: list.sound(named: name)?.sonar, durations: durations)
  }

  private var queue = PeakSoundQueue()
  /// When the next sound waiting is due.
  private var nextCheck: Timer?
  /// When labels away will be gone, to sound their leave with no new picture.
  private var leaveCheck: Timer?
  /// Plays a start (tests note it instead, and play nothing).
  var play: ((PeakSoundQueue.Start) -> Void)?

  /// A live picture's labels: how many came (`entered`) and how many went for good (`gone`), each one's sound queued,
  /// the enters first. Nothing with Peak sounds off.
  func picture(entered: Int, gone: Int) {
    guard Preferences.peakSounds else {
      queue.clear()
      return
    }
    var sounds: [PeakSoundQueue.Sound] = []
    if entered > 0, let enter = Self.queued(Preferences.peakEnterSound) {
      sounds += Array(repeating: enter, count: entered)
    }
    if gone > 0, let leave = Self.queued(Preferences.peakLeaveSound) { sounds += Array(repeating: leave, count: gone) }
    guard !sounds.isEmpty else { return }
    queue.add(sounds)
    playDue()
  }

  /// Starts what's due, and asks again when the next is.
  private func playDue() {
    nextCheck?.invalidate()
    nextCheck = nil
    let now = ProcessInfo.processInfo.systemUptime
    if let start = queue.start(now: now) {
      if let play { play(start) } else { output(start) }
    }
    guard let due = queue.nextStart else { return }
    nextCheck = Timer.scheduledTimer(withTimeInterval: max(0.01, due - now), repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.playDue() }
    }
  }

  /// A live picture of `view`'s: sounds for what came and went on it (`changes`), then a leave sounded for labels
  /// away once they're gone, if no new picture tells it first (`ScreenView.nextLabelGone`).
  func live(_ changes: PeakOverlay.LabelChanges, in view: ScreenView) {
    picture(entered: changes.entered, gone: changes.gone)
    watch(view)
  }

  /// No live picture sounds (a replay plays): no leave to come, none waiting.
  func stopWatching() {
    leaveCheck?.invalidate()
    leaveCheck = nil
    queue.clear()
  }

  private func watch(_ view: ScreenView) {
    leaveCheck?.invalidate()
    leaveCheck = nil
    guard let time = view.nextLabelGone else { return }
    leaveCheck = Timer.scheduledTimer(withTimeInterval: max(0.05, time.timeIntervalSinceNow), repeats: false) {
      [weak self, weak view] _ in
      MainActor.assumeIsolated {
        guard let self, let view else { return }
        self.picture(entered: 0, gone: view.labelsGone())
        self.watch(view)
      }
    }
  }

  // MARK: The audio

  private let engine = AVAudioEngine()
  /// The queue's voices, then one for Settings' previews.
  private var voices: [(player: AVAudioPlayerNode, rate: AVAudioUnitVarispeed)] = []
  /// Stops the engine a while after the last sound, so it holds the Mac's audio only while sounds play.
  private var idle: Timer?

  private func voice(_ k: Int) -> (player: AVAudioPlayerNode, rate: AVAudioUnitVarispeed) {
    while voices.count <= k {
      let player = AVAudioPlayerNode()
      let rate = AVAudioUnitVarispeed()
      engine.attach(player)
      engine.attach(rate)
      engine.connect(player, to: rate, format: Self.format)
      engine.connect(rate, to: engine.mainMixerNode, format: Self.format)
      voices.append((player, rate))
    }
    return voices[k]
  }

  /// Plays `url` on voice `k`, stopping what played there, at `rate` and `decibels` under the chosen volume.
  private func play(_ url: URL, on k: Int, rate: Double, decibels: Double) {
    guard let buffer = Self.buffer(url) else { return }
    let voice = voice(k)
    if !engine.isRunning {
      do { try engine.start() } catch { return }
    }
    voice.player.stop()
    voice.rate.rate = Float(rate)
    voice.player.volume = Preferences.peakSoundVolume.level * Float(pow(10, decibels / 20))
    voice.player.scheduleBuffer(buffer, at: nil, options: [])
    voice.player.play()
    idle?.invalidate()
    // Every sound is over by then: the longest are about 3 s.
    idle = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.engine.stop() }
    }
  }

  private func output(_ start: PeakSoundQueue.Start) {
    let files = Self.files(of: start.sound)
    guard files.indices.contains(start.version) else { return }
    play(files[start.version], on: start.voice, rate: start.rate, decibels: start.decibels)
  }

  /// A sound played in Settings, as System Settings › Sound plays its choices: one chosen, one highlighted in an open
  /// pop-up, or a play button's, a version at random, at the chosen volume. The one before stops, and None stops it.
  func preview(_ name: String) {
    let files = Self.files(of: name)
    guard let file = files.randomElement() else {
      if voices.count > PeakSoundQueue.voices { voices[PeakSoundQueue.voices].player.stop() }
      return
    }
    play(file, on: PeakSoundQueue.voices, rate: 1, decibels: 0)
  }
}
