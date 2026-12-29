#if DEBUG
  import AppKit
  import ImageIO
  import TinySAKit

  /// For the README's pictures, in debug builds only: real frames of the analyzer's screen replayed through the app's
  /// window (TINYSA_SCREEN_SHOWCASE) or its editor (TINYSA_SCREEN_SHOWCASE_EDITOR), each set to a folder of PNG screens
  /// in the order they came, with `times.txt` (each one's seconds from the first, a line each) and `start.txt` (when
  /// the first came, ISO 8601). Pictures go to TINYSA_SCREEN_EDITOR_SNAPSHOTS, a PNG each, to make GIFs of: the window
  /// at each frame, then the GIF the app makes of them (`app.gif`); the editor every fifth of a second as it plays and
  /// is trimmed. The peak hold is the app's own, its labels read with the Mac's text recognition as the app reads them,
  /// and nothing touches the analyzer or the control socket. TINYSA_SCREEN_SHOWCASE_PEAKS sets how many peaks (9);
  /// for the window, _DISPLAY how they show (labels, box, list or none: the hold off), _TITLE the window's title (as a
  /// release names itself), _NOTE a note over the picture, the window then as while the analyzer is lent ("The tinySA
  /// is lent to …"; without it, as with a tinySA Ultra on USB), _WIDTH the picture's width in points (960), and
  /// _NOGIF leaves the app's GIF out; _STILL adds `still.png`, the app's screenshot (⌘S) of the last frame. TINYSA_SCREEN_SHOWCASE_SPAN
  /// pictures Custom Span (`spanIfAsked`), and TINYSA_SCREEN_SHOWCASE_TOOLBAR checks the title bar at every width
  /// (`AppDelegate.toolbarSweep`). TINYSA_SCREEN_SHOWCASE_EDITOR_SIZE plays the editor at that content size
  /// ("1030x1000", the README's) instead of its first size on this Mac's screen, TINYSA_SCREEN_SHOWCASE_EDITOR_SIZES
  /// pictures the editor once at each content size it lists instead of playing it, each picture and the script waiting
  /// for its peaks and estimated size at most TINYSA_SCREEN_SHOWCASE_EDITOR_WAIT seconds (120), and TINYSA_SCREEN_SHOWCASE_DRAG_TO drags its start back to that many seconds after
  /// the first frame as soon as it's ready, then plays it from there. TINYSA_SCREEN_SHOWCASE_BANDS pictures Edit Band
  /// List (`bandsIfAsked`), and TINYSA_SCREEN_SHOWCASE_SHORTCUTS Help › Keyboard Shortcuts in light and dark
  /// (`shortcutsIfAsked`), TINYSA_SCREEN_SHOWCASE_ABOUT the About box the same way (`aboutIfAsked`),
  /// TINYSA_SCREEN_SHOWCASE_SETTINGS every section of Settings the same way (`settingsIfAsked`),
  /// and TINYSA_SCREEN_SHOWCASE_MENUS the rows of the window's own menus (`menusIfAsked`).
  /// TINYSA_SCREEN_SHOWCASE_LOOK=light draws the window's pictures in the light look. TINYSA_SCREEN_SHOWCASE_HAND
  /// pictures a peak labelled by hand beside the rule's (`AppDelegate.handLabelShowcase`). TINYSA_SCREEN_SHOWCASE_CLICKS pictures the window's note as Send Clicks to the tinySA is
  /// turned off and on. TINYSA_SCREEN_SHOWCASE_TYPING types its characters on the Mac's keyboard after the frames (a
  /// number keypad's picture, say: "2433.5m"), a picture after each key, `typing-N.png`. The windows are drawn without
  /// ever being shown: no window comes up on the screen, nor an icon in the Dock.
  @MainActor
  enum Showcase {
    struct Frame {
      var screen: Snapshot
      var image: CGImage
      var time: Date
    }

    /// What the scene for no tinySA is told for its pictures: no tinySA is found, stand at a moment of the turn (nil: as
    /// with Reduce Motion on), and one is found.
    enum ConnectStep { case none, at(Double?), found }

    static var environment: [String: String] { ProcessInfo.processInfo.environment }
    static var count: Int { Int(environment["TINYSA_SCREEN_SHOWCASE_PEAKS"] ?? "") ?? 9 }
    static let look = PeakLook(color: .cyan, readouts: .labels, labelColor: .orange)
    /// The window's pictures asked for (TINYSA_SCREEN_SHOWCASE): the window is drawn, never shown.
    static var windowAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE"] != nil }
    /// The showcase's window on the screen for this many seconds after its frames (TINYSA_SCREEN_SHOWCASE_ON_SCREEN),
    /// to look at what pictures can't show, the glass above all: nil when not asked for. Only when the person at the
    /// Mac agrees. Closing the window ends it sooner. TINYSA_SCREEN_SHOWCASE_ORIGIN ("x,y", the screen's points from
    /// the main display's bottom left) puts the window's bottom left corner there.
    static var onScreen: TimeInterval? {
      windowAsked ? environment["TINYSA_SCREEN_SHOWCASE_ON_SCREEN"].flatMap(TimeInterval.init) : nil
    }
    /// The traces whose buttons the window's pictures show on (TINYSA_SCREEN_SHOWCASE_TRACES=1,2), as if read from
    /// the analyzer: nil when not asked for, and the buttons are as with no analyzer.
    static var tracesShown: Set<Int>? {
      (environment["TINYSA_SCREEN_SHOWCASE_TRACES"] ?? (themeArtAsked ? "1,2" : nil))
        .map { Set($0.split(separator: ",").compactMap { Int($0) }) }
    }
    /// The pictures Settings' themes are drawn from asked for (TINYSA_SCREEN_SHOWCASE_THEME_ART, a folder:
    /// `themeArt`). The window is then as they have it, whatever else is set: Traces 1 and 2 on, no Last recording,
    /// no GIF, the side list shown, and as wide as its toolbar has one Traces button and Clear, 1250 points in the
    /// app's own look and 1400 in Liquid Glass's. With TINYSA_SCREEN_SHOWCASE_THEME_ART_BARS, the title bars alone:
    /// no labels read, no frame or hold saved.
    static var themeArtAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_THEME_ART"] != nil }
    static var themeArtBarsOnly: Bool { themeArtAsked && environment["TINYSA_SCREEN_SHOWCASE_THEME_ART_BARS"] != nil }
    /// The peaks as paused in the window's pictures (TINYSA_SCREEN_SHOWCASE_PAUSED): the side list's header shows
    /// Play and Paused.
    static var pausedAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_PAUSED"] != nil }
    /// Rows of the side list highlighted in the window's pictures, and one with the pointer over it
    /// (TINYSA_SCREEN_SHOWCASE_HIGHLIGHT=3 or 3,5: the first three rows as the list shows them, and the pointer over
    /// the sixth): their peaks are ringed on the picture.
    static var highlightAsked: (rows: Int, hovered: Int?)? {
      guard let numbers = environment["TINYSA_SCREEN_SHOWCASE_HIGHLIGHT"]?.split(separator: ",").map({ Int($0) }),
        let rows = numbers.first ?? nil
      else { return nil }
      return (rows, numbers.count > 1 ? numbers[1] : nil)
    }
    /// Every label on the window's pictures as new that many seconds ago (TINYSA_SCREEN_SHOWCASE_WASH=0.8), its wash
    /// as it is then: nil when not asked for.
    static var washAge: TimeInterval? { environment["TINYSA_SCREEN_SHOWCASE_WASH"].flatMap(TimeInterval.init) }
    /// How many of the tinySA's markers on the picture are ringed, as the side list's rows ring them with Peaks ›
    /// tinySA Markers (TINYSA_SCREEN_SHOWCASE_MARKERS=3), for a picture of a screen with markers on it.
    static var markersAsked: Int? { environment["TINYSA_SCREEN_SHOWCASE_MARKERS"].flatMap { Int($0) } }
    /// The editor's pictures asked for (TINYSA_SCREEN_SHOWCASE_EDITOR): its window is drawn, never shown.
    static var editorAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_EDITOR"] != nil }
    /// Custom Span's picture asked for (TINYSA_SCREEN_SHOWCASE_SPAN): its window is drawn, never shown.
    static var spanAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_SPAN"] != nil }
    /// Edit Band List's picture asked for (TINYSA_SCREEN_SHOWCASE_BANDS): its window is drawn, never shown.
    static var bandsAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_BANDS"] != nil }
    /// Help › Keyboard Shortcuts' pictures asked for (TINYSA_SCREEN_SHOWCASE_SHORTCUTS): its window is drawn, never
    /// shown.
    static var shortcutsAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_SHORTCUTS"] != nil }
    /// The About box's pictures asked for (TINYSA_SCREEN_SHOWCASE_ABOUT): its window is drawn, never shown.
    static var aboutAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_ABOUT"] != nil }
    /// The title bar checked at every width (TINYSA_SCREEN_SHOWCASE_TOOLBAR, `AppDelegate.toolbarSweep`): the window
    /// is drawn, never shown.
    static var toolbarAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_TOOLBAR"] != nil }
    /// Settings' pictures asked for (TINYSA_SCREEN_SHOWCASE_SETTINGS): its window is drawn, never shown.
    static var settingsAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_SETTINGS"] != nil }
    /// The look the window's pictures are drawn in (TINYSA_SCREEN_SHOWCASE_LOOK, "light" or "dark"): dark unless asked.
    /// "app" leaves the app's own in force, as Settings › Appearance has it (nil).
    static var lookAsked: NSAppearance.Name? {
      switch environment["TINYSA_SCREEN_SHOWCASE_LOOK"] {
      case "app": nil
      case "light": .aqua
      default: .darkAqua
      }
    }

    /// `window` as the screen shows it in front, drawn without it being shown: its frame (the title bar, the toolbar)
    /// and all in it, SwiftUI's views too, at two pixels a point, its corners cut round. In the app's own look AppKit
    /// draws the close, minimize and zoom buttons grey whatever the in-front switches say (on the screen too), so
    /// they're painted in their colours, each over its own.
    static func picture(of window: NSWindow) -> CGImage? {
      guard let frame = window.contentView?.superview else { return nil }
      // The side list's marks where their fades are now: Core Animation's own values aren't drawn.
      NotificationCenter.default.post(name: RowMarks.MarksView.picturing, object: nil)
      frame.layoutSubtreeIfNeeded()
      let size = frame.bounds.size
      guard
        let rep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
          samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
          bitsPerPixel: 0)
      else { return nil }
      rep.size = size
      // Images drawn without smoothing, so the analyzer's pixels come out sharp, as the screen shows them (the picture's
      // layer magnifies them so); cacheDisplay(in:to:) smooths them whatever the layer says.
      guard let graphics = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
      graphics.imageInterpolation = .none
      frame.displayIgnoringOpacity(frame.bounds, in: graphics)
      guard let drawn = rep.cgImage, let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
          data: nil, width: drawn.width, height: drawn.height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return nil }
      context.scaleBy(x: 2, y: 2)
      // The corners as the window server cut the window's on the screen (a quarter circle 14 points across, measured
      // from a picture of it): AppKit's own mask in the app's own look has 10.
      let whole = CGRect(origin: .zero, size: size)
      context.addPath(CGPath(roundedRect: whole, cornerWidth: 14, cornerHeight: 14, transform: nil))
      context.clip()
      context.draw(drawn, in: whole)
      // The buttons in their colours (fill, rim): 12 points across, in the middle of each one's frame.
      let lights: [(NSWindow.ButtonType, CGColor, CGColor)] = [
        (.closeButton, CGColor(srgbRed: 1, green: 0.373, blue: 0.341, alpha: 1),
          CGColor(srgbRed: 0.886, green: 0.275, blue: 0.247, alpha: 1)),
        (.miniaturizeButton, CGColor(srgbRed: 0.996, green: 0.737, blue: 0.180, alpha: 1),
          CGColor(srgbRed: 0.882, green: 0.631, blue: 0.086, alpha: 1)),
        (.zoomButton, CGColor(srgbRed: 0.157, green: 0.784, blue: 0.251, alpha: 1),
          CGColor(srgbRed: 0.071, green: 0.675, blue: 0.157, alpha: 1)),
      ]
      for (kind, fill, rim) in lights {
        guard let button = window.standardWindowButton(kind), !button.isHidden else { continue }
        let place = button.convert(button.bounds, to: frame)
        let light = CGRect(x: place.midX - 6, y: place.midY - 6, width: 12, height: 12)
        context.setFillColor(rim)
        context.fillEllipse(in: light)
        context.setFillColor(fill)
        context.fillEllipse(in: light.insetBy(dx: 0.5, dy: 0.5))
      }
      return context.makeImage()
    }

    static func frames(in folder: URL) -> [Frame] {
      func lines(_ name: String) -> [String] {
        ((try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? "")
          .split(separator: "\n").map(String.init)
      }
      let times = lines("times.txt").compactMap(Double.init)
      let exact = ISO8601DateFormatter()
      exact.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      let start =
        lines("start.txt").first.flatMap { exact.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) } ?? Date()
      let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
        .filter { $0.pathExtension == "png" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
      return files.enumerated().compactMap { i, url in
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil), let screen = Snapshot(image)
        else { return nil }
        let seconds = i < times.count ? times[i] : 0.5 * Double(i)
        return Frame(screen: screen, image: image, time: start.addingTimeInterval(seconds))
      }
    }

    /// The span and levels the labels say, read once for each fingerprint, as the app reads them. Not read at all with
    /// TINYSA_SCREEN_SHOWCASE_NO_LABELS: a program's first read takes most of a minute (Vision's models compiled for
    /// its name), and a check of the window's look needs none. The peaks have no frequencies or levels then.
    final class Labels {
      private var scales: [Int: GraphScale] = [:]

      func scale(of screen: Snapshot) -> GraphScale? {
        guard ProcessInfo.processInfo.environment["TINYSA_SCREEN_SHOWCASE_NO_LABELS"] == nil else { return nil }
        guard let graph = Graph.find(on: screen) else { return nil }
        let print = graph.labelPrint(on: screen)
        if let known = scales[print] { return known }
        let read = GraphScale.read(graph, on: screen)
        if let read { scales[print] = read }
        return read
      }
    }

    /// A recording of `frames` with the peak hold on as the window had it, begun `began` seconds after the first.
    static func recording(_ frames: [Frame], labels: Labels, began: TimeInterval) -> (Clip, Date)? {
      guard let first = frames.first, let last = frames.last else { return nil }
      let recorder = FrameRecorder()
      recorder.keepRecent = 300
      let hold = PeakHold(readsLabels: false)
      hold.window = 300
      hold.peakCount = count
      var id: UUID?
      for frame in frames {
        if id == nil, frame.time >= first.time.addingTimeInterval(began) {
          id = recorder.begin(at: frame.time, before: 300, longest: 300)
        }
        recorder.add(frame.screen, at: frame.time)
        hold.add(frame.screen, at: frame.time, labels: labels.scale(of: frame.screen))
        recorder.notePeaks(hold.state, at: frame.time)
      }
      guard let id, let start = recorder.started(id), let clip = recorder.end(id, at: last.time.addingTimeInterval(0.5))
      else { return nil }
      return (clip, start)
    }

    nonisolated static func save(_ image: CGImage?, _ url: URL) {
      guard let image, let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
      else { return print("No picture for \(url.lastPathComponent)") }
      CGImageDestinationAddImage(destination, image, nil)
      CGImageDestinationFinalize(destination)
    }

    // MARK: The window

    /// `then` once `seconds` have gone and the themes' pictures are drawn and shown, if they're being drawn
    /// (`ThemeArtwork.ready`), a tenth of a second later: a debug build takes seconds to draw them. A minute at most.
    /// `then` once the editor's peaks are worked out (`TrimModel.workingOutPeaks`) and its estimated size is in
    /// (`SizeEstimate.measured`), looked at each 0.1 s for `longest` seconds at most, and its themes drawn. Says when
    /// each came, as a debug build on a busy Mac takes half a minute for them and a script begun before shows none.
    static func whenEditorReady(_ model: TrimModel, longest: TimeInterval, _ then: @escaping () -> Void) {
      let began = Date()
      var peaksIn: TimeInterval?
      var sizeIn: TimeInterval?
      func look() {
        let waited = Date().timeIntervalSince(began)
        let peaks = !model.workingOutPeaks && (model.heldPeaks != nil || !model.clip.hasPeaks)
        if peaks, peaksIn == nil {
          peaksIn = waited
          print(String(format: "The editor's peaks were worked out in %.1f s", waited))
        }
        if SizeEstimate.measured > 0, sizeIn == nil {
          sizeIn = waited
          print(String(format: "The editor's estimated size came in %.1f s", waited))
        }
        guard peaksIn == nil || sizeIn == nil else { return whenThemesDrawn(after: 0.5, then) }
        guard waited < longest else {
          print(
            String(format: "Waited %.0f s: ", waited) + (peaksIn == nil ? "the peaks are still being worked out" : "")
              + (peaksIn == nil && sizeIn == nil ? " and " : "") + (sizeIn == nil ? "no estimated size yet" : ""))
          return whenThemesDrawn(after: 0.5, then)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: look)
      }
      fflush(stdout)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: look)
    }

    static func whenThemesDrawn(after seconds: TimeInterval, waited: TimeInterval = 0, _ then: @escaping () -> Void) {
      DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
        let artwork = ThemeArtwork.shared
        if artwork.drawing, waited < 60 {
          return whenThemesDrawn(after: 0.2, waited: waited + seconds, then)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: then)
      }
    }

    /// What Settings' themes are drawn from (`ThemeArtwork`), into `folder`: the last frame (`frame.png`) and the hold
    /// over it (`hold.txt`), and the window's title bar in this program's look in each of the theme colours
    /// (`toolbar-<look>-<colour>.png`, with `toolbar-<look>.txt` saying the sheet's colour under it and the bar's
    /// height): the window's buttons, then its toolbar from Pointer to Record, the title left out. The Liquid Glass
    /// copy makes `glass`, the other `dark` and `light`. `themeArtAsked` sets the window as they have it.
    static func themeArt(window: NSWindow, last: Frame, hold: PeakHold.State?, folder: URL) {
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      if !ToolbarLook.glass, !themeArtBarsOnly {
        save(last.image, folder.appendingPathComponent("frame.png"))
        try? hold?.savedText.write(to: folder.appendingPathComponent("hold.txt"), atomically: true, encoding: .utf8)
      }
      let looks: [(NSAppearance.Name, String)] =
        ToolbarLook.glass ? [(.darkAqua, "glass")] : [(.darkAqua, "dark"), (.aqua, "light")]
      let colours = ThemeColor.allCases.filter { $0 != .macOS }
      let steps = looks.flatMap { look in colours.map { (look.0, look.1, $0) } }
      func step(_ i: Int) {
        guard i < steps.count else {
          print("Pictured the title bar for Settings' themes: \(steps.count) pictures")
          exit(0)
        }
        let (appearance, look, colour) = steps[i]
        NSApp.appearance = NSAppearance(named: appearance)
        Preferences.themeColor = colour
        ThemeColor.changed()
        ToolbarLook.redraw(window.toolbar)
        EditorDemo.drawInFront(window, again: true)
        // Pictured twice, a second apart, and kept only when the two agree: the colour in place.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
          let before = picture(of: window).flatMap { titleBarStrip(of: window, in: $0) }?.image.dataProvider?.data
          ToolbarLook.redraw(window.toolbar)
          window.contentView?.superview?.display()
          if let picture = picture(of: window), let bar = titleBarStrip(of: window, in: picture),
            bar.image.dataProvider?.data == before
          {
            save(bar.image, folder.appendingPathComponent("toolbar-\(look)-\(colour.rawValue).png"))
            if colour == colours[0] {
              let text = "sheet \(bar.sheet.0) \(bar.sheet.1) \(bar.sheet.2)\nbar \(bar.height)\n"
              try? text.write(
                to: folder.appendingPathComponent("toolbar-\(look).txt"), atomically: true, encoding: .utf8)
            }
          } else {
            print("The title bar changed between two pictures of it, \(look) in \(colour.rawValue): pictured again")
            return step(i)
          }
          step(i + 1)
        }
      }
      step(0)
    }

    /// The window's title bar cut from its picture (two pixels a point): its buttons, then its toolbar from Pointer to
    /// Record, with the title and the room around it left out, 14 points apart. Also the colour of the sheet under
    /// the bar, beside the picture, and the bar's height in points.
    private static func titleBarStrip(of window: NSWindow, in picture: CGImage) -> (
      image: CGImage, sheet: (Int, Int, Int), height: Int
    )? {
      guard let frameView = window.contentView?.superview, let zoom = window.standardWindowButton(.zoomButton),
        let toolbar = window.toolbar
      else { return nil }
      func box(_ view: NSView) -> NSRect { view.convert(view.bounds, to: frameView) }
      func item(_ id: NSToolbarItem.Identifier) -> NSView? { toolbar.items.first { $0.itemIdentifier == id }?.view }
      guard let first = item(.pointer), let last = item(.record) ?? item(.replay) else { return nil }
      let bar = window.barOverContent.rounded()
      let height = Int(bar) * 2
      let lights = Int((box(zoom).maxX + 8).rounded()) * 2
      let from = Int((box(first).minX - 2).rounded()) * 2
      let to = Int((box(last).maxX + 6).rounded()) * 2
      let gap = 14 * 2
      let width = lights + gap + (to - from)
      guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
        let left = picture.cropping(to: CGRect(x: 0, y: 0, width: lights, height: height)),
        let right = picture.cropping(to: CGRect(x: from, y: 0, width: to - from, height: height)),
        let filler = picture.cropping(to: CGRect(x: lights, y: 0, width: 2, height: height))
      else { return nil }
      context.draw(left, in: CGRect(x: 0, y: 0, width: lights, height: height))
      context.draw(filler, in: CGRect(x: lights, y: 0, width: gap, height: height))
      context.draw(right, in: CGRect(x: lights + gap, y: 0, width: to - from, height: height))
      // The sheet's colour a little under the bar, at the window's left edge, where nothing else is drawn.
      var pixel = [UInt8](repeating: 0, count: 4)
      if let spot = picture.cropping(to: CGRect(x: 12, y: height + 12, width: 1, height: 1)),
        let one = CGContext(
          data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: sRGB,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      {
        one.draw(spot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
      }
      if ToolbarLook.glass {
        wordsLit(context, from: lights + gap)
        onWordsCleared(context, from: lights + gap)
      }
      guard let image = context.makeImage() else { return nil }
      return (image, (Int(pixel[0]), Int(pixel[1]), Int(pixel[2])), Int(bar))
    }

    /// In macOS 26's look a picture drawn off the screen has the words of a segment that's on white over the same words
    /// in black a little apart, so each letter has a dark rim of the accent, which is all that reads in a small
    /// picture. The screen draws them white on the accent, and dark on Yellow (`ThemeColor.takesDarkWords`). In the
    /// segments that are on (the columns where the accent fills most of the bar's middle, between its first and last
    /// row of accent), the accent darkened is drawn as the accent, and on Yellow the accent lightened towards white is
    /// drawn as far towards the words' dark instead, symbols with them, as the screen draws them.
    private static func onWordsCleared(_ context: CGContext, from left: Int) {
      guard let data = context.data else { return }
      var accent = (0.0, 0.0, 0.0)
      NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
        if let c = ThemeColor.color.usingColorSpace(.sRGB) {
          accent = (Double(c.redComponent) * 255, Double(c.greenComponent) * 255, Double(c.blueComponent) * 255)
        }
      }
      let dark = ThemeColor.takesDarkWords
      let width = context.width
      let height = context.height
      let row = context.bytesPerRow
      let pixels = data.bindMemory(to: UInt8.self, capacity: row * height)
      func colour(_ x: Int, _ y: Int) -> (Double, Double, Double) {
        let i = y * row + x * 4
        return (Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2]))
      }
      func far(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
        max(abs(a.0 - b.0), abs(a.1 - b.1), abs(a.2 - b.2))
      }
      let band = (height / 5)..<(height * 4 / 5)
      for x in left..<width {
        let rows = band.filter { far(colour(x, $0), accent) <= 6 }
        guard let top = rows.first, let bottom = rows.last, rows.count * 10 >= band.count * 3 else { continue }
        for y in top...bottom {
          let p = colour(x, y)
          let i = y * row + x * 4
          // The accent darkened by `t`, or lightened towards white by `s`: whichever it's nearer.
          func along(_ to: (Double, Double, Double)) -> (Double, Double) {
            let d = (to.0 - accent.0, to.1 - accent.1, to.2 - accent.2)
            let length = d.0 * d.0 + d.1 * d.1 + d.2 * d.2
            guard length > 0 else { return (0, .infinity) }
            let t = max(0, min(1, ((p.0 - accent.0) * d.0 + (p.1 - accent.1) * d.1 + (p.2 - accent.2) * d.2) / length))
            return (t, far(p, (accent.0 + t * d.0, accent.1 + t * d.1, accent.2 + t * d.2)))
          }
          let (t, offDark) = along((0, 0, 0))
          let (s, offLight) = along((255, 255, 255))
          var new: (Double, Double, Double)?
          if offDark <= 10, offDark <= offLight, t > 0 {
            new = accent  // the rim: gone
          } else if dark, offLight <= 10, s > 0 {
            let ink = 0.85  // the system's label colour on a light accent: black at 85%
            new = (accent.0 * (1 - s * ink), accent.1 * (1 - s * ink), accent.2 * (1 - s * ink))
          }
          if let new {
            (pixels[i], pixels[i + 1], pixels[i + 2]) = (UInt8(new.0.rounded()), UInt8(new.1.rounded()), UInt8(new.2.rounded()))
          }
        }
      }
    }

    /// In macOS 26's look a picture drawn off the screen has the words of segments that aren't on in near black on
    /// their platter's flat fill, where the screen shows them white (AGENTS.md, "Pictures of the window without a
    /// window"). Their grey pixels darker than the fill are drawn as light as they're dark, the fill's grey to white,
    /// so their edges stay as smooth. Only grey: the segments that are on, the traces' dots and the symbols keep
    /// theirs.
    private static func wordsLit(_ context: CGContext, from left: Int) {
      guard let data = context.data else { return }
      let width = context.width
      let height = context.height
      let row = context.bytesPerRow
      let pixels = data.bindMemory(to: UInt8.self, capacity: row * height)
      // The platters' grey: the commonest grey among the buttons, darker than the bar around them.
      var counts = [Int](repeating: 0, count: 256)
      for y in (height / 5)..<(height * 4 / 5) {
        for x in left..<width {
          let i = y * row + x * 4
          let (r, g, b) = (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
          if max(r, g, b) - min(r, g, b) <= 2, r >= 10, r <= 60 { counts[r] += 1 }
        }
      }
      let fill = Double(counts.indices.max { counts[$0] < counts[$1] } ?? 37)
      for y in (height / 5)..<(height * 4 / 5) {
        for x in left..<width {
          let i = y * row + x * 4
          let (r, g, b) = (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
          guard max(r, g, b) - min(r, g, b) <= 6, Double(max(r, g, b)) < fill - 3 else { continue }
          let lit = UInt8(min(255, fill + (fill - Double(r)) / fill * (255 - fill)))
          (pixels[i], pixels[i + 1], pixels[i + 2]) = (lit, lit, lit)
        }
      }
    }

    /// The window in front, the peak hold on with labels, the Last recording link showing: a picture after each frame,
    /// then the GIF the editor would make of them all (New peak capture from the first), and the app quits.
    static func window(
      _ window: NSWindow, frames folder: URL, show: @escaping (CGImage) -> Void, made: @escaping (URL) -> Void,
      peaks: @escaping (PeakHold.State?) -> Void, say: @escaping (String?) -> Void,
      toolbar: @escaping () -> String = { "" }, status: (Status) -> Void,
      type: @escaping (NSEvent) -> Void = { _ in }, glow: @escaping (CGFloat) -> Void = { _ in },
      making: @escaping (String?) -> Void = { _ in },
      connect: @escaping (ConnectStep) -> Void = { _ in },
      peakRowsCount: @escaping () -> Int = { 0 }
    ) {
      guard let out = environment["TINYSA_SCREEN_EDITOR_SNAPSHOTS"].map({ URL(fileURLWithPath: $0) }) else { exit(1) }
      let frames = frames(in: folder)
      guard let first = frames.first else {
        print("No frames in \(folder.path)")
        exit(1)
      }
      let pictures = out.appendingPathComponent("window")
      try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
      // Dark as the README's pictures have it, whatever the Mac's is, unless told.
      if let look = lookAsked { NSApp.appearance = NSAppearance(named: look) }
      // As with the Mac's Reduce transparency on, whatever the Mac has (TINYSA_SCREEN_SHOWCASE_REDUCE_TRANSPARENCY=1).
      if environment["TINYSA_SCREEN_SHOWCASE_REDUCE_TRANSPARENCY"] != nil {
        Frost.reducesTransparency = { true }
        (window.contentView as? ScreenAndList)?.updateWash()
      }
      let defaults = Preferences.defaults
      // "list": Labels with the Side List, as Peaks › List was up to 1.7.
      let asked = environment["TINYSA_SCREEN_SHOWCASE_DISPLAY"] ?? (themeArtAsked ? "list" : "labels")
      let sideList = asked == "list"
      let display = sideList ? .labels : PeakDisplay(rawValue: asked)
      defaults.set(display != nil, forKey: Preferences.Key.peakHold)
      defaults.set((display ?? .labels).rawValue, forKey: Preferences.Key.peakDisplay)
      defaults.set(sideList, forKey: Preferences.Key.sideList)
      if let title = environment["TINYSA_SCREEN_SHOWCASE_TITLE"] { window.title = title }
      // The window as with a tinySA Ultra on USB (Waterfall can be pressed), or lent to a program while the note says
      // so, as the session tells it (but for the analyzer's name).
      let note = environment["TINYSA_SCREEN_SHOWCASE_NOTE"]
      status(
        Status(
          source: "tinySA Ultra", note: note, why: note == nil ? nil : "lent", controllable: note == nil,
          tunable: note == nil, instrument: note == nil ? .tinySA : nil))
      say(note)
      defaults.set(300, forKey: Preferences.Key.peakWindow)
      defaults.set(count, forKey: Preferences.Key.peakCount)
      show(first.image)
      let width = Double(environment["TINYSA_SCREEN_SHOWCASE_WIDTH"] ?? "") ?? 960
      let list = sideList ? PeakListView.headerWidth(.small, markers: false) : 0  // the window wider for the list, as the app makes it
      let sides = PictureSides.window(list: sideList ? PeakList().sideRoom : 0).width  // the picture `width` wide
      window.setContentSize(NSSize(width: width + list + sides, height: width * 2 / 3 + window.barOverContent))
      // The whole window at one size (TINYSA_SCREEN_SHOWCASE_SIZE=1280x800, the list within it), for pictures that are
      // to match others.
      let themeArtSize = themeArtAsked ? (ToolbarLook.glass ? "1400x800" : "1250x800") : ""
      let size = (environment["TINYSA_SCREEN_SHOWCASE_SIZE"] ?? themeArtSize).split(separator: "x").compactMap {
        Double($0)
      }
      if size.count == 2 {
        window.setFrame(NSRect(origin: window.frame.origin, size: NSSize(width: size[0], height: size[1])), display: false)
      }
      // Placed on a Retina screen, if there is one, so that what's drawn in layers is drawn at two pixels a point too.
      let corner = (environment["TINYSA_SCREEN_SHOWCASE_ORIGIN"] ?? "").split(separator: ",").compactMap { Double($0) }
      if onScreen != nil, corner.count == 2 {
        window.setFrameOrigin(NSPoint(x: corner[0], y: corner[1]))
      } else if let retina = NSScreen.screens.first(where: { $0.backingScaleFactor >= 2 }) {
        let frame = retina.visibleFrame
        window.setFrameOrigin(NSPoint(x: frame.midX - window.frame.width / 2, y: frame.midY - window.frame.height / 2))
      }
      if onScreen != nil {
        // On the screen: over once the window is closed.
        NotificationCenter.default.addObserver(
          forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { _ in exit(0) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if let asked = environment["TINYSA_SCREEN_SHOWCASE_BACKDROP"] {
          let area = (environment["TINYSA_SCREEN_SHOWCASE_BACKDROP_FRAME"] ?? "").split(separator: ",").compactMap { Double($0) }
          let frame =
            area.count == 4
            ? NSRect(x: area[0], y: area[1], width: area[2], height: area[3]) : (window.screen ?? NSScreen.screens[0]).frame
          backdrop = Backdrop(asked.split(separator: ",").map(String.init), frame: frame, behind: window)
        }
      } else {
        EditorDemo.drawInFront(window)
      }
      ToolbarLook.drawnInFront = true
      ToolbarLook.redraw(window.toolbar)
      // The Last recording link, unless TINYSA_SCREEN_SHOWCASE_NO_LINK: without it the toolbar has its room.
      if environment["TINYSA_SCREEN_SHOWCASE_NO_LINK"] == nil, !themeArtAsked {
        made(out.appendingPathComponent("tinySA 2026-11-28 at 09.41.07.gif"))
      }
      let labels = Labels()
      let hold = PeakHold(readsLabels: false)
      // Peak hold time 300 s, or TINYSA_SCREEN_SHOWCASE_HOLD's seconds (10: labels leave every few seconds).
      hold.window = environment["TINYSA_SCREEN_SHOWCASE_HOLD"].flatMap(Double.init) ?? 300
      hold.peakCount = count
      // TINYSA_SCREEN_SHOWCASE_MAIN_WATCH: each time the main thread was held over 50 ms as the frames play, printed.
      if environment["TINYSA_SCREEN_SHOWCASE_MAIN_WATCH"] != nil {
        var last = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { _ in
          let now = CACurrentMediaTime()
          if now - last > 0.05 { print(String(format: "MAIN held %.0f ms", (now - last) * 1000)) }
          last = now
        }
        RunLoop.main.add(timer, forMode: .common)
      }
      func step(_ i: Int) {
        guard i < frames.count else { return typing() }
        let frame = frames[i]
        show(frame.image)
        hold.add(frame.screen, at: frame.time, labels: themeArtBarsOnly ? nil : labels.scale(of: frame.screen))
        if display != nil { peaks(hold.state) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
          save(picture(of: window), pictures.appendingPathComponent(String(format: "%04d.png", i)))
          step(i + 1)
        }
      }
      // Keys typed on the Mac's keyboard over the last frame (TINYSA_SCREEN_SHOWCASE_TYPING), as the window gets them:
      // a picture after each, `typing-N.png`.
      func typing() {
        let keys = Array(environment["TINYSA_SCREEN_SHOWCASE_TYPING"] ?? "")
        func key(_ i: Int) {
          guard i < keys.count else { return environment["TINYSA_SCREEN_SHOWCASE_CLICKS"] == nil ? finish() : clicks() }
          let characters = String(keys[i])
          let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0)
          if let event { type(event) }
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            save(picture(of: window), pictures.appendingPathComponent("typing-\(i + 1).png"))
            key(i + 1)
          }
        }
        key(0)
      }
      // Send Clicks to the tinySA turned off and on each way the person can (TINYSA_SCREEN_SHOWCASE_CLICKS): its
      // shortcut, its menu item, then Settings' switch, which writes the setting; a picture after each, `clicks-N.png`,
      // its note over the picture. Put back as it was.
      func clicks() {
        let was = Preferences.controlEnabled
        let menu = NSApp.mainMenu
        let item = menu?.items.compactMap(\.submenu).flatMap(\.items).first {
          $0.action == #selector(AppDelegate.toggleControl(_:))
        }
        let key = Shortcut.sendClicks
        let event = NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: window.windowNumber, context: nil, characters: key.key, charactersIgnoringModifiers: key.key,
          isARepeat: false, keyCode: 40)
        let ways: [(String, () -> Void)] = [
          ("its shortcut", { print("handled: \(event.map { menu?.performKeyEquivalent(with: $0) == true } == true)") }),
          (
            "its menu item",
            { if let item, let menu = item.menu { menu.performActionForItem(at: menu.index(of: item)) } }
          ),
          ("Settings", { Preferences.controlEnabled.toggle() }),
        ]
        func way(_ i: Int) {
          guard i < ways.count else {
            Preferences.controlEnabled = was
            return finish()
          }
          ways[i].1()
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let now = Preferences.controlEnabled ? "on" : "off"
            print("clicks-\(i + 1).png: by \(ways[i].0), Send Clicks to the tinySA \(now)")
            save(picture(of: window), pictures.appendingPathComponent("clicks-\(i + 1).png"))
            way(i + 1)
          }
        }
        way(0)
      }
      func finish() {
        print("Pictured \(frames.count) frames of the window, \(Int(window.frame.width)) × \(Int(window.frame.height))")
        // The scene for no tinySA in the window (TINYSA_SCREEN_SHOWCASE_CONNECT=0.3,2.9,still), a picture at each of
        // these seconds of its turn, "still" the one with Reduce Motion: `connect-<seconds>.png`.
        if let moments = environment["TINYSA_SCREEN_SHOWCASE_CONNECT"]?.split(separator: ",") {
          connect(.none)
          DispatchQueue.main.asyncAfter(deadline: .now() + ConnectSceneRule.wait + 0.2) {
            for moment in moments {
              ConnectSceneView.reducesMotion = { moment == "still" }
              connect(.at(Double(moment)))
              save(picture(of: window), pictures.appendingPathComponent("connect-\(moment).png"))
            }
            connect(.found)
            save(picture(of: window), pictures.appendingPathComponent("connect-found.png"))
            exit(0)
          }
          return
        }
        // The pictures Settings' themes are drawn from (TINYSA_SCREEN_SHOWCASE_THEME_ART, a folder): `ThemeArtwork`.
        if let folder = environment["TINYSA_SCREEN_SHOWCASE_THEME_ART"], let last = frames.last {
          return themeArt(window: window, last: last, hold: hold.state, folder: URL(fileURLWithPath: folder))
        }
        // Last recording's glow (TINYSA_SCREEN_SHOWCASE_GLOW=<pictures a second>, ",still" after it for the one with
        // Reduce Motion): a picture of the window at each moment of it, `glow/NNNN.png`, then as it was.
        if let asked = environment["TINYSA_SCREEN_SHOWCASE_GLOW"], let rate = Double(asked.split(separator: ",")[0]),
          rate > 0
        {
          let still = asked.contains("still")
          let folder = pictures.appendingPathComponent("glow")
          try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
          let count = Int((ThumbnailGlow.duration(reducedMotion: still) * rate).rounded(.up))
          for k in 0...count {
            glow(ThumbnailGlow.level(at: Double(k) / rate, reducedMotion: still))
            save(picture(of: window), folder.appendingPathComponent(String(format: "%04d.png", k)))
          }
          glow(0)
          print("Pictured Last recording's glow: \(count + 1) pictures at \(Int(rate)) a second")
        }
        // A GIF saved as the app saves one (TINYSA_SCREEN_SHOWCASE_SAVE=<a GIF>), what the main thread does printed.
        if let saved = environment["TINYSA_SCREEN_SHOWCASE_SAVE"] {
          watchSave(URL(fileURLWithPath: saved), making: making, made: made)
          return
        }
        // What the title bar holds, beside the pictures: for a check of them (`AppDelegate.toolbarReport`).
        try? toolbar().write(to: pictures.appendingPathComponent("toolbar.txt"), atomically: true, encoding: .utf8)
        if environment["TINYSA_SCREEN_SHOWCASE_STILL"] != nil, let last = frames.last, let state = hold.state {
          var shown = look
          if display == .box { shown.readouts = .box }  // as the window showed them
          let options = GIFOptions(scale: 2, showsDate: false, showsTime: false, peaks: shown)
          save(
            GIF.still(last.screen, caption: Caption(clock: last.time), options: options, peaks: state).image(),
            out.appendingPathComponent("still.png"))
        }
        if environment["TINYSA_SCREEN_SHOWCASE_NOGIF"] == nil, !themeArtAsked,
          let (clip, _) = recording(frames, labels: labels, began: 0)
        {
          var options = GIFOptions(
            scale: 2, showsDate: true, showsTime: true, showsElapsed: true, showsProgress: true, loops: true,
            pauseAtEnd: 3, peaks: look)
          options.theme = lookAsked == .aqua ? .light : .dark  // as Match Window makes it
          let hold = GIFHold(seconds: clip.lastHoldSeconds ?? 0, fresh: true, count: count)
          let whole = Trim(clip, began: clip.start, leadIn: 0)
          if let gif = GIF.make(hold.apply(to: clip, trim: whole), options: options) {
            try? gif.data.write(to: out.appendingPathComponent("app.gif"))
            print("The app's GIF: \(gif.data.count / 1024) KB, \(gif.width) × \(gif.height), \(gif.duration) s")
          }
        }
        if let onScreen {
          let frame = window.frame
          print(
            "On the screen for \(Int(onScreen)) seconds: the window at \(Int(frame.minX)),\(Int(frame.minY)), "
              + "\(Int(frame.width)) × \(Int(frame.height))")
          fflush(stdout)
          // Last recording's glow held at a level on the screen (TINYSA_SCREEN_SHOWCASE_GLOW_HOLD=0.5), to look at:
          // a glow under way moves on too fast to capture.
          if let held = environment["TINYSA_SCREEN_SHOWCASE_GLOW_HOLD"].flatMap(Double.init) {
            glow(CGFloat(min(max(held, 0), 1)))
          }
          DispatchQueue.main.asyncAfter(deadline: .now() + onScreen) { exit(0) }
          return
        }
        exit(0)
      }
      // The app's CPU time while the frames play at their own pace (TINYSA_SCREEN_SHOWCASE_CPU=<seconds>), with no
      // pictures: the recording played once at once for a long list (TINYSA_SCREEN_SHOWCASE_CPU_LOOPS times, 3),
      // then at its pace (_CPU_SPEED times faster, 1) for that long, then the last frame left still for _CPU_QUIET
      // seconds (30). Peak hold time is _CPU_HOLD seconds (10), and Peak sounds play as it's measured, silent, unless
      // _CPU_SOUNDS=0. It prints the process's CPU seconds and the main thread's for each part.
      func cpuRun(_ seconds: TimeInterval) {
        hold.window = Double(environment["TINYSA_SCREEN_SHOWCASE_CPU_HOLD"] ?? "") ?? 10
        Preferences.peakSounds = false
        let loops = Int(environment["TINYSA_SCREEN_SHOWCASE_CPU_LOOPS"] ?? "") ?? 3
        let quiet = Double(environment["TINYSA_SCREEN_SHOWCASE_CPU_QUIET"] ?? "") ?? 30
        let speed = Double(environment["TINYSA_SCREEN_SHOWCASE_CPU_SPEED"] ?? "") ?? 1
        let length = (frames.last?.time.timeIntervalSince(first.time) ?? 0) + 0.5
        // A frame of loop `k`, at its time moved on by the loops before.
        func feed(_ frame: Frame, loop k: Int) {
          show(frame.image)
          let time = frame.time.addingTimeInterval(Double(k) * length)
          hold.add(frame.screen, at: time, labels: labels.scale(of: frame.screen))
          peaks(hold.state)
        }
        for k in 0..<loops { for frame in frames { feed(frame, loop: k) } }
        let mainThread = mach_thread_self()
        func used() -> (process: Double, main: Double) {
          var usage = rusage()
          getrusage(RUSAGE_SELF, &usage)
          func seconds(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
          var info = thread_basic_info()
          var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
          _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
              thread_info(mainThread, thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
            }
          }
          func seconds(_ t: time_value_t) -> Double { Double(t.seconds) + Double(t.microseconds) / 1e6 }
          let process = seconds(usage.ru_utime) + seconds(usage.ru_stime)
          return (process, seconds(info.user_time) + seconds(info.system_time))
        }
        func report(_ what: String, from start: (process: Double, main: Double), over wall: TimeInterval) {
          let now = used()
          print(
            String(
              format: "CPU %@: %.2f s in %.0f s (%.1f%%), main thread %.2f s (%.1f%%), %d rows", what,
              now.process - start.process, wall, 100 * (now.process - start.process) / wall, now.main - start.main,
              100 * (now.main - start.main) / wall, peakRowsCount()))
        }
        // Settled a moment after the long list's marks, then measured.
        DispatchQueue.main.asyncAfter(deadline: .now() + NewMark.barEnds + 1) {
          MainActor.assumeIsolated { measure() }
        }
        func measure() {
          Preferences.peakSounds = environment["TINYSA_SCREEN_SHOWCASE_CPU_SOUNDS"] != "0"
          let began = Date()
          let start = used()
          // A file made as it's measured (_CPU_MARK), for a sample of that part.
          if let mark = environment["TINYSA_SCREEN_SHOWCASE_CPU_MARK"] {
            FileManager.default.createFile(atPath: mark, contents: nil)
          }
          @MainActor func play(_ i: Int, loop k: Int) {
            let elapsed = Date().timeIntervalSince(began)
            guard elapsed < seconds else {
              report("playing", from: start, over: elapsed)
              let still = used()
              let stillBegan = Date()
              DispatchQueue.main.asyncAfter(deadline: .now() + quiet) {
                MainActor.assumeIsolated {
                  report("still", from: still, over: Date().timeIntervalSince(stillBegan))
                  exit(0)
                }
              }
              return
            }
            feed(frames[i], loop: k)
            let (next, loop) = i + 1 < frames.count ? (i + 1, k) : (0, k + 1)
            let wait = i + 1 < frames.count ? frames[i + 1].time.timeIntervalSince(frames[i].time) : 0.5
            DispatchQueue.main.asyncAfter(deadline: .now() + max(wait / speed, 0.01)) {
              MainActor.assumeIsolated { play(next, loop: loop) }
            }
          }
          play(0, loop: loops)
        }
      }
      // The Last recording link's pulse over, the labels of the first frame read (the first read takes a while).
      DispatchQueue.main.asyncAfter(deadline: .now() + (onScreen == nil ? 5.5 : 0.5)) {
        _ = labels.scale(of: first.screen)
        if onScreen == nil { EditorDemo.drawInFront(window, again: true) }  // on another screen, it may have lost it
        if let cpu = environment["TINYSA_SCREEN_SHOWCASE_CPU"].flatMap(Double.init) { cpuRun(cpu) } else { step(0) }
      }
    }

    /// A GIF saved as the app saves one: Saving… for a second, then the GIF written, and Last recording's picture and
    /// glow. Printed as they come, from when Saving… began: Last recording's pictures, its glow, and each time the main
    /// thread was held over 50 ms. The app quits a second after the glow ends, or after 90 seconds.
    static func watchSave(_ url: URL, making: @escaping (String?) -> Void, made: @escaping (URL) -> Void) {
      let start = ProcessInfo.processInfo.systemUptime
      func say(_ words: String) {
        print(String(format: "%6.3f ", ProcessInfo.processInfo.systemUptime - start) + words)
        fflush(stdout)
      }
      var saved = false
      LastRecordingButton.watch = { words in
        say(words)
        if saved, words == "glow ends" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(0) } }
      }
      final class Beat { var last = ProcessInfo.processInfo.systemUptime }
      let beat = Beat()
      let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { _ in
        let now = ProcessInfo.processInfo.systemUptime
        if now - beat.last > 0.05 { say("the main thread was held \(Int(((now - beat.last) * 1000).rounded())) ms") }
        beat.last = now
      }
      RunLoop.main.add(timer, forMode: .common)
      say("Saving…")
      making("Saving…")
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        say("written: \(url.lastPathComponent)")
        saved = true
        made(url)
        making(nil)
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 90) { exit(0) }
    }

    /// What's behind the showcase's window on the screen (TINYSA_SCREEN_SHOWCASE_BACKDROP), kept while it's up.
    private static var backdrop: Backdrop?

    /// A plain window behind the showcase's window on the screen, to see the frost and the glass over known
    /// colours: TINYSA_SCREEN_SHOWCASE_BACKDROP lists what it shows, each "red", a colour as #RRGGBB or a picture's
    /// file, with commas between. A click on it shows the next, and the first again after the last. It covers the
    /// window's screen, or TINYSA_SCREEN_SHOWCASE_BACKDROP_FRAME ("x,y,width,height" in the screen's points). It never
    /// becomes the key window, so the showcase's window stays the active one.
    final class Backdrop: NSView {
      private let shown: [String]
      private var index = 0
      private let panel: NSWindow
      private weak var front: NSWindow?

      init(_ shown: [String], frame: NSRect, behind front: NSWindow) {
        self.shown = shown.isEmpty ? ["red"] : shown
        self.front = front
        panel = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        super.init(frame: NSRect(origin: .zero, size: frame.size))
        wantsLayer = true
        layer?.contentsGravity = .resizeAspectFill
        layer?.masksToBounds = true
        panel.isReleasedWhenClosed = false
        panel.contentView = self
        panel.setFrame(frame, display: false)
        show()
      }

      required init?(coder: NSCoder) { fatalError("not from a nib") }

      override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

      override func mouseDown(with event: NSEvent) {
        index = (index + 1) % shown.count
        show()
      }

      private func show() {
        let what = shown[index]
        var colour = NSColor(srgbRed: 0xD0 / 255.0, green: 0x20 / 255.0, blue: 0x20 / 255.0, alpha: 1)
        var picture: CGImage?
        if what.hasPrefix("#"), let rgb = UInt32(what.dropFirst(), radix: 16) {
          colour = NSColor(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
        } else if what != "red", let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: what) as CFURL, nil) {
          picture = CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        layer?.backgroundColor = colour.cgColor
        layer?.contents = picture
        // Right behind the showcase's window, where a click on it would have brought it forward.
        if let front { panel.order(.below, relativeTo: front.windowNumber) } else { panel.orderFront(nil) }
        print("Backdrop \(index + 1) of \(shown.count): \(what)")
        fflush(stdout)
      }
    }

    // MARK: The editor

    /// The editor on a recording of the frames, begun TINYSA_SCREEN_SHOWCASE_BEGAN seconds after the first (5), its GIF
    /// from 5 seconds before that: as it opens, playing, its start dragged back and played again. True when asked.
    static func editorIfAsked() -> Bool {
      guard let folder = environment["TINYSA_SCREEN_SHOWCASE_EDITOR"],
        let out = environment["TINYSA_SCREEN_EDITOR_SNAPSHOTS"].map({ URL(fileURLWithPath: $0) })
      else { return false }
      let app = NSApplication.shared
      app.setActivationPolicy(.prohibited)  // nothing shown: no window, no icon in the Dock
      // Dark, as the README's pictures have it, whatever the Mac's is, or with TINYSA_SCREEN_SHOWCASE_LOOK=light light,
      // its GIF too.
      app.appearance = NSAppearance(named: lookAsked ?? .darkAqua)
      app.mainMenu = makeMenuBar()
      Preferences.register()
      Preferences.defaults.set(GIFPeaks.labels.rawValue, forKey: Preferences.Key.gifPeaks)
      Preferences.defaults.set(true, forKey: Preferences.Key.gifFreshPeaks)
      Preferences.defaults.set(count, forKey: Preferences.Key.peakCount)
      let frames = frames(in: URL(fileURLWithPath: folder))
      let began = Double(environment["TINYSA_SCREEN_SHOWCASE_BEGAN"] ?? "") ?? 5
      guard let (clip, start) = recording(frames, labels: Labels(), began: began) else {
        print("No recording of the frames in \(folder)")
        exit(1)
      }
      let pictures = out.appendingPathComponent("editor")
      try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
      // The window it opens over, never shown either: on a Retina screen, if there is one, so the editor's sized for
      // one and what's drawn in layers is drawn at two pixels a point.
      let parent = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 660, height: 760), styleMask: [.titled, .closable], backing: .buffered,
        defer: false)
      if let retina = NSScreen.screens.first(where: { $0.backingScaleFactor >= 2 }) {
        let frame = retina.visibleFrame
        parent.setFrameOrigin(NSPoint(x: frame.midX - parent.frame.width / 2, y: frame.midY - parent.frame.height / 2))
      }
      let model = TrimModel(clip: clip, began: start, trim: Trim(clip, began: start, leadIn: 5))
      let editor = EditorWindow(model: model, note: nil, inFront: true) { _ in exit(0) }
      editor.show(over: parent)
      // The editor at a content size of its own for the whole run (TINYSA_SCREEN_SHOWCASE_EDITOR_SIZE=1030x1000), in
      // place of the first size the app gives it on this Mac's screen.
      let asked = (environment["TINYSA_SCREEN_SHOWCASE_EDITOR_SIZE"] ?? "").split(separator: "x").compactMap {
        Double($0)
      }
      if asked.count == 2 { editor.window.setContentSize(NSSize(width: asked[0], height: asked[1])) }
      EditorDemo.drawInFront(editor.window)
      // The editor at given content sizes instead (TINYSA_SCREEN_SHOWCASE_EDITOR_SIZES="1036x1037,860x1100"): pictured
      // once at each, a moment after it's laid out, as `size-WxH.png`; then the app quits.
      // Each picture, and the script below, waits for the editor's peaks and its estimated size, at most
      // TINYSA_SCREEN_SHOWCASE_EDITOR_WAIT seconds (120).
      let longest = Double(environment["TINYSA_SCREEN_SHOWCASE_EDITOR_WAIT"] ?? "") ?? 120
      if let sizes = environment["TINYSA_SCREEN_SHOWCASE_EDITOR_SIZES"] {
        let wanted = sizes.split(separator: ",").compactMap { size -> NSSize? in
          let parts = size.split(separator: "x").compactMap { Double($0) }
          return parts.count == 2 ? NSSize(width: parts[0], height: parts[1]) : nil
        }
        func pose(_ index: Int) {
          guard index < wanted.count else { exit(0) }
          editor.window.setContentSize(wanted[index])
          whenEditorReady(model, longest: longest) {
            let name = "size-\(Int(wanted[index].width))x\(Int(wanted[index].height)).png"
            save(picture(of: editor.window), pictures.appendingPathComponent(name))
            print("Pictured the editor at \(editor.window.contentLayoutRect.size): \(name)")
            pose(index + 1)
          }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { pose(0) }
        app.run()
        return true
      }
      var n = 0
      var firstPicture: Date?
      // Drawn on the main thread, written off it, in order, so that what's played and dragged goes on at its own pace
      // meanwhile (playing goes by the clock, not by the pictures).
      let picturing = DispatchQueue(label: "showcase pictures")
      let timer = Timer(timeInterval: 0.2, repeats: true) { _ in
        MainActor.assumeIsolated {
          if firstPicture == nil { firstPicture = Date() }
          let file = pictures.appendingPathComponent(String(format: "%04d.png", n))
          let drawn = picture(of: editor.window)
          picturing.async { save(drawn, file) }
          n += 1
        }
      }
      func finish() {
        timer.invalidate()
        picturing.sync {}  // the pictures still being taken
        let size = editor.window.frame.size
        let seconds = Date().timeIntervalSince(firstPicture ?? Date())
        print(
          "Pictured the editor \(n) times in \(String(format: "%.1f", seconds)) s (one each 0.2 s asked), "
            + "\(Int(size.width)) × \(Int(size.height))")
        exit(0)
      }
      // Pictures from when it's ready, the script's times from there: the first step's wait is the drawing's.
      let ready: (TimeInterval, () -> Void) = (0.5, { RunLoop.main.add(timer, forMode: .common) })
      let steps: [(TimeInterval, () -> Void)]
      if let dragTo = Double(environment["TINYSA_SCREEN_SHOWCASE_DRAG_TO"] ?? ""), let first = frames.first {
        // The start dragged back at once, far into what was kept before Record: eased, slow away and slow in, the
        // picture showing the frame under the handle all the way; then played from there.
        let from = model.trim.start
        let back = first.time.addingTimeInterval(dragTo).timeIntervalSince(from)
        let moves = 40
        steps =
          [ready, (1.5, { model.beginDrag() })]
          + (1...moves).map { k in
            (0.1, {
              let x = Double(k) / Double(moves)
              model.moveStart(to: from.addingTimeInterval(back * x * x * (3 - 2 * x)))
            })
          } + [
            (0.1, { model.endDrag() }),
            (1.2, { model.play() }),
            (Double(environment["TINYSA_SCREEN_SHOWCASE_PLAY"] ?? "") ?? 8, finish),
          ]
      } else {
        let startDragged = model.trim.start.addingTimeInterval(-6)
        steps =
          [ready, (1.5, { model.play() }), (9, { model.pause() }), (0.8, { model.beginDrag() })]
          + (1...15).map { k in
            // Each step a share of the way left: the last there.
            (0.1, {
              let left = startDragged.timeIntervalSince(model.trim.start)
              model.moveStart(to: model.trim.start.addingTimeInterval(left / Double(16 - k)))
            })
          } + [(0.1, { model.endDrag() }), (2.5, { model.play() }), (9, finish)]
      }
      func run(_ index: Int) {
        guard index < steps.count else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + steps[index].0) {
          steps[index].1()
          run(index + 1)
        }
      }
      whenEditorReady(model, longest: longest) { run(0) }
      app.run()
      return true
    }

    // MARK: Custom Span

    /// Custom Span as the README shows it (TINYSA_SCREEN_SHOWCASE_SPAN set to a folder): a tinySA Ultra+ ZS406 at
    /// 902–928 MHz, the chart from 800 MHz to 1 GHz in the Americas' bands, the 915 MHz ISM band pointed at and
    /// described; pictured as `span.png` there, and the app quits. True when asked.
    static func spanIfAsked() -> Bool {
      guard let folder = environment["TINYSA_SCREEN_SHOWCASE_SPAN"] else { return false }
      let app = NSApplication.shared
      app.setActivationPolicy(.prohibited)  // nothing shown: no window, no icon in the Dock
      // Dark, as the README's pictures have it, whatever the Mac's is, unless TINYSA_SCREEN_SHOWCASE_LOOK says light.
      app.appearance = NSAppearance(named: lookAsked ?? .darkAqua)
      Preferences.register()
      SpanPickerWindow.demoInFront = true  // Set drawn as the default button in front
      SpanPickerWindow.show(
        over: nil, device: AnalyzerRange.of("tinySA ULTRA+ ZS406"),
        span: SweepRange(start: 902_000_000, stop: 928_000_000), cantSet: nil
      ) { _ in }
      guard let picker = SpanPickerWindow.shown else { return true }
      EditorDemo.drawInFront(picker.window)
      // On a Retina screen, if there is one, so that what's drawn in layers is drawn at two pixels a point.
      if let retina = NSScreen.screens.first(where: { $0.backingScaleFactor >= 2 }) {
        let frame = retina.visibleFrame
        let size = picker.window.frame.size
        picker.window.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
      }
      let model = picker.model
      model.region = .americas
      model.show(800e6, 1e9)
      model.hovered = ChartBand.all.first { $0.name.hasPrefix("915 MHz ISM") }
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        save(picture(of: picker.window), URL(fileURLWithPath: folder).appendingPathComponent("span.png"))
        let size = picker.window.frame.size
        print("Pictured Custom Span, \(Int(size.width)) × \(Int(size.height))")
        exit(0)
      }
      app.run()
      return true
    }

    // MARK: The band list

    /// Edit Band List as the README shows it (TINYSA_SCREEN_SHOWCASE_BANDS set to a folder): the built-in bands, the
    /// 915 MHz one selected, or as many more as TINYSA_SCREEN_SHOWCASE_BANDS_MORE says; the window as tall as it opens
    /// on the screen; pictured as `bands.png` there, and the app quits. True when asked.
    static func bandsIfAsked() -> Bool {
      guard let folder = environment["TINYSA_SCREEN_SHOWCASE_BANDS"] else { return false }
      let app = NSApplication.shared
      app.setActivationPolicy(.prohibited)  // nothing shown: no window, no icon in the Dock
      app.appearance = NSAppearance(named: .darkAqua)  // as the README's pictures have it, whatever the Mac's is
      Preferences.register()
      if let more = environment["TINYSA_SCREEN_SHOWCASE_BANDS_MORE"].flatMap(Int.init), more > 0 {
        var list = BandList.starting(saved: [])
        for n in 0..<more {
          let start = Int64(100 + 10 * n) * 1_000_000
          let band = BandPreset(name: "Band \(n + 1)", start: start, stop: start + 5_000_000)
          list.entries.append(BandList.Entry(band: band))
        }
        Preferences.bandList = list
      }
      let bands = BandListWindow.shared
      bands.show(device: AnalyzerRange.of("tinySA ULTRA+ ZS406"))
      guard let window = bands.window, let store = bands.store else { return true }
      // The line above the list on one line, and as tall as it opens at that width.
      window.setContentSize(NSSize(width: 780, height: window.contentView?.frame.height ?? 614))
      bands.fit(window)
      // On a Retina screen, if there is one, so that what's drawn in layers is drawn at two pixels a point.
      if let retina = NSScreen.screens.first(where: { $0.backingScaleFactor >= 2 }) {
        let frame = retina.visibleFrame
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
      }
      EditorDemo.drawInFront(window)
      if let band = store.list.entries.first(where: { $0.band?.name.hasPrefix("915 MHz") == true }) {
        store.selection = [band.id]
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
        save(picture(of: window), URL(fileURLWithPath: folder).appendingPathComponent("bands.png"))
        let size = window.frame.size
        print("Pictured Edit Band List, \(Int(size.width)) × \(Int(size.height))")
        exit(0)
      }
      app.run()
      return true
    }

    /// Last recording's preview pictured for a GIF (TINYSA_SCREEN_SHOWCASE_PREVIEW, a GIF's file), in dark and light
    /// (`preview-dark.png`, `preview-light.png` in the folder TINYSA_SCREEN_EDITOR_SNAPSHOTS names): what the popover
    /// holds, in a borderless window that's never shown. The popover's own frame and arrow aren't in it. It says
    /// which frame was picked.
    static func previewIfAsked() -> Bool {
      guard let file = environment["TINYSA_SCREEN_SHOWCASE_PREVIEW"], let folder = environment["TINYSA_SCREEN_EDITOR_SNAPSHOTS"]
      else { return false }
      let app = NSApplication.shared
      app.setActivationPolicy(.prohibited)  // nothing shown: no window, no icon in the Dock
      Preferences.register()
      try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
      let url = URL(fileURLWithPath: file)
      guard let read = RecordingPicture.busiest(of: url) else {
        print("\(file) isn't a picture")
        exit(1)
      }
      print("Picked frame \(read.index + 1) of \(read.count)")
      let recorded =
        GIFComment.text(of: url).flatMap(GIFComment.recorded(in:)) ?? (Date().addingTimeInterval(-24), Date())
      // Under a name as a recording's is, in the home folder's Downloads, so the picture shows a path of that kind,
      // or the path TINYSA_SCREEN_SHOWCASE_PREVIEW_PATH gives, as a long one.
      let shownAs = environment["TINYSA_SCREEN_SHOWCASE_PREVIEW_PATH"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser
          .appendingPathComponent("Downloads/tinySA 2026-12-12 at 10.42.31.gif")
      let content = RecordingPreview.Content(
        url: shownAs, frame: RecordingPicture.screen(of: read.image), recorded: recorded,
        viewer: LastRecordingOpener.viewer(for: url)?.name)
      // The toolbar's picture of it too, wide and narrow, at two pixels a point (`thumbnail-wide.png`).
      for (wide, name) in [(true, "wide"), (false, "narrow")] {
        let metrics = RecordingThumbnail.Metrics.current(wide: wide)
        let image = RecordingThumbnail.image(frame: read.image, metrics: metrics)
        let size = metrics.picture
        if let rep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
          samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
          bitsPerPixel: 0)
        {
          rep.size = size
          NSGraphicsContext.saveGraphicsState()
          NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
          image.draw(
            in: NSRect(origin: .zero, size: size), from: metrics.place, operation: .sourceOver, fraction: 1)
          NSGraphicsContext.restoreGraphicsState()
          save(rep.cgImage, URL(fileURLWithPath: folder).appendingPathComponent("thumbnail-\(name).png"))
        }
      }
      let looks: [(NSAppearance.Name, String)] = [(.darkAqua, "dark"), (.aqua, "light")]
      for (look, name) in looks {
        app.appearance = NSAppearance(named: look)
        let controller = RecordingPreviewController(content, screen: nil, backing: 2, room: NSSize(width: 960, height: 700))
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.borderless]
        window.backgroundColor = .windowBackgroundColor
        window.setContentSize(controller.view.fittingSize)
        window.contentView?.layoutSubtreeIfNeeded()
        save(Showcase.picture(of: window), URL(fileURLWithPath: folder).appendingPathComponent("preview-\(name).png"))
        let size = window.frame.size
        print("Pictured the preview, \(name), \(Int(size.width)) × \(Int(size.height))")
      }
      exit(0)
    }

    /// Settings pictured, every section in dark and light (`settings-recording-dark.png` and so on, in the folder
    /// TINYSA_SCREEN_SHOWCASE_SETTINGS names), its window drawn, never shown: as tall as TINYSA_SCREEN_SHOWCASE_HEIGHT
    /// says, in points (640 unless told), and as wide as TINYSA_SCREEN_SHOWCASE_SETTINGS_WIDTH says (its opening
    /// width).
    static func settingsIfAsked() -> Bool {
      guard let folder = environment["TINYSA_SCREEN_SHOWCASE_SETTINGS"] else { return false }
      let app = NSApplication.shared
      app.setActivationPolicy(.prohibited)  // nothing shown: no window, no icon in the Dock
      Preferences.register()
      try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
      // A tinySA with this external gain, as the set-up would read it (TINYSA_SCREEN_SHOWCASE_EXT_GAIN=-20), connected
      // over USB as a tinySA Ultra+ on v1.4-345 with AUTO's RBW and attenuation, for Settings › Device.
      if let gain = environment["TINYSA_SCREEN_SHOWCASE_EXT_GAIN"].flatMap(Double.init) {
        let device = AnalyzerInput.shared
        device.externalGain = gain
        device.available = true
        device.model = "tinySA ULTRA+ ZS406"
        device.firmware = "v1.4-345"
        device.connection = AnalyzerInput.connectionText(port: "/dev/cu.usbmodem4001", feeder: nil)
        device.rbw = 300_000
        device.sweepTime = 0.536
        device.attenuation = InputSetting(attenuation: 0, auto: true, externalGain: gain)
      }
      let settings = SettingsWindow.shared
      let window = settings.make()
      let height = Double(environment["TINYSA_SCREEN_SHOWCASE_HEIGHT"] ?? "") ?? 640
      // TINYSA_SCREEN_SHOWCASE_SETTINGS_WIDTH: as wide as that, in points (its opening width unless told).
      let width = Double(environment["TINYSA_SCREEN_SHOWCASE_SETTINGS_WIDTH"] ?? "") ?? window.frame.width
      window.setContentSize(NSSize(width: width, height: height))
      if let retina = NSScreen.screens.first(where: { $0.backingScaleFactor >= 2 }) {
        let frame = retina.visibleFrame
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
      }
      EditorDemo.drawInFront(window)
      let looks: [(NSAppearance.Name, String)] = [(.darkAqua, "dark"), (.aqua, "light")]
      // TINYSA_SCREEN_SHOWCASE_SECTIONS=appearance,gifs pictures those alone.
      let only = environment["TINYSA_SCREEN_SHOWCASE_SECTIONS"].map { Set($0.split(separator: ",").map(String.init)) }
      let pages = SettingsSection.allCases.filter { only?.contains($0.rawValue) ?? true }
        .flatMap { section in looks.map { (section, $0.0, $0.1) } }
      func picture(_ index: Int) {
        guard index < pages.count else {
          let size = window.frame.size
          print("Pictured Settings, \(Int(size.width)) × \(Int(size.height))")
          exit(0)
        }
        let (section, look, name) = pages[index]
        settings.choice.section = section
        app.appearance = NSAppearance(named: look)
        EditorDemo.drawInFront(window, again: true)
        whenThemesDrawn(after: 1) {
          save(
            Showcase.picture(of: window),
            URL(fileURLWithPath: folder).appendingPathComponent("settings-\(section.rawValue)-\(name).png"))
          picture(index + 1)
        }
      }
      DispatchQueue.main.async { picture(0) }
      app.run()
      return true
    }

    /// The window's menus pictured (TINYSA_SCREEN_SHOWCASE_MENUS, a folder), in dark and light: the Peaks button's menu
    /// with Labels, Side List and Peak Sounds on and the pointer over Box, and Settings' Peak hold time, Line color,
    /// Peak enter sound and Peak leave sound popups. Each is
    /// the menu's own rows as the app draws them, in a frame standing in for the system's: a menu itself can't be drawn
    /// without being shown.
    static func menusIfAsked() -> Bool {
      guard let folder = environment["TINYSA_SCREEN_SHOWCASE_MENUS"] else { return false }
      let app = NSApplication.shared
      app.setActivationPolicy(.prohibited)  // nothing shown: no window, no icon in the Dock
      Preferences.register()
      try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
      let peaks = AppDelegate.peaksMenu()
      for item in peaks.items where ["Labels", "Side List", "Peak Sounds"].contains(item.title) { item.state = .on }
      let target = MenuTarget()
      let hold = SettingPopup<Int>.menu(
        Preferences.peakWindows.map { PopupChoice($0, SettingsView.holding($0)) }, chosen: 300, target: target)
      let colours = SettingPopup<String>.menu(
        PeakColor.fixed.map { PopupChoice($0.rawValue, $0.name, image: $0.swatch) },
        chosen: PeakColor.cyan.rawValue, target: target)
      // The one Traces button's menu, Traces 1 and 2 shown and the pointer over Trace 2.
      let session = Session()
      let traces = TraceController(
        session: session, keeper: SetupKeeper(session: session), view: ScreenView(frame: .zero), menuBarMenu: nil)
      traces.pictured = AnalyzerTraces.State([
        .init(on: true, mode: .live), .init(on: true, mode: .maxDecay), .init(on: false, mode: .live),
        .init(on: false, mode: .live),
      ])
      let enter = SettingPopup<String>.menu(
        SettingsView.peakSounds(for: .enter), chosen: Preferences.defaultPeakEnterSound, target: target)
      let leave = SettingPopup<String>.menu(
        SettingsView.peakSounds(for: .leave), chosen: Preferences.defaultPeakLeaveSound, target: target)
      var menus: [(String, NSMenu, Int)] = [
        ("peaks", peaks, 3), ("hold-time", hold, 2), ("line-color", colours, 1),
        ("enter-sound", enter, enter.indexOfItem(withTitle: "Crystal")),
        ("leave-sound", leave, leave.indexOfItem(withTitle: "Sonar Echo")),
      ]
      if let list = traces.togetherButton.menuOnPress { menus.append(("traces", list, 3)) }
      dotsPictured(folder)
      for (name, menu, highlighted) in menus {
        for (look, lookName) in [(NSAppearance.Name.darkAqua, "dark"), (.aqua, "light")] {
          let picture = MenuPicture(menu, highlighted: highlighted)
          save(picture.image(look), URL(fileURLWithPath: folder).appendingPathComponent("menu-\(name)-\(lookName).png"))
        }
      }
      print("Pictured \(menus.count) menus")
      exit(0)
    }

    /// The Traces menu's dot (`MenuLook.dot`) as each look draws it, for macOS 26's look whose menus can't be pictured
    /// (`dots.png`): on the app's own menu in light and dark, then on macOS 26's dark menu and on its highlighted row,
    /// each row in every theme colour.
    static func dotsPictured(_ folder: String) {
      let scale: CGFloat = 4
      let cell: CGFloat = 20
      let size = NSSize(width: cell * CGFloat(ThemeColor.allCases.count), height: cell * 4)
      let was = (Preferences.themeColor, ToolbarLook.glass)
      defer {
        Preferences.themeColor = was.0
        ToolbarLook.glass = was.1
      }
      let rows: [(glass: Bool, look: NSAppearance.Name, back: NSColor?)] = [
        (false, .aqua, nil), (false, .darkAqua, nil), (true, .darkAqua, NSColor(white: 0.17, alpha: 1)),
        (true, .darkAqua, .controlAccentColor),
      ]
      let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)
      guard let rep, let context = NSGraphicsContext(bitmapImageRep: rep) else { return }
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = context
      context.cgContext.scaleBy(x: scale, y: scale)
      for (r, row) in rows.enumerated() {
        NSAppearance(named: row.look)?.performAsCurrentDrawingAppearance {
          let y = size.height - cell * CGFloat(r + 1)
          (row.back ?? Look.raised).setFill()
          NSRect(x: 0, y: y, width: size.width, height: cell).fill()
          ToolbarLook.glass = row.glass
          for (c, colour) in ThemeColor.allCases.enumerated() {
            Preferences.themeColor = colour
            let dot = MenuLook.dot()
            dot.draw(in: NSRect(
              x: CGFloat(c) * cell + (cell - dot.size.width) / 2, y: y + (cell - dot.size.height) / 2,
              width: dot.size.width, height: dot.size.height))
          }
        }
      }
      NSGraphicsContext.restoreGraphicsState()
      save(rep.cgImage, URL(fileURLWithPath: folder).appendingPathComponent("dots.png"))
    }

    /// The About box pictured in dark and light (`about-dark.png`, `about-light.png`, with `glass-` before them in
    /// macOS 26's look), its window drawn, never shown.
    static func aboutIfAsked() -> Bool {
      guard let folder = environment["TINYSA_SCREEN_SHOWCASE_ABOUT"] else { return false }
      let app = NSApplication.shared
      app.setActivationPolicy(.prohibited)  // nothing shown: no window, no icon in the Dock
      Preferences.register()
      let retina = NSScreen.screens.first(where: { $0.backingScaleFactor >= 2 })
      AboutWindow.shared.show(over: retina)
      guard let window = AboutWindow.shared.window else { return true }
      EditorDemo.drawInFront(window)
      let prefix = ToolbarLook.glass ? "glass-" : ""
      let looks: [(NSAppearance.Name, String)] = [(.darkAqua, "dark"), (.aqua, "light")]
      func picture(_ index: Int) {
        guard index < looks.count else {
          let size = window.frame.size
          print("Pictured the About box, \(Int(size.width)) × \(Int(size.height))")
          exit(0)
        }
        let (look, name) = looks[index]
        app.appearance = NSAppearance(named: look)
        EditorDemo.drawInFront(window, again: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
          save(Showcase.picture(of: window), URL(fileURLWithPath: folder).appendingPathComponent("\(prefix)about-\(name).png"))
          picture(index + 1)
        }
      }
      DispatchQueue.main.async { picture(0) }
      app.run()
      return true
    }

    /// Help › Keyboard Shortcuts pictured in dark and light (`shortcuts-dark.png`, `shortcuts-light.png`), its window
    /// drawn, never shown.
    static func shortcutsIfAsked() -> Bool {
      guard let folder = environment["TINYSA_SCREEN_SHOWCASE_SHORTCUTS"] else { return false }
      let app = NSApplication.shared
      app.setActivationPolicy(.prohibited)  // nothing shown: no window, no icon in the Dock
      Preferences.register()
      let shortcuts = ShortcutsWindow.shared
      shortcuts.show()
      guard let window = shortcuts.window else { return true }
      if let retina = NSScreen.screens.first(where: { $0.backingScaleFactor >= 2 }) {
        let frame = retina.visibleFrame
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
      }
      EditorDemo.drawInFront(window)
      let looks: [(NSAppearance.Name, String)] = [(.darkAqua, "dark"), (.aqua, "light")]
      func picture(_ index: Int) {
        guard index < looks.count else {
          let size = window.frame.size
          print("Pictured Keyboard Shortcuts, \(Int(size.width)) × \(Int(size.height))")
          exit(0)
        }
        let (look, name) = looks[index]
        app.appearance = NSAppearance(named: look)
        EditorDemo.drawInFront(window, again: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
          save(Showcase.picture(of: window), URL(fileURLWithPath: folder).appendingPathComponent("shortcuts-\(name).png"))
          picture(index + 1)
        }
      }
      DispatchQueue.main.async { picture(0) }
      app.run()
      return true
    }
  }
#endif
