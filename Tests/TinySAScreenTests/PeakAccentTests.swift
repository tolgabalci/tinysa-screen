import AppKit
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The peaks' marks in the Mac's accent colour: a ring around the peak of every highlighted row of the side list and
/// of the row under the pointer, and the labels' edges and arrows unless another colour was chosen, with an edge of
/// two points. No window is shown: the overlay's layer is drawn into a layer of its own.
@MainActor
final class PeakAccentTests: XCTestCase {
  private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

  /// A hold with peaks at these columns, numbered from 1.
  /// Peaks at `columns`, each `apart` seconds after the one before.
  private func state(columns: [Int] = [120, 220, 320, 420], apart: Double = 1) -> PeakHold.State {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 290, gridRows: Array(stride(from: 0, through: 290, by: 29)))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    var rows = [Int?](repeating: 250, count: 450)
    var peaks: [PeakHold.Peak] = []
    for (i, column) in columns.enumerated() {
      for d in -6...6 { rows[column - 30 + d] = 150 + abs(d) * 8 }
      var peak = PeakHold.Peak(column: column, row: 150, time: start.addingTimeInterval(Double(i) * apart))
      peak.number = i + 1
      peak.frequency = scale.frequency(column: column, of: graph)
      peak.level = scale.level(atRow: 150)
      peaks.append(peak)
    }
    var state = PeakHold.State(
      graph: graph, rows: rows, times: Array(repeating: start, count: 450), scale: scale, peaks: peaks, since: start,
      window: 60)
    state.peaks = peaks
    return state
  }

  private func layers(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(layers) }

  private func rgb(_ color: CGColor?) -> [Int] {
    guard let color, let srgb = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
      let parts = srgb.components, parts.count >= 3
    else { return [] }
    return parts.prefix(3).map { Int(($0 * 255).rounded()) }
  }

  private func drawn(_ overlay: PeakOverlay, _ state: PeakHold.State) -> [CALayer] {
    let parent = CALayer()
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
    parent.addSublayer(overlay.layer)
    overlay.show(state, in: parent.bounds, scale: 2, contentsScale: 2)
    return layers(overlay.layer)
  }

  /// The rings: stroked circles with no fill.
  private func rings(_ layers: [CALayer]) -> [CAShapeLayer] {
    layers.compactMap { $0 as? CAShapeLayer }.filter {
      $0.fillColor == nil && $0.strokeColor != nil && ($0.path?.boundingBox.width ?? 0) == 28
    }
  }

  // MARK: Rings

  /// A ring for every row that names a peak the picture has, in the Mac's accent colour whatever the labels' colour,
  /// and none for a row whose peak isn't there.
  func testEveryHighlightedRowsPeakIsRingedInTheAccentColour() {
    let overlay = PeakOverlay()
    overlay.labelColor = PeakColor.orange.color
    overlay.highlighted = [.init(number: 1, column: 120), .init(number: 3, column: 320), .init(number: 9, column: 60)]
    let all = drawn(overlay, state())
    let circles = rings(all)
    XCTAssertEqual(circles.count, 2, "peaks 1 and 3: the ninth isn't in the picture")
    XCTAssertEqual(overlay.ringsDrawn, 2)
    let accent = rgb(NSColor.controlAccentColor.cgColor)
    XCTAssertFalse(accent.isEmpty)
    for circle in circles { XCTAssertEqual(rgb(circle.strokeColor), accent, "the Mac's accent, not the labels' orange") }
    XCTAssertNotEqual(accent, rgb(PeakColor.orange.color.cgColor))
    // Around the peaks' tops: column 120 and 320, row 150, at two points a pixel.
    let centres = circles.compactMap { $0.path?.boundingBox }.map { Int($0.midX.rounded()) }.sorted()
    XCTAssertEqual(centres, [241, 641])
  }

  func testNoRowsNoRingsAndARowNamedTwiceIsRingedOnce() {
    let overlay = PeakOverlay()
    XCTAssertEqual(rings(drawn(overlay, state())).count, 0)
    XCTAssertEqual(overlay.ringsDrawn, 0)
    overlay.highlighted = [.init(number: 2, column: 220), .init(number: 2, column: 221), .init(number: 2)]
    XCTAssertEqual(rings(drawn(overlay, state())).count, 1)
    overlay.highlighted = (1...4).map { .init(number: $0) }
    XCTAssertEqual(rings(drawn(overlay, state())).count, 4, "all four")
    overlay.show(nil, in: CGRect(x: 0, y: 0, width: 960, height: 640), scale: 2, contentsScale: 2)
    XCTAssertEqual(overlay.ringsDrawn, 0, "no hold, no rings")
  }

  /// Which rows ask for a ring: the highlighted ones and the one under the pointer, once each. Hovering another row
  /// adds it and keeps the rest; hovering one of the highlighted changes nothing; with no highlight it's the hovered
  /// row alone. A row whose peak is no longer held asks for none, unless a replay shows it; the tinySA's markers'
  /// rows never do.
  func testTheRowsThatAskForARing() {
    var log = PeakLog()
    let state = state()
    _ = log.update(with: state)
    let entries = log.entries
    XCTAssertEqual(entries.count, 4)
    let ids = entries.map(\.id)
    func rings(_ highlighted: [Int], _ hovered: Int?, entries: [PeakLog.Entry]? = nil, markers: Bool = false, replaying: Bool = false) -> [Int] {
      AppDelegate.rings(
        highlighted: highlighted, hovered: hovered, entries: entries ?? log.entries, markers: markers, replaying: replaying
      ).map(\.number)
    }
    let numbers = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.number) })
    XCTAssertEqual(rings([], nil), [])
    XCTAssertEqual(rings([], ids[1]), [numbers[ids[1]]!], "hover only")
    XCTAssertEqual(Set(rings([ids[0], ids[1], ids[2]], nil)), Set(ids.prefix(3).map { numbers[$0]! }))
    XCTAssertEqual(Set(rings([ids[0], ids[1], ids[2]], ids[3])), Set(numbers.values), "another row hovered: added")
    XCTAssertEqual(rings([ids[0], ids[1], ids[2]], ids[1]).count, 3, "hovering inside the highlight changes nothing")
    XCTAssertEqual(rings([ids[0], ids[1]], ids[3], markers: true), [], "the tinySA's markers' rows")
    // A peak that's gone: its row stays in the list, greyed, with no ring, unless a replay shows it.
    var gone = entries
    gone[0].held = false
    XCTAssertEqual(rings([ids[0], ids[1]], nil, entries: gone), [numbers[ids[1]]!])
    XCTAssertEqual(rings([ids[0], ids[1]], nil, entries: gone, replaying: true).count, 2)
    // Each ring by its row's number and where the list has the peak.
    let ring = AppDelegate.rings(highlighted: [ids[2]], hovered: nil, entries: entries, markers: false, replaying: false)
    XCTAssertEqual(ring, [PeakOverlay.Ring(number: entries[2].number, column: entries[2].column)])
    // A row two labels share (a signal's two tips): both its numbers ringed, while it's held.
    var shared = entries
    shared[2].sharedBy = [9]
    XCTAssertEqual(rings([ids[2]], nil, entries: shared), [entries[2].number, 9])
    shared[2].held = false
    XCTAssertEqual(rings([ids[2]], nil, entries: shared, replaying: true), [entries[2].number])
  }

  /// With the peaks in a box (Show peaks as Box) the side list's rows ring their peaks as with labels.
  func testTheRowsPeaksAreRingedWithTheBoxToo() {
    let state = state()
    for readouts in [PeakLook.Readouts.labels, .box] {
      let overlay = PeakOverlay()
      overlay.readouts = readouts
      overlay.highlighted = state.peaks.prefix(3).map { PeakOverlay.Ring(number: $0.number, column: $0.column) }
      XCTAssertEqual(rings(drawn(overlay, state)).count, 3, "\(readouts)")
      XCTAssertEqual(overlay.ringsDrawn, 3, "\(readouts)")
    }
  }

  // MARK: The tinySA's markers' rings

  /// With Peaks › tinySA Markers the list's rows are the tinySA's markers: the highlighted rows' markers and the
  /// hovered row's are the ones ringed, each once, with the sweep point the app placed it at, or the point its
  /// frequency is at where the app didn't place it. A marker no longer on the tinySA has none.
  func testTheMarkersRowsThatAskForARing() {
    var log = PeakLog()
    let readings = [
      PeakLog.MarkerReading(number: 1, frequency: 915_000_000, level: -30, time: start),
      PeakLog.MarkerReading(number: 2, frequency: 905_000_000, level: -41, time: start),
      PeakLog.MarkerReading(number: 3, frequency: 921_500_000, level: -52, time: start),
    ]
    log.update(markers: readings, step: 57_906)
    let ids = log.entries.map(\.id)
    let placed = [DragPickup.Listed(number: 1, index: 224), DragPickup.Listed(number: 2, index: 52)]
    let span = SweepRange(start: 902_000_000, stop: 928_000_000, points: 450)
    func points(_ highlighted: [Int], _ hovered: Int?, entries: [PeakLog.Entry]? = nil) -> [DragPickup.Listed] {
      AppDelegate.markerPoints(
        highlighted: highlighted, hovered: hovered, entries: entries ?? log.entries, placed: placed, span: span)
    }
    XCTAssertEqual(points([], nil), [], "no row wanted: no rings")
    XCTAssertEqual(points([], ids[1]), [placed[1]], "the row under the pointer alone")
    XCTAssertEqual(points([ids[0], ids[1]], nil), placed, "every highlighted row's marker")
    XCTAssertEqual(points([ids[0]], ids[1]), placed, "and the hovered one's as well")
    XCTAssertEqual(points([ids[0], ids[1]], ids[0]), placed, "hovering inside the highlight adds nothing")
    // Marker 3 isn't among those the app placed: its point from its frequency, 19.5 of the span's 26 MHz along.
    XCTAssertEqual(points([ids[2]], nil), [DragPickup.Listed(number: 3, index: 337)])
    XCTAssertEqual(
      AppDelegate.markerPoints(highlighted: [ids[2]], hovered: nil, entries: log.entries, placed: placed, span: nil), [],
      "nor known by a span: no ring")
    // A marker that's off now: its row stays, greyed, with no ring.
    log.update(markers: [readings[1]], step: 57_906)
    XCTAssertEqual(points([ids[0], ids[1]], nil), [placed[1]])
  }

  /// The markers' rings are drawn at the markers' points on the picture, in the theme colour, with or without
  /// peaks of the app's own showing (they wait while the tinySA's markers show).
  func testTheMarkersRingsAreDrawnAtTheirPoints() throws {
    let overlay = PeakOverlay()
    overlay.spots = [MarkerSpots.Spot(number: 1, x: 199, y: 99), MarkerSpots.Spot(number: 4, x: 416, y: 203)]
    let parent = CALayer()
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
    parent.addSublayer(overlay.layer)
    overlay.show(nil, in: parent.bounds, scale: 2, contentsScale: 2)
    let circles = rings(layers(overlay.layer))
    XCTAssertEqual(circles.count, 2, "no peaks of the app's own: the rings all the same")
    XCTAssertEqual(overlay.ringsDrawn, 2)
    let centres = circles.compactMap { $0.path?.boundingBox }.map { CGPoint(x: $0.midX, y: $0.midY) }
    XCTAssertEqual(centres.map(\.x), [399, 833], "the middle of the marker's pixel, at two points a pixel")
    XCTAssertEqual(centres.map(\.y), [640 - 199, 640 - 407])
    for circle in circles { XCTAssertEqual(rgb(circle.strokeColor), rgb(ThemeColor.color.cgColor)) }
    // Under a keypad the graph isn't there: none. With the app's peaks too, both kinds.
    overlay.show(nil, in: parent.bounds, scale: 2, contentsScale: 2, across: 0)
    XCTAssertEqual(rings(layers(overlay.layer)).count, 0)
    let state = state()
    overlay.highlighted = [PeakOverlay.Ring(number: state.peaks[0].number, column: state.peaks[0].column)]
    overlay.show(state, in: parent.bounds, scale: 2, contentsScale: 2)
    XCTAssertEqual(rings(layers(overlay.layer)).count, 3)
    XCTAssertEqual(overlay.ringsDrawn, 3)
    overlay.spots = []
    overlay.show(nil, in: parent.bounds, scale: 2, contentsScale: 2)
    XCTAssertEqual(rings(layers(overlay.layer)).count, 0, "the highlight gone: no rings")
    // The view draws them as they're set.
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 480, height: 320))
    let before = view.peakDraws
    view.highlightedSpots = [MarkerSpots.Spot(number: 2, x: 403, y: 201)]
    XCTAssertEqual(view.peakDraws, before + 1)
    view.highlightedSpots = [MarkerSpots.Spot(number: 2, x: 403, y: 201)]
    XCTAssertEqual(view.peakDraws, before + 1, "the same spots: not drawn again")
  }

  // MARK: Under the tinySA's menu

  /// With the tinySA's menu open the overlay is drawn up to the menu's left edge and no further, by a mask: the
  /// line, the labels, their arrows and the rings where they were, cut where the menu begins (column 400 of 480).
  func testTheOverlayStopsAtTheMenusEdge() throws {
    let overlay = PeakOverlay()
    overlay.readouts = .labels
    let state = state()
    overlay.highlighted = state.peaks.map { PeakOverlay.Ring(number: $0.number, column: $0.column) }
    let parent = CALayer()
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
    parent.addSublayer(overlay.layer)
    overlay.show(state, in: parent.bounds, scale: 2, contentsScale: 2)
    XCTAssertNil(overlay.layer.mask, "on the graph: nothing cut")
    let free = layers(overlay.layer).map(\.frame)
    let across = ScreenState.menu.peaksWidth(480)
    XCTAssertEqual(across, 400)
    overlay.show(state, in: parent.bounds, scale: 2, contentsScale: 2, across: across)
    let mask = try XCTUnwrap(overlay.layer.mask)
    XCTAssertEqual(mask.frame, CGRect(x: 0, y: 0, width: 800, height: 640), "up to the menu's edge, at two points a pixel")
    XCTAssertEqual(layers(overlay.layer).map(\.frame), free, "nothing moved: the same labels, arrows and rings in the same places")
    XCTAssertEqual(overlay.ringsDrawn, state.peaks.count)
  }

  // MARK: Labels

  /// The labels' edges and arrows take the Mac's accent colour unless another was chosen, and the edge is two points
  /// (one more than the box of readouts keeps).
  func testLabelsAreEdgedInTheAccentColourTwoPointsThick() {
    let overlay = PeakOverlay()
    overlay.readouts = .labels
    let accent = rgb(NSColor.controlAccentColor.cgColor)
    func boxes(_ all: [CALayer]) -> [CALayer] { all.filter { $0.borderWidth > 0 && !($0 is CAShapeLayer) } }
    var labels = boxes(drawn(overlay, state()))
    XCTAssertEqual(labels.count, 4)
    XCTAssertEqual(PeakOverlay.labelEdge, 2)
    for label in labels {
      XCTAssertEqual(label.borderWidth, 2)
      XCTAssertEqual(rgb(label.borderColor), accent)
    }
    overlay.labelColor = PeakColor.orange.color
    labels = boxes(drawn(overlay, state()))
    for label in labels {
      XCTAssertEqual(label.borderWidth, 2, "any colour")
      XCTAssertEqual(rgb(label.borderColor), rgb(PeakColor.orange.color.cgColor))
    }
    // The box of readouts keeps its one-point edge, in the hold's colour.
    overlay.readouts = .box
    let box = boxes(drawn(overlay, state())).filter { $0.borderWidth == 1 }
    XCTAssertEqual(box.count, 1)
  }

  /// The words keep their distance from the edge's inside: a label is two points wider and taller than with the
  /// one-point edge (a point more padding each side).
  func testALabelsWordsKeepTheirRoomInsideTheThickerEdge() throws {
    let overlay = PeakOverlay()
    overlay.readouts = .labels
    let label = try XCTUnwrap(drawn(overlay, state(columns: [220])).first { $0.borderWidth == 2 })
    let words = try XCTUnwrap(label.sublayers?.compactMap { $0 as? CATextLayer }.first)
    XCTAssertEqual(words.frame.minX, 5, "2 points a pixel at this size, and one more")
    XCTAssertEqual(label.bounds.width - words.frame.maxX, 5)
    XCTAssertEqual(words.frame.minY, 5)
  }

  /// The labels' edges and arrows are a little translucent, as their background is, so the traces and the grid show
  /// through where labels crowd: 0.8 for a bright colour, more for a dim one. The background stops at the edge's
  /// inside, so nothing black lies under the edge.
  func testLabelEdgesAndArrowsAreALittleTranslucent() throws {
    let overlay = PeakOverlay()
    overlay.readouts = .labels
    overlay.labelColor = PeakColor.orange.color
    XCTAssertEqual(overlay.markAlpha, 0.8, accuracy: 0.001)
    // Peaks so close that labels must move aside, with arrows to their peaks: five signals, begun seconds apart (two
    // that read the same megahertz within a second would be one label).
    let all = drawn(overlay, state(columns: [200, 214, 228, 242, 256], apart: 2))
    let labels = all.filter { $0.borderWidth == 2 }
    XCTAssertEqual(labels.count, 5)
    for label in labels {
      XCTAssertEqual(label.borderColor?.alpha ?? 0, 0.8, accuracy: 0.001)
      XCTAssertNil(label.backgroundColor, "the box itself has no background under its edge")
      let inside = try XCTUnwrap(label.sublayers?.first { $0.name == "label background" })
      XCTAssertEqual(inside.frame, label.bounds.insetBy(dx: 2, dy: 2), "the background ends where the edge begins")
      XCTAssertEqual(inside.backgroundColor?.alpha ?? 0, 0.72, accuracy: 0.001)
    }
    let arrows = all.filter { $0.name == "arrow" }
    XCTAssertGreaterThan(arrows.count, 0, "crowded labels have arrows")
    for arrow in arrows {
      XCTAssertEqual(arrow.opacity, 0.8, accuracy: 0.001)
      XCTAssertTrue(arrow.allowsGroupOpacity, "shaft, head and shadow fade as one")
    }
    // A dim colour is more opaque, so it still reads over black.
    overlay.labelColor = NSColor(srgbRed: 149 / 255, green: 61 / 255, blue: 150 / 255, alpha: 1)
    XCTAssertEqual(overlay.markAlpha, 0.95, accuracy: 0.001)
    overlay.labelColor = PeakColor.white.color
    XCTAssertEqual(overlay.markAlpha, 0.8, accuracy: 0.001)
  }

  // MARK: The setting

  /// The Mac's accent colour is a choice for the labels, the first, and their default. The fixed colours stay, and
  /// someone who chose one keeps it. The peak line's choices are the fixed colours alone.
  func testAccentColorIsTheLabelsDefaultAndAChoice() throws {
    XCTAssertEqual(PeakColor.allCases.first, .accent)
    XCTAssertEqual(PeakColor.accent.name, "Theme Color")
    // The tooltip says where the Mac has it: under Theme since macOS 26, as Accent color before.
    if #available(macOS 26.0, *) {
      XCTAssertEqual(PeakColor.themeColorPlace, "System Settings › Appearance, under Theme")
    } else {
      XCTAssertEqual(PeakColor.themeColorPlace, "System Settings › Appearance, as Accent color")
    }
    XCTAssertEqual(PeakColor.fixed.map(\.name), ["Cyan", "Green", "Magenta", "Orange", "Red", "White"])
    XCTAssertEqual(rgb(PeakColor.accent.color.cgColor), rgb(NSColor.controlAccentColor.cgColor))
    let name = "PeakAccentTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    Preferences.register(in: defaults)
    XCTAssertEqual(defaults.string(forKey: Preferences.Key.peakLabelColor), "accent", "never chosen: the accent")
    XCTAssertEqual(defaults.string(forKey: Preferences.Key.peakColor), "cyan", "the line's colour as it was")
    defaults.set("orange", forKey: Preferences.Key.peakLabelColor)
    XCTAssertEqual(
      PeakColor(rawValue: defaults.string(forKey: Preferences.Key.peakLabelColor) ?? ""), .orange, "chosen: kept")
  }

  /// A GIF or a screenshot takes the accent colour as it is when it's made.
  func testARecordingKeepsTheAccentOfWhenItWasMade() {
    let now = rgb(NSColor.controlAccentColor.cgColor)
    let baked = PeakColor.accent.gifColor
    XCTAssertEqual([Int(baked.red), Int(baked.green), Int(baked.blue)], now)
  }

  /// A label added by hand is filled in the labels' colour, which can now be any accent: its words are black, or
  /// white where that reads better (a purple accent), on the picture, in the list and in a GIF alike.
  func testWordsOnTheLabelColourReadOnAnyAccent() {
    XCTAssertTrue(PeakLook.Color.orange.takesDarkWords)
    XCTAssertTrue(PeakLook.Color(red: 247, green: 79, blue: 158).takesDarkWords, "pink")
    XCTAssertTrue(PeakLook.Color(red: 0, green: 122, blue: 255).takesDarkWords, "blue: black still reads better")
    XCTAssertFalse(PeakLook.Color(red: 149, green: 61, blue: 150).takesDarkWords, "purple: white")
    XCTAssertFalse(PeakLook.Color(red: 40, green: 40, blue: 40).takesDarkWords)
    XCTAssertTrue(PeakLook.Color(red: 152, green: 152, blue: 152).takesDarkWords, "graphite")
    XCTAssertEqual(PeakColor.words(on: PeakColor.orange.color), .black)
    XCTAssertEqual(PeakColor.words(on: NSColor(srgbRed: 0.58, green: 0.24, blue: 0.59, alpha: 1)), .white)
    XCTAssertEqual(PeakColor.look(PeakColor.orange.color), PeakLook.Color(red: 255, green: 153, blue: 26))
  }
}

