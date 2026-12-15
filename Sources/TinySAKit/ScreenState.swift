/// What the analyzer's screen shows over its graph, read from its pixels: its number keypad (a value being typed), its
/// keyboard for a name, the SD card's file browser, a file from it that couldn't be shown, a menu (the light column at
/// its right), a form of large buttons, another screen, or just the graph. Escape gets back to the graph with the
/// analyzer's own touches, and only on a screen it knows (`escapeTouch`): a form's buttons can start a calibration, and
/// every touch on the touch calibration screen is stored as calibration.
///
/// The keypads matter beyond Escape: while one is open the analyzer doesn't sweep, so `waitscan` holds its console until
/// the keypad closes (or its jog wheel moves). A command the sweep runs (`sweep`, `menu`, `pause`, `data`) is refused
/// at once with "keypad active" from firmware v1.4-260 on, and gave up after 20 s with "Command timeout" and no prompt
/// before that. `touch`, `release`, `status` and `capture` still answer. A file the browser shows holds the sweep the
/// same way.
public enum ScreenState: Equatable, Sendable {
  case graph
  case menu
  case numberKeypad
  /// The keyboard for a name (a file, a preset, a band): ten keys a row, ← and ⏎ at the bottom right, the name below.
  case nameKeyboard
  /// The SD card's file browser: its files, and DEL, REN, <, the page, > and X along the bottom.
  case fileBrowser
  /// A file opened from the browser that couldn't be shown: a box over a black screen, waiting for a touch.
  case fileError
  /// A form of large buttons (MODE, LEVEL CAL and the like): black at the right edge, where a menu has its buttons.
  case form
  /// Another screen that isn't known: over the graph and mostly light, or, on a tinySA Ultra, with no graph on it. The
  /// analyzer clears its screen for its version (CONFIG › VERSION), its touch test and the like, and waits there for a
  /// touch with its sweep stopped: a command the sweep runs gets no answer there, only "Command timeout" 20 s later.
  case other

  /// `tinySA` false for a NanoVNA's screen (a NanoVNA-H4's is 480 × 320 too): one with no grid across it (a Smith
  /// chart alone) is its graph all the same.
  public static func of(_ screen: Snapshot, tinySA: Bool = true) -> ScreenState {
    guard screen.width == 480, screen.height == 320 else {
      // Another analyzer's screen: a menu, or a keypad left to its own keys.
      if keypadOpen(screen) { return .other }
      return menuOpen(screen) ? .menu : .graph
    }
    if fileError(screen) { return .fileError }
    if formOpen(screen) { return .form }
    if keypadOpen(screen) {
      if numberKeypad(screen) { return .numberKeypad }
      if fileBrowser(screen) { return .fileBrowser }
      if nameKeyboard(screen) { return .nameKeyboard }
      return .other
    }
    if menuOpen(screen) { return .menu }
    return !tinySA || graphShown(screen) ? .graph : .other
  }

  /// Whether the graph is on a tinySA Ultra's screen: its grid's lines (grey, a pixel in two), three of them at least
  /// with a quarter of their dots or more showing, so a trace, a waterfall or a menu can hide the rest. A screen the
  /// analyzer cleared for its version or its touch test has none: white words on black, no grey line.
  static func graphShown(_ screen: Snapshot) -> Bool {
    let from = screen.width / 16
    let to = screen.width * 15 / 16
    var lines = 0
    for y in 0..<screen.height {
      var grey = 0
      for x in from..<to where Graph.isGrid(screen.pixels[y * screen.width + x]) { grey += 1 }
      if grey > (to - from) / 8 {
        lines += 1
        if lines >= 3 { return true }
      }
    }
    return false
  }

  /// Whether the analyzer draws its sweeps on the screen in this state: on the graph, and beside a menu. A keypad, the
  /// file browser, a form and a screen that isn't known draw none, so there's no drawing to wait for.
  public var drawsSweeps: Bool { self == .graph || self == .menu }

  /// Whether the analyzer waits on a keypad (or a file the browser shows), not sweeping. A screen that isn't known is
  /// taken to wait too: with no graph on it, it shows no sweep, and the commands a sweep runs get no answer there.
  public var isKeypad: Bool {
    switch self {
    case .numberKeypad, .nameKeyboard, .fileError, .other: return true
    case .graph, .menu, .fileBrowser, .form: return false
    }
  }

