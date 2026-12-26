import AVFoundation
import Accelerate
import AppKit
import TinySAKit

/// The peaks' sounds (Settings › Peak Sounds: Peak sounds, each part's sound and its volume): every label that
/// comes on the live picture plays the enter sound, and the labels that go together one leave sound (`leave`), never
/// in Replay or a recording, when and how decided by `PeakSoundQueue`, at the volumes chosen (`PeakSoundLevel`) under
/// the Mac's own.
///
/// The sounds are the ones `Resources/Sounds/sounds.json` lists (`PeakSoundList`): the Mac's own, read from its sound
/// files by name, and the app's own beside it, a sound with versions playing one of them each time.
/// `scripts/build-app.sh` copies the folder into the app. They play through an audio engine of their own, each voice
/// with its own playback rate, for the pitch's nudge: NSSound can't change a sound's rate.
@MainActor
final class PeakSounds {
  static let shared = PeakSounds()

  /// The app's Resources/Sounds: the app's own, or in a debug build run bare the repository's. Found once.
  static let folder: URL? = {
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
  }()

  /// Every sound offered, read once.
  static let list: PeakSoundList = {
    guard let folder, let list = try? PeakSoundList(contentsOf: folder.appendingPathComponent("sounds.json")) else {
      return PeakSoundList(sounds: [])
    }
    return list
  }()

  /// The files of a sound's versions (one for most), empty for none or a name the list doesn't have. Found once a
  /// name: the list and the files don't change while the app runs.
  static func files(of name: String) -> [URL] {
    if let known = filesFound[name] { return known }
    let found = findFiles(of: name)
    filesFound[name] = found
    return found
  }
  private static var filesFound: [String: [URL]] = [:]

  private static func findFiles(of name: String) -> [URL] {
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
    // Its sound's gain (`PeakSoundList.Sound.gain`), evening it with the others: in the samples, as a player's volume
    // only ever turns a sound down.
    if let gain = gains[url], gain != 0, let channels = out.floatChannelData {
      var scale = Float(pow(10, gain / 20))
      for c in 0..<Int(out.format.channelCount) {
        vDSP_vsmul(channels[c], 1, &scale, channels[c], 1, vDSP_Length(out.frameLength))
      }
    }
    buffers[url] = out
    return out
  }

  /// Each file's gain, by its sound's (`PeakSoundList.Sound.gain`).
  private static let gains: [URL: Double] = {
    var gains: [URL: Double] = [:]
    for sound in list.sounds {
      guard let gain = sound.gain else { continue }
      for url in findFiles(of: sound.name) { gains[url] = gain }
    }
    return gains
  }()

  /// A sound as the queue takes it: its name, whether it's sonar, how long each version lasts, and when each has
  /// finished: a sonar sound as it has rung down (its light settled, `curve` at 0), the others as they end. Worked out
  /// once a name.
  static func queued(_ name: String) -> PeakSoundQueue.Sound? {
    if let known = soundsQueued[name] { return known }
    let sound = makeQueued(name)
    soundsQueued[name] = .some(sound)
    return sound
  }
  private static var soundsQueued: [String: PeakSoundQueue.Sound?] = [:]

  private static func makeQueued(_ name: String) -> PeakSoundQueue.Sound? {
    let urls = files(of: name)
    let durations = urls.compactMap { buffer($0).map { Double($0.frameLength) / format.sampleRate } }
    guard !durations.isEmpty, durations.count == urls.count else { return nil }
    let sonar = list.sound(named: name)?.sonar
    var finishes = durations
    var trims: [TimeInterval]?
    if sonar != nil {
      finishes = zip(urls, durations).map { url, length in
        guard let curve = curve(url), let last = curve.lastIndex(where: { $0 > 0 }) else { return length }
        return min(length, Double(last + 1) * curveStep)
      }
    }
    if sonar == .ping {
      let above = (curveRange - trimRange) / curveRange
      trims = zip(urls, finishes).map { url, finish in
        guard let curve = curve(url), let last = curve.lastIndex(where: { $0 > above }) else { return finish }
        return min(finish, Double(last + 1) * curveStep)
      }
    }
    var quick: [TimeInterval]?
    if quickTailsShorten {
      quick = urls.map { url in
        guard let short = shortened(url), let curve = curve(of: short), let last = curve.lastIndex(where: { $0 > 0 })
        else { return 0 }
        return Double(last + 1) * curveStep
      }
    }
    return PeakSoundQueue.Sound(
      name: name, sonar: sonar, durations: durations, finishes: finishes, quickFinishes: quick, trims: trims)
  }

