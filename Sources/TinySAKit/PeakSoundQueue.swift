import Foundation

/// When and how the peaks' sounds play (Settings › Peak Sounds), one at a time, none skipped: every label
/// that comes gives its enter sound and every one that leaves its leave sound, the labels on the graph alone
/// (`NewLabels`), never the side list's rows. A batch's enters come first, then enters and leaves alternate (enter,
/// leave, enter, leave), each kind in the order it happened. A sound starts when the one before has finished, never
/// sooner than `run` after it started: a sound has finished as it ends, a sonar sound as it has rung down (its light
/// settled, `Sound.finishes`).
///
/// - A sound waiting while another plays or waits catches up as sonar is heard: runs of 2 to 5 quick sounds
///   (`quickRun`: mostly 2 or 3), each followed by one at the natural pace, again and again, until none waits. A
///   quick sonar sound starts 0.55 to 0.9 s after the one before started, not waiting for it to ring down, and a quick
///   other sound after half the one before's length, `run` at the least. After a run, a ping waiting for one that rings
///   starts as that one has fallen 25 dB (`Sound.trims`), its tail ringing on under the next. A sound on its own rings
///   out. Up to 1.8.0's
///   trial of no leave sounds, it hurried only once a sound would start 12 s after its label came or went, so three
///   new labels at once rang out one after another.
/// - A sound plays only if its reason holds at its turn: an enter while its label shows, a leave while its label is
///   still gone. One left out leaves no gap.
/// - Each play is nudged in pitch and level at random, never as the last, and a sound with versions plays one at
///   random, never the one just played.
/// - A ping whose label leaves while it rings is cut short with an ending (`cut`), which is that label's leave, and the
///   next sound waits for the ending.
///
/// The model plays nothing itself: the app starts what `start(now:)` gives, on the voice it names, and asks again at
/// `nextStart`.
public struct PeakSoundQueue {
  /// A sound to play: its name, whether it's a sonar sound, how long each of its versions lasts, and when each has
  /// finished (rung down, for a sonar sound; its end, for the others), played at the natural pace and played quick
  /// (`quickFinishes`, where a quick one is cut shorter; as at the natural pace when nil), and for a ping when each has
  /// fallen 25 dB under its strike (`trims`), where the next ping catching up starts after a run.
  public struct Sound: Hashable, Sendable {
    public var name: String
    public var sonar: PeakSoundList.Sonar?
    public var durations: [TimeInterval]
    public var finishes: [TimeInterval]
    public var quickFinishes: [TimeInterval]?
    public var trims: [TimeInterval]?

    public init(
      name: String, sonar: PeakSoundList.Sonar? = nil, durations: [TimeInterval], finishes: [TimeInterval]? = nil,
      quickFinishes: [TimeInterval]? = nil, trims: [TimeInterval]? = nil
    ) {
      self.name = name
      self.sonar = sonar
      self.durations = durations
      self.finishes = finishes ?? durations
      self.quickFinishes = quickFinishes
      self.trims = trims
    }

    /// How long it takes at the natural pace, on the whole: its versions' finishes' mean.
    var pace: TimeInterval { finishes.isEmpty ? 0 : finishes.reduce(0, +) / Double(finishes.count) }
  }

  /// What a sound is for: label `label` (`NewLabels`' own number) came, or left.
  public struct Event: Hashable, Sendable {
    public var label: Int
    public var enter: Bool

    public init(label: Int, enter: Bool) {
      self.label = label
      self.enter = enter
    }
  }

  /// A sound to start now: on `voice` (stopping whatever plays there), which version, at what playback rate (its
  /// pitch) and how many decibels under its level, whether it's a quick one catching up, and what for.
  public struct Start: Equatable, Sendable {
    public var sound: String
    public var event: Event
    public var sonar: PeakSoundList.Sonar?
    public var voice: Int
    public var version: Int
    public var rate: Double
    public var decibels: Double
    public var quick = false
  }

  /// A queue's turn: the sound started, if one was due and its reason held, and the sounds left out at their turn as
  /// their reason had gone.
  public struct Turn: Equatable, Sendable {
    public var start: Start?
    public var dropped: [Event] = []
  }