  /// How much of the screen, from its left, the peak hold is drawn over in this state, `width` pixels wide: the graph
  /// left of a menu, all of it on the graph, none over anything else (the hold isn't what it shows).
  public func peaksWidth(_ width: Int) -> Int {
    switch self {
    case .graph: return width
    case .menu: return PeakHold.menuEdge(width: width)
    case .numberKeypad, .nameKeyboard, .fileBrowser, .fileError, .form, .other: return 0
    }
  }

  /// Where Escape touches the analyzer's screen in this state, and whether it holds the touch down (a long press):
  /// the number keypad's erase key (a character a press, then, with nothing typed, the keypad); the name keyboard's ←,
  /// held to clear the name, then pressed to close the keyboard (`cleared`: the name was cleared); the browser's X; the
  /// middle third of a file it couldn't show (its left third shows the file before, its right third the next); the
  /// graph left of a menu; the Version screen's first line (`versionScreen`), which any touch closes. Nil on the graph,
  /// on a form and on any other screen it doesn't know: a touch there can act (v1.4-345's UPDATE FIRMWARE? box starts
  /// the update on a touch of its button, the USB DISK MODE screen ends on one).
  public func escapeTouch(on screen: Snapshot, cleared: Bool = false) -> (x: Int, y: Int, long: Bool)? {
    switch self {
    case .numberKeypad: return (Self.erase.x, Self.erase.y, false)
    case .nameKeyboard: return (Self.nameErase.x, Self.nameErase.y, !cleared)
    case .fileBrowser: return (Self.browserClose.x, Self.browserClose.y, false)
    case .fileError: return (screen.width / 2, 250, false)
    case .menu: return (screen.width / 4, screen.height / 2, false)
    case .other: return Self.versionScreen(screen).map { ($0.x, $0.y, false) }
    case .graph, .form: return nil
    }
  }

  /// The tinySA Ultra's Version screen (CONFIG › VERSION, the firmware's `show_version`): the screen cleared to black,
  /// then lines of white words from 5 pixels in at its top left, all from that edge, the first (the analyzer's name) in
  /// a larger font, down to a table of its threads and the time, redrawn every 0.32 s. The analyzer waits there for a
  /// touch, any touch, with its sweep stopped. Told by its form, not by its words or its colours' exact values: two
  /// tones, black and a light grey, with a few stray pixels allowed; ten lines of words at least, each 7 to 16 pixels
  /// high, from one left edge near the screen's; the first at the top and taller than the rest; nothing else drawn.
  /// The other screens that wait for a touch on a cleared screen have one line of words (the touch test, the touch
  /// calibration screen) or five (USB DISK MODE). Where to touch it: the middle of its first line. Nil on any other
  /// screen, and on another analyzer's (its own Version screen isn't known).
  public static func versionScreen(_ screen: Snapshot) -> (x: Int, y: Int)? {
    guard screen.width == 480, screen.height == 320, touchCalibration(screen) == nil else { return nil }
    var light = 0
    var odd = 0
    // Each row's light pixels: how many, the leftmost and the rightmost.
    var rows: [(count: Int, left: Int, right: Int)] = []
    for y in 0..<screen.height {
      var row = (count: 0, left: screen.width, right: -1)
      for x in 0..<screen.width {
        let (r, g, b) = screen.rgb(x: x, y: y)
        let high = max(r, g, b)
        let low = min(r, g, b)
        if high < 64 { continue }
        guard low >= 160, high - low <= 48 else {
          odd += 1
          continue
        }
        light += 1
        row.count += 1
        row.left = min(row.left, x)
        row.right = max(row.right, x)
      }
      rows.append(row)
    }
    let all = screen.width * screen.height
    guard odd <= all / 500, light >= all / 50, light <= all / 4 else { return nil }
    // Lines of words: runs of rows with two light pixels or more.
    var runs: [(top: Int, bottom: Int, left: Int, right: Int, ink: Int)] = []
    for (y, row) in rows.enumerated() where row.count >= 2 {
      if let last = runs.last, last.bottom == y - 1 {
        runs[runs.count - 1] = (last.top, y, min(last.left, row.left), max(last.right, row.right), last.ink + row.count)
      } else {
        runs.append((y, y, row.left, row.right, row.count))
      }
    }
    let lines = runs.filter { (7...16).contains($0.bottom - $0.top + 1) }
    guard lines.count >= 10, let first = runs.first, first.top <= 12, lines.first?.top == first.top else { return nil }
    // Nothing but the lines: a few stray pixels at most (a drawing on the touch test's screen is more).
    guard lines.map(\.ink).reduce(0, +) * 100 >= light * 98 else { return nil }
    let heights = lines.map { $0.bottom - $0.top + 1 }
    guard heights[0] >= heights.dropFirst().max()! + 2 else { return nil }
    let lefts = lines.map(\.left).sorted()
    let edge = lefts[lefts.count / 2]
    guard edge <= 12, lines.filter({ abs($0.left - edge) <= 3 }).count * 10 >= lines.count * 9 else { return nil }
    return ((first.left + first.right) / 2, (first.top + first.bottom) / 2)
  }

