import XCTest

@testable import TinySAKit

/// Which tops get labels: the minimum height over the floor, and the bar that rises with the strong peaks. The scenes'
/// heights are real ones, read from the levels of RFID inventories recorded on a tinySA Ultra+ (ZS406) at 902–928 MHz,
/// RBW 300 kHz, each held over a GIF's seconds as a GIF holds them.
final class PeakRuleTests: XCTestCase {
  /// A flat floor at −80 dBm over 450 points, with tops `heights` dB over it, each alone between floor on both sides.
  func levels(_ heights: [Double]) -> [Double] {
    var levels = [Double](repeating: -80, count: 450)
    for (k, height) in heights.enumerated() { levels[10 + 14 * k] = -80 + height }
    return levels
  }

  /// The heights of the tops labelled, highest first.
  func labelled(_ heights: [Double], count: Int = 20, rule: PeakRule = .standard) -> [Double] {
    let levels = levels(heights)
    return LevelHold.peaks(in: levels, count: count, rule: rule).map { ((levels[$0] + 80) * 10).rounded() / 10 }
  }

  /// writes-W3 at 30 dBm, its GIF's last frame: four hops of the reader near +8 dBm, their skirts, and the noise near
  /// the floor beside them (the held trace's median, −73 dBm). Its 29 tops 6 dB or more over the floor, highest first.
  let w3: [Double] = [
    81.1, 79.1, 73.2, 64.4, 43.2, 38.6, 31.7, 30.0, 29.2, 18.6, 17.0, 16.9, 16.2, 14.6, 14.6, 14.4, 13.6, 10.6, 10.4,
    10.2, 10.1, 10.1, 9.2, 8.4, 7.9, 7.9, 7.9, 7.0, 6.8,
  ]

  /// With nothing strong on air, the minimum decides: weak signals keep their labels.
  func testWeakOnlyScenesKeepTheirLabels() {
    XCTAssertEqual(labelled([18, 14, 10, 8]), [18, 14, 10, 8])
    XCTAssertEqual(labelled([6.5]), [6.5], "a lone top just over the minimum")
    // The bench's quiet band over 46 sweeps: a distant reader's bursts and a little noise.
    XCTAssertEqual(labelled([21, 20, 18, 12, 8]), [21, 20, 18, 12, 8])
    XCTAssertEqual(labelled([5.5]), [], "under the minimum, as before")
  }

  /// Next to strong peaks, the noise near the floor drops: W3's labels from −62 dBm down go, the strong peaks and
  /// their skirts 13.6 dB or more over the floor stay.
  func testFloorNoiseBesideStrongPeaksDrops() {
    XCTAssertEqual(
      PeakRule.standard.bar(over: w3), 0.33 * 568.4 / 15, accuracy: 0.01, "a third of the highest 15's average")
    let kept = labelled(w3)
    XCTAssertEqual(kept, Array(w3.prefix(17)))
    XCTAssertEqual(labelled(w3, rule: PeakRule(relativeHeight: 0)), Array(w3.prefix(20)), "the minimum alone: 20")
  }

  /// A few very high peaks don't hide a signal well over the floor: they're averaged with the next ones. From an
  /// inventory's GIF (2026-11-29, r1-RFD40): three of the reader's hops 74 to 80 dB over, a signal 21 dB over, and
  /// noise. A third of the way to the strongest alone (26.7 dB) would hide the signal.
  func testAFewVeryHighPeaksDontHideASignalWellOverTheFloor() {
    let scene: [Double] = [80, 76, 74, 37, 29, 21, 12, 10, 7]
    XCTAssertEqual(labelled(scene), [80, 76, 74, 37, 29, 21])
    XCTAssertLessThan(PeakRule.standard.bar(over: scene), 16)
    // Two very high peaks and the signal alone.
    XCTAssertEqual(labelled([80, 80, 25]), [80, 80, 25])
    // The bench's band over five minutes (2026-12-07): three bursts near −9 dBm, a distant reader's bursts 17 to 22 dB
    // over the floor, kept, and the noise, dropped.
    XCTAssertEqual(labelled([65, 65, 64, 22, 19, 19, 19, 17, 10, 6, 6]), [65, 65, 64, 22, 19, 19, 19, 17])
  }