/// The pen draws over everything on the picture: the peaks' held line, their labels, arrows and circles. The
/// pointer's dot stays above it. No window is shown.
@MainActor
final class DrawingOrderTests: XCTestCase {
  func testThePensStrokesAreAboveThePeaksLabelsAndCircles() throws {
    _ = NSApplication.shared
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    let order = view.drawingOrder
    let places = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($0.element, $0.offset) })
    let picture = try XCTUnwrap(places["picture"])
    let peaks = try XCTUnwrap(places["peaks"])
    let ink = try XCTUnwrap(places["ink"])
    let pointer = try XCTUnwrap(places["pointer"])
    XCTAssertLessThan(picture, peaks, "the peaks over the picture: \(order)")
    XCTAssertLessThan(peaks, ink, "the pen over the labels, their arrows and the circles: \(order)")
    XCTAssertLessThan(ink, pointer, "the pointer's dot over the pen: \(order)")
    XCTAssertGreaterThan(ScreenView.inkOnTop, PeakOverlay.zPosition)
    XCTAssertLessThan(ScreenView.inkOnTop, ScreenView.wordsOnTop, "the window's notes stay readable over a stroke")
    // The circles and labels are the peaks' layer's own, so the order holds for all of them.
    view.highlightedPeaks = [.init(number: 1)]
    XCTAssertEqual(view.drawingOrder, order)
  }

  /// The Mac's colours changed (its theme colour among them, Multicolor too, which gives the system's blue): the
  /// peaks are drawn again, so their circles and labels take the new one at once. So are they when the view's
  /// appearance changes.
  func testThePeaksAreDrawnAgainWhenTheMacsColoursChange() {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 960, height: 640), styleMask: [.titled], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    window.contentView = view
    let before = view.peakDraws
    NotificationCenter.default.post(name: NSColor.systemColorsDidChangeNotification, object: nil)
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    XCTAssertGreaterThan(view.peakDraws, before, "the Mac's colours")
    let again = view.peakDraws
    view.viewDidChangeEffectiveAppearance()
    XCTAssertGreaterThan(view.peakDraws, again, "the appearance")
  }
}
