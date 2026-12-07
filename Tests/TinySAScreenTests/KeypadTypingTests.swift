import AppKit
import ImageIO
import TinySAKit
import XCTest

@testable import TinySAScreen

/// Typing on the tinySA's number keypad from the Mac's keyboard: which keys count, and what the window does with them,
/// with no window and no analyzer.
@MainActor
final class KeypadTypingTests: XCTestCase {
  /// The keypad FREQUENCY › CENTER opens, as a tinySA Ultra+ drew it (v1.4-345), its range shown as help.
  static func center() throws -> Snapshot { try keypad("screen-keypad-center.png") }

  /// A keypad's picture from TinySAKitTests' fixtures.
  static func keypad(_ name: String) throws -> Snapshot {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("TinySAKitTests/Fixtures/\(name)")
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    return try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))))
  }

  /// A digit, a period or comma, a minus, a letter, µ (⌥M), ⌫ and ⌦, Return and Enter; nothing with ⌘ or ⌃, nor
  /// Escape (the window's own), nor other keys with ⌥.
  func testWhichKeysCount() {
    func key(_ characters: String?, _ code: UInt16 = 0, _ modifiers: NSEvent.ModifierFlags = []) -> KeypadTyping.Key? {
      KeypadTyping.key(characters: characters, keyCode: code, modifiers: modifiers)
    }
    XCTAssertEqual(key("5"), .character("5"))
    XCTAssertEqual(key("."), .character("."))
    XCTAssertEqual(key(","), .character(","))
    XCTAssertEqual(key("-"), .character("-"))
    XCTAssertEqual(key("M", 46, .shift), .character("M"))
    XCTAssertEqual(key("µ", 46, .option), .character("µ"))
    XCTAssertEqual(key("\r", 36), .enter)
    XCTAssertEqual(key("\u{3}", 76), .enter)
    XCTAssertEqual(key("\u{3}", 76, [.numericPad, .function]), .enter, "the number pad's Enter, as Return")
    XCTAssertEqual(key("7", 89, .numericPad), .character("7"))
    XCTAssertEqual(key(".", 65, .numericPad), .character("."))
    XCTAssertEqual(key("-", 78, .numericPad), .character("-"))
    XCTAssertEqual(key("\u{7f}", 51), .erase)
    XCTAssertEqual(key(nil, 117), .erase)
    XCTAssertNil(key("\u{1b}", 53), "Escape is the window's")
    XCTAssertNil(key("s", 1, .command))
    XCTAssertNil(key("\u{7f}", 51, .command), "⌘⌫")
    XCTAssertNil(key("\r", 36, .option))
    XCTAssertNil(key("å", 0, .option))
    XCTAssertNil(key(" ", 49))
    XCTAssertNil(key("/", 44))
  }

  /// What the window was asked to do: a value sent, the erase key tapped, a beep, a note, the line shown.
  final class Told {
    var sent: [String] = []
    var erased = 0
    var beeps = 0
    var notes: [String] = []
    var lines: [CGImage?] = []
    var refusal: String?
    var withdrawn = 0
    var cancels = 0
  }

  static func typing(_ told: Told) -> KeypadTyping {
    let typing = KeypadTyping()
    typing.refusal = { told.refusal }
    typing.send = { told.sent.append($0) }
    typing.tapErase = { told.erased += 1 }
    typing.beep = { told.beeps += 1 }
    typing.flash = { told.notes.append($0) }
    typing.show = { told.lines.append($0) }
    typing.withdraw = { told.withdrawn += 1 }
    typing.cancel = { told.cancels += 1 }
    return typing
  }

  /// 915m and Return on CENTER's keypad: the line drawn as typed, M taken for MHz, `text 915M` sent once; keys after
  /// Return beep, and the keypad closing in the picture ends it all.
  func testAValueTypedAndSent() throws {
    let screen = try Self.center()
    let told = Told()
    let typing = Self.typing(told)
    for c in "915m" { XCTAssertTrue(typing.key(.character(c), on: screen, cover: .numberKeypad)) }
    XCTAssertEqual(typing.typedText, "915M")
    XCTAssertEqual(typing.keypad?.layout, .frequency)
    XCTAssertEqual(told.lines.count, 4)
    XCTAssertNotNil(told.lines.last ?? nil)
    XCTAssertTrue(typing.key(.character("x"), on: screen, cover: .numberKeypad), "a letter the keypad has no key for")
    XCTAssertTrue(typing.key(.character("-"), on: screen, cover: .numberKeypad), "no minus key")
    XCTAssertEqual(told.beeps, 2)
    XCTAssertTrue(typing.key(.enter, on: screen, cover: .numberKeypad))
    XCTAssertEqual(told.sent, ["915M"])
    XCTAssertTrue(typing.key(.character("1"), on: screen, cover: .numberKeypad), "on its way: kept")
    XCTAssertTrue(typing.key(.enter, on: screen, cover: .numberKeypad))
    XCTAssertEqual(told.sent, ["915M"], "sent once")
    XCTAssertEqual(told.beeps, 4)
    typing.sent(true)
    typing.picture(nil, cover: .numberKeypad)
    XCTAssertEqual(typing.typedText, "915M", "shown until the keypad closes")
    typing.picture(nil, cover: .graph)
    XCTAssertNil(typing.typedText)
    XCTAssertNil(told.lines.last ?? nil, "the line taken away")
    XCTAssertTrue(told.notes.isEmpty)
    // The keypad gone, keys are the window's again.
    XCTAssertFalse(typing.key(.character("5"), on: screen, cover: .graph))
  }

  /// REF LEVEL's keypad, as a tinySA Ultra+ drew it: the minus turns the sign wherever it's typed, m and µ are its
  /// units and k beeps. ATTENUATE's takes digits alone.
  func testLevelAndPlainKeypads() throws {
    let level = try Self.keypad("screen-keypad-ref-level.png")
    let told = Told()
    let typing = Self.typing(told)
    for c in "30-k" { XCTAssertTrue(typing.key(.character(c), on: level, cover: .numberKeypad)) }
    XCTAssertEqual(typing.keypad?.layout, .level)
    XCTAssertEqual(typing.typedText, "-30")
    XCTAssertEqual(told.beeps, 1, "no k key")
    XCTAssertTrue(typing.key(.character("m"), on: level, cover: .numberKeypad))
    XCTAssertTrue(typing.key(.enter, on: level, cover: .numberKeypad))
    XCTAssertEqual(told.sent, ["-30m"])

    let attenuate = try Self.keypad("screen-keypad-attenuate.png")
    let plain = Self.typing(Told())
    for c in "1m-0" { XCTAssertTrue(plain.key(.character(c), on: attenuate, cover: .numberKeypad)) }
    XCTAssertEqual(plain.keypad?.layout, .plain)
    XCTAssertEqual(plain.typedText, "10")
  }

  /// A keypad a form opened (the generator's LEVEL, say): the form drawn again after Return ends the typing as the
  /// graph does, the line taken away and nothing said, and keys on the form are the window's.
  func testAKeypadAFormOpened() throws {
    let screen = try Self.center()
    let told = Told()
    let typing = Self.typing(told)
    for c in "52" { _ = typing.key(.character(c), on: screen, cover: .numberKeypad) }
    XCTAssertTrue(typing.key(.enter, on: screen, cover: .numberKeypad))
    XCTAssertEqual(told.sent, ["52"])
    typing.sent(true)
    typing.picture(nil, cover: .form)
    XCTAssertNil(typing.typedText)
    XCTAssertNil(told.lines.last ?? nil)
    typing.check(now: Date() + KeypadTyping.closeWithin)
    XCTAssertTrue(told.notes.isEmpty, "closed, nothing to say")
    XCTAssertFalse(typing.key(.character("5"), on: screen, cover: .form))
    XCTAssertFalse(typing.key(.enter, on: screen, cover: .form))
  }

  /// ⌫ erases what was typed, the line going once nothing is; with nothing typed it taps the keypad's own erase key,
  /// which on an empty line cancels the keypad: keys beep while it closes. Return with nothing typed beeps (the
  /// tinySA's ×1 on an empty line would set 0).
  func testEraseAndAnEmptyReturn() throws {
    let screen = try Self.center()
    let told = Told()
    let typing = Self.typing(told)
    let t0 = Date()
    XCTAssertTrue(typing.key(.enter, on: screen, cover: .numberKeypad, now: t0))
    XCTAssertEqual(told.beeps, 1)
    XCTAssertTrue(told.sent.isEmpty)
    XCTAssertTrue(typing.key(.erase, on: screen, cover: .numberKeypad, now: t0))
    XCTAssertEqual(told.erased, 1, "nothing typed: the keypad's erase key")
    XCTAssertTrue(typing.key(.character("4"), on: screen, cover: .numberKeypad, now: t0 + 0.3))
    XCTAssertEqual(told.beeps, 2, "the keypad closing")
    XCTAssertNil(typing.typedText)
    // The tap missed: the keypad still open a second later.
    let later = t0 + KeypadInput.closingKeys
    typing.picture(nil, cover: .numberKeypad, now: later)
    for c in "45" { XCTAssertTrue(typing.key(.character(c), on: screen, cover: .numberKeypad, now: later)) }
    XCTAssertTrue(typing.key(.erase, on: screen, cover: .numberKeypad, now: later))
    XCTAssertEqual(typing.typedText, "4")
    XCTAssertTrue(typing.key(.erase, on: screen, cover: .numberKeypad, now: later))
    XCTAssertNil(typing.typedText)
    XCTAssertNil(told.lines.last ?? nil, "nothing typed: the tinySA's own line")
    XCTAssertEqual(told.erased, 1)
    XCTAssertTrue(typing.key(.erase, on: screen, cover: .numberKeypad, now: later))
    XCTAssertEqual(told.erased, 2)
  }

  /// ⌫ with nothing typed and the tinySA's line not read taps the erase key once at a time: not again while held down,
  /// nor before a picture after the tap's release shows what it did (or 1.5 s with none).
  func testTheEraseKeyOnceAtATime() throws {
    var screen = try Self.center()
    screen.pixels[300 * 480 + 70] = ~screen.pixels[300 * 480 + 70]  // a stray pixel where the line begins
    let told = Told()
    let typing = Self.typing(told)
    let t0 = Date()
    XCTAssertTrue(typing.key(.erase, on: screen, cover: .numberKeypad, now: t0))
    XCTAssertTrue(typing.key(.erase, on: screen, cover: .numberKeypad, repeated: true, now: t0 + 0.6))
    XCTAssertTrue(typing.key(.erase, on: screen, cover: .numberKeypad, now: t0 + 0.2))
    typing.picture(nil, cover: .numberKeypad, now: t0 + 0.3)  // the key drawn pressed: before the release
    XCTAssertTrue(typing.key(.erase, on: screen, cover: .numberKeypad, now: t0 + 0.4))
    XCTAssertEqual(told.erased, 1)
    typing.picture(nil, cover: .numberKeypad, now: t0 + 0.6)  // a digit of its own erased
    XCTAssertTrue(typing.key(.erase, on: screen, cover: .numberKeypad, now: t0 + 0.7))
    XCTAssertEqual(told.erased, 2)
    XCTAssertTrue(typing.key(.erase, on: screen, cover: .numberKeypad, now: t0 + 1.0))
    XCTAssertEqual(told.erased, 2, "no picture since")
    XCTAssertTrue(typing.key(.erase, on: screen, cover: .numberKeypad, now: t0 + 0.7 + KeypadTyping.eraseAgain))
    XCTAssertEqual(told.erased, 3, "none came: again after a while")
  }

  /// Escape drops what was typed.
  func testDropped() throws {
    let screen = try Self.center()
    let told = Told()
    let typing = Self.typing(told)
    XCTAssertFalse(typing.holdsValue)
    XCTAssertTrue(typing.key(.character("7"), on: screen, cover: .numberKeypad))
    XCTAssertTrue(typing.holdsValue)
    typing.drop()
    XCTAssertFalse(typing.holdsValue)
    XCTAssertNil(typing.typedText)
    XCTAssertNil(told.lines.last ?? nil)
    XCTAssertTrue(typing.key(.character("8"), on: screen, cover: .numberKeypad))
    XCTAssertEqual(typing.typedText, "8", "typed afresh")
  }

  /// Where typing can't reach the tinySA (clicks off, a program holding it, old firmware), the keypad's first key says
  /// why, once; its digits and letters are kept from the window, ⌫ and Return are left to it.
  func testRefused() throws {
    let screen = try Self.center()
    let told = Told()
    told.refusal = "Typing a value needs the tinySA on USB. Click the keypad's keys."
    let typing = Self.typing(told)
    XCTAssertTrue(typing.key(.character("1"), on: screen, cover: .numberKeypad))
    XCTAssertTrue(typing.key(.character("2"), on: screen, cover: .numberKeypad))
    XCTAssertEqual(told.notes, [told.refusal])
    XCTAssertFalse(typing.key(.erase, on: screen, cover: .numberKeypad))
    XCTAssertFalse(typing.key(.enter, on: screen, cover: .numberKeypad))
    XCTAssertNil(typing.typedText)
    XCTAssertTrue(told.sent.isEmpty)
    typing.picture(nil, cover: .graph)
    XCTAssertTrue(typing.key(.character("1"), on: screen, cover: .numberKeypad))
    XCTAssertEqual(told.notes.count, 2, "said again on the next keypad")
  }

  /// CENTER's keypad with `typed` on its own line, as the tinySA draws it (its own glyphs, where it puts them).
  static func center(_ typed: String) throws -> Snapshot {
    let screen = try center()
    let line = try XCTUnwrap(try XCTUnwrap(NumberKeypad.of(screen)).overlay(typed))
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: 480, height: 320, bitsPerComponent: 8, bytesPerRow: 480 * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
    context.interpolationQuality = .none
    let rect = CGRect(x: 0, y: 0, width: 480, height: 320)
    context.draw(try XCTUnwrap(screen.image()), in: rect)
    context.draw(line, in: rect)
    return try XCTUnwrap(Snapshot(try XCTUnwrap(context.makeImage())))
  }

  /// Clicks on the keypad: the tinySA's own until a value is typed (they go on as touches), then the window's: a
  /// unit key sends the value typed with its unit, once, a double click's second click and its release kept from
  /// the tinySA. Where typing can't reach the tinySA, clicks go on as touches.
  func testClicksOnTheKeypad() throws {
    let screen = try Self.center()
    let told = Told()
    let typing = Self.typing(told)
    typing.picture(screen, cover: .numberKeypad)
    XCTAssertFalse(typing.click(x: 60, y: 36, on: screen, cover: .numberKeypad), "7, nothing typed: the tinySA's")
    XCTAssertEqual(typing.input.line, "7")
    XCTAssertTrue(typing.key(.character("2"), on: screen, cover: .numberKeypad))
    XCTAssertEqual(typing.typedText, "72", "on from the 7 clicked")
    XCTAssertTrue(typing.click(x: 180, y: 180, on: screen, cover: .numberKeypad), "2, clicked")
    XCTAssertEqual(typing.typedText, "722")
    XCTAssertTrue(typing.click(x: 420, y: 108, on: screen, cover: .numberKeypad), "M")
    XCTAssertEqual(told.sent, ["722M"])
    XCTAssertEqual(typing.typedText, "722M")
    XCTAssertTrue(typing.click(x: 420, y: 108, on: screen, cover: .numberKeypad), "the double click's second")
    XCTAssertEqual(told.sent, ["722M"])
    XCTAssertEqual(told.beeps, 0)
    XCTAssertFalse(typing.click(x: 420, y: 108, on: screen, cover: .graph), "the keypad gone")

    told.refusal = "Typing values needs the tinySA on USB. Click the keypad's keys."
    let refused = Self.typing(told)
    XCTAssertFalse(refused.click(x: 420, y: 108, on: screen, cover: .numberKeypad))
  }

  /// The keypad gone from the picture before the value sent was typed on the tinySA (closed there, say): the value
  /// taken back, and the window says it wasn't sent. Escape takes it back quietly.
  func testTheValueTakenBack() throws {
    let screen = try Self.center()
    let told = Told()
    let typing = Self.typing(told)
    for c in "52" { _ = typing.key(.character(c), on: screen, cover: .numberKeypad) }
    _ = typing.key(.enter, on: screen, cover: .numberKeypad)
    typing.picture(nil, cover: .graph)
    XCTAssertEqual(told.withdrawn, 1)
    typing.sent(false)  // the session's answer for it
    XCTAssertEqual(told.notes, [KeypadTyping.notSent])

    for c in "52" { _ = typing.key(.character(c), on: screen, cover: .numberKeypad) }
    _ = typing.key(.enter, on: screen, cover: .numberKeypad)
    typing.drop()  // Escape
    XCTAssertEqual(told.withdrawn, 2)
    typing.sent(false)
    XCTAssertEqual(told.notes.count, 1, "nothing said")

    for c in "52" { _ = typing.key(.character(c), on: screen, cover: .numberKeypad) }
    _ = typing.key(.enter, on: screen, cover: .numberKeypad)
    typing.sent(true)
    typing.picture(nil, cover: .graph)
    XCTAssertEqual(told.withdrawn, 2, "typed already: nothing to take back")
  }

  /// The tinySA's own line changed under a value typed (a touch on its own screen): the value dropped, its line shown,
  /// and the window says so.
  func testChangedOnTheTinySA() throws {
    let told = Told()
    let typing = Self.typing(told)
    let screen = try Self.center()
    typing.picture(screen, cover: .numberKeypad)
    XCTAssertTrue(typing.key(.character("7"), on: screen, cover: .numberKeypad))
    XCTAssertNotNil(told.lines.last ?? nil)
    typing.picture(try Self.center("8"), cover: .numberKeypad)
    XCTAssertEqual(told.notes, [KeypadTyping.changedThere])
    XCTAssertNil(told.lines.last ?? nil)
    XCTAssertNil(typing.typedText)
  }

  /// ⌫ past characters of the tinySA's own: a blank line over them, then the keypad cancelled (Escape's way), the
  /// blank line kept until that's over.
  func testCancelledPastTheTinySAsOwnLine() throws {
    let told = Told()
    let typing = Self.typing(told)
    let screen = try Self.center("45")
    typing.picture(screen, cover: .numberKeypad)
    for _ in 0..<3 { XCTAssertTrue(typing.key(.erase, on: screen, cover: .numberKeypad)) }
    XCTAssertEqual(told.cancels, 1)
    XCTAssertEqual(told.erased, 0)
    XCTAssertNotNil(told.lines.last ?? nil, "a blank line over the 45")
    XCTAssertTrue(typing.key(.character("1"), on: screen, cover: .numberKeypad))
    XCTAssertEqual(told.beeps, 1)
    typing.cancelEnded()
    XCTAssertNil(told.lines.last ?? nil)
  }

  /// A value sent after a click that closes the keypad was passed on (9 1 5 and M clicked, Return 3 s later, M's tap
  /// still behind the others): it doesn't go, as M closed the keypad, with what it set, and the window says nothing.
  func testAfterAClickThatClosedTheKeypad() throws {
    let screen = try Self.center()
    let keys = [(x: 300, y: 36), (x: 60, y: 180), (x: 180, y: 108), (x: 420, y: 108)]  // 9, 1, 5, M
    let t0 = Date()
    for closing in [false, true] {
      let told = Told()
      let typing = Self.typing(told)
      typing.picture(screen, cover: .numberKeypad, now: t0)
      for key in keys { XCTAssertFalse(typing.click(x: key.x, y: key.y, on: screen, cover: .numberKeypad, now: t0)) }
      XCTAssertEqual(typing.input.line, "915")
      XCTAssertTrue(typing.key(.enter, on: screen, cover: .numberKeypad, now: t0 + 1))
      XCTAssertEqual(told.beeps, 1, "the keypad closing")
      XCTAssertTrue(typing.key(.enter, on: screen, cover: .numberKeypad, now: t0 + KeypadInput.closingKeys))
      XCTAssertEqual(told.sent, ["915"])
      if closing {
        // The keypad leaving the picture first: the value taken back.
        typing.picture(screen, cover: .graph, now: t0 + 4)
        XCTAssertEqual(told.withdrawn, 1)
      }
      typing.sent(false)  // the session's answer: no keypad on its copy, or taken back
      XCTAssertTrue(told.notes.isEmpty, "M closed it: nothing to say")
      XCTAssertNil(typing.typedText)
    }
  }

  /// A value the session holds back (no picture since a tap that shows what it did): taken back `writeWithin` after
  /// Return, and the window says it wasn't sent in time. If the session had it on its way, it went.
  func testHeldBackTooLong() throws {
    let screen = try Self.center()
    let told = Told()
    let typing = Self.typing(told)
    for c in "52" { _ = typing.key(.character(c), on: screen, cover: .numberKeypad) }
    _ = typing.key(.enter, on: screen, cover: .numberKeypad)
    let sentAt = try XCTUnwrap(typing.sentAt)
    typing.check(now: sentAt + KeypadTyping.writeWithin - 0.1)
    XCTAssertEqual(told.withdrawn, 0)
    typing.check(now: sentAt + KeypadTyping.writeWithin)
    XCTAssertEqual(told.withdrawn, 1)
    typing.check(now: sentAt + KeypadTyping.writeWithin + 1)
    XCTAssertEqual(told.withdrawn, 1, "once")
    typing.sent(false)  // the session's answer: taken back
    XCTAssertEqual(told.notes, [KeypadTyping.notInTime])
    XCTAssertNil(typing.typedText)

    for c in "52" { _ = typing.key(.character(c), on: screen, cover: .numberKeypad) }
    _ = typing.key(.enter, on: screen, cover: .numberKeypad)
    let again = try XCTUnwrap(typing.sentAt)
    typing.check(now: again + KeypadTyping.writeWithin)
    XCTAssertEqual(told.withdrawn, 2)
    let written = again + KeypadTyping.writeWithin + 0.1
    typing.sent(true, now: written)  // typed as it was taken back
    XCTAssertEqual(told.notes.count, 1)
    typing.check(now: written + KeypadTyping.closeWithin)
    XCTAssertEqual(told.notes.last, KeypadTyping.keptOpen, "and the keypad still open")
  }

  /// The value not sent (the keypad closed first), or the keypad still open 3 s after the value was typed on the
  /// tinySA's console, counted from then and not from Return (the session busy before it): the window says so.
  func testNotSentAndKeptOpen() throws {
    let screen = try Self.center()
    let told = Told()
    let typing = Self.typing(told)
    for c in "52" { _ = typing.key(.character(c), on: screen, cover: .numberKeypad) }
    _ = typing.key(.enter, on: screen, cover: .numberKeypad)
    typing.sent(false)
    XCTAssertEqual(told.notes, [KeypadTyping.notSent])
    XCTAssertNil(typing.typedText)

    for c in "52" { _ = typing.key(.character(c), on: screen, cover: .numberKeypad) }
    _ = typing.key(.enter, on: screen, cover: .numberKeypad)
    let sentAt = try XCTUnwrap(typing.sentAt)
    typing.check(now: sentAt + KeypadTyping.closeWithin + 1)
    XCTAssertEqual(told.notes.count, 1, "not typed on the tinySA yet: nothing to say")
    XCTAssertEqual(told.withdrawn, 0)
    let written = sentAt + 2
    typing.sent(true, now: written)
    typing.check(now: written + 1)
    XCTAssertEqual(told.notes.count, 1, "not yet")
    typing.check(now: written + KeypadTyping.closeWithin)
    XCTAssertEqual(told.notes.last, KeypadTyping.keptOpen)
    XCTAssertNil(typing.typedText)
  }
}
