import Foundation

/// The tinySA's markers as its own list gives them, for the side list's tinySA Markers rows: whichever markers are on
/// (the app's, the person's, a measurement's), each with the level the tinySA shows for it.
///
/// `marker` lists a line a marker that's on: "1 233 919149000 -5.39e+01", its number, its point, its hertz and its
/// level. The level is the marker's own trace at its point, in the tinySA's unit (firmware v1.4-345, main.c
/// `cmd_marker`, plot.c `marker_to_value`), what its readout shows but for a delta marker, whose readout is the
/// difference. The command runs in the tinySA's shell thread, so it cuts no sweep.
public struct ListedMarkers: Equatable, Sendable {
  /// A marker as the list gives it.
  public struct Marker: Equatable, Sendable {
    public var number: Int
    public var point: Int
    public var frequency: Int64
    public var level: Double

    public init(number: Int, point: Int, frequency: Int64, level: Double) {
      self.number = number
      self.point = point
      self.frequency = frequency
      self.level = level
    }
  }

  /// How long a list stands for the markers as they are: a few of its 2-second askings, a slow sweep's wait included.
  public static let fresh: TimeInterval = 10

  /// The markers a `marker` reply lists; nil for one with any other line in it (a refusal, a usage).
  public static func markers(in reply: String) -> [Marker]? {
    var markers: [Marker] = []
    for line in reply.split(whereSeparator: \.isNewline) {
      let words = line.split(whereSeparator: \.isWhitespace)
      guard !words.isEmpty else { continue }
      guard words.count >= 4, let n = Int(words[0]), (1...AnalyzerMarkers.count).contains(n),
        let point = Int(words[1]), point >= 0, let hertz = Int64(words[2]), let level = Double(words[3]),
        level.isFinite
      else { return nil }
      markers.append(Marker(number: n, point: point, frequency: hertz, level: level))
    }
    return markers
  }

  /// The latest list, and when it was asked for.
  public private(set) var markers: [Marker] = []
  public private(set) var at: Date?
  /// Since when each marker has been on, as the lists saw it, by number.
  private var since: [Int: Date] = [:]

  public init() {}

  /// A `marker` reply asked for at `asked`: kept unless a list asked for later already is. Whether it was a list.
  @discardableResult
  public mutating func listed(_ reply: String, asked: Date) -> Bool {
    guard let markers = Self.markers(in: reply) else { return false }
    if let at, at > asked { return true }
    let on = Set(markers.map(\.number))
    since = since.filter { on.contains($0.key) }
    for n in on where since[n] == nil { since[n] = asked }
    self.markers = markers
    at = asked
    return true
  }

  /// The markers as the side list has them at `now`, numbered as the tinySA numbers them, each at its listed frequency
  /// and level. Its time is the app's own for a marker it placed (`placed`, its frequency within `near` hertz of the
  /// list's), else when the lists first showed it on. A marker whose frequency is outside the span (`within`, its start
  /// and stop, a `step` either side) isn't the span's: on a tinySA Ultra+ ZS406 on v1.4-345 one was listed at 887.42 MHz
  /// over 902–928 MHz. Nil while no list is fresher than `fresh`.
  public func readings(
    at now: Date, placed: [PeakLog.MarkerReading]?, near: Int64, within span: (start: Int64, stop: Int64)? = nil,
    step: Double = 0
  ) -> [PeakLog.MarkerReading]? {
    guard let at, now.timeIntervalSince(at) < Self.fresh else { return nil }
    let slack = Int64(step.rounded(.up))
    let shown = markers.filter { marker in
      span.map { marker.frequency >= $0.start - slack && marker.frequency <= $0.stop + slack } ?? true
    }
    return shown.map { marker in
      let own = placed?.first { $0.number == marker.number && abs($0.frequency - marker.frequency) <= near }
      return PeakLog.MarkerReading(
        number: marker.number, frequency: marker.frequency, level: marker.level,
        time: own?.time ?? since[marker.number] ?? at)
    }
  }
}
