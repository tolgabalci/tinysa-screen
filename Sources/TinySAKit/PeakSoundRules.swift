import Foundation

/// When the peaks' sounds play (Settings › Peaks › Peak enter sound and Peak leave sound): one sound a picture, the
/// enter sound for labels that came and the leave sound for labels gone (`NewLabels`). The enter sound always wins: a
/// picture with both plays the enter sound, a leave never cuts an enter that's playing, and an enter cuts a leave. A
/// sound cuts one of its own kind that's playing and plays again from its start.
public struct PeakSoundRules: Sendable {
  public enum Sound: Hashable, Sendable {
    case enter
    case leave
  }

  /// What plays now, and until when.
  private var playing: (sound: Sound, until: TimeInterval)?

  public init() {}

  /// What a picture plays, if anything, the one playing stopped for it: `entered`, labels came on it; `left`, labels
  /// went for good. `enter` and `leave`: how long each chosen sound plays, nil where none is chosen. `now`: seconds,
  /// on any steady clock.
  public mutating func next(
    entered: Bool, left: Bool, enter: TimeInterval?, leave: TimeInterval?, now: TimeInterval
  ) -> Sound? {
    if let playing, now >= playing.until { self.playing = nil }
    if entered, let enter {
      playing = (.enter, now + enter)
      return .enter
    }
    // With no enter sound chosen, a picture's leave sounds as if none had come.
    guard left, let leave, playing?.sound != .enter else { return nil }
    playing = (.leave, now + leave)
    return .leave
  }
}

/// The sounds Settings › Peaks offers, as `Resources/Sounds/sounds.json` lists them: the Mac's own, played by name,
/// and the app's own files, each offered for entering, leaving or both.
public struct PeakSoundList: Decodable, Sendable {
  public enum Role: String, Decodable, Sendable {
    case enter
    case leave
  }

  public struct Sound: Decodable, Hashable, Sendable {
    public var name: String
    /// The Mac's own sound's name, for one of the Mac's.
    public var system: String?
    /// The file's name in the app's Resources/Sounds, for one of the app's own.
    public var file: String?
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