  /// A point the touch calibration screen asks for.
  public enum CalibrationPoint: Equatable, Sendable {
    case upperLeft, lowerRight
  }

  /// The touch calibration screen (CONFIG › TOUCH CAL, or `touchcal`), and the point it asks for: nil on any other
  /// screen. The firmware (v1.4-333's `getTouchPoint`) clears the screen, draws a 9 × 9 mark 12 pixels in from the
  /// upper left corner, then 21 in from the lower right, and "TOUCH UPPER LEFT *" or "TOUCH LOWER RIGHT *" across the
  /// middle. It stores the next release as that point, and a touch typed over USB (`touch`, `release`) is taken with
  /// the screen's own coordinates in place of the panel's readings, which saves a wrong calibration. So nothing is
  /// typed there. `of` takes it for a screen it doesn't know (`other`: no graph on it), which Escape never
  /// touches either.
  public static func touchCalibration(_ screen: Snapshot) -> CalibrationPoint? {
    guard screen.width == 480, screen.height == 320 else { return nil }
    let marks: [(point: CalibrationPoint, x: Int, y: Int)] = [(.upperLeft, 12, 12), (.lowerRight, 459, 299)]
    guard let mark = marks.first(where: { calibrationMark(screen, x: $0.x, y: $0.y) }) else { return nil }
    // The words across the middle, and black everywhere else.
    let words = (x: 100...380, y: 140...180)
    var lit = 0
    for y in words.y {
      for x in words.x where !dark(screen, x, y) { lit += 1 }
    }
    guard lit >= 40 else { return nil }
    // Every pixel looked at (only once the mark is there, so not on the graph's pictures): a few strays allowed.
    var strays = 0
    for y in 0..<screen.height {
      let inWords = words.y.contains(y)
      let inMark = (mark.y - 2...mark.y + 10).contains(y)
      for x in 0..<screen.width {
        if inWords, words.x.contains(x) { continue }
        if inMark, (mark.x - 2...mark.x + 10).contains(x) { continue }
        if !dark(screen, x, y) {
          strays += 1
          if strays > 8 { return nil }
        }
      }
    }
    return mark.point
  }

  /// The firmware's `touch_bitmap`: the mark to touch, a row a line, the leftmost pixel the highest bit of nine.
  static let calibrationMarkRows: [UInt16] = [
    0b000010000, 0b010010010, 0b001010100, 0b000010000, 0b111101111, 0b000010000, 0b001010100, 0b010010010,
    0b000010000,
  ]

  /// Whether the calibration mark is drawn with its top left at `x`, `y`: nearly all of its pixels lit, nearly all
  /// of the others in its square dark.
  static func calibrationMark(_ screen: Snapshot, x: Int, y: Int) -> Bool {
    var lit = 0
    var stray = 0
    var count = 0
    for (row, bits) in calibrationMarkRows.enumerated() {
      for column in 0..<9 {
        let set = bits & (1 << (8 - column)) != 0
        let on = !dark(screen, x + column, y + row)
        if set { count += 1 }
        if set, on { lit += 1 }
        if !set, on { stray += 1 }
      }
    }
    return lit >= count - 3 && stray <= 4
  }

  /// How long Escape holds a long press: the firmware takes 500 ms for one.
  public static let longPress: Double = 0.9