  /// A ping cut short as its label left: the voice it plays on, how far into its version it is, in the file's own
  /// seconds, which version at what rate, and whether it was a quick one.
  public struct Cut: Equatable, Sendable {
    public var sound: String
    public var voice: Int
    public var version: Int
    public var position: TimeInterval
    public var rate: Double
    public var quick: Bool
  }

  /// The voices sounds take: quick sonar sounds ring on under the next ones.
  public static let voices = 4
  /// The least time between two sounds' starts.
  public static let run: TimeInterval = 0.25
  /// How soon a quick sonar sound starts after the one before started.
  public static let quickSonar: ClosedRange<TimeInterval> = 0.55...0.9
  /// How many quick sounds a run of them has, from a number at random (0 up to 1): mostly 2 or 3, sometimes 4 or 5. A
  /// sound at the natural pace follows each run, so it's never all quick.
  public static func quickRun(_ random: Double) -> Int {
    random < 0.35 ? 2 : random < 0.7 ? 3 : random < 0.85 ? 4 : 5
  }

  /// The nudges, at most: the playback rate by this share either way, and the level down by this many decibels.
  public static let nudge = (rate: 0.015, decibels: 1.0)
  public static let sonarNudge = (rate: 0.004, decibels: 1.2)

  /// The sounds waiting, each with when its label came or went.
  private var enters: [(sound: Sound, event: Event, at: TimeInterval)] = []
  private var leaves: [(sound: Sound, event: Event, at: TimeInterval)] = []
  /// The last sound started: when, when it finishes, its length, what it was, and for a ping when it has fallen 25 dB.
  private var last: (at: TimeInterval, finish: TimeInterval, length: TimeInterval, start: Start, trim: TimeInterval?)?
  /// What plays on each voice: its start, when it has finished, and what it is.
  private var playing: [Int: (at: TimeInterval, finish: TimeInterval, start: Start)] = [:]
  /// Whether a batch begins: none waited after the last start, so the next starts with an enter.
  private var batch = true
  /// Catching up: how many quick sounds are left in this run, and the next quick sonar sound's gap.
  private var quickLeft = 0
  private var quickGap: TimeInterval = 0.7
  /// Each sound's last version and nudge, never played twice in a row.
  private var lastVersion: [String: Int] = [:]
  private var lastNudge: [String: (rate: Double, decibels: Double)] = [:]
  /// A number from 0 up to 1 at random.
  private var random: () -> Double

  public init(random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
    self.random = random
  }

  /// How many sounds wait.
  public var waitingCount: Int { enters.count + leaves.count }

  /// Events' sounds, in the order they happened at `at`, every one kept.
  public mutating func add(_ sounds: [(Sound, Event)], at: TimeInterval = 0) {
    for (sound, event) in sounds {
      if event.enter { enters.append((sound, event, at)) } else { leaves.append((sound, event, at)) }
    }
  }

  /// Sounds with no reason, for the tests: each an enter for a label of its own, as it came.
  public mutating func add(_ sounds: [Sound]) {
    add(sounds.enumerated().map { ($1, Event(label: -1 - $0, enter: true)) })
  }

  /// Label `label`'s enter sound taken out while it waits: whether one was. Its label left before it played.
  public mutating func removeEnter(of label: Int) -> Bool {
    guard let k = enters.firstIndex(where: { $0.event.label == label }) else { return false }
    enters.remove(at: k)
    return true
  }

  /// Label `label`'s sonar ping cut short at `now`, if it still rings, its ending lasting `ending`: when it was the
  /// last to start, the next sound waits for the ending.
  public mutating func cut(_ label: Int, now: TimeInterval, ending: TimeInterval) -> Cut? {
    guard
      let (voice, ringing) = playing.first(where: {
        $0.value.start.event == Event(label: label, enter: true) && $0.value.start.sonar == .ping
          && now < $0.value.finish
      })
    else { return nil }
    playing[voice]?.finish = now + ending
    playing[voice]?.start.sonar = nil  // its ending plays: cut once
    let start = ringing.start
    if last?.start == start {
      last?.finish = now + ending
      last?.trim = nil
      quickLeft = 0  // the next waits for the ending, quick or not
    }
    return Cut(
      sound: start.sound, voice: voice, version: start.version, position: (now - ringing.at) * start.rate,
      rate: start.rate, quick: start.quick)
  }

