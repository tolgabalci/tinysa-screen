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
  /// is lent to …"; without it, as with a tinySA Ultra on USB), _WIDTH its width in points (960), and _NOGIF leaves the
  /// app's GIF out; _STILL adds `still.png`, the app's screenshot (⌘S) of the last frame. TINYSA_SCREEN_SHOWCASE_SPAN
  /// pictures Custom Span (`spanIfAsked`), and TINYSA_SCREEN_SHOWCASE_TOOLBAR checks the title bar at every width
  /// (`AppDelegate.toolbarSweep`). TINYSA_SCREEN_SHOWCASE_EDITOR_SIZES pictures the editor once at each content size
  /// it lists instead of playing it, and TINYSA_SCREEN_SHOWCASE_DRAG_TO drags its start back to that many seconds after
  /// the first frame as soon as it's ready, then plays it from there. TINYSA_SCREEN_SHOWCASE_BANDS pictures Edit Band
  /// List (`bandsIfAsked`), and TINYSA_SCREEN_SHOWCASE_SHORTCUTS Help › Keyboard Shortcuts in light and dark
  /// (`shortcutsIfAsked`), TINYSA_SCREEN_SHOWCASE_SETTINGS every section of Settings the same way (`settingsIfAsked`),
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

    static var environment: [String: String] { ProcessInfo.processInfo.environment }
    static var count: Int { Int(environment["TINYSA_SCREEN_SHOWCASE_PEAKS"] ?? "") ?? 9 }
    static let look = PeakLook(color: .cyan, readouts: .labels, labelColor: .orange)
    /// The window's pictures asked for (TINYSA_SCREEN_SHOWCASE): the window is drawn, never shown.
    static var windowAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE"] != nil }
    /// The editor's pictures asked for (TINYSA_SCREEN_SHOWCASE_EDITOR): its window is drawn, never shown.
    static var editorAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_EDITOR"] != nil }
    /// Custom Span's picture asked for (TINYSA_SCREEN_SHOWCASE_SPAN): its window is drawn, never shown.
    static var spanAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_SPAN"] != nil }
    /// Edit Band List's picture asked for (TINYSA_SCREEN_SHOWCASE_BANDS): its window is drawn, never shown.
    static var bandsAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_BANDS"] != nil }
    /// Help › Keyboard Shortcuts' pictures asked for (TINYSA_SCREEN_SHOWCASE_SHORTCUTS): its window is drawn, never
    /// shown.
    static var shortcutsAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_SHORTCUTS"] != nil }
    /// The title bar checked at every width (TINYSA_SCREEN_SHOWCASE_TOOLBAR, `AppDelegate.toolbarSweep`): the window
    /// is drawn, never shown.
    static var toolbarAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_TOOLBAR"] != nil }
    /// Settings' pictures asked for (TINYSA_SCREEN_SHOWCASE_SETTINGS): its window is drawn, never shown.
    static var settingsAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_SETTINGS"] != nil }
    /// The look the window's pictures are drawn in (TINYSA_SCREEN_SHOWCASE_LOOK, "light" or "dark"): dark unless asked.
    static var lookAsked: NSAppearance.Name { environment["TINYSA_SCREEN_SHOWCASE_LOOK"] == "light" ? .aqua : .darkAqua }

    /// `window` as the screen shows it in front, drawn without it being shown: its frame (the title bar, the toolbar)
    /// and all in it, SwiftUI's views too, at two pixels a point, its corners cut round. In the classic look AppKit
    /// draws the close, minimize and zoom buttons grey whatever the in-front switches say (on the screen too), so
    /// they're painted in their colours, each over its own.
    static func picture(of window: NSWindow) -> CGImage? {
      guard let frame = window.contentView?.superview else { return nil }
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
      // from a picture of it): AppKit's own mask in the classic look has 10.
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

    /// The span and levels the labels say, read once for each fingerprint, as the app reads them.
    final class Labels {
      private var scales: [Int: GraphScale] = [:]

      func scale(of screen: Snapshot) -> GraphScale? {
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

    /// The window in front, the peak hold on with labels, the Last recording link showing: a picture after each frame,
    /// then the GIF the editor would make of them all (New peak capture from the first), and the app quits.
    static func window(
      _ window: NSWindow, frames folder: URL, show: @escaping (CGImage) -> Void, made: @escaping (URL) -> Void,
      peaks: @escaping (PeakHold.State?) -> Void, say: @escaping (String?) -> Void, status: (Status) -> Void,
      type: @escaping (NSEvent) -> Void = { _ in }
    ) {
      guard let out = environment["TINYSA_SCREEN_EDITOR_SNAPSHOTS"].map({ URL(fileURLWithPath: $0) }) else { exit(1) }
      let frames = frames(in: folder)
      guard let first = frames.first else {
        print("No frames in \(folder.path)")
        exit(1)
      }
      let pictures = out.appendingPathComponent("window")
      try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
      NSApp.appearance = NSAppearance(named: lookAsked)  // dark as the README's pictures have it, whatever the Mac's is
      let defaults = Preferences.defaults
      // "list": Labels with the Side List, as Peaks › List was up to 1.7.
      let asked = environment["TINYSA_SCREEN_SHOWCASE_DISPLAY"] ?? "labels"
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
      window.setSizeBelowBar(NSSize(width: width + list, height: width * 2 / 3))
      // TINYSA_SCREEN_SHOWCASE_SIZE=1280x780: the whole window that size instead, its bar counted.
      let size = (environment["TINYSA_SCREEN_SHOWCASE_SIZE"] ?? "").split(separator: "x").compactMap { Double($0) }
      if size.count == 2 {
        window.setFrame(NSRect(origin: window.frame.origin, size: NSSize(width: size[0], height: size[1])), display: true)
      }
      // Placed on a Retina screen, if there is one, so that what's drawn in layers is drawn at two pixels a point too.
      if let retina = NSScreen.screens.first(where: { $0.backingScaleFactor >= 2 }) {
        let frame = retina.visibleFrame
        window.setFrameOrigin(NSPoint(x: frame.midX - window.frame.width / 2, y: frame.midY - window.frame.height / 2))
      }
      EditorDemo.drawInFront(window)
      ToolbarLook.drawnInFront = true
      ToolbarLook.redraw(window.toolbar)
      made(out.appendingPathComponent("tinySA 2026-11-28 at 09.41.07.gif"))
      let labels = Labels()
      let hold = PeakHold(readsLabels: false)
      hold.window = 300
      hold.peakCount = count
      func step(_ i: Int) {
        guard i < frames.count else { return typing() }
        let frame = frames[i]
        show(frame.image)
        hold.add(frame.screen, at: frame.time, labels: labels.scale(of: frame.screen))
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
        if environment["TINYSA_SCREEN_SHOWCASE_STILL"] != nil, let last = frames.last, let state = hold.state {
          var shown = look
          if display == .box { shown.readouts = .box }  // as the window showed them
          let options = GIFOptions(scale: 2, showsDate: false, showsTime: false, peaks: shown)
          save(
            GIF.still(last.screen, caption: Caption(clock: last.time), options: options, peaks: state).image(),
            out.appendingPathComponent("still.png"))
        }
        if environment["TINYSA_SCREEN_SHOWCASE_NOGIF"] == nil,
          let (clip, _) = recording(frames, labels: labels, began: 0)
        {
          let options = GIFOptions(
            scale: 2, showsDate: true, showsTime: true, showsElapsed: true, showsProgress: true, loops: true,
            pauseAtEnd: 3, peaks: look)
          let hold = GIFHold(seconds: clip.lastHoldSeconds ?? 0, fresh: true, count: count)
          let whole = Trim(clip, began: clip.start, leadIn: 0)
          if let gif = GIF.make(hold.apply(to: clip, trim: whole), options: options) {
            try? gif.data.write(to: out.appendingPathComponent("app.gif"))
            print("The app's GIF: \(gif.data.count / 1024) KB, \(gif.width) × \(gif.height), \(gif.duration) s")
          }
        }
        if let backdrops = environment["TINYSA_SCREEN_SHOWCASE_ON_SCREEN"] {
          return onScreen(window, backdrops: backdrops.split(separator: ",").map(String.init), signals: out)
        }
        exit(0)
      }
      // The Last recording link's pulse over, the labels of the first frame read (the first read takes a while).
      DispatchQueue.main.asyncAfter(deadline: .now() + 5.5) {
        _ = labels.scale(of: first.screen)
        EditorDemo.drawInFront(window, again: true)  // placed on another screen, the window may have lost it
        step(0)
      }
    }

    // MARK: On the screen

    /// The window on the screen for real, in front, over a backdrop of the showcase's own that covers the screen it's
    /// on, the menu bar too: for pictures of what a window that's never shown can't draw, the frosted material with what's behind the
    /// window showing through it (`Frost`). TINYSA_SCREEN_SHOWCASE_ON_SCREEN lists the backdrops, each a colour's name
    /// ("red", "blue", "white", "black") or an image file's path, with commas between. The first shows until a file
    /// named `next` appears in the pictures' folder, then the next, and after the last the app quits. A colour can be
    /// "#D02020" too. TINYSA_SCREEN_SHOWCASE_THEN=light shows every backdrop again in the light look ("dark" too, with
    /// commas between). It prints "ON SCREEN", the backdrop's name, the look and where the window is as each one shows.
    ///
    /// The app is in the Dock from its start (`onScreenAsked`), and nothing comes up until a file named `show` appears
    /// in the pictures' folder ("READY" is printed as the wait begins), so whatever takes the pictures can be let in
    /// first. It quits by itself after waiting 15 minutes for `show`, and TINYSA_SCREEN_SHOWCASE_HOLD seconds (90)
    /// after the window came up, whatever happens.
    ///
    /// It takes the Mac's focus and covers a screen, so it's run only when the person at the Mac agrees.
    static func onScreen(_ window: NSWindow, backdrops: [String], signals: URL) {
      guard !backdrops.isEmpty else { exit(1) }
      let go = signals.appendingPathComponent("show")
      try? FileManager.default.removeItem(at: go)
      print("READY")
      fflush(stdout)
      let waited = Date()
      Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { timer in
        if Date().timeIntervalSince(waited) > 900 { exit(0) }
        guard FileManager.default.fileExists(atPath: go.path) else { return }
        try? FileManager.default.removeItem(at: go)
        timer.invalidate()
        MainActor.assumeIsolated { comeUp(window, backdrops: backdrops, signals: signals) }
      }
    }

    /// The app's place in the Dock asked for from its start (TINYSA_SCREEN_SHOWCASE_ON_SCREEN): `onScreen`.
    static var onScreenAsked: Bool { environment["TINYSA_SCREEN_SHOWCASE_ON_SCREEN"] != nil }

    private static func comeUp(_ window: NSWindow, backdrops: [String], signals: URL) {
      guard let screen = window.screen ?? NSScreen.main else { exit(1) }
      let next = signals.appendingPathComponent("next")
      try? FileManager.default.removeItem(at: next)
      // The backdrop over the whole screen, its menu bar too, the window over that.
      let behind = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
      behind.isReleasedWhenClosed = false
      behind.ignoresMouseEvents = true
      behind.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1)
      window.level = NSWindow.Level(rawValue: behind.level.rawValue + 1)
      let picture = NSImageView(frame: NSRect(origin: .zero, size: screen.frame.size))
      picture.imageScaling = .scaleAxesIndependently
      picture.wantsLayer = true
      behind.contentView = picture
      func show(_ name: String) {
        let colors: [String: NSColor] = ["red": .systemRed, "blue": .systemBlue, "white": .white, "black": .black]
        let colour = colors[name] ?? hex(name)
        picture.image = colour == nil ? NSImage(contentsOfFile: name) : nil
        picture.layer?.backgroundColor = (colour ?? .gray).cgColor
        // Where the window's content is on the screen, in points from the screen's top left: for whoever cuts the
        // picture out of one of the whole screen.
        let whole = screen.frame
        let at = window.frame
        print(
          "ON SCREEN \(name) \(look) window \(Int(at.minX - whole.minX)) \(Int(whole.maxY - at.maxY)) "
            + "\(Int(at.width)) \(Int(at.height)) screen \(Int(whole.width)) \(Int(whole.height))")
        fflush(stdout)
      }
      /// "#D02020" as a colour.
      func hex(_ name: String) -> NSColor? {
        guard name.hasPrefix("#"), name.count == 7, let value = Int(name.dropFirst(), radix: 16) else { return nil }
        return NSColor(
          srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255,
          blue: CGFloat(value & 255) / 255, alpha: 1)
      }
      // Every backdrop in the look asked for, then every one again in each look of TINYSA_SCREEN_SHOWCASE_THEN
      // ("light", "dark", with commas between).
      let then = (environment["TINYSA_SCREEN_SHOWCASE_THEN"] ?? "").split(separator: ",").map(String.init)
      let looks = [environment["TINYSA_SCREEN_SHOWCASE_LOOK"] == "light" ? "light" : "dark"] + then
      var look = looks[0]
      func wear(_ name: String) {
        look = name
        NSApp.appearance = NSAppearance(named: name == "light" ? .aqua : .darkAqua)
        ToolbarLook.redraw(window.toolbar)
        window.contentView?.needsDisplay = true
        window.displayIfNeeded()
      }
      let frame = screen.frame
      window.setFrameOrigin(
        NSPoint(x: frame.midX - window.frame.width / 2, y: frame.midY - window.frame.height / 2))
      show(backdrops[0])
      behind.orderFront(nil)
      window.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
      var shown = 0
      Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
        guard FileManager.default.fileExists(atPath: next.path) else { return }
        try? FileManager.default.removeItem(at: next)
        shown += 1
        MainActor.assumeIsolated {
          guard shown < backdrops.count * looks.count else { exit(0) }
          if shown % backdrops.count == 0 { wear(looks[shown / backdrops.count]) }
          show(backdrops[shown % backdrops.count])
        }
      }
      let hold = Double(environment["TINYSA_SCREEN_SHOWCASE_HOLD"] ?? "") ?? 90
      DispatchQueue.main.asyncAfter(deadline: .now() + hold) { exit(0) }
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
      app.appearance = NSAppearance(named: .darkAqua)  // as the README's pictures have it, whatever the Mac's is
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
      let editor = EditorWindow(model: model, note: nil) { _ in exit(0) }
      editor.show(over: parent)
      EditorDemo.drawInFront(editor.window)
      // The editor at given content sizes instead (TINYSA_SCREEN_SHOWCASE_EDITOR_SIZES="1036x1037,860x1100"): pictured
      // once at each, a moment after it's laid out, as `size-WxH.png`; then the app quits.
      if let sizes = environment["TINYSA_SCREEN_SHOWCASE_EDITOR_SIZES"] {
        let wanted = sizes.split(separator: ",").compactMap { size -> NSSize? in
          let parts = size.split(separator: "x").compactMap { Double($0) }
          return parts.count == 2 ? NSSize(width: parts[0], height: parts[1]) : nil
        }
        func pose(_ index: Int) {
          guard index < wanted.count else { exit(0) }
          editor.window.setContentSize(wanted[index])
          DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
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
      let ready: (TimeInterval, () -> Void) = (2.5, { RunLoop.main.add(timer, forMode: .common) })  // the estimate
      // and the first frame's labels ready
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
      run(0)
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
      app.appearance = NSAppearance(named: .darkAqua)  // as the README's pictures have it, whatever the Mac's is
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
    /// 915 MHz one selected; pictured as `bands.png` there, and the app quits. True when asked.
    static func bandsIfAsked() -> Bool {
      guard let folder = environment["TINYSA_SCREEN_SHOWCASE_BANDS"] else { return false }
      let app = NSApplication.shared
      app.setActivationPolicy(.prohibited)  // nothing shown: no window, no icon in the Dock
      app.appearance = NSAppearance(named: .darkAqua)  // as the README's pictures have it, whatever the Mac's is
      Preferences.register()
      let bands = BandListWindow.shared
      bands.show(device: AnalyzerRange.of("tinySA ULTRA+ ZS406"))
      guard let window = bands.window, let store = bands.store else { return true }
      window.setContentSize(NSSize(width: 780, height: 614))  // every band in view, the line above it on one line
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

    /// Settings pictured, every section in dark and light (`settings-recording-dark.png` and so on, in the folder
    /// TINYSA_SCREEN_SHOWCASE_SETTINGS names), its window drawn, never shown: as tall as TINYSA_SCREEN_SHOWCASE_HEIGHT
    /// says, in points (640 unless told).
    static func settingsIfAsked() -> Bool {
      guard let folder = environment["TINYSA_SCREEN_SHOWCASE_SETTINGS"] else { return false }
      let app = NSApplication.shared
      app.setActivationPolicy(.prohibited)  // nothing shown: no window, no icon in the Dock
      Preferences.register()
      try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
      let settings = SettingsWindow.shared
      let window = settings.make()
      let height = Double(environment["TINYSA_SCREEN_SHOWCASE_HEIGHT"] ?? "") ?? 640
      window.setContentSize(NSSize(width: window.frame.width, height: height))
      if let retina = NSScreen.screens.first(where: { $0.backingScaleFactor >= 2 }) {
        let frame = retina.visibleFrame
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
      }
      EditorDemo.drawInFront(window)
      let looks: [(NSAppearance.Name, String)] = [(.darkAqua, "dark"), (.aqua, "light")]
      let pages = SettingsSection.allCases.flatMap { section in looks.map { (section, $0.0, $0.1) } }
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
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
    /// with Labels and Side List on and the pointer over Box, and Settings' Peak hold time and Line color popups. Each is
    /// the menu's own rows as the app draws them, in a frame standing in for the system's: a menu itself can't be drawn
    /// without being shown.
    static func menusIfAsked() -> Bool {
      guard let folder = environment["TINYSA_SCREEN_SHOWCASE_MENUS"] else { return false }
      let app = NSApplication.shared
      app.setActivationPolicy(.prohibited)  // nothing shown: no window, no icon in the Dock
      Preferences.register()
      try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
      let peaks = AppDelegate.peaksMenu()
      for item in peaks.items where item.title == "Labels" || item.title == "Side List" { item.state = .on }
      let target = MenuTarget()
      let hold = SettingPopup<Int>.menu(
        Preferences.peakWindows.map { PopupChoice($0, SettingsView.holding($0)) }, chosen: 300, target: target)
      let colours = SettingPopup<String>.menu(
        PeakColor.allCases.map { PopupChoice($0.rawValue, $0.name, image: $0.swatch) },
        chosen: PeakColor.cyan.rawValue, target: target)
      let menus: [(String, NSMenu, Int)] = [("peaks", peaks, 3), ("hold-time", hold, 2), ("line-color", colours, 1)]
      for (name, menu, highlighted) in menus {
        for (look, lookName) in [(NSAppearance.Name.darkAqua, "dark"), (.aqua, "light")] {
          let picture = MenuPicture(menu, highlighted: highlighted)
          save(picture.image(look), URL(fileURLWithPath: folder).appendingPathComponent("menu-\(name)-\(lookName).png"))
        }
      }
      print("Pictured \(menus.count) menus")
      exit(0)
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
