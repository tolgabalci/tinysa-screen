import CoreGraphics
import Foundation
import Vision

/// The analyzer's graph, found from its screen alone: where the grid is, where the live trace (trace 1, yellow) runs,
/// and, read from the screen's own labels with the Mac's text recognition, the levels the grid lines stand for and the
/// frequencies at its edges. Nothing is asked of the analyzer, so this works on fed pictures too and never disturbs a
/// sweep.
public struct Graph: Equatable, Sendable {
  /// Columns of the graph: the first, and one past the last (a sweep point a column on a tinySA Ultra).
  public var left: Int
  public var right: Int
  /// Rows of the top and bottom grid lines, and of each grid line from the top.
  public var top: Int
  public var bottom: Int
  public var gridRows: [Int]

  /// The graph on a screen: nil when there isn't one to find (a menu over it, a screen of another kind). Found once
  /// for a frame, however many look at it (`Snapshot.found`).
  public static func find(on screen: Snapshot) -> Graph? {
    screen.found.graph { look(on: screen) }
  }

  private static func look(on screen: Snapshot) -> Graph? {
    let width = screen.width
    let height = screen.height
    // Horizontal grid lines: dotted grey across the graph, a pixel in two or three.
    var rows: [Int] = []
    let from = width / 16
    let to = width * 15 / 16
    for y in 0..<height {
      var grey = 0
      for x in from..<to where isGrid(screen.pixels[y * width + x]) { grey += 1 }
      if grey > (to - from) / 4 { rows.append(y) }
    }
    // Evenly spaced: the longest run of lines one step apart.
    guard rows.count >= 4 else { return nil }
    var best: [Int] = []
    for i in rows.indices {
      for j in (i + 1)..<rows.count {
        let step = rows[j] - rows[i]
        guard step >= 8 else { continue }
        var run = [rows[i], rows[j]]
        while rows.contains(run.last! + step) { run.append(run.last! + step) }
        if run.count > best.count { best = run }
      }
    }
    guard best.count >= 4, let first = best.first else { return nil }
    let step = best[1] - best[0]
    // The left edge: where the horizontal grid lines start, the leftmost start two of them agree on. A trace crossing
    // the lines there hides their first dots (and the vertical line at the edge can be all trace where a signal sits
    // on the first point), but not on every line; one stray grey pixel doesn't make an edge.
    let starts = best.compactMap { y in (0..<(width / 4)).first { isGrid(screen.pixels[y * width + $0]) } }
    guard let left = Set(starts).sorted().first(where: { x in starts.filter { $0 == x }.count >= 2 }) else {
      return nil
    }
    // The graph has ten divisions (the firmware's NGRIDY), its bottom line often hidden under the trace or the
    // waterfall's top.
    let bottom = min(first + 10 * step, height - 1)
    let gridRows = stride(from: first, through: bottom, by: step).map { $0 }
    return Graph(left: left, right: width, top: first, bottom: bottom, gridRows: gridRows)
  }

  /// The grid's grey, alone or ORed with a trace's colour where they cross... but never a trace's own colour.
  static func isGrid(_ pixel: UInt32) -> Bool {
    let (r, g, b) = Snapshot.rgb(pixel)
    return r >= 0x70 && r < 0xF0 && g >= 0x70 && g < 0xF0 && b >= 0x70 && b < 0xF0
      && abs(Int(r) - Int(b)) < 24 && abs(Int(r) - Int(g)) < 24
  }

  /// Trace 1's colour, yellow, alone or ORed with the grid or another trace (red and green full, blue not).
  static func isTrace(_ pixel: UInt32) -> Bool {
    let (r, g, b) = Snapshot.rgb(pixel)
    return r == 0xFF && g == 0xFF && b < 0xF0
  }

  /// White, as two traces drawn on the same pixel make it (`traceRows`' `whiteHidesLive`).
  static func isWhite(_ pixel: UInt32) -> Bool {
    let (r, g, b) = Snapshot.rgb(pixel)
    return r == 0xFF && g == 0xFF && b >= 0xF0
  }

  /// The live trace's highest row in each column of the graph, nil where it isn't drawn (a menu over it, say).
  ///
  /// The analyzer writes its markers' readouts ("1: 166.4MHz -55.4dBm") at the top of the graph in the trace's own
  /// yellow. The trace is one unbroken line from point to point, so in a column it is a single run of yellow; yellow
  /// in the top two divisions that ends there, with more yellow below it, is that text and is passed over. A trace
  /// reaching up into the text still counts from its top. The plates of the markers' symbols, in the same yellow
  /// (`MarkerSymbol`), are passed over too: the trace counts from its highest pixel above or below them.
  ///
  /// `whiteHidesLive`: the tinySA ORs the colours of traces drawn on the same pixel, and with tinySA Markers its Trace
  /// 3 (Max Decay, magenta) over the live yellow, or over the markers' green Trace 2, draws white. Where the live trace
  /// reaches those holds (a peak as it comes in) it's white, not yellow. A column's live trace is then its highest run of
  /// yellow and white with yellow in it (white on top of it is the live trace up there with the holds); with no yellow
  /// at all, its highest white (the live trace hidden under the holds, or under them all the same). Where the holds
  /// alone meet above the live trace, the run with the yellow below wins. Yellow in the top two divisions with only
  /// white below it is readouts' text too: on a tinySA Ultra+ ZS406 on v1.4-345 with tinySA Markers, MEASURE's markers
  /// on Trace 1 wrote yellow readouts over noise the holds all met, and the markers went onto that noise at the
  /// readouts' level, the graph's top. Markers' plates of any trace's colour are passed over.
  public func traceRows(on screen: Snapshot, whiteHidesLive: Bool = false) -> [Int?] {
    traceRuns(on: screen, whiteHidesLive: whiteHidesLive).map { $0?.top }
  }

