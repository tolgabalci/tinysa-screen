import XCTest

@testable import TinySAKit

/// The tinySA's level units (LEVEL › UNIT): the app knows the one shown, starts its peaks over on another, says it in
/// its text, and the reference level hold acts only in a decibel unit.
final class LevelUnitTests: XCTestCase {
  private let units = ["dBm", "dBmV", "dBµV", "dBV", "Vrms", "Vpp", "W", "RAW"]

  /// The screen with "dBm" under the reference level (rows 16 to 22), and the same with another unit's text there.
  private func screens() throws -> (dBm: Snapshot, other: Snapshot) {
    let dBm = try Fixture.screen("screen-915.png")
    var other = dBm
    for y in 15..<24 {
      for x in 0..<32 { other.pixels[y * other.width + x] = Snapshot.pixel(r: 0, g: 0, b: 0) }
    }
    for x in [4, 6, 8, 12, 14, 18, 20, 22] {  // a wider word, as "dBuV" draws
      for y in 16...22 { other.pixels[y * other.width + x] = Snapshot.pixel(r: 255, g: 255, b: 255) }
    }
    return (dBm, other)
  }

  func testEachUnitsOffsetOverDBm() {
    let offsets = units.map { LevelUnit($0).offset }
    XCTAssertEqual(offsets[0], 0)
    XCTAssertEqual(offsets[1] ?? 0, 46.99, accuracy: 0.01)
    XCTAssertEqual(offsets[2] ?? 0, 106.99, accuracy: 0.01)
    XCTAssertEqual(offsets[3] ?? 0, -13.01, accuracy: 0.01)
    XCTAssertEqual(offsets[4...].compactMap { $0 }, [], "Vrms, Vpp, W, RAW: not decibels")
    XCTAssertEqual(units.map { LevelUnit($0).isDecibels }, [true, true, true, true, false, false, false, false])
    // As `trace` lists it: the font's µ at 0x1D.
    XCTAssertEqual(LevelUnit(listed: "dB\u{1D}V"), LevelUnit("dBµV"))
    XCTAssertEqual(LevelUnit(listed: "dBuV"), LevelUnit("dBµV"))
    XCTAssertNil(LevelUnit(listed: ""))
    XCTAssertEqual(RollingHold.offset(unit: "dBmV") ?? 0, 46.99, accuracy: 0.01)
  }

  /// The unit's print under the reference level: the same whatever its colour, another for another unit, none for
  /// another screen's size.
  func testTheUnitsPrintOnTheScreen() throws {
    let (dBm, other) = try screens()
    let print = try XCTUnwrap(LevelUnit.print(on: dBm))
    XCTAssertNotEqual(LevelUnit.print(on: other), print)
    var white = dBm
    for y in 15..<24 {
      for x in 0..<32 {
        let (r, g, b) = white.rgb(x: x, y: y)
        if r > 150 || g > 150 || b > 150 { white.pixels[y * white.width + x] = Snapshot.pixel(r: 255, g: 255, b: 255) }
      }
    }
    XCTAssertEqual(LevelUnit.print(on: white), print, "green (set by hand) or white (AUTO)")
    let small = Snapshot(width: 320, height: 240, pixels: Array(repeating: 0, count: 320 * 240))
    XCTAssertNil(LevelUnit.print(on: small))
  }

  func testTheMarkersReadoutsArentTheUnit() throws {
    // Two pictures a second apart on the bench (build 460, a tinySA Ultra+ ZS406 on v1.4-345, eight markers placed):
    // the ▶ beside a marker's readout at the graph's left edge, rows 15 to 23, there in one and gone in the other. With
    // the graph's first columns in it, the print changed, the unit was taken as not known, and the Ref level hold put
    // AUTO back on.
    let arrow = try Fixture.screen("screen-unit-readout-arrow.png")
    let plain = try Fixture.screen("screen-unit-readout-plain.png")
    XCTAssertNotNil(LevelUnit.print(on: arrow))
    XCTAssertEqual(LevelUnit.print(on: arrow), LevelUnit.print(on: plain))
  }

  func testOneMoreLineInThePanelIsntAnotherUnit() throws {
    // A tinySA Ultra+ ZS406 on v1.4-345 (build 929): with the trigger armed (LEVEL › TRIGGER › NORMAL, "ARMED") or Trace
    // 1 on TABLE→TRACE ("Calc: TABLE"), the panel's lines close up from 16 rows apart to 12, "dBm" from rows 16–22 to
    // 12–18. Read at fixed rows the print changed, and the peaks started over as for another unit, as the trigger armed
    // and again as it went back to AUTO.
    let usual = try XCTUnwrap(LevelUnit.print(on: try Fixture.screen("screen-unit-usual.png")))
    XCTAssertEqual(LevelUnit.print(on: try Fixture.screen("screen-unit-armed.png")), usual, "ARMED")
    XCTAssertEqual(LevelUnit.print(on: try Fixture.screen("screen-unit-calc-table.png")), usual, "Calc: TABLE")
    XCTAssertEqual(LevelUnit.print(on: try Fixture.screen("screen-915.png")), usual)
  }

