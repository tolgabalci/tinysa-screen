#if DEBUG
  import Foundation
  import TinySAKit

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
      automation.peakSettings = { Preferences.programPeaks }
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
#endif