  /// The same, each column's run of the live trace whole: its top and bottom rows. The firmware draws the trace as a
  /// line from point to point, so a column holds its own point's row and the line's way half toward each neighbour: the
  /// top of a column beside a strong neighbour is the line rising to it, and the point's own row is lower in the run
  /// (`RollingHold.live`). Found once for a frame and graph, however many look at it (`Snapshot.found`).
  public func traceRuns(on screen: Snapshot, whiteHidesLive: Bool = false) -> [(top: Int, bottom: Int)?] {
    screen.found.runs(self, whiteHidesLive: whiteHidesLive) { runs(on: screen, whiteHidesLive: whiteHidesLive) }
  }

  private func runs(on screen: Snapshot, whiteHidesLive: Bool) -> [(top: Int, bottom: Int)?] {
    let textBottom = min(gridRows.count > 2 ? gridRows[2] : top, bottom)
    var runs = columnRuns(on: screen, whiteHidesLive: whiteHidesLive, textBottom: textBottom)
    // The trace is a line from point to point, so a column's run reaches its neighbours' runs. One in the readouts'
    // rows that stands more than a division clear of both neighbours' is the readouts' text over a column the trace
    // wasn't drawn in (MEASURE's yellow readouts on a tinySA Ultra+ ZS406, v1.4-345, held as "902.46 MHz 2 dBm" for
    // one frame of a sweep: 1.8.0, modes findings M-27).
    let division = gridRows.count > 1 ? gridRows[1] - gridRows[0] : 24
    let read = runs
    for c in read.indices.dropFirst().dropLast() {
      guard let run = read[c], run.bottom <= textBottom, let before = read[c - 1], let after = read[c + 1] else { continue }
      if before.top - run.bottom > division, after.top - run.bottom > division { runs[c] = nil }
    }
    return runs
  }

  private func columnRuns(on screen: Snapshot, whiteHidesLive: Bool, textBottom: Int) -> [(top: Int, bottom: Int)?] {
    var plates = [Bool](repeating: false, count: screen.pixels.count)
    let symbol = MarkerSymbol.on(screen)
    let corners =
      whiteHidesLive ? markerSymbols(on: screen, colour: AnalyzerMarkers.isMarkerColour) : markerSymbols(on: screen)
    for corner in corners {
      for (row, columns) in symbol.rows.enumerated() {
        for column in columns { plates[(corner.y + row) * screen.width + corner.x + column] = true }
      }
    }
    let joined = joinedTops(on: screen, plates: plates, textBottom: textBottom)
    // Where each column's live trace is if the white at the top of its run is the holds' alone (`liveOnly`).
    var under = [(top: Int, bottom: Int)?](repeating: nil, count: right - left)
    let runs = (left..<right).map { x -> (top: Int, bottom: Int)? in
      func isTrace(_ y: Int) -> Bool {
        let i = y * screen.width + x
        return Self.isTrace(screen.pixels[i]) && !plates[i]
      }
      if whiteHidesLive {
        func isWhite(_ y: Int) -> Bool {
          let i = y * screen.width + x
          return Self.isWhite(screen.pixels[i]) && !plates[i]
        }
        // The trace's last row is the one above the graph's bottom line. With the waterfall on, that line is the
        // waterfall's newest, in its own colours: yellow where a strong burst's side is, some 45 dB under 0 dBm. Taken for
        // the live trace, it hid the burst's white in that column, and a marker went on what was left beside it
        // (a tinySA Ultra+ ZS406, v1.4-345).
        let last = bottom - 1
        var y = top
        var highestWhite: (top: Int, bottom: Int)?
        var lowestWhite: (top: Int, bottom: Int)?
        while y <= last {
          guard isTrace(y) || isWhite(y) else {
            y += 1
            continue
          }
          let start = y
          var yellow: Int?
          while y <= last, isTrace(y) || isWhite(y) {
            if yellow == nil, isTrace(y) { yellow = y }
            y += 1
          }
          guard let yellow else {
            if highestWhite == nil { highestWhite = (start, y - 1) }
            lowestWhite = (start, y - 1)
            continue
          }
          // Readouts' text with the live trace under the holds below it, all white there: text all the same.
          if y <= textBottom, y < bottom, (y..<bottom).contains(where: { isTrace($0) || isWhite($0) }) { continue }
          if yellow > start { under[x - left] = (yellow, y - 1) }
          return (start, y - 1)
        }
        // A marker's symbol right under the white hides where the line goes on.
        if let high = highestWhite, let low = lowestWhite, !plates[(high.bottom + 1) * screen.width + x] {
          under[x - left] = low.top > high.top ? low : (high.bottom, high.bottom)
        }
        return highestWhite
      }
      func isAnyTrace(_ y: Int) -> Bool {
        let pixel = screen.pixels[y * screen.width + x]
        return AnalyzerMarkers.isMarkerColour(pixel) || Self.isWhite(pixel)
      }
      var y = top
      while y <= bottom {
        guard isTrace(y) else {
          y += 1
          continue
        }
        let start = y
        while y <= bottom, isTrace(y) { y += 1 }
        // Readouts' text in the top two divisions, with a trace below it: the live trace's yellow, or where other
        // traces are drawn over it there, their colours or white. Only yellow below counted, and on a tinySA Ultra+
        // ZS406 (v1.4-345) MEASURE's and a marker's readouts were held as signals at the graph's top in columns where
        // the other traces covered the live one ("906 MHz 10 dBm"), and raised the reference level to +40 dBm (1.8.0,
        // modes findings M-27, M-28). A run joined to the live trace's line below the text (`joinedTops`) is the
        // trace: a strong signal's flat top, with Max Decay just under it, was taken for text, and the held line
        // dropped to the floor there, two tips for one signal.
        if y <= textBottom, !joined.contains(Run(x: x, top: start)),
          (y...bottom).contains(where: { isTrace($0) || isAnyTrace($0) })
        {
          continue
        }
        return (start, y - 1)
      }
      return nil
    }
    guard whiteHidesLive else { return runs }
    // White from a third of a division up: less is no other level (`RollingHold.tolerance`), and it's in all the noise.
    let least = gridRows.count > 1 ? (gridRows[1] - gridRows[0]) / 3 : 8
    for c in runs.indices {
      if let run = runs[c], let low = under[c], low.top - run.top < least { under[c] = nil }
    }
    return Self.liveOnly(runs, under: under) { c, y in
      let i = y * screen.width + left + c
      let pixel = screen.pixels[i]
      // The readouts in the graph's top divisions are in the holds' colours too.
      return !plates[i] && (Self.isWhite(pixel) || (y > textBottom && AnalyzerMarkers.isMarkerColour(pixel)))
    }
  }