  /// A new print is a unit not known: the tinySA asked, and the unit it lists named with the print. The print seen
  /// again (back from another unit) is known at once.
  func testTheWatchKnowsTheUnit() throws {
    let (dBm, other) = try screens()
    let watch = UnitWatch()
    let changes = LockedValue<[String?]>([])
    let asked = LockedValue(0)
    watch.onChange = { unit in changes.value.append(unit?.name) }
    watch.wantsListing = { asked.value += 1 }
    let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    watch.seen(dBm, at: t0)
    XCTAssertEqual(asked.value, 1)
    XCTAssertNil(watch.unit)
    watch.seen(dBm, at: t0.addingTimeInterval(1))
    XCTAssertEqual(asked.value, 1, "asked again only after a while")
    watch.seen(dBm, at: t0.addingTimeInterval(6))
    XCTAssertEqual(asked.value, 2)
    watch.listed(.dBm)
    XCTAssertEqual(watch.unit, .dBm)
    watch.seen(other, at: t0.addingTimeInterval(7))
    XCTAssertNil(watch.unit, "another unit, not known yet")
    XCTAssertEqual(asked.value, 3)
    watch.listed(LevelUnit("dBµV"))
    watch.seen(dBm, at: t0.addingTimeInterval(8))
    XCTAssertEqual(watch.unit, .dBm, "known by its print")
    XCTAssertEqual(asked.value, 3)
    XCTAssertEqual(changes.value, [nil, "dBm", nil, "dBµV", "dBm"])
    var stale = other
    stale.levelsMayBeStale = true
    watch.seen(stale, at: t0.addingTimeInterval(9))
    XCTAssertEqual(watch.unit, .dBm, "a picture marked as maybe stale says nothing")
  }

  func testTheWatchWaitsForTheSetUpsReadAndTakesItsUnit() throws {
    // While the set-up made as the tinySA is found reads (`mayList` false), the watch doesn't ask: the read lists the
    // unit itself, and the first print after it is that unit's.
    let (dBm, _) = try screens()
    let watch = UnitWatch()
    let asked = LockedValue(0)
    let allowed = LockedValue(false)
    watch.wantsListing = { asked.value += 1 }
    watch.mayList = { allowed.value }
    let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    watch.seen(dBm, at: t0)
    watch.seen(dBm, at: t0.addingTimeInterval(6))
    XCTAssertEqual(asked.value, 0)
    allowed.value = true
    watch.seen(dBm, at: t0.addingTimeInterval(7))
    XCTAssertEqual(asked.value, 1, "asked as soon as it may be")
    // The set-up's read before any picture: the first print is named by it, and nothing is asked.
    let fresh = UnitWatch()
    let freshAsked = LockedValue(0)
    fresh.wantsListing = { freshAsked.value += 1 }
    fresh.listed(.dBm)
    fresh.seen(dBm, at: t0)
    XCTAssertEqual(fresh.unit, .dBm)
    XCTAssertEqual(freshAsked.value, 0)
  }

