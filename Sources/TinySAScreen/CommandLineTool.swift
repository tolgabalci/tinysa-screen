import Foundation
import TinySAKit

/// The command line: `tinysa-screen record --seconds 30 --output spectrum.gif`, and capture, screenshot, status. With
/// the app open, the app does it (it has the analyzer, and the seconds it keeps); without, the command line does it
/// alone, sharing the analyzer as the app would (borrowing and feeding included), without a window.
enum CommandLineTool {
  static let commands = [
    "record", "record-start", "record-stop", "clear-peaks", "capture", "screenshot", "sweep", "peaks", "trace", "send",
    "escape", "close", "status", "version", "mcp", "help",
  ]

  static let usage = """
    tinySA Screen: the screen of a tinySA spectrum analyzer, live on the Mac.

    Usage:
      tinysa-screen                     open the app
      tinysa-screen record --seconds N --output FILE.gif [options]
                                        record the screen for N seconds (at least 1, no limit) as an animated GIF
      tinysa-screen record-start --output FILE.gif [--id ID] [options]
                                        start recording until record-stop (with the app open, or in a session)
      tinysa-screen record-stop --id ID [--json]
                                        stop it: the GIF saved, and what's in it, every peak it held among it
      tinysa-screen clear-peaks --id ID [--json]
                                        clear a recording's peaks now: held afresh from here (in a session, all
                                        of the session's recordings without --id)
      tinysa-screen capture [--seconds N] --output FILE.gif [options]
                                        save the last N seconds the open app keeps (all of them without --seconds)
      tinysa-screen screenshot --output FILE.png [--sharp] [--no-peaks] [--json]
                                        save the screen as it is now, the peaks held over it as the window's
      tinysa-screen sweep [--start F --stop F] [--json]
                                        the span the tinySA sweeps, or set it (a tinySA Ultra on USB)
      tinysa-screen peaks [--seconds N] [--count N] [--json]
                                        the highest peaks of the live trace over N seconds (10), read from the
                                        screen: the analyzer is asked nothing
      tinysa-screen peaks --follow [--events] [--seconds N] [--json]
                                        the peaks held as they change, until Control-C (or N seconds); with --events
                                        a line each time a peak appears, rises to a new high or leaves the hold
      tinysa-screen trace [--sweeps N | --seconds S] [--trace 2] [--peaks] [--json | --csv]
                                        each sweep's levels as it's drawn (data 2: the live trace), until Control-C
                                        or N sweeps (S seconds): with the window open, it sweeps on, every sweep in
                                        it; --peaks adds the peaks held from the levels themselves
      tinysa-screen status [--json]     what tinySA Screen sees: the analyzer, a program feeding pictures, the
                                        seconds it keeps
      tinysa-screen send COMMAND... [--keep-going] [--json]
                                        the analyzer's console commands, as typed there ("sweep", "marker 1 on"),
                                        in order, stopping at one it refuses (--keep-going: each sent, each
                                        refusal on its own reply): each one's reply
      tinysa-screen send --stdin [--name NAME] [--purpose TEXT] [--hold] [--wait S] [--show]
                                        a session: a command a line (or a request as JSON: {"command":"screenshot",
                                        "output":"x.png","ref":"s1"}), a line of JSON back for each, until the input
                                        ends; the first line out is its hello, then replies ("type":"reply", with
                                        their "ref") and events ("type":"event"); with a ref, record-stop, record,
                                        capture, peaks, status and version run beside the console commands
      tinysa-screen escape [--json]     back to the analyzer's main screen: a number keypad or a menu closed
      tinysa-screen close [--json]      close the app's window (a program closes it only if its --show opened it)
      tinysa-screen version [--json]    the version, and what this copy can do ("features")
      tinysa-screen mcp [--read-only] [--allow-send] [--allow-hold] [--save-to DIR] [--print-config]
                                        an MCP server for AI agents (claude mcp add tinysa-screen -- tinysa-screen
                                        mcp): its tools work through the app, the person first

    Options:
      -s, --seconds N     how long (record, peaks), or how many of the kept seconds (capture)
      --count N           peaks: how many (5; at most 9)
      -o, --output FILE   where to save it; an existing file is replaced
      --small             the GIF at the screen's own size (480 × 320 for a tinySA Ultra); the default is twice that
      --sharp             the screenshot at twice the screen's size; the default is its own size
      --speed N           a GIF plays N times faster than it happened (1 to 20; 1 by default)
      --fps N             a faster GIF's frames a second at most (1 to 10); every frame by default
      --min-playing S     a faster GIF plays at least S seconds (slower than --speed, if need be, never under 1×)
      --no-peaks          no peaks over the screen: a GIF or screenshot has them unless told not to, held as the
                          window holds them (its rules and count, Settings › Peak hold) and labelled; a recording's
                          reply lists every peak it held. Its own peaks build up for the whole recording (never
                          cleared), the window's carried in if they were showing
      --peak-hold S       recordings: hold each level S seconds, so peaks fade (until cleared by default)
      --caption purpose   a line under the screen saying the session's purpose as it changes (in a session)
      --id ID             record-start, record-stop: which recording (record-start makes one up without it)
      --no-date           no date under the screen in the GIF
      --no-time           no time under the screen in the GIF
      --no-elapsed        no time into the GIF and its length under the screen (0:10 / 2:30)
      --no-progress       no bar under the screen that fills as the GIF plays
      --no-speed          no speed on a GIF that plays faster (20×): it's left of the date, or in the screen's top
                          right corner when nothing is under the screen
                          (a GIF says all of these unless told not to; all five off, nothing is under the screen)
      --start F --stop F  record: sweep this span while recording, and put the tinySA's own back afterwards;
                          sweep: set it. Frequencies like 902M, 2.4G, 433.92MHz or 915000000
      --keep-span         record: leave the tinySA on the span afterwards
      --name NAME         who is asking, shown in the app's window while it records
      --stdin             send: commands from the standard input, one a line, until it ends
      --hold              send --stdin: no other program changes the analyzer while the session lasts
      --purpose TEXT      what it's for, shown in the window with the name
      --wait S            while the analyzer is held, wait up to S seconds rather than fail (busy, held)
      --show              open the app's window (without taking the focus) if it's closed, and do it through it
      --close-after       send --stdin --show: close the window as the session ends, if this session opened it and
                          nothing else uses it
      --json              the result as one line of JSON, for programs: {"ok": true, "file": ..., "seconds": ...};
                          a failure too: {"ok": false, "error": ..., "code": "usage" | "unavailable" | "keypad" | ...}
      -h, --help          this help
      --version           the version

    With the app open, the app records (its window says so); without, the command line uses the analyzer itself, or the
    pictures of a program that feeds them, and lets go when done. A recording starts only from a live picture: when
    none comes within 15 seconds it fails with the reason. Exit status: 0 done, 1 failed, 2 wrong usage.

    Examples:
      tinysa-screen record -s 30 -o ~/Desktop/band.gif
      tinysa-screen record -s 20 --start 2.4G --stop 2.4835G -o wifi.gif
      tinysa-screen capture -s 15 -o last15.gif --json
      tinysa-screen peaks -s 30 --json
      tinysa-screen screenshot -o screen.png

    More: https://github.com/tolgabalci/tinysa-screen/blob/main/docs/COMMAND-LINE.md
    """

