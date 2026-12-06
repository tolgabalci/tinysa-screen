#if DEBUG
  import Foundation
  import TinySAKit
  import os

  /// `tinysa-screen debug-host`, in debug builds only: the command line's own session behind the control socket, as
  /// the app's is, with no window, for checks of the programs that ask the app (scripts/mcp-check.py: the MCP server).
  /// Only on the stand-in analyzer (TINYSA_SCREEN_STANDIN_PORT) and in a check's own home (TINYSA_SCREEN_HOME): never
  /// on the analyzer itself, never beside the person's own app. SIGUSR1 turns Keep the tinySA to Myself on and off, and
  /// SIGUSR2 asks the program holding the analyzer to let go (Take Back), as the window's menu items do. It prints
  /// "ready" once its socket answers, and ends when its input does.
  enum DebugHost {
    static func run() -> Int32 {
      let environment = ProcessInfo.processInfo.environment
      guard environment["TINYSA_SCREEN_HOME"] != nil, environment["TINYSA_SCREEN_STANDIN_PORT"] != nil else {
        return CommandLineTool.fail(
          "debug-host: only in a check's own home (TINYSA_SCREEN_HOME) and on the stand-in analyzer "
            + "(TINYSA_SCREEN_STANDIN_PORT)")
      }
      let session = Session()
      session.live = true  // the live screen taken, as the window's would be
      session.recorder.keepRecent = 60  // the last minute kept, as the window keeps it (capture)
      let automation = Automation(
        session: session, isApp: false, version: CommandLineTool.version, build: CommandLineTool.build)
      Preferences.configure(automation)
      session.start()
      let server = ControlServer { request, connection in automation.handle(request, on: connection) }
      do {
        try server.start()
      } catch {
        session.stop()
        return CommandLineTool.fail("debug-host: no control socket (\(error))")
      }
      signal(SIGUSR1, SIG_IGN)
      signal(SIGUSR2, SIG_IGN)
      let keep = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .global())
      keep.setEventHandler { automation.sessions.keptByPerson.toggle() }
      keep.resume()
      let takeBack = DispatchSource.makeSignalSource(signal: SIGUSR2, queue: .global())
      takeBack.setEventHandler { _ = automation.sessions.askHolderToLetGo() }
      takeBack.resume()
      print("ready")
      fflush(stdout)
      while readLine() != nil {}
      // Ended as the app quits: each program's session told (session.closed, "app-quit") and ended.
      server.stop()
      automation.endSessions(within: 10, reason: "app-quit")
      automation.finishRecordings()
      session.stop()
      return 0
    }
  }

  /// The window's own work on each frame, done headless in a debug build's session (TINYSA_SCREEN_WINDOW_WORK=1): the
  /// last minute of frames kept (each packed), what covers the graph and whether the analyzer's markers show, and the
  /// window's peak hold. So live-check.py sees what the window costs the session under load, with no window. With
  /// TINYSA_SCREEN_WINDOW_HOLD=60 the hold keeps each level that many seconds (0: until cleared) and the recorder
  /// keeps its changes for GIFs, as the window's does (recording-memory.py: what a long recording keeps).
  enum WindowWork {
    static func attach(to session: Session) {
      session.recorder.keepRecent = 60
      let hold = PeakHold()
      if let seconds = ProcessInfo.processInfo.environment["TINYSA_SCREEN_WINDOW_HOLD"].flatMap(Double.init) {
        hold.window = seconds > 0 ? seconds : nil
        let recorder = session.recorder
        hold.onChange = { state, time in recorder.notePeaks(state, at: time ?? Date()) }
      }
      _ = session.onFrame { snapshot, time in
        let cover = ScreenState.of(snapshot)
        _ = !cover.isKeypad && AnalyzerMarkers.shown(on: snapshot, menuOpen: cover == .menu)
        hold.add(snapshot, at: time)
      }
    }
  }

  /// A value typed for the tinySA's number keypad, the window's way, in a debug build's session with no window
  /// (TINYSA_SCREEN_TYPE_ON_KEYPAD=915M, for live-check.py): once the graph shows, a value sent with no keypad open,
  /// which the session mustn't type; then, as the first number keypad comes up, the keypad read from the picture (its
  /// layout), the value typed key by key as `KeypadTyping` takes them, and sent. Keypads after it are left alone.
  /// Each said in the Mac's log ("typing").
  enum TypingCheck {
    private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "typing")

    static func attach(to session: Session, value: String) {
      let state = Seen()
      _ = session.onFrame { snapshot, _ in
        let keypad = NumberKeypad.of(snapshot)
        let (probe, opened) = state.next(graph: ScreenState.of(snapshot) == .graph, keypad: keypad != nil)
        if probe {
          session.enter("1M") { went in
            log.notice("typing: 1M with no keypad open \(went ? "sent" : "not sent", privacy: .public)")
          }
        }
        guard opened, let keypad else { return }
        var entry = KeypadEntry(layout: keypad.layout)
        let refused = value.filter { !entry.type($0) }
        let layout = keypad.layout.rawValue
        let typed = entry.text + (refused.isEmpty ? "" : ", refused \(refused)")
        log.notice("typing: a \(layout, privacy: .public) keypad, \(value, privacy: .public) typed as \(typed, privacy: .public)")
        guard entry.command != nil else { return }
        let text = entry.text
        session.enter(text) { went in
          log.notice("typing: \(text, privacy: .public) \(went ? "sent" : "not sent", privacy: .public)")
        }
      }
    }

    /// Whether the value with no keypad was tried, and whether a keypad showed in the picture before.
    private final class Seen: @unchecked Sendable {
      private let lock = NSLock()
      private var probed = false
      private var typed = false

      /// For a picture: whether to try the value with no keypad now, and whether the first keypad has come up.
      func next(graph: Bool, keypad: Bool) -> (probe: Bool, opened: Bool) {
        lock.lock()
        defer { lock.unlock() }
        let probe = !probed && graph
        let opened = keypad && !typed
        probed = probed || probe
        typed = typed || opened
        return (probe, opened)
      }
    }
  }
#endif
