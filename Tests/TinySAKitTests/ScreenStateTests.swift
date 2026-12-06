import XCTest

@testable import TinySAKit

final class ScreenStateTests: XCTestCase {
  static let light = Snapshot.pixel(r: 230, g: 230, b: 230)
  static let dark = Snapshot.pixel(r: 0, g: 0, b: 0)

  /// A screen with `colour(x, y)` at each pixel.
  static func screen(_ colour: (Int, Int) -> UInt32) -> Snapshot {
    Snapshot(width: 480, height: 320, pixels: (0..<320).flatMap { y in (0..<480).map { x in colour(x, y) } })
  }

  /// The analyzer's graph, and its number keypad as it drew it, START being typed: Escape taps the erase key.
  func testTheGraphAndTheNumberKeypad() throws {
    for name in ["screen-915.png", "screen-915-big.png", "screen-433.png", "screen-915-burst.png"] {
      XCTAssertEqual(ScreenState.of(try Fixture.screen(name)), .graph, name)
    }
    let keypad = try Fixture.screen("screen-keypad.png")
    XCTAssertEqual(ScreenState.of(keypad), .numberKeypad)
    XCTAssertTrue(ScreenState.of(keypad).isKeypad)
    let tap = try XCTUnwrap(ScreenState.numberKeypad.escapeTouch(on: keypad))
    XCTAssertEqual([tap.x, tap.y], [300, 252])
    XCTAssertFalse(tap.long)
  }

  /// Menus down the right edge, over the graph, as the analyzer drew them (the main menu, FREQUENCY, and SPEED, the
  /// quick menu of the Scan label, which stops short of the bottom): Escape taps the graph beside them.
  func testRealMenus() throws {
    for name in ["screen-menu.png", "screen-menu-frequency.png", "screen-menu-speed.png"] {
      let menu = try Fixture.screen(name)
      XCTAssertEqual(ScreenState.of(menu), .menu, name)
      XCTAssertFalse(ScreenState.of(menu).isKeypad, name)
      let tap = try XCTUnwrap(ScreenState.menu.escapeTouch(on: menu))
      XCTAssertEqual([tap.x, tap.y], [120, 160], name)
    }
  }

  /// The TRACE menu (opened with `menu 5 1`): five buttons over the top half of the right edge, four in
  /// the traces' colours, the first the live trace's yellow. Told for a menu, and the hold reads nothing under it:
  /// its yellow button's top was held as peaks.
  func testTheTraceMenuOfColouredButtons() throws {
    let menu = try Fixture.screen("screen-menu-trace.png")
    XCTAssertEqual(ScreenState.of(menu), .menu)
    let menuLeft = PeakHold.menuLeft(menu)
    // Under the menu, its yellow button's edge (rows 0 to 34) is no level: nothing held there, before the graph's
    // scale is read again or after.
    let hold = PeakHold()
    hold.add(try Fixture.screen("screen-915.png"), at: Date(timeIntervalSinceReferenceDate: 1000))
    let before = try XCTUnwrap(hold.state)
    hold.add(menu, at: Date(timeIntervalSinceReferenceDate: 1001))
    let after = try XCTUnwrap(hold.state)
    for (i, row) in after.rows.enumerated() where after.graph.left + i >= menuLeft {
      XCTAssertTrue(row == nil || row == before.rows[i], "column \(after.graph.left + i): \(String(describing: row))")
    }
    XCTAssertFalse(after.peaks.contains { $0.column >= menuLeft }, "no peak under the menu")
    for name in ["screen-915.png", "screen-915-big.png", "screen-915-waterfall-biggest.png", "screen-2400.png"] {
      XCTAssertEqual(ScreenState.of(try Fixture.screen(name)), .graph, "\(name): no menu")
    }
  }

  /// A menu down the right edge, over the graph: Escape taps the graph beside it.
  func testAMenuOverTheGraph() throws {
    let graph = try Fixture.screen("screen-915.png")
    var menu = graph
    for y in 0..<320 {
      for x in 400..<480 {
        // Light buttons with a line of dark words in each.
        menu.pixels[y * 480 + x] = (y % 29 > 20 && x % 7 < 3) ? Self.dark : Self.light
      }
    }
    XCTAssertEqual(ScreenState.of(menu), .menu)
    XCTAssertFalse(ScreenState.of(menu).isKeypad)
    let tap = try XCTUnwrap(ScreenState.menu.escapeTouch(on: menu))
    XCTAssertEqual([tap.x, tap.y], [120, 160])
  }

