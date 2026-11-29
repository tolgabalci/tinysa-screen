import Foundation

/// The sweeps the live screen shows: a tinySA draws each sweep as a burst of regions over its graph, then measures the
/// next one, drawing nothing there for about half a second. A burst's start is when the sweep ended (the analyzer draws
/// once it has its levels), its end when the drawing was done and the next sweep began. Regions outside the graph (the
/// battery, the clock in the status column) aren't sweeps and don't count.
public struct Bursts: Equatable, Sendable {
  /// Regions further apart than this: the burst before is over (within one they come milliseconds apart, a big
  /// waterfall's scroll leaving tens of milliseconds).
  public static let gap: TimeInterval = 0.1

  public struct Burst: Equatable, Sendable {
    public var start: Date
    public var end: Date
  }

  /// Bursts drawn whole so far, the latest of them, and the one before it.
  public private(set) var count = 0
  public private(set) var last: Burst?
  public private(set) var before: Burst?
  private var current: Burst?

  public init() {}

  /// A region of the graph drawn at `time`.
  public mutating func region(at time: Date) {
    if var burst = current, time.timeIntervalSince(burst.end) < Self.gap {
      burst.end = time
      current = burst
      return
    }
    close()
    current = Burst(start: time, end: time)
  }

  /// Time going by: a burst with no region for `gap` is over.
  public mutating func tick(_ now: Date) {
    if let burst = current, now.timeIntervalSince(burst.end) >= Self.gap { close() }
  }

  /// A burst being drawn now.
  public var drawing: Bool { current != nil }

  /// When the burst being drawn now began. One drawn for seconds is no sweep: a paused analyzer redraws its graph
  /// without end, and a very fast one's sweeps run together.
  public var drawingSince: Date? { current?.start }

  private mutating func close() {
    guard let burst = current else { return }
    before = last
    last = burst
    count += 1
    current = nil
  }
}

/// A command's reply read from the live screen's text: its echo, then the reply up to the console's prompt. Text from
/// before the echo (a tap's echo, a prompt left over) is passed over.
public struct LiveReply: Equatable, Sendable {
  public let command: String
  private var text = ""

  public init(command: String) {
    self.command = command
  }

  /// Text from the stream, as it comes; the reply once it's whole (without its echo, its prompt, or "\r").
  public mutating func add(_ piece: String) -> String? {
    text += piece
    guard let echo = text.range(of: command + "\r\n") ?? text.range(of: command + "\n"),
      let prompt = text.range(of: "ch> ", range: echo.upperBound..<text.endIndex)
    else { return nil }
    return String(text[echo.upperBound..<prompt.lowerBound]).replacingOccurrences(of: "\r", with: "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