  /// `runs` without the white that's the holds' alone, which begin where `under` says instead. After a burst Traces 2
  /// and 3 lie on each other down its steep sides, white, and where such a side comes down to the noise the live yellow
  /// touches it, or is under it: read as one run, the live trace was up there again. A burst's side counted as seen
  /// again long after it, so it outlived its top and had a marker of its own (a tinySA Ultra+ ZS406, v1.4-345).
  ///
  /// The live trace is one line. So where it does go up, the live run of a column beside it goes up with it, or it's a
  /// top, and the line down from it goes on in the next column about as far again. The white is the holds' where both
  /// runs beside it are lower, and either neither of them comes to it, or they end near its foot and a hold's line goes
  /// on up from its top (`isHold`).
  static func liveOnly(
    _ runs: [(top: Int, bottom: Int)?], under: [(top: Int, bottom: Int)?], isHold: (_ column: Int, _ row: Int) -> Bool
  ) -> [(top: Int, bottom: Int)?] {
    var runs = runs
    var open = runs.indices.filter { under[$0] != nil }
    var changed = true
    while changed {
      changed = false
      for c in open {
        guard let run = runs[c], let low = under[c] else { continue }
        let columns = [c - 1, c + 1].filter { runs.indices.contains($0) }
        let beside = columns.compactMap { runs[$0] }
        guard beside.count == columns.count, let highest = beside.map(\.top).min(), highest > run.top + 1,
          let lowest = beside.map(\.bottom).max()
        else { continue }
        let apart = highest > run.bottom + 1
        let ends = (lowest - run.bottom) * 2 < run.bottom - run.top
        guard
          apart || ends
            && ((run.top > 0 && isHold(c, run.top - 1))
              || columns.contains { n in (max(run.top - 1, 0)...run.top).contains { isHold(n, $0) } })
        else { continue }
        runs[c] = low
        open.removeAll { $0 == c }
        changed = true
      }
    }
    return runs
  }

  /// A run of yellow in a column, by its top row.
  struct Run: Hashable {
    var x: Int
    var top: Int
  }

  /// The runs of the live trace's yellow that end in the top two divisions yet are joined to the trace's line below
  /// them: through runs in the next columns that touch (8-connected), to one that reaches below the text's rows. The
  /// firmware draws the trace as a line from point to point, so a signal's top joins its sides; readouts' text floats
  /// over the trace, apart from it.
  private func joinedTops(on screen: Snapshot, plates: [Bool], textBottom: Int) -> Set<Run> {
    let columns = Array(left..<right)
    // Each column's runs of yellow, top to bottom.
    let runs: [[(top: Int, bottom: Int)]] = columns.map { x in
      var found: [(top: Int, bottom: Int)] = []
      var y = top
      while y <= bottom {
        let i = y * screen.width + x
        guard Self.isTrace(screen.pixels[i]), !plates[i] else {
          y += 1
          continue
        }
        let start = y
        while y <= bottom, Self.isTrace(screen.pixels[y * screen.width + x]), !plates[y * screen.width + x] { y += 1 }
        found.append((start, y - 1))
      }
      return found
    }
    // Reached: the runs below the text's rows, then those touching a reached one in the next column, until none more.
    var reached = runs.map { $0.map { $0.bottom > textBottom } }
    var changed = true
    while changed {
      changed = false
      for pass in [Array(columns.indices), Array(columns.indices.reversed())] {
        for c in pass {
          for (k, run) in runs[c].enumerated() where !reached[c][k] {
            let touches = [c - 1, c + 1].contains { n in
              n >= 0 && n < runs.count
                && runs[n].indices.contains { m in
                  reached[n][m] && runs[n][m].top <= run.bottom + 1 && run.top <= runs[n][m].bottom + 1
                }
            }
            if touches {
              reached[c][k] = true
              changed = true
            }
          }
        }
      }
    }
    var joined = Set<Run>()
    for c in runs.indices {
      for (k, run) in runs[c].enumerated() where reached[c][k] && run.bottom <= textBottom {
        joined.insert(Run(x: columns[c], top: run.top))
      }
    }
    return joined
  }