  /// A light screen that isn't one Escape knows: it touches nothing there.
  func testALightScreenItDoesntKnow() {
    let keys = Self.screen { x, y in (x % 48 == 0 || y % 40 == 0) ? Self.dark : Self.light }
    XCTAssertEqual(ScreenState.of(keys), .other)
    XCTAssertTrue(ScreenState.of(keys).isKeypad, "taken to wait, as a keypad does")
    XCTAssertNil(ScreenState.other.escapeTouch(on: keys))
    XCTAssertNil(ScreenState.graph.escapeTouch(on: keys))
  }

  /// The SD card's file browser as the analyzer drew it (STORAGE › LOAD CAPTURE with a file, LOAD CMD
  /// with none, and in DEL and REN modes): Escape taps its X, never a file. The analyzer sweeps meanwhile.
  func testTheFileBrowser() throws {
    for name in ["screen-browser.png", "screen-browser-empty.png", "screen-browser-del.png", "screen-browser-ren.png"] {
      let browser = try Fixture.screen(name)
      XCTAssertEqual(ScreenState.of(browser), .fileBrowser, name)
      XCTAssertFalse(ScreenState.fileBrowser.isKeypad, name)
      XCTAssertFalse(ScreenState.fileBrowser.drawsSweeps, "\(name): a capture can't wait for a drawing")
      XCTAssertEqual(ScreenState.fileBrowser.peaksWidth(480), 0, name)
      let tap = try XCTUnwrap(ScreenState.fileBrowser.escapeTouch(on: browser))
      XCTAssertEqual([tap.x, tap.y], [460, 310], "\(name): the X")
      XCTAssertFalse(tap.long, name)
    }
  }

  /// The keyboard for a name (REN on a file), with its name and once cleared: Escape holds ← to clear
  /// the name, then presses it, and the keyboard closes with nothing changed.
  func testTheNameKeyboard() throws {
    for name in ["screen-name-keyboard.png", "screen-name-keyboard-empty.png"] {
      let keyboard = try Fixture.screen(name)
      XCTAssertEqual(ScreenState.of(keyboard), .nameKeyboard, name)
      XCTAssertTrue(ScreenState.nameKeyboard.isKeypad, "\(name): no sweep while it's open")
      let hold = try XCTUnwrap(ScreenState.nameKeyboard.escapeTouch(on: keyboard))
      XCTAssertEqual([hold.x, hold.y], [408, 264], "\(name): ←")
      XCTAssertTrue(hold.long, "\(name): held, to clear the name")
      let press = try XCTUnwrap(ScreenState.nameKeyboard.escapeTouch(on: keyboard, cleared: true))
      XCTAssertEqual([press.x, press.y], [408, 264])
      XCTAssertFalse(press.long, "\(name): then pressed, to close it")
    }
    XCTAssertGreaterThan(ScreenState.longPress, 0.5, "longer than the firmware's 500 ms")
  }

  /// A file the browser couldn't show (0.bmp): a box over a black screen, waiting for a touch. Escape
  /// taps the middle third, which closes it; the analyzer doesn't sweep meanwhile.
  func testAFileTheBrowserCouldntShow() throws {
    let error = try Fixture.screen("screen-file-error.png")
    XCTAssertEqual(ScreenState.of(error), .fileError)
    XCTAssertTrue(ScreenState.fileError.isKeypad)
    let tap = try XCTUnwrap(ScreenState.fileError.escapeTouch(on: error))
    XCTAssertTrue((160..<320).contains(tap.x), "the middle third")
    XCTAssertFalse(tap.long)
  }

  /// A form of large buttons (MODE, LEVEL CAL), drawn as the firmware draws one: black, buttons from x 30 to 449, 34
  /// pixels a row. Escape never touches it (its buttons start calibrations), and it isn't taken for a menu.
  func testAFormIsNeverTouched() {
    let form = Self.screen { x, y in
      let row = y / 35
      guard row > 0, x >= 30, x < 450, y % 35 < 34 else { return Self.dark }  // the first row a title, black
      if y % 35 == 0 || x == 30 || x == 449 { return Snapshot.pixel(r: 128, g: 128, b: 128) }
      return (x > 40 && x < 120 && y % 35 > 12 && y % 35 < 24) ? Self.dark : Self.light  // the button's words
    }
    XCTAssertEqual(ScreenState.of(form), .form)
    XCTAssertNil(ScreenState.form.escapeTouch(on: form))
    XCTAssertFalse(ScreenState.menuOpen(form) && ScreenState.of(form) == .menu)
  }

