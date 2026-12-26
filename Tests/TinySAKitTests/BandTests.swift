import XCTest

@testable import TinySAKit

final class BandTests: XCTestCase {
  func testReadsTheSweepReply() {
    XCTAssertEqual(SweepRange(reply: "902000000 928000000 450"), SweepRange(start: 902_000_000, stop: 928_000_000, points: 450))
    XCTAssertEqual(SweepRange(reply: "\r\n87500000 108000000 290\r\n")?.stop, 108_000_000)
    XCTAssertNil(SweepRange(reply: "usage: sweep {start(Hz)} [stop(Hz)] [points]"))
    XCTAssertNil(SweepRange(reply: "928000000 902000000 450"), "start after stop")
  }

  /// 2026-12-25: a span 10 kHz wide at 2.4 GHz widened to 14 kHz was taken for the one the analyzer had, and nothing was
  /// sent. The same span asked for again sends nothing, one the firmware keeps as zero span too.
  func testAnyChangeOfTheSpanIsSentAndTheSameSpanIsnt() {
    typealias Case = (said: (Int64, Int64), asked: (Int64, Int64), sent: Bool)
    var cases: [Case] = [
      ((902_000_000, 928_000_000), (902_000_000, 928_000_000), false),
      ((902_000_000, 928_000_000), (902_000_000, 928_000_100), true),
      ((2_400_000_200, 2_400_000_200), (2_400_000_000, 2_400_000_400), false),  // too narrow: zero span at the middle
      ((2_400_000_002, 2_400_000_002), (2_400_000_000, 2_400_000_003), false),  // its odd middle brought to an even one
      ((433_920_000, 433_920_010), (433_920_000, 433_920_010), false),  // a band of MULTI BAND's, as MEASURE leaves
      ((2_400_000_000, 2_400_000_450), (2_400_000_000, 2_400_000_450), false),  // just wide enough: kept as asked
    ]
    for middle: Int64 in [2_400_000_000, 900_000_000, 100_000_000] {
      let narrow = (middle - 5000, middle + 5000)
      cases.append((narrow, narrow, false))
      cases.append((narrow, (middle - 7000, middle + 7000), true))
      cases.append((narrow, (middle - 10_000, middle + 10_000), true))
    }
    for (said, asked, sent) in cases {
      let commands = SweepRange(start: asked.0, stop: asked.1).commands(
        from: SweepRange(start: said.0, stop: said.1, points: 450))
      XCTAssertEqual(!commands.isEmpty, sent, "\(said) asked for \(asked): \(commands)")
    }
  }

  /// Of two narrow bands that are both near the span the analyzer said, the one it is has the checkmark.
  func testTheNearestOfTwoNarrowBandsIsTheCurrentOne() {
    let bands = [
      BandPreset(name: "10 kHz", start: 2_399_995_000, stop: 2_400_005_000),
      BandPreset(name: "14 kHz", start: 2_399_993_000, stop: 2_400_007_000),
    ]
    for band in bands {
      XCTAssertEqual(BandPreset.current(of: bands, said: band.range, onScreen: nil)?.name, band.name)
    }
  }

  /// Start and stop are set in the order that never lets start pass stop: the analyzer would take the moment they
  /// meet for a zero span and reset its sweep time.
  func testCommandsNeverLetStartPassStop() {
    let ism915 = SweepRange(start: 902_000_000, stop: 928_000_000)
    let wifi = SweepRange(start: 2_400_000_000, stop: 2_483_500_000)
    let fm = SweepRange(start: 87_500_000, stop: 108_000_000)
    XCTAssertEqual(wifi.commands(from: ism915), ["sweep stop 2483500000", "sweep start 2400000000"])
    XCTAssertEqual(fm.commands(from: ism915), ["sweep start 87500000", "sweep stop 108000000"])
    XCTAssertEqual(ism915.commands(from: wifi), ["sweep start 902000000", "sweep stop 928000000"])
    XCTAssertEqual(ism915.commands(from: nil), ["sweep start 902000000", "sweep stop 928000000"])
    // Spans that share an edge: start set first would meet stop.
    let low = SweepRange(start: 902_000_000, stop: 915_000_000)
    let high = SweepRange(start: 915_000_000, stop: 928_000_000)
    XCTAssertEqual(high.commands(from: low), ["sweep stop 928000000", "sweep start 915000000"])
    XCTAssertEqual(low.commands(from: high), ["sweep start 902000000", "sweep stop 915000000"])
    // Every order, simulated as the firmware does it: start never ends up above stop on the way.
    let spans = BandPreset.builtIn.flatMap { $0 }.map(\.range) + [low, high]
    for from in spans {
      for to in spans {
        var current = from
        for line in to.commands(from: from) {
          let parts = line.split(separator: " ")
          let value = Int64(parts[2])!
          if parts[1] == "start" { current.start = value } else { current.stop = value }
          XCTAssertLessThan(current.start, current.stop, "\(from.label) to \(to.label): \(line)")
        }
        XCTAssertTrue(current.matches(to))
      }
    }
  }

