import AppKit
import Combine
import XCTest

@testable import TinySAScreen
@testable import TinySAKit

/// The pictures of Settings' themes: drawn from the frame and hold that come with the app, the hold kept as text and
/// read back the same.
final class ThemeArtworkTests: XCTestCase {
  func testHoldReadsBackAsSaved() throws {
    let source = try XCTUnwrap(ThemeArtwork.source, "Resources/ThemeArt's frame and hold")
    XCTAssertGreaterThan(source.hold.peaks.count, 3)
    XCTAssertNotNil(source.hold.scale)
    let again = try XCTUnwrap(PeakHold.State(savedText: source.hold.savedText, screen: source.screen))
    XCTAssertEqual(again.savedText, source.hold.savedText)
    XCTAssertEqual(again, source.hold)
  }

  /// A setting changed off the main thread while the main thread waits for that thread, as the session clears a held
  /// level while letting go of the tinySA and the quit waits for it (`session.stop`), once the themes' pictures watch
  /// the settings. Their watch ran on the main queue, which holds the thread that posts until the main thread is free:
  /// in 1.8.1's first builds a quit after Settings › Appearance or the editor's themes waited out its whole 6 s.
  @MainActor
  func testASettingChangedOffTheMainThreadDoesntWaitForIt() {
    ThemeArtwork.shared.refresh()  // watching the settings from here on
    let defaults = Preferences.defaults
    let key = Preferences.Key.attenuationHeld
    defer { defaults.removeObject(forKey: key) }
    let done = DispatchSemaphore(value: 0)
    let began = Date()
    DispatchQueue.global(qos: .userInitiated).async {
      AppDelegate.remember(20, key)  // held, then let go of: as the attenuation hold does as the app quits
      AppDelegate.remember(nil, key)
      done.signal()
    }
    XCTAssertEqual(done.wait(timeout: .now() + 2), .success, "the setting waited for the main thread")
    XCTAssertLessThan(Date().timeIntervalSince(began), 0.5)
  }

  /// The arrows move the ring and choose nothing, so moving past Liquid Glass never offers its restart: Space or
  /// Return chooses the picture the ring is on. Other keys go on.
  @MainActor
  func testArrowsMoveTheRingAndSpaceOrReturnChooses() {
    let keys = ThemeKeys()
    keys.reset(to: 1, count: 4, columns: 1)
    let view = ThemeKeysView()
    view.keys = keys
    var chosen: [Int] = []
    let listening = keys.chose.sink { chosen.append($0) }
    defer { listening.cancel() }
    func press(_ characters: String, _ code: UInt16) {
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
      view.keyDown(with: event!)
    }
    let up = String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
    let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
    press(up, 126)
    XCTAssertEqual(keys.focused, 0)
    press(up, 126)
    XCTAssertEqual(keys.focused, 0, "no further than the first")
    press(down, 125)
    press(down, 125)
    XCTAssertEqual(keys.focused, 2)
    XCTAssertEqual(chosen, [], "arrows choose nothing")
    press(" ", 49)
    XCTAssertEqual(chosen, [2])
    press(down, 125)
    press("\r", 36)
    XCTAssertEqual(chosen, [2, 3])
  }

  /// With the theme colour the Mac's own, the pictures are those of the fixed colour it is: each of the Mac's accents,
  /// in dark and light, is its own (the owner's pink Mac has Pink's).
  @MainActor
  func testTheMacsAccentIsItsOwnFixedColour() throws {
    for name in [NSAppearance.Name.darkAqua, .aqua] {
      let appearance = try XCTUnwrap(NSAppearance(named: name))
      for theme in ThemeColor.allCases where theme != .macOS {
        appearance.performAsCurrentDrawingAppearance {
          XCTAssertEqual(ThemeArtwork.nearest(to: theme.fixed!), theme, "\(theme) in \(name.rawValue)")
        }
      }
    }
  }

