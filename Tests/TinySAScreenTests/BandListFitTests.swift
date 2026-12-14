import AppKit
import SwiftUI
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// Edit Band List opens as tall as its bands and two empty rows, inside the screen's visible frame less its margins.
@MainActor
final class BandListFitTests: XCTestCase {
  /// A screen's visible frame under its menu bar, above a Dock at the bottom.
  let visible = NSRect(x: 0, y: 70, width: 1440, height: 805)
  let bar: CGFloat = 28

  func testTheWindowIsAsTallAsItsContentWhereThereIsRoom() {
    let placed = NSRect(x: 360, y: 200, width: 720, height: 548)
    let frame = BandListFit.frame(placed, bar: bar, wanted: 600, minimum: 420, in: visible)
    XCTAssertEqual(frame.height, 628)
    XCTAssertEqual(frame.width, 720)
    XCTAssertEqual(frame.minX, 360)
    XCTAssertEqual(frame.midY, placed.midY, "centred where it was put")
  }

  func testNoBandsKeepTheWindowsMinimum() {
    let placed = NSRect(x: 360, y: 200, width: 720, height: 548)
    XCTAssertEqual(BandListFit.frame(placed, bar: bar, wanted: 150, minimum: 420, in: visible).height, 448)
  }

  func testMoreBandsThanTheScreenHoldsStopAtItsMarginsAndScroll() {
    let placed = NSRect(x: 360, y: 200, width: 720, height: 548)
    let frame = BandListFit.frame(placed, bar: bar, wanted: 5000, minimum: 420, in: visible)
    XCTAssertEqual(frame.height, visible.height - 2 * BandListFit.margin)
    XCTAssertEqual(frame.minY, visible.minY + BandListFit.margin)
    XCTAssertEqual(frame.maxY, visible.maxY - BandListFit.margin, "never under the menu bar")
  }

  func testATallWindowPutHighIsMovedDownUnderTheMargin() {
    let placed = NSRect(x: 360, y: 600, width: 720, height: 548)
    let frame = BandListFit.frame(placed, bar: bar, wanted: 600, minimum: 420, in: visible)
    XCTAssertEqual(frame.height, 628)
    XCTAssertEqual(frame.maxY, visible.maxY - BandListFit.margin)
  }

  /// The list as it's laid out: two empty rows below no bands, a few or many, and the content's height grows with
  /// each band by a row's height.
  func testTheContentCountsEveryRowAndTwoEmptyOnes() throws {
    _ = NSApplication.shared
    let setting = Preferences.Key.bandList
    let before = Preferences.defaults.object(forKey: setting)
    defer {
      if let before {
        Preferences.defaults.set(before, forKey: setting)
      } else {
        Preferences.defaults.removeObject(forKey: setting)
      }
    }
    func laidOut(bands: Int) throws -> (height: CGFloat, rows: Int, row: CGFloat) {
      let store = BandListStore()
      store.list.entries = (0..<bands).map { n in
        let start = Int64(100 + n) * 1_000_000
        return BandList.Entry(band: BandPreset(name: "Band \(n)", start: start, stop: start + 1_000_000))
      }
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 720, height: 520), styleMask: [.titled], backing: .buffered,
        defer: false)
      window.isReleasedWhenClosed = false
      let host = NSHostingView(
        rootView: BandListEditor(
          store: store, device: { AnalyzerRange(model: "tinySA Ultra+ (ZS406)", low: 100_000, high: 6_000_000_000) }))
      window.contentView = host
      host.layoutSubtreeIfNeeded()
      RunLoop.current.run(until: Date().addingTimeInterval(0.2))
      host.layoutSubtreeIfNeeded()
      let table = try XCTUnwrap(BandListFit.table(in: host), "the list's table")
      let height = try XCTUnwrap(BandListFit.contentHeight(of: host))
      return (height, table.numberOfRows, table.rect(ofRow: 0).height)
    }
    let none = try laidOut(bands: 0)
    XCTAssertEqual(none.rows, 2, "two empty rows with no band")
    let few = try laidOut(bands: 3)
    XCTAssertEqual(few.rows, 5)
    XCTAssertEqual(few.height - none.height, 3 * few.row, accuracy: 0.5, "a band's row more for each band")
    XCTAssertEqual(none.row, few.row, accuracy: 0.5, "an empty row as tall as a band's")
    let many = try laidOut(bands: 80)
    XCTAssertEqual(many.height - none.height, 80 * few.row, accuracy: 0.5)
    let frame = BandListFit.frame(
      NSRect(x: 360, y: 200, width: 720, height: 548), bar: bar, wanted: many.height, minimum: 420, in: visible)
    XCTAssertEqual(frame.height, visible.height - 2 * BandListFit.margin, "as tall as the screen has room for")
  }
}