  /// A span the analyzer can't take, refused with the reason (a tinySA Ultra+ on v1.4-345 with ENABLE ULTRA off set
  /// 902–928 MHz as zero span at 900 MHz, without a word).
  func testASpanTheAnalyzerCantTakeIsRefusedWithTheReason() {
    let asked = SweepRange(start: 902_000_000, stop: 928_000_000)
    let kept = SweepRange(start: 0, stop: 900_000_000)
    let ultra = Session.spanRefused(asked, set: SweepRange(start: 900_000_000, stop: 900_000_000), kept: kept)
    XCTAssertTrue(ultra.contains("CONFIG › MORE › ENABLE ULTRA"), ultra)
    XCTAssertTrue(ultra.hasSuffix("The span stays \(kept.label)."), ultra)
    let other = Session.spanRefused(
      SweepRange(start: 0, stop: 9_000_000_000), set: SweepRange(start: 0, stop: 7_300_000_000), kept: kept)
    XCTAssertFalse(other.contains("ULTRA"), other)
  }

  func testParsesFrequencies() {
    XCTAssertEqual(Frequency.parse("902M"), 902_000_000)
    XCTAssertEqual(Frequency.parse("2.4G"), 2_400_000_000)
    XCTAssertEqual(Frequency.parse("433.92 MHz"), 433_920_000)
    XCTAssertEqual(Frequency.parse("100k"), 100_000)
    XCTAssertEqual(Frequency.parse("915000000"), 915_000_000)
    XCTAssertEqual(Frequency.parse("2.4835GHz"), 2_483_500_000)
    XCTAssertEqual(Frequency.parse("1.2e9"), 1_200_000_000)
    XCTAssertNil(Frequency.parse("fast"))
    XCTAssertNil(Frequency.parse("-5M"))
    XCTAssertNil(Frequency.parse(""))
  }

  /// Typed in a box, a number alone is gigahertz under 10, megahertz from 10, hertz from 100,000; a unit as written.
  func testGuessesTheUnitOfATypedNumber() {
    XCTAssertEqual(Frequency.parseTyped("2.4"), 2_400_000_000)
    XCTAssertEqual(Frequency.parseTyped("0.5"), 500_000_000)
    XCTAssertEqual(Frequency.parseTyped("9.99"), 9_990_000_000)
    XCTAssertEqual(Frequency.parseTyped("10"), 10_000_000)
    XCTAssertEqual(Frequency.parseTyped(" 915 "), 915_000_000)
    XCTAssertEqual(Frequency.parseTyped("433.92"), 433_920_000)
    XCTAssertEqual(Frequency.parseTyped("5800"), 5_800_000_000)
    XCTAssertEqual(Frequency.parseTyped("915000000"), 915_000_000)
    XCTAssertEqual(Frequency.parseTyped("100 kHz"), 100_000)
    XCTAssertEqual(Frequency.parseTyped("100k"), 100_000)
    XCTAssertEqual(Frequency.parseTyped("2.4 GHz"), 2_400_000_000)
    XCTAssertEqual(Frequency.parseTyped("915M"), 915_000_000)
    XCTAssertEqual(Frequency.parseTyped("5 Hz"), 5)
    XCTAssertNil(Frequency.parseTyped("-2"))
    XCTAssertNil(Frequency.parseTyped("fast"))
    XCTAssertNil(Frequency.parseTyped(""))
  }

  func testFormatsFrequencies() {
    XCTAssertEqual(Frequency.format(902_000_000), "902 MHz")
    XCTAssertEqual(Frequency.format(2_483_500_000), "2483.5 MHz")
    XCTAssertEqual(Frequency.format(100_000), "100 kHz")
    XCTAssertEqual(Frequency.format(433_920_000), "433.92 MHz")
    XCTAssertEqual(Frequency.range(902_000_000, 928_000_000), "902–928 MHz")
    XCTAssertEqual(Frequency.range(2_400_000_000, 2_483_500_000), "2400–2483.5 MHz")
    XCTAssertEqual(Frequency.range(698_000_000, 1_095_000_000), "698–1095 MHz")
    XCTAssertEqual(Frequency.range(100_000, 30_000_000), "0.1–30 MHz")
    XCTAssertEqual(SweepRange(start: 87_500_000, stop: 108_000_000).label, "87.5–108 MHz")
  }

  /// A span within a hertz per megahertz is near enough for a band's checkmark.
  func testMatchesWithinAHertzPerMegahertz() {
    let asked = SweepRange(start: 433_050_000, stop: 434_790_000)
    XCTAssertTrue(asked.matches(SweepRange(start: 433_050_000, stop: 434_789_900, points: 450)))
    XCTAssertFalse(asked.matches(SweepRange(start: 433_000_000, stop: 434_790_000)))
  }

  /// The built-in bands are within a tinySA Ultra's range, and named once.
  func testBuiltInBands() {
    let bands = BandPreset.builtIn.flatMap { $0 }
    XCTAssertEqual(Set(bands.map(\.name)).count, bands.count)
    for band in bands {
      XCTAssertGreaterThan(band.range.stop, band.range.start, band.name)
      XCTAssertLessThanOrEqual(band.range.stop, 6_000_000_000, band.name)
    }
  }

