#if DEBUG
  import AppKit
  import XCTest

  @testable import TinySAScreen

  /// The title bar's icon-only buttons, Pointer, Pen, Side List and Peak Sounds (on and off): the same kind of button, the app's own line icons
  /// at one size (`ToolbarLook.symbol`), drawn whole in their ink. Pictured at 1x and 2x, light and dark, on and off
  /// (with TINYSA_SCREEN_TEST_PICTURES set, into that folder). Nothing is shown.
  @MainActor
  final class ToolbarIconTests: XCTestCase {
    /// These are of the app's own look, with the ink and fills drawn by the app, whatever this Mac's is.
    private var look = false

    override func setUp() async throws {
      try await super.setUp()
      look = ToolbarLook.glass
      ToolbarLook.glass = false
    }

    override func tearDown() async throws {
      ToolbarLook.glass = look
      try await super.tearDown()
    }

    private let symbols = [
      ("Pointer", "cursorarrow.rays"), ("Pen", "pencil.tip"), ("Side List", "sidebar.right"),
      ("Peak Sounds", "speaker.wave.2"), ("Peak Sounds Off", "speaker.slash"),
    ]

    private func button(_ title: String, _ symbol: String) -> ToolbarButton {
      let button = ToolbarButton()
      button.title = title
      button.image = ToolbarLook.symbol(symbol)
      button.bezelStyle = .texturedRounded
      button.setButtonType(.pushOnPushOff)
      button.imagePosition = .imageOnly
      button.font = ToolbarLook.font
      button.frame = NSRect(origin: .zero, size: button.intrinsicContentSize)
      return button
    }

    /// Each is drawn from its lines at the toolbar's size, a template taking the ink, the same size for all of them.
    func testTheSymbolsAreOneConfiguration() throws {
      for (title, name) in symbols {
        let image = try XCTUnwrap(ToolbarLook.symbol(name), title)
        XCTAssertTrue(image.isTemplate, "\(title): a template, in the toolbar's ink")
        XCTAssertTrue(
          image.representations.allSatisfy { !($0 is NSBitmapImageRep) }, "\(title): drawn from its vector, not a bitmap")
        XCTAssertEqual(image.size, NSSize(width: Look.iconSize, height: Look.iconSize), "\(title): the icons' one size")
        print("toolbar symbol \(title): size \(image.size), alignment box \(image.alignmentRect)")
      }
    }

    /// The buttons drawn as AppKit draws them, at 1x and 2x, light and dark, off and on; and where each symbol
    /// lands, to see it's on whole pixels.
    func testTheButtonsPictured() throws {
      for (title, name) in symbols {
        for scale in [1, 2] {
          for dark in [false, true] {
            for on in [false, true] {
              let button = button(title, name)
              button.state = on ? .on : .off
              let backdrop = NSView(frame: NSRect(x: 0, y: 0, width: button.frame.width + 16, height: 36))
              backdrop.wantsLayer = false
              backdrop.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
              button.frame.origin = NSPoint(x: 8, y: (36 - button.frame.height) / 2)
              backdrop.addSubview(button)
              let size = backdrop.bounds.size
              let rep = try XCTUnwrap(
                NSBitmapImageRep(
                  bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                  bytesPerRow: 0, bitsPerPixel: 0))
              rep.size = size
              let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
              NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = context
                (dark ? NSColor(white: 0.17, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
                backdrop.bounds.fill()
                NSGraphicsContext.restoreGraphicsState()
                backdrop.displayIgnoringOpacity(backdrop.bounds, in: context)
              }
              if scale == 2, !dark, !on, let cell = button.cell as? NSButtonCell, let image = button.image {
                let frame = cell.imageRect(forBounds: button.bounds)
                let box = image.alignmentRect
                print(
                  "toolbar button \(title): \(button.frame.size) frame \(frame), symbol box \(box.size), drawn at "
                    + "\(String(format: "%.3f", frame.width / box.width))x across, "
                    + "\(String(format: "%.3f", frame.height / box.height))x down")
              }
              try save(
                try XCTUnwrap(rep.cgImage),
                "toolbar-\(title.lowercased().replacingOccurrences(of: " ", with: "-"))-\(on ? "on" : "off")-"
                  + "\(dark ? "dark" : "light")-\(scale)x")
            }
          }
        }
      }
    }

    /// A symbol lands on whole pixels at 1x and 2x: its box half a point tall put it half a pixel off at 1x.
    func testSymbolsLandOnWholePixels() throws {
      for scale in [1, 2] {
        let rep = try XCTUnwrap(
          NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 40 * scale, pixelsHigh: 40 * scale, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
            bitsPerPixel: 0))
        rep.size = NSSize(width: 40, height: 40)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let aligned = pixelAligned(NSRect(x: 5, y: -1.5, width: 23, height: 18))
        let device = try XCTUnwrap(NSGraphicsContext.current?.cgContext).convertToDeviceSpace(aligned.origin)
        NSGraphicsContext.restoreGraphicsState()
        XCTAssertEqual(device.x, device.x.rounded(), "\(scale)x")
        XCTAssertEqual(device.y, device.y.rounded(), "\(scale)x")
        XCTAssertEqual(aligned.size, NSSize(width: 23, height: 18), "the same size: not resampled")
        if scale == 2 { XCTAssertEqual(aligned.origin.y, -1.5, "already whole pixels at 2x") }
      }
    }

    func save(_ image: CGImage, _ name: String) throws {
      guard let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TEST_PICTURES"] else { return }
      let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
      let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
      CGImageDestinationAddImage(destination, image, nil)
      XCTAssertTrue(CGImageDestinationFinalize(destination))
    }
  }
#endif
