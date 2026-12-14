import AVFoundation
import Accelerate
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

  /// The window in which a sound's loudness is measured for a wash that follows it, and how far under its strike the
  /// wash is gone.
  static let curveStep: TimeInterval = 0.02
  static let curveRange = 40.0
  private static var curves: [URL: [Double]] = [:]

  /// How loud a sound file is all along, from 1 on its strike to 0 at `curveRange` dB under it, every `curveStep`
  /// seconds, smoothed so a wash that follows it doesn't flicker: a sonar ping's wash.
  static func curve(_ url: URL) -> [Double]? {
    if let had = curves[url] { return had }
    guard let buffer = buffer(url) else { return nil }
    let made = loudness(buffer, from: 0, strike: nil)
    curves[url] = made
    return made
  }

  /// `buffer`'s loudness from frame `from` on, as `curve` measures it, against `strike` (its own loudest when nil):
  /// 1 there, 0 at `curveRange` dB under it.
  static func loudness(_ buffer: AVAudioPCMBuffer, from: Int, strike: Double?) -> [Double] {
    guard let data = buffer.floatChannelData else { return [] }
    let window = Int(curveStep * format.sampleRate)
    let frames = Int(buffer.frameLength)
    var levels: [Double] = []
    var start = from
    while start < frames {
      let n = min(window, frames - start)
      var sum: Float = 0
      for channel in 0..<Int(buffer.format.channelCount) {
        var square: Float = 0
        vDSP_svesq(data[channel] + start, 1, &square, vDSP_Length(n))
        sum += square
      }
      let rms = sqrt(Double(sum) / Double(n * Int(buffer.format.channelCount)))
      levels.append(20 * log10(max(rms, 1e-9)))
      start += window
    }
    // Smoothed over 100 ms, then from the strike down.
    let smoothed = levels.indices.map { k -> Double in
      let part = levels[max(0, k - 2)...min(levels.count - 1, k + 2)]
      return part.reduce(0, +) / Double(part.count)
    }
    let top = strike ?? (smoothed.max() ?? 0)
    return smoothed.map { min(max(($0 - (top - curveRange)) / curveRange, 0), 1) }
  }

  /// The loudest a sound file is, measured as `curve` does: where its strike is, for an ending's wash.
  static func strike(_ url: URL) -> Double? {
    guard let buffer = buffer(url) else { return nil }
    let levels = loudness(buffer, from: 0, strike: 0)  // 1 at 0 dBFS
    return levels.max().map { $0 * curveRange - curveRange }
  }

  private var queue = PeakSoundQueue()
  /// When the next sound waiting is due.
  private var nextCheck: Timer?
  /// When labels away will be gone, to sound their leave with no new picture.
  private var leaveCheck: Timer?
  /// The labels gone whose leave waits, to tell whether they show again at its turn.
  private var gone: [Int: NewLabels.Gone] = [:]
  /// When each label whose ping was cut short left the graph: gone for good then, its ending was its leave.
  private var cutAt: [Int: Date] = [:]
  /// The view whose labels the sounds are for.
  private weak var view: ScreenView?
  /// Plays a start (tests note it instead, and play nothing).
  var play: ((PeakSoundQueue.Start) -> Void)?
  /// A label's wash begins: with its enter sound, in the sound's shape, or at once the usual way (nil) where its sound
  /// won't play (more than `PeakSoundQueue.mostWaiting` waiting, a sound that can't be read).
  var washes: ((Int, LabelWash?) -> Void)?
  /// A label's enter sound was left out, its label gone before its turn: its rows light at once.
  var leftOut: ((Int) -> Void)?

  #if DEBUG
    /// How many sounds wait (the tests).
    var waiting: Int { queue.waitingCount }
  #endif

  /// Whether new labels' washes wait for their sounds: Peak sounds on, with an enter sound that plays.
  var timesWashes: Bool { Preferences.peakSounds && Self.queued(Preferences.peakEnterSound) != nil }

  /// The ending of a ping cut short (Quick fade, while others are tried): from where it was, fading out in 0.22 s.
  static let ending: TimeInterval = 0.22

  /// A live picture's labels: each that came (`entered`) queues its enter sound, then each gone for good its leave
  /// sound. A ping still ringing as its label leaves the graph (`left`) is cut short at once, and its ending stands for
  /// that label's leave if it's gone for good; one back within `NewLabels.back` isn't new, and nothing more plays. A
  /// label gone before its ping played has neither. Nothing with Peak sounds off.
  func picture(entered: [Int], left: [NewLabels.Gone] = [], gone departed: [NewLabels.Gone]) {
    guard Preferences.peakSounds else {
      queue.clear()
      for id in entered { washes?(id, nil) }
      return
    }
    let now = ProcessInfo.processInfo.systemUptime
    var events: [(PeakSoundQueue.Sound, PeakSoundQueue.Event)] = []
    if let enter = Self.queued(Preferences.peakEnterSound) {
      events += entered.map { (enter, PeakSoundQueue.Event(label: $0, enter: true)) }
    } else {
      for id in entered { washes?(id, nil) }
    }
    for label in left {
      guard let cut = queue.cut(label.id, now: now, ending: Self.ending) else { continue }
      end(cut)
      cutAt[label.id] = label.at
    }
    let leave = Self.queued(Preferences.peakLeaveSound)
    for label in departed {
      if let at = cutAt.removeValue(forKey: label.id), at == label.at {
        continue  // its ping's ending was its leave
      } else if queue.removeEnter(of: label.id) {
        leftOut?(label.id)  // came and went before its sound: neither
      } else if let leave {
        gone[label.id] = label
        events.append((leave, PeakSoundQueue.Event(label: label.id, enter: false)))
      }
    }
    for event in queue.add(events) where event.enter { washes?(event.label, nil) }
    playDue()
  }

  /// Whether a sound's reason holds at its turn: its label shows (an enter), or is still gone (a leave).
  private func holds(_ event: PeakSoundQueue.Event) -> Bool {
    guard let view else { return true }
    if event.enter { return view.labelShows(event.label) }
    guard let label = gone[event.label] else { return true }
    return !view.labelShowsAgain(label)
  }

  /// Starts what's due, and asks again when the next is.
  private func playDue() {
    nextCheck?.invalidate()
    nextCheck = nil
    let now = ProcessInfo.processInfo.systemUptime
    let turn = queue.start(now: now, holds: holds)
    for event in turn.dropped {
      if event.enter { leftOut?(event.label) } else { gone[event.label] = nil }
    }
    if let start = turn.start {
      if !start.event.enter { gone[start.event.label] = nil }
      if let play { play(start) } else { output(start) }
      if start.event.enter { washes?(start.event.label, wash(for: start)) }
    }
    guard let due = queue.nextStart else { return }
    nextCheck = Timer.scheduledTimer(withTimeInterval: max(0.01, due - now), repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.playDue() }
    }
  }

  /// The wash an enter sound gives its label: a sonar ping's follows the version heard, as long as it plays at its
  /// rate; the others' the usual one.
  private func wash(for start: PeakSoundQueue.Start) -> LabelWash? {
    guard start.sonar == .ping else { return nil }
    let files = Self.files(of: start.sound)
    guard files.indices.contains(start.version), let curve = Self.curve(files[start.version]) else { return nil }
    return PeakOverlay.gifWash.following(curve, step: Self.curveStep / start.rate)
  }

  /// A live picture of `view`'s: sounds for what came and went on it (`changes`), then a leave sounded for labels
  /// away once they're gone, if no new picture tells it first (`ScreenView.nextLabelGone`).
  func live(_ changes: PeakOverlay.LabelChanges, in view: ScreenView) {
    self.view = view
    picture(entered: changes.entered, left: changes.left, gone: changes.gone)
    watch(view)
  }

  /// No live picture sounds (a replay plays): no leave to come, none waiting.
  func stopWatching() {
    leaveCheck?.invalidate()
    leaveCheck = nil
    queue.clear()
    gone = [:]
    cutAt = [:]
  }

  private func watch(_ view: ScreenView) {
    leaveCheck?.invalidate()
    leaveCheck = nil
    guard let time = view.nextLabelGone else { return }
    leaveCheck = Timer.scheduledTimer(withTimeInterval: max(0.05, time.timeIntervalSinceNow), repeats: false) {
      [weak self, weak view] _ in
      MainActor.assumeIsolated {
        guard let self, let view else { return }
        self.picture(entered: [], gone: view.labelsGone())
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

  /// A ping cut short: the rest of it replaced, with no gap, by its ending made from its own sound where it is (Quick
  /// fade). Its label's wash is gone with its label.
  private func end(_ cut: PeakSoundQueue.Cut) {
    let files = Self.files(of: cut.sound)
    guard voices.indices.contains(cut.voice), files.indices.contains(cut.version),
      let buffer = Self.buffer(files[cut.version])
    else { return }
    let voice = voices[cut.voice]
    // Where it is: the voice's own count of the frames it has played, a render's worth ahead, else the queue's
    // reckoning from its start.
    var frame = Int(cut.position * Self.format.sampleRate)
    if let render = voice.player.lastRenderTime, let time = voice.player.playerTime(forNodeTime: render) {
      frame = Int(time.sampleTime) + 512
    }
    guard let ending = Self.quickFade(buffer, from: frame, over: Self.ending) else { return }
    voice.player.scheduleBuffer(ending, at: nil, options: .interrupts)
    if !voice.player.isPlaying { voice.player.play() }
  }

  /// `buffer` from frame `frame` on for `seconds`, fading out on a raised cosine: a ping's Quick fade ending.
  static func quickFade(_ buffer: AVAudioPCMBuffer, from frame: Int, over seconds: TimeInterval) -> AVAudioPCMBuffer? {
    let n = Int(seconds * format.sampleRate)
    let frames = Int(buffer.frameLength)
    guard frame >= 0, frame < frames, let source = buffer.floatChannelData,
      let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)), let target = out.floatChannelData
    else { return nil }
    for channel in 0..<Int(format.channelCount) {
      for i in 0..<n {
        let j = frame + i
        let fade = Float(0.5 + 0.5 * cos(Double.pi * Double(i) / Double(n)))
        target[channel][i] = (j < frames ? source[channel][j] : 0) * fade
      }
    }
    out.frameLength = AVAudioFrameCount(n)
    return out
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