  /// Another unit on the screen: the peak hold starts over, never mixing levels of two units, live and in replays,
  /// once two pictures in a row show it. One picture alone is the tinySA redrawing its panel, "dBm" half drawn (a
  /// tinySA on v1.4-345 lost its held peaks on RBW, MEASURE and MULTI BAND changes): the hold keeps its peaks. In a
  /// unit that isn't decibels it stands aside.
  func testThePeakHoldStartsOverOnAnotherUnitAndStandsAsideInLinearOnes() throws {
    let (dBm, other) = try screens()
    let scale = GraphScale(level0: -10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    for name in units {
      let hold = PeakHold()
      hold.unit = LevelUnit(name)
      hold.add(dBm, at: t0, labels: scale)
      if LevelUnit(name).isDecibels {
        XCTAssertEqual(hold.state?.unit, name, name)
        XCTAssertEqual(hold.state?.since, t0, name)
        hold.add(other, at: t0.addingTimeInterval(1), labels: scale)
        hold.add(dBm, at: t0.addingTimeInterval(2), labels: scale)
        XCTAssertEqual(hold.state?.since, t0, "\(name): one picture of a half-drawn panel changes nothing")
        hold.add(other, at: t0.addingTimeInterval(3), labels: scale)
        XCTAssertEqual(hold.state?.since, t0, "\(name): not yet")
        hold.add(other, at: t0.addingTimeInterval(4), labels: scale)
        XCTAssertEqual(hold.state?.since, t0.addingTimeInterval(4), "\(name): started over")
      } else {
        XCTAssertNil(hold.state, "\(name): stands aside")
      }
    }
  }

  /// The levels' text says the unit: labels, the box, the List and its CSV, a recording's packed state.
  func testTheTextSaysTheUnit() throws {
    for name in units.prefix(4) {
      XCTAssertEqual(PeakHold.level(-45.25, resolution: 0.1, unit: name), "−45.2 \(name)")
      XCTAssertEqual(PeakHold.level(-45.25, resolution: 1, unit: name), "−45 \(name)")
    }
    XCTAssertEqual(PeakHold.level(-45, resolution: 1), "−45 dBm", "not known: dBm")
    let peak = PeakHold.Peak(number: 1, column: 100, row: 50, frequency: 915_000_000, level: 62.4, time: nil)
    XCTAssertEqual(peak.label(unit: "dBµV"), ["915 MHz", "62 dBµV"])
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24])
    let scale = GraphScale(level0: 110, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let state = PeakHold.State(
      graph: graph, rows: Array(repeating: 50, count: 450), scale: scale, peaks: [peak],
      since: Date(timeIntervalSinceReferenceDate: 800_000_000), window: 30, unit: "dBµV")
    XCTAssertTrue(state.readouts().last?.hasSuffix("62 dBµV") == true, state.readouts().joined(separator: " / "))
    XCTAssertEqual(PeakHold.State(packed: state.packed), state, "a recording's state keeps it")
    let moment = PeakMoment(time: state.since, state: state)
    XCTAssertEqual(moment.unit, "dBµV", "a GIF's own hold writes the window's unit, not dBm")
    XCTAssertEqual(moment.at(state.since.addingTimeInterval(1)).unit, "dBµV")
    var list = PeakLog()
    var timed = state
    timed.peaks[0].time = Date(timeIntervalSinceReferenceDate: 800_000_000)
    list.update(with: timed)
    XCTAssertEqual(list.unit, "dBµV")
    XCTAssertTrue(list.csv().hasPrefix("Peak,Time,Frequency (MHz),Level (dBµV),First seen,Last seen,Duration (s),Sweeps,Width (MHz)\n"))
    XCTAssertEqual(list.entries.first?.dBm, "62")
  }

  /// Programs' replies with levels say the unit when it isn't dBm.
  func testRepliesSayTheUnit() {
    var reply = ControlReply(ok: true)
    reply.peaks = [PeakReading(frequency: 915_000_000, level: 62.4)]
    for name in units {
      let automation = Automation(session: Session(), isApp: true, version: "test")
      automation.levelUnit = { LevelUnit(name) }
      XCTAssertEqual(automation.withUnit(reply).unit, name == "dBm" ? nil : name, name)
    }
    let automation = Automation(session: Session(), isApp: true, version: "test")
    automation.levelUnit = { LevelUnit("dBµV") }
    XCTAssertNil(automation.withUnit(ControlReply(ok: true)).unit, "no levels, no unit")
  }

  /// The reference level hold acts only in a known decibel unit (its margins are decibels, the same in each), and lets
  /// go as the unit changes, AUTO back on when it had set the level.
  func testTheReferenceHoldOnlyInDecibels() throws {
    var rules = ReferenceHold.Rules()
    let look = ReferenceHold.Look(top: 10, division: 10, auto: true, highest: nil, start: 902_000_000, stop: 928_000_000)
    _ = rules.step(look, at: Date(), holdFor: 300, recording: false, mayAct: true)
    var raised = look
    raised.top = 20
    XCTAssertEqual(rules.step(raised, at: Date(), holdFor: 300, recording: false, mayAct: true).action, .hold(20))
    XCTAssertEqual(rules.unitChanged(at: Date()).action, .auto)
    XCTAssertNil(rules.held)
    XCTAssertNil(rules.unitChanged(at: Date()).action, "nothing held: nothing sent")
    // The class: no step at all in a unit that isn't decibels, or none known.
    let burst = try Fixture.screen("screen-915-burst.png")
    for name in units + [nil] {
      let hold = ReferenceHold()
      hold.holdSeconds = { 300 }
      hold.mayAct = { true }
      hold.unit = { name.map(LevelUnit.init) }
      let sent = LockedValue<[String]>([])
      hold.send = { commands, done in
        sent.value += commands
        done(true)
      }
      hold.seen(burst, at: Date())
      if let name, LevelUnit(name).isDecibels { continue }  // its labels read first (Vision): not waited for here
      XCTAssertEqual(sent.value, [], name ?? "not known")
      XCTAssertNil(hold.held, name ?? "not known")
    }
  }
}
