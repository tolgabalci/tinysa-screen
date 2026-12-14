import Foundation

/// When and how the peaks' sounds play (Settings › Peaks › Peak sounds): every label that comes gives its enter sound
/// and every one that goes its leave sound, in the order they happened, a picture's enters before its leaves. None is
/// cut short or left out for another, but a busy screen keeps at most `mostWaiting` waiting.
///
/// - A sound starts no sooner than `run` after the one before started, so a burst plays as a quick run, and sounds
///   overlap freely, `voices` at most: one more stops the one that started first. Each one playing makes a new one 2 dB
///   softer (`softer`), and each play is nudged in pitch and level at random, never as the last.
/// - Two sonar sounds in a row are spaced as sonar is heard, a ping's echo given its time (`gap`), and each rings out
///   with no softening. Each plays one of its versions at random, never the one just played, nudged a little.
///
/// The model plays nothing itself: the app starts what `start(now:)` gives, on the voice it names, and asks again at
/// `nextStart`.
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

  /// A sound to start now: on `voice` (0 to `voices` − 1, stopping whatever plays there), which version, at what
  /// playback rate (its pitch) and how many decibels under its level.
  public struct Start: Equatable, Sendable {
    public var sound: String
    public var voice: Int
    public var version: Int
    public var rate: Double
    public var decibels: Double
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

  private var waiting: [Sound] = []
  /// The last sound started, and when.
  private var last: (sound: Sound, at: TimeInterval)?
  /// What plays on each voice: its start, and when it ends.
  private var playing: [Int: (at: TimeInterval, until: TimeInterval)] = [:]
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

  /// Events' sounds, in the order they happened: kept while fewer than `mostWaiting` wait, else left out.
  public mutating func add(_ sounds: [Sound]) {
    for sound in sounds where waiting.count < Self.mostWaiting { waiting.append(sound) }
  }

  /// Nothing waiting (Peak sounds turned off, a replay begins).
  public mutating func clear() { waiting = [] }

  /// When the next sound waiting may start, nil for none waiting.
  public var nextStart: TimeInterval? {
    guard let next = waiting.first else { return nil }
    guard let last else { return -.infinity }
    if let a = last.sound.sonar, let b = next.sonar { return last.at + Self.gap(a, b) }
    return last.at + Self.run
  }

  /// The sound to start by `now`, if one is due, on its voice. One late (a timer's lag) starts now, and the next is
  /// spaced from it.
  public mutating func start(now: TimeInterval) -> Start? {
    guard let due = nextStart, due <= now + 0.001 else { return nil }
    return begin(waiting.removeFirst(), at: now)
  }

  private mutating func begin(_ sound: Sound, at now: TimeInterval) -> Start {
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
    // Sonar rings out as it is; the others play softer for each sound playing.
    let decibels = nudge.decibels - (sound.sonar == nil ? Self.softer * Double(others) : 0)
    let length = sound.durations.isEmpty ? 0 : sound.durations[version]
    playing[voice] = (now, now + length / nudge.rate)
    last = (sound, now)
    return Start(sound: sound.name, voice: voice, version: version, rate: nudge.rate, decibels: decibels)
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
    return (all.filter { $0.system != nil }, all.filter { $0.file != nil })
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