  /// The part of the screen Escape's touch in this state changes, to tell when the analyzer has taken the touch up: a
  /// menu's column (the graph beside it sweeps on); the number keypad's value line, as its erase key held down is
  /// drawn in focus before it acts (ui.c keypad_apply_touch), and the next touch sent on that picture made one too
  /// many (bench, 2026-12-15: four for three ⌫, the last on the graph); else all of it.
  public func touchedPart(of screen: Snapshot) -> [UInt32] {
    switch self {
    case .menu:
      let left = screen.width - screen.width / 6
      return (0..<screen.height).flatMap { y in screen.pixels[(y * screen.width + left)..<((y + 1) * screen.width)] }
    case .numberKeypad where screen.height > NumberKeypad.lineTop:
      return Array(screen.pixels[(NumberKeypad.lineTop * screen.width)...])
    default:
      return screen.pixels
    }
  }

  /// The number keypad's erase key (the firmware's KP_BS): the third key of its bottom row, on the tinySA Ultra's
  /// screen of 480 × 320, whose keypad is 4 × 4 keys of 120 × 72 pixels over the line with the value typed.
  static let erase = (x: 300, y: 252)
  /// The name keyboard's ← (0x84 in the firmware's keypads_text): the ninth key of its bottom row of 48 × 48 keys.
  static let nameErase = (x: 408, y: 264)
  /// The browser's X: the last button along its bottom, 40 × 20 pixels.
  static let browserClose = (x: 460, y: 310)

  /// A grey near `level` (the firmware's buttons: 230 a face, 255 a raised edge, 130 a sunk one).
  static func grey(_ screen: Snapshot, _ x: Int, _ y: Int, _ level: Int, within: Int = 20) -> Bool {
    let (r, g, b) = screen.rgb(x: x, y: y)
    return [r, g, b].allSatisfy { abs(Int($0) - level) <= within }
  }

  /// Black, or nearly.
  static func dark(_ screen: Snapshot, _ x: Int, _ y: Int) -> Bool {
    let (r, g, b) = screen.rgb(x: x, y: y)
    return r < 40 && g < 40 && b < 40
  }

  /// The file browser's buttons along the bottom (DEL, REN, <, > and X: each with a raised edge on top and a sunk one
  /// below, whatever its colour) with the page between < and > on the bare background.
  static func fileBrowser(_ screen: Snapshot) -> Bool {
    let buttons = [20, 60, 140, 360, 460].allSatisfy { grey(screen, $0, 300, 255) && grey(screen, $0, 319, 130) }
    let page = grey(screen, 240, 300, 230, within: 12) && grey(screen, 240, 319, 230, within: 12)
    return buttons && page
  }

  /// The name keyboard: keys 48 pixels apart in five rows (a raised edge at the right of each, a sunk one at the left
  /// of the next) over the white line with the name. A key held down has its edges the other way round.
  static func nameKeyboard(_ screen: Snapshot) -> Bool {
    var edges = 0
    for y in [72, 120, 168, 216, 264] {
      for k in 1...9 where grey(screen, 48 * k - 1, y, 255) && grey(screen, 48 * k, y, 130) { edges += 1 }
    }
    let nameLine = [2, 240, 476].allSatisfy { grey(screen, $0, 291, 255) }
    return edges >= 36 && nameLine
  }

  /// The box the browser shows for a file it couldn't open (300 × 60 at 90, 120: a grey title over a white field) on
  /// a black screen, its left column and its frequency line blank too.
  static func fileError(_ screen: Snapshot) -> Bool {
    let box = grey(screen, 240, 128, 230, within: 12) && [100, 240, 380].allSatisfy { grey(screen, $0, 166, 255) }
    let around = [(240, 100), (240, 200), (60, 150), (420, 150)].allSatisfy { dark(screen, $0.0, $0.1) }
    let blank =
      stride(from: 0, to: screen.height, by: 8).allSatisfy { dark(screen, 10, $0) }
      && stride(from: 0, to: screen.width, by: 8).allSatisfy { dark(screen, $0, 315) }
    return box && around && blank
  }

  /// A form of large buttons: light rows from x 30 to 449, black right of them, where a menu down the right edge has
  /// its buttons; in a quarter of the screen's rows at least.
  static func formOpen(_ screen: Snapshot) -> Bool {
    var rows = 0
    var buttonRows = 0
    for y in stride(from: 2, to: screen.height - 2, by: 4) {
      rows += 1
      if light(screen, 60, y), light(screen, 240, y), light(screen, 420, y), dark(screen, 466, y),
        dark(screen, 474, y)
      {
        buttonRows += 1
      }
    }
    return buttonRows * 4 >= rows
  }

