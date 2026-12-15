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
      // Ended as the app quits: each program's session told (session.closed, "app-quit") and ended, however long
      // its recordings take to save.
      server.stop()
      automation.endSessions(reason: "app-quit")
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

  /// Values typed and keys clicked for the tinySA's number keypads, the window's way (`KeypadInput`), in a debug
  /// build's session with no window (TINYSA_SCREEN_TYPE_ON_KEYPAD, for live-check.py): once the graph shows, a value
  /// sent with no keypad open, which the session mustn't type; then each number keypad that comes up gets the next of
  /// its scripts, split by `|`, and keypads after them are left alone. A script's steps: a character typed (a digit, a
  /// letter, `.`, `,`, `-`), `<` for ⌫, `>` for Return, `[K]` a click on the key showing K (`[5]`, `[.]`, `[<]` the
  /// erase key, `[M]`, `[x1]` for ×1 or ENT, `[line]` the value line), `~` a wait until the pictures show the clicks
  /// passed on (3 s at most), `_` a second's wait, `R` the panel's readings read in the background as the window
  /// reads them, `S` the set-up read as the window reads it when a keypad closes, and `T` a click on the graph's
  /// middle. TINYSA_SCREEN_ON_GRAPH is a script run as the graph first shows.
  /// A click passed on goes as the window's touch and release. Each step said in the Mac's log ("typing").
  enum TypingCheck {
    private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "typing")

    static func attach(to session: Session, value: String) {
      let state = Typing(
        session: session, scripts: value.split(separator: "|", omittingEmptySubsequences: false).map(String.init))
      _ = session.onFrame { snapshot, _ in
        let cover = ScreenState.of(snapshot)
        if state.probe(graph: cover == .graph) {
          session.enter("1M") { went in
            log.notice("typing: 1M with no keypad open \(went ? "sent" : "not sent", privacy: .public)")
          }
          // A script for the graph itself (TINYSA_SCREEN_ON_GRAPH), run as it first shows.
          if let onGraph = ProcessInfo.processInfo.environment["TINYSA_SCREEN_ON_GRAPH"] {
            Thread { run(onGraph, state: state) }.start()
          }
        }
        guard let script = state.picture(snapshot, cover: cover) else { return }
        Thread { run(script, state: state) }.start()
      }
    }

    /// A script's steps, one after another, on a thread of its own.
    private static func run(_ script: String, state: Typing) {
      let session = state.session
      log.notice("typing: a \(state.layout, privacy: .public) keypad, \(script, privacy: .public)")
      var rest = Substring(script)
      while let first = rest.first {
        rest = rest.dropFirst()
        let step: String
        let action: KeypadInput.Action?
        switch first {
        case "[":
          let name = String(rest.prefix { $0 != "]" })
          rest = rest.dropFirst(name.count + 1)
          step = "[\(name)]"
          guard let at = state.position(of: name) else {
            log.notice("typing: \(step, privacy: .public) is no key of this keypad")
            continue
          }
          action = state.click(x: at.x, y: at.y)
          if action == .pass {
            session.touch(x: at.x, y: at.y)
            session.release(x: at.x, y: at.y)
          }
        case "_":
          Thread.sleep(forTimeInterval: 1)
          continue
        case "T":
          // A click on the graph's middle, as the window passes one on.
          session.touch(x: 240, y: 160)
          session.release(x: 240, y: 160)
          log.notice("typing: T clicked on the graph")
          continue
        case "S":
          // The set-up read as the window reads it when a number keypad closes (`SetupReads`): the span from the
          // console, which the peak hold starts over with when it's another.
          let span = SetupKeeper(session: session).read(for: "a keypad closed")?.span
          log.notice(
            "typing: S set-up read, span \(span.map { "\($0.start)–\($0.stop)" } ?? "not read", privacy: .public)")
          continue
        case "R":
          // The panel's readings read in the background, as the window reads them as the panel changes
          // (`SetupKeeper.readReadings`): clicks and values typed never wait behind it.
          Thread {
            let started = Date()
            let lines = ["rbw", "sweeptime", "ext_gain"]
            let sent = (try? session.console(lines, timeout: 15, keepGoing: true, reads: true, givesWay: true).get())?
              .sent.count ?? 0
            let took = String(format: "%.1f", Date().timeIntervalSince(started))
            log.notice("typing: readings read over after \(took, privacy: .public) s, \(sent) of \(lines.count) read")
          }.start()
          Thread.sleep(forTimeInterval: 0.3)
          continue
        case "~":
          let until = Date() + 3
          while !state.caughtUp, Date() < until { Thread.sleep(forTimeInterval: 0.05) }
          log.notice("typing: ~ \(state.caughtUp ? "shown" : "not shown in 3 s", privacy: .public)")
          continue
        case "<":
          step = "⌫"
          action = state.key(.erase)
        case ">":
          step = "Return"
          action = state.key(.enter)
        default:
          step = String(first)
          action = state.key(.character(first))
        }
        let said: String
        switch action {
        case .send(let value)?:
          said = "sends \(value)"
          // What the window says if it doesn't go (`KeypadTyping.sent`): nothing after a click that closed the keypad.
          let window = state.closingPassed ? "the window says nothing" : "the window says it wasn't sent"
          session.enter(value) { went in
            let result = went ? "sent" : "not sent, \(window)"
            log.notice("typing: \(value, privacy: .public) \(result, privacy: .public)")
          }
        case .tapErase?:
          said = "taps the erase key"
          let erase = (x: 300, y: 252)
          session.touch(x: erase.x, y: erase.y)
          session.release(x: erase.x, y: erase.y)
        case .cancel?:
          said = "cancels the keypad with \(cancel(state)) taps on its erase key"
        case let other?:
          said = "\(other)"
        case nil:
          said = "not the keypad's"
        }
        log.notice("typing: \(step, privacy: .public) \(said, privacy: .public), shown \(state.shown, privacy: .public)")
        Thread.sleep(forTimeInterval: first == "[" ? 0.1 : 0.25)
      }
    }

    /// The keypad cancelled with its erase key, the window's way (`EscapeRun` with `keypadOnly`): touched again each
    /// time the part a touch changes shows it did (`ScreenState.touchedPart`), or after the window's patience, until
    /// the keypad has gone. How many touches it took.
    private static func cancel(_ state: Typing) -> Int {
      let session = state.session
      var touched: (part: [UInt32], at: Date)?
      var count = 0
      let started = Date()
      while count < EscapeRun.touches, Date().timeIntervalSince(started) < EscapeRun.limit {
        Thread.sleep(forTimeInterval: 0.1)  // the window's step
        guard let screen = state.latestPicture else { continue }
        let cover = ScreenState.of(screen)
        if let touched, Date().timeIntervalSince(touched.at) < EscapeRun.patience,
          cover == .other || ScreenState.numberKeypad.touchedPart(of: screen) == touched.part
        {
          continue
        }
        guard cover == .numberKeypad, let touch = cover.escapeTouch(on: screen) else { break }
        session.touch(x: touch.x, y: touch.y)
        session.release(x: touch.x, y: touch.y)
        touched = (cover.touchedPart(of: screen), Date())
        count += 1
      }
      state.cancelEnded()
      return count
    }

    /// The keypad's input as the window keeps it, and which script is whose, under a lock: pictures come on the
    /// frames queue, steps on a script's thread.
    private final class Typing: @unchecked Sendable {
      let session: Session
      private let lock = NSLock()
      private var input = KeypadInput()
      private var latest: Snapshot?
      private var scripts: [String]
      private var probed = false
      /// The keypad on the screen has its script.
      private var started = false

      init(session: Session, scripts: [String]) {
        self.session = session
        self.scripts = scripts
      }

      private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
      }

      /// Whether to try a value with no keypad open now: once, as the graph first shows.
      func probe(graph: Bool) -> Bool {
        locked {
          defer { probed = probed || graph }
          return graph && !probed
        }
      }

      /// A picture: the script for a number keypad that has come up whole, if it's the next to get one.
      func picture(_ snapshot: Snapshot, cover: ScreenState) -> String? {
        locked {
          latest = snapshot
          if input.picture(snapshot, cover: cover) == .changed {
            TypingCheck.log.notice("typing: the line changed on the tinySA, the value typed dropped")
          }
          if cover != .numberKeypad { started = false }
          guard !started, input.keypad != nil, !scripts.isEmpty else { return nil }
          started = true
          return scripts.removeFirst()
        }
      }

      var latestPicture: Snapshot? { locked { latest } }
      func cancelEnded() { locked { input.cancelEnded() } }

      var layout: String { locked { input.keypad?.layout.rawValue ?? "unread" } }
      var shown: String { locked { input.shown.map { "\"\($0)\"" } ?? "the tinySA's own line" } }
      var caughtUp: Bool { locked { input.caughtUp } }
      var closingPassed: Bool { locked { input.closingPassed } }

      func key(_ key: KeypadInput.Key) -> KeypadInput.Action? { locked { input.key(key, on: latest) } }
      func click(x: Int, y: Int) -> KeypadInput.Action { locked { input.click(x: x, y: y, on: latest) } }

      /// The middle of the key showing `name` ("5", "M", "x1" for ×1 or ENT, "<" the erase key), or of the value line.
      func position(of name: String) -> (x: Int, y: Int)? {
        locked {
          if name == "line" { return (240, 304) }
          guard let layout = input.keypad?.layout else { return nil }
          let wanted: NumberKeypad.Key =
            name == "x1" ? .unit(nil) : name == "<" ? .erase
            : "GMkmun".contains(name) && name.count == 1 ? .unit(name.first) : .characters(name)
          for row in 0..<4 {
            for column in 0..<4 where layout.key(atX: column * 120 + 60, y: row * 72 + 36) == wanted {
              return (column * 120 + 60, row * 72 + 36)
            }
          }
          return nil
        }
      }
    }
  }
#endif