  // MARK: The band the analyzer sweeps now (the Band menu's checkmark)

  private let list = [
    BandPreset(name: "433 MHz ISM", start: 433_050_000, stop: 434_790_000),
    BandPreset(name: "868", start: 863_000_000, stop: 870_000_000),
    BandPreset(name: "915", start: 902_000_000, stop: 928_000_000),
    BandPreset(name: "2.4 GHz", start: 2_400_000_000, stop: 2_483_500_000),
  ]

  /// The analyzer's own span: 902 to 928 MHz is 915, however it was set, and to within the analyzer's rounding (a
  /// hertz per megahertz). A span that's no band's checks none.
  func testTheBandWhoseStartAndStopTheAnalyzerSweeps() {
    func current(_ start: Int64, _ stop: Int64) -> String? {
      BandPreset.current(of: list, said: SweepRange(start: start, stop: stop, points: 450), onScreen: nil)?.name
    }
    XCTAssertEqual(current(902_000_000, 928_000_000), "915")
    XCTAssertEqual(current(901_999_500, 928_000_600), "915", "rounded by the analyzer")
    XCTAssertEqual(current(2_399_998_000, 2_483_501_500), "2.4 GHz", "more slack at more megahertz")
    XCTAssertNil(current(902_000_000, 927_000_000), "another stop")
    XCTAssertNil(current(901_990_000, 928_000_000), "10 kHz off isn't rounding")
    XCTAssertNil(current(900_000_000, 930_000_000))
    XCTAssertNil(current(915_000_000, 915_000_000), "zero span")
    XCTAssertNil(BandPreset.current(of: list, said: nil, onScreen: nil), "nothing known")
    XCTAssertNil(BandPreset.current(of: [], said: SweepRange(start: 902_000_000, stop: 928_000_000), onScreen: nil))
  }

  /// The screen's labels alone (a program has the analyzer, or nothing has read its span): rounded more, so a band
  /// within three of the sweep's points either end is the one, and the nearest of two.
  func testTheBandTheScreensLabelsShow() {
    func current(_ start: Int64, _ stop: Int64, of bands: [BandPreset]? = nil) -> String? {
      BandPreset.current(of: bands ?? list, said: nil, onScreen: SweepRange(start: start, stop: stop))?.name
    }
    XCTAssertEqual(current(902_000_000, 928_000_000), "915")
    XCTAssertEqual(current(902_100_000, 927_900_000), "915", "100 kHz off a 26 MHz span: the labels' rounding")
    XCTAssertNil(current(902_300_000, 928_000_000), "300 kHz is more than three points")
    XCTAssertEqual(current(433_050_000, 434_790_000), "433 MHz ISM")
    XCTAssertNil(current(433_000_000, 434_790_000), "50 kHz off a 1.74 MHz span isn't the band")
    XCTAssertEqual(BandPreset.onScreenSlack(SweepRange(start: 902_000_000, stop: 928_000_000)), 173_719)
    XCTAssertEqual(BandPreset.onScreenSlack(SweepRange(start: 100_000, stop: 110_000)), 1000, "a kilohertz at least")
    let two = [
      BandPreset(name: "wide", start: 902_000_000, stop: 928_000_000),
      BandPreset(name: "nearly", start: 902_100_000, stop: 928_000_000),
    ]
    XCTAssertEqual(current(902_090_000, 928_000_000, of: two), "nearly", "the nearer of two that fit")
    XCTAssertEqual(current(902_010_000, 928_000_000, of: two), "wide")
  }

  /// Both known. Where they agree the analyzer's own counts, being exact. Where they don't, the screen is the newer
  /// (a span typed on the tinySA shows there before anything reads it), so the labels count.
  func testTheScreenIsNewerThanTheLastSpanRead() {
    let read915 = SweepRange(start: 902_000_000, stop: 928_000_000, points: 450)
    // Agreeing, the labels a little off: the exact span decides, and it's 915.
    XCTAssertEqual(
      BandPreset.current(of: list, said: read915, onScreen: SweepRange(start: 902_050_000, stop: 927_950_000))?.name,
      "915")
    // The analyzer's span close to a band but not it, the labels agreeing with it: none (the labels alone would
    // have taken it for 915).
    XCTAssertNil(
      BandPreset.current(
        of: list, said: SweepRange(start: 902_100_000, stop: 928_000_000),
        onScreen: SweepRange(start: 902_100_000, stop: 928_000_000)))
    // 868 typed on the tinySA since the read: the screen shows it.
    XCTAssertEqual(
      BandPreset.current(of: list, said: read915, onScreen: SweepRange(start: 863_000_000, stop: 870_000_000))?.name,
      "868")
    // A span that's no band's on the screen, an old band in the last read: none.
    XCTAssertNil(
      BandPreset.current(of: list, said: read915, onScreen: SweepRange(start: 880_000_000, stop: 960_000_000)))
  }
}