  /// Whether the arguments ask for the command line rather than the app: anything but the arguments macOS (or Xcode)
  /// gives an app it opens, "-psn_…", and "-NS…" or "-Apple…" with a value.
  static func isAsked(_ arguments: [String]) -> Bool {
    var args = arguments.dropFirst()[...]
    while let arg = args.first {
      args = args.dropFirst()
      if arg.hasPrefix("-psn_") { continue }
      if arg.hasPrefix("-NS") || arg.hasPrefix("-Apple") {
        args = args.dropFirst()  // its value
        continue
      }
      return true
    }
    return false
  }

  /// Runs the command line: the exit status.
  static func run(_ arguments: [String]) -> Int32 {
    #if DEBUG
      // A check's own folder for the integration files (a stand-in feeder's, the socket), as the debug app takes it.
      if let home = ProcessInfo.processInfo.environment["TINYSA_SCREEN_HOME"] {
        Integration.useHome(URL(fileURLWithPath: home))
      }
    #endif
    Preferences.register()  // Settings' defaults, for the peaks programs ask for
    LabelCache.enabled = true  // labels read before, by the app or an earlier command, known at once
    var args = Array(arguments.dropFirst())
    json = args.contains("--json")
    // The command may come after options ("--json status"): the first word that isn't an option or an option's value
    // (`--name status record` records, for a program called status).
    var command: String
    if let at = commandIndex(args) {
      command = args.remove(at: at)
    } else {
      return fail("Which command: \(commands.filter { $0 != "help" }.joined(separator: ", ")) (tinysa-screen --help)")
    }
    if ["help", "-h", "--help"].contains(command) {
      print(usage)
      return 0
    }
    if command == "--version", !json {
      print("tinySA Screen \(version)")
      return 0
    }
    if command == "--version" { command = "version" }
    guard commands.contains(command) else { return fail("Unknown command \"\(command)\" (tinysa-screen --help)") }
    // The Mac's text recognition made ready meanwhile, for what may read the screen's labels here.
    if ["peaks", "record", "record-start", "screenshot", "send", "trace"].contains(command) { TextRecognition.warmUp() }
    if command == "mcp" { return MCPServer.run(args) }  // an MCP server for AI agents: options of its own

    var request = ControlRequest(command: command)
    var csv = false
    var untilStopped = false
    var sharp = false
    var stdin = false
    var show = false
    while !args.isEmpty {
      let arg = args.removeFirst()
      func value() -> String? { args.isEmpty ? nil : args.removeFirst() }
      switch arg {
      case "-s", "--seconds":
        guard let text = value(), let seconds = Double(text) else { return fail("--seconds needs a number") }
        request.seconds = seconds
      case "-o", "--output":
        guard let path = value() else { return fail("--output needs a file") }
        request.output = absolute(path)
      case "--small": request.scale = 1
      case "--sharp": sharp = true
      case "--scale":
        guard let text = value(), let scale = Int(text), [1, 2].contains(scale) else { return fail("--scale needs 1 or 2") }
        request.scale = scale
        sharp = scale == 2
      case "--no-date": request.date = false
      case "--no-time": request.time = false
      case "--speed":
        guard let text = value(), let speed = Double(text), (1...20).contains(speed) else {
          return fail("--speed needs a number from 1 to 20")
        }
        request.speed = speed
      case "--fps":
        guard let text = value(), text == "full" || Int(text).map({ (1...10).contains($0) }) == true else {
          return fail("--fps needs a number from 1 to 10, or full (every frame, as without it)")
        }
        request.fps = Int(text)
      case "--min-playing":
        guard let text = value(), let seconds = Double(text), seconds >= 0 else { return fail("--min-playing needs seconds") }
        request.minPlaying = seconds
      case "--peaks": request.peaks = true
      case "--no-peaks": request.peaks = false
      case "--peak-hold":
        guard let text = value(), let seconds = Double(text), seconds >= 0 else {
          return fail("--peak-hold needs seconds (0 for until cleared)")
        }
        request.peakHold = seconds
      case "--keep-going": request.keepGoing = true
      case "--until-stopped" where command == "record": untilStopped = true
      case "--follow": request.follow = true
      case "--events": request.events = true
      case "--caption":
        guard let text = value(), !text.trimmingCharacters(in: .whitespaces).isEmpty else {
          return fail("--caption needs words for the line under the screen (--caption-purpose: the session's purpose)")
        }
        request.caption = text
      case "--caption-purpose": request.caption = "purpose"
      case "--id":
        guard let id = value(), !id.isEmpty else { return fail("--id needs a name for the recording") }
        request.id = id
      case "--no-elapsed": request.elapsed = false
      case "--no-progress": request.progress = false
      case "--no-speed-label", "--no-speed": request.speedIndicator = false
      case "--no-strip":
        request.date = false
        request.time = false
        request.elapsed = false
        request.progress = false
        request.speedIndicator = false
      case "--name":
        guard let name = value() else { return fail("--name needs a name") }
        request.name = name
      case "--start", "--stop":
        guard let text = value(), let hertz = Frequency.parse(text) else {
          return fail("\(arg) needs a frequency, such as 902M or 2.4G")
        }
        if arg == "--start" { request.start = hertz } else { request.stop = hertz }
      case "--keep-span": request.restore = false
      case "--count":
        guard let text = value(), let count = Int(text), (1...9).contains(count) else {
          return fail("--count needs a number from 1 to 9")
        }
        request.count = count
      case "--json": break  // seen above
      case "--csv" where command == "trace": csv = true
      case "--sweeps" where command == "trace":
        guard let text = value(), let sweeps = Int(text), sweeps >= 1 else { return fail("--sweeps needs a number, 1 or more") }
        request.sweeps = sweeps
      case "--trace" where command == "trace":
        guard let text = value(), let trace = Int(text), (0...2).contains(trace) else {
          return fail("--trace needs 0, 1 or 2 (data 2: the live trace)")
        }
        request.trace = trace
      case "--stdin" where command == "send": stdin = true
      case "--hold": request.hold = true
      case "--show": show = true
      case "--close-after": request.closeAtEnd = true
      case "--purpose":
        guard let text = value() else { return fail("--purpose needs words") }
        request.purpose = text
      case "--wait":
        guard let text = value(), let seconds = Double(text), seconds >= 0 else { return fail("--wait needs seconds") }
        request.wait = seconds
      case "-h", "--help":
        print(usage)
        return 0
      default:
        if command == "send", !arg.hasPrefix("--") {
          request.lines = (request.lines ?? []) + [arg]  // a command, as typed at the analyzer's console
        } else if request.seconds == nil, let seconds = Double(arg), ["record", "capture", "peaks"].contains(command) {
          request.seconds = seconds
        } else {
          return fail("Unknown option \"\(arg)\" (tinysa-screen --help)")
        }
      }
    }
    if command == "screenshot" { request.scale = sharp ? 2 : 1 }
    if command == "record", untilStopped, request.seconds != nil {
      return fail("--until-stopped records until Control-C: no --seconds with it")
    }
    if command == "record", request.seconds == nil, request.start != nil || request.stop != nil {
      return fail("A recording with a span of its own needs --seconds N")
    }
    if ["record-stop", "clear-peaks"].contains(command), request.id == nil { return fail("Which recording: --id ID") }
    if let seconds = request.seconds {
      switch command {
      case "record":
        guard seconds >= 1 else { return fail("--seconds: at least 1") }
      case "capture":
        guard (1...FrameRecorder.longestAllowed).contains(seconds) else {
          return fail("--seconds: 1 to \(Int(FrameRecorder.longestAllowed))")
        }
      case "peaks", "trace": break  // checked below, and by the shared checks
      default: return fail("--seconds goes with record, capture, peaks and trace")
      }
    }
    if let start = request.start, let stop = request.stop, start >= stop {
      return fail("The span's start must be below its stop")
    }
    if !["status", "sweep", "peaks", "trace", "send", "escape", "close", "version", "--version", "record-stop",
      "clear-peaks"].contains(command),
      request.output == nil
    {
      return fail("Where to save it: --output FILE")
    }
    if request.hold == true, !(command == "send" && stdin) { return fail("--hold goes with send --stdin (a session)") }
    // The checks every way in makes (the socket's too), named as the options are here; a session's options are its own.
    if !stdin, let (field, message) = request.problem() {
      let flag = flags[field] ?? field
      return fail(message.hasPrefix("doesn't") ? "\(flag) \(message)" : "\(flag): \(message)")
    }
    // The window opened first when asked (without the focus), so the request goes through it.
    var opened = false
    if show {
      switch openWindow() {
      case .success(let didOpen): opened = didOpen
      case .failure(let failure):
        // A session's output is JSON lines (a program reads them), --json or not.
        if json || stdin {
          print(ControlReply.failure(failure.message, code: .unanswered).line())
        } else {
          FileHandle.standardError.write(Data("tinysa-screen: \(failure.message)\n".utf8))
        }
        return 1
      }
    }
    if command == "send" {
      if stdin {
        if request.lines != nil { return fail("send --stdin takes its commands from the input, not as arguments") }
        return stdinSession(request, opened: opened)
      }
      if request.lines == nil { return fail("Which commands: send COMMAND..., or send --stdin") }
      // A word that can't be a command alone ("1", "on"): its command's arguments, given unquoted.
      if let stray = (request.lines ?? []).first(where: Self.isArgumentAlone) {
        return fail(
          "\"\(stray)\" isn't a command: quote each command with its arguments, as in send 'marker 1 on' 'sweep'")
      }
    }
    if command == "peaks", request.follow != true, let seconds = request.seconds, !(1...600).contains(seconds) {
      return fail("--seconds: 1 to 600 (peaks --follow runs as long as asked)")
    }
    if (request.start == nil) != (request.stop == nil) { return fail("A span needs both --start and --stop") }
    if (request.start != nil || request.restore != nil), !["record", "sweep"].contains(command) {
      return fail("--start, --stop and --keep-span go with record and sweep")
    }
    if request.name == nil { request.name = parentProgram() ?? "the command line" }

    if command == "peaks", request.follow == true { return followPeaks(request) }
    // A recording on the span as it is: begun and stopped in a session of its own, so it can be stopped and saved
    // early (Control-C), or run until stopped.
    if command == "record", request.start == nil, request.stop == nil {
      return recordUntilStopped(request, opened: opened)
    }
    if command == "trace" { return traceSweeps(request, csv: csv) }
    var reply = carryOut(request)
    if opened { reply.opened = true }
    if command == "version" {
      reply.cli = VersionInfo(version: version, build: build)
      reply.python = pythonFolder
    }
    warnIfOtherCopy(reply)
    if json {
      print(reply.line())
    } else if reply.ok {
      print(describe(reply, command: request.command))
    } else {
      if request.command == "send", let replies = reply.replies, !replies.isEmpty {
        print(describe(reply, command: "send"))  // the ones before the refusal
      }
      complain(reply)
    }
    return exitStatus(reply)
  }

