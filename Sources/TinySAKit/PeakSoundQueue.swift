import Foundation

/// When and how the peaks' sounds play (Settings › Peaks › Peak sounds): every label that comes gives its enter sound
/// and every one that goes its leave sound, in the order they happened, a picture's enters before its leaves, the
/// labels on the graph alone (`NewLabels`), never the side list's rows. None is cut short for another, but a busy
/// screen keeps at most `mostWaiting` waiting, and a sound plays only if its reason holds at its turn: a label that
/// came and went before its sound played gets neither.
///
/// - A sound starts no sooner than `run` after the one before started, so a burst plays as a quick run, and sounds
///   overlap freely, `voices` at most: one more stops the one that started first. Each one playing makes a new one 2 dB
///   softer (`softer`), and each play is nudged in pitch and level at random, never as the last.
/// - Two sonar sounds in a row are spaced as sonar is heard, a ping's echo given its time (`gap`), and each rings out
///   with no softening. Each plays one of its versions at random, never the one just played, nudged a little. A return
///   alone plays at half (`lone`). A ping whose label goes while it rings is cut short with an ending (`cut`), which is
///   that label's leave.
///
public struct PeakSoundQueue {
  /// A sound to play: its name, whether it's a sonar sound, and how long each of its versions lasts.
  public struct Sound: Hashable, Sendable {
    public var name: String
    public var sonar: PeakSoundList.Sonar?
    public var durations: [TimeInterval]

    public init(name: String, sonar: PeakSoundList.Sonar? = nil, durations: [TimeInterval]) {
      self.name = name
      self.sonar = sonar
      self.durations = durations
    }
  }

  /// What a sound is for: label `label` (`NewLabels`' own number) came, or went.
  public struct Event: Hashable, Sendable {
    public var label: Int
    public var enter: Bool

    public init(label: Int, enter: Bool) {
      self.label = label
      self.enter = enter
    }
  }

  /// A sound to start now: on `voice` (0 to `voices` − 1, stopping whatever plays there), which version, at what
  /// playback rate (its pitch) and how many decibels under its level, and what for.
  public struct Start: Equatable, Sendable {
    public var sound: String
    public var event: Event
    public var sonar: PeakSoundList.Sonar?
    public var voice: Int
    public var version: Int
    public var rate: Double
    public var decibels: Double
  }

  /// A queue's turn: the sound started, if one was due and its reason held, and the sounds left out at their turn as
  /// their reason had gone.
  public struct Turn: Equatable, Sendable {
    public var start: Start?
    public var dropped: [Event] = []
  }

  /// A ping cut short as its label went: the voice it plays on, how far into its version it is, in the file's own
  /// seconds, and which version at what rate.
  public struct Cut: Equatable, Sendable {
    public var sound: String
    public var voice: Int
    public var version: Int
    public var position: TimeInterval
    public var rate: Double
  }

  /// The most sounds waiting: past them, events add none until the queue catches up. A hopping reader gives many a
  /// minute, and the sonar's spacing would fall far behind.
  public static let mostWaiting = 4
  /// The most sounds playing at once.
  public static let voices = 4
  /// The least time between two sounds' starts, sonar apart.
  public static let run: TimeInterval = 0.25
  /// How much softer a sound plays for each one already playing.
  public static let softer = 2.0
  /// The nudges, at most: the playback rate by this share either way, and the level down by this many decibels.
  public static let nudge = (rate: 0.015, decibels: 1.0)
  public static let sonarNudge = (rate: 0.004, decibels: 1.2)
  /// A sonar return played alone, with no sound ringing or waiting: at half (−6 dB).
  public static let lone = 20 * log10(0.5)

  /// The time from one sonar sound's start to the next's, as sonar is heard: a ping to a ping 2 s, a ping to its
  /// return 1.1 s, a return to a ping 1.6 s, a return to a return 1.5 s.
  public static func gap(_ from: PeakSoundList.Sonar, _ to: PeakSoundList.Sonar) -> TimeInterval {
    switch (from, to) {
    case (.ping, .ping): 2.0
    case (.ping, .return): 1.1
    case (.return, .ping): 1.6
    case (.return, .return): 1.5
    }
  }

  private var waiting: [(sound: Sound, event: Event)] = []
  /// The last sound started, and when.
  private var last: (sound: Sound, at: TimeInterval)?
  /// What plays on each voice: its start, when it ends, and what it is.
  private var playing: [Int: (at: TimeInterval, until: TimeInterval, start: Start)] = [:]
  /// Each sound's last version and nudge, never played twice in a row.
  private var lastVersion: [String: Int] = [:]
  private var lastNudge: [String: (rate: Double, decibels: Double)] = [:]
  /// A number from 0 up to 1 at random.
  private var random: () -> Double

  public init(random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
    self.random = random
  }

  /// How many sounds wait.
  public var waitingCount: Int { waiting.count }