  /// Nothing waiting (Peak sounds turned off, a replay begins).
  public mutating func clear() {
    enters = []
    leaves = []
    batch = true
    quickLeft = 0
  }

  /// The next to play: a batch starts with an enter, then the kinds alternate.
  private var upNext: (sound: Sound, event: Event, at: TimeInterval)? {
    let enterNext = batch || last?.start.event.enter != true
    if enterNext, let first = enters.first { return first }
    return leaves.first ?? enters.first
  }

  private mutating func takeNext() -> (sound: Sound, event: Event, at: TimeInterval)? {
    guard let next = upNext else { return nil }
    if next.event.enter { enters.removeFirst() } else { leaves.removeFirst() }
    return next
  }

  /// Whether the next sound plays quick: in a run of quick ones, the one before still playing.
  private var quickNext: Bool { quickLeft > 0 }

  /// When the next sound waiting may start, nil for none waiting.
  public var nextStart: TimeInterval? {
    guard let next = upNext else { return nil }
    guard let last else { return -.infinity }
    if quickNext {
      return next.sound.sonar != nil ? last.at + quickGap : last.at + max(Self.run, last.length / 2)
    }
    // Catching up after a run: a ping waiting for another starts as that one has fallen 25 dB, not rung down.
    if next.sound.sonar == .ping, last.start.sonar == .ping, let trim = last.trim {
      return max(last.at + Self.run, min(trim, last.finish))
    }
    return max(last.at + Self.run, last.finish)
  }

  /// A sound to start at once, jumping the queue (a label added or taken away by hand): the sounds waiting carry on
  /// after it at the natural pace, the next when it has finished.
  public mutating func startNow(_ sound: Sound, enter: Bool, at now: TimeInterval) -> Start {
    begin(sound, Event(label: Self.byHand, enter: enter), at: now, quick: false)
  }

  /// The label a sound for a label added or taken away by hand is for: none of `NewLabels`'.
  public static let byHand = 0

  /// The sound to start by `now`, if one is due, on its voice. A sound plays only if its reason still holds (`holds`);
  /// one that doesn't is left out, and leaves no gap: the next takes its time from the last that played.
  public mutating func start(now: TimeInterval, holds: (Event) -> Bool = { _ in true }) -> Turn {
    var turn = Turn()
    while let due = nextStart, due <= now + 0.001 {
      let quick = quickNext && (last.map { now < $0.finish } ?? false)
      guard let (sound, event, _) = takeNext() else { break }
      batch = false
      guard holds(event) else {
        turn.dropped.append(event)
        if waitingCount == 0 { batch = true }
        continue
      }
      turn.start = begin(sound, event, at: now, quick: quick)
      break
    }
    return turn
  }

  /// The enter sound playing at `now` that started last (not yet rung down, for a sonar ping; not ended, for another):
  /// when it started, and what. Nil for none playing.
  public func enterPlaying(at now: TimeInterval) -> (at: TimeInterval, start: Start)? {
    playing.values.filter { $0.start.event.enter && now < $0.finish }.max { $0.at < $1.at }.map { ($0.at, $0.start) }
  }

  /// A sound to start at once beside the queue, on `voice`, leaving its order and pace alone (a group's leave sound),
  /// its version and nudge picked as the queue's are: and when it has finished.
  public mutating func startAside(_ sound: Sound, event: Event, voice: Int, at now: TimeInterval) -> (
    start: Start, finish: TimeInterval
  ) {
    let (version, nudge) = pick(sound)
    let start = Start(
      sound: sound.name, event: event, sonar: sound.sonar, voice: voice, version: version, rate: nudge.rate,
      decibels: nudge.decibels)
    let finish = sound.finishes.isEmpty ? 0 : sound.finishes[min(version, sound.finishes.count - 1)]
    return (start, now + max(finish / nudge.rate, Self.run))
  }