  /// The open app another copy than this command line (an update installed while it ran): said on the standard
  /// error, the reply's version and build being the app's.
  static func warnIfOtherCopy(_ reply: ControlReply) {
    guard reply.app == true, let appVersion = reply.version,
      let warning = VersionInfo.mismatch(
        app: VersionInfo(version: appVersion, build: reply.build), cli: VersionInfo(version: version, build: build))
    else { return }
    FileHandle.standardError.write(Data("tinysa-screen: \(warning)\n".utf8))
  }

  /// `record` on the span as it is: record-start in a session of its own, then record-stop once its seconds are over,
  /// or at the first Control-C (or SIGTERM, or the input's end when it's a pipe or a terminal): the GIF saved either
  /// way, the reply saying where it stopped. A second Control-C quits at once. Without seconds, until stopped.
  static func recordUntilStopped(_ request: ControlRequest, opened: Bool) -> Int32 {
    let stop = Flag()
    let signals = [SIGINT, SIGTERM, SIGHUP].map { number -> DispatchSourceSignal in
      signal(number, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler {
        if stop.isSet { exit(128 + number) }  // a second: at once
        stop.set()
        FileHandle.standardError.write(Data("tinysa-screen: stopping and saving (Control-C again to quit at once)\n".utf8))
      }
      source.resume()
      return source
    }
    defer { withExtendedLifetime(signals) {} }
    let name = request.name ?? parentProgram() ?? "the command line"
    var opening = ControlRequest(command: "session", name: name)
    opening.pid = getpid()
    // The session: the open app's, or the command line's own.
    var sessionID: String?
    var link: ControlClient.SessionConnection?
    var own: (session: Session, automation: Automation)?
    do {
      if let (first, connection) = try ControlClient.openSession(opening, timeout: 30, event: { _ in }) {
        guard first.ok else {
          json ? print(first.line()) : complain(first)
          return exitStatus(first)
        }
        warnIfOtherCopy(first)
        sessionID = first.session
        link = connection
      } else {
        let session = Session()
        let automation = Automation(session: session, isApp: false, version: version, build: build)
        automation.peakSettings = { Preferences.programPeaks }
        session.start()
        own = (session, automation)
        sessionID = automation.openLocalSession(name: name, pid: getpid(), purpose: nil, hold: false)
      }
    } catch {
      let failure = ControlReply.failure("tinySA Screen's answer couldn't be read: \(error.localizedDescription)", code: .unanswered)
      json ? print(failure.line()) : complain(failure)
      return 1
    }
    func ask(_ request: ControlRequest) -> ControlReply {
      var request = request
      request.session = sessionID
      request.name = name
      if let own { return own.automation.handle(request) }
      return (try? ControlClient.send(request, timeout: answerTime(request)))
        ?? .failure("tinySA Screen closed meanwhile", code: .unanswered)
    }
    func end() {
      if let own, let sessionID {
        own.automation.closeLocalSession(sessionID, quickly: true)
        own.session.stop()
      } else if let sessionID {
        var end = ControlRequest(command: "end")
        end.session = sessionID
        _ = try? ControlClient.send(end, timeout: 60)
        link?.end()
      }
    }
    var start = request
    start.command = "record-start"
    start.seconds = nil
    start.restore = nil
    start.id = "record"
    let begun = ask(start)
    guard begun.ok else {
      end()
      json ? print(begun.line()) : complain(begun)
      return exitStatus(begun)
    }
    let began = Date()
    // The input's end stops it too, when there is input to end (a pipe, a terminal: not /dev/null).
    var info = stat()
    if fstat(0, &info) == 0, isatty(0) != 0 || (info.st_mode & S_IFMT) == S_IFIFO {
      Thread {
        while readLine() != nil {}
        stop.set()
      }.start()
    }
    if request.seconds == nil, !json {
      FileHandle.standardError.write(Data("tinysa-screen: recording until Control-C\n".utf8))
    }
    while !stop.isSet, request.seconds.map({ Date().timeIntervalSince(began) < $0 }) ?? true {
      Thread.sleep(forTimeInterval: 0.05)
    }
    var stopping = ControlRequest(command: "record-stop")
    stopping.id = begun.id
    var reply = ask(stopping)
    let elapsed = (Date().timeIntervalSince(began) * 10).rounded() / 10
    if stop.isSet, reply.ok {
      reply.notes = (reply.notes ?? [])
        + ["Stopped at \(elapsed) s" + (request.seconds.map { ", before the \(Int($0)) s asked" } ?? "")]
    }
    end()
    if opened { reply.opened = true }
    if json {
      print(reply.line())
    } else if reply.ok {
      print(describe(reply, command: "record"))
    } else {
      complain(reply)
    }
    return exitStatus(reply)
  }

  /// A console command's argument on its own (a number, on, off, auto): not a command.
  static func isArgumentAlone(_ line: String) -> Bool {
    let word = line.trimmingCharacters(in: .whitespaces).lowercased()
    return Double(word) != nil || ["on", "off", "auto", "all"].contains(word)
  }

  /// The program that ran this command, as the window names it: a script's own name when an interpreter or a shell
  /// ran it (survey.py, not python3), else the program's.
  static func parentProgram() -> String? {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, getppid()]
    var size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
    let count = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
    // After the count: the executable's path, padding, then the arguments, each ending in a 0.
    var words: [String] = []
    var i = 4
    while i < size, buffer[i] != 0 { i += 1 }  // the executable's path
    while i < size, buffer[i] == 0 { i += 1 }
    while i < size, words.count < Int(count) {
      let start = i
      while i < size, buffer[i] != 0 { i += 1 }
      words.append(String(decoding: buffer[start..<i], as: UTF8.self))
      i += 1
    }
    guard var first = words.first.map({ ($0 as NSString).lastPathComponent }), !first.isEmpty else { return nil }
    if first.hasPrefix("-") { first.removeFirst() }  // a login shell's "-zsh"
    let interpreters = ["python", "ruby", "node", "perl", "bash", "zsh", "sh", "osascript", "swift"]
    let lower = first.lowercased()
    guard interpreters.contains(where: { lower == $0 || lower.hasPrefix($0) && lower.dropFirst($0.count).allSatisfy { "0123456789.".contains($0) } })
    else { return first }
    // A script it runs: its name (`-m module`: the module's); code given with -c: the interpreter's.
    let arguments = Array(words.dropFirst())
    if arguments.contains("-c") { return first }
    if let m = arguments.firstIndex(of: "-m"), m + 1 < arguments.count { return arguments[m + 1] }
    guard let script = arguments.first(where: { !$0.hasPrefix("-") }) else { return first }
    return (script as NSString).lastPathComponent
  }

