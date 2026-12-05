import XCTest

@testable import TinySAKit

/// The span picker's arithmetic: the log scale, its ticks and rounding, ends that snap to band edges and let go, the
/// bands' lanes, the band list, and the analyzers' ranges.
final class FrequencyChartTests: XCTestCase {
  /// A pointer dragged far off the chart asks for absurd frequencies: rounding keeps to what an Int64 of hertz holds
  /// rather than trapping.
  func testRoundingFarOffTheChartDoesntTrap() {
    let scale = FrequencyScale(low: 100_000, high: 6_000_000_000, width: 900)
    XCTAssertLessThanOrEqual(scale.rounded(scale.hertz(5_000)), 1_000_000_000_000_000)
    XCTAssertEqual(scale.rounded(.infinity), 0)
    XCTAssertEqual(scale.rounded(-.infinity), 0)
    XCTAssertEqual(scale.rounded(.nan), 0)
    XCTAssertEqual(scale.rounded(-5), 0)
  }

  /// A decade is the same width anywhere; a frequency comes back from its place.
  func testTheScaleIsLogarithmic() {
    let scale = FrequencyScale(low: 100_000, high: 10_000_000_000, width: 1000)
    XCTAssertEqual(scale.x(100_000), 0, accuracy: 1e-9)
    XCTAssertEqual(scale.x(10_000_000_000), 1000, accuracy: 1e-9)
    XCTAssertEqual(scale.x(1_000_000) - scale.x(100_000), scale.x(1e9) - scale.x(1e8), accuracy: 1e-9)
    XCTAssertEqual(scale.hertz(scale.x(915e6)), 915e6, accuracy: 1)
  }

  /// Rounded to steps that suit what's shown: fine across a band, coarse across the whole range.
  func testDraggedEndsRoundToNiceSteps() {
    let band = FrequencyScale(low: 900e6, high: 930e6, width: 1000)
    XCTAssertEqual(band.rounded(915_123_456) % 10_000, 0)
    let all = FrequencyScale(low: 100_000, high: 6e9, width: 1000)
    XCTAssertEqual(all.rounded(915_123_456) % 10_000_000, 0)
    XCTAssertEqual(Double(all.rounded(915_123_456)), 915_123_456, accuracy: 20e6)
  }

  /// Ticks at each power of ten and its 2 and 5 across decades, round steps across a band; never too close.
  func testTicks() {
    let all = FrequencyScale(low: 100_000, high: 6e9, width: 1200).ticks()
    XCTAssertTrue(all.contains { $0.hertz == 1e6 } && all.contains { $0.hertz == 1e9 })
    let band = FrequencyScale(low: 900e6, high: 930e6, width: 1200).ticks()
    XCTAssertTrue(band.contains { $0.hertz == 910e6 })
    for ticks in [all, band] {
      for (a, b) in zip(ticks, ticks.dropFirst()) { XCTAssertGreaterThan(b.x - a.x, 40) }
    }
  }

  /// An end snaps to an edge it comes within 10 points of, holds it until dragged 24 points away, then goes free.
  func testAnEndSnapsAndLetsGo() {
    let scale = FrequencyScale(low: 880e6, high: 940e6, width: 1200)
    let edge: Int64 = 902_000_000
    let at = scale.x(Double(edge))
    var snap = EdgeSnap()
    XCTAssertNotEqual(snap.place(at - 30, edges: [edge], on: scale), edge, "far: free")
    XCTAssertEqual(snap.place(at - 8, edges: [edge], on: scale), edge, "near: snapped")
    XCTAssertEqual(snap.edge, edge)
    XCTAssertEqual(snap.place(at + 20, edges: [edge], on: scale), edge, "held while within 24 points")
    XCTAssertNotEqual(snap.place(at + 30, edges: [edge], on: scale), edge, "let go further")
    XCTAssertNil(snap.edge)
    _ = snap.place(at + 5, edges: [edge], on: scale)
    snap.release()
    XCTAssertNil(snap.edge)
  }

