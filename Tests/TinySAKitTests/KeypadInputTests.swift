import XCTest

@testable import TinySAKit

/// Keys typed and clicks on the picture of the tinySA's number keypad, every way a typed value can end, on keypads a
/// tinySA Ultra+ drew (v1.4-345).
final class KeypadInputTests: XCTestCase {
  /// The middle of a key, by column and row from the top left.
  static func at(_ column: Int, _ row: Int) -> (x: Int, y: Int) { (column * 120 + 60, row * 72 + 36) }

  /// CENTER's keypad with `typed` on its own line, as the tinySA draws it.
  static func center(_ typed: String = "") throws -> Snapshot {
    let screen = try Fixture.screen("screen-keypad-center.png")
    guard !typed.isEmpty else { return screen }
    let keypad = try XCTUnwrap(NumberKeypad.of(screen))
    return NumberKeypadTests.lay(try XCTUnwrap(keypad.overlay(typed)), over: screen)
  }

  func click(_ input: inout KeypadInput, _ key: (x: Int, y: Int), on screen: Snapshot, now: Date = Date())
    -> KeypadInput.Action
  {
    input.click(x: key.x, y: key.y, on: screen, now: now)
  }

  /// A value typed, then a unit key clicked: set with that key's unit, the touch kept from the tinySA, and the clicked
  /// unit in place of one typed, as sent and as shown. A double click's second click and keys after it do nothing
  /// more, and the keypad closing in the picture ends it.
  func testAUnitKeyClickedAfterTyping() throws {
    let center = try Self.center()
    var input = KeypadInput()
    XCTAssertEqual(input.picture(center, cover: .numberKeypad), .keypad)
    for c in "52" { XCTAssertEqual(input.key(.character(c), on: center), .kept) }
    XCTAssertEqual(input.shown, "52")
    XCTAssertEqual(click(&input, Self.at(3, 1), on: center), .send("52M"))
    XCTAssertNotNil(input.sentAt)
    XCTAssertEqual(click(&input, Self.at(3, 1), on: center), .kept, "a double click's second")
    XCTAssertEqual(click(&input, Self.at(0, 0), on: center), .kept)
    XCTAssertEqual(input.key(.character("1"), on: center), .beep)
    XCTAssertEqual(input.key(.enter, on: center), .beep)
    XCTAssertEqual(input.shown, "52M", "shown as set until the keypad closes")
    XCTAssertEqual(input.typedText, "52M")
    XCTAssertEqual(input.picture(try Fixture.screen("screen-915.png"), cover: .graph), .gone)
    XCTAssertNil(input.entry)
    XCTAssertNil(input.sentAt)

    for (typed, key, value) in [("52k", Self.at(3, 3), "52"), ("52k", Self.at(3, 0), "52G"), ("7", Self.at(3, 2), "7k")] {
      var again = KeypadInput()
      for c in typed { _ = again.key(.character(c), on: center) }
      XCTAssertEqual(click(&again, key, on: center), .send(value), typed)
      XCTAssertEqual(again.shown, value, "\(typed): the unit clicked shown, not the one typed")
      XCTAssertEqual(again.typedText, value)
    }
    var nothing = KeypadInput()
    XCTAssertEqual(nothing.key(.character("-"), on: center), .beep, "no minus key")
  }