  /// The touch calibration screen, drawn as the firmware draws it: black, a star in a corner, a line of small words.
  /// Every touch there is stored as calibration: Escape leaves it alone.
  /// The graph's left edge, where the live screen's sweep drawings begin, is taken only from a screen that shows the
  /// graph: the file browser's buttons and the name keyboard's keys read as a grid from x = 0, and a live screen started
  /// over them waited out every capture and read after (Escape after the browser's X took 10 to 13 s).
  func testTheGraphsEdgeIsTakenOnlyWhereTheGraphShows() throws {
    for name in ["screen-browser.png", "screen-browser-ren.png", "screen-name-keyboard.png", "screen-keypad.png"] {
      let screen = try Fixture.screen(name)
      XCTAssertNil(Session.graphLeftShown(on: screen), name)
    }
    XCTAssertEqual(Graph.find(on: try Fixture.screen("screen-browser.png"))?.left, 0, "the browser's grid of buttons")
    for name in ["screen-915.png", "screen-915-no-waterfall.png", "screen-915-waterfall-biggest.png"] {
      XCTAssertEqual(Session.graphLeftShown(on: try Fixture.screen(name)), 30, name)
    }
  }

  /// The touch calibration screen as the firmware draws it (v1.4-333's `getTouchPoint`): black, its 9 × 9 mark with
  /// the top left at `x`, `y`, and a line of small words across the middle.
  static func calibration(markAt x: Int, _ y: Int) -> Snapshot {
    screen { px, py in
      let (column, row) = (px - x, py - y)
      let mark =
        (0..<9).contains(column) && (0..<9).contains(row)
        && ScreenState.calibrationMarkRows[row] & (1 << (8 - column)) != 0
      let words = px >= 195 && px < 290 && py >= 156 && py < 163 && (px + py) % 3 == 0
      return mark || words ? Snapshot.pixel(r: 255, g: 255, b: 255) : dark
    }
  }

  func testTheTouchCalibrationScreenIsNeverTouched() {
    let calibration = Self.calibration(markAt: 12, 12)
    let state = ScreenState.of(calibration)
    XCTAssertNil(state.escapeTouch(on: calibration), "\(state)")
  }

  /// The touch calibration screen is told by its mark and its words, for the window to keep its clicks from it: a
  /// click there is stored as a calibration point. No other screen is taken for it.
  func testTheTouchCalibrationScreenIsTold() throws {
    let upperLeft = Self.calibration(markAt: 12, 12)
    XCTAssertEqual(ScreenState.touchCalibration(upperLeft), .upperLeft)
    XCTAssertEqual(ScreenState.touchCalibration(Self.calibration(markAt: 459, 299)), .lowerRight)
    // In another colour (the firmware's `color` command), and with a few pixels of the mark lost.
    var tinted = upperLeft
    for i in tinted.pixels.indices where tinted.pixels[i] != Self.dark {
      tinted.pixels[i] = Snapshot.pixel(r: 255, g: 255, b: 0)
    }
    tinted.pixels[12 * 480 + 16] = Self.dark
    tinted.pixels[20 * 480 + 16] = Self.dark
    XCTAssertEqual(ScreenState.touchCalibration(tinted), .upperLeft)

    // Not it: a black screen, the words without the mark, the mark with something else on the screen, a mark
    // elsewhere, and every screen the tinySA drew for these tests.
    XCTAssertNil(ScreenState.touchCalibration(Self.screen { _, _ in Self.dark }))
    XCTAssertNil(ScreenState.touchCalibration(Self.calibration(markAt: -100, -100)))
    var busy = upperLeft
    for x in 300..<340 { busy.pixels[60 * 480 + x] = Self.light }
    XCTAssertNil(ScreenState.touchCalibration(busy))
    XCTAssertNil(ScreenState.touchCalibration(Self.calibration(markAt: 240, 40)))
    let smaller = Snapshot(width: 320, height: 240, pixels: Array(repeating: Self.dark, count: 320 * 240))
    XCTAssertNil(ScreenState.touchCalibration(smaller), "another analyzer's screen")
    let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
    let screens = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter {
      $0.hasPrefix("screen-") && $0.hasSuffix(".png")
    }
    XCTAssertGreaterThan(screens.count, 30)
    for name in screens { XCTAssertNil(ScreenState.touchCalibration(try Fixture.screen(name)), name) }
    // A screen with no graph on it, so taken for one that isn't known: the window looks for the marks there.
    XCTAssertEqual(ScreenState.of(upperLeft), .other)
    XCTAssertEqual(ScreenState.of(Self.calibration(markAt: 459, 299)), .other)
  }

