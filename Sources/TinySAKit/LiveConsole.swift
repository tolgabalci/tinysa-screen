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
///
/// Several lines sent together (the app's own for the sweep thread, `Session.between`: `command` holds them joined by
/// "\r") are whole once each has its prompt: the shell reads the next only once the one before is done, so the first's
/// echo alone can be lost in the drawing (`replies` splits them).
public struct LiveReply: Equatable, Sendable {
  public let command: String
  public let echoOptional: Bool
  private var text = ""
  /// The lines sent, one or more.
  private let lines: [String]
  /// The text taken so far as bytes, and what's been found in it: the echo with "\r\n" and with "\n" alone (where
  /// each begins), how far each was looked for, and how far the prompt was looked for after `promptFrom`. Each piece
  /// is looked through once, with a few bytes before it for an echo or a prompt cut in two: looked for again in the
  /// whole text as each piece came, a program's `data` read, hundreds of lines a sweep, took 1.5% of a core (1.8.0).
  private var bytes: [UInt8] = []
  private let echoes: (crlf: [UInt8], lf: [UInt8])
  private var echoAt: (crlf: Int?, lf: Int?) = (nil, nil)
  private var echoLooked = 0
  private var promptFrom = -1
  private var promptLooked = 0
  private static let prompt = Array("ch> ".utf8)

  public init(command: String, echoOptional: Bool = false) {
    self.command = command
    self.echoOptional = echoOptional
    lines = command.components(separatedBy: "\r")
    echoes = (Array((command + "\r\n").utf8), Array((command + "\n").utf8))
  }

  public static func == (a: LiveReply, b: LiveReply) -> Bool {
    a.command == b.command && a.echoOptional == b.echoOptional && a.text == b.text
  }

  /// The text taken so far (for a log, when the reply never came whole).
  public var received: String { text }

  /// Text from the stream, as it comes; the reply once it's whole (without its echo, its prompt, or "\r"). For several
  /// lines, the text from the first's echo (or what of it came) to the last one's prompt, their prompts and the later
  /// lines' echoes in it (`replies`).
  public mutating func add(_ piece: String) -> String? {
    text += piece
    if lines.count > 1 { return together() }
    bytes += piece.utf8
    // The echo, with "\r\n" if it came so anywhere, else with "\n" (each its first).
    if echoAt.crlf == nil { echoAt.crlf = Self.find(echoes.crlf, in: bytes, from: echoLooked - echoes.crlf.count) }
    if echoAt.lf == nil { echoAt.lf = Self.find(echoes.lf, in: bytes, from: echoLooked - echoes.lf.count) }
    echoLooked = bytes.count
    // The prompt after the echo, or anywhere when there's none.
    let echo = echoAt.crlf.map { $0 + echoes.crlf.count } ?? echoAt.lf.map { $0 + echoes.lf.count }
    guard echo != nil || echoOptional else { return nil }
    let from = echo ?? 0
    let after = promptFrom == from ? max(from, promptLooked - Self.prompt.count) : from
    (promptFrom, promptLooked) = (from, bytes.count)
    guard let prompt = Self.find(Self.prompt, in: bytes, from: after) else { return nil }
    if let echo { return Self.clean(bytes[echo..<prompt]) }
    var reply = bytes[..<prompt]
    // What of the echo's first characters got through, left out.
    if let got = (1..<echoes.crlf.count).reversed().first(where: { reply.starts(with: echoes.crlf.prefix($0)) }) {
      reply = reply.dropFirst(got)
    }
    return Self.clean(reply)
  }

  /// Where `pattern` first is in `bytes`, from `from` on.
  private static func find(_ pattern: [UInt8], in bytes: [UInt8], from: Int) -> Int? {
    guard let first = pattern.first, bytes.count >= pattern.count else { return nil }
    var i = max(from, 0)
    while i <= bytes.count - pattern.count {
      if bytes[i] == first, bytes[i..<i + pattern.count].elementsEqual(pattern) { return i }
      i += 1
    }
    return nil
  }

  private static func clean(_ bytes: ArraySlice<UInt8>) -> String {
    clean(Substring(String(decoding: bytes, as: UTF8.self)))
  }

  private static func clean(_ text: Substring) -> String {
    String(text).replacingOccurrences(of: "\r", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Several lines' replies, whole once the last one's prompt has come.
  private func together() -> String? {
    let first = lines[0] + "\r\n"
    var start = text.startIndex
    if let echo = text.range(of: first) {
      start = echo.upperBound
    } else {
      guard echoOptional else { return nil }
      // What of the first line's echo got through, before its reply.
      if let got = (1..<first.count).reversed().first(where: { text.hasPrefix(first.prefix($0)) }) {
        start = text.index(text.startIndex, offsetBy: got)
      }
    }
    var prompts = 0
    var from = start
    var last: Range<String.Index>?
    while prompts < lines.count, let prompt = text.range(of: "ch> ", range: from..<text.endIndex) {
      prompts += 1
      last = prompt
      from = prompt.upperBound
    }
    guard prompts == lines.count, let last else { return nil }
    return String(text[start..<last.lowerBound]).replacingOccurrences(of: "\r", with: "")
  }

  /// Each line's reply from the reply to several sent together (`add`): split at their prompts, each later line's
  /// echo taken off. Nil when there isn't one for each.
  public static func replies(_ reply: String, to lines: [String]) -> [String]? {
    let parts = reply.components(separatedBy: "ch> ")
    guard parts.count == lines.count else { return nil }
    return parts.indices.map { k in
      var part = parts[k].replacingOccurrences(of: "\r", with: "")
      if k > 0, part.hasPrefix(lines[k] + "\n") { part.removeFirst(lines[k].count + 1) }
      return part.trimmingCharacters(in: .whitespacesAndNewlines)
    }
  }
}