  /// Every keypad's unit keys: µ and m on REF LEVEL (its − turns the sign), ENT on ATTENUATE (its blank keys do
  /// nothing), m and ×1 on SWEEP SECONDS, n, µ and m on SCALE (its 10 to 500 typing those).
  func testUnitKeysOfEveryKeypad() throws {
    let level = try Fixture.screen("screen-keypad-ref-level.png")
    var input = KeypadInput()
    for c in "30" { _ = input.key(.character(c), on: level) }
    XCTAssertEqual(click(&input, Self.at(3, 2), on: level), .kept, "−")
    XCTAssertEqual(input.shown, "-30")
    XCTAssertEqual(click(&input, Self.at(3, 1), on: level), .send("-30m"))
    input.drop()
    for c in "12.5" { _ = input.key(.character(c), on: level) }
    XCTAssertEqual(click(&input, Self.at(3, 0), on: level), .send("12.5u"))

    let attenuate = try Fixture.screen("screen-keypad-attenuate.png")
    input = KeypadInput()
    for c in "10" { _ = input.key(.character(c), on: attenuate) }
    XCTAssertEqual(click(&input, Self.at(3, 0), on: attenuate), .kept, "a blank key")
    XCTAssertEqual(click(&input, Self.at(3, 2), on: attenuate), .kept)
    XCTAssertEqual(input.shown, "10")
    XCTAssertEqual(click(&input, Self.at(3, 3), on: attenuate), .send("10"), "ENT")

    let time = try Fixture.screen("screen-keypad-sweep-time.png")
    input = KeypadInput()
    for c in "250" { _ = input.key(.character(c), on: time) }
    XCTAssertEqual(click(&input, Self.at(3, 1), on: time), .kept, "a blank key")
    XCTAssertEqual(click(&input, Self.at(3, 2), on: time), .send("250m"))
    input = KeypadInput()
    for c in "2m" { _ = input.key(.character(c), on: time) }
    XCTAssertEqual(click(&input, Self.at(3, 3), on: time), .send("2"), "×1 in place of the m typed")

    let scale = try Fixture.screen("screen-keypad-scale.png")
    input = KeypadInput()
    XCTAssertEqual(input.key(.character("2"), on: scale), .kept)
    XCTAssertEqual(click(&input, Self.at(0, 0), on: scale), .kept, "100")
    XCTAssertEqual(click(&input, Self.at(1, 1), on: scale), .kept, "20")
    XCTAssertEqual(input.shown, "210020")
    XCTAssertEqual(click(&input, Self.at(3, 0), on: scale), .send("210020n"))
  }

  /// A value typed, then the keypad's digits, period, minus and erase key clicked: the value edited as the keys
  /// would, nothing sent to the tinySA, mouse and keyboard in one value.
  func testKeysClickedAfterTyping() throws {
    let center = try Self.center()
    var input = KeypadInput()
    XCTAssertEqual(input.key(.character("9"), on: center), .kept)
    XCTAssertEqual(click(&input, Self.at(0, 2), on: center), .kept, "1")
    XCTAssertEqual(click(&input, Self.at(1, 3), on: center), .kept, ".")
    XCTAssertEqual(click(&input, Self.at(1, 1), on: center), .kept, "5")
    XCTAssertEqual(input.shown, "91.5")
    XCTAssertEqual(click(&input, Self.at(1, 3), on: center), .beep, "a second period")
    XCTAssertEqual(click(&input, Self.at(2, 3), on: center), .kept, "erase")
    XCTAssertEqual(click(&input, Self.at(2, 3), on: center), .kept)
    XCTAssertEqual(input.shown, "91")
    XCTAssertEqual(input.key(.character("5"), on: center), .kept)
    XCTAssertEqual(input.key(.enter, on: center), .send("915"), "Return: ×1")
  }