  /// A screen like the Version screen (CONFIG › VERSION, the firmware's `show_version`): the screen cleared, then lines
  /// of white words from its top left. The analyzer waits there for a touch, its sweep stopped, and the commands a sweep
  /// runs get no answer for 20 s: it isn't the graph, so nothing is sent into it and no peak is drawn over it. Its
  /// lines are all of one height, with no larger first line, so it isn't the Version screen's form, and Escape leaves
  /// it alone.
  func testAClearedScreenWithNoGraphIsntTheGraph() throws {
    let white = Snapshot.pixel(r: 255, g: 255, b: 255)
    let version = Self.screen { x, y in
      // A line of words every 15 rows, 11 high, down to the time; each a different length, a gap every few pixels.
      let line = (y - 5) / 15
      guard y >= 5, line < 17, (y - 5) % 15 < 11, x >= 5, x < 120 + (line * 53) % 300 else { return Self.dark }
      return (x * 7 + y * 3) % 5 < 2 ? white : Self.dark
    }
    let state = ScreenState.of(version)
    XCTAssertEqual(state, .other)
    XCTAssertNil(ScreenState.touchCalibration(version), "clicks go through to it: a touch closes it")
    XCTAssertTrue(state.isKeypad, "taken to wait, as a keypad does: nothing a sweep runs is sent")
    XCTAssertFalse(state.drawsSweeps)
    XCTAssertEqual(state.peaksWidth(480), 0, "no peak over it")
    XCTAssertNil(state.escapeTouch(on: version), "Escape doesn't touch a screen it doesn't know")
    XCTAssertNil(ScreenState.versionScreen(version), "lines of one height: not the Version screen's form")
    XCTAssertNil(Session.graphLeftShown(on: version))
    // A cleared screen alone (the moment before its words are drawn), and the touch test's: the same.
    XCTAssertEqual(ScreenState.of(Self.screen { _, _ in Self.dark }), .other)
    // The graph still is one with most of each grid line hidden (a trace filling the graph, say), where the peak hold
    // finds no graph any more: three lines with a quarter of their dots showing are enough.
    var busy = try Fixture.screen("screen-915-no-waterfall.png")
    let graph = try XCTUnwrap(Graph.find(on: busy))
    for y in graph.top...graph.bottom {
      for x in 180..<400 { busy.pixels[y * 480 + x] = Snapshot.pixel(r: 255, g: 255, b: 0) }
    }
    XCTAssertNil(Graph.find(on: busy))
    XCTAssertEqual(ScreenState.of(busy), .graph)
    // Another analyzer's screen (a tinySA's 320 × 240, a NanoVNA's) is told as before: its graph, unless a menu or a
    // keypad shows. A NanoVNA-H4's is 480 × 320 too, and a Smith chart alone has no grid across it.
    let small = Snapshot(width: 320, height: 240, pixels: [UInt32](repeating: Self.dark, count: 320 * 240))
    XCTAssertEqual(ScreenState.of(small), .graph)
    XCTAssertEqual(ScreenState.of(version, tinySA: false), .graph)
    XCTAssertEqual(ScreenState.of(try Fixture.screen("screen-keypad.png"), tinySA: false), .numberKeypad)
  }

