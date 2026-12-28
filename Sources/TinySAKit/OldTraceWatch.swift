import Foundation

/// Tells the pictures whose labels are new and whose trace is still the one drawn for the labels before
/// (`Snapshot.traceIsOld`).
///
/// The tinySA works out where its trace goes as a sweep ends, and draws it there until the next one ends. A scale, a
/// reference level, a span or the waterfall's size set on the tinySA itself redraws its screen at once: the new labels
/// over the trace where it stood. Read by the new labels, noise at −75 dBm drawn at 10 dB a division stood at −37 once
/// SCALE/DIV went to 5, and was held for the whole Peak hold time as a line over every weaker peak (up to 1.9.0, on a
/// ZS406 on v1.4-345). AUTO's own change of the reference level moves the trace with the labels.
///
/// So once the labels change, the trace is old while it's row for row the one of the picture before: no new sweep is
/// drawn so, by noise alone, and a signal's rows move with the levels. After a keypad it's old whatever it looks like,
/// since the tinySA doesn't sweep under one, and the last sweep before it may have come too late for a picture of its
/// own.
struct OldTraceWatch {
  /// The last picture that showed the graph: what its labels say (`Graph.sidePrint`), its graph and its trace's rows,
  /// read only once they're needed.
  private var last: (screen: Snapshot, side: Int, graph: Graph)?
  /// A keypad came since.
  private var keypad = false
  /// The old trace while pictures show it, the labels it was drawn for, and since when and for how many pictures.
  private var old: (rows: [Int?], side: Int, graph: Graph, since: Date, pictures: Int)?

  /// The same rows for so long, over so many pictures: a steady signal alone on the graph, with the noise under it, and
  /// a span moved by less than a column. A sweep that takes over 10 s is drawn as it goes, so the trace isn't old.
  static let longest: TimeInterval = 12
  static let mostPictures = 8
  /// The fewest columns with the trace inside the graph, not on its top or bottom line, that a few others may be let off
  /// for.
  static let fewestColumns = 8

  /// Whether `screen`, the next picture, shows an old trace.
  mutating func isOld(_ screen: Snapshot, at time: Date) -> Bool {
    // The copy of the screen may be of two moments (`Snapshot.levelsMayBeStale`): nothing to compare.
    guard !screen.levelsMayBeStale else { return false }
    let state = ScreenState.of(screen)
    guard state.drawsSweeps else {
      if state == .numberKeypad { keypad = true }
      return false
    }
    // Beside a menu the graph is found narrower: the one known, as the hold does.
    guard let graph = state == .menu ? last?.graph ?? Graph.find(on: screen) : Graph.find(on: screen),
      let side = graph.sidePrint(on: screen, upTo: PeakHold.menuEdge(screen))
    else { return false }
    defer {
      last = (screen, side, graph)
      keypad = false
    }
    if let old {
      // The labels back as they were are the ones the trace was drawn for.
      let back = side == old.side && graph == old.graph
      let longEnough = time.timeIntervalSince(old.since) >= Self.longest && old.pictures >= Self.mostPictures
      if !back, !longEnough, Self.same(Self.rows(graph, on: screen), old.rows, on: graph) {
        self.old?.pictures += 1
        return true
      }
      self.old = nil
      if back || longEnough { return false }
    }
    guard let last, last.side != side || last.graph != graph, last.graph.left == graph.left,
      last.graph.right == graph.right
    else { return false }
    let rows = Self.rows(graph, on: screen)
    guard keypad || Self.same(rows, Self.rows(last.graph, on: last.screen), on: graph) else { return false }
    old = (rows, last.side, last.graph, time, 1)
    return true
  }

  /// The live trace's rows, none of them under a menu.
  private static func rows(_ graph: Graph, on screen: Snapshot) -> [Int?] {
    var rows = graph.traceRows(on: screen)
    if ScreenState.of(screen) == .menu {
      let menu = PeakHold.menuLeft(screen)
      for i in rows.indices where graph.left + i >= menu { rows[i] = nil }
    }
    return rows
  }

  /// Whether two pictures' rows are one trace's: the same in 19 of 20 columns where either is inside the graph (a
  /// marker's plate or a word over the trace may hide some of it in one of them). With fewer inside, the noise under the
  /// graph, in every column: a scale back from 5 to 10 dB a division leaves the noise on the last row for a picture or
  /// two, and there's nothing to lose in passing over a sweep with no level in it.
  static func same(_ a: [Int?], _ b: [Int?], on graph: Graph) -> Bool {
    var (known, inside, equal, differ) = (0, 0, 0, 0)
    for (a, b) in zip(a, b) {
      guard let a, let b else { continue }
      known += 1
      if a != b { differ += 1 }
      guard [a, b].contains(where: { $0 > graph.top && $0 < graph.bottom - 1 }) else { continue }
      inside += 1
      if a == b { equal += 1 }
    }
    return inside >= fewestColumns ? equal * 20 >= inside * 19 : known > 0 && differ == 0
  }
}
