import XCTest

@testable import TinySAKit

/// The tinySA Ultra's number keypad read from its picture, and a value typed on the Mac checked against its keys and
/// drawn on its value line in its own glyphs.
final class NumberKeypadTests: XCTestCase {
  /// The frequency keypads a tinySA Ultra+ drew (v1.4-333 and v1.4-345): START with nothing typed, CENTER with its
  /// range as help, and CENTER with 45 typed. Each read as G, M and k, with a glyph for every key.
  func testRealFrequencyKeypads() throws {
    for name in ["screen-keypad.png", "screen-keypad-center.png", "screen-keypad-center-45.png"] {
      let keypad = try XCTUnwrap(NumberKeypad.of(try Fixture.screen(name)), name)
      XCTAssertEqual(keypad.layout, .frequency, name)
      XCTAssertEqual(Set(keypad.glyphs.keys), Set("0123456789.GMk"), name)
      XCTAssertTrue(keypad.draws("2433.5M"), name)
      XCTAssertFalse(keypad.draws("-30"), "\(name): no minus key")
    }
    for name in ["screen-915.png", "screen-menu.png", "screen-name-keyboard.png", "screen-browser.png"] {
      XCTAssertNil(NumberKeypad.of(try Fixture.screen(name)), name)
    }
  }

  /// "45" drawn over CENTER's keypad, its range shown as help, is what the tinySA drew when 4 and 5 were typed on its
  /// own keys: the value line the same pixel for pixel, the help covered.
  func testTheValueLineAsTheTinySADrawsIt() throws {
    let empty = try Fixture.screen("screen-keypad-center.png")
    let typed = try Fixture.screen("screen-keypad-center-45.png")
    let keypad = try XCTUnwrap(NumberKeypad.of(empty))
    let overlay = try XCTUnwrap(keypad.overlay("45"))
    let laid = Self.lay(overlay, over: empty)
    var different = 0
    for y in 0..<320 {
      for x in 0..<480 where laid.pixels[y * 480 + x] != typed.pixels[y * 480 + x] { different += 1 }
    }
    XCTAssertEqual(different, 0)
    // Clear above the line: the keys show through, and so does the keypad's name.
    XCTAssertEqual(laid.pixels[100 * 480 + 100], empty.pixels[100 * 480 + 100])
    XCTAssertEqual(laid.pixels[303 * 480 + 20], empty.pixels[303 * 480 + 20])
  }

  /// Where typed characters go, as the firmware's draw_numeric_input places them: digits grouped in threes from the
  /// period with 12 pixels before a group, 2 before the rest; the minus out of the groups; a unit 2 pixels on.
  func testPositions() {
    func xs(_ text: String) -> [Int] { NumberKeypad.positions(text).map(\.x) }
    XCTAssertEqual(xs("45"), [66, 84])
    XCTAssertEqual(xs("2433.5M"), [66, 94, 112, 130, 148, 166, 184])
    XCTAssertEqual(xs("915000000"), [66, 84, 102, 130, 148, 166, 194, 212, 230])
    XCTAssertEqual(xs("-30"), [66, 84, 102])
    XCTAssertEqual(xs("1.25"), [66, 84, 102, 120])
    XCTAssertEqual(NumberKeypad.positions("915M").map(\.character), Array("915M"))
  }