  /// Bands in lanes: none overlaps another in its lane.
  func testBandsInLanesDontOverlap() {
    let scale = FrequencyScale(low: 100_000, high: 6e9, width: 1000)
    let bands = ChartBand.all
    let lanes = ChartBand.lanes(bands, on: scale, lanes: 6)
    for (i, a) in bands.enumerated() {
      guard let lane = lanes[i] else { continue }
      for (j, b) in bands.enumerated() where j > i && lanes[j] == lane {
        let (a0, a1) = (scale.x(Double(a.start)), max(scale.x(Double(a.stop)), scale.x(Double(a.start)) + 3))
        let (b0, b1) = (scale.x(Double(b.start)), max(scale.x(Double(b.stop)), scale.x(Double(b.start)) + 3))
        XCTAssertTrue(a1 + 2 <= b0 || b1 + 2 <= a0, "\(a.name) and \(b.name) in lane \(lane)")
      }
    }
    XCTAssertGreaterThan(lanes.compactMap { $0 }.count, bands.count / 2, "most bands shown")
  }

  /// The chart's bands are sane: each start below its stop, within what a tinySA reaches or near it.
  func testTheChartsBands() {
    XCTAssertFalse(ChartBand.all.isEmpty)
    for band in ChartBand.all {
      XCTAssertLessThan(band.start, band.stop, band.name)
      XCTAssertFalse(band.name.isEmpty)
      XCTAssertFalse(band.shortName.isEmpty, band.name)
    }
    // A box too narrow for a band's whole name shows it without its brackets, then without the word its symbol says.
    XCTAssertEqual(
      ChartBand("915 MHz ISM (RFID, LoRa)", 902_000_000, 928_000_000, .ism).names,
      ["915 MHz ISM (RFID, LoRa)", "915 MHz ISM"])
    XCTAssertEqual(ChartBand("33 cm amateur", 902_000_000, 928_000_000, .amateur).names, ["33 cm amateur"])
    XCTAssertEqual(
      ChartBand("Cellular 850 MHz uplink (Band 5)", 824_000_000, 849_000_000, .cellular).names,
      ["Cellular 850 MHz uplink (Band 5)", "Cellular 850 MHz uplink", "850 MHz uplink"])
    XCTAssertEqual(ChartBand("Wi-Fi 2.4 GHz", 2_400_000_000, 2_483_500_000, .wifi).names, ["Wi-Fi 2.4 GHz", "2.4 GHz"])
    XCTAssertEqual(ChartBand("Cellular", 824_000_000, 849_000_000, .cellular).names, ["Cellular"])
  }

  /// A new user's list: bands saved before at the top, then the built-in groups, a line between each; it keeps through
  /// JSON; a band added goes at the top.
  func testTheBandList() throws {
    let saved = BandPreset(name: "Bench", start: 900_000_000, stop: 930_000_000)
    var list = BandList.starting(saved: [saved])
    XCTAssertEqual(list.groups.first, [saved])
    XCTAssertEqual(list.groups.count, BandPreset.builtIn.count + 1)
    XCTAssertEqual(Array(list.groups.dropFirst()), BandPreset.builtIn)
    XCTAssertEqual(BandList.starting(saved: []).groups, BandPreset.builtIn)
    let decoded = try JSONDecoder().decode(BandList.self, from: JSONEncoder().encode(list))
    XCTAssertEqual(decoded, list)
    let new = BandPreset(name: "LoRa", start: 902_300_000, stop: 914_900_000)
    list.addAtTop(new)
    XCTAssertEqual(list.groups.first?.first, new)
    // Lines together or at an end make no empty group.
    list.entries.insert(.separator(), at: 0)
    list.entries.append(.separator())
    XCTAssertFalse(list.groups.contains { $0.isEmpty })
  }

  /// The range by the model the analyzer names itself.
  func testAnalyzersRanges() {
    XCTAssertEqual(AnalyzerRange.of("tinySA ULTRA+ ZS406 · v1.4-333").model, "tinySA Ultra+ (ZS406)")
    XCTAssertGreaterThan(AnalyzerRange.of("tinySA ULTRA+ ZS407").high, AnalyzerRange.of("tinySA ULTRA+ ZS406").high - 1)
    XCTAssertEqual(AnalyzerRange.of("tinySA4").model, "tinySA Ultra")
    // Firmware too old to name the model in `info`: its hardware version in `version` does.
    XCTAssertEqual(AnalyzerRange.of("tinySA4_v1.4-150\nHW Version:V0.5.4 max2871").high, 7_300_000_000)
    XCTAssertEqual(AnalyzerRange.of("tinySA4_v1.4-150 HW Version:V0.4.6").model, "tinySA Ultra+ (ZS406)")
    XCTAssertEqual(AnalyzerRange.of("tinySA ULTRA ZS405").model, "tinySA Ultra (ZS405)")
    XCTAssertEqual(AnalyzerRange.of("tinySA_v1.3-400").high, 960_000_000)
    XCTAssertLessThan(AnalyzerRange.of("tinySA").high, 1_000_000_000)
    XCTAssertEqual(Frequency.short(6_000_000_000), "6 GHz")
    XCTAssertEqual(Frequency.short(100_000), "100 kHz")
  }

