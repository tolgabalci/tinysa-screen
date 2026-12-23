#if STORE_TRIAL
  import AppKit
  import TinySAKit

  /// The app in the Mac App Store's sandbox, tried on a tinySA (built with -DSTORE_TRIAL by scripts/store-trial.sh, under
  /// a bundle ID of its own, so with settings of its own). It makes no sound and asks nothing as it opens. Once it's
  /// open it says on its standard output what works in there, a line each, and quits by itself.
  enum StoreTrial {
    /// Before the settings are read: silent, no questions, the tinySA's own markers and traces left as they are.
    static func quiet(_ defaults: UserDefaults) {
      say("settings", "opened \(defaults.integer(forKey: "storeTrialRuns")) times before")
      defaults.set(defaults.integer(forKey: "storeTrialRuns") + 1, forKey: "storeTrialRuns")
      for (key, value) in ["peakSounds": false, "checkSetupAtLaunch": false, "tracesOffered": true, "analyzerMarkers": false] {
        defaults.set(value, forKey: key)
      }
      defaults.set(0, forKey: "markersHoldTrace")
    }

    private static func say(_ name: String, _ what: String) {
      FileHandle.standardOutput.write(Data("TRIAL \(name): \(what)\n".utf8))
    }

    @MainActor
    static func run(_ automation: Automation, window: NSWindow) {
      say("sandbox", ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] ?? "none")
      say("socket", "\(Integration.controlSocket.path.utf8.count) bytes of 104")
      let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
      let thread = Thread {
        func ask(_ name: String, _ command: String, _ change: (inout ControlRequest) -> Void = { _ in }) {
          var request = ControlRequest(command: command)
          change(&request)
          let began = Date()
          let reply = automation.handle(request)
          say(name, String(format: "%.1f s ", Date().timeIntervalSince(began)) + reply.line())
        }
        Thread.sleep(forTimeInterval: 12)
        ask("status", "status")
        Thread.sleep(forTimeInterval: 8)
        ask("peaks", "peaks") {
          $0.seconds = 3
          $0.reset = false  // the tinySA's set-up left as it is
        }
        ask("screenshot in Downloads", "screenshot") {
          $0.reset = false
          $0.output = downloads.appendingPathComponent("tinysa-store-trial.png").path
        }
        ask("GIF in Downloads", "capture") {
          $0.seconds = 10
          $0.output = downloads.appendingPathComponent("tinysa-store-trial.gif").path
        }
        // The app's own folder for GIFs and screenshots, the Desktop until another is chosen.
        do {
          let file = SaveFolder.desktopURL.appendingPathComponent("tinysa-store-trial.txt")
          try Data("trial".utf8).write(to: file)
          say("save on the Desktop", "written")
          try? FileManager.default.removeItem(at: file)
        } catch { say("save on the Desktop", error.localizedDescription) }
        ask("status again", "status")
        DispatchQueue.main.async {
          if let png = picture(of: window) { say("window", png.base64EncodedString()) } else { say("window", "no picture") }
          say("end", "quitting")
          NSApp.terminate(nil)
        }
      }
      thread.start()
    }

    /// The window as it draws itself, a pixel a point.
    @MainActor
    private static func picture(of window: NSWindow) -> Data? {
      guard let frame = window.contentView?.superview,
        let rep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(frame.bounds.width), pixelsHigh: Int(frame.bounds.height),
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
          bytesPerRow: 0, bitsPerPixel: 0),
        let graphics = NSGraphicsContext(bitmapImageRep: rep)
      else { return nil }
      frame.displayIgnoringOpacity(frame.bounds, in: graphics)
      return rep.representation(using: .png, properties: [:])
    }
  }
#endif
