import Foundation

/// Which of the held trace's tops get labels. A top stands at least `minimumHeight` decibels over the floor (the held
/// trace's median) and over the valleys beside it, and at least `relativeHeight` percent of the way from the floor up
/// to the strong peaks: the average of the highest three quarters of the 20 highest tops. With nothing strong on air
/// the minimum decides, so weak signals keep their labels. Strong signals raise the bar, so the noise near the floor
/// beside them goes unlabelled. A few very high peaks are averaged with the next ones, so they don't hide a signal
/// well over the floor. The window, GIFs, `peaks`, `trace --peaks` and MCP all use it, on the screen's pixels and on
/// the levels alike.
public struct PeakRule: Hashable, Codable, Sendable {
  /// Decibels over the floor and over the valleys beside a top, at least.
  public var minimumHeight: Double
  /// Percent of the way from the floor up to the strong peaks, at least: 0 for none.
  public var relativeHeight: Double

  public init(
    minimumHeight: Double = PeakRule.standard.minimumHeight, relativeHeight: Double = PeakRule.standard.relativeHeight
  ) {
    self.minimumHeight = minimumHeight
    self.relativeHeight = relativeHeight
  }

  /// The defaults: 6 dB, as every version before 1.7.0 had alone, and a third of the way up.
  public static let standard = PeakRule(minimumHeight: 6, relativeHeight: 33)

  /// Every top 6 dB over the floor and its valleys, however high the others: the tops a label beside its own peak
  /// mustn't seem to belong to (`PeakHold.unlabelled`), labelled or not.
  public static let allTops = PeakRule(minimumHeight: 6, relativeHeight: 0)

  /// The values Settings, the command line and MCP take.
  public static let minimumHeights: ClosedRange<Double> = 1...40
  public static let relativeHeights: ClosedRange<Double> = 0...90

  /// The minimum height to judge by: the standard one when this one isn't a number, as a setting edited by hand can
  /// make it, which would otherwise stop the screen's peaks on every frame.
  var minimum: Double { minimumHeight.isFinite ? minimumHeight : Self.standard.minimumHeight }

  /// How many of the highest tops the strong peaks are averaged from: the most a hold labels, so the bar doesn't
  /// depend on how many labels are asked for (the window's 5 would leave only the highest few, and a few very high
  /// peaks would hide the rest again).
  static let strongFrom = 20

  /// The height a top needs over the floor, in the same units as `heights`: the tops' heights over the floor, each
  /// already at least the minimum, highest first: every top as found, before those a label would show alike are
  /// joined (`PeakHold.together`), so the screen's pixels and the levels get the same bar. The relative height of the
  /// average of the highest three quarters of the 20 highest; 0 when there are none, or the relative height isn't a
  /// number.
  func bar(over heights: [Double]) -> Double {
    let strong = heights.prefix(Self.strongFrom)
    guard !strong.isEmpty, relativeHeight.isFinite, relativeHeight > 0 else { return 0 }
    let highest = strong.prefix(Int((0.75 * Double(strong.count)).rounded(.up)))
    let average = highest.reduce(0, +) / Double(highest.count)
    return relativeHeight / 100 * average
  }
}
