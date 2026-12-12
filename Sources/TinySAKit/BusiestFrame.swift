import Foundation

/// Which frame of a recording stands for it in its small picture (the toolbar's Last recording): a busy one. The
/// first frame is often idle, the analyzer's floor before anything happened.
///
/// Each frame is looked at as the brightness of the pixels in its graph, the part its small picture shows
/// (`ThumbnailPicture.graph`), and scored by two things, both from the picture alone so that a GIF made by any
/// version scores the same:
///
/// - **What stands in it:** how many of its pixels are bright. A burst's peak, the held line, the labels on held
///   peaks and their arrows all add to it, over the grid that every frame has. This is what the score is.
/// - **What changed:** how much its pixels differ from the frame before. It only settles between frames with as
///   much standing in them (`changeCounts`).
///
/// Each of the two is put on a scale of 0 to 1 over the recording (its least to its most). A frame in the first or
/// the last tenth of the recording counts for less (`atTheEnds`), since recordings begin with their lead-in and end
/// as Stop is pressed. The highest wins, and of equals the one nearest the middle. A recording where nothing
/// happens gives its middle frame.
public enum BusiestFrame {
  /// A frame small: its width and height, and the brightness of each pixel (0 to 255), row by row.
  public struct Small: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var levels: [UInt8]

    public init(width: Int, height: Int, levels: [UInt8]) {
      self.width = width
      self.height = height
      self.levels = levels
    }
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
    private var last: Small?

    public init() {}

    public mutating func add(_ frame: Small) {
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
    public var scores: [Double] { BusiestFrame.scores(lit: lit, changed: changed) }
    public var index: Int? { BusiestFrame.best(scores) }
  }

  /// Each frame's score from what's lit in it and how much it changed: 0 to 1 and a little, before its place
  /// counts.
  public static func scores(lit: [Double], changed: [Double]) -> [Double] {
    func scaled(_ values: [Double]) -> [Double] {
      guard let low = values.min(), let high = values.max(), high > low else { return values.map { _ in 0 } }
      return values.map { ($0 - low) / (high - low) }
    }
    let (a, b) = (scaled(lit), scaled(changed))
    let ends = lit.count >= 5 ? max(1, lit.count / 10) : 0
    return lit.indices.map { i in
      (a[i] + changeCounts * b[i]) * (i < ends || i >= lit.count - ends ? atTheEnds : 1)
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