  /// A marker's symbol as the analyzer draws it, over the traces (the firmware's `marker_bitmap`): a plate in the
  /// colour of the trace the marker is on, pointing down at the marker's point just under its tip, with the marker's
  /// number on it in black. On a tinySA Ultra's screen (480 × 320) the plate is 9 pixels wide and 13 high, with a black
  /// border on its top and sides; on a tinySA's (320 × 240), 7 wide and 10 high, without one.
  struct MarkerSymbol: Sendable {
    /// The plate's columns in each of its rows, from its top left.
    var rows: [ClosedRange<Int>]
    /// The rows and columns the number may take: the rest of the plate is the trace's colour whatever the number. The
    /// rows below them are the plate's tip.
    var numberRows: ClosedRange<Int>
    var numberColumns: ClosedRange<Int>
    var bordered: Bool

    static let ultra = MarkerSymbol(
      rows: Array(repeating: 0...8, count: 9) + [1...7, 2...6, 3...5, 4...4], numberRows: 1...9, numberColumns: 1...7,
      bordered: true)
    static let tinySA = MarkerSymbol(
      rows: Array(repeating: 0...6, count: 7) + [1...5, 2...4, 3...3], numberRows: 1...7, numberColumns: 1...5,
      bordered: false)

    /// The symbol on a screen of the analyzer's.
    static func on(_ screen: Snapshot) -> MarkerSymbol { screen.width >= 480 ? ultra : tinySA }
  }

  /// The top left corners of the plates of markers' symbols in trace 1's yellow, or in another colour. A plate is
  /// told by its shape, which a trace never draws: its top and its tip whole (a trace, a line from point to point,
  /// never runs down from one row in three columns side by side), its number's black in its middle, and its sides
  /// and black border (on a tinySA Ultra) all but a few pixels, as another marker's symbol or a readout may cover some.
  func markerSymbols(on screen: Snapshot, colour isColour: (UInt32) -> Bool = Graph.isTrace) -> [(x: Int, y: Int)] {
    let symbol = MarkerSymbol.on(screen)
    let width = symbol.rows[0].count
    func pixel(_ x: Int, _ y: Int) -> UInt32? {
      x >= 0 && x < screen.width && y >= 0 && y < screen.height ? screen.pixels[y * screen.width + x] : nil
    }
    func isPlate(_ x: Int, _ y: Int) -> Bool {
      var off = 0
      var number = 0
      for (row, columns) in symbol.rows.enumerated() {
        for column in columns {
          guard let pixel = pixel(x + column, y + row) else { return false }
          if symbol.numberRows.contains(row), symbol.numberColumns.contains(column) {
            if isColour(pixel) { continue }
            guard Self.isBlack(pixel) else { return false }
            number += 1
          } else if !isColour(pixel) {
            guard row <= symbol.numberRows.upperBound else { return false }  // the tip
            off += 1
          }
        }
        if symbol.bordered {
          let sides = [columns.lowerBound - 1, columns.upperBound + 1]
          off += sides.filter { pixel(x + $0, y + row).map(isColour) == true }.count
        }
      }
      if symbol.bordered {
        off += (-1...width).filter { pixel(x + $0, y - 1).map(isColour) == true }.count
      }
      return number >= 4 && off <= 4
    }
    var corners: [(x: Int, y: Int)] = []
    for y in top...max(top, bottom - symbol.rows.count + 1) {
      var x = left
      while x + width <= right {
        // The plate's top: the colour all across.
        guard (x..<(x + width)).allSatisfy({ isColour(screen.pixels[y * screen.width + $0]) }), isPlate(x, y) else {
          x += 1
          continue
        }
        corners.append((x, y))
        x += width
      }
    }
    return corners
  }

  /// The screen's black, the analyzer's background.
  static func isBlack(_ pixel: UInt32) -> Bool {
    let (r, g, b) = Snapshot.rgb(pixel)
    return r < 0x40 && g < 0x40 && b < 0x40
  }

  /// The spacing of the vertical grid lines in pixels (the middle of the gaps between them; the left edge's line is
  /// left out, the grid lines being at round frequencies), or nil with fewer than three of them.
  func verticalSpacing(on screen: Snapshot) -> Double? {
    let rows = Array(stride(from: top + 1, to: bottom, by: 1))
    var lines: [Int] = []
    for x in (left + 2)..<max(left + 2, right - 36) {
      let grey = rows.filter { Graph.isGrid(screen.pixels[$0 * screen.width + x]) }.count
      if grey * 4 > rows.count, lines.last.map({ x - $0 > 2 }) ?? true { lines.append(x) }
    }
    guard lines.count >= 3 else { return nil }
    let gaps = zip(lines.dropFirst(), lines).map { Double($0 - $1) }.sorted()
    return gaps[gaps.count / 2]
  }