  /// Keys clicked first, then typed: the clicks are the tinySA's touches, and typing goes on from them, whether the
  /// picture shows them yet or not, or shows what the tinySA's own keys typed before. A tap the tinySA missed is typed
  /// all the same: what's drawn is what's set.
  func testClickedFirstThenTyped() throws {
    let center = try Self.center()
    var input = KeypadInput()
    XCTAssertEqual(input.picture(center, cover: .numberKeypad), .keypad)
    XCTAssertEqual(click(&input, Self.at(0, 1), on: center), .pass, "4")
    XCTAssertEqual(click(&input, Self.at(1, 1), on: center), .pass, "5")
    XCTAssertEqual(input.line, "45")
    XCTAssertFalse(input.caughtUp)
    XCTAssertNil(input.shown, "the tinySA's own line")
    XCTAssertEqual(input.key(.character("6"), on: center), .kept, "before the picture shows 4 and 5")
    XCTAssertEqual(input.shown, "456")
    XCTAssertEqual(input.picture(try Self.center("4"), cover: .numberKeypad), .keypad)
    XCTAssertEqual(input.picture(try Self.center("45"), cover: .numberKeypad), .keypad)
    XCTAssertTrue(input.caughtUp)
    XCTAssertEqual(input.key(.enter, on: center), .send("456"))

    var shown = KeypadInput()
    XCTAssertEqual(shown.picture(try Fixture.screen("screen-keypad-center-45.png"), cover: .numberKeypad), .keypad)
    XCTAssertEqual(shown.line, "45", "typed on the tinySA's own keys")
    XCTAssertEqual(shown.key(.character("6"), on: center), .kept)
    XCTAssertEqual(shown.key(.enter, on: center), .send("456"))

    var missed = KeypadInput()
    _ = missed.picture(center, cover: .numberKeypad)
    XCTAssertEqual(click(&missed, Self.at(0, 1), on: center), .pass)
    XCTAssertEqual(missed.picture(center, cover: .numberKeypad), .keypad, "the 4 not taken: nothing to say")
    XCTAssertEqual(missed.key(.character("2"), on: center), .kept)
    XCTAssertEqual(missed.key(.enter, on: center), .send("42"))
  }

  /// The tinySA's own line changed in a way the window's clicks don't explain (a touch on its own screen): followed
  /// with nothing typed; with a value typed, the value dropped and the tinySA's line shown, typing going on from it.
  func testTheLineChangedOnTheTinySA() throws {
    let center = try Self.center()
    var input = KeypadInput()
    _ = input.picture(center, cover: .numberKeypad)
    XCTAssertEqual(input.picture(try Self.center("8"), cover: .numberKeypad), .keypad)
    XCTAssertEqual(input.line, "8")
    XCTAssertEqual(input.key(.character("7"), on: center), .kept)
    XCTAssertEqual(input.shown, "87")
    XCTAssertEqual(input.picture(try Self.center("89"), cover: .numberKeypad), .changed)
    XCTAssertNil(input.entry)
    XCTAssertNil(input.shown, "the tinySA's own line")
    XCTAssertEqual(input.key(.character("1"), on: center), .kept)
    XCTAssertEqual(input.shown, "891")
    // A line that can't be read changes nothing.
    var stray = try Self.center("89")
    stray.pixels[300 * 480 + 400] = Snapshot.pixel(r: 0, g: 0, b: 0)
    XCTAssertEqual(input.picture(stray, cover: .numberKeypad), .keypad)
    XCTAssertEqual(input.shown, "891")

    // A click passed on before the keypad was read whole: its line may show it later.
    var half = center
    for y in 288..<320 {
      for x in 0..<480 { half.pixels[y * 480 + x] = Snapshot.pixel(r: 0, g: 0, b: 0) }
    }
    var early = KeypadInput()
    let t0 = Date()
    XCTAssertEqual(early.click(x: 60, y: 108, on: half, now: t0), .pass)
    XCTAssertEqual(early.picture(center, cover: .numberKeypad, now: t0 + 0.2), .keypad)
    XCTAssertEqual(early.key(.character("7"), on: center, now: t0 + 0.3), .kept)
    XCTAssertEqual(early.picture(try Self.center("4"), cover: .numberKeypad, now: t0 + 0.6), .keypad)
    XCTAssertEqual(early.shown, "7")
    // However late a busy Mac's pictures show it: the value typed stays. Up to 1.7, past 2 s it was dropped. Once shown,
    // a change after it is the tinySA's own again.
    var late = KeypadInput()
    XCTAssertEqual(late.click(x: 60, y: 108, on: half, now: t0), .pass)
    XCTAssertEqual(late.picture(center, cover: .numberKeypad, now: t0 + 0.2), .keypad)
    XCTAssertEqual(late.key(.character("7"), on: center, now: t0 + 0.3), .kept)
    XCTAssertEqual(late.picture(center, cover: .numberKeypad, now: t0 + 4), .keypad)
    XCTAssertEqual(late.picture(try Self.center("4"), cover: .numberKeypad, now: t0 + 6), .keypad)
    XCTAssertEqual(late.shown, "7")
    XCTAssertEqual(late.picture(try Self.center("45"), cover: .numberKeypad, now: t0 + 7), .changed)
  }

