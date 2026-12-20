import AppKit
import QuartzCore
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The toolbar's Last recording (`LastRecordingButton`): a small picture of the recording's busiest frame, in Replay
/// and Record's group in both looks, its border glowing for 15 seconds as a recording is made, its tooltip, and the
/// menu an Option-click or a right-click shows. Nothing is shown: pictures are drawn into memory, the time is said.
@MainActor
final class LastRecordingTests: XCTestCase {
  private var keptGlass = false
  private var clock: TimeInterval = 500

  override func setUp() async throws {
    await MainActor.run {
      _ = NSApplication.shared
      keptGlass = ToolbarLook.glass
    }
  }

  override func tearDown() async throws {
    await MainActor.run { ToolbarLook.glass = keptGlass }
  }

  // MARK: The picture

  /// A frame 96 by 64: black, a floor line, and with `busy` a tall peak, a label's block and a lit waterfall row.
  private func frame(busy: Bool) throws -> CGImage {
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: 96, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 96, height: 64))
    context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 20, width: 96, height: 2))
    if busy {
      context.fill(CGRect(x: 40, y: 20, width: 6, height: 36))
      context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
      context.fill(CGRect(x: 50, y: 44, width: 22, height: 12))
      context.fill(CGRect(x: 0, y: 4, width: 60, height: 4))
    }
    return try XCTUnwrap(context.makeImage())
  }

  /// A GIF of the frames given, in a file of the test's own.
  private func gif(_ busy: [Bool]) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("last-recording-\(UUID().uuidString).gif")
    let destination = try XCTUnwrap(
      CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, busy.count, nil))
    for one in busy {
      CGImageDestinationAddImage(
        destination, try frame(busy: one),
        [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
    }
    XCTAssertTrue(CGImageDestinationFinalize(destination))
    addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    return url
  }

  /// A recording that starts idle: its picture is a busy later frame, read from the GIF itself.
  func testThePictureIsABusyFrameNotTheIdleStart() throws {
    let idle = [Bool](repeating: false, count: 8)
    let url = try gif(idle + [true, true, true] + idle)
    let read = try XCTUnwrap(RecordingPicture.busiest(of: url))
    XCTAssertEqual(read.index, 8, "the frame the signal came up in: the most lit, and the most changed")
    XCTAssertEqual(read.image.width, 96)
    let small = try XCTUnwrap(RecordingPicture.small(read.image))
    let first = try XCTUnwrap(RecordingPicture.small(try frame(busy: false)))
    XCTAssertGreaterThan(
      small.levels.filter { $0 >= BusiestFrame.lit }.count, first.levels.filter { $0 >= BusiestFrame.lit }.count,
      "more of it lit than the idle start")
    XCTAssertEqual(small.levels.count, 48 * 32)
    // Nothing happens in it: the middle frame. No such file: no picture.
    XCTAssertEqual(try XCTUnwrap(RecordingPicture.busiest(of: try gif(idle + [false]))).index, 4)
    XCTAssertNil(RecordingPicture.busiest(of: URL(fileURLWithPath: "/tmp/no-such-recording.gif")))
  }

  /// A real recording of a 915 MHz inventory: the part its picture shows, and the frame picked for where its labels
  /// are, not for the most standing. The GIF is the test's own, as the guide's pictures are taken again.
  func testARealRecordingsPicture() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let url = root.appendingPathComponent("Tests/TinySAKitTests/Fixtures/recording-915mhz.gif")
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    let count = CGImageSourceGetCount(source)
    let middle = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, count / 2, nil))
    let pixels = try XCTUnwrap(RecordingPicture.pixels(middle))
    let crop = try XCTUnwrap(ThumbnailPicture.crop(of: pixels))
    XCTAssertEqual(count, 18)
    // The graph from its left edge, and the waterfall (rows 240 to 310 of the screen) down to its middle.
    XCTAssertEqual(crop, ThumbnailPicture.Crop(x: 60, y: 0, width: 900, height: 551, waterfallTop: 480))
    let looked = try XCTUnwrap(RecordingPicture.looked(source))
    XCTAssertEqual(looked.indices, Array(0..<18), "every frame of a short recording")
    let tally = looked.tally
    XCTAssertEqual(tally.lit.max(), tally.lit[15], "frame 16 has the most standing in its graph: labels and peaks")
    XCTAssertLessThan(tally.lit[6], tally.lit[15] * 0.9, "frame 7, which changed the most, has less standing")
    XCTAssertEqual(tally.spread.max(), tally.spread[11], "frame 12 has its labels in the most places, nine of them")
    XCTAssertGreaterThan(tally.spread[11], tally.spread[15], "frame 16's labels heap at the left")
    XCTAssertEqual(tally.index, 11, "frame 12 of 18")
    XCTAssertEqual(looked.count, 18)
    // The hover's picture: the screen without the GIF's caption.
    let screen = RecordingPicture.screen(of: try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 11, nil)))
    XCTAssertEqual(screen.width, 960)
    XCTAssertEqual(screen.height, 640)
  }

  /// A real recording whose labels took room above the picture, 94 pixels of it: its hover picture is the room and the
  /// analyzer's whole screen, down to its frequency line, and its small picture the same part of the screen as without
  /// room, its labels' marks those in the room too.
  func testARealRecordingsPictureWithRoomAbove() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let url = root.appendingPathComponent("Tests/TinySAKitTests/Fixtures/recording-915mhz-room.gif")
    let frame = try XCTUnwrap(RecordingPicture.busiest(of: url)).image
    XCTAssertEqual(frame.height, 94 + 640 + 32, "the room, the screen and the caption")
    let screen = RecordingPicture.screen(of: frame)
    XCTAssertEqual(screen.width, 960)
    XCTAssertEqual(screen.height, 94 + 640, "without the caption alone")
    guard screen.height == 94 + 640 else { return }
    // The frequency line's words, START and STOP: the screen's last nine rows.
    let whole = try XCTUnwrap(RecordingPicture.pixels(screen))
    let words = (94 + 622..<94 + 640).reduce(0) { count, y in
      count + (0..<960).filter { whole.rgba[(y * 960 + $0) * 4] > 200 }.count
    }
    XCTAssertGreaterThan(words, 500)
    // In the preview it's as wide as any recording's and that much taller, never squashed.
    let content = RecordingPreview.Content(url: url, frame: screen, recorded: nil, viewer: nil)
    for (room, size) in [
      (NSSize(width: 960, height: 700), NSSize(width: 480, height: 367)),
      (NSSize(width: 960, height: 300), NSSize(width: 392, height: 300)),
    ] {
      XCTAssertEqual(RecordingPreviewController(content, screen: nil, backing: 2, room: room).pictureSize, size)
    }
    let prepared = try XCTUnwrap(RecordingPicture.prepared(frame))
    XCTAssertEqual(prepared.crop, ThumbnailPicture.Crop(x: 60, y: 94, width: 900, height: 551, waterfallTop: 574))
    let above = prepared.labels.boxes.filter { $0.y < 94 }
    XCTAssertGreaterThan(above.count, 4, "the labels in the room are found")
    XCTAssertGreaterThan(prepared.labels.boxes.count, above.count, "and those on the graph")
  }

  /// The thumbnail in each look: the picture with room around it for the glow, no taller than the look's button.
  /// Three to one while the title bar has the room, and the size it had before where it's short of it.
  func testTheThumbnailsSizeInEachLook() throws {
    typealias Metrics = RecordingThumbnail.Metrics
    XCTAssertEqual(Metrics.ownWide.picture, NSSize(width: 66, height: 22), "three to one")
    XCTAssertEqual(Metrics.ownWide.canvas, NSSize(width: 76, height: 22), "as tall as the own look's 22-point items")
    XCTAssertEqual(Metrics.glassWide.picture, NSSize(width: 84, height: 28), "three to one")
    XCTAssertEqual(Metrics.glassWide.canvas, NSSize(width: 94, height: 36), "as tall as the system's segments")
    XCTAssertEqual(Metrics.own.picture, NSSize(width: 27, height: 18))
    XCTAssertEqual(Metrics.own.canvas, NSSize(width: 37, height: 22))
    XCTAssertEqual(Metrics.glass.canvas, NSSize(width: 37, height: 26))
    XCTAssertEqual(Metrics.glassSmall.picture, NSSize(width: 18, height: 12), "short of room, in glass")
    // A glass segment is as wide as the picture and its own padding: the glow's room adds nothing.
    func segment(_ metrics: Metrics) -> CGFloat {
      let control = NSSegmentedControl(
        images: [RecordingThumbnail.image(frame: nil, metrics: metrics)], trackingMode: .momentary, target: nil, action: nil)
      control.segmentDistribution = .fit
      return control.fittingSize.width
    }
    XCTAssertEqual(segment(.glass) - segment(.glassSmall), 9, accuracy: 0.5, "9 points narrower, as the picture is")
    // A test's segments are shorter than macOS 26's 36 points, so the wide picture is fitted to their height here.
    XCTAssertGreaterThanOrEqual(segment(.glassWide) - segment(.glass), 45, "wider by the picture alone")
    XCTAssertLessThanOrEqual(segment(.glassWide) - segment(.glass), 57.5)
    XCTAssertLessThan(segment(.glass), 27 + 14, "no wider than the picture and a segment's padding")
    for (glass, wide, narrow) in [(false, Metrics.ownWide, Metrics.own), (true, Metrics.glassWide, Metrics.glass)] {
      ToolbarLook.glass = glass
      XCTAssertEqual(Metrics.current(), wide)
      XCTAssertEqual(Metrics.current(wide: false), narrow)
      XCTAssertEqual(Metrics.current(wide: false, small: true), glass ? .glassSmall : narrow, "smaller in glass alone")
      let button = LastRecordingButton()
      XCTAssertEqual(button.intrinsicContentSize.width, wide.canvas.width, "glass \(glass): wide as it starts")
      button.wide = false
      XCTAssertEqual(button.intrinsicContentSize.width, narrow.canvas.width, "glass \(glass): and narrow")
      for metrics in [wide, narrow] {
        let image = RecordingThumbnail.image(frame: try frame(busy: true), metrics: metrics)
        XCTAssertEqual(image.size, metrics.canvas, "glass \(glass)")
        XCTAssertEqual(image.alignmentRect, metrics.place, "glass \(glass): laid out by the picture, not the glow's room")
        XCTAssertFalse(image.isTemplate, "its own colours, not the toolbar's ink")
        let rep = try XCTUnwrap(
          NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(metrics.canvas.width) * 2, pixelsHigh: Int(metrics.canvas.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = metrics.canvas
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: metrics.canvas))
        NSGraphicsContext.restoreGraphicsState()
        let corner = try XCTUnwrap(rep.colorAt(x: 1, y: 1))
        XCTAssertLessThan(corner.alphaComponent, 0.05, "glass \(glass): clear around the picture, for the glow's room")
        let middle = try XCTUnwrap(rep.colorAt(x: Int(metrics.canvas.width), y: Int(metrics.canvas.height)))
        XCTAssertEqual(middle.alphaComponent, 1, accuracy: 0.01, "glass \(glass): the picture itself")
      }
    }
  }

  /// The analyzer's screen with one yellow trace a pixel wide across the graph and a red row in the waterfall,
  /// at two pixels a pixel as a GIF has it.
  private func screen(scale: Int = 2) -> ThumbnailPicture.Pixels {
    let (width, height) = (480 * scale, 320 * scale)
    var rgba = [UInt8](repeating: 0, count: width * height * 4)
    func set(_ x: Int, _ y: Int, _ r: UInt8, _ g: UInt8, _ b: UInt8) {
      for dy in 0..<scale {
        for dx in 0..<scale {
          let i = ((y * scale + dy) * width + x * scale + dx) * 4
          (rgba[i], rgba[i + 1], rgba[i + 2], rgba[i + 3]) = (r, g, b, 255)
        }
      }
    }
    for x in 30..<480 {
      set(x, 150, 255, 255, 0)  // a trace, one pixel wide
      for y in 240..<311 { set(x, y, 0, 0, 160) }  // the waterfall's blue
      set(x, 250, 255, 40, 0)  // a signal's row in it
    }
    for x in 0..<28 { for y in stride(from: 10, to: 300, by: 3) { set(x, y, 255, 255, 255) } }  // the panel's words
    return ThumbnailPicture.Pixels(width: width, height: height, rgba: rgba)
  }

  /// The picture shows the graph and the top half of the waterfall, and a trace one pixel wide stays a bright
  /// line in it instead of fading into the black around it.
  func testThePictureIsTheGraphAndHalfTheWaterfallItsTracesKept() throws {
    let pixels = screen()
    let crop = try XCTUnwrap(ThumbnailPicture.crop(of: pixels))
    XCTAssertEqual(crop.x, 60, "from the graph's left edge: no panel")
    XCTAssertEqual(crop.width, 900)
    XCTAssertEqual(crop.waterfallTop, 480)
    XCTAssertEqual(crop.height, 480 + (622 - 480) / 2, "down to the middle of the waterfall")
    XCTAssertEqual(crop.graphRows, 480)
    let small = ThumbnailPicture.reduced(pixels, crop: crop, width: 72, height: 24)
    XCTAssertEqual(small.width, 72)
    XCTAssertEqual(small.height, 24)
    func at(_ x: Int, _ y: Int) -> (Int, Int, Int) {
      let i = (y * 72 + x) * 4
      return (Int(small.rgba[i]), Int(small.rgba[i + 1]), Int(small.rgba[i + 2]))
    }
    XCTAssertEqual(ThumbnailPicture.graph(of: pixels, crop: crop).levels.filter { $0 >= BusiestFrame.lit }.count, 450,
      "what stands in the graph: the trace's 450 pixels, at the analyzer's own size")
    // The trace's row: analyzer row 150 of the crop's 275.5 is row 13 of 24.
    for x in [0, 20, 40, 71] {
      XCTAssertTrue(at(x, 13) == (255, 255, 0), "column \(x): the trace at full strength, not an average with black")
      XCTAssertTrue(at(x, 5) == (0, 0, 0), "column \(x): black above it")
    }
    // The waterfall's rows: the signal's red kept over the blue, and plain blue under it.
    XCTAssertTrue(at(30, 21) == (255, 40, 0), "the signal's row in the waterfall")
    XCTAssertTrue(at(30, 23) == (0, 0, 160))
    // No waterfall: the whole graph down to the frequency line. Not the analyzer's screen: no part.
    var plain = pixels
    for i in stride(from: 480 * 960 * 4, to: plain.rgba.count, by: 1) { plain.rgba[i] = 0 }
    let whole = try XCTUnwrap(ThumbnailPicture.crop(of: plain))
    XCTAssertNil(whole.waterfallTop)
    XCTAssertEqual(whole.height, 622)
    XCTAssertNil(ThumbnailPicture.crop(of: ThumbnailPicture.Pixels(width: 96, height: 64, rgba: [UInt8](repeating: 0, count: 96 * 64 * 4))))
    // The button's picture has it at one and at two pixels a point.
    let image = try XCTUnwrap(
      pixels.rgba.withUnsafeBytes { bytes -> CGImage? in
        CGContext(
          data: UnsafeMutableRawPointer(mutating: bytes.baseAddress), width: 960, height: 640, bitsPerComponent: 8,
          bytesPerRow: 960 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
      })
    let reduced = try XCTUnwrap(RecordingThumbnail.reduced(image, to: NSSize(width: 72, height: 24)))
    XCTAssertEqual(reduced.size, NSSize(width: 72, height: 24))
    XCTAssertEqual(reduced.representations.map(\.pixelsWide).sorted(), [72, 144])
    XCTAssertNil(RecordingThumbnail.reduced(try frame(busy: true), to: NSSize(width: 72, height: 24)), "another shape: drawn whole")
  }

  // MARK: The glow

  /// Seven breaths in 14.7 seconds, one curve: up from nothing, never back to nothing between breaths (the dip read as
  /// a flicker), and away after the last top. A glow begun again carries on from its level.
  func testTheGlowBreathesOnceWithNoDip() {
    XCTAssertEqual(ThumbnailGlow.duration(reducedMotion: false), 14.7, accuracy: 1e-9)
    func level(_ t: TimeInterval, from start: CGFloat = 0) -> CGFloat {
      ThumbnailGlow.level(at: t, reducedMotion: false, from: start)
    }
    XCTAssertEqual(level(0), 0)
    XCTAssertLessThan(level(0.05), 0.01, "eased: slow as it begins")
    for k in 0..<7 {
      XCTAssertEqual(level(2.1 * Double(k) + 1.05), 1, accuracy: 1e-6, "breath \(k + 1): full at its middle")
    }
    for k in 1..<7 { XCTAssertEqual(level(2.1 * Double(k)), 0.4, accuracy: 1e-6, "the low between breaths") }
    XCTAssertGreaterThan(level(14.6), 0, "fading")
    XCTAssertLessThan(level(14.68), 0.01, "to nothing at its end")
    XCTAssertEqual(level(14.7), 0, "over")
    // Smooth: no step between two moments 1/30 s apart larger than the breathing's own steepest, and never below the
    // low once up until the fade.
    var before = level(0)
    for k in 1...441 {
      let now = level(Double(k) / 30)
      XCTAssertLessThan(abs(now - before), 0.1, "\(k)")
      if Double(k) / 30 > 1.05, Double(k) / 30 < 13.65 { XCTAssertGreaterThanOrEqual(now, 0.4 - 1e-9, "\(k)") }
      before = now
    }
    // Begun again from a glow at 0.7: from there, up to the first top, no dip.
    XCTAssertEqual(level(0, from: 0.7), 0.7, accuracy: 1e-9)
    var risen: CGFloat = 0.7
    for k in 1...31 {
      XCTAssertGreaterThanOrEqual(level(Double(k) / 30, from: 0.7), risen, "up only from where it was, \(k)")
      risen = level(Double(k) / 30, from: 0.7)
    }
    XCTAssertEqual(level(1.05, from: 0.7), 1, accuracy: 1e-6)
    // With Reduce Motion: up once, held, and away, in the same time.
    XCTAssertEqual(ThumbnailGlow.duration(reducedMotion: true), 14.7, accuracy: 1e-9)
    func still(_ t: TimeInterval) -> CGFloat { ThumbnailGlow.level(at: t, reducedMotion: true) }
    before = 0
    for k in 1...100 {
      XCTAssertGreaterThanOrEqual(still(Double(k) / 100), before, "up only, \(k)")
      before = still(Double(k) / 100)
    }
    for k in 100...1070 { XCTAssertEqual(still(Double(k) / 100), 1, accuracy: 1e-6, "held, \(k)") }
    before = 1
    for k in 1071...1469 {
      XCTAssertLessThanOrEqual(still(Double(k) / 100), before, "down only, \(k)")
      before = still(Double(k) / 100)
    }
    XCTAssertEqual(still(14.7), 0)
  }

  /// The black above the screen in the picture, clear of the edge's line: a point in the smallest picture, two in the
  /// narrow one, three in the wide one, so a label at the screen's top never meets the edge.
  func testTheBlackAboveTheScreenIsClearOfTheEdge() throws {
    let looks: [(RecordingThumbnail.Metrics, CGFloat)] = [
      (.glassSmall, 1), (.own, 2), (.glass, 2), (.ownWide, 3), (.glassWide, 3),
    ]
    for (metrics, clear) in looks {
      XCTAssertGreaterThanOrEqual(metrics.clearTop, clear, "\(metrics.picture)")
      // Drawn at two pixels a point: the screen white, the rows under the edge's line black, then the screen.
      let white = NSImage(size: metrics.screen, flipped: false) { rect in
        NSColor.white.setFill()
        rect.fill()
        return true
      }
      let image = RecordingThumbnail.image(frame: nil, reduced: white, metrics: metrics)
      let (w, h) = (Int(metrics.canvas.width * 2), Int(metrics.canvas.height * 2))
      let rep = try XCTUnwrap(
        NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
          isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
      rep.size = metrics.canvas
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
      image.draw(in: NSRect(origin: .zero, size: metrics.canvas))
      NSGraphicsContext.restoreGraphicsState()
      let x = w / 2
      let edgeBottom = Int((metrics.margin.height + RecordingThumbnail.Metrics.edge) * 2)  // rows from the top
      for y in edgeBottom..<(edgeBottom + Int(clear * 2)) {
        let pixel = try XCTUnwrap(rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
        XCTAssertLessThan(pixel.brightnessComponent, 0.05, "\(metrics.picture): row \(y) black")
      }
      let screenTop = Int((metrics.margin.height + metrics.top) * 2)
      let pixel = try XCTUnwrap(rep.colorAt(x: x, y: screenTop + 1)?.usingColorSpace(.deviceRGB))
      XCTAssertGreaterThan(pixel.brightnessComponent, 0.9, "\(metrics.picture): the screen under it")
    }
  }

  private func button(glass: Bool, reducedMotion: Bool = false) throws -> LastRecordingButton {
    ToolbarLook.glass = glass
    let button = LastRecordingButton()
    button.appearance = NSAppearance(named: .darkAqua)
    button.picture = try frame(busy: true)
    button.uptime = { [unowned self] in self.clock }
    button.reducesMotion = { reducedMotion }
    return button
  }

  private func drawn(_ button: LastRecordingButton) throws -> Data {
    try XCTUnwrap(button.image?.tiffRepresentation)
  }

  /// While the toolbar measures, the button takes each size asked without making its picture again, and is drawn
  /// once as measuring ends (1.8.0: the picture made at every step's size hung the app recording in Liquid Glass).
  func testMeasuringMakesNoPicture() throws {
    let button = try button(glass: true)
    let made = button.picturesMade
    let wideSize = button.intrinsicContentSize
    button.measuring = true
    for _ in 0..<20 {
      button.small.toggle()
      button.wide.toggle()
      XCTAssertNotEqual(button.intrinsicContentSize, wideSize, "its size follows")
      button.small.toggle()
      button.wide.toggle()
    }
    button.small = true
    XCTAssertEqual(button.picturesMade, made, "no picture made while measuring")
    button.measuring = false
    XCTAssertLessThanOrEqual(button.picturesMade, made + 1, "one, as measuring ends")
    XCTAssertEqual(button.image?.size, button.metrics.canvas, "drawn at the size it ended at")
  }

  /// In both looks the border glows as time goes, on a layer over the picture that Core Animation takes through the
  /// breaths, so nothing the main thread does holds it: the glow begins as it's asked for and lasts 14.7 seconds, read
  /// back from its animation, and the picture isn't drawn again for it. After 14.7 seconds the button is as it was,
  /// with nothing left running. Its size never changes. Asked for again, the glow begins again from where it is.
  func testTheButtonGlowsAndEndsAsItWas() throws {
    for glass in [false, true] {
      let name = glass ? "glass" : "own"
      let button = try button(glass: glass)
      let before = try drawn(button)
      let size = button.intrinsicContentSize
      XCTAssertFalse(button.glowing)
      XCTAssertNil(button.glowView)
      let asked = CACurrentMediaTime()
      button.drawAttention()
      XCTAssertTrue(button.glowing, name)
      let layer = try XCTUnwrap(button.glowView?.layer, name)
      let animation = try XCTUnwrap(layer.animation(forKey: LastRecordingButton.glowKey) as? CAKeyframeAnimation, name)
      XCTAssertEqual(animation.keyPath, "opacity")
      XCTAssertEqual(animation.duration, 14.7, accuracy: 1e-9, "\(name): 14.7 seconds")
      XCTAssertEqual(layer.convertTime(animation.beginTime, to: nil), asked, accuracy: 0.5, "\(name): from when asked")
      let values = try XCTUnwrap(animation.values as? [NSNumber]).map(\.doubleValue)
      XCTAssertEqual(values.first ?? -1, 0, accuracy: 1e-6, "\(name): from no glow")
      XCTAssertEqual(values.max() ?? 0, 1, accuracy: 1e-3, "\(name): to its fullest")
      XCTAssertEqual(values.last ?? -1, 0, accuracy: 1e-6, "\(name): to none")
      XCTAssertEqual(layer.opacity, 0, "\(name): none once the animation is over")
      XCTAssertNotNil(layer.contents, "\(name): the ring")
      XCTAssertEqual(button.glowView?.frame.size, button.metrics.canvas, "\(name): over the picture")
      for (seconds, level) in [(1.05, 1.0), (2.1, 0.4), (3.15, 1), (4.2, 0.4)] {
        clock = 500 + seconds
        button.glowOn()
        XCTAssertEqual(Double(button.glowLevel), level, accuracy: 1e-6, "\(name) at \(seconds) s")
        XCTAssertEqual(try drawn(button), before, "\(name) at \(seconds) s: the picture isn't drawn again")
        XCTAssertEqual(button.intrinsicContentSize, size, "\(name): the button's size never changes")
      }
      clock = 502
      button.glowOn()
      let level = button.glowLevel
      button.drawAttention()
      let again = try XCTUnwrap(button.glowView?.layer?.animation(forKey: LastRecordingButton.glowKey) as? CAKeyframeAnimation)
      XCTAssertEqual(
        try XCTUnwrap(again.values?.first as? NSNumber).doubleValue, Double(level), accuracy: 1e-6,
        "\(name): begun again from where it was, no dip")
      button.glowOn()
      XCTAssertEqual(button.glowLevel, level, accuracy: 1e-6, "\(name): begun again from where it was, no dip")
      clock = 503.05
      button.glowOn()
      XCTAssertEqual(button.glowLevel, 1, accuracy: 1e-6, "\(name): begun again")
      clock = 502 + 14.69
      button.glowOn()
      XCTAssertTrue(button.glowing, "\(name): still going just before 14.7 s")
      clock = 502 + 14.71
      button.glowOn()
      XCTAssertFalse(button.glowing, "\(name): over after 14.7 s")
      XCTAssertEqual(button.glowLevel, 0)
      XCTAssertNil(button.glowView, "\(name): its layer gone")
      XCTAssertEqual(try drawn(button), before, "\(name): exactly as it was")
      clock = 500
    }
  }

  /// A press on it, or its action sent, ends the glow at once. While a GIF is made or the recording opens, no glow
  /// begins. With Reduce Motion the glow holds and fades.
  func testAPressEndsTheGlow() throws {
    for glass in [false, true] {
      let name = glass ? "glass" : "own"
      let button = try button(glass: glass)
      let before = try drawn(button)
      button.drawAttention()
      clock = 501.05
      button.glowOn()
      XCTAssertEqual(button.glowLevel, 1, accuracy: 1e-6, name)
      _ = button.sendAction(nil, to: nil)
      XCTAssertFalse(button.glowing, "\(name): ended by its press")
      XCTAssertNil(button.glowView, "\(name): its layer gone")
      XCTAssertEqual(try drawn(button), before, "\(name): as it was at once")
      clock = 500
      button.drawAttention()
      button.shows = .opening
      XCTAssertFalse(button.glowing, "\(name): no glow while the recording opens")
      button.shows = .busy("Saving…")
      button.drawAttention()
      XCTAssertFalse(button.glowing, "\(name): none while a GIF is made")
      button.shows = .picture
      let still = try self.button(glass: glass, reducedMotion: true)
      still.drawAttention()
      var levels: [Double] = []
      for seconds in [0.5, 1, 5, 10.7, 12.7] {
        clock = 500 + seconds
        still.glowOn()
        levels.append((Double(still.glowLevel) * 1000).rounded() / 1000)
      }
      XCTAssertEqual(levels, [0.5, 1, 1, 1, 0.5], "\(name): with Reduce Motion, up, held and away")
      clock = 514.71
      still.glowOn()
      XCTAssertFalse(still.glowing)
      clock = 500
    }
  }

  /// While a GIF is saved its words take the old picture's place, as large as it at every size, in both looks, and
  /// where they don't fit the Mac's spinner turns there: in macOS 26's look a segment showed the old picture beside
  /// the words, and words of their own width changed the toolbar's fit. The picture is back once the GIF is written.
  func testSavingTakesThePicturesPlace() throws {
    for glass in [false, true] {
      let name = glass ? "glass" : "own"
      let button = try button(glass: glass)
      let segments = GlassSegments([button])
      for (wide, small) in [(true, false), (false, false), (false, true)] {
        button.wide = wide
        button.small = small
        button.shows = .picture
        segments.sync()
        let picture = try XCTUnwrap(button.image)
        let size = button.intrinsicContentSize
        button.shows = .busy("Saving…")
        segments.sync()
        let shown = try XCTUnwrap(button.image)
        let place = "\(name) wide \(wide) small \(small)"
        XCTAssertFalse(shown === picture, "\(place): the old picture gone")
        XCTAssertEqual(shown.size, picture.size, "\(place): as large as the picture")
        XCTAssertEqual(shown.alignmentRect, picture.alignmentRect, place)
        XCTAssertEqual(button.intrinsicContentSize, size, "\(place): the toolbar fits as with the picture")
        XCTAssertEqual(segments.label(forSegment: 0), "", "\(place): no words beside it")
        XCTAssertEqual(shown.accessibilityDescription, "Saving…", place)
        let words = LastRecordingButton.words("Saving…", button.metrics)
        XCTAssertEqual(words != nil, wide, "\(place): the words where they fit, else the spinner")
        if words == nil {
          button.spin()
          XCTAssertFalse(button.image === shown, "\(place): the spinner turns")
          XCTAssertEqual(button.image?.size, picture.size, place)
        }
      }
      let busy = button.image
      button.shows = .picture
      XCTAssertFalse(button.image === busy, "\(name): the picture back once the GIF is written")
    }
  }

  // MARK: Its tooltip and its menu

  /// The tooltip while the recording is being opened. The button itself has none any more: the pointer brings up
  /// its preview (`RecordingPreviewTests`).
  func testTheTooltipWhileItOpens() {
    let home = FileManager.default.homeDirectoryForCurrentUser
    let url = home.appendingPathComponent("Desktop/Recordings/tinySA 2026-12-11 at 14.20.05.gif")
    XCTAssertEqual(
      AppDelegate.openingRecordingTip(url, viewer: "Safari").components(separatedBy: "\n"),
      ["Opening in Safari", "tinySA 2026-12-11 at 14.20.05.gif", "~/Desktop/Recordings"])
  }

  /// The preview's first hint, the menu's first item and what a click does name one app, from one place
  /// (`LastRecordingOpener.viewer`): whatever the Mac opens the recording in.
  func testTheTooltipAndTheMenuNameTheAppAClickOpens() {
    let preview = (url: URL(fileURLWithPath: "/System/Applications/Preview.app"), id: "com.apple.Preview" as String?)
    let player = (url: URL(fileURLWithPath: "/Applications/GIF Player.app"), id: "com.example.gifplayer" as String?)
    let recording = URL(fileURLWithPath: "/tmp/recording.gif")
    final class Target: NSObject {
      @objc func act(_ sender: Any?) {}
    }
    let target = Target()
    for (gifApp, browser, name) in [
      (preview, URL(fileURLWithPath: "/Applications/Google Chrome.app") as URL?, "Chrome"),
      (preview, URL(fileURLWithPath: "/Applications/Safari.app"), "Safari"),
      (player, URL(fileURLWithPath: "/Applications/Safari.app"), "GIF Player"),
      (preview, nil, "Preview"),
    ] {
      let app = LastRecordingOpener.viewer(gifApp: gifApp, browser: browser)
      let viewer = app.map(RecordingMenu.name(ofApp:))
      XCTAssertEqual(viewer, name)
      XCTAssertEqual(RecordingPreview.hints(viewer: viewer).first?.does, "Opens in \(name)")
      let menu = RecordingMenu.menu(viewer: viewer, target: target) { _ in #selector(Target.act(_:)) }
      XCTAssertEqual(menu.items.first?.title, "Open in \(name)", "the menu's first item names the same app")
    }
    // On this Mac, whatever it has: the same name in both, from the opener's own choice.
    let here = LastRecordingOpener.viewer(for: recording)
    let hint = RecordingPreview.hints(viewer: here?.name).first?.does
    let menu = RecordingMenu.menu(viewer: here?.name, target: target) { _ in #selector(Target.act(_:)) }
    if let here {
      XCTAssertEqual(hint, "Opens in \(here.name)")
      XCTAssertEqual(menu.items.first?.title, "Open in \(here.name)")
    } else {
      XCTAssertEqual(menu.items.first?.title, "Open")
    }
  }

  /// The menu's items in their order, in Title Case.
  func testTheMenusItemsAndOrder() {
    XCTAssertEqual(
      RecordingMenu.items,
      [.openInViewer, .showInFinder, .separator, .copyFileName, .copyFullPath, .separator, .copyAnimatedGIF])
    XCTAssertEqual(RecordingMenu.name(ofApp: URL(fileURLWithPath: "/Applications/Google Chrome.app")), "Chrome")
    XCTAssertEqual(RecordingMenu.name(ofApp: URL(fileURLWithPath: "/Applications/Safari.app")), "Safari")
    XCTAssertEqual(RecordingMenu.name(ofApp: URL(fileURLWithPath: "/Applications/Firefox.app")), "Firefox")
    final class Target: NSObject {
      @objc func act(_ sender: Any?) {}
    }
    let target = Target()
    let menu = RecordingMenu.menu(viewer: "Chrome", target: target) { _ in #selector(Target.act(_:)) }
    XCTAssertEqual(
      menu.items.map { $0.isSeparatorItem ? "-" : $0.title },
      ["Open in Chrome", "Show in Finder", "-", "Copy File Name", "Copy Full Path", "-", "Copy Animated GIF"])
    XCTAssertTrue(menu.items.filter { !$0.isSeparatorItem }.allSatisfy { $0.isEnabled && $0.target === target })
    let none = RecordingMenu.menu(viewer: nil, target: target) { _ in #selector(Target.act(_:)) }
    XCTAssertEqual(none.items.first?.title, "Open", "no app known: the Mac decides")
    XCTAssertEqual(none.items.count, 7)
  }

  /// Copy Animated GIF puts the GIF on the pasteboard as a file and as GIF data.
  func testCopyAnimatedGIF() throws {
    let url = try gif([false, true, false])
    let data = try Data(contentsOf: url)
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("tinysa-screen-test-\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }
    RecordingMenu.copyAnimated(url, data: data, to: pasteboard)
    XCTAssertEqual(pasteboard.data(forType: NSPasteboard.PasteboardType("com.compuserve.gif")), data)
    XCTAssertEqual(pasteboard.string(forType: .fileURL), url.absoluteString)
    XCTAssertEqual((pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])?.first?.path, url.path)
  }

  // MARK: Its place in the toolbar

  /// In both looks it's in Replay and Record's group, there only once there's a recording: an item after Record in
  /// the app's own look, 2 points from it, and a segment of their platter in macOS 26's.
  func testItsPlaceInTheToolbar() throws {
    let group = try XCTUnwrap(ToolbarPlan.platter(named: .replay))
    XCTAssertEqual(group.map(\.id), [.replay, .record, .lastGIF])
    XCTAssertEqual(group.map(\.optional), [false, false, true])
    XCTAssertFalse(ToolbarPlan.items(glass: true, showing: [.lastGIF]).contains(.lastGIF), "glass: a segment, no item of its own")
    XCTAssertEqual(
      ToolbarPlan.items(glass: true, showing: [.lastGIF]), ToolbarPlan.items(glass: true), "glass: the same platters")
    let own = ToolbarPlan.items(glass: false, showing: [.lastGIF])
    let at = try XCTUnwrap(own.firstIndex(of: .lastGIF))
    XCTAssertEqual(Array(own[(at - 2)...at]), [.record, ToolbarPlan.gap(before: .lastGIF), .lastGIF])
    XCTAssertEqual(ToolbarPlan.gapWidth(ToolbarPlan.gap(before: .lastGIF), narrow: false), 2)
    XCTAssertFalse(ToolbarPlan.items(glass: false).contains(.lastGIF), "not before there's a recording")
  }

  // MARK: One picture for a recording

  /// A recording is read once however often it's asked for, off the main thread, and the button gets one picture for
  /// it: none stands in for it meanwhile. The same recording again is ready at once. Written again, it's read again,
  /// and a read of before that comes late is dropped.
  func testARecordingIsReadOnceAndPicturedOnce() throws {
    let button = LastRecordingButton()
    let reader = LastRecordingReader()
    var reads: [(url: URL, done: @MainActor (RecordingPicture.Read?) -> Void)] = []
    reader.read = { url, _, done in reads.append((url, done)) }
    reader.got = { url, read in if let read { button.show(read) } }
    let url = URL(fileURLWithPath: "/tmp/tinySA 2026-12-14 at 10.00.00.gif")
    let stamp = Date(timeIntervalSince1970: 1000)
    var thens = 0
    XCTAssertFalse(reader.ready(url, stamp: stamp, sizes: []) { thens += 1 })
    XCTAssertFalse(reader.ready(url, stamp: stamp, sizes: []) { thens += 1 }, "asked again while it's read")
    XCTAssertEqual(reads.count, 1, "read once")
    XCTAssertEqual(button.picturesShown, 0, "no picture stands in for it meanwhile")
    let (frame, otherFrame) = (try frame(busy: true), try self.frame(busy: false))
    func read(_ url: URL, _ frame: CGImage) -> RecordingPicture.Read {
      .init(url: url, frame: frame, index: 3, count: 9, prepared: nil, small: [:], recorded: nil)
    }
    reads[0].done(read(url, frame))
    XCTAssertEqual(button.picturesShown, 1, "one picture")
    XCTAssertTrue(button.picture === frame)
    XCTAssertEqual(thens, 1, "told once, the latest asked")
    XCTAssertTrue(reader.ready(url, stamp: stamp, sizes: []) { thens += 1 }, "ready at once")
    XCTAssertEqual(reads.count, 1)
    // Written again under the same name: read again. A read that comes late, of before that, is dropped.
    XCTAssertFalse(reader.ready(url, stamp: stamp.addingTimeInterval(60), sizes: []) {})
    XCTAssertEqual(reads.count, 2)
    let other = URL(fileURLWithPath: "/tmp/tinySA 2026-12-14 at 10.05.00.gif")
    XCTAssertFalse(reader.ready(other, stamp: stamp, sizes: []) {})
    reads[1].done(read(url, frame))
    XCTAssertEqual(button.picturesShown, 1, "the read of before dropped")
    reads[2].done(read(other, otherFrame))
    XCTAssertEqual(button.picturesShown, 2)
    XCTAssertEqual(reader.shown?.url, other)
  }

  /// A recording read off the main thread comes with its picture made small for every size the button takes in the
  /// look, so the button makes none on the main thread as its size changes, and its labels are found once.
  func testAReadRecordingMakesNoPictureOnTheMainThread() throws {
    let pixels = screen()
    let image = try XCTUnwrap(
      pixels.rgba.withUnsafeBytes { bytes -> CGImage? in
        CGContext(
          data: UnsafeMutableRawPointer(mutating: bytes.baseAddress), width: 960, height: 640, bitsPerComponent: 8,
          bytesPerRow: 960 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
      })
    for glass in [false, true] {
      ToolbarLook.glass = glass
      let prepared = try XCTUnwrap(RecordingPicture.prepared(image))
      var small: [String: NSImage] = [:]
      for size in RecordingThumbnail.sizes {
        small[RecordingThumbnail.key(size)] = try XCTUnwrap(RecordingThumbnail.reduced(prepared, to: size))
      }
      let button = LastRecordingButton()
      button.show(.init(url: URL(fileURLWithPath: "/tmp/a.gif"), frame: image, index: 0, count: 1, prepared: prepared, small: small, recorded: nil))
      for _ in 0..<3 {
        button.wide.toggle()
        if glass { button.small.toggle() }
      }
      XCTAssertEqual(button.picturesMade, 0, "glass \(glass): every size came with the recording")
      XCTAssertEqual(button.picturesShown, 1)
    }
    ToolbarLook.glass = false
  }
}