  /// The Version screen as a tinySA Ultra+ ZS406 on v1.4-345 drew it: a screenshot, a capture decoded with its white
  /// as 248, 252, 248 six minutes before, and three screenshots 7 s apart nearly an hour later, its hardware line and
  /// thread table changed. Told by its form, and Escape touches the middle of its first line (any touch closes it).
  /// Every other screen is left alone, the ones a touch would act on among them.
  func testTheVersionScreenIsToldByItsForm() throws {
    let pictures = ["screen-version.png", "screen-version-other-white.png"] + (1...3).map { "screen-version-\($0).png" }
    for name in pictures {
      let screen = try Fixture.screen(name)
      XCTAssertEqual(ScreenState.of(screen), .other, name)
      let touch = try XCTUnwrap(ScreenState.versionScreen(screen), name)
      XCTAssertEqual(touch.x, 111, name)  // the name "tinySA ULTRA+ ZS406", from 5 to 218
      XCTAssertEqual(touch.y, 11, name)  // its rows, 5 to 18
      let escape = try XCTUnwrap(ScreenState.other.escapeTouch(on: screen), name)
      XCTAssertEqual(escape.x, touch.x)
      XCTAssertFalse(escape.long, "a tap: the firmware closes it as the touch goes down")
    }
    let real = try Fixture.screen("screen-version.png")
    func changed(_ change: (inout Snapshot) -> Void) -> Snapshot {
      var screen = real
      change(&screen)
      return screen
    }
    let white = Snapshot.pixel(r: 255, g: 255, b: 255)
    // Not by its clock, nor its words' exact colour.
    XCTAssertNotNil(ScreenState.versionScreen(changed { screen in
      for y in 233...241 { for x in 0..<480 { screen.pixels[y * 480 + x] = Self.dark } }
    }), "the time line not drawn yet")
    XCTAssertNotNil(ScreenState.versionScreen(changed { screen in
      for i in screen.pixels.indices where screen.pixels[i] == white { screen.pixels[i] = Snapshot.pixel(r: 190, g: 200, b: 190) }
    }), "words in another grey")
    XCTAssertNotNil(ScreenState.versionScreen(changed { screen in
      for i in [1_000, 50_000, 140_000] { screen.pixels[i] = Snapshot.pixel(r: 255, g: 0, b: 0) }
    }), "a few stray pixels")
    // Not when anything else is drawn on it: a stroke as the touch test draws one, a coloured box (UPDATE FIRMWARE?'s
    // buttons), or words that don't start at its left edge.
    XCTAssertNil(ScreenState.versionScreen(changed { screen in
      for y in 40..<300 { for x in 400..<403 { screen.pixels[y * 480 + x] = white } }
    }), "a stroke drawn down it")
    XCTAssertNil(ScreenState.versionScreen(changed { screen in
      for y in 194..<230 { for x in 60..<180 { screen.pixels[y * 480 + x] = Snapshot.pixel(r: 0, g: 80, b: 160) } }
    }), "a coloured box")
    XCTAssertNil(ScreenState.versionScreen(changed { screen in
      for y in 0..<320 {
        for x in stride(from: 479, through: 60, by: -1) { screen.pixels[y * 480 + x] = screen.pixels[y * 480 + x - 60] }
        for x in 0..<60 { screen.pixels[y * 480 + x] = Self.dark }
      }
    }), "its words 65 pixels in")
    XCTAssertNil(ScreenState.versionScreen(changed { screen in
      for y in 0..<20 { for x in 0..<480 { screen.pixels[y * 480 + x] = Self.dark } }
    }), "no larger first line")
    // The other cleared screens that wait for a touch: USB DISK MODE's five lines from 10 pixels in, the touch test's
    // one line at the bottom, the touch calibration screen.
    let disk = Self.screen { x, y in
      let line = [10, 36, 49, 75, 88].firstIndex { (($0)..<($0 + 10)).contains(y) }
      guard let line, x >= 10, x < 200 + line * 40, (x * 7 + y * 3) % 5 < 2 else { return Self.dark }
      return white
    }
    XCTAssertEqual(ScreenState.of(disk), .other)
    XCTAssertNil(ScreenState.versionScreen(disk))
    let touchTest = Self.screen { x, y in
      y >= 306 && y < 316 && x >= 5 && x < 400 && (x * 7 + y * 3) % 5 < 2 ? white : Self.dark
    }
    XCTAssertNil(ScreenState.versionScreen(touchTest))
    XCTAssertNil(ScreenState.versionScreen(Self.calibration(markAt: 12, 12)))
    XCTAssertNil(ScreenState.other.escapeTouch(on: Self.calibration(markAt: 12, 12)))
    // Nor any screen the tinySA drew for these tests, nor another analyzer's.
    let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
    let screens = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter {
      $0.hasPrefix("screen-") && $0.hasSuffix(".png") && !$0.hasPrefix("screen-version")
    }
    XCTAssertGreaterThan(screens.count, 30)
    for name in screens { XCTAssertNil(ScreenState.versionScreen(try Fixture.screen(name)), name) }
    let small = Snapshot(width: 320, height: 240, pixels: [UInt32](repeating: Self.dark, count: 320 * 240))
    XCTAssertNil(ScreenState.versionScreen(small))
  }

