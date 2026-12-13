import XCTest

@testable import TinySAKit

/// Wideband signals on the held line (`Plateaus`): synthetic held lines, 450 columns, the floor at row 200, 0.4 dB a
/// row, so the default Minimum height of 6 dB is 15 rows.
final class PlateausTests: XCTestCase {
  static let floor = 200
  static let dbPerRow = 0.4
  let rule = Plateaus.Rule(minimum: 15)

  /// A held line of noise (±1.6 dB) with `shapes` laid over it, each a level in dB over the floor at a column.
  static func line(seed: UInt64 = 1, _ shapes: (Int) -> Double?...) -> [Int?] {
    var random = Seeded(seed)
    return (0..<450).map { c in
      let noise = Double(random.next() % 9) - 4  // rows
      let db = shapes.compactMap { $0(c) }.max() ?? -.infinity
      let row = Double(floor) - max(db / dbPerRow, noise)
      return Int(row.rounded())
    }
  }

  /// A flat-topped block: `level` dB, from `left` to `right` (the −6 dB edges, in columns), with a skirt one column
  /// wide either side and up to `ripple` dB of irregular ripple on top, another for each `phase`. A regular ripple of
  /// 4 dB a channel apart is a comb (`testAHoppersCombIsNoPlateau`).
  static func block(_ left: Double, _ right: Double, _ level: Double, ripple: Double = 0, phase: Double = 0)
    -> (Int) -> Double?
  {
    { c in
      let x = Double(c)
      // A trapezoid whose −6 dB points are at left and right, 12 dB a column on its sides.
      let inside = min(x - left, right - x)
      guard inside >= -0.5 else { return nil }
      // Ripple as a max hold of OFDM leaves it: irregular, column to column.
      var random = Seeded(UInt64(c) &* 7919 &+ UInt64(phase * 1000))
      let r = Double(random.next() % 2001) / 1000 - 1
      return level + ripple * r - (inside >= 0.5 ? 0 : 6 - 12 * inside)
    }
  }

  static func carrier(_ column: Int, _ level: Double, width: Int = 1) -> (Int) -> Double? {
    { c in
      let d = abs(c - column)
      return d < width ? level : d == width ? level - 12 : d == width + 1 ? level - 30 : nil
    }
  }

  /// An 80 MHz Wi-Fi channel on 5.15–5.85 GHz (1.56 MHz a column), ±2 dB of ripple: one plateau at its centre and
  /// width.
  func testAWiFiChannelIsOnePlateauAtItsCentre() {
    let left = 175.0
    let right = left + 80 / (700.0 / 450)
    let found = Plateaus.find(held: Self.line(Self.block(left, right, 30, ripple: 2)), floor: Self.floor, rule: rule)
    XCTAssertEqual(found.count, 1, "\(found)")
    guard let p = found.first else { return }
    XCTAssertEqual(p.centre, (left + right) / 2, accuracy: 1)
    XCTAssertEqual(p.width, right - left, accuracy: 2)
    XCTAssertEqual(Double(Self.floor) - p.top, 30 / Self.dbPerRow, accuracy: 2.0 / Self.dbPerRow)
    XCTAssertFalse(p.cut)
  }

  /// The block's highest column moving across it from state to state: one number throughout.
  func testTheTopMovingInsideTheBlockKeepsItsNumber() {
    var tracker = Plateaus.Tracker()
    var numbers = Set<Int>()
    for k in 0..<20 {
      if ProcessInfo.processInfo.environment["PLATEAUS_TRACE"] == "\(k)" { Plateaus.trace = { print("TRACE", $0) } }
      defer { Plateaus.trace = nil }
      let held = Self.line(seed: UInt64(k + 1), Self.block(175, 226, 30, ripple: 2, phase: Double(k) * 0.9))
      let found = tracker.update(held: held, floor: Self.floor, rule: rule)
      XCTAssertEqual(found.count, 1, "state \(k)")
      numbers.formUnion(found.map(\.number))
    }
    XCTAssertEqual(numbers, [1])
  }

  /// Two 20 MHz channels side by side (13 columns each): 6 dB apart, two; equal with a 4 dB dip, two; equal with no
  /// dip, one.
  func testAdjacentChannels() {
    if ProcessInfo.processInfo.environment["PLATEAUS_TRACE"] != nil { Plateaus.trace = { print("TRACE", $0) } }
    defer { Plateaus.trace = nil }
    let w = 20 / (700.0 / 450)
    let apart = Plateaus.find(
      held: Self.line(Self.block(100, 100 + w, 30), Self.block(100 + w, 100 + 2 * w, 24)), floor: Self.floor,
      rule: rule)
    XCTAssertEqual(apart.count, 2, "6 dB apart: \(apart)")
    if apart.count == 2 {
      XCTAssertEqual(apart[0].right, 100 + w, accuracy: 1.5)
      XCTAssertEqual(apart[1].left, 100 + w, accuracy: 1.5)
    }
    let dip: (Int) -> Double? = { c in abs(Double(c) - (100 + w)) < 1 ? 26 : nil }
    let dipped = Plateaus.find(
      held: Self.line(Self.block(100, 100 + w - 0.5, 30), Self.block(100 + w + 0.5, 100 + 2 * w, 30), dip),
      floor: Self.floor, rule: rule)
    XCTAssertEqual(dipped.count, 2, "a 4 dB dip: \(dipped)")
    let joined = Plateaus.find(
      held: Self.line(Self.block(100, 100 + 2 * w, 30)), floor: Self.floor, rule: rule)
    XCTAssertEqual(joined.count, 1, "no dip: \(joined)")
  }

