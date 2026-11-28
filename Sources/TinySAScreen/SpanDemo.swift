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
      SpanPickerWindow.show(
        over: nil, device: device, span: SweepRange(start: 902_000_000, stop: 928_000_000), cantSet: nil
      ) { span in
        print("Chosen: \(span.map(\.label) ?? "nothing")")
      }
      guard let picker = SpanPickerWindow.shown else { return true }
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
          "7-band-list",
          {
            BandListWindow.shared.show(device: device)
          }
        ),
      ]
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
