#if DEBUG
  import AppKit
  import ImageIO
  import TinySAKit

  /// For working on the span picker and the band list, in debug builds only: with TINYSA_SCREEN_SPAN_DEMO set to a
  /// folder, the app opens the picker on its own (as a tinySA Ultra+ ZS406 at 902–928 MHz, or the model in
  /// TINYSA_SCREEN_SPAN_MODEL), pictures it in a few states and the band list's window, saves them there and quits;
  /// without the analyzer, the control socket or the app's window.
  @MainActor
  enum SpanDemo {
    static func runIfAsked() -> Bool {
      let environment = ProcessInfo.processInfo.environment
      guard let folder = environment["TINYSA_SCREEN_SPAN_DEMO"] else { return false }
      let out = URL(fileURLWithPath: folder)
      let app = NSApplication.shared
      app.setActivationPolicy(.regular)
      Preferences.register()
      let device = AnalyzerRange.of(environment["TINYSA_SCREEN_SPAN_MODEL"] ?? "tinySA ULTRA+ ZS406")
      // As with tinySA Monitor feeding the pictures (TINYSA_SCREEN_SPAN_NOTE): what Set does said by the buttons.
      SpanPickerWindow.demoInFront = true
      SpanPickerWindow.show(
        over: nil, device: device, span: SweepRange(start: 902_000_000, stop: 928_000_000), cantSet: nil,
        setNote: environment["TINYSA_SCREEN_SPAN_NOTE"]
      ) { span in
        print("Chosen: \(span.map(\.label) ?? "nothing")")
      }
      guard let picker = SpanPickerWindow.shown else { return true }
      EditorDemo.drawInFront(picker.window)
      // For the README's picture (TINYSA_SCREEN_SPAN_ACTIVATE): the app in front, its window key, Set blue. Not by
      // default: the demo leaves you where you are.
      if environment["TINYSA_SCREEN_SPAN_ACTIVATE"] != nil {
        if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        picker.window.makeKeyAndOrderFront(nil)
      }
      if let retina = NSScreen.screens.first(where: { $0.backingScaleFactor >= 2 }) {
        let frame = retina.visibleFrame
        let size = picker.window.frame.size
        picker.window.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
      }
      let model = picker.model
      let steps: [(String, () -> Void)] = [
        ("1-span", {}),
        ("2-all", { model.showAll() }),
        ("3-1-to-3-ghz", { model.show(1e9, 3e9) }),
        (
          "4-no-cellular",
          {
            model.hidden = [.cellular]
            model.showAll()
          }
        ),
        (
          "5-europe",
          {
            model.hidden = []
            model.region = .europe
            model.show(800e6, 1e9)
          }
        ),
        (
          // The README's: around the span, the band under the pointer described.
          "6-pointed",
          {
            model.region = .americas
            model.show(800e6, 1e9)
            model.hovered = ChartBand.all.first { $0.name.hasPrefix("915 MHz ISM") }
          }
        ),
        (
          // A width chosen in one click: 100 MHz around 915 MHz, the chart showing it.
          "8-width-100",
          {
            model.hovered = nil
            model.setSpan(902_000_000, 928_000_000)
            model.setWidth(100_000_000)
          }
        ),
        (
          // The Width box dragged 60 points to the right: wider, to two figures.
          "9-width-dragged",
          {
            model.setSpan(902_000_000, 928_000_000)
            model.zoomToSpan()
            model.scrub(.width, dx: 60, keys: [], from: model.span, view: (model.low, model.high))
          }
        ),
        (
          // The scroll wheel over the chart's middle: two notches away zoom in there.
          "10-scrolled-in",
          {
            model.setSpan(902_000_000, 928_000_000)
            model.showAll()
            let chart = model.chartFrame
            _ = picker.scroll(at: CGPoint(x: chart.midX, y: chart.midY), dx: 0, dy: 2, lines: true)
          }
        ),
        (
          // After Save as Band: Close in place of Cancel, the note beside the span.
          "11-saved",
          {
            model.zoomToSpan()
            model.pretendSaved("RFID 902–928")
          }
        ),
        (
          // The Width box dragged 40 points right with the pointer, as a person would.
          "13-box-dragged",
          {
            model.setSpan(902_000_000, 928_000_000)
            model.zoomToSpan()
            dragBox(3, dx: 40)
            print("Width box dragged 40 pt: \(model.span.label)")
          }
        ),
        (
          // The start handle dragged 6 points left: it stays on the band's edge at 902 MHz, snapped.
          "14-handle-snaps",
          {
            model.setSpan(902_000_000, 928_000_000)
            model.zoomToSpan()
            dragHandle(dx: -6, keys: [])
            print("Start handle dragged 6 pt left: \(model.span.label) (want 902–928 MHz, snapped)")
          }
        ),
        (
          // The same with ⌥ held: no snapping, the end goes where it's dragged.
          "15-handle-free",
          {
            model.setSpan(902_000_000, 928_000_000)
            model.zoomToSpan()
            dragHandle(dx: -6, keys: .option)
            print("Start handle ⌥-dragged 6 pt left: \(model.span.label) (want a start below 902 MHz)")
          }
        ),
        (
          // A box with the keys and nothing typed follows the span when another box's value is used (Stop typed and
          // used, here set as it would be), and leaving it uses nothing.
          "16-box-with-keys-follows",
          {
            model.setSpan(902_000_000, 928_000_000)
            model.zoomToSpan()
            let center = boxes()[2]
            picker.window.makeFirstResponder(center)
            model.setSpan(902_000_000, 950_000_000)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
              print("Center box with the keys shows: \(center.currentEditor()?.string ?? center.stringValue) (want 926 MHz)")
              picker.window.makeFirstResponder(nil)
              print("After leaving it: \(model.span.label) (want 902–950 MHz)")
            }
          }
        ),
        (
          // Far off the window with ⇧ (it overflowed before 1.6.0's fix): the span as wide as the analyzer goes.
          "17-box-dragged-far",
          {
            model.setSpan(902_000_000, 928_000_000)
            dragBox(3, dx: 1500, keys: .shift)
            dragBox(0, dx: 1500, keys: .shift)
            print("Width and Start boxes dragged 1500 pt with ⇧: \(model.span.label), no crash")
          }
        ),
        (
          // Typed as a person types: Start 900 ⏎, then 910 ⏎ in the same box, then 777 ⎋; a 1 GHz width typed near the
          // top of the range. The picker stays open: Return and Escape go to the box, not to Set and Cancel.
          "18-typed",
          {
            model.setSpan(902_000_000, 928_000_000)
            model.zoomToSpan()
            let start = boxes()[0]
            picker.window.makeFirstResponder(start)
            @MainActor func type(_ text: String, then key: UInt16) {
              guard let editor = start.currentEditor() as? NSTextView else { return print("Start has no editor") }
              editor.selectAll(nil)
              editor.insertText(text, replacementRange: editor.selectedRange())
              let character = key == 53 ? "\u{1b}" : "\r"
              if let press = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: picker.window.windowNumber, context: nil, characters: character,
                charactersIgnoringModifiers: character, isARepeat: false, keyCode: key)
              {
                // Through the window, as a person's keys arrive: to the box's editor, not as a shortcut.
                picker.window.sendEvent(press)
                print("Typed \(text), \(key == 53 ? "Escape" : "Return"): span \(model.span.label), box \(editor.string), picker open \(SpanPickerWindow.shown != nil)")
              }
            }
            type("900", then: 36)
            type("910", then: 36)
            type("777", then: 53)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
              print("After Escape: span \(model.span.label) (want 910–928 MHz), box \(start.stringValue) (want 910 MHz)")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            model.setSpan(5_800_000_000, 5_900_000_000)
            let width = boxes()[3]
            picker.window.makeFirstResponder(width)
            if let editor = width.currentEditor() as? NSTextView {
              editor.selectAll(nil)
              editor.insertText("1000", replacementRange: editor.selectedRange())
              picker.window.makeFirstResponder(nil)
            }
            print("Width 1000 typed near the top: \(model.span.label) (want 5000–6000 MHz)")
            }
          }
        ),
        (
          // Edit › Undo in a box after Return, once it shows the span's words again: not "902 MHz MHz".
          "19-undo",
          {
            model.setSpan(902_000_000, 928_000_000)
            let start = boxes()[0]
            picker.window.makeFirstResponder(start)
            guard let editor = start.currentEditor() as? NSTextView else { return print("Start has no editor") }
            editor.selectAll(nil)
            editor.insertText("905", replacementRange: editor.selectedRange())
            if let press = NSEvent.keyEvent(
              with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
              windowNumber: picker.window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
              isARepeat: false, keyCode: 36)
            {
              picker.window.sendEvent(press)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
              let shown = editor.string
              editor.undoManager?.undo()
              print("Undo after 905 ⏎: \(shown) became \(editor.string) (want no \"MHz MHz\")")
              picker.window.makeFirstResponder(nil)
            }
          }
        ),
        (
          "12-band-list",
          {
            BandListWindow.shared.show(device: device)
          }
        ),
        (
          // Set Span on tinySA with "abc" typed in a box: refused, the picker open, the problem said.
          "21-set-refuses",
          {
            let stop = boxes()[1]
            picker.window.makeFirstResponder(stop)
            if let editor = stop.currentEditor() as? NSTextView {
              editor.selectAll(nil)
              editor.insertText("abc", replacementRange: editor.selectedRange())
            }
            SpanPickerWindow.pressSet()
            print("Set with abc typed: picker open \(SpanPickerWindow.shown != nil) (want true)")
            picker.window.makeFirstResponder(nil)
          }
        ),
        (
          // Last, as it closes the picker: Return in a box with nothing new typed sets the span, as Return elsewhere.
          "20-return-sets",
          {
            let start = boxes()[0]
            picker.window.makeFirstResponder(start)
            if let press = NSEvent.keyEvent(
              with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
              windowNumber: picker.window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
              isARepeat: false, keyCode: 36)
            {
              picker.window.sendEvent(press)
            }
            print("Return with nothing typed: picker open \(SpanPickerWindow.shown != nil) (want false)")
          }
        ),
      ]
      func event(_ type: NSEvent.EventType, _ point: NSPoint, _ keys: NSEvent.ModifierFlags = []) -> NSEvent? {
        NSEvent.mouseEvent(
          with: type, location: point, modifierFlags: keys, timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: picker.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
      }
      /// The four boxes, left to right: Start, Stop, Center, Width.
      func boxes() -> [ScrubTextField] {
        var found: [ScrubTextField] = []
        func walk(_ view: NSView) {
          if let field = view as? ScrubTextField { found.append(field) }
          view.subviews.forEach(walk)
        }
        if let content = picker.window.contentView { walk(content) }
        return found.sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
      }
      /// A box dragged `dx` points from its middle: the drag and the release queued for its own event loop.
      func dragBox(_ index: Int, dx: CGFloat, keys: NSEvent.ModifierFlags = []) {
        let found = boxes()
        guard found.indices.contains(index) else { return print("No box \(index): \(found.count) found") }
        let field = found[index]
        let frame = field.convert(field.bounds, to: nil)
        let start = NSPoint(x: frame.midX, y: frame.midY)
        for step in 1...4 {
          if let drag = event(.leftMouseDragged, NSPoint(x: start.x + dx * CGFloat(step) / 4, y: start.y), keys) {
            NSApp.postEvent(drag, atStart: false)
          }
        }
        if let up = event(.leftMouseUp, NSPoint(x: start.x + dx, y: start.y), keys) { NSApp.postEvent(up, atStart: false) }
        if let down = event(.leftMouseDown, start) { field.mouseDown(with: down) }
      }
      /// The start handle grabbed in its middle and dragged `dx` points, with `keys` held.
      func dragHandle(dx: CGFloat, keys: NSEvent.ModifierFlags) {
        guard let content = picker.window.contentView else { return }
        let chart = model.chartFrame
        let scale = model.scale(width: Double(chart.width - 2 * TrimStrip.handle))
        let x = chart.minX + CGFloat(scale.x(Double(model.start))) + TrimStrip.handle / 2
        let point = NSPoint(x: x, y: content.bounds.height - (chart.minY + 60))
        SpanChart.demoKeys = keys
        defer { SpanChart.demoKeys = [] }
        let pressed = content.hitTest(content.convert(point, from: nil))
        if let down = event(.leftMouseDown, point, keys) { pressed?.mouseDown(with: down) }
        for step in 1...4 {
          if let drag = event(.leftMouseDragged, NSPoint(x: point.x + dx * CGFloat(step) / 4, y: point.y), keys) {
            pressed?.mouseDragged(with: drag)
          }
        }
        if let up = event(.leftMouseUp, NSPoint(x: point.x + dx, y: point.y), keys) { pressed?.mouseUp(with: up) }
      }
      func step(_ k: Int) {
        guard k < steps.count else {
          exit(0)
        }
        steps[k].1()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
          let list = steps[k].0.hasSuffix("band-list")
          let window = list ? (NSApp.windows.first { $0.title == "Band List" } ?? picker.window) : picker.window
          if let image = EditorDemo.picture(of: window) {
            let url = out.appendingPathComponent(steps[k].0 + ".png")
            if let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
              CGImageDestinationAddImage(destination, image, nil)
              CGImageDestinationFinalize(destination)
              print("Pictured \(steps[k].0)")
            }
          }
          step(k + 1)
        }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { step(0) }
      app.run()
      return true
    }
  }
#endif
