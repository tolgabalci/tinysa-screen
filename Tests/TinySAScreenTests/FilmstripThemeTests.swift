import AppKit
import ImageIO
import SwiftUI
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The editor's filmstrip in the GIF's theme: each tile is made light and dark at once, so a change of theme shows with
/// the next drawing, and dark is as it was.
final class FilmstripThemeTests: XCTestCase {
  private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

  private func screen(_ name: String) throws -> Snapshot {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let source = try XCTUnwrap(
      CGImageSourceCreateWithURL(root.appendingPathComponent("TinySAKitTests/Fixtures/\(name).png") as CFURL, nil))
    return try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))))
  }

  /// `screen` made small as a tile's picture is.
  private func small(_ screen: Snapshot) throws -> Snapshot {
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: 168, height: 112, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.interpolationQuality = .high
    context.draw(try XCTUnwrap(screen.image()), in: CGRect(x: 0, y: 0, width: 168, height: 112))
    return try XCTUnwrap(Snapshot(try XCTUnwrap(context.makeImage())))
  }

  func testEachTileIsMadeInBothThemes() throws {
    let (quiet, burst) = (try screen("screen-915"), try screen("screen-915-burst"))
    let first = RecordedFrame(quiet, at: start)
    let tiles = Filmstrip.tiles(
      of: [first, first, RecordedFrame(burst, at: start.addingTimeInterval(1)), nil], pixels: (168, 112))
    XCTAssertEqual(tiles.count, 4)
    for (tile, screen) in [(tiles[0], quiet), (tiles[2], burst)] {
      let dark = try XCTUnwrap(tile.image(.dark)), light = try XCTUnwrap(tile.image(.light))
      XCTAssertEqual(Snapshot(dark), try small(screen), "dark, the analyzer's own picture made small, as it was")
      XCTAssertEqual(Snapshot(light), try small(LightPicture.Painter().picture(of: screen)))
    }
    XCTAssertTrue(tiles[0].image(.light) === tiles[1].image(.light), "a screen that kept still is drawn once")
    XCTAssertNil(tiles[3].image(.dark))
    XCTAssertNil(tiles[3].image(.light))
  }

  /// The strip as the editor has it, in the theme the GIF's choices say.
  private struct Strip: View {
    @ObservedObject var model: TrimModel
    var body: some View {
      TrimStrip(model: model, theme: model.choices.options(hasPeaks: false).theme).frame(width: 600, height: 77)
    }
  }

  /// Light chosen, the strip is light with the next drawing, and dark again with the one after, the picture it had.
  @MainActor
  func testAChangeOfThemeShowsAtOnce() throws {
    let screen = try screen("screen-915-burst")
    let frames = (0..<20).map { RecordedFrame(screen, at: start.addingTimeInterval(Double($0))) }
    let clip = try XCTUnwrap(Clip(frames: frames, from: start, to: start.addingTimeInterval(20)))
    let model = TrimModel(clip: clip, began: start, trim: Trim(clip, began: start, leadIn: 0))
    model.moveStart(to: start.addingTimeInterval(6))
    model.choices.theme = .dark
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 600, height: 77), styleMask: [.borderless], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let host = NSHostingView(rootView: Strip(model: model))
    window.contentView = host
    // The pictures' middle, in the part the GIF keeps and in the part it leaves out.
    func drawn() throws -> (picture: Snapshot, kept: Int, out: Int) {
      host.layoutSubtreeIfNeeded()
      let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: rep)
      let picture = try XCTUnwrap(rep.cgImage.flatMap { Snapshot($0) })
      let scale = picture.width / 600
      func mean(_ columns: Range<Int>) -> Int {
        var sum = 0
        for y in 30 * scale..<50 * scale {
          for x in columns.lowerBound * scale..<columns.upperBound * scale { sum += Int(picture.rgb(x: x, y: y).g) }
        }
        return sum / (20 * scale * columns.count * scale)
      }
      return (picture, mean(260..<560), mean(30..<150))
    }
    var dark = try drawn()
    let until = Date().addingTimeInterval(20)
    while dark.kept < 8, Date() < until {  // till its tiles are made, in the background
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
      dark = try drawn()
    }
    XCTAssertLessThan(dark.kept, 110)
    model.choices.theme = .light
    RunLoop.main.run(until: Date())
    let light = try drawn()
    XCTAssertGreaterThan(light.kept, 170, "light at once")
    XCTAssertLessThan(light.out, light.kept - 50, "the part left out is plainly darker")
    model.choices.theme = .dark
    RunLoop.main.run(until: Date())
    XCTAssertEqual(try drawn().picture, dark.picture, "and dark as it was")
  }
}