  /// A fingerprint of the labels, which changes when the span or the levels do: the span's text under the graph (its
  /// own rows only: the strongest dots of a waterfall just above are white too, and change every sweep) and the two
  /// top levels at the right edge (light grey; traces seldom reach that high, and a trace across a label hides some of
  /// its pixels), with the grid's rows.
  public func labelPrint(on screen: Snapshot) -> Int {
    // FNV-1a, the same in every process and run (Swift's Hasher isn't): a key for labels read before, on disk too
    // (`LabelCache`).
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    func combine(_ value: Int) {
      var v = UInt64(bitPattern: Int64(value))
      for _ in 0..<8 {
        hash ^= v & 0xFF
        hash = hash &* 0x100_0000_01b3
        v >>= 8
      }
    }
    let regions = labelRegions(screen)
    let span = regions[1]
    let levels = regions[0]
    let twoLevels = min(levels.maxY, (gridRows.count > 1 ? gridRows[1] : 24) + 10)
    for (rows, region) in [(max(span.minY, screen.height - 9)..<span.maxY, span), (levels.minY..<twoLevels, levels)] {
      for y in rows {
        for x in region.minX..<region.maxX where Self.isLabel(screen.pixels[y * screen.width + x]) {
          combine(x &* 31 &+ y)
        }
      }
    }
    gridRows.forEach(combine)
    return Int(bitPattern: UInt(hash))
  }

  /// A fingerprint of what still says the span and the levels while the tinySA's menu covers the screen's right
  /// side (`upTo`: the menu's left edge): the span's text under the graph left of the menu, and the panel's top
  /// left, where the reference level, the unit and the decibels a division are written (the first three lines,
  /// whatever their colour: green set by hand, white on AUTO). The levels at the graph's right edge, which
  /// `labelPrint` goes by, are under the menu. The same before the menu opens and while it's open means the labels
  /// haven't changed. Nil where nothing is written there (a picture with no panel), which says nothing.
  public func sidePrint(on screen: Snapshot, upTo edge: Int) -> Int? {
    var read = 0
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    func combine(_ value: Int) {
      var v = UInt64(bitPattern: Int64(value))
      for _ in 0..<8 {
        hash ^= v & 0xFF
        hash = hash &* 0x100_0000_01b3
        v >>= 8
      }
    }
    let span = labelRegions(screen)[1]
    for y in max(span.minY, screen.height - 9)..<span.maxY {
      for x in span.minX..<min(span.maxX, edge) where Self.isLabel(screen.pixels[y * screen.width + x]) {
        combine(x &* 31 &+ y)
        read += 1
      }
    }
    for y in 0..<min(46, screen.height) {
      for x in 0..<max(0, min(left - 2, screen.width)) {
        let (r, g, b) = screen.rgb(x: x, y: y)
        if r > 150 || g > 150 || b > 150 {
          combine(-(x &* 31 &+ y) - 1)
          read += 1
        }
      }
    }
    return read > 0 ? Int(bitPattern: UInt(hash)) : nil
  }

  /// A label's pixel: white (the span) or light grey (the levels), not the darker grid or a trace's colour.
  static func isLabel(_ pixel: UInt32) -> Bool {
    let (r, g, b) = (pixel & 0xFF, pixel >> 8 & 0xFF, pixel >> 16 & 0xFF)
    return r >= 160 && max(r, g, b) - min(r, g, b) <= 8
  }

  /// The levels at the right edge, and the span under the graph.
  func labelRegions(_ screen: Snapshot) -> [(minX: Int, minY: Int, maxX: Int, maxY: Int)] {
    let levelsWidth = max(30, (right - left) / 11)
    let regions = [
      (max(left, right - levelsWidth), max(0, top - 2), right, min(screen.height, bottom + 2)),
      (left, min(screen.height, max(bottom, screen.height - 20)), right, screen.height),
    ]
    return regions.map { ($0.0, $0.1, max($0.0, min($0.2, screen.width)), max($0.1, $0.3)) }
  }
}

/// What the graph's grid lines and edges stand for, read from its labels.
public struct GraphScale: Equatable, Sendable {
  /// dBm at a row: `level0 + perRow * row`.
  public var level0: Double
  public var perRow: Double
  /// Hertz at the graph's left and right edges.
  public var start: Int64
  public var stop: Int64

  public init(level0: Double, perRow: Double, start: Int64, stop: Int64) {
    self.level0 = level0
    self.perRow = perRow
    self.start = start
    self.stop = stop
  }

  public func level(atRow row: Double) -> Double { level0 + perRow * row }

  /// The frequency of a column of the graph, as the firmware spreads the sweep's points over it: point `i` of `n` at
  /// column `(i × width + (n − 1) / 2) / (n − 1)` (plot.c `trace_into_index_x_array`, `width` the graph's columns, 450
  /// on a tinySA Ultra), so the span reaches one column past the right edge, the last point drawn off the screen. Column
  /// `c` shows the span's `c / width`, whatever the points.
  public func frequency(column: Int, of graph: Graph) -> Int64 {
    let span = Double(stop - start)
    let index = Double(column - graph.left)
    return start + Int64((span * index / Self.columns(graph)).rounded())
  }

  /// The columns the firmware spreads the span over: the graph's width (`frequency(column:of:)`).
  static func columns(_ graph: Graph) -> Double { Double(max(graph.right - graph.left, 1)) }

  /// Reads the labels of a graph on a screen: nil when they can't be read with confidence. They're read twice, at two
  /// sizes, and both reads must agree; the span must also agree with the grid (the label between START and STOP is
  /// the spacing of the vertical grid lines, whose pixels give the span by themselves). A misread digit ("438" for
  /// "433") would otherwise put every readout off.
  public static func read(_ graph: Graph, on screen: Snapshot) -> GraphScale? {
    guard let image = screen.image() else { return nil }
    let regions = graph.labelRegions(screen)
    var levels: [LabelReader.Line] = []
    var spans: [(start: Int64, stop: Int64)] = []
    var divisions: [Int64] = []
    for zoom in [4, 8] {
      levels += LabelReader.lines(in: image, region: regions[0], zoom: zoom)
      let span = LabelReader.lines(in: image, region: regions[1], zoom: zoom).map(\.text).joined(separator: " ")
      if let read = parseSpan(span) { spans.append(read) }
      if let division = parseDivision(span) { divisions.append(division) }
    }
    return combined(
      levels: levels, spans: spans, divisions: divisions, graph: graph, spacing: graph.verticalSpacing(on: screen))
  }