  /// A keypad of each layout but PPB's, as a tinySA Ultra+ drew them (v1.4-345), told apart by their right column:
  /// CENTER (G, M, k), REF LEVEL (µ, m, −), ATTENUATE (three blank keys, ENT at the bottom right), SWEEP SECONDS (two
  /// blank keys, m) and SCALE (n, µ, m, with 100 to 500 and 10 to 50 in a smaller font where 7 to 4 are elsewhere).
  func testRealKeypadsOfEveryLayout() throws {
    let expected: [(name: String, layout: NumberKeypad.Layout, characters: String)] = [
      ("screen-keypad-center.png", .frequency, ".0123456789GMk"),
      ("screen-keypad-ref-level.png", .level, "-.0123456789mu"),
      ("screen-keypad-attenuate.png", .plain, ".0123456789"),
      ("screen-keypad-sweep-time.png", .time, ".0123456789m"),
      ("screen-keypad-scale.png", .scale, ".0125mnu"),
    ]
    var seen: [Character: [Bool]] = [:]
    var keypads: [NumberKeypad.Layout: NumberKeypad] = [:]
    for (name, layout, characters) in expected {
      let screen = try Fixture.screen(name)
      XCTAssertEqual(ScreenState.of(screen), .numberKeypad, name)
      let keypad = try XCTUnwrap(NumberKeypad.of(screen), name)
      XCTAssertEqual(keypad.layout, layout, name)
      XCTAssertEqual(Set(keypad.glyphs.keys), Set(characters), name)
      // One font: a character's glyph is the same on every keypad with a key for it.
      for (character, glyph) in keypad.glyphs {
        if let earlier = seen[character] { XCTAssertEqual(glyph, earlier, "\(name): \(character)") }
        seen[character] = glyph
      }
      keypads[layout] = keypad
    }
    // µ sits on the line, below the font's top, which M reaches.
    let level = try Fixture.screen("screen-keypad-ref-level.png")
    let frequency = try Fixture.screen("screen-keypad-center.png")
    XCTAssertGreaterThan(try XCTUnwrap(NumberKeypad.ink(on: level, column: 3, row: 0)).top, 25)
    XCTAssertEqual(try XCTUnwrap(NumberKeypad.ink(on: frequency, column: 3, row: 1)).top, 25)

    XCTAssertTrue(keypads[.level]?.draws("-30m") == true)
    XCTAssertTrue(keypads[.level]?.draws("12.5u") == true)
    XCTAssertFalse(keypads[.level]?.draws("30k") == true)
    XCTAssertTrue(keypads[.plain]?.draws("10") == true)
    XCTAssertFalse(keypads[.plain]?.draws("10m") == true)
    XCTAssertFalse(keypads[.plain]?.draws("-10") == true)
    XCTAssertTrue(keypads[.time]?.draws("250m") == true)
    // SCALE has keys for 0, 1, 2 and 5 only: the rest drawn with glyphs known from a keypad read before.
    let scale = try Fixture.screen("screen-keypad-scale.png")
    let alone = try XCTUnwrap(NumberKeypad.of(scale))
    XCTAssertFalse(alone.draws("3"))
    XCTAssertTrue(alone.draws("25m"))
    XCTAssertTrue(try XCTUnwrap(NumberKeypad.of(scale, known: try XCTUnwrap(keypads[.frequency]).glyphs)).draws("3"))
  }

  /// PPB's keypad, never drawn on the bench (its CONFIG menu is the calibration's): REF LEVEL's with CENTER's M and k
  /// in place of µ and m, as its keypad table has them. M reaching the font's top tells it from a level's.
  func testThePPBKeypad() throws {
    let frequency = try Fixture.screen("screen-keypad-center.png")
    let level = try Fixture.screen("screen-keypad-ref-level.png")
    let m = Self.glyph(frequency, column: 3, row: 1)
    let k = Self.glyph(frequency, column: 3, row: 2)
    let ppb = Self.keys(level, [(3, 0, m), (3, 1, k)])
    XCTAssertEqual(ScreenState.of(ppb), .numberKeypad)
    let keypad = try XCTUnwrap(NumberKeypad.of(ppb))
    XCTAssertEqual(keypad.layout, .ppb)
    XCTAssertTrue(keypad.draws("-12k"))
    XCTAssertEqual(keypad.glyphs["M"], m)
  }