  /// A span brought into the analyzer's range for Custom Span. One wholly outside the range slides back in with its
  /// width kept. It used to shrink to 1 Hz at the range's edge.
  func testASpanOutsideTheRangeSlidesBackInWithItsWidth() {
    let range = AnalyzerRange.of("tinySA ULTRA+ ZS406")  // 100 kHz to 6 GHz
    func fit(_ start: Int64, _ stop: Int64) -> [Int64] {
      let fitted = range.fitting(start: start, stop: stop)
      return [fitted.start, fitted.stop]
    }
    XCTAssertEqual(fit(902_000_000, 928_000_000), [902_000_000, 928_000_000], "inside: as it is")
    XCTAssertEqual(fit(6_200_000_000, 6_800_000_000), [5_400_000_000, 6_000_000_000], "above: slid down, 600 MHz wide")
    XCTAssertEqual(fit(6_000_000_000, 6_100_000_000), [5_900_000_000, 6_000_000_000], "from the edge up")
    XCTAssertEqual(fit(10_000, 60_000), [100_000, 150_000], "below: slid up, 50 kHz wide")
    XCTAssertEqual(fit(5_900_000_000, 6_100_000_000), [5_900_000_000, 6_000_000_000], "reaching in: cut at the edge")
    XCTAssertEqual(fit(50_000, 1_000_000), [100_000, 1_000_000])
    XCTAssertEqual(fit(0, 9_000_000_000), [100_000, 6_000_000_000], "wider than the range: all of it")
    XCTAssertEqual(fit(7_000_000_000, 20_000_000_000), [100_000, 6_000_000_000], "outside and wider: all of it")
    XCTAssertEqual(fit(928_000_000, 902_000_000), [902_000_000, 928_000_000], "either order")
    XCTAssertEqual(fit(915_000_000, 915_000_000), [915_000_000, 915_000_001], "never empty")
    XCTAssertEqual(fit(6_500_000_000, 6_500_000_000), [5_999_999_999, 6_000_000_000])
  }

  /// A fed analyzer's range. Its USB product name is the same for every tinySA Ultra, so the name it last gave over
  /// USB tells a ZS407, which goes to 7.3 GHz.
  func testAFedAnalyzersRangeComesFromWhatItLastCalledItself() {
    XCTAssertEqual(AnalyzerRange.fed(product: "tinySA4", lastNamed: nil).high, 6_000_000_000, "never seen over USB")
    XCTAssertEqual(AnalyzerRange.fed(product: "tinySA4", lastNamed: "").high, 6_000_000_000)
    XCTAssertEqual(
      AnalyzerRange.fed(product: "tinySA4", lastNamed: "tinySA ULTRA+ ZS407 · v1.4-333").high, 7_300_000_000)
    XCTAssertEqual(
      AnalyzerRange.fed(product: "tinySA4", lastNamed: "tinySA ULTRA+ ZS406 · v1.4-333").model, "tinySA Ultra+ (ZS406)")
    XCTAssertEqual(
      AnalyzerRange.fed(product: "tinySA", lastNamed: "tinySA ULTRA+ ZS407 · v1.4-333").high, 960_000_000,
      "another kind on USB now: its product")
    XCTAssertEqual(AnalyzerRange.fed(product: "tinySA4", lastNamed: "tinySA_v1.3-400").model, "tinySA Ultra")
    XCTAssertEqual(
      AnalyzerRange.fed(product: "", lastNamed: "tinySA ULTRA+ ZS407 · v1.4-333").high, 7_300_000_000,
      "none found on USB: what's remembered")
  }
}
