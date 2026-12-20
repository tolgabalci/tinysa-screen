import AppKit
import ImageIO
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// Light GIFs and screenshots (`GIFOptions.theme`): the light window's colours on its plain sheet, the same GIF
/// otherwise, and what reads a saved GIF back by its colours reads a light one as it does a dark one.
final class LightGIFTests: XCTestCase {
  private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

  private func screen(_ name: String) throws -> Snapshot {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let url = root.appendingPathComponent("TinySAKitTests/Fixtures/\(name).png")
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    return try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))))
  }

  private func options(_ theme: PictureTheme, strip: Bool = true, peaks: PeakLook.Readouts = .labels) -> GIFOptions {
    var options = GIFOptions(
      scale: 1, showsDate: strip, showsTime: strip, showsElapsed: strip, showsProgress: strip, showsSpeed: strip,
      pauseAtEnd: 2, speed: 2, framesPerSecond: 2, peaks: PeakLook(readouts: peaks, wash: Preferences.gifLook(.labels).wash),
      locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "UTC")!)
    options.theme = theme
    return options
  }

  /// A few seconds of a real 915 MHz band, a burst in it, its peaks held.
  private func clip() throws -> Clip {
    let (quiet, burst) = (try screen("screen-915"), try screen("screen-915-burst"))
    let hold = PeakHold(readsLabels: false)
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    var peaks: [PeakMoment] = []
    var frames: [RecordedFrame] = []
    for k in 0..<12 {
      let (screen, time) = (k < 4 ? quiet : burst, start.addingTimeInterval(Double(k) * 0.5))
      hold.add(screen, at: time, labels: scale)
      peaks.append(PeakMoment(time: time, state: hold.state))
      frames.append(RecordedFrame(screen, at: time))
    }
    return try XCTUnwrap(Clip(frames: frames, from: start, to: start.addingTimeInterval(6), peaks: peaks))
  }

  private func rgb(_ pixel: UInt32) -> [Int] { [Int(pixel & 0xFF), Int(pixel >> 8 & 0xFF), Int(pixel >> 16 & 0xFF)] }

  /// The analyzer's screen in a light GIF is the light window's picture over its plain sheet, a menu and a keypad too, to
  /// a level of 255 for the rounding.
  func testTheLightPictureIsTheLightWindowsOnItsSheet() throws {
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    for name in ["screen-915-burst", "screen-915-markers-trace2", "screen-menu-trace", "screen-keypad-center", "screen-generator-form"] {
      let screen = try screen(name)
      var plain = GIFOptions(showsDate: false, showsTime: false)
      plain.theme = .light
      let made = GIF.still(screen, at: start, options: plain)
      let window = try XCTUnwrap(
        WindowPicture().picture(
          try XCTUnwrap(screen.image()), in: space, clear: true, floor: Frost.blackFloor, light: true))
      let data = try XCTUnwrap(window.dataProvider?.data as Data?)
      var furthest = 0
      for (i, pixel) in made.pixels.enumerated() {
        let alpha = Int(data[i * 4 + 3])
        for (k, value) in rgb(pixel).enumerated() {
          furthest = max(furthest, abs(value - Int(data[i * 4 + 2 - k]) - (237 * (255 - alpha) + 127) / 255))
        }
      }
      XCTAssertLessThanOrEqual(furthest, 1, name)
    }
  }

  /// Light or dark, the same GIF of the same recording: its size, its pictures and their times, each label where it was.
  /// Dark is the analyzer's own pixels. Light has the sheet where the dark one is black, and room in its 256 colours.
  func testALightGIFIsTheDarkOneInOtherColours() throws {
    let clip = try clip()
    for peaks in [PeakLook.Readouts.labels, .box] {
      let dark = try XCTUnwrap(GIF.make(clip, options: options(.dark, peaks: peaks)))
      let light = try XCTUnwrap(GIF.make(clip, options: options(.light, peaks: peaks)))
      XCTAssertEqual([light.width, light.height, light.images], [dark.width, dark.height, dark.images])
      XCTAssertEqual(light.duration, dark.duration)
      guard peaks == .labels else { continue }
      let (a, b) = (try pictures(dark.data), try pictures(light.data))
      var colours = Set<UInt32>()
      XCTAssertEqual(a.count, b.count)
      for (k, (one, other)) in zip(a, b).enumerated() {
        // The strip's own ground, and the graph's wherever nothing is drawn.
        XCTAssertEqual(rgb(other.pixels.last!), [237, 237, 237], "\(peaks) \(k)")
        let black = one.pixels.indices.filter { rgb(one.pixels[$0]) == [0, 0, 0] && $0 < 480 * 180 }
        let sheet = black.filter { rgb(other.pixels[$0]) == [237, 237, 237] }
        XCTAssertGreaterThan(Double(sheet.count), Double(black.count) * 0.85, "\(peaks) \(k): the rest is under its labels")
        if k % 4 == 0 { colours.formUnion(other.pixels) }
      }
      XCTAssertLessThan(colours.count, 256, "every colour exact, with room in the GIF's")
    }
  }

  /// The strip's words read on every part of it: 4.5 to 1 or more on the sheet, and on the bar played and to come.
  func testTheLightStripReads() {
    let colours = CaptionStrip.Colours.light
    func color(_ pixel: UInt32) -> Contrast.RGB { let c = rgb(pixel); return (Double(c[0]) / 255, Double(c[1]) / 255, Double(c[2]) / 255) }
    for ink in CaptionStrip.Ink.allCases {
      // The end's words, in red, are beside the bar, never on it.
      for ground in ink == .red ? [colours.ground] : [colours.ground, colours.track, colours.filled] {
        XCTAssertGreaterThanOrEqual(Contrast.ratio(color(colours[ink]), color(ground)), 4.5, "\(ink) on \(rgb(ground))")
      }
    }
    XCTAssertGreaterThan(Contrast.ratio(color(colours.filled), color(colours.track)), 1.2)
  }

  /// The labels' edges and arrows are mixed as AppKit mixes two colours, so the window's are to the digit what they were
  /// before a GIF had them too.
  func testTheWindowsEdgesAreMixedAsAppKitDoes() throws {
    let sheet = Frost.lightSheet
    for named in ThemeColor.allCases.compactMap(\.fixed) + PeakColor.fixed.map(\.color) {
      let own = try XCTUnwrap(named.usingColorSpace(.sRGB))
      let mark = LabelLook.light.mark(own)
      let opacity = mark.opacity / 0.75
      guard opacity < 0.99 else { continue }
      let seen = try XCTUnwrap(sheet.blended(withFraction: opacity, of: own)?.usingColorSpace(.sRGB))
      XCTAssertEqual(mark.arrowColor.redComponent, seen.redComponent, accuracy: 1e-5)
      XCTAssertEqual(mark.arrowColor.greenComponent, seen.greenComponent, accuracy: 1e-5)
      XCTAssertEqual(mark.arrowColor.blueComponent, seen.blueComponent, accuracy: 1e-5)
    }
  }

  /// Last recording reads a light GIF as it reads the dark one: the same frame stands for it, the same part of it, the
  /// same labels found, and its small picture is light.
  func testLastRecordingReadsALightGIF() throws {
    let clip = try clip()
    func read(_ theme: PictureTheme) throws -> (index: Int, prepared: RecordingPicture.Prepared, small: NSImage) {
      let gif = try XCTUnwrap(GIF.make(clip, options: options(theme)))
      let source = try XCTUnwrap(CGImageSourceCreateWithData(gif.data as CFData, nil))
      let index = try XCTUnwrap(RecordingPicture.looked(source)?.tally.index)
      let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, index, nil))
      XCTAssertEqual(RecordingPicture.screen(of: image).height, gif.labelRoom + 320)
      let prepared = try XCTUnwrap(RecordingPicture.prepared(image))
      return (index, prepared, try XCTUnwrap(RecordingThumbnail.reduced(prepared, to: NSSize(width: 66, height: 18))))
    }
    let (dark, light) = (try read(.dark), try read(.light))
    XCTAssertEqual(light.index, dark.index)
    XCTAssertEqual(light.prepared.crop, dark.prepared.crop)
    XCTAssertNotNil(dark.prepared.crop.waterfallTop)
    XCTAssertFalse(dark.prepared.labels.boxes.isEmpty)
    XCTAssertEqual(light.prepared.labels.boxes, dark.prepared.labels.boxes)
    func mean(_ image: NSImage) throws -> Double {
      let rep = try XCTUnwrap(image.representations.first as? NSBitmapImageRep)
      let pixels = try XCTUnwrap(RecordingPicture.pixels(try XCTUnwrap(rep.cgImage)))
      return Double(pixels.rgba.enumerated().reduce(0) { $1.offset % 4 == 3 ? $0 : $0 + Int($1.element) }) / Double(pixels.rgba.count * 3 / 4)
    }
    XCTAssertLessThan(try mean(dark.small), 110)
    XCTAssertGreaterThan(try mean(light.small), 160)
  }

  // MARK: Which one it is

  /// The default follows the window: light while it's light. Settings can have either always, and the editor's choice is
  /// for the GIF at hand, never kept.
  func testTheDefaultFollowsTheWindowAndTheEditorsChoiceIsntKept() throws {
    let suite = "tinysa-screen-tests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let asked = GIFTheme.windowIsLight
    defer { GIFTheme.windowIsLight = asked }
    for light in [false, true] {
      GIFTheme.windowIsLight = { light }
      defaults.removeObject(forKey: Preferences.Key.gifTheme)
      XCTAssertEqual(Preferences.pictureTheme(in: defaults), light ? .light : .dark)
      for choice in [GIFTheme.light, .dark] {
        defaults.set(choice.rawValue, forKey: Preferences.Key.gifTheme)
        XCTAssertEqual(Preferences.pictureTheme(in: defaults), choice == .light ? .light : .dark)
      }
    }
    defaults.removeObject(forKey: Preferences.Key.gifTheme)
    var choices = GIFChoices.kept(in: defaults)
    XCTAssertEqual(choices.options(hasPeaks: true).theme, .light, "the window's")
    choices.theme = .dark
    XCTAssertEqual(choices.options(hasPeaks: true).theme, .dark)
    choices.keep(in: defaults)
    XCTAssertNil(
      defaults.persistentDomain(forName: suite)?[Preferences.Key.gifTheme], "never written by the editor's choice")
    XCTAssertEqual(GIFChoices.kept(in: defaults).options(hasPeaks: true).theme, .light, "the next GIF is the window's again")
  }

  /// A program's GIFs and pictures are dark whatever the window is, unless the program asks: for light, or for what the
  /// app's own GIFs have now. A light one's labels have their light colours. Any other value is a mistake, named.
  func testAProgramsPicturesAreDarkUnlessItAsks() throws {
    let automation = Automation(session: Session(), isApp: false, version: "test")
    let (dark, light) = (PeakLook(readouts: .labels, labelColor: .cyan), PeakLook(readouts: .labels, labelColor: .orange))
    for window in PictureTheme.allCases {
      automation.peakSettings = { .init(window: 60, count: 5, look: dark, theme: window, lightLook: light) }
      for (asked, used) in [(nil, .dark), ("dark", .dark), ("light", .light), ("window", window)] as [(String?, PictureTheme)] {
        var request = ControlRequest(command: "record", seconds: 5, output: "/tmp/a.gif")
        request.theme = asked
        XCTAssertNil(request.problem())
        var options = Automation.gifOptions(request)
        options.peaks = dark
        automation.setTheme(&options, for: request)
        XCTAssertEqual(options.theme, used, "\(asked ?? "none") with the app's \(window)")
        XCTAssertEqual(options.peaks, used == .light ? light : dark)
      }
    }
    var wrong = ControlRequest(command: "screenshot", output: "/tmp/a.png")
    wrong.theme = "white"
    XCTAssertEqual(wrong.problem()?.field, "theme")
    XCTAssertEqual(wrong.problem()?.message, "light, dark or window")
    guard case .failure(let reply) = ControlRequest.parse(#"{"command":"screenshot","theme":true}"#) else {
      return XCTFail("a theme is text")
    }
    XCTAssertEqual(reply.error, "theme: should be light, dark or window")
    var peaks = ControlRequest(command: "peaks", seconds: 5)
    peaks.theme = "light"
    XCTAssertEqual(peaks.problem()?.field, "theme", "goes with its picture")
    peaks.output = "/tmp/a.png"
    XCTAssertNil(peaks.problem())
    XCTAssertTrue(Automation.features.contains("picture-theme"))
  }

  /// `window` for a program, which is asked with no window to look at: each theme of Settings › Appearance, with the Mac
  /// light and dark and in Liquid Glass, then Settings › GIFs › Theme over it, as the app's own GIFs go by them.
  func testTheWindowsThemeForAProgramGoesByTheSettings() throws {
    let suite = "tinysa-screen-tests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    func now(glass: Bool = false, macIsLight: Bool) -> PictureTheme {
      Preferences.programTheme(in: defaults, glass: glass, macIsLight: macIsLight)
    }
    for mac in [false, true] {
      for (theme, light) in [(AppTheme.light, true), (.dark, false), (.auto, mac), (.glass, false)] {
        defaults.set(theme.rawValue, forKey: Preferences.Key.theme)
        XCTAssertEqual(now(macIsLight: mac), light ? .light : .dark, "\(theme), the Mac \(mac ? "light" : "dark")")
        XCTAssertEqual(now(glass: true, macIsLight: mac), .dark, "still in Liquid Glass until it starts again")
      }
      defaults.set(GIFTheme.light.rawValue, forKey: Preferences.Key.gifTheme)
      XCTAssertEqual(now(glass: true, macIsLight: mac), .light)
      defaults.set(GIFTheme.dark.rawValue, forKey: Preferences.Key.gifTheme)
      defaults.set(AppTheme.light.rawValue, forKey: Preferences.Key.theme)
      XCTAssertEqual(now(macIsLight: mac), .dark)
      defaults.removeObject(forKey: Preferences.Key.gifTheme)
    }
  }

  private func pictures(_ gif: Data) throws -> [Snapshot] {
    let source = try XCTUnwrap(CGImageSourceCreateWithData(gif as CFData, nil))
    return (0..<CGImageSourceGetCount(source)).compactMap { CGImageSourceCreateImageAtIndex(source, $0, nil).flatMap { Snapshot($0) } }
  }
}