  /// Where the firmware finds each key (keypad_apply_touch): four columns of 120 pixels and four rows of 72, from the
  /// keypad tables of v1.4-345; the value line below takes no touch.
  func testKeysWhereTheFirmwareFindsThem() {
    func keys(_ layout: NumberKeypad.Layout) -> [NumberKeypad.Key] {
      (0..<4).flatMap { row in (0..<4).map { column in layout.key(atX: column * 120 + 60, y: row * 72 + 36) } }
    }
    func c(_ s: String) -> NumberKeypad.Key { .characters(s) }
    let bottom: [NumberKeypad.Key] = [c("0"), c("."), .erase, .unit(nil)]
    XCTAssertEqual(
      keys(.frequency),
      [c("7"), c("8"), c("9"), .unit("G"), c("4"), c("5"), c("6"), .unit("M"), c("1"), c("2"), c("3"), .unit("k")]
        + bottom)
    XCTAssertEqual(
      keys(.level),
      [c("7"), c("8"), c("9"), .unit("u"), c("4"), c("5"), c("6"), .unit("m"), c("1"), c("2"), c("3"), c("-")] + bottom)
    XCTAssertEqual(
      keys(.ppb),
      [c("7"), c("8"), c("9"), .unit("M"), c("4"), c("5"), c("6"), .unit("k"), c("1"), c("2"), c("3"), c("-")] + bottom)
    XCTAssertEqual(
      keys(.plain), [c("7"), c("8"), c("9"), .none, c("4"), c("5"), c("6"), .none, c("1"), c("2"), c("3"), .none] + bottom)
    XCTAssertEqual(
      keys(.time), [c("7"), c("8"), c("9"), .none, c("4"), c("5"), c("6"), .none, c("1"), c("2"), c("3"), .unit("m")] + bottom)
    XCTAssertEqual(
      keys(.scale),
      [c("100"), c("200"), c("500"), .unit("n"), c("10"), c("20"), c("50"), .unit("u"), c("1"), c("2"), c("5"), .unit("m")]
        + bottom)
    // A key's edges, and the line below the keys.
    XCTAssertEqual(NumberKeypad.Layout.frequency.key(atX: 0, y: 0), c("7"))
    XCTAssertEqual(NumberKeypad.Layout.frequency.key(atX: 479, y: 287), .unit(nil))
    XCTAssertEqual(NumberKeypad.Layout.frequency.key(atX: 120, y: 72), c("5"))
    XCTAssertEqual(NumberKeypad.Layout.frequency.key(atX: 300, y: 288), .none)
    XCTAssertEqual(NumberKeypad.Layout.frequency.key(atX: 10, y: 319), .none)
  }

  /// The tinySA's own line, as its num_keypad_click changes it: digits and one period up to 12 characters, SCALE's 10
  /// to 500 without that check, the minus turning the sign; nil when the key closes the keypad.
  func testTheTinySAsOwnLineAfterAKey() {
    func after(_ key: NumberKeypad.Key, _ line: String) -> String? { NumberKeypad.after(key, on: line) }
    XCTAssertEqual(after(.characters("5"), ""), "5")
    XCTAssertEqual(after(.characters("."), "5"), "5.")
    XCTAssertEqual(after(.characters("."), "5.2"), "5.2", "one period")
    XCTAssertEqual(after(.characters("-"), ""), "-")
    XCTAssertEqual(after(.characters("-"), "30"), "-30")
    XCTAssertEqual(after(.characters("-"), "-30"), "30")
    XCTAssertEqual(after(.characters("100"), "1"), "1100")
    XCTAssertEqual(after(.characters("1"), "123456789012"), "123456789012", "12 at most")
    XCTAssertEqual(after(.characters("100"), "123456789012"), "123456789012100")
    XCTAssertEqual(after(.erase, "45"), "4")
    XCTAssertNil(after(.erase, ""), "the keypad cancelled")
    XCTAssertNil(after(.unit("M"), "45"))
    XCTAssertNil(after(.unit(nil), ""))
    XCTAssertEqual(after(.none, "45"), "45")
  }

  /// What the tinySA's own line shows, read from its pictures: nothing on every keypad as it opened (its help shown
  /// on CENTER's), 45 where 4 and 5 were typed on its keys, and values drawn as its firmware draws them; nil for a line
  /// it wouldn't draw.
  func testReadingTheTinySAsOwnLine() throws {
    let center = try Fixture.screen("screen-keypad-center.png")
    let keypad = try XCTUnwrap(NumberKeypad.of(center))
    for name in [
      "screen-keypad.png", "screen-keypad-center.png", "screen-keypad-ref-level.png", "screen-keypad-attenuate.png",
      "screen-keypad-sweep-time.png", "screen-keypad-scale.png",
    ] {
      let screen = try Fixture.screen(name)
      XCTAssertEqual(try XCTUnwrap(NumberKeypad.of(screen), name).typed(on: screen), "", name)
    }
    XCTAssertEqual(keypad.typed(on: try Fixture.screen("screen-keypad-center-45.png")), "45")
    for value in ["7", "2433.5", "915000000", "0.001", "123456789012"] {
      XCTAssertEqual(keypad.typed(on: Self.lay(try XCTUnwrap(keypad.overlay(value)), over: center)), value, value)
    }
    let level = try Fixture.screen("screen-keypad-ref-level.png")
    let levels = try XCTUnwrap(NumberKeypad.of(level))
    XCTAssertEqual(levels.typed(on: Self.lay(try XCTUnwrap(levels.overlay("-30.5")), over: level)), "-30.5")
    // A stray pixel on the line, or a digit drawn out of its place: not a line the tinySA draws.
    var stray = Self.lay(try XCTUnwrap(keypad.overlay("45")), over: center)
    stray.pixels[300 * 480 + 300] = Snapshot.pixel(r: 0, g: 0, b: 0)
    XCTAssertNil(keypad.typed(on: stray))
    var shifted = try Fixture.screen("screen-keypad-center-45.png")
    for y in 292..<320 {
      for x in stride(from: 479, to: 64, by: -1) { shifted.pixels[y * 480 + x] = shifted.pixels[y * 480 + x - 1] }
    }
    XCTAssertNil(keypad.typed(on: shifted))
  }