  /// The scale from both sizes' reads together. The level labels of both are fitted as one, so a label one size
  /// misread is read by the other: the fit's vote leaves a misreading out. The span read at both sizes must agree, and
  /// read at one only, it must agree with the grid. At 5 GHz on macOS 27 most frames had a size that read too few
  /// labels ("-1ö", "-зö", "2Q") or lost a unit's last letter ("5.850000GH"), and with both sizes required to read
  /// everything, and the first size's division to fit the grid, the labels went unread for minutes (1.8.0).
  static func combined(
    levels: [LabelReader.Line], spans: [(start: Int64, stop: Int64)], divisions: [Int64], graph: Graph,
    spacing: Double?
  ) -> GraphScale? {
    guard let (level0, perRow) = fitLevels(levels, graph: graph), let span = spans.first,
      spans.allSatisfy({ $0 == span })
    else { return nil }
    let scale = GraphScale(level0: level0, perRow: perRow, start: span.start, stop: span.stop)
    // The span agrees with the grid by a division read at either size: one size loses the division's point now and
    // then ("10МHz/" for "1.0MHz/" at 868 MHz). With no division or grid to check it by, a span read at both sizes.
    guard !divisions.isEmpty, let spacing else { return spans.count > 1 ? scale : nil }
    let width = graph.right - graph.left
    return divisions.contains { fitsGrid(scale, division: $0, spacing: spacing, width: width) } ? scale : nil
  }

  /// Whether a span agrees, within 3 %, with the one the grid gives: its width over the lines' spacing, times the
  /// spacing's frequency.
  static func fitsGrid(_ scale: GraphScale, division: Int64, spacing: Double, width: Int) -> Bool {
    let fromGrid = Double(width) * Double(division) / spacing
    let read = Double(scale.stop - scale.start)
    return abs(fromGrid - read) <= 0.03 * read
  }

  /// The same, to rounding.
  func agrees(with other: GraphScale) -> Bool {
    start == other.start && stop == other.stop && abs(level0 - other.level0) < 1e-6 && abs(perRow - other.perRow) < 1e-9
  }

  /// The grid's spacing from the label between START and STOP ("2.0MHz/"): the middle of the three values. Never 0:
  /// that's a misreading ("2„0MHz/" has the reading find "0MHz").
  static func parseDivision(_ text: String) -> Int64? {
    let values = spanValues(text)
    return values.count == 3 && values[1] > 0 ? values[1] : nil
  }


  /// A level label's value. A label is only ever a number, with or without its minus, so one mark before the digits
  /// that isn't one stands for the minus: a trace across the thin minus has it read as "H", "F", "P" or ":" ("H20" for
  /// "−20"; the reading on macOS 15 does), and an O among the digits is a zero.
  static func levelValue(_ label: String) -> Double? {
    var text = String(
      LabelReader.plain(label).replacingOccurrences(of: " ", with: "").map { levelLookAlikes[$0] ?? $0 })
    while let last = text.last, "'`\"".contains(last) { text.removeLast() }  // a grid dot beside the label
    if let value = Double(text), value.isFinite { return value }
    guard let first = text.first, !first.isNumber, first != ".", text.dropFirst().first?.isNumber == true,
      let rest = Double(text.dropFirst()), rest.isFinite, rest >= 0
    else { return nil }
    return -rest
  }

  /// The values a level label may stand for: its value as read, or, read upside down, the right way up (`upright`);
  /// and a value without its minus may be its negative too, as the reading loses the screen's thin minus now and then
  /// ("30" for "−30"), never a digit that way.
  static func levelValues(_ label: String) -> [Double] {
    let values = levelValue(label).map { [$0] } ?? upright(label)?.compactMap(levelValue) ?? []
    return values.flatMap { $0 > 0 ? [$0, -$0] : [$0] }
  }

  /// What the reading gives for a level label's digits, macOS 27's among them (at 5 GHz: "-зö" for "-30", "-Чö" for
  /// "-40", "-žö" for "-20", "2Q" for "20"): a label is only a number, so a mark that looks like a digit is it.
  static let levelLookAlikes: [Character: Character] = [
    "O": "0", "o": "0", "Q": "0", "з": "3", "З": "3", "Ч": "4", "ч": "4", "ц": "4", "z": "2", "Z": "2",
  ]

  /// Marks that stand for a minus: the reading takes the screen's thin minus for any of them.
  static let minusMarks: Set<Character> = ["-", "=", "÷", "~"]

  /// What each mark the reading gives for a label read upside down is the right way up: "09-" is "−60" turned half a
  /// turn, "Oh-" "−40", "OS-" "−50". An 8 may be a turned 3 as well (the reading takes "Ɛ" for "8").
  static let turned: [Character: [Character]] = [
    "0": ["0"], "O": ["0"], "o": ["0"], "1": ["1"], "I": ["1"], "l": ["1"], "i": ["1"], "|": ["1"], "2": ["2"],
    "Z": ["2"], "z": ["2"], "E": ["3"], "8": ["8", "3"], "h": ["4"], "5": ["5"], "S": ["5"], "s": ["5"], "9": ["6"],
    "6": ["9"], "L": ["7"], ".": ["."], "'": ["."], "`": ["."], "-": ["-"], "=": ["-"], "÷": ["-"], "~": ["-"],
  ]