  /// A version of `sound` at random, never the one just played, and a nudge in pitch and level, never the last.
  private mutating func pick(_ sound: Sound) -> (version: Int, nudge: (rate: Double, decibels: Double)) {
    let versions = max(sound.durations.count, 1)
    var version = Int(random() * Double(versions)) % versions
    if versions > 1, version == lastVersion[sound.name] {
      version = (version + 1 + Int(random() * Double(versions - 1)) % (versions - 1)) % versions
    }
    lastVersion[sound.name] = version
    let most = sound.sonar == nil ? Self.nudge : Self.sonarNudge
    var nudge = (rate: 1 + (random() * 2 - 1) * most.rate, decibels: -random() * most.decibels)
    if let before = lastNudge[sound.name], before == nudge { nudge.rate = before.rate == 1 ? 1 + most.rate / 2 : 1 }
    lastNudge[sound.name] = nudge
    return (version, nudge)
  }

  private mutating func begin(_ sound: Sound, _ event: Event, at now: TimeInterval, quick: Bool) -> Start {
    let (version, nudge) = pick(sound)
    // Every return at one level, in a run or on its own.
    let decibels = nudge.decibels
    // A free voice, else the one that started first.
    playing = playing.filter { now < $0.value.at + 4 }
    let voice =
      (0..<Self.voices).first { playing[$0] == nil || now >= playing[$0]!.finish && $0 != last?.start.voice }
      ?? playing.min { $0.value.at < $1.value.at }!.key
    let start = Start(
      sound: sound.name, event: event, sonar: sound.sonar, voice: voice, version: version, rate: nudge.rate,
      decibels: decibels, quick: quick)
    let finishes = quick ? (sound.quickFinishes ?? sound.finishes) : sound.finishes
    let finish = finishes.isEmpty ? 0 : finishes[min(version, finishes.count - 1)]
    let length = sound.durations.isEmpty ? 0 : sound.durations[min(version, sound.durations.count - 1)]
    let trim = sound.trims.flatMap { $0.isEmpty ? nil : now + $0[min(version, $0.count - 1)] / nudge.rate }
    last = (now, now + finish / nudge.rate, length / nudge.rate, start, trim)
    playing[voice] = (now, now + finish / nudge.rate, start)
    // Catching up, as each sound starts: after one at the natural pace, a run of quick ones for any that come to wait.
    quickLeft = quick ? quickLeft - 1 : Self.quickRun(random())
    quickGap = Self.quickSonar.lowerBound + random() * (Self.quickSonar.upperBound - Self.quickSonar.lowerBound)
    if waitingCount == 0 { batch = true }
    return start
  }
}

/// The sounds Settings › Peak Sounds offers, as `Resources/Sounds/sounds.json` lists them: the Mac's own, played by
/// name, and the app's own files, each offered for entering, leaving or both.
public struct PeakSoundList: Decodable, Sendable {
  public enum Role: String, Decodable, Sendable {
    case enter
    case leave
  }

  /// The sonar sounds, spaced as sonar is heard (`PeakSoundQueue.gap`).
  public enum Sonar: String, Decodable, Sendable {
    case ping
    case `return`
  }

  public struct Sound: Decodable, Hashable, Sendable {
    public var name: String
    /// The Mac's own sound's name, for one of the Mac's.
    public var system: String?
    /// The file's name in the app's Resources/Sounds, for one of the app's own.
    public var file: String?
    /// Versions of it played in turn at random, files in Resources/Sounds, in place of `file`.
    public var versions: [String]?
    /// A sonar ping or its return.
    public var sonar: Sonar?
    /// The group it's listed under (the Mac's, "Mac Sounds"); none for the sonar sounds, listed first.
    public var group: String?
    public var roles: [Role]
    public var author: String?
    public var source: String?
    public var url: String?
    public var licence: String?
    /// The gain, in dB, that evens its loudness with the others' (at most -20 LUFS, its loudest moment, and never over
    /// -1 dBTP), the sonar's among themselves (-10 LUFS, over all their versions): its file as it plays at 10. None for
    /// 0. The returns' files are about 20 dB quieter than the pings'.
    public var gain: Double?
  }

  public var sounds: [Sound]

  public init(sounds: [Sound]) { self.sounds = sounds }

  public init(contentsOf url: URL) throws {
    self = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
  }

