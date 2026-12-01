import Foundation

/// Trace 1 frozen (TRACE › FREEZE, `trace 1 freeze on`), told from the analyzer's pictures: the console can't read it.
/// A live trace's noise moves it in nearly every column from one sweep to the next; a frozen one stays to the pixel,
/// while the rest of the graph (the waterfall, the green) goes on changing. Judged only while Trace 1 should be live
/// (a hold or an average keeps it still by itself) and the analyzer sweeps; pictures with a menu or keypad over the
/// graph aren't given to it.
public struct FreezeWatch: Sendable {
  /// Pictures in a row with the same Trace 1, over at least `span` seconds, the rest of the graph changing among them:
  /// frozen.
  public static let frames = 4
  public static let span: TimeInterval = 2
  /// The share of the columns compared that are the same for a picture to show the same trace (a few may differ where
  /// another trace is drawn over it), and the share under which the trace has moved: live.
  static let same = 0.97
  static let moved = 0.9
  /// The fewest columns compared: those where the trace is inside the graph in both pictures (not held at its top or
  /// bottom edge, where a live trace out of range stays put too).
  static let fewest = 40

  private struct Picture: Sendable {
    var rows: [Int?]
    var pixels: [UInt32]
    var width: Int
    var height: Int
    var graph: Graph
  }

  private var last: Picture?
  private var runStart: Date?
  private var runFrames = 0
  private var restMoved = false
  /// The latest verdict: true frozen, false live, nil not known yet.
  public private(set) var frozen: Bool?

  public init() {}

  /// Starts over: the verdict not known, nothing seen.
  public mutating func reset() { self = FreezeWatch() }

  /// The next picture of the graph, drawn at `time`: the verdict when it changes (true frozen, false live), else nil.
  public mutating func seen(_ screen: Snapshot, at time: Date) -> Bool? {
    guard let graph = Graph.find(on: screen) else {
      last = nil
      return nil
    }
    let picture = Picture(
      rows: graph.traceRows(on: screen), pixels: screen.pixels, width: screen.width, height: screen.height, graph: graph)
    defer { last = picture }
    guard let last, last.width == picture.width, last.height == picture.height, last.graph == graph else {
      startRun(at: time)
      return nil
    }
    // Inside the graph in both: a trace held at an edge (out of range) stays put whether it's live or not.
    let inside = (graph.top + 1)..<(graph.bottom - 1)
    var compared = 0
    var equal = 0
    for (before, now) in zip(last.rows, picture.rows) {
      guard let before, let now, inside.contains(before), inside.contains(now) else { continue }
      compared += 1
      if before == now { equal += 1 }
    }
    guard compared >= Self.fewest else {
      startRun(at: time)
      return nil
    }
    let share = Double(equal) / Double(compared)
    if share < Self.moved {
      startRun(at: time)
      return verdict(false)
    }
    guard share >= Self.same else {
      startRun(at: time)
      return nil
    }
    runFrames += 1
    if !restMoved { restMoved = Self.restChanged(last.pixels, picture.pixels, width: picture.width, graph: graph) }
    guard runFrames >= Self.frames, let runStart, time.timeIntervalSince(runStart) >= Self.span, restMoved else {
      return nil
    }
    return verdict(true)
  }

  private mutating func startRun(at time: Date) {
    runStart = time
    runFrames = 1
    restMoved = false
  }

  private mutating func verdict(_ now: Bool) -> Bool? {
    guard frozen != now else { return nil }
    frozen = now
    return now
  }

  /// Whether anything but Trace 1's yellow changed in the graph and below it (the waterfall): the analyzer is sweeping
  /// and drawing, not showing the same screen again.
  static func restChanged(_ before: [UInt32], _ now: [UInt32], width: Int, graph: Graph) -> Bool {
    let height = now.count / width
    for y in graph.top..<height {
      for x in graph.left..<min(graph.right, width) {
        let i = y * width + x
        guard before[i] != now[i], !Graph.isTrace(before[i]), !Graph.isTrace(now[i]) else { continue }
        return true
      }
    }
    return false
  }
}