  /// The exit status for a reply: 0 when it worked, 2 when it was asked wrongly, 3 when asking again later can work
  /// (busy, held, keypad, timeout), else 1.
  static func exitStatus(_ reply: ControlReply) -> Int32 {
    if reply.ok { return 0 }
    switch reply.code.flatMap(ControlReply.Code.init(rawValue:)) {
    case .usage: return 2
    case let code? where code.retryable: return 3
    default: return 1
    }
  }

  /// A failure as words on the standard error, its code first ("[busy] record.py holds the tinySA").
  static func complain(_ reply: ControlReply) {
    FileHandle.standardError.write(Data("tinysa-screen: [\(reply.code ?? "failed")] \(reply.error ?? "failed")\n".utf8))
  }

  /// Whether `--json` was asked: failures (wrong usage too) then come as JSON on the standard output.
  nonisolated(unsafe) static var json = false

  /// `send --stdin`: a session. Its first line out is its hello ({"type": "hello", "protocol": 1, "session": ...}), or
  /// a reply saying why there's none; then a request a line (a console command, or a request as JSON), a reply for
  /// each ({"type": "reply", "ref": ...}), and events as lines of their own ({"type": "event", "event": "hold.wanted",
  /// "seq": 1}: hold.ended, analyzer.gone, analyzer.back, peaks followed). Requests are answered in order, except
  /// those asked with a ref that don't use the console (`Automation.runsBeside`): their replies come when they're done. Through
  /// the open app, named in its window, holding the analyzer with --hold; without it, the command line's own session,
  /// kept for the whole input, let go of when it ends or the program is stopped. Its end commands (on-end) are sent as
  /// it ends, once the replies still to come have come.
  static func stdinSession(_ options: ControlRequest, opened: Bool) -> Int32 {
    let name = options.name ?? parentProgram() ?? "the command line"
    let out = Printer()
    var opening = ControlRequest(command: "session", name: name)
    opening.hold = options.hold
    opening.purpose = options.purpose
    opening.wait = options.wait
    opening.pid = getpid()
    opening.closeAtEnd = options.closeAtEnd == true && opened  // --close-after: the window its --show opened
    let interrupted = Flag()
    let ending = Flag()  // this end ends the session (end, or the input's end): the app closing it then is no surprise
    let ownSession = SessionBox()
    let connection = ConnectionBox()
    let localEnd = EndBox()
    let numbering = Numbering()
    let closed = ClosedBox()
    let beside = DispatchGroup()  // requests running beside the console work, their replies still to come
    /// The session's last line, when this end must say it (the app's own didn't come, or there is no app).
    func closing(_ reason: String, ref: String? = nil, files: [String]? = nil, onEnd: [String]? = nil, note: String? = nil)
      -> ControlReply
    {
      var line = ControlReply(ok: true)
      line.event = "session.closed"
      line.reason = reason
      line.ref = ref
      line.files = files
      line.onEnd = onEnd
      line.note = note
      return numbering.next(line)
    }
    let signals = [SIGINT, SIGTERM, SIGHUP].map { number -> DispatchSourceSignal in
      signal(number, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler {
        interrupted.set()
        ending.set()
        connection.get()?.end()  // the app ends the session (its recordings saved, its end commands sent)
        // Here: its recordings saved (those being stopped too) and its end commands sent, 20 s at most, then the
        // analyzer let go of properly.
        var ended: (files: [String], onEnd: [String])?
        if let close = localEnd.get() {
          let done = DispatchSemaphore(value: 0)
          let deadline = DispatchTime.now() + 20
          let result = ClosedBox()
          Thread {
            let (files, onEnd) = close()
            _ = beside.wait(timeout: deadline)
            var line = ControlReply(ok: true)
            line.files = files
            line.onEnd = onEnd
            result.set(line)
            done.signal()
          }.start()
          _ = done.wait(timeout: deadline)
          ended = result.get().map { ($0.files ?? [], $0.onEnd ?? []) }
        }
        out.line(closing("interrupted", files: ended?.files, onEnd: ended?.onEnd, note: "Stopped by a signal"))
        ownSession.get()?.stop()
        exit(128 + number)
      }
      source.resume()
      return source
    }
    defer { withExtendedLifetime(signals) {} }

    // The app's session, or the command line's own.
    var sessionID: String?
    var own: (session: Session, automation: Automation)?
    do {
      let wait = options.hold == true ? (options.wait ?? 7 * 24 * 3600) + 60 : 30
      let printed: @Sendable (ControlReply) -> Void = { event in
        numbering.saw(event.seq)
        out.line(event)
        if event.event == "session.closed" { closed.set(event) }
      }
      if let (first, link) = try ControlClient.openSession(opening, timeout: wait, event: printed) {
        var line = first
        if opened { line.opened = true }
        warnIfOtherCopy(first)
        out.line(line)
        guard first.ok else { return exitStatus(first) }
        sessionID = first.session
        connection.set(link)
        // The app ending the session unasked (quitting), or gone: said, and not 0, the program's input or not.
        Thread {
          link.waitUntilEnded()
          guard !ending.isSet else { return }
          if closed.get() == nil {
            out.line(closing("app-gone", note: "tinySA Screen went away during the session"))
          }
          exit(1)
        }.start()
      } else {
        let session = Session()
        session.live = false  // no window to show a live picture: commands straight to the console
        session.keepsAnalyzer = options.hold == true
        let automation = Automation(session: session, isApp: false, version: version, build: build)
        automation.peakSettings = { Preferences.programPeaks }
        session.start()
        own = (session, automation)
        // A session of its own here too: its purpose for a recording's caption, its end commands, its recordings.
        let localID = automation.openLocalSession(
          name: name, pid: getpid(), purpose: options.purpose, hold: options.hold == true)
        sessionID = localID
        localEnd.set { automation.closeLocalSession(localID, quickly: interrupted.isSet) }  // the files and end commands
        ownSession.set(session)
        var line = automation.hello(session: "local")
        line.holder = Holder(name: name, pid: getpid(), purpose: options.purpose)
        out.line(line)
        // Its events (peaks it follows), and the analyzer going off USB and coming back, numbered as the app's are.
        let watchID = sessionID
        let watcher = Thread {
          var watch = PictureWatch()
          while !interrupted.isSet, !ending.isSet {
            if let watchID { for event in automation.events(for: watchID) { out.line(numbering.next(event)) } }
            if let event = watch.event(session.status, newest: session.pictureCame, span: { automation.spanOnScreenNow() }) {
              out.line(numbering.next(event))
            }
            Thread.sleep(forTimeInterval: 0.1)
          }
        }
        watcher.start()
      }
    } catch {
      out.line(.failure("tinySA Screen's answer couldn't be read: \(error.localizedDescription)", code: .unanswered))
      return 1
    }

    var number = 0
    var endRef: String?
    let input = InputLines()
    while let text = input.next().map({ $0.trimmingCharacters(in: .whitespaces) }) {
      number += 1
      if text.isEmpty { continue }
      // Console commands already waiting with this one (sent together) go to the analyzer as one job, each still
      // answered on its own, by its line's number: one pause of the live screen for them all.
      if !text.hasPrefix("{") {
        var batch = [(text: text, number: number)]
        while batch.count < 50, let more = input.peek()?.trimmingCharacters(in: .whitespacesAndNewlines), !more.isEmpty,
          !more.hasPrefix("{")
        {
          _ = input.next()
          number += 1
          batch.append((more, number))
        }
        if batch.count > 1 {
          var request = ControlRequest(command: "send", lines: batch.map(\.text))
          request.keepGoing = true
          request.name = name
          request.session = sessionID
          request.wait = options.wait
          let asked = request
          let reply: ControlReply
          if let mine = own {
            reply = mine.automation.handle(asked) { interrupted.isSet }
          } else {
            reply =
              (try? ControlClient.send(asked, timeout: answerTime(asked)))
              ?? .failure("tinySA Screen closed during the session", code: .unanswered)
          }
          for (i, line) in batch.enumerated() { out.line(reply.part(i, ref: String(line.number))) }
          continue
        }
      }
      var request: ControlRequest
      if text.hasPrefix("{") {
        switch ControlRequest.parse(text) {
        case .success(let parsed): request = parsed
        case .failure(let problem):
          out.line(problem)  // naming the field, with the request's ref
          continue
        }
        if let output = request.output { request.output = absolute(output) }
        if request.command == "end" {  // the session's end, as the input's end would be: what follows isn't read
          endRef = request.ref
          break
        }
      } else {
        request = ControlRequest(command: "send", lines: [text])
        request.ref = String(number)  // a plain line's ref: its line number
      }
      if request.name == nil { request.name = name }
      request.session = sessionID
      if request.wait == nil { request.wait = options.wait }
      let asked = request
      let answer = { () -> ControlReply in
        if let mine = own { return mine.automation.handle(asked) { interrupted.isSet } }
        do {
          return try ControlClient.send(asked, timeout: answerTime(asked))
            ?? .failure("tinySA Screen closed during the session", code: .unanswered)
        } catch {
          return .failure("tinySA Screen's answer couldn't be read: \(error.localizedDescription)", code: .unanswered)
        }
      }
      // One that doesn't use the analyzer's console, asked with a ref, runs beside the console work: its reply comes
      // when it's done, by its ref, the lines after it carried on with meanwhile. The rest in order.
      if request.ref != nil, text.hasPrefix("{"), Automation.runsBeside(request) {
        beside.enter()
        Thread {
          out.line(answer())
          beside.leave()
        }.start()
        continue
      }
      out.line(answer())
    }
    // The input's end, or end: the replies still to come, then the session ends: its recordings saved, its end
    // commands sent (in the app, there), and session.closed says so. 0 once it has; the app gone before it, not 0.
    beside.wait()
    ending.set()
    if let mine = own {
      let (files, onEnd) = localEnd.take()?() ?? ([], [])  // once: not again from a signal meanwhile
      out.line(closing("ended", ref: endRef, files: files, onEnd: onEnd))
      interrupted.set()
      mine.session.stop()
      return 0
    }
    guard let link = connection.get() else { return 1 }
    var end = ControlRequest(command: "end")
    end.session = sessionID
    end.ref = endRef
    end.name = name
    let reply = (try? ControlClient.send(end, timeout: 120)) ?? nil
    if closed.wait(reply?.ok == true ? 10 : 2) == nil {
      // The app's line didn't come: said here, from its answer to end, or the app gone.
      if reply?.ok == true {
        out.line(closing("ended", ref: endRef, files: reply?.files, onEnd: reply?.onEnd))
      } else {
        out.line(closing("app-gone", ref: endRef, note: reply?.error ?? "tinySA Screen went away during the session"))
        link.end()
        return 1
      }
    }
    link.end()
    return closed.get().map { $0.reason == "ended" } ?? (reply?.ok == true) ? 0 : 1
  }

  /// The option that sets each field of a request, for the shared checks' messages.
  static let flags: [String: String] = [
    "seconds": "--seconds", "output": "--output", "scale": "--small or --sharp", "date": "--no-date",
    "time": "--no-time", "name": "--name", "start": "--start", "stop": "--stop", "restore": "--keep-span",
    "count": "--count", "lines": "the commands", "hold": "--hold", "purpose": "--purpose", "wait": "--wait",
    "speed": "--speed", "fps": "--fps", "minPlaying": "--min-playing", "peaks": "--peaks or --no-peaks", "id": "--id",
    "elapsed": "--no-elapsed", "progress": "--no-progress", "speedIndicator": "--no-speed", "caption": "--caption",
    "follow": "--follow", "events": "--events", "peakHold": "--peak-hold", "closeAtEnd": "--close-after",
    "keepGoing": "--keep-going",
  ]

  /// Options that take a value (the word after them is theirs, not a command).
  static let valued: Set<String> = [
    "-s", "--seconds", "-o", "--output", "--name", "--start", "--stop", "--count", "--purpose", "--wait", "--speed",
    "--fps", "--min-playing", "--caption", "--id", "--peak-hold", "--sweeps", "--trace", "--scale",
  ]

  /// Where the command is among the arguments: the first that isn't an option or an option's value (-h, --help and
  /// --version count as commands).
  static func commandIndex(_ args: [String]) -> Int? {
    var i = 0
    while i < args.count {
      let arg = args[i]
      if commands.contains(arg) || ["-h", "--help", "--version"].contains(arg) { return i }
      if valued.contains(arg) {
        i += 2
        continue
      }
      if !arg.hasPrefix("-") { return i }  // a word that's no command: told so as an unknown one
      i += 1
    }
    return nil
  }

  /// `peaks --follow`: the lines as they come, from the open app or the command line's own session, until the seconds
  /// are over or Control-C.
  static func followPeaks(_ request: ControlRequest) -> Int32 {
    let interrupted = Flag()
    let connection = ConnectionBox()
    let ownSession = SessionBox()
    let signals = [SIGINT, SIGTERM, SIGHUP].map { number -> DispatchSourceSignal in
      signal(number, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler {
        interrupted.set()
        connection.get()?.end()
        if ownSession.get() == nil { exit(0) }  // the app's: done
      }
      source.resume()
      return source
    }
    defer { withExtendedLifetime(signals) {} }
    let say: @Sendable (ControlReply) -> Void = { line in
      if json {
        print(line.line())
      } else if let text = line.ok && line.event == nil
        ? "Following the peaks (Control-C to stop)…" : followText(line)
      {
        print(text)  // the reply first: it follows now
      }
      fflush(stdout)
    }
    do {
      if let (first, link) = try ControlClient.openSession(request, timeout: 30, event: say) {
        say(first)
        guard first.ok else { return 1 }
        connection.set(link)
        link.waitUntilEnded()
        return 0
      }
    } catch {
      say(.failure("tinySA Screen's answer couldn't be read: \(error.localizedDescription)", code: .unanswered))
      return 1
    }
    let session = Session()
    let automation = Automation(session: session, isApp: false, version: version, build: build)
    automation.peakSettings = { Preferences.programPeaks }
    ownSession.set(session)
    session.start()
    let last = automation.handle(request, cancelled: { interrupted.isSet }) { line in
      say(line)
      return true
    }
    session.stop()
    say(last)
    return last.ok ? 0 : 1
  }

  /// `trace`: each sweep's levels as a line (text, JSON or CSV), from the open app or the command line's own session,
  /// until the sweeps or seconds are over or Control-C. Not 0 when the stream couldn't start or stopped on a problem.
  static func traceSweeps(_ request: ControlRequest, csv: Bool) -> Int32 {
    let interrupted = Flag()
    let connection = ConnectionBox()
    let ownSession = SessionBox()
    let signals = [SIGINT, SIGTERM, SIGHUP].map { number -> DispatchSourceSignal in
      signal(number, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler {
        interrupted.set()
        connection.get()?.end()
        if ownSession.get() == nil { exit(0) }  // the app's: done
      }
      source.resume()
      return source
    }
    defer { withExtendedLifetime(signals) {} }
    let clock = DateFormatter()
    clock.dateFormat = "HH:mm:ss.SSS"
    let ended = ClosedBox()
    let say: @Sendable (ControlReply) -> Void = { line in
      if line.event == "sweeps.ended" { ended.set(line) }
      if json {
        print(line.line())
      } else if line.event == "sweep", let levels = line.levels {
        if csv {
          print(([String(line.n ?? 0), String(line.t0 ?? 0), String(line.t1 ?? 0)] + levels.map { String($0) })
            .joined(separator: ","))
        } else {
          let top = levels.indices.max { levels[$0] < levels[$1] } ?? 0
          let hertz = line.sweep.map { s in
            s.start + Int64(Double(s.stop - s.start) * Double(top) / Double(max(levels.count - 1, 1)))
          }
          let at = line.t1.map { clock.string(from: Date(timeIntervalSince1970: $0)) } ?? ""
          var words = "\(line.n ?? 0)  \(at)  highest \(String(format: "%.1f", levels[top])) dBm"
          if let hertz { words += String(format: " at %.3f MHz", Double(hertz) / 1e6) }
          if let peaks = line.peaks, !peaks.isEmpty {
            words +=
              "   peaks: "
              + peaks.map { String(format: "%.3f MHz %.1f dBm", Double($0.frequency) / 1e6, $0.level) }
              .joined(separator: ", ")
          }
          if let missed = line.missed, missed > 0 { words += "   (\(missed) missed so far)" }
          print(words)
        }
      } else if line.event == "sweeps.ended" {
        let why = line.note.map { ": \($0)" } ?? ""
        FileHandle.standardError.write(
          Data("tinysa-screen: \(line.n ?? 0) sweeps, \(line.missed ?? 0) missed\(why)\n".utf8))
      } else if !line.ok {
        complain(line)
      }
      fflush(stdout)
    }
    do {
      if let (first, link) = try ControlClient.openSession(request, timeout: 30, event: say) {
        if !first.ok || json { say(first) }
        guard first.ok else { return exitStatus(first) }
        connection.set(link)
        link.waitUntilEnded()
        return ended.get()?.code == nil ? 0 : 1
      }
    } catch {
      say(.failure("tinySA Screen's answer couldn't be read: \(error.localizedDescription)", code: .unanswered))
      return 1
    }
    let session = Session()
    let automation = Automation(session: session, isApp: false, version: version, build: build)
    automation.peakSettings = { Preferences.programPeaks }
    ownSession.set(session)
    session.start()
    let last = automation.handle(request, cancelled: { interrupted.isSet }) { line in
      if json || !line.ok || line.event != nil { say(line) }
      return true
    }
    session.stop()
    say(last)
    return last.ok && last.code == nil ? 0 : 1
  }

  /// A followed peaks' line as words: nil for one that says nothing new.
  static func followText(_ line: ControlReply) -> String? {
    guard line.ok else { return "tinysa-screen: [\(line.code ?? "failed")] \(line.error ?? "failed")" }
    let clock = DateFormatter()
    clock.dateFormat = "HH:mm:ss"
    let when = line.t.map { clock.string(from: Date(timeIntervalSince1970: $0)) } ?? clock.string(from: Date())
    func peak(_ peak: PeakReading) -> String {
      String(format: "%d  %.3f MHz  %.1f dBm", peak.number ?? 0, Double(peak.frequency) / 1e6, peak.level)
    }
    switch line.event {
    case "peaks.changed":
      let peaks = line.peaks ?? []
      return peaks.isEmpty ? "\(when)  none held" : "\(when)  " + peaks.map(peak).joined(separator: "   ")
    case let name? where name.hasPrefix("peak."):
      let kind = String(name.dropFirst("peak.".count))
      return line.peaks.map { "\(when)  \(kind.padding(toLength: 8, withPad: " ", startingAt: 0))  " + $0.map(peak).joined() }
    default: return nil  // peaks.ended, and nothing new
    }
  }

  /// Opens the app's window if it's closed, without taking the focus (`open -g`, the app told not to come forward), and
  /// waits for it to answer: whether it was opened here.
  static func openWindow() -> Result<Bool, WindowFailure> {
    if (try? ControlClient.send(ControlRequest(command: "status"), timeout: 3, quiet: nil)) != nil { return .success(false) }
    let launcher = Process()
    let bundle = appBundle
    if bundle.bundleIdentifier != nil {
      launcher.executableURL = URL(fileURLWithPath: "/usr/bin/open")
      launcher.arguments = ["-g", "--env", "TINYSA_SCREEN_BACKGROUND=1", bundle.bundlePath]
    } else {
      // Built from source: the program itself is the app.
      launcher.executableURL = Bundle.main.executableURL
      launcher.arguments = []
      var environment = ProcessInfo.processInfo.environment
      environment["TINYSA_SCREEN_BACKGROUND"] = "1"
      launcher.environment = environment
      // Not on this command's input and output: a program reading its lines mustn't get the app's, nor wait for the
      // app to end before its output does.
      launcher.standardInput = FileHandle.nullDevice
      launcher.standardOutput = FileHandle.nullDevice
      launcher.standardError = FileHandle.nullDevice
    }
    do {
      try launcher.run()
    } catch {
      return .failure(WindowFailure(message: "tinySA Screen's window couldn't be opened: \(error.localizedDescription)"))
    }
    let deadline = Date().addingTimeInterval(20)
    while Date() < deadline {
      if (try? ControlClient.send(ControlRequest(command: "status"), timeout: 3, quiet: nil)) != nil { return .success(true) }
      Thread.sleep(forTimeInterval: 0.25)
    }
    return .failure(WindowFailure(message: "tinySA Screen's window didn't come up within 20 seconds"))
  }

  /// How long to wait for the open app's answer: the request's own time, and the analyzer's for each command.
  /// How long to wait for the app's answer before its first byte: an app from 1.6.0 on writes a space every 10 s while
  /// it works, each giving it a minute more, so this matters only with an older app, which writes none.
  static func answerTime(_ request: ControlRequest) -> TimeInterval {
    let commands = (request.lines ?? []).map(AnalyzerConsole.timeout(for:)).reduce(0, +)
    // A recording's GIF takes a while to make when it's long, its peaks' labels too the first time; a wait for the
    // analyzer (--wait) as long as asked.
    let making: TimeInterval = ["record", "record-stop", "screenshot", "capture"].contains(request.command) ? 600 : 120
    return (request.seconds ?? 0) + commands + making + (request.wait ?? 0)
  }

  /// The open app's answer, or the command line's own.
  static func carryOut(_ request: ControlRequest) -> ControlReply {
    do {
      if let reply = try ControlClient.send(request, timeout: answerTime(request)) {
        // The app quitting as it answered (a program's window closing, say): its failure isn't the analyzer's. Once
        // it's gone, asked here instead.
        let quitting =
          !reply.ok && reply.code != ControlReply.Code.usage.rawValue
          && (try? ControlClient.send(ControlRequest(command: "status"), timeout: 1, quiet: nil)) == nil
        if !quitting { return reply }
      }
    } catch {
      return .failure("tinySA Screen's answer couldn't be read: \(error.localizedDescription)", code: .unanswered)
    }
    let session = Session()
    // Commands and screenshots need no live screen here (no window): straight to the console, a capture when asked.
    session.live = !["send", "escape", "screenshot", "sweep"].contains(request.command)
    let automation = Automation(session: session, isApp: false, version: version, build: build)
    automation.peakSettings = { Preferences.programPeaks }
    if request.command == "close" {
      var reply = ControlReply(ok: true)
      reply.note = "tinySA Screen's window isn't open"
      return reply
    }
    if ["record-start", "record-stop", "clear-peaks"].contains(request.command) {
      return .failure(
        "\(request.command) needs tinySA Screen open (--show opens it), or a session (send --stdin): the recording "
          + "runs on after the command ends", code: .usage)
    }
    guard ["record", "screenshot", "sweep", "peaks", "send", "escape"].contains(request.command) else {
      return automation.handle(request)
    }
    // Control-C or kill: stop waiting, let go of the analyzer properly, then exit.
    let interrupted = Flag()
    let signals = [SIGINT, SIGTERM, SIGHUP].map { number -> DispatchSourceSignal in
      signal(number, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler { interrupted.set() }
      source.resume()
      return source
    }
    session.start()
    let reply = automation.handle(request) { interrupted.isSet }
    session.stop()
    withExtendedLifetime(signals) {}
    return reply
  }

  static func describe(_ reply: ControlReply, command: String) -> String {
    var lines: [String] = []
    switch command {
    case "status":
      lines.append(statusText(reply))
    case "peaks":
      let span = reply.sweep.map { ", \($0.label)" } ?? ""
      lines.append("Peaks over \(Int(reply.seconds ?? 0)) s" + (reply.source.map { " of \($0)" } ?? "") + span + ":")
      let resolution = Double(reply.resolution?.hertz ?? 0)
      let decibels = reply.resolution?.decibels ?? 1
      for (n, peak) in (reply.peaks ?? []).enumerated() {
        let frequency = String(
          format: "%.\(max(0, min(6, Int((-log10(max(resolution, 1) / 1e6)).rounded(.up)))))f MHz",
          Double(peak.frequency) / 1e6)
        let level = decibels < 0.25 ? String(format: "%.1f", peak.level) : String(format: "%.0f", peak.level)
        lines.append("\(n + 1)  \(frequency)  \(level) dBm")
      }
      if reply.peaks?.isEmpty == true, reply.resolution != nil {
        lines.append("None: the trace stayed within 6 dB of its noise.")
      }
      if let resolution = reply.resolution {
        lines.append(
          "(Read from the screen: \(Frequency.format(resolution.hertz)) and \(resolution.decibels) dB a pixel.)")
      }
    case "sweep":
      if let now = reply.sweep {
        let points = now.points.map { " (\($0) points)" } ?? ""
        lines.append(
          "The tinySA sweeps \(now.label)\(points)" + (reply.previousSweep.map { ", was \($0.label)" } ?? "") + ".")
      }
    case "screenshot":
      lines.append(
        "Saved \(reply.file ?? ""): \(reply.width ?? 0) × \(reply.height ?? 0)"
          + (reply.source.map { ", \($0)" } ?? ""))
    case "record-start":
      lines.append("Recording \(reply.id ?? "") to \(reply.file ?? ""): stop it with record-stop --id \(reply.id ?? "")")
    case "send":
      for sent in reply.replies ?? [] {
        lines.append("> \(sent.command)")
        if !sent.reply.isEmpty { lines.append(sent.reply) }
      }
    case "escape":
      lines.append(reply.note ?? "Back on the tinySA's main screen.")
    case "version":
      lines.append("tinySA Screen \(reply.version ?? version)" + (reply.build.map { " (build \($0))" } ?? ""))
      lines.append("Features: " + (reply.features ?? []).joined(separator: ", "))
    default:
      let size = ByteCountFormatter.string(fromByteCount: Int64(reply.bytes ?? 0), countStyle: .file)
      let seconds = String(format: "%.1f", reply.seconds ?? 0)
      let faster =
        (reply.speed ?? 1) > 1
        ? String(format: ", playing %.1f s at %g×", reply.playing ?? 0, ((reply.speed ?? 1) * 10).rounded() / 10) : ""
      lines.append(
        "Saved \(reply.file ?? ""): \(seconds) s" + (reply.source.map { " of \($0)" } ?? "")
          + ", \(reply.frames ?? 0) frames\(faster), \(reply.width ?? 0) × \(reply.height ?? 0), \(size)")
      if let peaks = reply.peaks {
        let hold = reply.holdSeconds.map { $0 > 0 ? ", each level held \(Int($0)) s" : ", held until cleared" } ?? ""
        lines.append(peaks.isEmpty ? "No peaks held." : "Peaks held\(hold):")
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm:ss"
        for peak in peaks {
          let when = { (t: Double?) in t.map { clock.string(from: Date(timeIntervalSince1970: $0)) } ?? "?" }
          lines.append(
            String(format: "%d  %.3f MHz  %.1f dBm", peak.number ?? 0, Double(peak.frequency) / 1e6, peak.level)
              + " at \(when(peak.at)), held \(when(peak.first))–\(when(peak.last))"
              + (peak.held == true ? " (still at the end)" : ""))
        }
      }
    }
    lines += (reply.notes ?? []).map { "Note: \($0)" }
    return lines.joined(separator: "\n")
  }

  static func statusText(_ reply: ControlReply) -> String {
    var lines: [String] = []
    if reply.app == true {
      if reply.picture == true {
        lines.append(
          "tinySA Screen \(reply.version ?? "") is open: \(reply.source ?? "a picture")"
            + (reply.usb == true ? ", live over USB." : "."))
      } else {
        lines.append("tinySA Screen \(reply.version ?? "") is open, without a picture: \(reply.note ?? "")")
      }
      if let kept = reply.keptSeconds, kept > 0 {
        lines.append(
          "The last \(Int(kept)) s are kept (\(Int(reply.availableSeconds ?? 0)) s so far), for Record and capture.")
      } else {
        lines.append("No seconds are kept (Settings › Recording › Keep in memory), so capture has none.")
      }
      if let recordings = reply.recordings, recordings > 0 { lines.append("Recording now: \(recordings).") }
      if let editing = reply.editing, editing > 0 {
        lines.append(
          editing == 1
            ? "A stopped recording is open in the editor, not saved yet."
            : "\(editing) stopped recordings are open in editors, not saved yet.")
      }
    } else {
      lines.append("tinySA Screen isn't open: record and screenshot use the analyzer from here.")
    }
    let devices = reply.devices ?? []
    lines.append(devices.isEmpty ? "No tinySA on USB." : "On USB: " + devices.joined(separator: ", ") + ".")
    if let feeder = reply.feeder { lines.append("Pictures fed by \(feeder).") }
    if let borrower = reply.borrower { lines.append("Lent to \(borrower).") }
    return lines.joined(separator: "\n")
  }

  static func absolute(_ path: String) -> String {
    let expanded = (path as NSString).expandingTildeInPath
    if expanded.hasPrefix("/") { return expanded }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(expanded).path
  }

  /// The app's version, from the bundle the program is in, also when it's run through a link (Homebrew links it).
  static var version: String {
    appBundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "(built from source)"
  }

  /// The app's build, the same way; nil built from source.
  static var build: String? { appBundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String }

  /// The folder of the Python module that came with the app (Contents/Resources/python); nil built from source.
  static var pythonFolder: String? {
    guard let folder = appBundle.resourceURL?.appendingPathComponent("python"),
      FileManager.default.fileExists(atPath: folder.appendingPathComponent("tinysa_screen.py").path)
    else { return nil }
    return folder.path
  }

  static var appBundle: Bundle {
    let program = Bundle.main.executableURL?.resolvingSymlinksInPath()
    let app = program?.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return app.flatMap(Bundle.init(url:)) ?? Bundle.main
  }

  static func fail(_ message: String) -> Int32 {
    if json {
      print(ControlReply.failure(message, code: .usage).line())
    } else {
      FileHandle.standardError.write(Data("tinysa-screen: [usage] \(message)\n".utf8))
    }
    return 2
  }
}

/// Why the window couldn't be opened.
struct WindowFailure: Error {
  var message: String
}

/// Lines of JSON out, one at a time from any thread (replies, and a session's events as they come).
final class Printer: @unchecked Sendable {
  private let lock = NSLock()
  func line(_ reply: ControlReply) {
    lock.lock()
    defer { lock.unlock() }
    print(reply.line())
    fflush(stdout)
  }
}

/// How the command line's own session ends (its recordings saved, its end commands sent), for a signal handler or the
/// input's end, whichever comes first: taken once.
final class EndBox: @unchecked Sendable {
  typealias Ending = () -> (files: [String], onEnd: [String])
  private let lock = NSLock()
  private var ending: Ending?
  func set(_ value: @escaping Ending) {
    lock.lock()
    ending = value
    lock.unlock()
  }
  func take() -> Ending? {
    lock.lock()
    defer {
      ending = nil
      lock.unlock()
    }
    return ending
  }
  func get() -> Ending? { take() }
}

/// A session's events numbered as they're printed, from more than one thread: the command line's own session's, and
/// a line it adds to the app's (after the app's last).
final class Numbering: @unchecked Sendable {
  private let lock = NSLock()
  private var last = 0
  func next(_ event: ControlReply) -> ControlReply {
    lock.lock()
    defer { lock.unlock() }
    var event = event
    last += 1
    event.seq = last
    return event
  }
  /// An event the app numbered.
  func saw(_ seq: Int?) {
    lock.lock()
    defer { lock.unlock() }
    if let seq { last = max(last, seq) }
  }
}

/// The session.closed line the app sent, once it has.
final class ClosedBox: @unchecked Sendable {
  private let lock = NSLock()
  private var line: ControlReply?
  private let came = DispatchSemaphore(value: 0)
  func set(_ value: ControlReply) {
    lock.lock()
    line = value
    lock.unlock()
    came.signal()
  }
  func get() -> ControlReply? {
    lock.lock()
    defer { lock.unlock() }
    return line
  }
  /// The line, waited for as long as `seconds`.
  func wait(_ seconds: TimeInterval) -> ControlReply? {
    if let line = get() { return line }
    _ = came.wait(timeout: .now() + seconds)
    return get()
  }
}

/// A session's connection to the app, for a signal handler to end it.
final class ConnectionBox: @unchecked Sendable {
  private let lock = NSLock()
  private var connection: ControlClient.SessionConnection?
  func set(_ value: ControlClient.SessionConnection) {
    lock.lock()
    connection = value
    lock.unlock()
  }
  func get() -> ControlClient.SessionConnection? {
    lock.lock()
    defer { lock.unlock() }
    return connection
  }
}

/// The command line's own session, for a signal handler to let go of the analyzer.
final class SessionBox: @unchecked Sendable {
  private let lock = NSLock()
  private var session: Session?
  func set(_ value: Session) {
    lock.lock()
    session = value
    lock.unlock()
  }
  func get() -> Session? {
    lock.lock()
    defer { lock.unlock() }
    return session
  }
}

/// A flag set from a signal handler and read from another thread.
final class Flag: @unchecked Sendable {
  private let lock = NSLock()
  private var value = false
  var isSet: Bool {
    lock.lock()
    defer { lock.unlock() }
    return value
  }
  func set() {
    lock.lock()
    value = true
    lock.unlock()
  }
}

/// The standard input, a line at a time, read whole: which lines are already there (sent together) is known, so a
/// session can send them on as one job.
final class InputLines {
  private var bytes: [UInt8] = []
  private var ended = false

  /// The next line, waited for; nil at the input's end (a last line without its newline counts).
  func next() -> String? {
    while true {
      if let line = take() { return line }
      if ended {
        guard !bytes.isEmpty else { return nil }
        defer { bytes.removeAll() }
        return String(decoding: bytes, as: UTF8.self)
      }
      fill(waiting: true)
    }
  }

  /// The next line if it's here already (read, or waiting in the pipe), without taking it or waiting.
  func peek() -> String? {
    if let newline = bytes.firstIndex(of: UInt8(ascii: "\n")) { return String(decoding: bytes[..<newline], as: UTF8.self) }
    guard !ended else { return nil }
    fill(waiting: false)
    guard let newline = bytes.firstIndex(of: UInt8(ascii: "\n")) else { return nil }
    return String(decoding: bytes[..<newline], as: UTF8.self)
  }

  private func take() -> String? {
    guard let newline = bytes.firstIndex(of: UInt8(ascii: "\n")) else { return nil }
    let line = String(decoding: bytes[..<newline], as: UTF8.self)
    bytes.removeFirst(newline + 1)
    return line.hasSuffix("\r") ? String(line.dropLast()) : line
  }

  /// What's in the pipe: waited for, or only what's there now.
  private func fill(waiting: Bool) {
    var poller = pollfd(fd: 0, events: Int16(POLLIN), revents: 0)
    guard waiting || poll(&poller, 1, 0) > 0 else { return }
    var buffer = [UInt8](repeating: 0, count: 1 << 16)
    while true {
      let n = read(0, &buffer, buffer.count)
      if n < 0, errno == EINTR { continue }
      if n <= 0 {
        ended = true
        return
      }
      bytes += buffer[0..<n]
      return
    }
  }
}