  /// A keypad still being drawn (its keys first, its line last) isn't read: the layout could be wrong.
  func testAKeypadHalfDrawn() throws {
    var half = try Fixture.screen("screen-keypad-center.png")
    for y in 288..<320 {
      for x in 0..<480 { half.pixels[y * 480 + x] = Snapshot.pixel(r: 0, g: 0, b: 0) }
    }
    XCTAssertEqual(ScreenState.of(half), .numberKeypad)
    XCTAssertNil(NumberKeypad.of(half))
  }

  /// The units a letter typed stands for, keypad by keypad: m is M (MHz) on a frequency keypad and milli elsewhere.
  func testUnits() {
    let frequency = NumberKeypad.Layout.frequency
    XCTAssertEqual(Array("kKmMgG").map { frequency.unit(for: $0) }, Array("kkMMGG"))
    XCTAssertNil(frequency.unit(for: "u"))
    XCTAssertNil(frequency.unit(for: "x"))
    let level = NumberKeypad.Layout.level
    XCTAssertEqual(Array("mMuUµμ").map { level.unit(for: $0) }, Array("mmuuuu"))
    XCTAssertNil(level.unit(for: "k"))
    XCTAssertNil(NumberKeypad.Layout.plain.unit(for: "m"))
    XCTAssertEqual(NumberKeypad.Layout.time.unit(for: "M"), "m")
    XCTAssertNil(NumberKeypad.Layout.time.unit(for: "u"))
    XCTAssertEqual(Array("nmu").map { NumberKeypad.Layout.scale.unit(for: $0) }, Array("nmu"))
    XCTAssertEqual(Array("mk").map { NumberKeypad.Layout.ppb.unit(for: $0) }, Array("Mk"))
    XCTAssertEqual(NumberKeypad.Layout.allCases.filter(\.hasMinus), [.level, .ppb])
  }

  /// `text` closes an open keypad from v1.4-109 on (the shell's own thread, the keypad's loop ending on it).
  func testFirmwareThatTakesTypedValues() {
    for version in ["v1.4-109", "v1.4-333", "v1.4-345", "tinySA4_v1.4-345-gf38c7d7", "v1.4-400", "v1.5-2", "v2.0"] {
      XCTAssertTrue(NumberKeypad.takesTypedValues(firmware: version), version)
    }
    for version in [nil, "", "v1.4-108", "v1.4-105", "tinySA4_v1.4-60-g1234abc", "v1.3-500", "v1.4", "unknown"] {
      XCTAssertFalse(NumberKeypad.takesTypedValues(firmware: version), version ?? "nil")
    }
  }