  /// A screen that isn't known is taken to wait, the session's work held back, until sweeps are seen drawn on it: a
  /// screen that waits draws none, so two in a row say the analyzer sweeps whatever the picture shows (the picture
  /// gone stale, a grid in a colour the picture isn't told by). One alone may be the graph drawn again as such a
  /// screen closes. A keypad is a keypad however many sweeps were counted before it opened.
  func testSweepsDrawnOnAScreenThatIsntKnownSayItSweeps() {
    XCTAssertTrue(Session.waits(.other, sweepsDrawnOnIt: 0))
    XCTAssertTrue(Session.waits(.other, sweepsDrawnOnIt: 1))
    XCTAssertFalse(Session.waits(.other, sweepsDrawnOnIt: 2))
    XCTAssertFalse(Session.waits(.other, sweepsDrawnOnIt: 40))
    for state in [ScreenState.numberKeypad, .nameKeyboard, .fileError] {
      XCTAssertTrue(Session.waits(state, sweepsDrawnOnIt: 0), "\(state)")
      XCTAssertTrue(Session.waits(state, sweepsDrawnOnIt: 5), "\(state)")
    }
    for state in [ScreenState.graph, .menu, .fileBrowser, .form] {
      XCTAssertFalse(Session.waits(state, sweepsDrawnOnIt: 0), "\(state)")
    }
  }

  /// Every screen the analyzer drew for the tests before these: as they were (the graph, menus, the number keypad).
  func testTheScreensBeforeAreAsThey() throws {
    let graphs = [
      "screen-915.png", "screen-915-big.png", "screen-433.png", "screen-915-burst.png", "screen-2400.png",
      "screen-2400-later.png", "screen-915-no-waterfall.png", "screen-915-waterfall-biggest.png", "screen-armed.png",
      "screen-paused.png", "screen-ref-auto.png", "screen-ref-manual.png", "screen-single.png", "screen-subtract.png",
      "screen-measure-cp.png", "screen-measure-off.png", "screen-measure-oip3.png", "screen-measure-pass.png",
      "screen-measure-snr.png",
    ]
    for name in graphs + ["screen-multi-band.png"] {
      XCTAssertEqual(ScreenState.of(try Fixture.screen(name)), .graph, name)
    }
    for name in ["screen-menu.png", "screen-menu-frequency.png", "screen-menu-speed.png", "screen-menu-trace.png",
      "screen-zero-span-menu.png"]
    {
      XCTAssertEqual(ScreenState.of(try Fixture.screen(name)), .menu, name)
    }
    XCTAssertEqual(ScreenState.of(try Fixture.screen("screen-keypad.png")), .numberKeypad)
    // Sweeps are drawn on the graph and beside a menu, nowhere else.
    let states: [ScreenState] = [.graph, .menu, .numberKeypad, .nameKeyboard, .fileBrowser, .fileError, .form, .other]
    XCTAssertEqual(states.map(\.drawsSweeps), [true, true, false, false, false, false, false, false])
  }
}

/// The parts of the frequencies under a tinySA Ultra's graph, as its firmware takes touches there: below the graph (its
/// waterfall too), the start's side, the switch between START/STOP and CENTER/SPAN, and the stop's side.
final class FrequencyRowTests: XCTestCase {
  func testThePartsOfTheRowUnderTheGraph() throws {
    for name in ["screen-915.png", "screen-915-big.png", "screen-2400.png"] {
      let screen = try Fixture.screen(name)
      let bottom = try XCTUnwrap(Graph.find(on: screen)?.bottom, name)
      XCTAssertTrue([310, 240, 180, 90].contains(bottom), "\(name): the graph ends at \(bottom)")
      func part(_ x: Int, _ y: Int = 315) -> FrequencyRow.Part? { FrequencyRow.part(x: x, y: y, graphBottom: bottom) }
      XCTAssertEqual(part(30), .start, "\(name): START, from the left panel's edge")
      XCTAssertEqual(part(100), .start, "\(name): START")
      XCTAssertEqual(part(309), .start, "\(name): the start's side to 310")
      XCTAssertEqual(part(310), .labels, "\(name): the switch from 310")
      XCTAssertEqual(part(380), .labels, "\(name): the word STOP")
      XCTAssertEqual(part(409), .labels, "\(name): the switch to 410")
      XCTAssertEqual(part(410), .stop, "\(name): the stop's side from 410")
      XCTAssertEqual(part(440), .stop, "\(name): the stop's value")
      XCTAssertEqual(part(100, bottom - 9), .start, "\(name): 10 rows above the graph's bottom")
      XCTAssertNil(part(100, bottom - 10), "\(name): the graph")
      XCTAssertNil(part(29), "\(name): the left panel")
    }
  }
}
