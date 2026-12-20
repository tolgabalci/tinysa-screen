/// The parts of the analyzer's screen that a picture of it in other colours treats apart, read from its pixels: the
/// waterfall, which has a scale of its own, and what stands over the graph with its own light faces and dark words (a
/// menu's buttons, a keypad, a form). The rest is the graph, its words and its traces.
public struct ScreenParts: Equatable, Sendable {
  /// The waterfall's rows, empty where there's none, and its first column.
  public var waterfall: Range<Int> = 0..<0
  public var left = 0
  /// What stands over the graph: each of a menu's buttons, a keypad, the file browser, a form, a file's error.
  public var plates: [Plate] = []

  public struct Plate: Equatable, Sendable {
    public var rows: Range<Int>
    public var columns: Range<Int>
  }

  public init(of screen: Snapshot) {
    let whole = Plate(rows: 0..<screen.height, columns: 0..<screen.width)
    let state = ScreenState.of(screen)
    switch state {
    case .numberKeypad, .nameKeyboard, .fileBrowser:
      plates = [whole]
      return
    case .form, .fileError:
      plates = [Self.drawn(on: screen)]
      return
    case .other where ScreenState.keypadOpen(screen):
      plates = [whole]
      return
    case .graph, .menu, .other: break
    }
    left = screen.width / 16
    waterfall = Self.waterfallRows(on: screen, from: left)
    if state == .menu {
      let edge = PeakHold.menuEdge(width: screen.width)
      plates = Self.buttons(on: screen, from: edge).map { Plate(rows: $0, columns: edge..<screen.width) }
    }
  }

  /// The box around what's drawn: the rows and columns with an eighth of them or more not black. A form's slider marks
  /// stand a pixel out of it.
  private static func drawn(on screen: Snapshot) -> Plate {
    var rows = [Int](repeating: 0, count: screen.height)
    var columns = [Int](repeating: 0, count: screen.width)
    for y in 0..<screen.height {
      for x in 0..<screen.width where !ScreenState.dark(screen, x, y) {
        rows[y] += 1
        columns[x] += 1
      }
    }
    func span(_ counts: [Int], of all: Int) -> Range<Int> {
      guard let first = counts.firstIndex(where: { $0 * 8 >= all }), let last = counts.lastIndex(where: { $0 * 8 >= all })
      else { return 0..<0 }
      return first..<last + 1
    }
    return Plate(rows: span(rows, of: screen.width), columns: span(columns, of: screen.height))
  }

  /// The rows of each of a menu's buttons: lit from its left end to its right for a button's height. The frequency
  /// line's words under a menu are never that tall, so they take the colours of the rest of their line.
  private static func buttons(on screen: Snapshot, from edge: Int) -> [Range<Int>] {
    let ends = [edge + 2, screen.width - 3]
    var found: [Range<Int>] = []
    var start: Int?
    for y in 0...screen.height {
      if y < screen.height, ends.allSatisfy({ !ScreenState.dark(screen, $0, y) }) {
        start = start ?? y
      } else if let from = start {
        if y - from >= screen.height / 20 { found.append(from..<y) }
        start = nil
      }
    }
    return found
  }

  /// The waterfall's rows: those mostly in its blues, and any next to them mostly in its other colours, as a strong
  /// wideband signal makes one: the band with the most rows, or the lowest of two as tall. From there down to the
  /// frequency line, since a waterfall just begun fills only its top, and a menu closed leaves some of it below.
  private static func waterfallRows(on screen: Snapshot, from left: Int) -> Range<Int> {
    let right = screen.width * 13 / 16  // left of a menu
    let height = screen.height
    let step = 3
    let sampled = (right - left + step - 1) / step
    var blue = [Bool](repeating: false, count: height)
    var any = [Bool](repeating: false, count: height)
    for y in height / 4..<height {
      var (blues, members) = (0, 0)
      for x in stride(from: left, to: right, by: step) {
        let pixel = screen.pixels[y * screen.width + x]
        let (r, g, b) = Snapshot.rgb(pixel)
        if b > 110, Int(b) > Int(r) + 60, g < 200 { blues += 1 }
        // Not a trace's yellow (alone, or over another trace or the grid) nor white, where traces meet: a flat trace on
        // the row above would pass for the waterfall.
        let trace = r == 255 && g == 255 && [0, 0x41, 0x83, 0xC5, 0xFF].contains(b)
        if !trace, (b >= 0x80 && b >= g && g >= r) || (r == 255 && g >= b) {
          members += 1
        }
      }
      blue[y] = blues * 3 > sampled
      any[y] = blue[y] || members * 5 > sampled * 3
    }
    var best = 0..<0
    var y = height / 4
    while y < height {
      guard any[y] else {
        y += 1
        continue
      }
      let start = y
      while y < height, any[y] { y += 1 }
      if y - start >= best.count, blue[start..<y].contains(true) { best = start..<y }
    }
    return best.isEmpty ? best : best.lowerBound..<max(best.upperBound, height * 311 / 320)
  }
}

extension ScreenParts {
  /// The runs of a light picture's pixels, each in its inks (`LightPicture.Inks`), `row` pixels from one row to the next
  /// (`width` unless given): the graph and its words, the waterfall, then over them what keeps the analyzer's own
  /// colours, its black too (`plates`).
  public func eachRun(width: Int, height: Int, row: Int? = nil, _ run: (Range<Int>, LightPicture.Inks) -> Void) {
    let row = row ?? width
    for y in 0..<height {
      let start = y * row
      let left = waterfall.contains(y) ? self.left : width
      run(start..<start + left, .light)
      run(start + left..<start + width, .waterfall)
    }
    for plate in plates {
      for y in plate.rows { run(y * row + plate.columns.lowerBound..<y * row + plate.columns.upperBound, .own) }
    }
  }
}
