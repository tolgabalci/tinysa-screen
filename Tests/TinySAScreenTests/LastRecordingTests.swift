import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The toolbar's Last recording (`LastRecordingButton`): a small picture of the recording's busiest frame, in Replay
/// and Record's group in both looks, its border glowing for 5 seconds as a recording is made, its tooltip, and the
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

  /// The thumbnail in each look: the picture with room around it for the glow, no taller than the look's button,
  /// drawn from the whole frame at the screen's own scale (twice the points on Retina).
  func testTheThumbnailsSizeInEachLook() throws {
    let own = RecordingThumbnail.Metrics.own
    XCTAssertEqual(own.picture, NSSize(width: 27, height: 18))
    XCTAssertEqual(own.canvas, NSSize(width: 37, height: 22), "as tall as the own look's buttons are in the bar")
    XCTAssertEqual(RecordingThumbnail.Metrics.glass.canvas, NSSize(width: 37, height: 26))
    XCTAssertEqual(RecordingThumbnail.Metrics.glassSmall.picture, NSSize(width: 18, height: 12), "short of room, in glass")
    // A glass segment is as wide as the picture and its own padding: the glow's room adds nothing.
    func segment(_ metrics: RecordingThumbnail.Metrics) -> CGFloat {
      let control = NSSegmentedControl(
        images: [RecordingThumbnail.image(frame: nil, metrics: metrics)], trackingMode: .momentary, target: nil, action: nil)
      control.segmentDistribution = .fit
      return control.fittingSize.width
    }
    XCTAssertEqual(segment(.glass) - segment(.glassSmall), 9, accuracy: 0.5, "9 points narrower, as the picture is")
    XCTAssertLessThan(segment(.glass), 27 + 14, "no wider than the picture and a segment's padding")
    for (glass, metrics) in [(false, own), (true, RecordingThumbnail.Metrics.glass)] {
      ToolbarLook.glass = glass
      XCTAssertEqual(RecordingThumbnail.Metrics.current(), metrics)
      XCTAssertEqual(RecordingThumbnail.Metrics.current(small: true), glass ? .glassSmall : metrics, "smaller in glass alone")
      let image = RecordingThumbnail.image(frame: try frame(busy: true))
      XCTAssertEqual(image.size, metrics.canvas, "glass \(glass)")
      XCTAssertEqual(image.alignmentRect, metrics.place, "glass \(glass): laid out by the picture, not the glow's room")
      XCTAssertFalse(image.isTemplate, "its own colours, not the toolbar's ink")
      // Drawn at two pixels a point, its middle is the frame's own pixels, not a blur of a small copy.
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

  // MARK: The glow

  func testTheGlowIsTwoBreathsInFiveSeconds() {
    XCTAssertEqual(ThumbnailGlow.duration(reducedMotion: false), 5, accuracy: 1e-9)
    func level(_ t: TimeInterval) -> CGFloat { ThumbnailGlow.level(at: t, reducedMotion: false) }
    XCTAssertEqual(level(0), 0)
    for breath in 0..<2 {
      let start = 2.5 * Double(breath)
      XCTAssertEqual(level(start + 1.25), 1, accuracy: 1e-6, "breath \(breath + 1): brightest at its middle")
      XCTAssertEqual(level(start + 0.625), 0.5, accuracy: 1e-6, "halfway up")
      XCTAssertEqual(level(start + 1.875), 0.5, accuracy: 1e-6, "halfway down")
      XCTAssertLessThan(level(start + 0.02), 0.001, "from nothing")
      XCTAssertLessThan(level(start + 2.48), 0.001, "and back to it")
      XCTAssertLessThan(level(start + 0.12), 0.03, "eased: slow as it begins")
    }
    XCTAssertEqual(level(5), 0, "over at 5 seconds")
    XCTAssertEqual(level(8), 0)
    for k in 0...500 {
      let now = level(Double(k) / 100)
      XCTAssertTrue(now >= 0 && now <= 1, "\(k): \(now)")
    }
    // With Reduce Motion: up once, held, and away, in the same 5 seconds.
    XCTAssertEqual(ThumbnailGlow.duration(reducedMotion: true), 5, accuracy: 1e-9)
    func still(_ t: TimeInterval) -> CGFloat { ThumbnailGlow.level(at: t, reducedMotion: true) }
    var before: CGFloat = 0
    for k in 1...150 {
      XCTAssertGreaterThanOrEqual(still(Double(k) / 100), before, "up only, \(k)")
      before = still(Double(k) / 100)
    }
    for k in 150...350 { XCTAssertEqual(still(Double(k) / 100), 1, accuracy: 1e-6, "held, \(k)") }
    before = 1
    for k in 351...499 {
      XCTAssertLessThanOrEqual(still(Double(k) / 100), before, "down only, \(k)")
      before = still(Double(k) / 100)
    }
    XCTAssertEqual(still(5), 0)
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

  /// In both looks the border glows as time goes, the button looks different while it does, and after 5 seconds it
  /// is as it was, with nothing left running. Its size never changes. Asked for again, the glow starts over.
  func testTheButtonGlowsAndEndsAsItWas() throws {
    for glass in [false, true] {
      let name = glass ? "glass" : "own"
      let button = try button(glass: glass)
      let before = try drawn(button)
      let size = button.intrinsicContentSize
      XCTAssertFalse(button.glowing)
      button.drawAttention()
      XCTAssertTrue(button.glowing, name)
      for (seconds, level) in [(0.625, 0.5), (1.25, 1), (2.5, 0), (3.75, 1), (4.375, 0.5)] {
        clock = 500 + seconds
        button.glowOn()
        XCTAssertEqual(Double(button.glowLevel), level, accuracy: 1e-6, "\(name) at \(seconds) s")
        if level > 0 { XCTAssertNotEqual(try drawn(button), before, "\(name) at \(seconds) s: it shows") }
        XCTAssertEqual(button.image?.size, RecordingThumbnail.Metrics.current().canvas, "\(name): the same size")
        XCTAssertEqual(button.intrinsicContentSize, size, "\(name): the button's size never changes")
      }
      clock = 502
      button.drawAttention()
      clock = 503.25
      button.glowOn()
      XCTAssertEqual(button.glowLevel, 1, accuracy: 1e-6, "\(name): started over")
      clock = 502 + 4.99
      button.glowOn()
      XCTAssertTrue(button.glowing, "\(name): still going just before 5 s")
      clock = 502 + 5.01
      button.glowOn()
      XCTAssertFalse(button.glowing, "\(name): over after 5 s")
      XCTAssertEqual(button.glowLevel, 0)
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
      clock = 501.25
      button.glowOn()
      XCTAssertEqual(button.glowLevel, 1, accuracy: 1e-6, name)
      _ = button.sendAction(nil, to: nil)
      XCTAssertFalse(button.glowing, "\(name): ended by its press")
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
      for seconds in [0.75, 1.5, 2.5, 3.5, 4.25] {
        clock = 500 + seconds
        still.glowOn()
        levels.append((Double(still.glowLevel) * 1000).rounded() / 1000)
      }
      XCTAssertEqual(levels, [0.5, 1, 1, 1, 0.5], "\(name): with Reduce Motion, up, held and away")
      clock = 505.01
      still.glowOn()
      XCTAssertFalse(still.glowing)
      clock = 500
    }
  }

  // MARK: Its tooltip and its menu

  /// The tooltip, as the toolbar's others are written: the shortcut and what it does, the Option-click and what it
  /// does, the file's name, its folder with the home folder as ~, and the app a click opens it in.
  func testTheTooltipsLines() {
    let home = FileManager.default.homeDirectoryForCurrentUser
    let url = home.appendingPathComponent("Desktop/Recordings/tinySA 2026-12-11 at 14.20.05.gif")
    let lines = AppDelegate.lastRecordingTip(url, viewer: "Chrome").components(separatedBy: "\n")
    XCTAssertEqual(
      lines,
      [
        "⌘O  Opens the last recording", "⌥-click  Shows more options", "tinySA 2026-12-11 at 14.20.05.gif",
        "~/Desktop/Recordings", "Opens in Chrome",
      ])
    XCTAssertEqual(lines[0], Shortcut.tip([(.openLastRecording, "Opens the last recording")], "").components(separatedBy: "\n")[0], "written as the other buttons' shortcut lines are")
    XCTAssertFalse(lines.contains { $0.contains(": ") }, "no colon joins two parts")
    // Outside the home folder the path is whole. With no app known, no last line.
    let other = URL(fileURLWithPath: "/Volumes/Bench/GIFs/run 7.gif")
    XCTAssertEqual(
      AppDelegate.lastRecordingTip(other, viewer: nil).components(separatedBy: "\n"),
      ["⌘O  Opens the last recording", "⌥-click  Shows more options", "run 7.gif", "/Volumes/Bench/GIFs"])
    XCTAssertEqual(
      AppDelegate.openingRecordingTip(url, viewer: "Safari").components(separatedBy: "\n"),
      ["Opening in Safari", "tinySA 2026-12-11 at 14.20.05.gif", "~/Desktop/Recordings"])
  }

  /// The tooltip's last line, the menu's first item and what a click does name one app, from one place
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
      XCTAssertEqual(AppDelegate.lastRecordingTip(recording, viewer: viewer).components(separatedBy: "\n").last, "Opens in \(name)")
      let menu = RecordingMenu.menu(viewer: viewer, target: target) { _ in #selector(Target.act(_:)) }
      XCTAssertEqual(menu.items.first?.title, "Open in \(name)", "the menu's first item names the same app")
    }
    // On this Mac, whatever it has: the same name in both, from the opener's own choice.
    let here = LastRecordingOpener.viewer(for: recording)
    let tip = AppDelegate.lastRecordingTip(recording, viewer: here?.name)
    let menu = RecordingMenu.menu(viewer: here?.name, target: target) { _ in #selector(Target.act(_:)) }
    if let here {
      XCTAssertEqual(tip.components(separatedBy: "\n").last, "Opens in \(here.name)")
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
}