  /// The strong peaks are the 20 highest tops whatever the count, so the count only says how many of the labelled
  /// ones show: W3's first five are the same with 5 labels as with 20. Averaged over the count's own five, the bar
  /// would be 24.6 dB, and a few very high peaks would hide the rest again.
  func testTheBarDoesntDependOnTheCount() {
    XCTAssertEqual(labelled(w3, count: 5), Array(w3.prefix(5)))
    XCTAssertEqual(labelled([80, 76, 74, 37, 29, 21, 12, 10, 7], count: 6), [80, 76, 74, 37, 29, 21])
  }

  /// Both values are settings: a higher minimum drops more of the weak, a higher share more beside the strong.
  func testTheRulesValues() {
    XCTAssertEqual(labelled([18, 14, 10, 8], rule: PeakRule(minimumHeight: 10, relativeHeight: 33)), [18, 14, 10])
    XCTAssertEqual(labelled(w3, rule: PeakRule(minimumHeight: 6, relativeHeight: 50)).count, 9, "the bar at 18.9 dB")
    XCTAssertEqual(PeakRule.allTops.bar(over: w3), 0)
    XCTAssertEqual(PeakRule.standard.bar(over: []), 0)
    // Three peaks at the top and only one other: the bar is a third of theirs (26 dB here), the most it can be.
    XCTAssertEqual(PeakRule.standard.bar(over: [80, 80, 80, 25]), 26.4, accuracy: 0.01)
  }