  /// A click on the value line, or on a blank key: nothing on the tinySA, so a value typed stays, nothing sent. With
  /// nothing typed, such clicks go on as touches, as before.
  func testClicksThatDoNothing() throws {
    let center = try Self.center()
    var input = KeypadInput()
    XCTAssertEqual(input.click(x: 240, y: 304, on: center), .pass)
    for c in "52" { _ = input.key(.character(c), on: center) }
    XCTAssertEqual(input.click(x: 240, y: 304, on: center), .kept)
    XCTAssertEqual(input.click(x: 20, y: 300, on: center), .kept, "the keypad's name")
    XCTAssertEqual(input.shown, "52")
    XCTAssertNil(input.sentAt)
  }

  /// A unit key, ×1, or the erase key on an empty line clicked with nothing typed: the tinySA's own, a touch as before
  /// (×1 sets 0 there). For a second, the second click of a double click is kept from the graph behind the closing
  /// keypad. For 3 s (the click's tap may wait behind others) keys are refused: Return pressed out of habit after 9 1 5
  /// and M clicked sends nothing.
  func testClosingClicksWithNothingTyped() throws {
    let center = try Self.center()
    let t0 = Date()
    for key in [Self.at(3, 3), Self.at(3, 1), Self.at(2, 3)] {
      var input = KeypadInput()
      _ = input.picture(center, cover: .numberKeypad, now: t0)
      XCTAssertEqual(click(&input, key, on: center, now: t0), .pass)
      XCTAssertEqual(click(&input, key, on: center, now: t0 + 0.3), .kept)
      XCTAssertEqual(click(&input, key, on: center, now: t0 + KeypadInput.closing), .pass, "the tap missed: again")
    }
    var habit = KeypadInput()
    _ = habit.picture(center, cover: .numberKeypad, now: t0)
    for key in [Self.at(2, 0), Self.at(0, 2), Self.at(1, 1)] {
      XCTAssertEqual(click(&habit, key, on: center, now: t0), .pass)
    }
    XCTAssertEqual(habit.line, "915")
    XCTAssertEqual(click(&habit, Self.at(3, 1), on: center, now: t0 + 0.5), .pass, "M")
    XCTAssertEqual(habit.key(.enter, on: center, now: t0 + 0.8), .beep)
    XCTAssertEqual(habit.key(.enter, on: center, repeated: true, now: t0 + 0.9), .kept, "held down: quiet")
    XCTAssertEqual(habit.key(.character("1"), on: center, now: t0 + 1.2), .beep)
    XCTAssertEqual(habit.key(.erase, on: center, now: t0 + 1.4), .beep)
    XCTAssertEqual(habit.key(.enter, on: center, now: t0 + 2.4), .beep, "M's tap behind three others")
    XCTAssertNil(habit.entry, "nothing typed")
    XCTAssertNil(habit.sentAt, "nothing sent")
    XCTAssertTrue(habit.closingPassed)
    XCTAssertEqual(habit.key(.character("1"), on: center, now: t0 + 0.5 + KeypadInput.closingKeys), .kept, "M missed")
    var plain = KeypadInput()
    _ = plain.picture(center, cover: .numberKeypad, now: t0)
    XCTAssertEqual(click(&plain, Self.at(0, 0), on: center, now: t0), .pass)
    XCTAssertFalse(plain.closingPassed, "a digit")

    // The erase key on a line of the tinySA's own: a character off, no closing.
    var input = KeypadInput()
    _ = input.picture(try Self.center("45"), cover: .numberKeypad, now: t0)
    XCTAssertEqual(click(&input, Self.at(2, 3), on: center, now: t0), .pass)
    XCTAssertEqual(input.line, "4")
    XCTAssertEqual(click(&input, Self.at(2, 3), on: center, now: t0 + 0.3), .pass)
    XCTAssertEqual(input.line, "")
  }