  /// Events' sounds, in the order they happened: kept while fewer than `mostWaiting` wait, else left out. The events
  /// left out.
  @discardableResult
  public mutating func add(_ sounds: [(Sound, Event)]) -> [Event] {
    var out: [Event] = []
    for (sound, event) in sounds {
      if waiting.count < Self.mostWaiting { waiting.append((sound, event)) } else { out.append(event) }
    }
    return out
  }

  /// Sounds with no reason, for the tests: each for a label of its own, as it came.
  public mutating func add(_ sounds: [Sound]) {
    add(sounds.enumerated().map { ($1, Event(label: -1 - $0, enter: true)) })
  }

  /// Label `label`'s enter sound taken out while it waits: whether one was. Its label went before it played.
  public mutating func removeEnter(of label: Int) -> Bool {
    guard let k = waiting.firstIndex(where: { $0.event == Event(label: label, enter: true) }) else { return false }
    waiting.remove(at: k)
    return true
  }

  /// Label `label`'s sonar ping cut short at `now`, if it's still ringing, its ending lasting `ending`: the next sound
  /// keeps its time, counted from the ping's start.
  public mutating func cut(_ label: Int, now: TimeInterval, ending: TimeInterval) -> Cut? {
    guard
      let (voice, ringing) = playing.first(where: {
        $0.value.start.event == Event(label: label, enter: true) && $0.value.start.sonar == .ping
          && $0.value.until > now
      })
    else { return nil }
    playing[voice]?.until = now + ending
    playing[voice]?.start.sonar = nil  // its ending plays: cut once
    let start = ringing.start
    return Cut(
      sound: start.sound, voice: voice, version: start.version, position: (now - ringing.at) * start.rate,
      rate: start.rate)
  }

  /// Nothing waiting (Peak sounds turned off, a replay begins).
  public mutating func clear() { waiting = [] }

  /// When the next sound waiting may start, nil for none waiting.
  public var nextStart: TimeInterval? {
    guard let next = waiting.first?.sound else { return nil }
    guard let last else { return -.infinity }
    if let a = last.sound.sonar, let b = next.sonar { return last.at + Self.gap(a, b) }
    return last.at + Self.run
  }

  /// The sound to start by `now`, if one is due, on its voice. One late (a timer's lag) starts now, and the next is
  /// spaced from it. A sound plays only if its reason still holds (`holds`: an enter while its label shows, a leave
  /// while its label is still gone); one that doesn't is left out, and leaves no gap: the next takes its time from the
  /// last that played.
  public mutating func start(now: TimeInterval, holds: (Event) -> Bool = { _ in true }) -> Turn {
    var turn = Turn()
    while let due = nextStart, due <= now + 0.001 {
      let (sound, event) = waiting.removeFirst()
      guard holds(event) else {
        turn.dropped.append(event)
        continue
      }
      turn.start = begin(sound, event, at: now)
      break
    }
    return turn
  }

  private mutating func begin(_ sound: Sound, _ event: Event, at now: TimeInterval) -> Start {
    playing = playing.filter { $0.value.until > now }
    // A free voice, or the one that started first.
    let voice =
      (0..<Self.voices).first { playing[$0] == nil }
      ?? playing.min { $0.value.at < $1.value.at }!.key
    playing[voice] = nil
    let others = playing.count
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
    // Sonar rings out as it is, a return alone (none ringing, none waiting) at half; the others play softer for each
    // sound playing.
    var decibels = nudge.decibels - (sound.sonar == nil ? Self.softer * Double(others) : 0)
    if sound.sonar == .return, others == 0, waiting.isEmpty { decibels += Self.lone }
    let length = sound.durations.isEmpty ? 0 : sound.durations[version]
    let start = Start(
      sound: sound.name, event: event, sonar: sound.sonar, voice: voice, version: version, rate: nudge.rate,
      decibels: decibels)
    playing[voice] = (now, now + length / nudge.rate, start)
    last = (sound, now)
    return start
  }
}

/// The sounds Settings › Peaks offers, as `Resources/Sounds/sounds.json` lists them: the Mac's own, played by name,
/// and the app's own files, each offered for entering, leaving or both.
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
    public var roles: [Role]
    public var author: String?
    public var source: String?
    public var url: String?
    public var licence: String?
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
}

/// How loud the peaks' sounds play, apart from the Mac's own volume: the player's volume.
public enum PeakSoundVolume: String, CaseIterable, Sendable {
  case low
  case medium
  case high

  public var name: String {
    switch self {
    case .low: "Low"
    case .medium: "Medium"
    case .high: "High"
    }
  }

  /// The player's volume, from 0 to 1: about 16 dB under High for Low, and 8 dB under it for Medium.
  public var level: Float {
    switch self {
    case .low: 0.16
    case .medium: 0.4
    case .high: 1
    }
  }
}