  /// A level label read upside down, the right way up, or nil when it wasn't. The reading on macOS 27 turns some of
  /// the labels half a turn: a label is only digits and its minus, which read as something either way up. A label
  /// never ends with its minus, so one that does was read upside down. Several readings when an 8 may be a 3; none
  /// when a mark has no meaning turned.
  static func upright(_ label: String) -> [String]? {
    let marks = Array(LabelReader.plain(label).replacingOccurrences(of: " ", with: ""))
    guard let first = marks.first, let last = marks.last, minusMarks.contains(last), !minusMarks.contains(first) else {
      return nil
    }
    var readings = [""]
    for mark in marks.reversed() {
      guard let upright = turned[mark] else { return [] }
      readings = readings.flatMap { reading in upright.map { reading + String($0) } }
    }
    return readings
  }

  /// The level labels (numbers at grid lines, the top of each at its line) fitted to a straight line: the levels
  /// that agree on one step per grid line, at least three of them. A misread label disagrees and is left out.
  static func fitLevels(_ labels: [LabelReader.Line], graph: Graph) -> (Double, Double)? {
    var points: [(row: Int, values: [Double])] = []
    for label in labels {
      let values = levelValues(label.text)
      guard !values.isEmpty,
        let row = graph.gridRows.min(by: { abs($0 - label.top) < abs($1 - label.top) }),
        abs(row - label.top) <= 4
      else { continue }
      points.append((row, values))
    }
    guard points.count >= 3 else { return nil }
    let step = Double(graph.gridRows.count > 1 ? graph.gridRows[1] - graph.gridRows[0] : 1)
    // Each pair proposes a line, with each value either label may stand for; the line most labels agree with wins. A
    // label agrees when one of its values is the line's level at its row.
    var best: (level0: Double, perRow: Double, agreeing: Int)?
    for i in points.indices {
      for j in points.indices where j > i && points[j].row != points[i].row {
        for a in points[i].values {
          for b in points[j].values {
            let perRow = (b - a) / Double(points[j].row - points[i].row)
            let perDivision = perRow * step
            let fine = [0.1, 0.2, 0.5].contains { abs(abs(perDivision) - $0) < 0.001 }
            guard perRow < 0, abs(perDivision - perDivision.rounded()) < 0.01 || fine else { continue }
            let level0 = a - perRow * Double(points[i].row)
            let close = 0.001 + abs(perRow) * 0.01
            let agreeing = points.filter { point in
              let level = level0 + perRow * Double(point.row)
              return point.values.contains { abs(level - $0) < close }
            }
            .count
            if agreeing > (best?.agreeing ?? 0) { best = (level0, perRow, agreeing) }
          }
        }
      }
    }
    guard let best, best.agreeing >= 3, best.agreeing * 3 >= points.count * 2 else { return nil }
    return (best.level0, best.perRow)
  }

  /// The values with a unit under the graph, in order ("START 902.000000MHz 2.0MHz/ STOP 928.000000MHz" has three), as
  /// read: look-alike letters taken for what they look like, an "O" in a number for a zero.
  static func spanValues(_ text: String) -> [Int64] {
    var upper = Array(LabelReader.plain(text).uppercased())
    for i in upper.indices where upper[i] == "O" || upper[i] == "Q" {
      let before = i > 0 && (upper[i - 1].isNumber || upper[i - 1] == ".")
      let after = i + 1 < upper.count && (upper[i + 1].isNumber || upper[i + 1] == ".")
      if before || after { upper[i] = "0" }
    }
    // An O standing alone before a unit is a zero too ("START O Hz" for a span from 0 Hz).
    let line = String(upper).replacingOccurrences(
      of: "(?<![A-Z0-9.])[OQ](?=\\s*[GMK]?\\s*[HA])", with: "0", options: .regularExpression)
    // A unit by its first letters: the reading loses or changes the last ("GH", "GH2", "MA2", "MH27" for "MHz/"). A
    // number whole, not the end of a misread one ("902-000000MH2").
    let pattern = try! NSRegularExpression(pattern: "(?<![0-9.\\-])([0-9]+(?:\\.[0-9]+)?)\\s*(?:([GMK])\\s*[HA]|(HZ))")
    return pattern.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { match in
      guard let numberRange = Range(match.range(at: 1), in: line), let value = Double(line[numberRange]) else {
        return nil
      }
      let unit = Range(match.range(at: 2), in: line).map { line[$0] } ?? "H"
      let factor: Double = unit == "G" ? 1e9 : unit == "M" ? 1e6 : unit == "K" ? 1e3 : 1
      let hertz = (value * factor).rounded()
      return hertz < 1e11 ? Int64(exactly: hertz) : nil  // a misread number isn't a tinySA's span
    }
  }

