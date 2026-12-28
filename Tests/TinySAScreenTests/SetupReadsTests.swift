import TinySAKit
import XCTest

@testable import TinySAScreen

/// When the window reads the tinySA's set-up as its screen changes (`SetupReads`).
final class SetupReadsTests: XCTestCase {
  /// The app opened onto the tinySA's Version screen (CONFIG › VERSION), which waits for a touch and answers nothing a
  /// sweep runs: the set-up made as the tinySA is found is put off, and made once, as the graph comes back.
  func testTheSetUpAtLaunchOntoTheVersionScreenWaitsForTheGraph() {
    var reads = SetupReads()
    XCTAssertNil(reads.picture(.other))
    reads.foundWasPutOff()
    reads.readWasPutOff()  // the keeper says so too
    for _ in 0..<5 { XCTAssertNil(reads.picture(.other), "its clock ticking: still waiting") }
    XCTAssertEqual(reads.picture(.graph), .found, "one set-up: it reads the set-up itself")
    XCTAssertNil(reads.picture(.graph), "once")
    XCTAssertEqual(reads.cover, .graph)
  }

  /// Put off just as the graph came back (its picture seen before the keeper's word): made with the next picture of
  /// the graph.
  func testPutOffAsTheGraphCameBackGoesWithTheNextPicture() {
    var reads = SetupReads()
    XCTAssertNil(reads.picture(.graph))
    reads.foundWasPutOff()
    XCTAssertEqual(reads.picture(.graph), .found)
  }

  /// A read put off under a keypad (a program's commands, a Trace menu opened, a program's screenshot's set-up) is
  /// made once the keypad has closed and the graph shows. A menu over the graph isn't the graph back.
  func testAReadPutOffUnderAKeypadGoesOnceTheGraphIsBack() {
    var reads = SetupReads()
    XCTAssertNil(reads.picture(.numberKeypad))
    reads.readWasPutOff()
    XCTAssertNil(reads.picture(.numberKeypad))
    XCTAssertNil(reads.picture(.nameKeyboard))
    XCTAssertEqual(reads.picture(.graph), .read("the graph back"))
    XCTAssertNil(reads.picture(.graph))
  }

  /// The analyzer's own menu closing reads the set-up as before: straight back to the graph, or by way of a screen
  /// that isn't known (CONFIG › VERSION), once the graph is back. A keypad opened from the menu isn't counted.
  func testTheMenuClosingReadsAsBefore() {
    var reads = SetupReads()
    XCTAssertNil(reads.picture(.menu))
    XCTAssertEqual(reads.picture(.graph), .read("its menu closed"))
    XCTAssertNil(reads.picture(.menu))
    XCTAssertNil(reads.picture(.other))
    XCTAssertNil(reads.picture(.other))
    XCTAssertEqual(reads.picture(.graph), .read("its menu closed"))
    XCTAssertNil(reads.picture(.graph))
    XCTAssertNil(reads.picture(.other), "the Version screen opened otherwise: no menu to have closed")
    XCTAssertNil(reads.picture(.graph))
    // Both at once: the set-up made as the tinySA was found reads it, once.
    XCTAssertNil(reads.picture(.menu))
    XCTAssertNil(reads.picture(.other))
    reads.foundWasPutOff()
    XCTAssertEqual(reads.picture(.graph), .found)
    XCTAssertNil(reads.picture(.graph))
  }

  /// The tinySA gone (unplugged on its Version screen): nothing put off is made for it. Found again, it's set up anew.
  func testNothingPutOffIsMadeOnceTheTinySAIsGone() {
    var reads = SetupReads()
    XCTAssertNil(reads.picture(.other))
    reads.foundWasPutOff()
    reads.readWasPutOff()
    reads.forget()
    XCTAssertNil(reads.picture(.graph))
  }

  /// A number keypad closed onto its menu (FREQUENCY › STOP): the set-up is read at once, as the value may have moved
  /// the span and the labels under the menu don't show it (bench, 2026-12-15: 87 s at the wrong MHz). Once; the menu
  /// closing after reads as before.
  func testANumberKeypadClosedOntoItsMenuIsReadAtOnce() {
    var reads = SetupReads()
    XCTAssertNil(reads.picture(.menu))
    XCTAssertNil(reads.picture(.numberKeypad))
    XCTAssertEqual(reads.picture(.menu), .read("a keypad closed"))
    XCTAssertNil(reads.picture(.menu), "once")
    XCTAssertEqual(reads.picture(.graph), .read("its menu closed"))
  }

  /// A number keypad closed straight onto the graph (a program's, or one the menu closed with): one read.
  func testANumberKeypadClosedOntoTheGraphIsReadOnce() {
    var reads = SetupReads()
    XCTAssertNil(reads.picture(.numberKeypad))
    reads.readWasPutOff()
    XCTAssertEqual(reads.picture(.graph), .read("a keypad closed"))
    XCTAssertNil(reads.picture(.graph))
  }

  /// A number keypad closed by way of a screen that isn't known, which a ZS406 clears its screen to before it draws the
  /// graph again: read as if it had closed straight onto it. A key's press may clear it too, with the keypad back after.
  func testANumberKeypadClosedByWayOfABlankScreenIsRead() {
    for next in [ScreenState.graph, .menu] {
      var reads = SetupReads()
      XCTAssertNil(reads.picture(.menu))
      XCTAssertNil(reads.picture(.numberKeypad))
      XCTAssertNil(reads.picture(.other))
      XCTAssertNil(reads.picture(.numberKeypad))
      XCTAssertNil(reads.picture(.other))
      XCTAssertNil(reads.picture(.other))
      XCTAssertEqual(reads.picture(next), .read("a keypad closed"))
      XCTAssertNil(reads.picture(next), "once")
    }
  }

  /// Another keyboard closing (a file name's) isn't a span's value: nothing read for it over the menu.
  func testANameKeyboardClosedOntoItsMenuReadsNothing() {
    var reads = SetupReads()
    XCTAssertNil(reads.picture(.nameKeyboard))
    XCTAssertNil(reads.picture(.menu))
  }
}
