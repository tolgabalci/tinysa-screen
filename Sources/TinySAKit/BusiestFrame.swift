import Foundation

/// Which frame of a recording stands for it in its small picture (the toolbar's Last recording): one whose labels
/// are spread over the graph, not the densest. The first frame is often idle, the analyzer's floor before anything
/// happened, and a frame with labels everywhere makes a small picture of nothing in particular.
///
/// Each frame is looked at from the picture alone, so that a GIF made by any version scores the same:
///
/// - **Where its labels are:** how many cells of a coarse grid over the graph (`columns` by `rows`) have a label's
///   middle in them, less `crowding` for each label beyond one in a cell and `dense` for each beyond `calm`. Labels
///   in several places make the score, and labels heaped in a few, or everywhere, cost it. This is what the score
///   is.
/// - **What stands in it:** how many of its pixels are bright (a burst's peak, the held line, the labels on held
///   peaks and their arrows). It settles between frames whose labels score the same, and is the score of a
///   recording without labels.
/// - **What changed:** how much its pixels differ from the frame before. It only settles between frames with as
///   much standing in them (`changeCounts`).
///
/// Each is put on a scale of 0 to 1 over the recording (its least to its most). A frame in the first or the last
/// tenth of the recording counts for less (`atTheEnds`), since recordings begin with their lead-in and end as Stop is
/// pressed. The highest wins, and of equals the one nearest the middle. A recording where nothing happens gives its
/// middle frame.
public enum BusiestFrame {
  /// A frame small: its width and height, and the brightness of each pixel (0 to 255), row by row.
  public struct Small: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var levels: [UInt8]
    /// The middles of the labels it shows, across and down the graph, each from 0 to 1.
    public var labels: [(x: Double, y: Double)]

    public init(width: Int, height: Int, levels: [UInt8], labels: [(x: Double, y: Double)] = []) {
      self.width = width
      self.height = height
      self.levels = levels
      self.labels = labels
    }

    public static func == (a: Small, b: Small) -> Bool {
      a.width == b.width && a.height == b.height && a.levels == b.levels
        && a.labels.map(\.x) == b.labels.map(\.x) && a.labels.map(\.y) == b.labels.map(\.y)
    }
  }

  /// The grid the labels' places are counted on: eight columns across the graph, and its top, middle and bottom.
  public static let columns = 8
  public static let rows = 3
  /// What a label costs beyond one in its cell: two in a cell read as one.
  public static let crowding = 0.75
  /// How many labels a small picture shows well, and what each beyond them costs.
  public static let calm = 8
  public static let dense = 0.5

  /// What a frame's labels score: the cells they're in, less what crowds them.
  public static func spread(_ labels: [(x: Double, y: Double)]) -> Double {
    let cells = Set(labels.map { label -> Int in
      let column = min(max(Int(label.x * Double(columns)), 0), columns - 1)
      let row = min(max(Int(label.y * Double(rows)), 0), rows - 1)
      return row * columns + column
    })
    return Double(cells.count) - crowding * Double(labels.count - cells.count) - dense * Double(max(labels.count - calm, 0))
  }

  /// A pixel this bright or brighter is lit.
  public static let lit: UInt8 = 96
  /// What a frame in the first or last tenth of the recording counts for.
  public static let atTheEnds = 0.85
  /// What the change from the frame before counts for beside what stands in the frame: a tiebreaker.
  public static let changeCounts = 0.05

  /// The frames of a recording as they're looked at one after another, each kept only until the next: a recording
  /// of minutes has hundreds.
  public struct Tally: Sendable {
    public private(set) var lit: [Double] = []
    public private(set) var changed: [Double] = []
    public private(set) var spread: [Double] = []
    private var last: Small?

    public init() {}

    public mutating func add(_ frame: Small) {
      spread.append(BusiestFrame.spread(frame.labels))
      lit.append(Double(frame.levels.reduce(0) { $1 >= BusiestFrame.lit ? $0 + 1 : $0 }))
      if let before = last?.levels, before.count == frame.levels.count, !frame.levels.isEmpty {
        var sum = 0
        for k in frame.levels.indices { sum += abs(Int(frame.levels[k]) - Int(before[k])) }
        changed.append(Double(sum) / Double(frame.levels.count))
      } else {
        changed.append(0)
      }
      last = frame
    }

    /// Each frame's score, and the frame that stands for the recording (nil for none).
    public var scores: [Double] { BusiestFrame.scores(spread: spread, lit: lit, changed: changed) }
    public var index: Int? { BusiestFrame.best(scores) }
  }

  /// What standing counts for beside where the labels are, where a recording has labels: a tiebreaker.
  public static let litCounts = 0.1

  /// Each frame's score from where its labels are, what's lit in it and how much it changed: 0 to 1 and a little,
  /// before its place counts. With no labels (`spread` empty or all the same) what's lit is the score.
  public static func scores(spread: [Double] = [], lit: [Double], changed: [Double]) -> [Double] {
    func scaled(_ values: [Double]) -> [Double] {
      guard let low = values.min(), let high = values.max(), high > low else { return values.map { _ in 0 } }
      return values.map { ($0 - low) / (high - low) }
    }
    let placed = spread.count == lit.count ? scaled(spread) : lit.map { _ in 0 }
    let labelled = placed.contains { $0 > 0 }
    let (a, b) = (scaled(lit), scaled(changed))
    let ends = lit.count >= 5 ? max(1, lit.count / 10) : 0
    return lit.indices.map { i in
      (placed[i] + (labelled ? litCounts : 1) * a[i] + changeCounts * b[i]) * (i < ends || i >= lit.count - ends ? atTheEnds : 1)
    }
  }

  public static func scores(_ frames: [Small]) -> [Double] {
    var tally = Tally()
    for frame in frames { tally.add(frame) }
    return tally.scores
  }

  /// The highest score's frame, of equals the one nearest the middle; nil for none.
  static func best(_ scores: [Double]) -> Int? {
    guard let best = scores.max() else { return nil }
    let middle = Double(scores.count - 1) / 2
    return scores.indices.filter { best - scores[$0] < 1e-9 }.min { abs(Double($0) - middle) < abs(Double($1) - middle) }
  }

  /// The frame that stands for the recording, or nil for no frames.
  public static func index(_ frames: [Small]) -> Int? { best(scores(frames)) }

  /// Which of `count` frames to look at when a recording has more than `most`: evenly through it, the first and the
  /// last among them.
  public static func sampled(_ count: Int, most: Int = 240) -> [Int] {
    guard count > most, most > 1 else { return Array(0..<max(count, 0)) }
    return (0..<most).map { Int((Double($0) * Double(count - 1) / Double(most - 1)).rounded()) }
  }
}