  /// A carrier 8 dB over a block: the block's level leaves it out, and it's the block's spike (a row of its own).
  func testACarrierOnABlockKeepsItsOwn() {
    let found = Plateaus.find(
      held: Self.line(Self.block(150, 200, 30), Self.carrier(170, 38)), floor: Self.floor, rule: rule)
    XCTAssertEqual(found.count, 1, "\(found)")
    guard let p = found.first else { return }
    XCTAssertEqual(p.spikes, [170])
    XCTAssertEqual(Double(Self.floor) - p.top, 30 / Self.dbPerRow, accuracy: 1)
    XCTAssertEqual(p.centre, 175, accuracy: 1)
  }

  /// RFID's 902–928 MHz filled in (a channel every 8.65 columns, 4 dB dips between): a comb, no plateau.
  func testAHoppersCombIsNoPlateau() {
    let spacing = 0.5 / (26.0 / 450)
    let comb: (Int) -> Double? = { c in
      let x = Double(c) - 13
      guard x >= 0, x <= 49 * spacing + 1 else { return nil }
      let phase = x.truncatingRemainder(dividingBy: spacing) / spacing
      return 30 - 4 * (0.5 + 0.5 * cos(2 * .pi * phase + .pi))
    }
    let (found, combs) = Plateaus.analyse(held: Self.line(comb), floor: Self.floor, rule: rule)
    XCTAssertEqual(found, [], "\(found)")
    XCTAssertEqual(combs.count, 1)
  }

  /// A block cut by the graph's right edge: its width is at least what shows.
  func testABlockCutByTheEdge() {
    let found = Plateaus.find(held: Self.line(Self.block(420, 480, 30)), floor: Self.floor, rule: rule)
    XCTAssertEqual(found.count, 1)
    XCTAssertEqual(found.first?.cutRight, true)
    XCTAssertEqual(found.first?.cutLeft, false)
    XCTAssertEqual(Plateaus.widthText(40e6, cut: true), "≥ 40 MHz")
  }

  /// A carrier two columns wide isn't wide.
  func testACarrierIsNoPlateau() {
    XCTAssertEqual(Plateaus.find(held: Self.line(Self.carrier(200, 40, width: 2)), floor: Self.floor, rule: rule), [])
    XCTAssertEqual(Plateaus.find(held: Self.line(Self.carrier(200, 40)), floor: Self.floor, rule: rule), [])
  }

  /// A block growing from 3 to 6 columns and back is a plateau from one width going up, and stops being one only
  /// under 2/3 of it going down: once each way.
  func testTheWidthHasHysteresis() {
    var tracker = Plateaus.Tracker()
    var states: [Bool] = []
    for columns in [3, 4, 5, 6, 5, 4, 3, 2] {
      let flat: (Int) -> Double? = { c in c >= 200 && c < 200 + columns ? 30 : nil }
      states.append(!tracker.update(held: Self.line(flat), floor: Self.floor, rule: rule).isEmpty)
    }
    let changes = zip(states, states.dropFirst()).filter { $0 != $1 }.count
    XCTAssertEqual(changes, 2, "\(states)")
    XCTAssertEqual(states.first, false)
    XCTAssertEqual(states.last, false)
  }

  /// A plateau's presence: any `reach` columns side by side inside it, MH over the sweep's floor.
  func testAPlateauIsSeenByAnySliceOfIt() {
    let p = Plateaus.Plateau(left: 100, right: 150, top: 120, highest: 118)
    var live = [Int?](repeating: 200, count: 450)
    XCTAssertFalse(p.seen(live: live, liveFloor: 200, minimum: 15, reach: 2))
    live[140] = 180
    XCTAssertFalse(p.seen(live: live, liveFloor: 200, minimum: 15, reach: 2), "one column")
    live[141] = 182
    XCTAssertTrue(p.seen(live: live, liveFloor: 200, minimum: 15, reach: 2))
    live[140] = 200
    live[141] = 200
    live[160] = 150
    live[161] = 150
    XCTAssertFalse(p.seen(live: live, liveFloor: 200, minimum: 15, reach: 2), "outside it")
  }

  func testWidthText() {
    XCTAssertEqual(Plateaus.widthText(78.3e6), "78 MHz")
    XCTAssertEqual(Plateaus.widthText(1.62e6), "1.6 MHz")
    XCTAssertEqual(Plateaus.widthText(310e3), "310 kHz")
    XCTAssertEqual(Plateaus.widthText(158e6), "160 MHz")
    XCTAssertEqual(Plateaus.widthText(2e6), "2 MHz")
  }
}

/// A small seeded generator, the same numbers on every Mac.
struct Seeded: RandomNumberGenerator {
  var state: UInt64
  init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
  mutating func next() -> UInt64 {
    state ^= state << 13
    state ^= state >> 7
    state ^= state << 17
    return state
  }
}