  /// On the screen's pixels, the same: rows over the held trace's median, the bar a share of the strong peaks' rows.
  /// The tops it doesn't label are still the held trace's other tops, which a label beside its peak avoids.
  func testTheScreensPeaksRiseTheSameWay() {
    // 0.25 dB a row, the floor at row 200; tops at the scene's heights.
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: Array(stride(from: 0, through: 240, by: 40)))
    let scale = GraphScale(level0: -30, perRow: -0.25, start: 902_000_000, stop: 928_000_000)
    let scene: [Double] = [40, 38, 37, 18.5, 14.5, 10.5, 7.5, 7, 6.5]  // rows: 160, 152, 148, 74, 58, 42, 30, 28, 26
    var rows = [Int?](repeating: 200, count: 450)
    for (k, height) in scene.enumerated() { rows[10 + 40 * k] = 200 - Int((height / 0.25).rounded()) }
    var state = PeakHold.State(graph: graph, rows: rows, scale: scale, peaks: [], since: Date(), window: nil)
    state.peaks = PeakHold.peaks(in: state, count: 20)
    XCTAssertEqual(state.peaks.map(\.column), [40, 80, 120, 160, 200, 240], "40, 38, 37, 18.5, 14.5 and 10.5 dB over")
    XCTAssertEqual(PeakHold.unlabelled(in: state).map(\.column), [280, 320, 360], "the noise it dropped")
    XCTAssertEqual(PeakHold.peaks(in: state, count: 20, rule: .allTops).count, 9)
  }

  /// The screen's pixels and the levels get the same bar: it's worked out over the tops as found, before the screen
  /// joins those a label would show alike (a signal's two tips at the same MHz and dBm). Here a signal 60 dB over the
  /// floor has two tips at 908 MHz, −70 dBm. Counted once on the pixels and twice in the levels, the bars would be
  /// 9.1 and 11.2 dB, and the top 10 dB over the floor would keep its label in the window but not in `peaks`.
  func testThePixelsAndTheLevelsGetTheSameBar() {
    // Levels: a floor at −130 dBm, the twin tips at points 100 and 104 with a dip 15 dB under them, and tops 20, 18,
    // 12 and 10 dB over the floor.
    var levels = [Double](repeating: -130, count: 450)
    for (point, level) in [(100, -70.0), (101, -77.5), (102, -85), (103, -77.5), (104, -70), (200, -110), (250, -112),
      (300, -118), (350, -120)] {
      levels[point] = level
    }
    let fromLevels = LevelHold.peaks(in: levels, count: 20)
    XCTAssertEqual(Set(fromLevels), [100, 104, 200, 250, 300], "both tips, and not the top 10 dB over")
    // The same on the screen at 0.5 dB a row, the floor at row 200 (−130 dBm), a column a point.
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: Array(stride(from: 0, through: 240, by: 40)))
    let scale = GraphScale(level0: -30, perRow: -0.5, start: 902_000_000, stop: 928_000_000)
    let rows: [Int?] = levels.map { 200 - Int((($0 + 130) / 0.5).rounded()) }
    let state = PeakHold.State(graph: graph, rows: rows, scale: scale, peaks: [], since: Date(), window: nil)
    let fromPixels = PeakHold.peaks(in: state, count: 20)
    XCTAssertEqual(fromPixels.map(\.column), [132, 230, 280, 330], "the tips joined, at their middle")
    XCTAssertEqual(fromPixels.map { $0.level ?? .nan }, [-70, -110, -112, -118])
    XCTAssertEqual(PeakRule.standard.bar(over: [60, 60, 20, 18, 12, 10]), 0.33 * 34, accuracy: 0.001)
  }

  /// A minimum or relative height that isn't a number (a setting edited by hand) neither stops the peaks nor hides
  /// them all: the minimum is the standard one, and there's no bar.
  func testHeightsThatArentNumbers() {
    let nan = PeakRule(minimumHeight: .nan, relativeHeight: .nan)
    XCTAssertEqual(labelled([18, 14, 10, 8, 5.5], rule: nan), [18, 14, 10, 8])
    XCTAssertEqual(PeakRule(relativeHeight: .infinity).bar(over: w3), 0)
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: Array(stride(from: 0, through: 240, by: 40)))
    let scale = GraphScale(level0: -30, perRow: -0.25, start: 902_000_000, stop: 928_000_000)
    var rows = [Int?](repeating: 200, count: 450)
    rows[50] = 150
    let state = PeakHold.State(graph: graph, rows: rows, scale: scale, peaks: [], since: Date(), window: nil)
    XCTAssertEqual(PeakHold.peaks(in: state, count: 20, rule: nan).map(\.column), [80])
    let unread = PeakHold.State(graph: graph, rows: rows, scale: nil, peaks: [], since: Date(), window: nil)
    XCTAssertEqual(PeakHold.peaks(in: unread, count: 20, rule: nan).map(\.column), [80], "before the labels are read")
  }

  /// Picked again by another rule (a screenshot with its own), the peaks still picked keep their numbers.
  func testPickedAgainKeepsNumbers() {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: Array(stride(from: 0, through: 240, by: 40)))
    let scale = GraphScale(level0: -30, perRow: -0.25, start: 902_000_000, stop: 928_000_000)
    var rows = [Int?](repeating: 200, count: 450)
    rows[50] = 40
    rows[150] = 150
    rows[250] = 170
    var state = PeakHold.State(graph: graph, rows: rows, scale: scale, peaks: [], since: Date(), window: nil)
    state.peaks = PeakHold.peaks(in: state, count: 20, rule: .allTops).enumerated().map { k, peak in
      var peak = peak
      peak.number = [3, 1, 2][k]
      return peak
    }
    let picked = PeakHold.picked(state, count: 20, rule: PeakRule(minimumHeight: 10, relativeHeight: 0))
    XCTAssertEqual(picked.peaks.map(\.column), [80, 180])
    XCTAssertEqual(picked.peaks.map(\.number), [3, 1])
  }

  /// Requests take their own values within the ranges Settings offers; the rest come from Settings.
  func testRequestsTakeTheirOwnRule() {
    var request = ControlRequest(command: "peaks")
    let settings = PeakRule(minimumHeight: 8, relativeHeight: 20)
    XCTAssertEqual(request.rule(over: settings), settings)
    request.relativeHeight = 50
    XCTAssertEqual(request.rule(over: .standard), PeakRule(minimumHeight: 6, relativeHeight: 50))
    XCTAssertNil(request.problem())
    request.minHeight = 0.5
    XCTAssertEqual(request.problem()?.field, "minHeight")
    request.minHeight = 10
    request.relativeHeight = 95
    XCTAssertEqual(request.problem()?.field, "relativeHeight")
    request.relativeHeight = .nan
    XCTAssertEqual(request.problem()?.field, "relativeHeight", "not a number")
    request.relativeHeight = 50
    request.minHeight = .nan
    XCTAssertEqual(request.problem()?.field, "minHeight", "not a number")
    request.minHeight = .infinity
    XCTAssertEqual(request.problem()?.field, "minHeight")
    XCTAssertEqual(ControlRequest(command: "sweep", start: 1, stop: 2).withRule.problem()?.field, "minHeight")
  }
}

extension ControlRequest {
  fileprivate var withRule: ControlRequest {
    var request = self
    request.minHeight = 6
    return request
  }
}
