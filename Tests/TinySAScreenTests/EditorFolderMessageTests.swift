import AppKit
import SwiftUI
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// 1.9.1 (2026-12-26): the recording editor's message about its folder ("That's a file, not a folder.") had no width, as
/// the folder's field took all the bar's room. Save was dimmed with no reason said.
final class EditorFolderMessageTests: XCTestCase {
  @MainActor
  func testAFolderThatCantBeSavedToSaysWhy() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh settings runs this")
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let screen = Snapshot(width: 480, height: 320, pixels: [UInt32](repeating: 0, count: 480 * 320))
    let frames = (0..<3).map { RecordedFrame(screen, at: start.addingTimeInterval(Double($0))) }
    let clip = try XCTUnwrap(Clip(frames: frames, from: start, to: start.addingTimeInterval(3)))
    let model = TrimModel(clip: clip, began: start, trim: Trim(clip, began: start, leadIn: 0))
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: RecordingEditor.smallest), styleMask: [.borderless], backing: .buffered,
      defer: true)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let host = NSHostingView(rootView: RecordingEditor(model: model, note: nil) { _ in })
    window.contentView = host
    // Red in the margin under the bar, 18 points tall, where nothing else draws.
    func red() throws -> Int {
      RunLoop.main.run(until: Date() + 0.05)
      host.layoutSubtreeIfNeeded()
      let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: rep)
      let scale = rep.pixelsHigh / Int(host.bounds.height)
      var count = 0
      for y in (rep.pixelsHigh - 18 * scale)..<rep.pixelsHigh {
        for x in 0..<rep.pixelsWide {
          guard let colour = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
          if colour.redComponent > colour.greenComponent + 0.3, colour.redComponent > colour.blueComponent + 0.2 { count += 1 }
        }
      }
      return count
    }
    XCTAssertEqual(try red(), 0, "a folder it can save to")
    model.folder = "/etc/hosts"
    XCTAssertFalse(model.canSave)
    XCTAssertGreaterThan(try red(), 100, "the message under the folder's field")
  }
}
