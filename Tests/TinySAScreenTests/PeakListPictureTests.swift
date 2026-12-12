import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The list beside the screen and the numbers' tags over the screen, pictured without a window: the list by time and
/// by level, light and dark, and the window's tags right above their peaks, in a crowd, and at the graph's top. With
/// TINYSA_SCREEN_TEST_PICTURES set, the pictures go to that folder.
@MainActor
final class PeakListPictureTests: XCTestCase {
  let start = Date(timeIntervalSinceReferenceDate: 1000)  // 2001-01-01 00:16:40 UTC
  let graph = Graph(
    left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])

  /// The hold with `peaks` (number, column, row, level, seconds from `start`), its line at row 200 elsewhere, read
  /// as 900 to 930 MHz across the graph.
  func state(_ peaks: [(number: Int, column: Int, row: Int, level: Double, seconds: TimeInterval)]) -> PeakHold.State {
    var rows: [Int?] = Array(repeating: 200, count: graph.right - graph.left)
    for peak in peaks { rows[peak.column - graph.left] = peak.row }
    return PeakHold.State(
      graph: graph, rows: rows,
      scale: GraphScale(level0: 10, perRow: -10.0 / 24, start: 900_000_000, stop: 930_000_000),
      peaks: peaks.map {
        PeakHold.Peak(
          number: $0.number, column: $0.column, row: $0.row,
          frequency: 900_000_000 + Int64($0.column - graph.left) * 30_000_000 / 449, level: $0.level,
          time: start.addingTimeInterval($0.seconds))
      }, since: start, window: 60)
  }

  /// The list by time, by frequency and by level: its rows in that order, the choice kept in the settings; pictured light and dark.
  func testTheListByTimeAndByLevel() throws {
    let key = Preferences.Key.peakListOrder
    let before = Preferences.defaults.object(forKey: key)
    defer {
      if let before {
        Preferences.defaults.set(before, forKey: key)
      } else {
        Preferences.defaults.removeObject(forKey: key)
      }
    }
    let list = PeakList()
    list.update(
      state([
        (1, 120, 110, -36, 0), (2, 260, 150, -52, 2), (3, 330, 90, -28, 5), (4, 400, 170, -61, 8),
      ]))
    list.update(state([(1, 120, 110, -36, 0), (3, 330, 90, -28, 5), (4, 400, 170, -61, 8), (2, 200, 130, -44, 11)]))
    XCTAssertEqual(list.log.entries(in: .time).map(\.number), [1, 2, 3, 4, 2], "peak 2 went, another 2 came")
    XCTAssertEqual(list.log.entries(in: .level).map(\.level), [-28, -36, -44, -52, -61])
    for order in PeakLog.Order.allCases {
      list.order = order
      XCTAssertEqual(Preferences.peakListOrder, order, "kept in the settings")
      XCTAssertEqual(PeakList().order, order, "a new window's list starts with it")
      for dark in [false, true] {
        let view = PeakListView(list: list)
        let picture = VStack(alignment: .leading, spacing: 0) {
          view.columnHeads
          Divider()
          view.rowsInOrder
        }
        .frame(width: list.width)
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: picture)
        renderer.scale = 2
        var image: CGImage?
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance { image = renderer.cgImage }
        let drawn = try XCTUnwrap(image, "\(order), dark \(dark)")
        XCTAssertEqual(drawn.width, Int(list.width) * 2)
        try save(drawn, "list-by-\(order)-\(dark ? "dark" : "light")")
      }
    }
  }

  /// The side list with Labels (no number column, a custom label's time filled in the labels' colour), with Box (the
  /// box's numbers) and with tinySA Markers (the markers' own numbers, their rows from the markers the app placed, one
  /// moved off its signal greyed), pictured light and dark.
  func testTheSideListWithLabelsBoxAndMarkers() throws {
    let list = PeakList()
    var held = state([(1, 120, 110, -36, 0), (2, 260, 150, -52, 2), (3, 330, 90, -28, 5)])
    held.peaks[1].byHand = true
    list.update(held)
    let step = 30e6 / 449
    let three = [
      PeakLog.MarkerReading(number: 1, frequency: 918_400_000, level: -27.5, time: start.addingTimeInterval(5)),
      PeakLog.MarkerReading(number: 2, frequency: 905_950_000, level: -36.1, time: start),
      PeakLog.MarkerReading(number: 3, frequency: 913_700_000, level: -51.8, time: start.addingTimeInterval(2)),
    ]
    list.updateMarkers(three, step: step)
    list.updateMarkers(Array(three.prefix(2)), step: step)
    XCTAssertEqual(list.markerLog.entries.map(\.held), [true, true, false], "marker 3 off: greyed")
    for (name, source, numbered) in [
      ("labels", PeakList.Source.peaks, false), ("box", .peaks, true), ("markers", .markers, true),
    ] {
      list.source = source
      list.numbered = numbered
      XCTAssertEqual(list.shown.entries.count, 3)
      for dark in [false, true] {
        let view = PeakListView(list: list)
        let picture = VStack(alignment: .leading, spacing: 0) {
          view.columnHeads
          Divider()
          view.rowsInOrder
        }
        .frame(width: list.width)
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: picture)
        renderer.scale = 2
        var image: CGImage?
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance { image = renderer.cgImage }
        let drawn = try XCTUnwrap(image, "\(name), dark \(dark)")
        XCTAssertEqual(drawn.width, Int(list.width) * 2)
        try save(drawn, "side-list-\(name)-\(dark ? "dark" : "light")")
      }
    }
  }

  /// By time, oldest first, the list follows new rows to its bottom, and by level, strongest first, back to its top
  /// (not while the pointer is over it). Every other order goes to its top when shown or chosen, then never moves on
  /// its own.
  func testOldestAndStrongestFirstFollow() {
    let list = PeakList()
    list.update(state([(1, 120, 110, -36, 0), (2, 260, 150, -52, 2), (3, 330, 90, -28, 5)]))
    list.update(state([(1, 120, 110, -36, 0), (3, 330, 90, -28, 5), (4, 400, 170, -61, 8)]))
    let log = list.log
    let newest = try! XCTUnwrap(log.entries.last).id
    XCTAssertEqual(PeakListView.scroll(.time, reversed: false, log, .rowsCame, pointerOver: false)?.row, newest)
    XCTAssertEqual(PeakListView.scroll(.time, reversed: false, log, .rowsCame, pointerOver: false)?.anchor, .bottom)
    XCTAssertNil(PeakListView.scroll(.time, reversed: false, log, .rowsCame, pointerOver: true))
    let strongest = try! XCTUnwrap(log.entries(in: .level).first).id
    XCTAssertEqual(PeakListView.scroll(.level, reversed: false, log, .rowsCame, pointerOver: false)?.row, strongest)
    XCTAssertEqual(PeakListView.scroll(.level, reversed: false, log, .rowsCame, pointerOver: false)?.anchor, .top)
    XCTAssertNil(PeakListView.scroll(.level, reversed: false, log, .rowsCame, pointerOver: true))
    for (order, reversed) in [
      (PeakLog.Order.time, true), (.frequency, false), (.frequency, true), (.level, false), (.level, true),
    ] {
      let top = log.entries(in: order, reversed: reversed).first!.id
      for cause in [PeakListView.ScrollCause.shown, .chosen] {
        let to = PeakListView.scroll(order, reversed: reversed, log, cause, pointerOver: true)
        XCTAssertEqual(to?.row, top, "\(order) reversed \(reversed), \(cause): its top")
        XCTAssertEqual(to?.anchor, .top)
      }
      if order == .level, !reversed { continue }
      XCTAssertNil(
        PeakListView.scroll(order, reversed: reversed, log, .rowsCame, pointerOver: false), "\(order): rows came")
    }
    XCTAssertEqual(log.entries(in: .frequency).map(\.number), [1, 2, 3, 4])
    XCTAssertEqual(log.entries(in: .frequency, reversed: true).map(\.number), [4, 3, 2, 1])
  }

  /// The window's tags over a screen, as the window draws them: right above each peak where there's room, the labels'
  /// rules in a crowd, by its peak at the graph's top.
  func testTheWindowsTagsOverTheScreen() throws {
    let scenes: [(String, [(number: Int, column: Int, row: Int, level: Double, seconds: TimeInterval)])] = [
      ("apart", [(1, 100, 120, -40, 0), (2, 250, 150, -52, 1), (3, 400, 100, -32, 2)]),
      ("crowd", [(1, 200, 120, -40, 0), (2, 204, 118, -39, 1), (3, 208, 122, -41, 2), (4, 212, 116, -38, 3)]),
      ("top-edge", [(1, 150, 1, 9.5, 0), (2, 300, 120, -40, 1)]),
    ]
    for (name, peaks) in scenes {
      let held = state(peaks)
      for readouts in [PeakLook.Readouts.numbers, .box] {
        let overlay = PeakOverlay()
        overlay.readouts = readouts
        let size = CGSize(width: 960, height: 640)
        let container = CALayer()
        container.frame = CGRect(origin: .zero, size: size)
        container.addSublayer(overlay.layer)
        overlay.show(held, in: CGRect(origin: .zero, size: size), scale: 2, contentsScale: 2)
        // Each tag's box: its peak's number inside the graph, none over a peak's top.
        let boxes = (overlay.layer.sublayers ?? []).flatMap { $0.sublayers ?? [] }.filter {
          ($0.sublayers ?? []).contains { ($0 as? CATextLayer).map { text in
            (text.string as? NSAttributedString).map { Int($0.string) != nil } ?? false
          } ?? false }
        }
        XCTAssertEqual(boxes.count, peaks.count, "\(name), \(readouts)")
        let graphRect = CGRect(x: 60, y: size.height - 480, width: 900, height: 480)
        for box in boxes {
          XCTAssertTrue(graphRect.insetBy(dx: -1, dy: -1).contains(box.frame), "\(name): \(box.frame)")
          for peak in peaks {
            let top = CGPoint(x: (CGFloat(peak.column) + 0.5) * 2, y: size.height - (CGFloat(peak.row) + 0.5) * 2)
            XCTAssertFalse(box.frame.contains(top), "\(name): a tag over peak \(peak.number)'s top")
          }
        }
        if name == "apart" {
          for peak in peaks {
            let top = CGPoint(x: (CGFloat(peak.column) + 0.5) * 2, y: size.height - (CGFloat(peak.row) + 0.5) * 2)
            XCTAssertTrue(
              boxes.contains {
                abs($0.frame.midX - top.x) <= 1 && abs($0.frame.minY - (top.y + CGFloat(2 * PeakLabels.tagGap))) <= 1
              },
              "peak \(peak.number)'s tag right above it")
          }
        }
        try save(picture(of: container, over: screen(peaks), size: size), "window-tags-\(name)-\(readouts)")
      }
    }
  }

  /// A screen like the analyzer's, black with a dotted grid, its yellow line at row 200 and up each peak.
  func screen(_ peaks: [(number: Int, column: Int, row: Int, level: Double, seconds: TimeInterval)]) -> Snapshot {
    var screen = Snapshot(
      width: 480, height: 320, pixels: Array(repeating: Snapshot.pixel(r: 0, g: 0, b: 0), count: 480 * 320))
    let grey = Snapshot.pixel(r: 0x83, g: 0x81, b: 0x83)
    let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
    for y in stride(from: 0, through: 240, by: 24) {
      for x in stride(from: 30, to: 480, by: 2) { screen.pixels[y * 480 + x] = grey }
    }
    for x in 30..<480 { screen.pixels[200 * 480 + x] = yellow }
    for peak in peaks {
      for y in peak.row...200 { screen.pixels[y * 480 + peak.column] = yellow }
    }
    return screen
  }

  /// The layers drawn over the screen, as the window shows them at twice the screen's size.
  func picture(of layers: CALayer, over screen: Snapshot, size: CGSize) throws -> CGImage {
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.interpolationQuality = .none
    context.draw(try XCTUnwrap(screen.image()), in: CGRect(origin: .zero, size: size))
    layers.render(in: context)
    return try XCTUnwrap(context.makeImage())
  }

  func save(_ image: CGImage, _ name: String) throws {
    guard let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TEST_PICTURES"] else { return }
    let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
    let destination = try XCTUnwrap(
      CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
  }
}