  /// ⌫ and Return with characters of the tinySA's own on its line: ⌫ takes them for the window's and erases one,
  /// Return sets them as ×1 would. Erasing past them cancels the keypad (Escape's way), the blank line kept until it
  /// closes; meanwhile clicks do nothing and keys beep.
  func testEraseAndReturnOverTheTinySAsOwnLine() throws {
    let center45 = try Self.center("45")
    var input = KeypadInput()
    _ = input.picture(center45, cover: .numberKeypad)
    XCTAssertEqual(input.key(.enter, on: center45), .send("45"))

    input = KeypadInput()
    _ = input.picture(center45, cover: .numberKeypad)
    XCTAssertEqual(input.key(.erase, on: center45), .kept)
    XCTAssertEqual(input.shown, "4")
    XCTAssertEqual(input.key(.erase, on: center45), .kept)
    XCTAssertEqual(input.shown, "", "a blank line over the tinySA's 45")
    XCTAssertEqual(input.key(.enter, on: center45), .beep)
    XCTAssertEqual(input.key(.erase, on: center45), .cancel)
    XCTAssertTrue(input.cancelling)
    XCTAssertEqual(click(&input, Self.at(0, 0), on: center45), .kept)
    XCTAssertEqual(input.key(.character("1"), on: center45), .beep)
    XCTAssertEqual(input.picture(try Self.center("4"), cover: .numberKeypad), .keypad, "the cancel's own taps")
    XCTAssertEqual(input.shown, "")
    input.cancelEnded()
    XCTAssertNil(input.entry)
    XCTAssertFalse(input.cancelling)

    // Nothing on either line: ⌫ is the keypad's erase key, which cancels it, keys refused while it closes. Return
    // beeps: ×1 on an empty line would set 0.
    let center = try Self.center()
    let t0 = Date()
    var blank = KeypadInput()
    _ = blank.picture(center, cover: .numberKeypad, now: t0)
    XCTAssertEqual(blank.key(.enter, on: center, now: t0), .beep)
    var empty = KeypadInput()
    _ = empty.picture(center, cover: .numberKeypad, now: t0)
    XCTAssertEqual(empty.key(.erase, on: center, now: t0), .tapErase)
    XCTAssertEqual(empty.key(.erase, on: center, repeated: true, now: t0 + 0.6), .kept)
    XCTAssertEqual(empty.key(.erase, on: center, now: t0 + 0.2), .beep)
    XCTAssertEqual(empty.key(.character("7"), on: center, now: t0 + 0.2), .beep)
    // A value typed and erased to nothing, over an empty line: nothing held, clicks the tinySA's again.
    var gone = KeypadInput()
    _ = gone.picture(center, cover: .numberKeypad)
    _ = gone.key(.character("7"), on: center)
    _ = gone.key(.erase, on: center)
    XCTAssertNil(gone.entry)
    XCTAssertEqual(click(&gone, Self.at(3, 3), on: center), .pass)
  }

  /// Glyphs are kept from keypad to keypad: SCALE's 3 drawn with CENTER's, read before it.
  func testGlyphsKeptAcrossKeypads() throws {
    var input = KeypadInput()
    _ = input.picture(try Self.center(), cover: .numberKeypad)
    XCTAssertEqual(input.picture(try Fixture.screen("screen-915.png"), cover: .graph), .gone)
    let scale = try Fixture.screen("screen-keypad-scale.png")
    XCTAssertEqual(input.key(.character("3"), on: scale), .kept)
    XCTAssertEqual(input.keypad?.layout, .scale)
    var alone = KeypadInput()
    XCTAssertEqual(alone.key(.character("3"), on: scale), .beep)
  }
}