  /// The span under the graph: its first and last values, START and STOP, or CENTER and SPAN. By their places, not
  /// their words, which recognition sometimes misspells ("STHRT", "$ToP").
  static func parseSpan(_ text: String) -> (Int64, Int64)? {
    let values = spanValues(text)
    guard values.count >= 2, let first = values.first, let last = values.last else { return nil }
    // CENTER and SPAN by their shapes, as the reading changes their letters: a tinySA Ultra+ ZS406 (v1.4-345) in
    // CHANNEL POWER on 0–15 MHz read "CEHTER 7.500000MHz 2.0MHz/ SPAH 15.000000MHz" at one size, taken for a span
    // from 7.5 to 15 MHz, so the sizes disagreed and the labels went unread (1.8.0, modes frame E8). START and STOP
    // have neither shape.
    let upper = LabelReader.plain(text).uppercased()
    if upper.range(of: "C[E3]?[NHM]T|SP[A4]", options: .regularExpression) != nil {
      guard last > 0, first >= last / 2 else { return nil }
      return (first - last / 2, first + last / 2)
    }
    return first < last ? (first, last) : nil
  }

}

/// Text on the analyzer's screen, read with the Mac's text recognition (Vision). Recognition is made for dark text on a
/// light page, and the screen's is a small bitmap font in white on black: enlarged smoothly and turned dark on light,
/// with a margin, it reads right on macOS 13 to 15 as well as later (enlarged with square pixels, white on black,
/// macOS 15 read "MHz" as "642" or "6H2", and one smoothing-free try read "433" as "438"). The reading on macOS 27
/// gets more wrong, in ways the readers of the labels take back: an O with a diacritic ("-5Ö"), a comma for a point
/// ("2„0MHz/"), and level labels read upside down ("09-" for "−60").
/// The Mac's text recognition, which reads the screen's labels.
public enum TextRecognition {
  /// Made ready now, on a thread of its own, so the first labels read later aren't the slow first (tens of seconds
  /// for a new copy of the app, the first time). Once a process.
  public static func warmUp() { LabelReader.warmUp() }
}

enum LabelReader {
  static func warmUp() {
    let first = warmed.locked { () -> Bool in
      defer { warmed.value = true }
      return !warmed.value
    }
    guard first else { return }
    Thread {
      let width = 64
      let height = 32
      var grey = [UInt8](repeating: 255, count: width * height)
      for y in 10..<22 { for x in 20..<24 { grey[y * width + x] = 0 } }  // a stroke: something to look at
      guard let provider = CGDataProvider(data: Data(grey) as CFData),
        let image = CGImage(
          width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider,
          decode: nil, shouldInterpolate: false, intent: .defaultIntent)
      else { return }
      let request = VNRecognizeTextRequest()
      request.recognitionLevel = .accurate
      request.usesLanguageCorrection = false
      try? VNImageRequestHandler(cgImage: image).perform([request])
    }.start()
  }
  private static let warmed = LockedValue(false)

  /// Letters that look alike, as the screen's font has them: Cyrillic capitals for Latin ones, "$" for "S", "−" for
  /// "-", a comma for a point (the screen has no commas).
  static let lookAlikes: [Character: Character] = [
    "А": "A", "В": "B", "С": "C", "Е": "E", "Н": "H", "К": "K", "М": "M", "О": "O", "Р": "P", "Т": "T", "Х": "X",
    "а": "a", "с": "c", "е": "e", "о": "o", "р": "p", "х": "x", "$": "S", "−": "-", "–": "-", ",": ".", "„": ".",
  ]

  /// The text without diacritics (the screen's font has none: "Ö" is an O), its look-alikes as what they look like.
  static func plain(_ text: String) -> String {
    String(text.folding(options: .diacriticInsensitive, locale: nil).map { lookAlikes[$0] ?? $0 })
  }

  struct Line {
    var text: String
    /// The row of the line's top on the screen.
    var top: Int
  }

  static func lines(in image: CGImage, region: (minX: Int, minY: Int, maxX: Int, maxY: Int), zoom: Int = 8) -> [Line] {
    let width = region.maxX - region.minX
    let height = region.maxY - region.minY
    let margin = 8 * zoom
    let outWidth = width * zoom + 2 * margin
    let outHeight = height * zoom + 2 * margin
    guard width > 0, height > 0,
      let crop = image.cropping(to: CGRect(x: region.minX, y: region.minY, width: width, height: height))
    else { return [] }
    var grey = [UInt8](repeating: 0, count: outWidth * outHeight)
    let drawn = grey.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: outWidth, height: outHeight, bitsPerComponent: 8, bytesPerRow: outWidth,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      context.interpolationQuality = .high
      context.draw(crop, in: CGRect(x: margin, y: margin, width: width * zoom, height: height * zoom))
      return true
    }
    guard drawn else { return [] }
    for i in grey.indices { grey[i] = 255 - grey[i] }  // dark on light, the margin white
    guard let provider = CGDataProvider(data: Data(grey) as CFData),
      let enlarged = CGImage(
        width: outWidth, height: outHeight, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: outWidth,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider, decode: nil,
        shouldInterpolate: false, intent: .defaultIntent)
    else { return [] }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.customWords = ["START", "STOP", "CENTER", "SPAN", "MHz", "GHz", "kHz", "dBm"]
    guard (try? VNImageRequestHandler(cgImage: enlarged).perform([request])) != nil else { return [] }
    return (request.results ?? []).compactMap { observation in
      guard let text = observation.topCandidates(1).first?.string else { return nil }
      // The box's top in the enlarged picture, less the margin, back in the screen's rows.
      let topInPicture = (1 - observation.boundingBox.maxY) * Double(outHeight) - Double(margin)
      let top = region.minY + Int((topInPicture / Double(zoom)).rounded())
      return Line(text: text, top: top)
    }
  }
}