  /// A value typed: what the keypad's own keys allow.
  func testTyping() {
    var entry = KeypadEntry(layout: .frequency)
    XCTAssertNil(entry.command)
    XCTAssertFalse(entry.type("M"), "a unit before any digit")
    XCTAssertFalse(entry.type("-"), "no minus key")
    XCTAssertFalse(entry.type("x"))
    for c in "915,5" { XCTAssertTrue(entry.type(c)) }
    XCTAssertFalse(entry.type("."), "a second period")
    XCTAssertTrue(entry.type("m"))
    XCTAssertEqual(entry.text, "915.5M")
    XCTAssertFalse(entry.type("1"), "a digit after the unit")
    XCTAssertTrue(entry.type("k"), "another unit in its place")
    XCTAssertEqual(entry.command, "text 915.5k")
    XCTAssertTrue(entry.erase())
    XCTAssertEqual(entry.text, "915.5")
    XCTAssertTrue(entry.erase())
    XCTAssertTrue(entry.erase())
    XCTAssertEqual(entry.text, "915")
    while entry.erase() {}
    XCTAssertTrue(entry.isEmpty)
    XCTAssertNil(entry.command)

    var hertz = KeypadEntry(layout: .frequency)
    for c in "915" { XCTAssertTrue(hertz.type(c)) }
    XCTAssertEqual(hertz.command, "text 915", "no unit: the ×1 key's, 915 Hz on CENTER")

    var long = KeypadEntry(layout: .level)
    for _ in 0..<11 { XCTAssertTrue(long.type("1")) }
    XCTAssertTrue(long.type("-"), "the sign, the twelfth character")
    XCTAssertFalse(long.type("1"), "a thirteenth")
    XCTAssertTrue(long.type("-"), "the sign taken off")
    XCTAssertTrue(long.type("1"))
    XCTAssertTrue(long.type("u"))
    XCTAssertEqual(long.text, "111111111111u")

    var level = KeypadEntry(layout: .level)
    for c in "30" { XCTAssertTrue(level.type(c)) }
    XCTAssertTrue(level.type("-"))
    XCTAssertEqual(level.command, "text -30")
    var sign = KeypadEntry(layout: .level)
    XCTAssertTrue(sign.type("-"))
    XCTAssertNil(sign.command, "a minus alone sends nothing")
    XCTAssertTrue(sign.type("."))
    XCTAssertNil(sign.command)
  }

  /// A value started from the tinySA's own line, keys clicked, and the value a unit key sets.
  func testFromTheLineAndClicked() throws {
    XCTAssertEqual(KeypadEntry(layout: .level, typed: "-30.5")?.text, "-30.5")
    XCTAssertEqual(KeypadEntry(layout: .frequency, typed: "")?.isEmpty, true)
    XCTAssertNil(KeypadEntry(layout: .frequency, typed: "-30"), "no minus key")
    XCTAssertNil(KeypadEntry(layout: .scale, typed: "1234567890123"), "longer than can be typed")

    var scale = KeypadEntry(layout: .scale)
    XCTAssertTrue(scale.click("2"))
    XCTAssertTrue(scale.click("100"))
    XCTAssertEqual(scale.text, "2100")
    var full = try XCTUnwrap(KeypadEntry(layout: .scale, typed: "1234567890"))
    XCTAssertFalse(full.click("100"), "13 characters: none of them")
    XCTAssertEqual(full.text, "1234567890")

    var typed = try XCTUnwrap(KeypadEntry(layout: .frequency, typed: "52"))
    XCTAssertTrue(typed.type("k"))
    var clicked = typed
    XCTAssertTrue(clicked.finish(unit: "M"))
    XCTAssertEqual(clicked.text, "52M", "the key clicked, not the unit typed")
    XCTAssertTrue(typed.finish(unit: nil))
    XCTAssertEqual(typed.text, "52", "×1")
    var minus = try XCTUnwrap(KeypadEntry(layout: .level, typed: "-"))
    XCTAssertFalse(minus.finish(unit: "m"), "no digit")
    XCTAssertEqual(minus.text, "-", "left as it was")
  }

  // MARK: Pictures

  static func lay(_ overlay: CGImage, over screen: Snapshot) -> Snapshot {
    let context = CGContext(
      data: nil, width: screen.width, height: screen.height, bitsPerComponent: 8, bytesPerRow: screen.width * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
    context.interpolationQuality = .none
    let rect = CGRect(x: 0, y: 0, width: screen.width, height: screen.height)
    context.draw(screen.image()!, in: rect)
    context.draw(overlay, in: rect)
    return Snapshot(context.makeImage()!)!
  }

  /// A key's glyph as ink, from the screen.
  static func glyph(_ screen: Snapshot, column: Int, row: Int) -> [Bool] {
    NumberKeypad.glyph(on: screen, column: column, row: row)!
  }

  /// The screen with keys redrawn: each one's glyph cleared to its face, then `ink` drawn in black (nil: blank).
  static func keys(_ screen: Snapshot, _ changes: [(column: Int, row: Int, ink: [Bool]?)]) -> Snapshot {
    var changed = screen
    for change in changes {
      let face = NumberKeypad.face(on: screen, column: change.column, row: change.row)
      let x0 = change.column * 120 + 52
      let y0 = change.row * 72 + 25
      for y in 0..<22 {
        for x in 0..<16 {
          let on = change.ink?[y * 16 + x] == true
          changed.pixels[(y0 + y) * 480 + x0 + x] = on ? Snapshot.pixel(r: 0, g: 0, b: 0) : face
        }
      }
    }
    return changed
  }
}