  /// A colour over about 150 of 255 in red, green and blue: a key, a menu button, white text; the graph is black.
  static func light(_ screen: Snapshot, _ x: Int, _ y: Int) -> Bool {
    let (r, g, b) = screen.rgb(x: x, y: y)
    return r > 150 && g > 150 && b > 150
  }

  /// Light over most of the screen, above the line along its bottom.
  static func keypadOpen(_ screen: Snapshot) -> Bool {
    var light = 0
    var count = 0
    for y in stride(from: 0, to: max(screen.height - 40, 0), by: 8) {
      for x in stride(from: 0, to: screen.width, by: 8) {
        count += 1
        if Self.light(screen, x, y) { light += 1 }
      }
    }
    return count > 0 && Double(light) > 0.6 * Double(count)
  }

  /// The number keypad's columns: light key faces with darker lines between them, on the tinySA Ultra's screen.
  static func numberKeypad(_ screen: Snapshot) -> Bool {
    guard screen.width == 480, screen.height == 320 else { return false }
    let faces = [60, 180, 300, 420].allSatisfy { Self.light(screen, $0, 10) }
    let lines = [121, 241, 361].allSatisfy { !Self.light(screen, $0, 10) }
    return faces && lines
  }

  /// A menu: its buttons, light with dark words, down the right edge (80 pixels of the Ultra's 480), where the graph
  /// has its black margin and scale. Or a shorter menu of buttons in colours over the top half of that edge: the TRACE
  /// menu's are each trace's colour (yellow, green, magenta, red) above a grey BACK, and its yellow one was taken for
  /// the trace, its top held as peaks. A graph has a few percent of such colours there (its scale's words, a trace
  /// reaching the top), a menu most of it: 88 % for the TRACE menu, 80 to 91 % for the grey ones.
  static func menuOpen(_ screen: Snapshot) -> Bool {
    let left = screen.width - screen.width / 6 + 4
    var light = 0
    var count = 0
    for y in stride(from: 4, to: screen.height - 24, by: 4) {
      for x in stride(from: left, to: screen.width - 4, by: 4) {
        count += 1
        if Self.light(screen, x, y) { light += 1 }
      }
    }
    if count > 0, Double(light) > 0.45 * Double(count) { return true }
    var faces = 0
    var top = 0
    for y in stride(from: 4, to: screen.height / 2, by: 4) {
      for x in stride(from: left, to: screen.width - 4, by: 4) {
        top += 1
        if Self.buttonFace(screen, x, y) { faces += 1 }
      }
    }
    return top > 0 && Double(faces) > 0.6 * Double(top)
  }

  /// A menu button's face: light (a grey button, its words white), or a strong red or green (the TRACE menu's
  /// yellow, green, magenta and red); not the black graph, nor the waterfall's blue.
  static func buttonFace(_ screen: Snapshot, _ x: Int, _ y: Int) -> Bool {
    let (r, g, b) = screen.rgb(x: x, y: y)
    return (r > 150 && g > 150 && b > 150) || r > 200 || g > 200
  }
}

/// The frequencies along the bottom of a tinySA Ultra's 480 × 320 screen, as its firmware takes touches there
/// (`touch_lever_mode_select`): below the graph's bottom less 10 rows (the waterfall below the graph too), the start
/// or center from column 30 (the left panel's before) to 310, the switch between START/STOP and CENTER/SPAN to 410
/// (the word STOP and the room left of it), the stop or span from there. A first touch on the start or stop picks it,
/// a second opens the number keypad for it.
public enum FrequencyRow {
  /// The graph's bottom without a waterfall.
  public static let bottom = 310

  /// A part of the row.
  public enum Part: Sendable {
    /// The start (or center): the left side.
    case start
    /// The switch between START/STOP and CENTER/SPAN, in the middle.
    case labels
    /// The stop (or span): the right side.
    case stop
  }

  /// The part of the row at `x`, `y`; nil off the row.
  public static func part(x: Int, y: Int, graphBottom: Int) -> Part? {
    guard y > graphBottom - 10, x >= 30 else { return nil }
    return x < 310 ? .start : x < 410 ? .labels : .stop
  }
}