  /// How far under its strike a ping has fallen when the next, catching up after a run, starts (`Sound.trims`).
  static let trimRange = 25.0

  /// Whether a quick sound, catching up, dies away sooner than it would (its tail × exp(−(t − 0.12 s) / 0.3 s) after
  /// its strike), its light following that, or rings out under the next as it is.
  static let quickTailsShorten = false

  private static var shortBuffers: [URL: AVAudioPCMBuffer] = [:]
  private static var shortCurves: [URL: [Double]] = [:]

  /// A sound file's quick form: the same strike, its tail dying sooner.
  static func shortened(_ url: URL) -> AVAudioPCMBuffer? {
    if let had = shortBuffers[url] { return had }
    guard let buffer = buffer(url), let source = buffer.floatChannelData,
      let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength), let target = out.floatChannelData
    else { return nil }
    let strike = Int(0.12 * format.sampleRate)
    for channel in 0..<Int(format.channelCount) {
      for i in 0..<Int(buffer.frameLength) {
        let gain = i < strike ? 1 : Float(exp(-Double(i - strike) / (0.3 * format.sampleRate)))
        target[channel][i] = source[channel][i] * gain
      }
    }
    out.frameLength = buffer.frameLength
    shortBuffers[url] = out
    return out
  }

  /// A buffer's curve (`curve`), its quick form's cached by its file.
  private static func curve(of buffer: AVAudioPCMBuffer) -> [Double]? { loudness(buffer, from: 0, strike: nil) }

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
  /// won't play (one that can't be read, or None).
  var washes: ((Int, LabelWash?) -> Void)?
  /// A label leaving fades out: with its leave sound, in the sound's shape (a return's follows the return, a ping cut
  /// short its ending), or at once the standard way (nil).
  var fades: ((Int, LabelWash?) -> Void)?
  /// A label's enter sound was left out, its label gone before its turn: its rows light at once.
  var leftOut: ((Int) -> Void)?
  /// A label's leave sound was left out at its turn, the label shown again (another of it at its place): it goes.
  var unleft: ((Int) -> Void)?

  #if DEBUG
    /// How many sounds wait (the tests).
    var waiting: Int { queue.waitingCount }
  #endif

  /// Whether new labels' washes wait for their sounds: Peak sounds on, with an enter sound that plays.
  var timesWashes: Bool { Preferences.peakSounds && Self.queued(Preferences.enterSound) != nil }
  /// Whether leaving labels' fades wait for their sounds: Peak sounds on, with a leave sound that plays.
  var timesFades: Bool { Self.leavesSound && Preferences.peakSounds && Self.queued(Preferences.leaveSound) != nil }

  /// Whether a label leaving the graph plays the leave sound: the labels gone together, one leave sound, at once
  /// (`leave`). Off, they fade out at once, together, as with Peak sounds off. A label taken away by hand plays it
  /// either way.
  static var leavesSound = true

  /// The voice a group's leave sound plays on, beside the queue's and Settings' previews.
  static let leaveVoice = PeakSoundQueue.voices + 2
  /// When the group's leave sound playing has finished (a return rung down, another sound's end), nil for none.
  private var leaveFinish: TimeInterval?
  /// The labels gone while it plays, in the order they went, shown as they were till it has finished.
  private var leavesWaiting: [NewLabels.Gone] = []
  private var leaveTimer: Timer?

  /// Until when enter sounds wait for a group's leave sound (`overlaps` false): its loud part passed (`strike`), and
  /// while the group waits to play, `leaveWaiting`.
  private var leaveHolds: TimeInterval?
  private var leaveWaiting = false
  private var holdTimer: Timer?
  /// When a group's leave sound plays, its labels fading already (`leaveInFade`).
  private var leaveSoundAt: TimeInterval?
  private var soundTimer: Timer?

  /// Whether an enter sound and a leave sound may play at once: a sonar ping and a sonar return, whose return swells in
  /// to its loudest some 0.19 s in, as the ping's strike has fallen 12 dB, and is heard as its echo. Any other two,
  /// struck together at like levels, clash, so they keep the sonar's spacing: the second starts once the first's loud
  /// part has passed (`strike`), a group's leave sound after the enter sound playing, and the enter sounds waiting
  /// after a leave sound playing.
  static var overlaps: Bool {
    queued(Preferences.enterSound)?.sonar == .ping && queued(Preferences.leaveSound)?.sonar == .return
  }

  #if DEBUG
    /// The leave sound playing has finished now (the tests), and how many labels wait for it.
    func leaveFinishes() { leaveTimer?.fire() }
    var leavesWaitingCount: Int { leavesWaiting.count }
    /// When the group's leave sound has finished, or waits till (the tests).
    var leaveFinishesAt: TimeInterval? { leaveFinish }
    /// When a group's leave sound is to play (the tests), and it plays now.
    var leaveSoundStartsAt: TimeInterval? { leaveSoundAt }
    func leaveSoundPlays() { soundTimer?.fire() }
  #endif

  /// The ending of a ping cut short, made from the ping where it's cut (`from`, a frame of its buffer): the ping
  /// breaking up. One function, so another ending can take its place, and how long it lasts.
  static let ending: TimeInterval = 0.45
  static var makeEnding: (AVAudioPCMBuffer, Int) -> AVAudioPCMBuffer? = { breaksUp($0, from: $1, over: ending) }

  /// A live picture's labels: each that came (`entered`) queues its enter sound, one at a time, none skipped
  /// (`PeakSoundQueue`), and those that left the graph (`left`) leave together with one leave sound beside them
  /// (`leave`), a ping still ringing as its label leaves ringing on. A label that leaves still waiting for its enter
  /// sound never has a sound, and fades out at once. A role with no sound has its event at once: the label lights, or
  /// fades. Nothing sounds with Peak sounds off.
  func picture(entered: [Int], left: [NewLabels.Gone] = [], gone departed: [NewLabels.Gone] = []) {
    guard Preferences.peakSounds else {
      queue.clear()
      for id in entered { washes?(id, nil) }
      for label in leavesWaiting + left { fades?(label.id, nil) }
      leavesWaiting = []
      return
    }
    let now = ProcessInfo.processInfo.systemUptime
    var events: [(PeakSoundQueue.Sound, PeakSoundQueue.Event)] = []
    if let enter = Self.queued(Preferences.enterSound) {
      events += entered.map { (enter, PeakSoundQueue.Event(label: $0, enter: true)) }
    } else {
      for id in entered { washes?(id, nil) }
    }
    let leave = Self.leavesSound ? Self.queued(Preferences.leaveSound) : nil
    var going: [NewLabels.Gone] = []
    for label in left {
      if queue.removeEnter(of: label.id) {
        leftOut?(label.id)  // left before its sound: none, gone at once
        fades?(label.id, nil)
      } else if leave != nil {
        going.append(label)  // a ping still ringing rings on
      } else {
        fades?(label.id, nil)
      }
    }
    queue.add(events, at: now)
    playDue()
    if let leave, !going.isEmpty { self.leave(going, sound: leave, now: now) }
  }

  /// Labels gone together leave with one leave sound beside the pings, cutting none: they begin to fade at once and
  /// the sound comes into the fade (`leaveInFade`; a return's fade gone as it rings down, another sound's over 2 s).
  /// Gone while a leave sound plays, they wait, shown as they were, till it has finished, then leave together with one
  /// sound of their own, those back by then staying.
  private func leave(_ labels: [NewLabels.Gone], sound: PeakSoundQueue.Sound, now: TimeInterval, waited: Bool = false) {
    if let finish = leaveFinish, now < finish {
      for label in labels where !leavesWaiting.contains(where: { $0.id == label.id }) { leavesWaiting.append(label) }
      return
    }
    if sound.sonar != .return {
      leaveInFade(labels, sound: sound, now: now, into: Self.soundInFade)
      return
    }
    // But for sonar with sonar: once the enter sound playing has passed its loud part, its labels as they are till then.
    // (One that waited has its turn: no enter sound started since.)
    if !Self.overlaps, !waited, let enter = queue.enterPlaying(at: now),
      case let end = enter.at + Self.strike(of: enter.start.sound, version: enter.start.version) / enter.start.rate,
      end > now
    {
      leavesWaiting += labels
      leaveFinish = end  // the group waits for it as for a leave sound playing
      leaveWaiting = true
      leaveTimer?.invalidate()
      leaveTimer = Timer.scheduledTimer(withTimeInterval: max(0.01, end - now), repeats: false) { [weak self] _ in
        MainActor.assumeIsolated { self?.leaveDone() }
      }
      return
    }
    leaveInFade(labels, sound: sound, now: now, into: Self.returnInFade)
  }

  /// A group's leave sound: its labels begin to fade at once, and the sound comes as they're seen to fade, its loudest
  /// moment `into` the fade. Another sound's fade lasts 2 s (`soundInFade` into it, about 30% faded), and comes never
  /// before the enter sound playing has passed its loud part. A sonar return's lasts till the return has rung down
  /// (`returnInFade` into it), so its labels are gone as it ends. Struck as the fade began, a sound was heard before a
  /// label looked any different. Enter sounds wait from now till its own loud part has passed.
  private func leaveInFade(
    _ labels: [NewLabels.Gone], sound: PeakSoundQueue.Sound, now: TimeInterval, into: TimeInterval
  ) {
    let (start, played) = queue.startAside(
      sound, event: PeakSoundQueue.Event(label: labels[0].id, enter: false), voice: Self.leaveVoice, at: now)
    let lasts = played - now
    let loudest = Self.loudest(of: start.sound, version: start.version) / start.rate
    // The fade begins now: a sound's file is read and measured the first time it's used, up to 0.2 s on a busy Mac.
    let now = ProcessInfo.processInfo.systemUptime
    var at = now + max(0, into - loudest)
    if sound.sonar == .return {
      for label in labels { fades?(label.id, PeakOverlay.fade(lasting: (at - now) + lasts)) }
    } else {
      if let enter = queue.enterPlaying(at: now) {
        at = max(at, enter.at + Self.strike(of: enter.start.sound, version: enter.start.version) / enter.start.rate)
      }
      for label in labels { fades?(label.id, shape(for: start)) }
    }
    leaveSoundAt = at
    leaveWaiting = true  // the enter sounds wait for it
    leaveFinish = at + lasts
    soundTimer?.invalidate()
    soundTimer = Timer.scheduledTimer(withTimeInterval: max(0.001, at - now), repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.soundTimer = nil
        self.leaveSoundAt = nil
        if let play = self.play { play(start) } else { self.output(start) }
        self.leaveWaiting = false
        let strike = Self.strike(of: start.sound) / start.rate
        self.leaveHolds = ProcessInfo.processInfo.systemUptime + strike
        self.holdTimer?.invalidate()
        self.holdTimer = Timer.scheduledTimer(withTimeInterval: max(0.01, strike), repeats: false) {
          [weak self] _ in
          MainActor.assumeIsolated { self?.playDue() }
        }
      }
    }
    leaveTimer?.invalidate()
    leaveTimer = Timer.scheduledTimer(withTimeInterval: max(0.01, at + lasts - now), repeats: false) {
      [weak self] _ in
      MainActor.assumeIsolated { self?.leaveDone() }
    }
  }

  /// How far into its labels' fade another leave sound is loudest: 0.75 s, the labels some 30% faded on their 2 s
  /// cosine. At 0.5 s (15%) it still came a little before the fade was seen.
  static let soundInFade: TimeInterval = 0.75
  /// How far into its labels' fade a sonar return is loudest: about 0.3 s after the fade begins. Started with the
  /// fade, it was heard before the fade was seen.
  static let returnInFade: TimeInterval = 0.5

  /// The leave sound has finished: the labels gone since leave together, those shown again staying.
  private func leaveDone() {
    leaveTimer = nil
    leaveFinish = nil
    leaveWaiting = false
    defer { if !Self.overlaps { playDue() } }  // the enter sounds that waited for it
    let waiting = leavesWaiting
    leavesWaiting = []
    var going: [NewLabels.Gone] = []
    for label in waiting {
      if label.id < 0 {  // a markers' row: going unless a marker is on it again
        if markerHolds?(-label.id - 1, false) ?? true { going.append(label) } else { unleft?(label.id) }
        continue
      }
      if let view, view.labelGaveWay(label.id) { continue }  // gone already, quickly
      if let view, view.labelOnGraph(label.id) || view.labelShowsAgain(label) {
        unleft?(label.id)
      } else {
        going.append(label)
      }
    }
    guard !going.isEmpty else { return }
    guard Preferences.peakSounds, let sound = Self.leavesSound ? Self.queued(Preferences.leaveSound) : nil else {
      for label in going { fades?(label.id, nil) }
      return
    }
    leave(going, sound: sound, now: ProcessInfo.processInfo.systemUptime, waited: true)
  }

  /// Whether a sound's reason holds at its turn: its label shows (an enter), or is still off the graph, none shown
  /// again at its place (a leave).
  private func holds(_ event: PeakSoundQueue.Event) -> Bool {
    if event.label < 0 { return markerHolds?(-event.label - 1, event.enter) ?? true }  // a markers' row
    guard let view else { return true }
    if event.enter { return view.labelShows(event.label) }
    // One that gave way to a new peak under it has gone already, seen: its leave sound is left out.
    guard !view.labelGaveWay(event.label) else { return false }
    guard let label = gone[event.label] else { return true }
    return !view.labelOnGraph(event.label) && !view.labelShowsAgain(label)
  }

  /// Starts what's due, and asks again when the next is.
  private func playDue() {
    nextCheck?.invalidate()
    nextCheck = nil
    let now = ProcessInfo.processInfo.systemUptime
    // But for sonar with sonar: none while a group's leave sound waits to play, or before its loud part has passed
    // (`leave` asks again then).
    guard Self.overlaps || (!leaveWaiting && now >= (leaveHolds ?? 0) - 0.001) else { return }
    let turn = queue.start(now: now, holds: holds)
    for event in turn.dropped {
      if event.enter {
        leftOut?(event.label)
      } else {
        gone[event.label] = nil
        unleft?(event.label)
      }
    }
    if let start = turn.start {
      if let play { play(start) } else { output(start) }
      if start.event.enter {
        washes?(start.event.label, shape(for: start))
      } else {
        gone[start.event.label] = nil
        fades?(start.event.label, shape(for: start))
      }
    }
    guard let due = queue.nextStart else { return }
    nextCheck = Timer.scheduledTimer(withTimeInterval: max(0.01, due - now), repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.playDue() }
    }
  }

  /// The light a sound gives its label: a sonar sound's timed by the version heard, lasting exactly as long as it
  /// takes to ring down at its rate (a ping's the standard wash, held a fifth and faded the rest; a return's the
  /// standard fade from full); the others' the standard one (nil), begun with the sound and running its own course.
  /// Its shape is always the standard one, easing: the light never follows the sound's loudness.
  private func shape(for start: PeakSoundQueue.Start) -> LabelWash? {
    // Another leave sound: a constant fade from full, however long the sound.
    if start.sonar == nil, !start.event.enter { return PeakOverlay.fade(lasting: Self.leaveFade) }
    guard start.sonar != nil, let sound = Self.queued(start.sound) else { return nil }
    let finishes = start.quick && Self.quickTailsShorten ? sound.quickFinishes ?? sound.finishes : sound.finishes
    guard finishes.indices.contains(start.version) else { return nil }
    return Self.light(enter: start.event.enter, lasting: finishes[start.version] / start.rate)
  }

  /// How long a label leaving fades with a leave sound that isn't the sonar's, whatever the sound's length.
  static let leaveFade: TimeInterval = 2

  /// The standard light lasting `lasting`: a new label's wash, held for the same share of it as the standard wash
  /// (0.8 s of 4), then faded; or a leaving label's fade from full.
  static func light(enter: Bool, lasting: TimeInterval) -> LabelWash {
    guard enter else { return PeakOverlay.fade(lasting: lasting) }
    var wash = PeakOverlay.gifWash
    let held = NewMark.washHeld / (NewMark.washHeld + NewMark.washFade)
    (wash.held, wash.fade) = (lasting * held, lasting * (1 - held))
    return wash
  }

  /// A sound playing as one for a label added or taken away by hand starts is ducked: 12 dB down in 0.1 s, easing,
  /// and ringing on under it. Its label's light keeps its course. The gain `t` seconds after the hand-made one starts.
  static func ducked(at t: TimeInterval) -> Float {
    let x = min(max(t / duckTime, 0), 1)
    return Float(1 - (1 - pow(10, -12.0 / 20)) * (0.5 - 0.5 * cos(Double.pi * x)))
  }
  static let duckTime: TimeInterval = 0.1

  /// A label added (`enter`) or taken away by hand: its sound at once, jumping the queue, the sound playing ducked
  /// (`ducked`), and the sounds waiting carrying on after it at the natural pace. Its label appears and goes
  /// as it does today, with no wash or fade of the sound's.
  func byHand(enter: Bool) {
    guard Preferences.peakSounds,
      let sound = Self.queued(enter ? Preferences.enterSound : Preferences.leaveSound)
    else { return }
    let now = ProcessInfo.processInfo.systemUptime
    let start = queue.startNow(sound, enter: enter, at: now)
    if let play {
      play(start)
    } else {
      duck(besides: start.voice)
      output(start)
    }
    playDue()
  }

  /// The sounds playing, besides voice `voice`, ducked under a hand-made one (`ducked`).
  private func duck(besides voice: Int) {
    let players = voices.enumerated().filter { $0.offset != voice && $0.offset < PeakSoundQueue.voices }
      .map(\.element.player).filter(\.isPlaying)
    guard !players.isEmpty else { return }
    let from = players.map(\.volume)
    let began = ProcessInfo.processInfo.systemUptime
    let ramp = Timer(timeInterval: 1.0 / 200, repeats: true) { timer in
      MainActor.assumeIsolated {
        let t = ProcessInfo.processInfo.systemUptime - began
        for (player, volume) in zip(players, from) { player.volume = volume * Self.ducked(at: t) }
        if t >= Self.duckTime { timer.invalidate() }
      }
    }
    RunLoop.main.add(ramp, forMode: .common)
  }

  // MARK: The tinySA's markers

  /// A tinySA Markers row as the sounds' events know it: a number of its own, apart from the labels'.
  static func markerKey(_ row: Int) -> Int { -row - 1 }
  /// Whether a markers' row's sound still holds as its turn comes: a marker still on it (an enter, `enter` true), or
  /// none on it (a leave). Nil: it holds.
  var markerHolds: ((_ row: Int, _ enter: Bool) -> Bool)?

  /// The tinySA's markers, as their rows changed (`PeakLog.update(markers:)`): an enter sound for each row a marker
  /// landed on, queued and paced as the labels' are, and one leave sound for the rows every marker left together, as
  /// for labels gone together. tinySA Markers draws no labels, so none sounded before (1.8.0).
  func markers(landed: [Int], left: [Int], at time: Date = Date()) {
    picture(
      entered: landed.map(Self.markerKey),
      left: left.map { NewLabels.Gone(id: Self.markerKey($0), column: 0, time: nil, at: time) })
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
    leavesWaiting = []
    leaveTimer?.invalidate()
    leaveTimer = nil
    leaveFinish = nil
    leaveWaiting = false
    leaveHolds = nil
    holdTimer?.invalidate()
    holdTimer = nil
    soundTimer?.invalidate()
    soundTimer = nil
    leaveSoundAt = nil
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
  /// Each voice's latest sound, counted: a voice whose sound has played out, with none after it, goes quiet.
  private var sounding: [Int] = []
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
      rate.bypass = true  // quiet till it plays
      voices.append((player, rate))
      sounding.append(0)
    }
    return voices[k]
  }

  /// `buffer` on voice `k`, as its latest sound: once it has played out, with nothing put on the voice since, the voice
  /// stops and its rate passes the silence through untouched, so an idle voice costs nothing while others play. Its
  /// rate is only ever changed while it's stopped.
  private func schedule(_ buffer: AVAudioPCMBuffer, on k: Int, options: AVAudioPlayerNodeBufferOptions) {
    sounding[k] &+= 1
    let count = sounding[k]
    voices[k].player.scheduleBuffer(buffer, at: nil, options: options, completionCallbackType: .dataPlayedBack) {
      [weak self] _ in
      DispatchQueue.main.async {
        MainActor.assumeIsolated { self?.quiet(k, after: count) }
      }
    }
  }

  private func quiet(_ k: Int, after count: Int) {
    guard voices.indices.contains(k), sounding[k] == count else { return }
    voices[k].player.stop()
    voices[k].rate.bypass = true
  }

  #if DEBUG
    /// Which voices pass their sound through a rate change now (the tests).
    var voicesRunning: [Bool] { voices.map { !$0.rate.bypass } }
  #endif

  /// Plays `url` on voice `k`, stopping what played there, at `rate`, its gain `gain` dB (`gain(of:enter:)`) and
  /// `decibels` more.
  private func play(
    _ url: URL, on k: Int, rate: Double, decibels: Double, gain: Double, buffer form: AVAudioPCMBuffer? = nil
  ) {
    guard let buffer = form ?? Self.buffer(url) else { return }
    let voice = voice(k)
    if !engine.isRunning {
      #if DEBUG
        // The showcase plays every sound unheard: whoever's at the Mac hears nothing of its runs.
        if ProcessInfo.processInfo.environment["TINYSA_SCREEN_SHOWCASE"] != nil {
          engine.mainMixerNode.outputVolume = 0
        }
      #endif
      do { try engine.start() } catch { return }
    }
    voice.player.stop()
    // Stopped, so silent: its rate changed now, and passed by when it's 1.
    voice.rate.rate = Float(rate)
    voice.rate.bypass = rate == 1
    voice.player.volume = Float(pow(10, (gain + decibels) / 20))
    schedule(buffer, on: k, options: [])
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
    let quickForm = start.quick && Self.quickTailsShorten ? Self.shortened(files[start.version]) : nil
    play(
      files[start.version], on: start.voice, rate: start.rate, decibels: start.decibels,
      gain: Self.gain(of: start.sound, enter: start.event.enter), buffer: quickForm)
  }

  /// The gain, in dB, that plays sound `name` at the volume chosen for entering or leaving (`PeakSoundLevel`): its
  /// file as it is at 10, 5 dB less a step.
  static func gain(of name: String, enter: Bool) -> Double {
    PeakSoundLevel.gain(enter ? Preferences.enterVolume : Preferences.leaveVolume)
  }

  /// When sound `name`'s loud part has passed, in seconds from its start: it has fallen 12 dB under its loudest and
  /// stays there for 50 ms, in 10 ms windows of its level, the latest of its versions, never sooner than 0.15 s. A
  /// sonar ping's is where its version first falls 12 dB, where a return would swell in: its rippling echo rises back
  /// over the line, and waiting for it to stay under put another leave sound half a second after a ping. Found once.
  static func strike(of name: String, version: Int? = nil) -> TimeInterval {
    strikeAndLoudest(of: name, version: version).strike
  }

  /// How long sound `name` takes to its loudest, in seconds from its start, in 10 ms windows of its level: version
  /// `version`'s, or the latest of its versions.
  static func loudest(of name: String, version: Int? = nil) -> TimeInterval {
    strikeAndLoudest(of: name, version: version).loudest
  }

  private static func strikeAndLoudest(
    of name: String, version: Int?
  ) -> (strike: TimeInterval, loudest: TimeInterval) {
    let key = "\(name) \(version ?? -1)"
    if let known = strikes[key] { return known }
    let ping = list.sound(named: name)?.sonar == .ping
    var (latest, loudestAt): (TimeInterval, TimeInterval) = (0, 0)
    for (k, url) in files(of: name).enumerated() {
      let levels = levels(url)
      guard let loudest = levels.indices.max(by: { levels[$0] < levels[$1] }) else { continue }
      if version == nil || version == k { loudestAt = max(loudestAt, Double(loudest) / 100) }
      // A ping's by its version's, others' by the latest of theirs.
      guard !ping || version == nil || version == k else { continue }
      let under = levels[loudest] * Float(pow(10, -12.0 / 20))
      var passed = levels.count
      let stays = ping ? 1 : 5
      for k in (loudest + 1)..<max(loudest + 1, levels.count)
      where levels[k..<min(k + stays, levels.count)].allSatisfy({ $0 <= under }) {
        passed = k
        break
      }
      latest = max(latest, Double(passed) / 100)
    }
    let found = (max(strikeAtLeast, latest), loudestAt)
    strikes[key] = found
    return found
  }
  private static var strikes: [String: (strike: TimeInterval, loudest: TimeInterval)] = [:]

  /// A sound file's level in 10 ms windows, both channels.
  private static func levels(_ url: URL) -> [Float] {
    guard let buffer = buffer(url), let channels = buffer.floatChannelData else { return [] }
    let window = Int(format.sampleRate / 100)
    let frames = Int(buffer.frameLength)
    let count = Int(buffer.format.channelCount)
    return stride(from: 0, to: frames, by: window).map { start -> Float in
      let n = min(window, frames - start)
      var sum: Float = 0
      for c in 0..<count {
        var squares: Float = 0
        vDSP_svesq(channels[c] + start, 1, &squares, vDSP_Length(n))
        sum += squares
      }
      return (sum / Float(n * count)).squareRoot()
    }
  }
  /// The soonest a sound's loud part has passed.
  static let strikeAtLeast: TimeInterval = 0.15

  /// A ping cut short: the rest of it replaced, with no gap, by its ending made from its own sound where it is
  /// (`makeEnding`). The fade its label takes, smoothly over the ending.
  @discardableResult
  private func end(_ cut: PeakSoundQueue.Cut) -> LabelWash? {
    let files = Self.files(of: cut.sound)
    guard files.indices.contains(cut.version),
      let buffer = cut.quick && Self.quickTailsShorten ? Self.shortened(files[cut.version]) : Self.buffer(files[cut.version])
    else { return nil }
    // Where it is: the voice's own count of the frames it has played, a render's worth ahead, else the queue's
    // reckoning from its start.
    var frame = Int(cut.position * Self.format.sampleRate)
    if voices.indices.contains(cut.voice), play == nil, let render = voices[cut.voice].player.lastRenderTime,
      let time = voices[cut.voice].player.playerTime(forNodeTime: render)
    {
      frame = Int(time.sampleTime) + 512
    }
    guard let ending = Self.makeEnding(buffer, frame) else { return nil }
    if play == nil, voices.indices.contains(cut.voice) {
      let voice = voices[cut.voice]
      schedule(ending, on: cut.voice, options: .interrupts)
      if !voice.player.isPlaying { voice.player.play() }
    }
    return Self.light(enter: false, lasting: Self.ending / cut.rate)
  }

  /// `buffer` from frame `frame` on for `seconds`, breaking up as it fades out on a raised cosine: a full-depth
  /// flutter, (0.5 + 0.5 cos φ)^1.5, its rate rising from 11 to 31 Hz, as if the signal were lost. A ping's Breaks up
  /// ending.
  static func breaksUp(_ buffer: AVAudioPCMBuffer, from frame: Int, over seconds: TimeInterval) -> AVAudioPCMBuffer? {
    let n = Int(seconds * format.sampleRate)
    let frames = Int(buffer.frameLength)
    guard frame >= 0, frame < frames, let source = buffer.floatChannelData,
      let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)), let target = out.floatChannelData
    else { return nil }
    var phase = 0.0
    for i in 0..<n {
      let x = Double(i) / Double(n)
      phase += 2 * Double.pi * (11 + 20 * x) / format.sampleRate
      let flutter = pow(0.5 + 0.5 * cos(phase), 1.5)
      let gain = Float(flutter * (0.5 + 0.5 * cos(Double.pi * x)))
      let j = frame + i
      for channel in 0..<Int(format.channelCount) { target[channel][i] = (j < frames ? source[channel][j] : 0) * gain }
    }
    out.frameLength = AVAudioFrameCount(n)
    return out
  }

  /// A sound played in Settings, as System Settings › Sound plays its choices: one chosen, one highlighted in an open
  /// pop-up, a play button's or its volume's as the slider is let go, a version at random, at the volume chosen for
  /// entering or leaving. The one before stops, and None stops it.
  /// How long it rings, nil for none.
  @discardableResult
  func preview(_ name: String, enter: Bool) -> TimeInterval? {
    let files = Self.files(of: name)
    guard let k = files.indices.randomElement() else {
      stopPreview()
      return nil
    }
    play(files[k], on: PeakSoundQueue.voices, rate: 1, decibels: 0, gain: Self.gain(of: name, enter: enter))
    return Self.queued(name).flatMap { $0.durations.indices.contains(k) ? $0.durations[k] : nil }
  }

  /// The sound Settings plays stops at once.
  func stopPreview() {
    if voices.indices.contains(PeakSoundQueue.voices) { voices[PeakSoundQueue.voices].player.stop() }
  }
}
