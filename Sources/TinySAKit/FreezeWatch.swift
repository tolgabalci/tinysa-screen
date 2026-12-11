import Foundation

/// Trace 1 frozen (TRACE › FREEZE, `trace 1 freeze on`), told from the analyzer's pictures: the console can't read it.
/// A live trace's noise moves it in nearly every column from one sweep to the next; a frozen one stays to the pixel,
/// while the rest of the graph (the waterfall, the green) goes on changing. Judged only while Trace 1 should be live
/// (a hold or an average keeps it still by itself) and the analyzer sweeps; pictures with a menu or keypad over the
/// graph aren't given to it.
///
/// It counts sweeps, not pictures: a picture counts when something else in the graph or the waterfall changed since
/// the one before, but not the line under the graph that a sweep slower than a second draws as it goes (v1.4-333 draws
/// it every 8 points, and redraws the traces bit by bit when a sweep takes over 10 s). While that line shows, nothing
/// is judged. Trace 1 is held up against the run's first picture, so a run starts again once it has changed by more
/// than the few columns another trace may cover.
///
/// A trace that stays for a few sweeps and then moves isn't frozen, however often it does so: a frozen one stays
/// until someone unfreezes it. So a trace told frozen that moves again within `brief` doubles the time the next one
/// must stay (`needed`), up to `longest`, and a verdict that would come and go every few seconds comes once or twice
/// and no more. A frozen trace that stays `brief` puts the time back to `span`. Seen with a stand-in analyzer that
/// redraws parts of one recorded screen: Trace 1 stayed for about 3.4 s of every 5.7 s, was told frozen in each
/// round, and Peak hold went off and on with it.
public struct FreezeWatch: Sendable {
  /// Sweeps in a row drawn with the same Trace 1 (the run's first picture and three more that changed elsewhere), over
  /// at least `span` seconds: frozen.
  public static let frames = 4
  public static let span: TimeInterval = 2
  /// A frozen trace that moves again sooner than this wasn't frozen, and the longest a trace is ever made to stay.
  public static let brief: TimeInterval = 30
  public static let longest: TimeInterval = 64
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

  /// The picture before, and the run's first (Trace 1 is held up against it).
  private var last: Picture?
  private var first: Picture?
  private var runStart: Date?
  private var runFrames = 0
  /// The latest verdict: true frozen, false live, nil not known yet.
  public private(set) var frozen: Bool?
  /// How long Trace 1 must stay now before it's told frozen: `span`, doubled by each verdict that didn't last.
  public private(set) var needed: TimeInterval = FreezeWatch.span
  private var toldFrozenAt: Date?

  public init() {}

  /// Starts over: the verdict not known, nothing seen. How long a trace must stay is kept: what made it longer is
  /// the screen's own way, which a read or a command doesn't change.
  public mutating func reset() {
    let needed = needed
    self = FreezeWatch()
    self.needed = needed
  }

  /// The next picture of the graph, drawn at `time`: the verdict when it changes (true frozen, false live), else nil.
  public mutating func seen(_ screen: Snapshot, at time: Date) -> Bool? {
    guard let graph = Graph.find(on: screen) else {
      last = nil
      first = nil
      return nil
    }
    let picture = Picture(
      rows: graph.traceRows(on: screen), pixels: screen.pixels, width: screen.width, height: screen.height, graph: graph)
    let before = last
    last = picture
    guard let before, let first, first.width == picture.width, first.height == picture.height, first.graph == graph,
      before.width == picture.width, before.height == picture.height
    else {
      startRun(picture, at: time)
      return nil
    }
    // Inside the graph in both: a trace held at an edge (out of range) stays put whether it's live or not.
    let inside = (graph.top + 1)..<(graph.bottom - 1)
    var compared = 0
    var equal = 0
    for (then, now) in zip(first.rows, picture.rows) {
      guard let then, let now, inside.contains(then), inside.contains(now) else { continue }
      compared += 1
      if then == now { equal += 1 }
    }
    guard compared >= Self.fewest else {
      startRun(picture, at: time)
      return nil
    }
    let share = Double(equal) / Double(compared)
    if share < Self.moved {
      startRun(picture, at: time)
      return verdict(false, at: time)
    }
    // A sweep slower than a second (its progress drawn under the graph) isn't judged: until it ends only some of the
    // trace is new, and over 10 s it's redrawn bit by bit, so a live trace can look kept for a while.
    guard share >= Self.same, !Self.progressShown(screen, graph: graph) else {
      startRun(picture, at: time)
      return nil
    }
    // A sweep drawn with Trace 1 kept: something else changed since the picture before (the same screen again, or
    // only a slow sweep's progress line, isn't one).
    guard Self.restChanged(before.pixels, picture.pixels, width: picture.width, graph: graph) else { return nil }
    runFrames += 1
    guard runFrames >= Self.frames, let runStart, time.timeIntervalSince(runStart) >= needed else { return nil }
    return verdict(true, at: time)
  }

  private mutating func startRun(_ picture: Picture, at time: Date) {
    first = picture
    runStart = time
    runFrames = 1
  }

  private mutating func verdict(_ now: Bool, at time: Date) -> Bool? {
    guard frozen != now else { return nil }
    if now {
      toldFrozenAt = time
    } else if frozen == true, let told = toldFrozenAt {
      // It moved again: frozen for real if it had stayed a while, and a trace that only stays for a few sweeps if not.
      needed = time.timeIntervalSince(told) < Self.brief ? min(needed * 2, Self.longest) : Self.span
      toldFrozenAt = nil
    }
    frozen = now
    return now
  }

  /// Whether a sweep's progress line is drawn under the graph (green, from the graph's left on the row 9 from the
  /// screen's bottom): the analyzer sweeps slower than a second.
  static func progressShown(_ screen: Snapshot, graph: Graph) -> Bool {
    let y = screen.height - 9
    guard y > graph.bottom, y < screen.height, graph.left + 2 < min(graph.right, screen.width) else { return false }
    return (graph.left..<graph.left + 3).allSatisfy { x in
      let (r, g, b) = Snapshot.rgb(screen.pixels[y * screen.width + x])
      return g > 0xC0 && r < 0x60 && b < 0x60
    }
  }

  /// Whether anything but Trace 1's yellow changed in the graph and below it (the waterfall): the analyzer drew a
  /// sweep, not the same screen again. Not the row a sweep slower than a second draws its progress on, 9 from the
  /// screen's bottom (v1.4-333's CHART_BOTTOM + 1, on either screen size).
  static func restChanged(_ before: [UInt32], _ now: [UInt32], width: Int, graph: Graph) -> Bool {
    let height = now.count / width
    let progress = height - 9
    for y in graph.top..<height where y != progress {
      for x in graph.left..<min(graph.right, width) {
        let i = y * width + x
        guard before[i] != now[i], !Graph.isTrace(before[i]), !Graph.isTrace(now[i]) else { continue }
        return true
      }
    }
    return false
  }
}