  /// The sounds offered for `role`: the Mac's, then the app's own, each in the list's order.
  public func offered(for role: Role) -> (mac: [Sound], own: [Sound]) {
    let all = sounds.filter { $0.roles.contains(role) }
    return (all.filter { $0.system != nil }, all.filter { $0.system == nil })
  }

  public func sound(named name: String) -> Sound? { sounds.first { $0.name == name } }

  /// A part of a list of sounds: its header (none for the first), and its sounds' names, in order.
  public struct Section: Equatable, Sendable {
    public var header: String?
    public var names: [String]
  }

  /// The sonar's sounds for `role`, in the list's order: its pings to enter, its returns to leave. Settings lists them
  /// first.
  public func sonar(for role: Role) -> [String] {
    sounds.filter { $0.sonar != nil && $0.roles.contains(role) }.map(\.name)
  }

  /// The other sounds for `role`, as Settings lists them after the sonar's: the app's own in their groups, in the
  /// list's order, then the Mac's, by name, under "Mac Sounds".
  public func sections(for role: Role) -> [Section] {
    let all = sounds.filter { $0.roles.contains(role) && $0.sonar == nil }
    var sections: [Section] = []
    for sound in all where sound.system == nil {
      let group = sound.group ?? ""
      if sections.last?.header == group { sections[sections.count - 1].names.append(sound.name) } else {
        sections.append(Section(header: group, names: [sound.name]))
      }
    }
    let mac = all.filter { $0.system != nil }.map(\.name).sorted()
    if !mac.isEmpty { sections.append(Section(header: "Mac Sounds", names: mac)) }
    return sections.filter { !$0.names.isEmpty }
  }
}

/// Settings › Peaks › Sounds up to 1.8.0's pop-ups: sonar, its ping and return a matched pair, or other sounds chosen
/// for each part. Kept to move a choice of then across (`Preferences.migrateSounds`).
public enum PeakSoundKind: String, CaseIterable, Sendable {
  case sonar
  case other

  public var name: String { self == .sonar ? "Sonar" : "Other" }
}

/// The sonar's types (Settings › Peaks › Sonar up to 1.8.0's pop-ups), each a ping and the return made for it.
public enum SonarType: String, CaseIterable, Sendable {
  case standard
  case deepWater
  case shortPulse

  public var name: String {
    switch self {
    case .standard: "Standard"
    case .deepWater: "Deep Water"
    case .shortPulse: "Short Pulse"
    }
  }

  /// Its ping, the enter sound, and its return, the leave sound, by their names in the sounds' list.
  public var ping: String {
    switch self {
    case .standard: "Sonar"
    case .deepWater: "Sonar Deep Water"
    case .shortPulse: "Sonar Short Pulse"
    }
  }

  public var returnSound: String { self == .deepWater ? "Sonar Abyss" : "Sonar Return" }
}

/// How loud the peaks' sounds play, apart from the Mac's own volume: Settings › Peak Sounds › Enter volume and Leave
/// volume, each a step from 1 to 10. 10 plays the sound as its file is, evened with the others (`Sound.gain`, the
/// sonar's among themselves), and each step down is 5 dB quieter, so 1 is 45 dB under it. Before, a step set where
/// every sound peaked, the quiet ones raised to it.
public enum PeakSoundLevel {
  public static let steps = 1...10
  /// Each part's step to begin with: a sonar ping at about -50 LUFS, and a sonar return 5 dB under it. Up to build
  /// 1057 they were 7 and 3, which a Volume moved across still gets (`PeakSoundVolume.steps`).
  public static let enter = 5
  public static let leave = 1

  /// The gain, in dB, a sound plays at at `step`: 0 at 10, 5 dB less a step.
  public static func gain(_ step: Int) -> Double { -5 * Double(10 - min(max(step, 1), 10)) }
}

/// The one Volume of before the sliders: High, Medium or Low. Moved across to them (`steps`) once.
public enum PeakSoundVolume: String, CaseIterable, Sendable {
  case low
  case medium
  case high

  /// The sliders' steps each comes to, whichever it was: the steps they began at when it was moved across, 7 and 3,
  /// kept so a move written now is the one written then, whatever `PeakSoundLevel`'s defaults become.
  public var steps: (enter: Int, leave: Int) { (7, 3) }
}
