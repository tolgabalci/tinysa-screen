import Foundation

/// Which frame of a recording stands for it in its small picture (the toolbar's Last recording): a busy one. The
/// first frame is often idle, the analyzer's floor before anything happened.
///
/// Each frame is looked at small, as the brightness of its pixels, and scored by two things, both from the picture
/// alone so that a GIF made by any version scores the same:
///
/// - **What's lit:** how many of its pixels are bright. A burst's peak, the labels on held peaks and the waterfall's
///   bright pixels all add to it, over the grid and the words that every frame has.
/// - **What changed:** how much its pixels differ from the frame before. A signal coming or going changes the trace,
///   its label and the waterfall's newest row.
///
/// Each of the two is put on a scale of 0 to 1 over the recording (its least to its most), and they're added. A frame
/// in the first or the last tenth of the recording counts for less (`atTheEnds`), since recordings begin with their
/// lead-in and end as Stop is pressed. The highest wins, and of equals the one nearest the middle. A recording where
/// nothing happens gives its middle frame.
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

  /// How lit each frame is, and how much it changed from the one before (none for the first).
  static func measures(_ frames: [Small]) -> (lit: [Double], changed: [Double]) {
    var lit: [Double] = []
    var changed: [Double] = []
    for (i, frame) in frames.enumerated() {
      lit.append(Double(frame.levels.reduce(0) { $1 >= Self.lit ? $0 + 1 : $0 }))
      guard i > 0, frames[i - 1].levels.count == frame.levels.count, !frame.levels.isEmpty else {
        changed.append(0)
        continue
      }
      let before = frames[i - 1].levels
      var sum = 0
      for k in frame.levels.indices { sum += abs(Int(frame.levels[k]) - Int(before[k])) }
      changed.append(Double(sum) / Double(frame.levels.count))
    }
    return (lit, changed)
  }

  /// Each frame's score, 0 to 2 before its place counts.
  public static func scores(_ frames: [Small]) -> [Double] {
    let (lit, changed) = measures(frames)
    func scaled(_ values: [Double]) -> [Double] {
      guard let low = values.min(), let high = values.max(), high > low else { return values.map { _ in 0 } }
      return values.map { ($0 - low) / (high - low) }
    }
    let (a, b) = (scaled(lit), scaled(changed))
    let ends = frames.count >= 5 ? max(1, frames.count / 10) : 0
    return frames.indices.map { i in
      (a[i] + b[i]) * (i < ends || i >= frames.count - ends ? atTheEnds : 1)
    }
  }

  /// The frame that stands for the recording, or nil for no frames.
  public static func index(_ frames: [Small]) -> Int? {
    guard !frames.isEmpty else { return nil }
    let scores = scores(frames)
    let best = scores.max() ?? 0
    let middle = Double(frames.count - 1) / 2
    return scores.indices.filter { best - scores[$0] < 1e-9 }.min { abs(Double($0) - middle) < abs(Double($1) - middle) }
  }

  /// Which of `count` frames to look at when a recording has more than `most`: evenly through it, the first and the
  /// last among them.
  public static func sampled(_ count: Int, most: Int = 240) -> [Int] {
    guard count > most, most > 1 else { return Array(0..<max(count, 0)) }
    return (0..<most).map { Int((Double($0) * Double(count - 1) / Double(most - 1)).rounded()) }
  }
}
