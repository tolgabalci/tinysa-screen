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
    /// Begun with no pause after the one before (the two read back to back): the time from that one's start to this
    /// one's isn't a sweep's.
    public var backToBack = false
  }

  /// Bursts drawn whole so far, the latest of them, and the one before it.
  public private(set) var count = 0
  public private(set) var last: Burst?
  public private(set) var before: Burst?
  private var current: Burst?
  /// The latest times from one burst's start to the next's.
  private var intervals: [TimeInterval] = []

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

  /// A region of the graph drawn at `time` that continues the drawing before (`continuing`: too soon after it for a
  /// sweep to have been measured, and not where a sweep's drawing begins): it's that drawing's, though a pause closed it
  /// a moment ago (the Mac held up reading the stream, the analyzer waiting on USB meanwhile). The burst opens again,
  /// counted and timed as if it had never closed.
  public mutating func region(at time: Date, continuing: Bool) {
    guard continuing else { return region(at: time) }
    if var burst = current {
      burst.end = time
      current = burst
      return
    }
    guard var burst = last else { return region(at: time) }
    // The time from the one before it, taken back until it closes again. One read back to back gave none as it closed:
    // the latest time kept is then an earlier sweep's, and stays.
    if before != nil, !burst.backToBack, !intervals.isEmpty { intervals.removeLast() }
    last = before
    before = nil
    count -= 1
    burst.end = time
    current = burst
  }

  /// As `region(at:continuing:)`, and `opens`: the region is where a sweep's drawing begins (the graph's first cell),
  /// so a new burst begins with it even with no pause before it. Drawings the Mac kept for a reader held up (its USB
  /// driver's buffer) come back to back, read at once: by time alone, two sweeps would be taken for one.
  public mutating func region(at time: Date, continuing: Bool, opens: Bool) {
    if opens, let burst = current, time.timeIntervalSince(burst.end) < Self.gap {
      close()
      current = Burst(start: time, end: time, backToBack: true)
      return
    }
    region(at: time, continuing: continuing)
  }

  /// Time going by: a burst with no region for `gap` is over.
  public mutating func tick(_ now: Date) {
    if let burst = current, now.timeIntervalSince(burst.end) >= Self.gap { close() }
  }

  /// A burst being drawn now.
  public var drawing: Bool { current != nil }

  /// When the burst being drawn now began.
  public var drawingSince: Date? { current?.start }

  /// Bursts begun so far, the one being drawn among them: its number, which `count` reaches once it's over.
  public var started: Int { count + (drawing ? 1 : 0) }

  /// The analyzer's settings changed (a span, a sweep time): how long a sweep takes is learned afresh.
  public mutating func settingsChanged() { intervals.removeAll() }

  /// How long a sweep takes, as drawn: the shortest of the latest times from one to the next (one with the live
  /// screen off between them is longer, not shorter). Nil before two.
  public var sweepTime: TimeInterval? { intervals.min() }

  /// Drawn for longer than a sweep's drawing takes (a fraction of a second, a big waterfall's scroll with it): no
  /// sweep, but sweeps too fast to tell apart, or a redraw without end.
  public static let endlessDrawing: TimeInterval = 3

  public func endless(now: Date = Date()) -> Bool {
    drawingSince.map { now.timeIntervalSince($0) > Self.endlessDrawing } ?? false
  }

  /// No sweep drawn for three sweeps' time (3 s at least; 5 s while how long one takes isn't known yet), waiting from
  /// `start`: a paused analyzer draws nothing in its graph.
  public func quiet(since start: Date, now: Date = Date()) -> Bool {
    guard !drawing else { return false }
    let limit = sweepTime.map { max(3, 3 * $0) } ?? 5
    return now.timeIntervalSince(max(last?.end ?? start, start)) > limit
  }

  private mutating func close() {
    guard let burst = current else { return }
    if let last, !burst.backToBack {
      intervals.append(burst.start.timeIntervalSince(last.start))
      if intervals.count > 4 { intervals.removeFirst() }
    }
    before = last
    last = burst
    count += 1
    current = nil
  }
}

/// A command's reply read from the live screen's text: its echo, then the reply up to the console's prompt. Text from
/// before the echo (a tap's echo, a prompt left over) is passed over.
///
/// A command the analyzer's sweep thread runs, sent while a sweep is drawn, comes back without its echo: firmware
/// v1.4-333 drops what its shell echoes while its USB output is full of the drawing (as measured: none of the
/// echo's characters, anywhere), and the reply comes once the drawing is over, the prompt after it. Made as it's sent
/// (`echoOptional`), the text from then up to the prompt is its reply, any of the echo's first characters that got
/// through left out.
public struct LiveReply: Equatable, Sendable {
  public let command: String
  public let echoOptional: Bool
  private var text = ""

  public init(command: String, echoOptional: Bool = false) {
    self.command = command
    self.echoOptional = echoOptional
  }

  /// The text taken so far (for a log, when the reply never came whole).
  public var received: String { text }

  /// Text from the stream, as it comes; the reply once it's whole (without its echo, its prompt, or "\r").
  public mutating func add(_ piece: String) -> String? {
    text += piece
    if let echo = text.range(of: command + "\r\n") ?? text.range(of: command + "\n") {
      guard let prompt = text.range(of: "ch> ", range: echo.upperBound..<text.endIndex) else { return nil }
      return Self.clean(text[echo.upperBound..<prompt.lowerBound])
    }
    guard echoOptional, let prompt = text.range(of: "ch> ") else { return nil }
    var reply = text[..<prompt.lowerBound]
    let echo = command + "\r\n"
    if let got = (1..<echo.count).reversed().first(where: { reply.hasPrefix(echo.prefix($0)) }) {
      reply = reply.dropFirst(got)
    }
    return Self.clean(reply)
  }

  private static func clean(_ text: Substring) -> String {
    String(text).replacingOccurrences(of: "\r", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