  /// The title bars in Resources/ThemeArt are still the window's: made again by this build's showcase, both copies of
  /// the program, into a folder of their own, and compared with them. A new button, another icon or another word
  /// changes a picture's width or many of its pixels. Pictures drawn off the screen come out the same each time, so
  /// little is allowed: a pixel off by more than 32 in a channel on fewer than 0.2% of them. Seconds of the
  /// showcase, so in the on-demand suite (the themes area, which the toolbar's own files select).
  func testTheTitleBarPicturesAreTheToolbars() throws {
    try XCTSkipUnless(
      ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh themes")
    let shipped = try XCTUnwrap(ThemeArtwork.file("toolbar-dark", "txt")?.deletingLastPathComponent())
    let program = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("tinysa-screen")
    XCTAssertTrue(FileManager.default.isExecutableFile(atPath: program.path), program.path)
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("theme-art-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: work) }
    let frames = work.appendingPathComponent("frames")
    try FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
    try FileManager.default.copyItem(
      at: shipped.appendingPathComponent("frame.png"), to: frames.appendingPathComponent("0000.png"))
    try "0\n".write(to: frames.appendingPathComponent("times.txt"), atomically: true, encoding: .utf8)
    try "2026-01-01T00:00:00Z\n".write(
      to: frames.appendingPathComponent("start.txt"), atomically: true, encoding: .utf8)
    // Each copy under a name of its own, so its settings are its own: the app's own look, and Liquid Glass's, the
    // same program saying the SDK it was built with (as scripts/glass-debug.sh makes it).
    let own = work.appendingPathComponent("theme-art-own")
    let glass = work.appendingPathComponent("theme-art-glass")
    try FileManager.default.copyItem(at: program, to: own)
    let sdk = try run("/usr/bin/xcrun", ["--sdk", "macosx", "--show-sdk-version"])
      .trimmingCharacters(in: .whitespacesAndNewlines)
    try run(
      "/usr/bin/xcrun",
      ["vtool", "-set-build-version", "macos", "13.0", sdk, "-replace", "-output", glass.path, program.path])
    try run("/usr/bin/codesign", ["--force", "--sign", "-", glass.path])
    let art = work.appendingPathComponent("art")
    for copy in [own, glass] {
      // Its settings gone after, the file macOS keeps them in too.
      defer {
        _ = try? run("/usr/bin/defaults", ["delete", copy.lastPathComponent])
        let file = FileManager.default.homeDirectoryForCurrentUser
          .appendingPathComponent("Library/Preferences/\(copy.lastPathComponent).plist")
        try? FileManager.default.removeItem(at: file)
      }
      try run(
        copy.path, [],
        environment: [
          "TINYSA_SCREEN_HOME": work.path, "TINYSA_SCREEN_SHOWCASE": frames.path,
          "TINYSA_SCREEN_SHOWCASE_THEME_ART": art.path, "TINYSA_SCREEN_SHOWCASE_THEME_ART_BARS": "1",
          "TINYSA_SCREEN_EDITOR_SNAPSHOTS": work.appendingPathComponent("pictures").path,
        ])
    }
    let remake = "Run scripts/theme-art.sh to make Resources/ThemeArt's title bars again."
    let names = try FileManager.default.contentsOfDirectory(atPath: shipped.path).filter { $0.hasPrefix("toolbar-") }
    XCTAssertEqual(names.count, 27, "24 title bars and their 3 notes")
    for name in names.sorted() {
      let made = art.appendingPathComponent(name)
      guard FileManager.default.fileExists(atPath: made.path) else {
        XCTFail("\(name) wasn't made. \(remake)")
        continue
      }
      if name.hasSuffix(".txt") {
        let words = { (url: URL) in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") }
        let (was, now) = (try words(shipped.appendingPathComponent(name)), try words(made))
        XCTAssertEqual(was.first { $0.hasPrefix("bar") }, now.first { $0.hasPrefix("bar") }, "\(name). \(remake)")
        continue
      }
      let was = try XCTUnwrap(Self.pixels(shipped.appendingPathComponent(name)), name)
      let now = try XCTUnwrap(Self.pixels(made), name)
      guard was.width == now.width, was.height == now.height else {
        XCTFail("\(name) is \(was.width) × \(was.height), the toolbar now \(now.width) × \(now.height). \(remake)")
        continue
      }
      var off = 0
      for i in stride(from: 0, to: was.bytes.count, by: 4)
      where (0..<3).contains(where: { abs(Int(was.bytes[i + $0]) - Int(now.bytes[i + $0])) > 32 }) {
        off += 1
      }
      let share = Double(off) / Double(was.width * was.height)
      XCTAssertLessThan(share, 0.002, "\(name): \(off) pixels differ from the toolbar now. \(remake)")
    }
  }

  private static func pixels(_ url: URL) -> (width: Int, height: Int, bytes: [UInt8])? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil), let space = CGColorSpace(name: CGColorSpace.sRGB)
    else { return nil }
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    guard
      let context = CGContext(
        data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return (image.width, image.height, bytes)
  }

  /// Runs a program and gives what it printed: an error if it failed.
  @discardableResult
  private func run(_ path: String, _ arguments: [String], environment: [String: String]? = nil) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    if let environment {
      process.environment = environment.merging(["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory()]) { a, _ in a }
    }
    let out = Pipe()
    process.standardOutput = out
    process.standardError = out
    try process.run()
    let printed = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    if process.terminationStatus != 0, !(path == "/usr/bin/defaults") {
      throw NSError(
        domain: "run", code: Int(process.terminationStatus),
        userInfo: [NSLocalizedDescriptionKey: "\(path): \(printed)"])
    }
    return printed
  }

  /// Every picture, as Settings and the editor draw them: seconds in a debug build, so in the on-demand suite.
  func testEveryPictureIsDrawn() throws {
    try XCTSkipUnless(
      ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh themes")
    var dark = PeakLook(readouts: .labels)
    dark.labelColor = .orange
    let began = Date()
    // THEME_ART_COLOUR=pink: in that theme colour (Orange unless told).
    let colour = ProcessInfo.processInfo.environment["THEME_ART_COLOUR"].flatMap(ThemeColor.init) ?? .orange
    let made = ThemeArtwork.draw(colour: colour, dark: dark, light: dark, glass: true)
    print("Drew the themes' pictures in \(Int(Date().timeIntervalSince(began) * 1000)) ms")
    // THEME_ART_PICTURES=<folder>: the pictures saved there, to look at.
    if let folder = ProcessInfo.processInfo.environment["THEME_ART_PICTURES"] {
      let named = made.strips.map { ("strip-\($0.key)", $0.value) } + made.gifs.map { ("gif-\($0.key)", $0.value) }
      for (name, image) in named {
        let url = URL(fileURLWithPath: folder).appendingPathComponent(name + ".png")
        if let to = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
          CGImageDestinationAddImage(to, image, nil)
          CGImageDestinationFinalize(to)
        }
      }
    }
    for theme in [PictureTheme.dark, .light] {
      let gif = try XCTUnwrap(made.gifs[theme], "\(theme)")
      XCTAssertEqual([gif.width, gif.height], [268, 171])
    }
    for look in ["dark", "light", "glass"] {
      let strip = try XCTUnwrap(made.strips[look], look)
      XCTAssertEqual(strip.width, ThemeArtwork.stripPixels, look)
    }
  }
}
