import AppKit
import Combine
import ImageIO
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The picture made ready for the window (`WindowPicture`): each of its colours matched once, exactly as Core Graphics
/// matches the whole picture drawn into the window's colour space, black clear where it's asked for.
final class WindowPictureTests: XCTestCase {
  func testAPictureIsMatchedAsCoreGraphicsMatchesIt() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let url = root.appendingPathComponent("TinySAKitTests/Fixtures/screen-915.png")
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    let frame = try XCTUnwrap(try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil)))).image())
    let converter = WindowPicture()
    for name in [CGColorSpace.sRGB, CGColorSpace.displayP3] {
      let space = try XCTUnwrap(CGColorSpace(name: name))
      let ready = try XCTUnwrap(converter.picture(frame, in: space, clear: false, floor: 0))
      XCTAssertEqual(ready.colorSpace, space)
      XCTAssertLessThan(converter.colours, 80, "a screen's few colours")
      XCTAssertEqual(try pixels(ready, space), try pixels(frame, space), "\(name): as Core Graphics draws it")
      // Black clear: pure black alone at 0, and every other pixel as it was.
      let cleared = try pixels(try XCTUnwrap(converter.picture(frame, in: space, clear: true, floor: 0)), space)
      let plain = try pixels(ready, space)
      let input = try pixels(frame, try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)))
      for i in 0..<plain.count {
        XCTAssertEqual(cleared[i], input[i] & 0x00FF_FFFF == 0 ? 0 : plain[i])
      }
    }
  }

  /// `image`'s pixels drawn into `space`, in the window's layout.
  private func pixels(_ image: CGImage, _ space: CGColorSpace) throws -> [UInt32] {
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
    context.interpolationQuality = .none
    context.setBlendMode(.copy)
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let data = try XCTUnwrap(context.data).bindMemory(to: UInt32.self, capacity: image.width * image.height)
    return Array(UnsafeBufferPointer(start: data, count: image.width * image.height))
  }

  #if !STORE_EDITION
    /// Whether a program has a file open, from its own list of open files, as the port's check asks while another
    /// program holds it (`PortUsers.holds`).
    func testAProgramsOpenFileIsSeen() throws {
      let path = NSTemporaryDirectory() + "holds-\(getpid())"
      FileManager.default.createFile(atPath: path, contents: Data())
      defer { try? FileManager.default.removeItem(atPath: path) }
      let real = try XCTUnwrap(realpath(path, nil).map { String(cString: $0) })  // as the kernel names it
      let fd = open(real, O_RDONLY)
      XCTAssertGreaterThanOrEqual(fd, 0)
      XCTAssertTrue(PortUsers.holds(getpid(), real))
      close(fd)
      XCTAssertFalse(PortUsers.holds(getpid(), real))
      XCTAssertFalse(PortUsers.holds(999_999, real), "a program gone has nothing open")
    }
  #endif
}

/// While the window can't be seen nothing is drawn, the picture, the peaks' labels or the side list, and each is drawn
/// once as it's seen again (`ScreenView.drawingPaused`, `PeakList.drawingPaused`).
@MainActor
final class DrawingWhileHiddenTests: XCTestCase {
  func testNothingIsDrawnWhileHiddenAndOnceWhenSeen() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let url = root.appendingPathComponent("TinySAKitTests/Fixtures/screen-915.png")
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    let frame = try XCTUnwrap(try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil)))).image())
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    view.drawingPaused = true
    let draws = view.peakDraws
    _ = view.showPeaks(nil)
    view.show(frame)
    XCTAssertEqual(view.peakDraws, draws, "the peaks not drawn while hidden")
    XCTAssertNil(view.pictureContents, "nor the picture")
    view.drawingPaused = false
    XCTAssertEqual(view.peakDraws, draws + 1, "drawn once as it's seen")
    XCTAssertNotNil(view.pictureContents)

    let list = PeakList()
    var told = 0
    let watch = list.gate.objectWillChange.sink { told += 1 }
    list.drawingPaused = true
    list.numbered.toggle()
    list.textSize = .small
    XCTAssertEqual(told, 0, "the list's changes held back")
    list.drawingPaused = false
    XCTAssertEqual(told, 1, "passed on as one")
    list.numbered.toggle()
    XCTAssertGreaterThan(told, 1, "and as they come again")
    watch.cancel()
  }
}
