#if DEBUG
  import AppKit
  import XCTest

  @testable import TinySAKit
  @testable import TinySAScreen

  /// Both of the app's looks pictured, so a build fails when either breaks: the program's own showcase draws the real
  /// window without showing it (`Showcase`), in the app's own look and in macOS 26's, at three widths. Each run says
  /// what its title bar holds (`AppDelegate.toolbarReport`), which is checked against the toolbar's one plan
  /// (`ToolbarPlan`), and its picture is checked for the buttons, the analyzer's traces and the side list.
  ///
  /// The showcase never shows a window and never looks for an analyzer. Each look runs as a copy of the built program
  /// under a name of its own, so its settings are its own and are removed after. macOS gives a program the look of the
  /// SDK its file says: SwiftPM's link says macOS 13's (the app's own look), and the copy for macOS 26's look is told
  /// to say the SDK it was built with, as `scripts/build-app.sh` tells the app's.
  @MainActor
  final class BothLooksTests: XCTestCase {
    private struct Item {
      let id: String
      let label: String
      let place: CGRect
      let isIn: Bool
    }

    private struct Run {
      let width: Int
      let process: Process
      let out: URL
    }

    /// The picture's pixels, red, green, blue and alpha at a point of the window's frame from its top left.
    private struct Picture {
      let width: Int
      let height: Int
      let scale: Int
      private let pixels: [UInt8]

      init?(_ url: URL, points: Int) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          points > 0
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let data = context.data else { return nil }
        width = image.width
        height = image.height
        scale = max(1, image.width / points)
        pixels = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
      }

      func at(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int) {
        let i = (min(max(y, 0), height - 1) * width + min(max(x, 0), width - 1)) * 4
        return (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
      }

      /// How many of a rectangle's pixels (in points) aren't the colour most of them are: what's drawn there.
      func drawn(in place: CGRect) -> Int {
        var counts: [Int: Int] = [:]
        var all = 0
        for y in stride(from: Int(place.minY) * scale, to: Int(place.maxY) * scale, by: 1) {
          for x in stride(from: Int(place.minX) * scale, to: Int(place.maxX) * scale, by: 1) {
            let pixel = at(x, y)
            counts[(pixel.r / 8) << 16 | (pixel.g / 8) << 8 | pixel.b / 8, default: 0] += 1
            all += 1
          }
        }
        return all - (counts.values.max() ?? 0)
      }

      /// How many pixels of a rectangle (in points) pass `test`.
      func count(in place: CGRect, where test: (Int, Int, Int) -> Bool) -> Int {
        var found = 0
        for y in stride(from: Int(place.minY) * scale, to: Int(place.maxY) * scale, by: 2) {
          for x in stride(from: Int(place.minX) * scale, to: Int(place.maxX) * scale, by: 2) {
            let pixel = at(x, y)
            if test(pixel.r, pixel.g, pixel.b) { found += 1 }
          }
        }
        return found
      }
    }

    private var scratch: URL!
    private var domains: [String] = []
    private var started: [Process] = []

    override func setUp() async throws {
      try await super.setUp()
      // A short path: the app keeps a socket under its home, and a socket's path can't be long.
      scratch = URL(fileURLWithPath: "/tmp/tsl-\(UUID().uuidString.prefix(8))")
      try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
      // None left running, whatever failed.
      for process in started where process.isRunning {
        process.terminate()
        process.waitUntilExit()
      }
      try? FileManager.default.removeItem(at: scratch)
      // The copies' own settings, kept under their names.
      for domain in domains { _ = run("/usr/bin/defaults", ["delete", domain]) }
      try await super.tearDown()
    }

    private var program: URL {
      Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("tinysa-screen")
    }

    private func run(_ tool: String, _ arguments: [String]) -> (status: Int32, output: String) {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: tool)
      process.arguments = arguments
      let pipe = Pipe()
      process.standardOutput = pipe
      process.standardError = FileHandle.nullDevice
      guard (try? process.run()) != nil else { return (-1, "") }
      let data = pipe.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      return (process.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// One frame for the showcase: the analyzer's screen on 915 MHz, as the kit's tests have it.
    private func frames() throws -> URL {
      let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("TinySAKitTests/Fixtures/screen-915.png")
      let folder = scratch.appendingPathComponent("frames")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try FileManager.default.copyItem(at: fixture, to: folder.appendingPathComponent("0000.png"))
      try "2026-12-10T05:45:04Z\n".write(to: folder.appendingPathComponent("start.txt"), atomically: true, encoding: .utf8)
      try "0\n".write(to: folder.appendingPathComponent("times.txt"), atomically: true, encoding: .utf8)
      return folder
    }

    /// The showcase started at each width, all at once, with a copy of the program named `name`.
    private func start(_ copy: URL, widths: [Int], frames: URL) throws -> [Run] {
      try widths.map { width in
        let out = scratch.appendingPathComponent("\(copy.lastPathComponent)-\(width)")
        let process = Process()
        process.executableURL = copy
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("TINYSA_SCREEN_") }
        environment["TINYSA_SCREEN_HOME"] = scratch.appendingPathComponent("h\(width)").path
        environment["TINYSA_SCREEN_SHOWCASE"] = frames.path
        environment["TINYSA_SCREEN_SHOWCASE_NOGIF"] = "1"
        // No labels read: a program's first read under a new name takes most of a minute.
        environment["TINYSA_SCREEN_SHOWCASE_NO_LABELS"] = "1"
        environment["TINYSA_SCREEN_EDITOR_SNAPSHOTS"] = out.path
        environment["TINYSA_SCREEN_SHOWCASE_DISPLAY"] = "list"
        environment["TINYSA_SCREEN_SHOWCASE_WIDTH"] = "\(width)"
        environment["TINYSA_SCREEN_SHOWCASE_TRACES"] = "1,2"
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        started.append(process)
        return Run(width: width, process: process, out: out)
      }
    }

    /// A run's report once it has ended, or nil if it doesn't end in time.
    private func finish(_ run: Run, within seconds: TimeInterval) -> String? {
      let until = Date().addingTimeInterval(seconds)
      while run.process.isRunning, Date() < until { Thread.sleep(forTimeInterval: 0.1) }
      guard !run.process.isRunning else {
        run.process.terminate()
        return nil
      }
      return try? String(contentsOf: run.out.appendingPathComponent("window/toolbar.txt"), encoding: .utf8)
    }

    /// The pictures of one look checked: at every width the title bar holds what the plan says for the look, every
    /// item in and in its order, drawn; the traces and the side list are in the picture; and a wider window never has
    /// the buttons at a later step.
    private func check(_ runs: [Run], glass: Bool) throws {
      let look = glass ? "glass" : "own"
      let wanted = ToolbarPlan.items(glass: glass, showing: [.clearPeaks, .lastGIF])
        .filter { $0 != .flexibleSpace && !ToolbarPlan.isGap($0) }.map(\.rawValue)
      let steps = AppDelegate.ToolbarFit.allCases.map { "\($0)" }
      var step: [Int: Int] = [:]
      for run in runs {
        let name = "\(look) look at \(run.width) points"
        let report = try XCTUnwrap(finish(run, within: 180), "\(name): no report in time")
        XCTAssertEqual(run.process.terminationStatus, 0, name)
        let lines = report.split(separator: "\n").map(String.init)
        let head = try XCTUnwrap(lines.first, name).split(separator: " ").map(String.init)
        XCTAssertEqual(head.count, 6, "\(name): \(lines.first ?? "")")
        guard head.count == 6 else { continue }
        XCTAssertEqual(head[1], look, "\(name): the program has the other look")
        step[run.width] = try XCTUnwrap(steps.firstIndex(of: head[3]), "\(name): step \(head[3])")
        let frameWidth = try XCTUnwrap(Int(head[5]), name)
        let items: [Item] = lines.dropFirst().compactMap { line in
          let parts = line.dropFirst(5).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
          let place = parts.count == 4 ? parts[2].split(separator: " ").compactMap { Double($0) } : []
          guard line.hasPrefix("item "), place.count == 4 else { return nil }
          return Item(
            id: parts[0], label: parts[1], place: CGRect(x: place[0], y: place[1], width: place[2], height: place[3]),
            isIn: parts[3] == "in")
        }
        XCTAssertEqual(items.map(\.id), wanted, "\(name): the plan's items, in order")
        // Recording, Stop's time going on, fitted after each tick: Last recording's picture made once a fit at most,
        // and no more fits asked by the buttons' widths than Record turning into Stop can (1.8.0: the picture
        // made at every step measured, and fits asking for fits, hung the app recording in a narrow window).
        let settle = try XCTUnwrap(lines.first { $0.hasPrefix("settle ") }, "\(name): no settle line")
          .split(separator: " ").compactMap { Int($0) }
        XCTAssertEqual(settle.count, 3, name)
        if settle.count == 3 {
          XCTAssertEqual(settle[0], 6, "\(name): the fits")
          XCTAssertLessThanOrEqual(settle[1], settle[0], "\(name): Last recording's pictures made meanwhile")
          XCTAssertLessThanOrEqual(settle[2], 2, "\(name): fits asked by the buttons meanwhile (Stop's picture and words)")
        }
        let picture = try XCTUnwrap(
          Picture(run.out.appendingPathComponent("window/0000.png"), points: frameWidth), "\(name): no picture")
        XCTAssertEqual(picture.width, frameWidth * picture.scale, name)
        var right = CGFloat(0)
        for item in items {
          XCTAssertTrue(item.isIn, "\(name): \(item.label) left out of the title bar")
          XCTAssertFalse(item.label.isEmpty, "\(name): \(item.id) has no name")
          XCTAssertGreaterThanOrEqual(item.place.width, 20, "\(name): \(item.label) has no width")
          XCTAssertGreaterThanOrEqual(item.place.minX, right - 0.5, "\(name): \(item.label) over the item before it")
          XCTAssertLessThanOrEqual(item.place.maxX, CGFloat(frameWidth), "\(name): \(item.label) past the window's edge")
          right = item.place.maxX
          XCTAssertGreaterThan(picture.drawn(in: item.place), 12, "\(name): nothing drawn where \(item.label) is")
        }
        // Below the title bar: the analyzer's traces at the left, yellow and green, and the side list's words at the
        // right.
        let below = CGFloat((items.map(\.place.maxY).max() ?? 40) + 12)
        let height = CGFloat(picture.height / picture.scale)
        let list = PeakListView.headerWidth(.small, markers: false)
        let screen = CGRect(x: 0, y: below, width: CGFloat(frameWidth) - list, height: height - below)
        XCTAssertGreaterThan(
          picture.count(in: screen) { r, g, b in r > 200 && g > 200 && b < 90 }, 100, "\(name): no yellow trace")
        XCTAssertGreaterThan(
          picture.count(in: screen) { r, g, b in r < 120 && g > 200 && b < 120 }, 100, "\(name): no green trace")
        let side = CGRect(x: CGFloat(frameWidth) - list + 8, y: below, width: list - 16, height: 120)
        XCTAssertGreaterThan(picture.drawn(in: side), 400, "\(name): no side list")
        try checkPresses(lines, items: items.map(\.id), name: name)
      }
      for (narrow, wide) in zip(runs.map(\.width).sorted(), runs.map(\.width).sorted().dropFirst()) {
        if let narrower = step[narrow], let wider = step[wide] {
          XCTAssertLessThanOrEqual(wider, narrower, "\(look) look: fewer words at \(wide) points than at \(narrow)")
        }
      }
    }

    /// Where presses land, from the run's report (`AppDelegate.pressReport`), the same in both looks and as up to
    /// 1.7: the window moves by its title bar and the toolbar's own room and not by its background; a press on a
    /// button stays the button's; the picture's view takes the picture and the empty space around it, whose drag it
    /// gives the window; nothing of the content takes the window's edges, where it resizes; the side list keeps its
    /// presses; and the pointer's area stays out of the resize band.
    private func checkPresses(_ lines: [String], items: [String], name: String) throws {
      XCTAssertTrue(
        lines.contains("window movable true byBackground false resizable true"),
        "\(name): \(lines.first { $0.hasPrefix("window ") } ?? "no window line")")
      // The main window holds a drag asked for a press in its title bar, so a drag by the title bar to another
      // screen stays under the pointer (`MainWindow`, `MainWindowTests`).
      XCTAssertTrue(
        lines.contains("window class MainWindow"),
        "\(name): \(lines.first { $0.hasPrefix("window class") } ?? "no line")")
      // A double-click on the clear title bar's empty room zooms in both looks: the title bar handles it in the
      // app's own look (AppKit's switch, where this macOS has it, and the window in the store edition), the content
      // under the bar in macOS 26's.
      let doubleClick = lines.first { $0.hasPrefix("window double-click ") } ?? "no line"
      if doubleClick != "window double-click no switch" {
        let own = Edition.current == .store ? "the window's" : "the title bar's"
        XCTAssertEqual(doubleClick, "window double-click " + (name.contains("glass") ? "the content's" : own), name)
      }
      // The toolbar has no menu of its own and keeps no display mode: icons only, the words the buttons' own.
      let toolbarLine = lines.first { $0.hasPrefix("toolbar customization ") } ?? "no line"
      XCTAssertTrue(
        toolbarLine == "toolbar customization false autosaves false icons only true display menu false"
          || toolbarLine == "toolbar customization false autosaves false icons only true display menu n/a",
        "\(name): \(toolbarLine)")
      var presses: [String: (taker: String, moves: Bool)] = [:]
      for line in lines where line.hasPrefix("press ") {
        let parts = line.dropFirst(6).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4 else { continue }
        presses[parts[0]] = (parts[2], parts[3] == "moves")
      }
      func press(_ place: String) throws -> (taker: String, moves: Bool) {
        try XCTUnwrap(presses[place], "\(name): no press \(place)")
      }
      // The title bar and the toolbar's own room move the window, whatever takes the press there.
      let rooms = presses.keys.filter { $0.hasPrefix("toolbar room") }.sorted()
      XCTAssertFalse(rooms.isEmpty, "\(name): no room between the buttons to press")
      for place in ["title", "before the buttons"] + rooms {
        guard let at = presses[place] else { continue }
        XCTAssertTrue(at.moves, "\(name): a drag from \(place) doesn't move the window (\(at.taker) takes it)")
        XCTAssertFalse(
          at.taker.hasPrefix("item") || at.taker == "list" || at.taker == "picture", "\(name): \(place): \(at.taker)")
      }
      XCTAssertNotNil(presses["title"], "\(name): no press in the title bar")
      // A button takes its press, and a drag begun on it never moves the window.
      for id in items {
        let at = try press("item \(id)")
        XCTAssertEqual(at.taker, "item \(id)", "\(name): a press on \(id) goes elsewhere")
        XCTAssertFalse(at.moves, "\(name): a drag begun on \(id) would move the window")
      }
      // The picture, and the empty space around it.
      XCTAssertEqual(try press("picture").taker, "picture", name)
      XCTAssertFalse(try press("picture").moves, name)
      let around = ["above the picture", "below the picture", "left of the picture", "right of the picture"]
      XCTAssertFalse(around.allSatisfy { presses[$0] == nil }, "\(name): no empty space around the picture to press")
      for place in around {
        guard let at = presses[place] else { continue }
        XCTAssertEqual(at.taker, "band", "\(name): \(place)")
        XCTAssertTrue(at.moves, "\(name): a drag \(place) doesn't move the window")
      }
      // The same gap at the picture's left and right, the side list's room before its words counted.
      let gap = (lines.first { $0.hasPrefix("gap ") } ?? "").split(separator: " ").compactMap { Int($0) }
      XCTAssertEqual(gap.count, 2, "\(name): no gaps")
      if gap.count == 2 {
        XCTAssertEqual(gap[0], gap[1], accuracy: 1, "\(name): the gaps at the picture's sides")
        XCTAssertGreaterThanOrEqual(gap[0], Int(PictureSides.least), name)
      }
      // The window's edges: its frame's (or the picture's view, which leaves its band alone), never a drag.
      for place in ["left edge", "bottom edge", "right edge"] {
        let at = try press(place)
        XCTAssertFalse(at.moves, "\(name): a drag from the \(place) would move the window, not resize it")
        XCTAssertFalse(at.taker == "picture" || at.taker == "band", "\(name): \(place): \(at.taker)")
      }
      // The side list: its header's controls and its rows keep their presses, and the empty space between the
      // header's controls and under the last row gives its drag to the window (`ListSpace`).
      let gaps = presses.keys.filter { $0.hasPrefix("list header gap") }.sorted()
      let controls = presses.keys.filter { $0.hasPrefix("list header control") }.sorted()
      XCTAssertGreaterThanOrEqual(gaps.count, 3, "\(name): the header's empty space: \(gaps)")
      XCTAssertEqual(controls.count, 4, "\(name): the header's controls: \(controls)")
      for place in gaps + ["list space"] {
        let at = try press(place)
        XCTAssertEqual(at.taker, "list space", "\(name): \(place)")
        XCTAssertTrue(at.moves, "\(name): a drag from \(place) doesn't move the window")
      }
      // A row, where the run has any (`SideListTests` has the rows in both looks).
      for place in controls + ["list row"].filter({ presses[$0] != nil }) {
        let at = try press(place)
        XCTAssertEqual(at.taker, "list", "\(name): \(place)")
        XCTAssertFalse(at.moves, "\(name): a drag from \(place) would move the window")
      }
      // A press in the title bar's strip never reaches the picture's view, whose drag would be its own to begin: the
      // view begins at the bar's bottom edge, as the window is and after everything that lays it out again.
      let bars = lines.filter { $0.hasPrefix("bar ") }.map { $0.dropFirst(4).split(separator: "|").map(String.init) }
      XCTAssertGreaterThanOrEqual(bars.count, 7, "\(name): the bar's lines")
      for line in bars where line.count == 5 {
        XCTAssertEqual(line[1], line[2], "\(name), \(line[0]): the picture's view begins where the bar ends")
        XCTAssertEqual(line[3], "0", "\(name), \(line[0]): presses in the bar reach the picture's view")
        XCTAssertGreaterThan(Int(line[4]) ?? 0, 100, "\(name), \(line[0]): just below the bar the view isn't reached")
      }
      XCTAssertTrue(bars.allSatisfy { $0.count == 5 }, "\(name): \(bars)")
      // The pointer's area: 4 points or more from the window's left, right and bottom edges, the picture however near.
      func edges(_ prefix: String) throws -> [Int] {
        let line = try XCTUnwrap(lines.first { $0.hasPrefix(prefix + " ") }, "\(name): no \(prefix) line")
        let words = line.split(separator: " ").map(String.init)
        return [2, 4, 6].compactMap { words.count > $0 ? Int(words[$0]) : nil }
      }
      let (picture, pointer) = (try edges("picture"), try edges("pointer"))
      XCTAssertEqual(pointer.count, 3, name)
      XCTAssertEqual(picture.count, 3, name)
      for (edge, (near, kept)) in zip(["left", "right", "bottom"], zip(picture, pointer)) {
        XCTAssertGreaterThanOrEqual(kept, Int(ScreenView.resizeBand), "\(name): the pointer's area at the \(edge) edge")
        XCTAssertEqual(kept, max(near, Int(ScreenView.resizeBand)), "\(name): the pointer's area at the \(edge) edge")
      }
    }

    func testBothLooksArePicturedWithEveryButton() throws {
      XCTAssertTrue(FileManager.default.isExecutableFile(atPath: program.path), "no built program at \(program.path)")
      let frames = try frames()
      let widths = [960, 1280, 1700]

      // The app's own look: the program as SwiftPM links it.
      let own = scratch.appendingPathComponent("tsl-own")
      try FileManager.default.copyItem(at: program, to: own)
      domains.append(own.lastPathComponent)
      let ownRuns = try start(own, widths: widths, frames: frames)

      // macOS 26's look, where this Mac and this build have it: the same program, told to say its SDK.
      var glassRuns: [Run] = []
      let sdk = run("/usr/bin/xcrun", ["--sdk", "macosx", "--show-sdk-version"]).output
      var hasGlass = false
      if #available(macOS 26.0, *) { hasGlass = (Int(sdk.split(separator: ".").first ?? "") ?? 0) >= 26 }
      if hasGlass {
        let glass = scratch.appendingPathComponent("tsl-glass")
        let told = run(
          "/usr/bin/xcrun",
          ["vtool", "-set-build-version", "macos", "13.0", sdk, "-replace", "-output", glass.path, program.path])
        XCTAssertEqual(told.status, 0, "vtool couldn't tell the copy its SDK")
        XCTAssertEqual(run("/usr/bin/codesign", ["--force", "--sign", "-", glass.path]).status, 0)
        domains.append(glass.lastPathComponent)
        glassRuns = try start(glass, widths: widths, frames: frames)
      }

      try check(ownRuns, glass: false)
      guard hasGlass else {
        throw XCTSkip("the app's own look passed, and macOS 26's look isn't to be had here (the SDK is \(sdk))")
      }
      try check(glassRuns, glass: true)
    }
  }
#endif
