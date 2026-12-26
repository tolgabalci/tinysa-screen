import AppKit
import Foundation
import TinySAKit

/// The command line: `tinysa-screen record --seconds 30 --output spectrum.gif`, and capture, screenshot, status. With
/// the app open, the app does it (it has the analyzer, and the seconds it keeps); without, the command line does it
/// alone, sharing the analyzer as the app would (borrowing and feeding included), without a window.
enum CommandLineTool {
  static let commands = [
    "record", "record-start", "record-stop", "clear-peaks", "capture", "screenshot", "sweep", "peaks", "trace", "send",
    "escape", "close", "status", "version", "session", "purpose", "on-end", "picture", "hold", "mark", "wait",
    "console", "completions", "mcp", "help",
  ]

  /// Commands that belong to a session (`session -- COMMAND`'s, named by TINYSA_SCREEN_SESSION): only in one.
  static let inSessionOnly = ["purpose", "on-end", "picture", "hold", "mark"]
  /// The file goes to the standard output (`-o -`), the reply to the standard error.
  nonisolated(unsafe) static var toStandardOutput = false
  /// Commands that join the session they're run in (its hold lets them in, its purpose names them); the streams
  /// (peaks --follow, trace) keep to their own connection. A recording on the span as it is joins it its own way
  /// (`recordUntilStopped`), one with a span of its own as its request.
  static let joinSession = [
    "send", "record", "record-start", "record-stop", "clear-peaks", "capture", "screenshot", "sweep", "escape", "peaks",
    "status",
  ] + inSessionOnly

  /// The session this command was run in (`session -- COMMAND` sets it for its command and everything it runs).
  static var sessionFromEnvironment: String? {
    ProcessInfo.processInfo.environment["TINYSA_SCREEN_SESSION"].flatMap { $0.isEmpty ? nil : $0 }
  }

  /// Whether the arguments ask for the command line rather than the app: anything but the arguments macOS (or Xcode)
  /// gives an app it opens, "-psn_…", and "-NS…" or "-Apple…" with a value.
  static func isAsked(_ arguments: [String]) -> Bool { Programs.asksCommandLine(arguments) }

  /// Runs the command line: the exit status.
  static func run(_ arguments: [String]) -> Int32 {
    #if DEBUG
      // A check's own folder for the integration files (a stand-in feeder's, the socket), as the debug app takes it.
      if let home = ProcessInfo.processInfo.environment["TINYSA_SCREEN_HOME"] {
        Integration.useHome(URL(fileURLWithPath: home))
      }
    #endif
    Preferences.register()  // Settings' defaults, for the peaks programs ask for
    Preferences.useFifteenPeaks()  // as the app does as it first starts, for a command run before it has
    LabelCache.enabled = true  // labels read before, by the app or an earlier command, known at once
    var args = Array(arguments.dropFirst())
    json = args.contains("--json")
    // The command may come after options ("--json status"): the first word that isn't an option or an option's value
    // (`--name status record` records, for a program called status).
    var command: String
    if let at = commandIndex(args) {
      command = args.remove(at: at)
    } else {
      return fail("Give a command: \(commands.filter { $0 != "help" }.joined(separator: ", ")). See tinysa-screen --help.")
    }
    if ["help", "-h", "--help"].contains(command) {
      // help COMMAND (or json): its page; alone, the overview.
      if let topic = args.first, !topic.hasPrefix("-") {
        guard let page = Help.page(topic) else { return fail("No help for \"\(topic)\". tinysa-screen --help lists the commands.") }
        print(page)
      } else {
        print(Help.overview)
      }
      return 0
    }
    if command == "--version", !json {
      print("\(Edition.name) \(version)")
      return 0
    }
    if command == "--version" { command = "version" }
    #if DEBUG
      if command == "debug-host" { return DebugHost.run() }  // a check's control socket, no window (mcp-check.py)
    #endif
    guard commands.contains(command) else { return fail("Unknown command \"\(command)\". See tinysa-screen --help.") }
    // The Mac's text recognition made ready meanwhile, for what may read the screen's labels here.
    if ["peaks", "record", "record-start", "screenshot", "send", "trace"].contains(command) { TextRecognition.warmUp() }
    if command == "mcp" { return MCPServer.run(args) }  // an MCP server for AI agents: options of its own
    if command == "session" { return sessionWrapper(args) }  // a session for a script: options, then -- COMMAND
    if command == "completions" { return completions(args.first { !$0.hasPrefix("-") }) }

    var request = ControlRequest(command: command)
    var csv = false
    var untilStopped = false
    var stdin = false
    var show = false
    var words: [String] = []  // purpose's, mark's
    var dryRun = false
    var above: Double?
    var untilAbove: Double?
    var timeout: Double?
    var picture = false
    while !args.isEmpty {
      let arg = args.removeFirst()
      func value() -> String? { args.isEmpty ? nil : args.removeFirst() }
      switch arg {
      case "-s", "--seconds":
        guard let text = value(), let seconds = Double(text) else { return fail("--seconds needs a number") }
        request.seconds = seconds
      case "-o", "--output":
        guard let path = value() else { return fail("--output needs a file, or - for the standard output") }
        if path == "-" {
          toStandardOutput = true
        } else {
          request.output = absolute(path)
        }
      case "--dry-run": dryRun = true
      case "--above" where command == "peaks":
        guard let text = value(), let level = Double(text) else { return fail("--above needs a level in dBm, such as -70") }
        above = level
      case "--until-above" where command == "peaks":
        guard let text = value(), let level = Double(text) else {
          return fail("--until-above needs a level in dBm, such as -50")
        }
        untilAbove = level
      case "--timeout" where command == "peaks" || command == "wait":
        guard let text = value(), let seconds = Double(text), seconds > 0 else { return fail("--timeout needs seconds") }
        timeout = seconds
      case "--picture" where command == "wait": picture = true
      // A GIF's or a screenshot's size: where it doesn't go (peaks, send), the shared checks say so.
      // As the editor and Settings name them (--small and --sharp, their older names, too).
      case "--actual", "--small": request.scale = 1
      case "--large", "--sharp": request.scale = 2
      case "--scale":
        guard let text = value(), let scale = Int(text), [1, 2].contains(scale) else { return fail("--scale needs 1 or 2") }
        request.scale = scale
      case "--no-date": request.date = false
      case "--no-time": request.time = false
      case "--speed":
        guard let text = value(), let speed = Double(text), (1...20).contains(speed) else {
          return fail("--speed needs a number from 1 to 20")
        }
        request.speed = speed
      case "--fps":
        guard let text = value(), text == "full" || Int(text).map({ (1...10).contains($0) }) == true else {
          return fail("--fps needs a number from 1 to 10, or full for every frame, the default")
        }
        request.fps = Int(text)
      case "--min-playing":
        guard let text = value(), let seconds = Double(text), seconds >= 0 else { return fail("--min-playing needs seconds") }
        request.minPlaying = seconds
      case "--peaks": request.peaks = true
      case "--no-peaks": request.peaks = false
      case "--no-reset": request.reset = false
      case "--clean-start": request.cleanStart = true
      case "--quiet-for", "--quiet-wait":
        guard let text = value(), let seconds = Double(text), seconds >= 0, seconds.isFinite else {
          return fail("\(arg) needs seconds, or 0 not to wait")
        }
        if arg == "--quiet-for" { request.quietFor = seconds } else { request.quietWait = seconds }
      case "--quiet-below":
        guard let text = value(), let level = Double(text), level.isFinite else {
          return fail("--quiet-below needs a level in dBm, such as -70")
        }
        request.quietBelow = level
      case "--peak-hold":
        guard let text = value(), let seconds = Double(text), seconds >= 0 else {
          return fail("--peak-hold needs seconds, or 0 to hold until cleared")
        }
        request.peakHold = seconds
      case "--keep-going": request.keepGoing = true
      case "--until-stopped" where command == "record": untilStopped = true
      case "--follow": request.follow = true
      case "--events": request.events = true
      case "--caption":
        guard let text = value(), !text.trimmingCharacters(in: .whitespaces).isEmpty else {
          return fail("--caption needs words. To show the session's purpose, use --caption-purpose.")
        }
        request.caption = text
      case "--caption-purpose": request.caption = "purpose"
      case "--id":
        guard let id = value(), !id.isEmpty else { return fail("--id needs a name for the recording") }
        request.id = id
      case "--no-elapsed": request.elapsed = false
      case "--label-overflow": request.labelOverflow = true
      case "--no-label-overflow": request.labelOverflow = false
      case "--theme":
        guard let text = value(), ControlRequest.ThemeChoice(rawValue: text) != nil else {
          return fail("--theme needs \(ControlRequest.ThemeChoice.said)")
        }
        request.theme = text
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
        guard let text = value(), let count = Int(text), ControlRequest.Ranges.count.contains(count) else {
          return fail("--count needs a number from 1 to \(ControlRequest.Ranges.count.upperBound)")
        }
        request.count = count
      case "--min-height":
        let range = ControlRequest.Ranges.minHeight
        guard let text = value(), let decibels = Double(text), range.contains(decibels) else {
          return fail("--min-height needs decibels from \(ControlRequest.Ranges.said(range))")
        }
        request.minHeight = decibels
      case "--relative-height":
        let range = ControlRequest.Ranges.relativeHeight
        guard let text = value(), let percent = Double(text.hasSuffix("%") ? String(text.dropLast()) : text),
          range.contains(percent)
        else {
          return fail("--relative-height needs a percent from \(ControlRequest.Ranges.said(range)), 0 for none")
        }
        request.relativeHeight = percent
      case "--json": break  // seen above
      case "--csv" where command == "trace": csv = true
      case "--live" where command == "picture": request.live = true
      case "--quiet" where command == "picture": request.live = false
      case "--every" where command == "picture":
        guard let text = value(), let seconds = Double(text), seconds >= 0 else { return fail("--every needs seconds") }
        request.every = seconds
      case "--release" where command == "hold": request.hold = false
      case "--sweeps" where command == "trace" || command == "picture":
        guard let text = value(), let sweeps = Int(text), sweeps >= 1 else { return fail("--sweeps needs a number, 1 or more") }
        request.sweeps = sweeps
      case "--trace" where command == "trace":
        guard let text = value(), let trace = Int(text), (0...2).contains(trace) else {
          return fail("--trace needs 0, 1 or 2, where 2 is the live trace")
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
        print(Help.page(command) ?? Help.overview)
        return 0
      default:
        if command == "send" || command == "on-end", !arg.hasPrefix("--") {
          request.lines = (request.lines ?? []) + [arg]  // a command, as typed at the analyzer's console
        } else if command == "purpose" || command == "mark", !arg.hasPrefix("--") {
          words.append(arg)
        } else if request.seconds == nil, let seconds = Double(arg), ["record", "capture", "peaks"].contains(command) {
          request.seconds = seconds
        } else {
          return fail("Unknown option \"\(arg)\". See tinysa-screen --help.")
        }
      }
    }
    if command == "screenshot", request.scale == nil { request.scale = 1 }  // the screen's own size unless asked
    if command == "record", untilStopped, request.seconds != nil {
      return fail("--until-stopped records until Control-C, so it doesn't take --seconds")
    }
    if command == "record", request.seconds == nil, request.start != nil || request.stop != nil {
      return fail("A recording with a span of its own needs --seconds N")
    }
    if command == "record-stop", request.id == nil { return fail("Name the recording with --id ID") }
    // clear-peaks without an id clears all of a session's peaks, as the session's own request does: only in one.
    if command == "clear-peaks", request.id == nil, sessionFromEnvironment == nil {
      return fail(
        "Name the recording with --id ID. Without --id, clear-peaks clears all of a session's peaks, so it works only "
          + "in a session.")
    }
    if command == "wait" {
      guard picture else { return fail("wait needs --picture. Usage: wait --picture [--timeout S]") }
      return waitForPicture(timeout: timeout ?? 30)
    }
    // peaks: --start and --stop name the frequencies wanted (the span stays as it is).
    var range: ClosedRange<Int64>?
    if command == "peaks", request.start != nil || request.stop != nil {
      guard let low = request.start, let high = request.stop, low < high else {
        return fail("Give the frequencies with --start F --stop F, the start below the stop")
      }
      range = low...high
      // Followed peaks are looked through here (--until-above). Peaks over seconds go with their frequencies, and
      // are left out where they're held, so that a picture labels the ones the reply lists.
      if request.follow == true || untilAbove != nil {
        request.start = nil
        request.stop = nil
      }
    }
    if command == "peaks" {
      if above != nil, untilAbove != nil { return fail("--above or --until-above, not both") }
      if untilAbove != nil, request.follow == true { return fail("--until-above follows the peaks itself, so it doesn't take --follow") }
      // Followed peaks come as they change, every one: a level or a range would be left out without a word.
      if request.follow == true, above != nil {
        return fail(
          "--follow shows every peak as it changes, so it doesn't take --above. To wait for a peak at or above a "
            + "level, use --until-above L.")
      }
      if request.follow == true, range != nil {
        return fail(
          "--follow shows every peak as it changes, so it doesn't take --start and --stop. To wait for a peak between "
            + "two frequencies, use --until-above L --start F --stop F.")
      }
      if timeout != nil, untilAbove == nil { return fail("--timeout goes with --until-above") }
      if request.follow != true, untilAbove == nil { request.above = above }  // with the request, as the frequencies
    }
    // Where it's saved: --output, or the Save-to folder with a name of the moment; -o -, the standard output.
    let kind = command == "screenshot" ? "png" : "gif"
    if toStandardOutput {
      guard ["record", "capture", "screenshot"].contains(command) else {
        return fail("-o - goes with record, capture and screenshot, not record-start, whose file is written at record-stop")
      }
      request.output = FileManager.default.temporaryDirectory
        .appendingPathComponent("tinysa-screen-\(UUID().uuidString).\(kind)").path
    } else if request.output == nil, ["record", "record-start", "capture", "screenshot"].contains(command) {
      request.output = SaveFolder.newFile(in: Preferences.saveFolder.place().url, for: Date(), extension: kind).path
    }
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
      "clear-peaks", "console"].contains(command), !inSessionOnly.contains(command),
      request.output == nil
    {
      return fail("Give a file to save to with --output FILE")
    }
    if request.hold == true, !(command == "send" && stdin), command != "console" {
      return fail("--hold works only in a session, with send --stdin or console")
    }
    // A session's own commands: in the session they were run in, its hold, purpose, end commands and pictures.
    if inSessionOnly.contains(command) {
      guard sessionFromEnvironment != nil else {
        return fail("\(command) works only in a session. Run the script with tinysa-screen session [options] -- SCRIPT.")
      }
      switch command {
      case "purpose":
        guard !words.isEmpty else { return fail("purpose needs words, such as tinysa-screen purpose 'step 2 of 9'") }
        request.purpose = words.joined(separator: " ")
      case "mark":
        guard !words.isEmpty else { return fail("mark needs words, such as tinysa-screen mark 'transmitter on'") }
        request.text = words.joined(separator: " ")
      case "on-end":
        if request.lines == nil { request.lines = [] }  // none: no end commands
        if let stray = request.lines?.first(where: Self.isArgumentAlone) {
          return fail(
            "\"\(stray)\" isn't a command. Quote each command with its arguments, as in on-end 'marker 1 off' 'menu'.")
        }
      case "hold":
        if request.hold == nil { request.hold = true }
      default: break
      }
    }
    // (peaks --until-above follows the peaks on its own connection, as --follow does.)
    if request.session == nil, joinSession.contains(command), request.follow != true, untilAbove == nil {
      request.session = sessionFromEnvironment
    }
    // The checks every way in makes (the socket's too), named as the options are here; a session's options are its own.
    if !stdin, let (field, message) = request.problem() {
      let flag = flags[field] ?? field
      // "goes with follow": the field it goes with named as its option too.
      if message.hasPrefix("goes with "), let other = flags[String(message.dropFirst("goes with ".count))] {
        return fail("\(flag) goes with \(other)")
      }
      return fail(message.hasPrefix("doesn't") ? "\(flag) \(message)" : "\(flag): \(message)")
    }
    if command == "send" {
      if stdin, request.lines != nil { return fail("send --stdin takes its commands from the input, not as arguments") }
      if !stdin, request.lines == nil { return fail("Give the commands with send COMMAND..., or use send --stdin") }
      // A word that can't be a command alone ("1", "on"): its command's arguments, given unquoted.
      if let stray = (request.lines ?? []).first(where: Self.isArgumentAlone) {
        return fail(
          "\"\(stray)\" isn't a command. Quote each command with its arguments, as in send 'marker 1 on' 'sweep'.")
      }
    }
    if command == "peaks", request.follow != true, let seconds = request.seconds, !(1...600).contains(seconds) {
      return fail("--seconds: 1 to 600, or any length with --follow")
    }
    if (request.start == nil) != (request.stop == nil) { return fail("A span needs both --start and --stop") }
    if (request.start != nil || request.restore != nil), !["record", "sweep", "peaks"].contains(command) {
      return fail("--start and --stop go with record, sweep and peaks, and --keep-span with record")
    }
    // A dry run: the request as it would go, checked, nothing sent.
    if dryRun {
      if stdin || command == "console" { return fail("--dry-run shows one request, so it doesn't work with a session") }
      var shown = request
      if shown.name == nil { shown.name = parentProgram() ?? "the command line" }
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
      let line = String(decoding: (try? encoder.encode(shown)) ?? Data(), as: UTF8.self)
      // The theme its GIF or picture would have now, as the reply says it once it's made.
      let theme = shown.makesPicture ? shown.theme(window: Preferences.programTheme()).rawValue : nil
      if json {
        print("{\"dryRun\":true,\"ok\":true,\"request\":\(line)" + (theme.map { ",\"theme\":\"\($0)\"" } ?? "") + "}")
      } else {
        print("Would send: \(line)" + (theme.map { "\nTheme: \($0)" } ?? ""))
      }
      return 0
    }
    if !show { waitForAnOpeningApp() }  // `openWindow` waits for it too
    // The window opened first when asked (without the focus), so the request goes through it.
    var opened = false
    if show {
      switch openWindow() {
      case .success(let didOpen): opened = didOpen
      case .failure(let failure):
        // A session's output is JSON lines (a program reads them), --json or not.
        let reply = ControlReply.failure(failure.message, code: .unanswered)
        json || stdin ? print(reply.line()) : complain(reply)
        return exitStatus(reply)
      }
    }
    if command == "send", stdin { return stdinSession(request, opened: opened) }
    if request.name == nil { request.name = parentProgram() ?? "the command line" }

    if command == "console" { return console(request, opened: opened) }
    if command == "peaks", let level = untilAbove {
      return peaksUntilAbove(request, level: level, range: range, timeout: timeout ?? 60)
    }
    if command == "peaks", request.follow == true { return followPeaks(request) }
    // A recording on the span as it is: begun and stopped in a session of its own, so it can be stopped and saved
    // early (Control-C), or run until stopped.
    if command == "record", request.start == nil, request.stop == nil {
      return recordUntilStopped(request, opened: opened)
    }
    if command == "trace" { return traceSweeps(request, csv: csv) }
    var reply = carryOut(request)
    // An open app from before it took a level or frequencies for peaks: asked again without what it refused. The peaks
    // are looked through here all the same, but the app's picture labels those it wasn't told to leave out.
    var labelsMore = false
    if let plain = withoutRefusedFilter(request, refused: reply) {
      reply = carryOut(plain)
      labelsMore = reply.ok && reply.file != nil
    }
    if opened { reply.opened = true }
    var filtered: String?
    if command == "peaks", above != nil || range != nil {
      // The app leaves the others out already, of its reply and of its picture. Looked through here too, for an
      // older app's reply.
      reply.peaks = reply.peaks?.filter { peak in
        (above.map { peak.level >= $0 } ?? true) && (range?.contains(peak.frequency) ?? true)
      }
      let only = [above.map { "at or above \($0) dBm" }, range.map {
        String(format: "from %.3f to %.3f MHz", Double($0.lowerBound) / 1e6, Double($0.upperBound) / 1e6)
      }].compactMap { $0 }.joined(separator: ", ")
      reply.notes = (reply.notes ?? []) + ["Only the peaks \(only)."]
      if labelsMore {
        reply.notes = (reply.notes ?? [])
          + ["The picture labels other peaks too, because the open \(Edition.name) is an older copy. Quit and reopen it."]
      }
      filtered = only
    }
    if toStandardOutput { return deliverFile(reply, command: command) }
    if command == "version" {
      reply.cli = VersionInfo(version: version, build: build)
      reply.python = pythonFolder
    }
    if json {
      print(reply.line())
    } else if reply.ok {
      print(describe(reply, command: request.command, only: filtered))
    } else {
      if request.command == "send", let replies = reply.replies, !replies.isEmpty {
        print(describe(reply, command: "send"))  // the ones before the refusal
      }
      complain(reply)
    }
    return exitStatus(reply)
  }

  /// A `peaks` request for an open app that refuses its frequencies or its level: a copy from before it took them,
  /// still open after an update. The request to ask again with, without what was refused, or nil when the reply
  /// isn't such a refusal.
  static func withoutRefusedFilter(_ request: ControlRequest, refused reply: ControlReply) -> ControlRequest? {
    guard request.command == "peaks", !reply.ok, reply.code == ControlReply.Code.usage.rawValue,
      let field = reply.field, ["above", "start", "stop"].contains(field),
      reply.error?.contains("doesn't go with peaks") == true
    else { return nil }
    var plain = request
    plain.start = nil
    plain.stop = nil
    if field == "above" { plain.above = nil }
    return plain
  }

  /// The open app another copy than this command line (an update installed while it ran): said on the standard
  /// error, once a run, as soon as the command line has the app's answer (`appVersion`), whatever that answer was.
  static func warnIfOtherCopy(_ reply: ControlReply) {
    guard !appVersionKnown else { return }
    let ask = { (command: String) in try? ControlClient.send(ControlRequest(command: command), timeout: 3, quiet: nil) }
    guard let app = appVersion(from: reply, asking: ask) else { return }
    appVersionKnown = true
    guard let warning = VersionInfo.mismatch(app: app, cli: VersionInfo(version: version, build: build)) else { return }
    FileHandle.standardError.write(Data("tinysa-screen: \(warning)\n".utf8))
  }

  /// The open app's version (and build), from a reply that has them (a hello, status, version), else from asking it:
  /// `version` (answered without the analyzer), or `status` for an app before 1.6.0, which has no `version` request.
  /// Nil when no app answers.
  static func appVersion(from reply: ControlReply, asking ask: (String) -> ControlReply?) -> VersionInfo? {
    func said(_ answer: ControlReply?) -> VersionInfo? {
      guard let answer, answer.app == true, let version = answer.version else { return nil }
      return VersionInfo(version: version, build: answer.build)
    }
    return said(reply) ?? said(ask("version")) ?? said(ask("status"))
  }

  /// Whether this run has the open app's version already (and has said if it's another copy).
  nonisolated(unsafe) static var appVersionKnown = false

  /// `session [options] -- COMMAND ARGS...`: a session for a script and all it runs, through the app (its window opened
  /// if it's closed, without the focus: the script's calls reach the analyzer through it). The command runs with
  /// TINYSA_SCREEN_SESSION set, so its own tinysa-screen calls are the session's: its hold lets them in, its purpose
  /// names them, and `purpose`, `on-end`, `picture` and `hold` change it. SIGTERM and SIGHUP are passed on (Control-C
  /// reaches the command itself, in the same process group). When the command ends the session ends, its recordings
  /// saved and its end commands sent; the command's exit status (128 + a signal's number).
  static func sessionWrapper(_ arguments: [String]) -> Int32 {
    var args = arguments
    var child: [String] = []
    if let dashes = args.firstIndex(of: "--") {
      child = Array(args[(dashes + 1)...])
      args = Array(args[..<dashes])
    }
    var options = ControlRequest(command: "session")
    var closeAfter = false
    while !args.isEmpty {
      let arg = args.removeFirst()
      func value() -> String? { args.isEmpty ? nil : args.removeFirst() }
      switch arg {
      case "--name":
        guard let name = value() else { return fail("--name needs a name") }
        options.name = name
      case "--purpose":
        guard let text = value(), !text.trimmingCharacters(in: .whitespaces).isEmpty else {
          return fail("--purpose needs words")
        }
        options.purpose = text
      case "--hold": options.hold = true
      case "--wait":
        guard let text = value(), let seconds = Double(text), seconds >= 0 else { return fail("--wait needs seconds") }
        options.wait = seconds
      case "--show": break  // always: the script's calls go through the window
      case "--close-after": closeAfter = true
      case "--json": break
      case "-h", "--help":
        print(Help.page("session") ?? Help.overview)
        return 0
      default: return fail("Unknown option \"\(arg)\". See tinysa-screen help session.")
      }
    }
    guard !child.isEmpty else { return fail("Give the command to run: tinysa-screen session [options] -- COMMAND ARGS...") }
    var opened = false
    switch openWindow() {
    case .success(let didOpen): opened = didOpen
    case .failure(let failure):
      FileHandle.standardError.write(Data("tinysa-screen: [unanswered] \(failure.message)\n".utf8))
      return 1
    }
    var opening = options
    opening.name = options.name ?? URL(fileURLWithPath: child[0]).lastPathComponent
    opening.pid = getpid()
    opening.cwd = FileManager.default.currentDirectoryPath
    opening.closeAtEnd = closeAfter && opened
    let closed = ClosedBox()
    let said: @Sendable (ControlReply) -> Void = { line in
      if line.event == "session.closed" { closed.set(line) }
      if let note = wrapperNote(line) { FileHandle.standardError.write(Data("tinysa-screen: \(note)\n".utf8)) }
    }
    let wait = options.hold == true ? (options.wait ?? 7 * 24 * 3600) + 60 : 30
    let link: ControlClient.SessionConnection
    let hello: ControlReply
    let id: String
    do {
      guard let (first, connection) = try ControlClient.openSession(opening, timeout: wait, event: said) else {
        return fail("\(Edition.name) isn't open and couldn't be opened.")
      }
      warnIfOtherCopy(first)
      guard first.ok, let session = first.session else {
        complain(first)
        return exitStatus(first)
      }
      link = connection
      hello = first
      id = session
      setenv("TINYSA_SCREEN_SESSION", session, 1)
    } catch {
      return fail("Couldn't read \(Edition.name)'s answer. \(error.localizedDescription)")
    }
    // The command, its input and output this process's, in this process's group: Control-C at the terminal reaches it
    // (and it may read the terminal), the session ending with it. SIGTERM and SIGHUP sent to this process are passed
    // on. Its signals as by default (this process ignores them meanwhile).
    signal(SIGINT, SIG_IGN)
    signal(SIGQUIT, SIG_IGN)
    var pid: pid_t = 0
    let pidBox = PidBox()
    let passed = [SIGTERM, SIGHUP].map { number -> DispatchSourceSignal in
      signal(number, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler { if let child = pidBox.get() { kill(child, number) } }
      source.resume()
      return source
    }
    defer { withExtendedLifetime(passed) {} }
    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    defer { posix_spawnattr_destroy(&attributes) }
    var defaults = sigset_t()
    sigemptyset(&defaults)
    for number in [SIGINT, SIGQUIT, SIGTERM, SIGHUP] { sigaddset(&defaults, number) }
    posix_spawnattr_setsigdefault(&attributes, &defaults)
    var none = sigset_t()
    sigemptyset(&none)
    posix_spawnattr_setsigmask(&attributes, &none)
    posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
    let arguments = child.map { strdup($0) } + [nil]
    defer { for argument in arguments { free(argument) } }
    let spawned = posix_spawnp(&pid, child[0], nil, &attributes, arguments, environ)
    guard spawned == 0 else {
      endSession(link, id: id, hello: hello)
      _ = waitForClosing(closed, link)
      link.end()
      return fail("Couldn't run \(child[0]). \(String(cString: strerror(spawned))).")
    }
    pidBox.set(pid)
    var waited: Int32 = 0
    while waitpid(pid, &waited, 0) < 0, errno == EINTR {}
    pidBox.set(nil)
    // Its exit status, or 128 and the signal that ended it.
    let low = waited & 0x7f
    let status = low == 0 ? (waited >> 8) & 0xff : 128 + low
    // The command ended: the session ends, its recordings saved, its end commands sent.
    endSession(link, id: id, hello: hello)
    let last = waitForClosing(closed, link)
    link.end()
    if last == nil {
      FileHandle.standardError.write(Data("tinysa-screen: \(Edition.name) closed during the session.\n".utf8))
    }
    return status
  }

  /// A session ended from here: `end` on its connection, or on one of its own for an older app.
  static func endSession(_ link: ControlClient.SessionConnection, id: String, hello: ControlReply) {
    if takesRequests(hello) {
      link.write("{\"command\":\"end\"}\n")
    } else {
      var end = ControlRequest(command: "end")
      end.session = id
      _ = askAlone(end)
    }
  }

  /// The session's last line, once it came (nil: the app went away first).
  static func waitForClosing(_ closed: ClosedBox, _ link: ControlClient.SessionConnection) -> ControlReply? {
    while closed.get() == nil, !link.hasEnded { Thread.sleep(forTimeInterval: 0.05) }
    return closed.get()
  }

  /// What a session's event says to the person running the script, on the standard error (nil: nothing to say).
  static func wrapperNote(_ line: ControlReply) -> String? {
    switch line.event {
    case "hold.wanted": return "the person using \(Edition.name) wants the tinySA back"
    case "hold.ended": return "the person using \(Edition.name) ended the hold, so the script's changes now wait"
    case "analyzer.gone": return "the tinySA is unavailable" + (line.reason.map { " (\($0))" } ?? "")
    case "analyzer.back": return "the tinySA is available again"
    case "session.closed" where line.reason != "ended":
      return "the session ended (\(line.reason ?? "?"))" + (line.note.map { ". \($0)" } ?? "")
    default: return nil
    }
  }

  /// `record` on the span as it is: record-start in a session of its own, then record-stop once its seconds are over,
  /// or at the first Control-C (or SIGTERM, or the input's end when it's a pipe or a terminal): the GIF saved either
  /// way, the reply saying where it stopped. A second Control-C quits at once. Without seconds, until stopped.
  static func recordUntilStopped(_ request: ControlRequest, opened: Bool) -> Int32 {
    let signals = RecordingSignals()  // Control-C: stopped and saved (the stop read here, by this loop)
    defer { withExtendedLifetime(signals) {} }
    let stop = signals.stopper
    let name = request.name ?? parentProgram() ?? "the command line"
    var opening = ControlRequest(command: "session", name: name)
    opening.pid = getpid()
    // The session: the one this was run in (session -- COMMAND), the open app's, or the command line's own.
    var sessionID: String?
    var link: ControlClient.SessionConnection?
    var own: (session: Session, automation: Automation)?
    var joined = false  // the session it was run in: it goes on after
    do {
      if let running = sessionFromEnvironment,
        let status = try? ControlClient.send(ControlRequest(command: "status"), timeout: 3, quiet: nil)
      {
        warnIfOtherCopy(status)
        sessionID = running
        joined = true
      } else if let (first, connection) = try ControlClient.openSession(opening, timeout: 30, event: { _ in }) {
        warnIfOtherCopy(first)  // first: an older app refuses the session, and the warning says why
        guard first.ok else {
          json ? print(first.line()) : complain(first)
          return exitStatus(first)
        }
        sessionID = first.session
        link = connection
      } else {
        let session = Session()
        let automation = Automation(session: session, isApp: false, version: version, build: build)
        Preferences.configure(automation)
        session.start()
        own = (session, automation)
        sessionID = automation.openLocalSession(name: name, pid: getpid(), purpose: nil, hold: false)
      }
    } catch {
      let failure = ControlReply.failure("Couldn't read \(Edition.name)'s answer. \(error.localizedDescription)", code: .unanswered)
      json ? print(failure.line()) : complain(failure)
      return 1
    }
    signals.stopIsRead(here: own != nil)
    /// A request in the session. With `stoppable`, the first Control-C reaches it as it waits: a clean start's wait for
    /// a quiet spell ends there, and nothing is recorded.
    func ask(_ request: ControlRequest, stoppable: Bool = false) -> ControlReply {
      var request = request
      request.session = sessionID
      request.name = name
      if let own {
        return own.automation.handle(
          stoppable: request, cancelled: { signals.saveNow.isSet }, stopped: { stoppable && stop.stopped })
      }
      return (try? ControlClient.send(request, timeout: answerTime(request), stopper: stoppable ? stop : nil))
        ?? .failure("\(Edition.name) closed before answering.", code: .unanswered)
    }
    func end() {
      guard !joined else { return }
      if let own, let sessionID {
        own.automation.closeLocalSession(sessionID)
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
    start.id = joined ? "record-\(getpid())" : "record"  // in a session shared with others, one of its own
    signals.mayNotHaveBegun(start.cleanStart == true)
    let begun = ask(start, stoppable: start.cleanStart == true)
    signals.mayNotHaveBegun(false)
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
        stop.stop()
      }.start()
    }
    if request.seconds == nil, !json {
      FileHandle.standardError.write(Data("tinysa-screen: recording until Control-C\n".utf8))
    }
    while !stop.stopped, request.seconds.map({ Date().timeIntervalSince(began) < $0 }) ?? true {
      Thread.sleep(forTimeInterval: 0.05)
    }
    var stopping = ControlRequest(command: "record-stop")
    stopping.id = begun.id
    var reply = recorded(begun: begun, stopped: ask(stopping))
    let elapsed = (Date().timeIntervalSince(began) * 10).rounded() / 10
    if stop.stopped, reply.ok {
      reply.notes = (reply.notes ?? [])
        + ["Stopped at \(elapsed) s" + (request.seconds.map { " of the \(Int($0)) s asked for" } ?? "") + "."]
    }
    end()
    if opened { reply.opened = true }
    if toStandardOutput { return deliverFile(reply, command: "record") }
    if json {
      print(reply.line())
    } else if reply.ok {
      print(describe(reply, command: "record"))
    } else {
      complain(reply)
    }
    return exitStatus(reply)
  }

  /// A `record`'s reply, from its record-start's and its record-stop's: the stop says what was recorded, and the
  /// start what the tinySA was set up as first (`setUp`), the traces it cleared to start clean and what it noted of
  /// that, first. The recording's id is left out: the command line made it up to stop the recording by, and a
  /// `record` has none.
  static func recorded(begun: ControlReply, stopped: ControlReply) -> ControlReply {
    var reply = stopped
    if reply.setUp == nil { reply.setUp = begun.setUp }
    reply.id = nil
    guard reply.ok else { return reply }
    if reply.tracesCleared == nil { reply.tracesCleared = begun.tracesCleared }
    if reply.quiet == nil { reply.quiet = begun.quiet }
    if reply.quietWaited == nil { reply.quietWaited = begun.quietWaited }
    if let notes = begun.notes, !notes.isEmpty { reply.notes = notes + (reply.notes ?? []) }
    return reply
  }

  /// A console command's argument on its own (a number, on, off, auto): not a command.
  static func isArgumentAlone(_ line: String) -> Bool {
    let word = line.trimmingCharacters(in: .whitespaces).lowercased()
    return Double(word) != nil || ["on", "off", "auto", "all"].contains(word)
  }

  /// The program that ran this command, as the window names it: a script's own name when an interpreter or a shell
  /// ran it (survey.py, not python3), else the program's.
  static func parentProgram() -> String? { Programs.name(getppid()) }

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
    opening.cwd = FileManager.default.currentDirectoryPath  // a relative output in its requests is taken from here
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
    let signalsCame = SignalCount()
    let begunWhenStopped = Flag()
    let signals = [SIGINT, SIGTERM, SIGHUP].map { number -> DispatchSourceSignal in
      signal(number, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler {
        guard signalsCame.next() == 1 else {
          // A second signal: quit now. The recordings not saved yet are lost, and their files removed.
          let removed = GIFLeftovers.removeAll()
          FileHandle.standardError.write(
            Data("tinysa-screen: quit without waiting\(removed > 0 ? ", recordings not saved" : "")\n".utf8))
          if begunWhenStopped.isSet {
            out.line(closing("interrupted", note: "Stopped by a second signal, without waiting for the recordings to be saved."))
          }
          ownSession.get()?.stop()
          exit(128 + number)
        }
        interrupted.set()
        ending.set()
        // Before the session's first line (its set-up still being read, or its hold waited for), no session began
        // that could be closed: a reply saying so is its only line then, as when a session can't start.
        let begun = out.interrupt(
          saying: .failure("Stopped by a signal before the session began.", code: .cancelled))
        if begun { begunWhenStopped.set() }
        connection.get()?.end()  // the app ends the session (its recordings saved, its end commands sent)
        // Here: its recordings saved (those being stopped too) and its end commands sent, however long the GIFs take on
        // a busy Mac (up to 1.7, 20 s, then lost), then the analyzer let go of properly. A second signal quits at once.
        guard let close = localEnd.get() else {
          if begun { out.line(closing("interrupted", note: "Stopped by a signal.")) }
          ownSession.get()?.stop()
          exit(128 + number)
        }
        FileHandle.standardError.write(
          Data("tinysa-screen: saving the recordings, waiting for the screen's labels, and putting the analyzer back. Press Control-C again to quit now.\n".utf8))
        Thread {
          let (files, onEnd) = close()
          beside.wait()
          if begun { out.line(closing("interrupted", files: files, onEnd: onEnd, note: "Stopped by a signal.")) }
          ownSession.get()?.stop()
          exit(128 + number)
        }.start()
      }
      source.resume()
      return source
    }
    defer { withExtendedLifetime(signals) {} }

    // The app's session, or the command line's own.
    var sessionID: String?
    var own: (session: Session, automation: Automation)?
    var alone = false  // an older app: each request on a connection of its own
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
        if first.type == "hello" { line.cli = VersionInfo(version: version, build: build) }  // beside the app's
        warnIfOtherCopy(first)
        guard out.first(line) else {  // a signal came first: its handler says so, and ends the process
          waitIfInterrupted(interrupted)
          return 1
        }
        guard first.ok else { return exitStatus(first) }
        sessionID = first.session
        alone = !takesRequests(first)
        connection.set(link)
        // The session ended by the app (its program's own end on its input: 0; quitting: not 0), or the app gone:
        // said, and not 0.
        Thread {
          link.waitUntilEnded()
          guard !ending.isSet else { return }
          if let last = closed.get() { exit(last.reason == "ended" ? 0 : 1) }
          out.line(closing("app-gone", note: "\(Edition.name) closed during the session."))
          exit(1)
        }.start()
      } else {
        let session = Session()
        session.live = false  // no window to show a live picture: commands straight to the console
        #if DEBUG
          // Checks of the live screen with no window on the screen (scripts/standin-analyzer.py): this session takes
          // the live screen as the window's would. No app, no window, no Dock icon.
          if ProcessInfo.processInfo.environment["TINYSA_SCREEN_LIVE_CLI"] == "1" { session.live = true }
          if ProcessInfo.processInfo.environment["TINYSA_SCREEN_WINDOW_WORK"] == "1" { WindowWork.attach(to: session) }
          if let value = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TYPE_ON_KEYPAD"] {
            TypingCheck.attach(to: session, value: value)
          }
        #endif
        session.keepsAnalyzer = options.hold == true
        let automation = Automation(session: session, isApp: false, version: version, build: build)
        Preferences.configure(automation)
        session.start()
        own = (session, automation)
        // A session of its own here too: its purpose for a recording's caption, its end commands, its recordings.
        let localID = automation.openLocalSession(
          name: name, pid: getpid(), purpose: options.purpose, hold: options.hold == true)
        sessionID = localID
        localEnd.set { automation.closeLocalSession(localID) }  // the files and end commands
        ownSession.set(session)
        automation.learnSetUpBeforeASession()  // its program's set-ups then never read in the middle of its work
        var line = automation.hello(session: "local")
        line.cli = VersionInfo(version: version, build: build)
        guard out.first(line) else {  // a signal came while the set-up was read: its handler says so
          waitIfInterrupted(interrupted)
          return 1
        }
        // Its events (peaks it follows), and the analyzer going off USB and coming back, numbered as the app's are.
        let watchID = sessionID
        let watcher = Thread {
          var watch = PictureWatch()
          while !interrupted.isSet, !ending.isSet {
            if let watchID { for event in automation.events(for: watchID) { out.line(numbering.next(event)) } }
            if let event = watch.event(session.status, newest: session.pictureCame, span: { automation.spanOnScreenNow(stop: { interrupted.isSet || ending.isSet }) }) {
              out.line(numbering.next(event))
            }
            Thread.sleep(forTimeInterval: 0.1)
          }
        }
        watcher.start()
      }
    } catch {
      out.first(.failure("Couldn't read \(Edition.name)'s answer. \(error.localizedDescription)", code: .unanswered))
      return 1
    }

    let input = InputLines()
    if let mine = own {
      // The command line's own session: its lines read and answered here, as the app reads a session's connection.
      let finished = SessionInput.run(
        next: { input.next() }, peek: { input.peek() },
        prepare: { request in
          if request.name == nil { request.name = name }
          request.session = sessionID
          if request.wait == nil { request.wait = options.wait }
          if let output = request.output { request.output = absolute(output) }
        },
        carry: { request in mine.automation.handle(request, cancelled: { interrupted.isSet }) },
        out: { out.line($0) }, beside: beside,
        start: { request in mine.automation.start(request, cancelled: { interrupted.isSet }) })
      waitIfInterrupted(interrupted)
      // The input's end, or end: the session ends, its recordings saved and its end commands sent, and session.closed
      // says so.
      ending.set()
      let (files, onEnd) = localEnd.take()?() ?? ([], [])  // once: not again from a signal meanwhile
      out.line(closing("ended", ref: finished.ref, files: files, onEnd: onEnd))
      interrupted.set()
      mine.session.stop()
      return 0
    }
    guard let link = connection.get() else { return 1 }
    if alone {
      // An older app (an update installed while it ran): the lines read here, each request on a connection of its own.
      let finished = SessionInput.run(
        next: { input.next() }, peek: { input.peek() },
        prepare: { request in
          if request.name == nil { request.name = name }
          request.session = sessionID
          if request.wait == nil { request.wait = options.wait }
          if let output = request.output { request.output = absolute(output) }
        },
        carry: { askAlone($0) }, out: { out.line($0) }, beside: beside)
      waitIfInterrupted(interrupted)
      ending.set()
      var end = ControlRequest(command: "end")
      end.session = sessionID
      end.ref = finished.ref
      end.name = name
      let reply = askAlone(end)
      while closed.get() == nil, !link.hasEnded, reply.ok { Thread.sleep(forTimeInterval: 0.05) }
      link.end()
      if let last = closed.get() { return last.reason == "ended" ? 0 : 1 }
      out.line(
        reply.ok
          ? closing("ended", ref: finished.ref, files: reply.files, onEnd: reply.onEnd)
          : closing("app-gone", ref: finished.ref, note: reply.error ?? "\(Edition.name) closed during the session."))
      return reply.ok ? 0 : 1
    }
    // The program's lines go to the app as they come, those already waiting together in one write: the session's
    // connection takes them, numbered, put together and answered there, as for a program on the control socket.
    while let text = input.next() {
      var chunk = text + "\n"
      while input.peek() != nil, let more = input.next() { chunk += more + "\n" }
      guard link.write(chunk) else { break }  // the app gone: said by its thread
    }
    waitIfInterrupted(interrupted)
    // The input's end: the session ends as end asks, and the app's session.closed says how. 0 once it has; the app
    // gone before it, not 0.
    ending.set()
    link.write("{\"command\":\"end\"}\n")
    while closed.get() == nil, !link.hasEnded { Thread.sleep(forTimeInterval: 0.05) }
    guard let last = closed.get() else {
      waitIfInterrupted(interrupted)
      out.line(closing("app-gone", note: "\(Edition.name) closed during the session."))
      return 1
    }
    link.end()
    return last.reason == "ended" ? 0 : 1
  }

  /// Whether the open app takes a session's requests on the session's own connection (1.6.0 on): an older copy, an
  /// update installed while it ran, takes each on a connection of its own.
  static func takesRequests(_ hello: ControlReply) -> Bool { hello.features?.contains("session-requests") == true }

  /// A session's request on a connection of its own (an older app's way): its reply.
  static func askAlone(_ request: ControlRequest) -> ControlReply {
    do {
      return try ControlClient.send(request, timeout: answerTime(request))
        ?? .failure("\(Edition.name) closed during the session.", code: .unanswered)
    } catch {
      return .failure("Couldn't read \(Edition.name)'s answer. \(error.localizedDescription)", code: .unanswered)
    }
  }

  /// Interrupted (a signal): its handler says how the session ended, and ends the process; nothing more from here.
  static func waitIfInterrupted(_ interrupted: Flag) {
    guard interrupted.isSet else { return }
    while true { Thread.sleep(forTimeInterval: 1) }
  }

  /// The option that sets each field of a request, for the shared checks' messages.
  static let flags: [String: String] = [
    "seconds": "--seconds", "output": "--output", "scale": "--scale (--actual, --large)", "date": "--no-date",
    "time": "--no-time", "name": "--name", "start": "--start", "stop": "--stop", "restore": "--keep-span",
    "count": "--count", "lines": "the commands", "hold": "--hold", "purpose": "--purpose", "wait": "--wait",
    "speed": "--speed", "fps": "--fps", "minPlaying": "--min-playing", "peaks": "--peaks or --no-peaks", "reset": "--no-reset", "id": "--id",
    "elapsed": "--no-elapsed", "progress": "--no-progress", "speedIndicator": "--no-speed-label",
    "caption": "--caption", "follow": "--follow", "events": "--events", "peakHold": "--peak-hold",
    "closeAtEnd": "--close-after", "keepGoing": "--keep-going", "cleanStart": "--clean-start",
    "quietFor": "--quiet-for", "quietBelow": "--quiet-below", "quietWait": "--quiet-wait",
    "minHeight": "--min-height", "relativeHeight": "--relative-height",
    "labelOverflow": "--label-overflow or --no-label-overflow", "theme": "--theme",
  ]

  /// Options that take a value (the word after them is theirs, not a command): every one the help shows with a value.
  static let valued: Set<String> = [
    "-s", "--seconds", "-o", "--output", "--name", "--start", "--stop", "--count", "--purpose", "--wait", "--speed",
    "--fps", "--min-playing", "--caption", "--id", "--peak-hold", "--sweeps", "--trace", "--scale", "--above",
    "--until-above", "--timeout", "--every", "--save-to", "--quiet-for", "--quiet-below", "--quiet-wait",
    "--min-height", "--relative-height", "--theme",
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
    let failed = ClosedBox()  // its first failure: the first line's, or one after it
    let say: @Sendable (ControlReply) -> Void = { line in
      if !line.ok, failed.get() == nil { failed.set(line) }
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
        warnIfOtherCopy(first)
        say(first)
        guard first.ok else { return followStatus(failure: first) }
        connection.set(link)
        link.waitUntilEnded()
        return followStatus(failure: failed.get())
      }
    } catch {
      say(.failure("Couldn't read \(Edition.name)'s answer. \(error.localizedDescription)", code: .unanswered))
      return 1
    }
    let session = Session()
    let automation = Automation(session: session, isApp: false, version: version, build: build)
    Preferences.configure(automation)
    ownSession.set(session)
    session.start()
    let last = automation.handle(request, cancelled: { interrupted.isSet }) { line in
      say(line)
      return true
    }
    session.stop()
    say(last)
    return followStatus(failure: failed.get())
  }

  /// `peaks --follow`'s exit status: by its failure's code, the first line's or a later one's, as any failed request's
  /// (`exitStatus`). 0 when none failed: stopped by Control-C, or its seconds over.
  static func followStatus(failure: ControlReply?) -> Int32 {
    failure.map(exitStatus) ?? 0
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
    let failed = ClosedBox()  // failed before its first sweep: a failure in place of sweeps.ended
    let say: @Sendable (ControlReply) -> Void = { line in
      if line.event == "sweeps.ended" { ended.set(line) }
      if !line.ok { failed.set(line) }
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
          let unit = line.unit ?? LevelUnit.dBm.name
          var words = "\(line.n ?? 0)  \(at)  highest \(String(format: "%.1f", PeakHold.unsignedZero(levels[top], decimals: 1))) \(unit)"
          if let hertz { words += String(format: " at %.3f MHz", Double(hertz) / 1e6) }
          if let peaks = line.peaks, !peaks.isEmpty {
            words +=
              "   peaks: "
              + peaks.map { String(format: "%.3f MHz %.1f ", Double($0.frequency) / 1e6, $0.level) + unit }
              .joined(separator: ", ")
          }
          if line.source == "screen" { words += "   (from the screen)" }
          if let missed = line.missed, missed > 0 { words += "   (\(missed) missed so far)" }
          print(words)
        }
      } else if line.event == "sweeps.ended" {
        let why = line.note.map { ". \($0)" } ?? ""
        FileHandle.standardError.write(
          Data("tinysa-screen: \(line.n ?? 0) sweeps, \(line.missed ?? 0) missed\(why)\n".utf8))
      } else if !line.ok {
        complain(line)
      }
      fflush(stdout)
    }
    do {
      if let (first, link) = try ControlClient.openSession(request, timeout: 30, event: say) {
        warnIfOtherCopy(first)
        if !first.ok || json { say(first) }
        guard first.ok else { return exitStatus(first) }
        connection.set(link)
        link.waitUntilEnded()
        return traceStatus(failure: failed.get(), ended: ended.get())
      }
    } catch {
      say(.failure("Couldn't read \(Edition.name)'s answer. \(error.localizedDescription)", code: .unanswered))
      return 1
    }
    let session = Session()
    let automation = Automation(session: session, isApp: false, version: version, build: build)
    Preferences.configure(automation)
    ownSession.set(session)
    session.start()
    let last = automation.handle(request, cancelled: { interrupted.isSet }) { line in
      if json || !line.ok || line.event != nil { say(line) }
      return true
    }
    session.stop()
    say(last)
    return traceStatus(failure: last.ok ? nil : last, ended: last.ok ? last : nil)
  }

  /// A trace's exit status. One that failed before its first sweep ends with a failure in place of sweeps.ended, and
  /// exits by that failure's code, as any failed request does (`exitStatus`). One that stopped on a problem after some
  /// sweeps (sweeps.ended with a code) exits 1. Else 0.
  static func traceStatus(failure: ControlReply?, ended: ControlReply?) -> Int32 {
    if let failure { return exitStatus(failure) }
    return ended?.code == nil ? 0 : 1
  }

  /// A followed peaks' line as words: nil for one that says nothing new.
  static func followText(_ line: ControlReply) -> String? {
    guard line.ok else { return "tinysa-screen: [\(line.code ?? "failed")] \(line.error ?? "failed")" }
    let clock = DateFormatter()
    clock.dateFormat = "HH:mm:ss"
    let when = line.t.map { clock.string(from: Date(timeIntervalSince1970: $0)) } ?? clock.string(from: Date())
    func peak(_ peak: PeakReading) -> String {
      String(format: "%d  %.3f MHz  %.1f ", peak.number ?? 0, Double(peak.frequency) / 1e6, peak.level)
        + (line.unit ?? LevelUnit.dBm.name)
    }
    switch line.event {
    case "peaks.changed":
      // No peaks: unknown while the screen's labels are read (or can't be), not none held.
      guard let peaks = line.peaks else {
        return line.labels == "unreadable"
          ? "\(when)  can't read the screen's labels. Is a menu covering them?" : "\(when)  reading the screen's labels…"
      }
      return peaks.isEmpty ? "\(when)  none held" : "\(when)  " + peaks.map(peak).joined(separator: "   ")
    case let name? where name.hasPrefix("peak."):
      let kind = String(name.dropFirst("peak.".count))
      return line.peaks.map { "\(when)  \(kind.padding(toLength: 8, withPad: " ", startingAt: 0))  " + $0.map(peak).joined() }
    default: return nil  // peaks.ended, and nothing new
    }
  }

  /// The app on its way open, and not taking programs' requests yet: waited for, so the command goes through it. Up to
  /// 1.9.0 a command in the app's first second was carried out here and took the tinySA: the app waited 13 s for it, and
  /// a second command was refused. Until the command's own time is out, if it has one.
  static func waitForAnOpeningApp(until deadline: Date = .distantFuture) {
    #if DEBUG
      if ProcessInfo.processInfo.environment["TINYSA_SCREEN_HOME"] != nil { return }  // a check's own home: not its app
    #endif
    guard let id = appBundle.bundleIdentifier else { return }
    waitForAnOpeningApp(
      opening: {
        Date() < deadline && NSRunningApplication.runningApplications(withBundleIdentifier: id).contains {
          $0.processIdentifier != getpid() && ($0.launchDate.map { -$0.timeIntervalSinceNow < 60 } ?? false)
        }
      },
      answers: { (try? ControlClient.send(ControlRequest(command: "status"), timeout: 3, quiet: nil)) != nil })
  }

  /// The wait itself: while the app was opened a moment ago (`opening`: at most a minute, whatever keeps it from
  /// answering) and doesn't answer. An app open for longer isn't asked.
  static func waitForAnOpeningApp(opening: () -> Bool, answers: () -> Bool, pause: TimeInterval = 0.1) {
    while opening(), !answers() { Thread.sleep(forTimeInterval: pause) }
  }

  /// Opens the app's window if it's closed, without taking the focus (`open -g`, the app told not to come forward), and
  /// waits for it to answer: whether it was opened here.
  static func openWindow() -> Result<Bool, WindowFailure> {
    if (try? ControlClient.send(ControlRequest(command: "status"), timeout: 3, quiet: nil)) != nil { return .success(false) }
    #if DEBUG
      // A check's own home: no app opened for it (a check puts no window on the screen, and takes no analyzer).
      if ProcessInfo.processInfo.environment["TINYSA_SCREEN_HOME"] != nil {
        return .failure(WindowFailure(message: "No \(Edition.name) answers in this check's home (TINYSA_SCREEN_HOME), and none is opened for a check"))
      }
    #endif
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
      return .failure(WindowFailure(message: "Couldn't open \(Edition.name)'s window. \(error.localizedDescription)"))
    }
    // Waited for as long as the app is running, however long a busy Mac (or the first start after an update) takes
    // to open it: up to 1.7, 20 s, and the caller failed while the app went on opening. Said once it takes a while.
    let started = Date()
    var said = false
    var seenRunning = false
    while true {
      if (try? ControlClient.send(ControlRequest(command: "status"), timeout: 3, quiet: nil)) != nil { return .success(true) }
      // The app itself: by its bundle's ID (`open` ends as it hands it over), or the program started here.
      let running =
        bundle.bundleIdentifier.map { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
        ?? launcher.isRunning
      seenRunning = seenRunning || running
      // Gone once it ran, or never seen running in half a minute (`open` hands it to macOS, which may take a moment).
      if !running, seenRunning || Date().timeIntervalSince(started) > 30 {
        return .failure(WindowFailure(message: "\(Edition.name) quit as its window was opening."))
      }
      if !said, Date().timeIntervalSince(started) > 10 {
        said = true
        FileHandle.standardError.write(Data("tinysa-screen: \(Edition.name) is still opening.\n".utf8))
      }
      Thread.sleep(forTimeInterval: 0.25)
    }
  }

  /// How long to wait for the open app's answer: the request's own time, and the analyzer's for each command.
  /// How long to wait for the app's answer before its first byte: an app from 1.6.0 on writes a space every 10 s while
  /// it works, each giving it a minute more, so this matters only with an older app, which writes none.
  static func answerTime(_ request: ControlRequest) -> TimeInterval {
    let commands = (request.lines ?? []).map(AnalyzerConsole.timeout(for:)).reduce(0, +)
    // A recording's GIF takes a while to make when it's long, its peaks' labels too the first time; a wait for the
    // analyzer (--wait) as long as asked.
    let making: TimeInterval = ["record", "record-stop", "screenshot", "capture"].contains(request.command) ? 600 : 120
    // A clean start's wait for a quiet spell, and its clear. One held back after it (the person keeping the tinySA)
    // waits for another, as long as it's held: the app's spaces carry those, and only an app from before 1.6.0 writes
    // none, which doesn't take cleanStart.
    let clean = request.cleanStart == true ? (request.quietWait ?? QuietSpell.longest) + 30 : 0
    return (request.seconds ?? 0) + commands + making + (request.wait ?? 0) + clean
  }

  /// The open app's answer, or the command line's own. A recording (with a span of its own: the others go as a
  /// session's record-start and record-stop) stops early at the first Control-C, its GIF saved and its span put back
  /// as at its end (`RecordingSignals`), where it's read: an app that says so (`record-stop-line`), or here.
  static func carryOut(_ request: ControlRequest) -> ControlReply {
    let signals = request.command == "record" ? RecordingSignals() : nil
    defer { withExtendedLifetime(signals) {} }
    // Starting clean, it waits for a quiet spell first, in the app: whether it has begun isn't known here.
    if request.cleanStart == true { signals?.mayNotHaveBegun(true) }
    // Whether the open app stops a recording at Control-C: asked first, its answer waited for as any request's (up to
    // 1.7, 3 s, and a busy Mac's late answer made the first Control-C quit with no reply instead of stopping and saving).
    let asked = ControlRequest(command: "version")
    if let signals, let app = try? ControlClient.send(asked, timeout: answerTime(asked)), app.ok {
      if app.features?.contains("record-stop-line") == true { signals.stopIsRead(here: false) }
      warnIfOtherCopy(app)
    }
    do {
      if let reply = try ControlClient.send(request, timeout: answerTime(request), stopper: signals?.stopper) {
        // The app quitting as it answered (a program's window closing, say): its failure isn't the analyzer's. Once
        // it's gone, asked here instead.
        let quitting =
          !reply.ok && reply.code != ControlReply.Code.usage.rawValue
          && (try? ControlClient.send(ControlRequest(command: "status"), timeout: 1, quiet: nil)) == nil
        if !quitting {
          warnIfOtherCopy(reply)
          return reply
        }
      }
    } catch {
      return .failure("Couldn't read \(Edition.name)'s answer. \(error.localizedDescription)", code: .unanswered)
    }
    let session = Session()
    // Commands and screenshots need no live screen here (no window): straight to the console, a capture when asked.
    session.live = !["send", "escape", "screenshot", "sweep"].contains(request.command)
    let automation = Automation(session: session, isApp: false, version: version, build: build)
    Preferences.configure(automation)
    if request.command == "close" {
      var reply = ControlReply(ok: true)
      reply.note = "\(Edition.name)'s window isn't open."
      return reply
    }
    if ["record-start", "record-stop", "clear-peaks"].contains(request.command) {
      return .failure(
        "\(request.command) needs \(Edition.name) open, or a session, because the recording continues after the command "
          + "ends. Use --show to open it, or send --stdin for a session.", code: .usage)
    }
    guard ["record", "screenshot", "sweep", "peaks", "send", "escape"].contains(request.command) else {
      return automation.handle(request)
    }
    // Control-C or kill: stop waiting, let go of the analyzer properly, then exit (a recording: stopped and saved).
    let interrupted = Flag()
    let others = signals != nil ? [] : [SIGINT, SIGTERM, SIGHUP].map { number -> DispatchSourceSignal in
      signal(number, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler { interrupted.set() }
      source.resume()
      return source
    }
    signals?.stopIsRead(here: true)
    session.start()
    let reply = automation.handle(
      stoppable: request, cancelled: { interrupted.isSet || signals?.saveNow.isSet == true },
      stopped: { signals?.stopper.stopped == true })
    session.stop()
    withExtendedLifetime(others) {}
    return reply
  }

  /// A reply in words. `only`: for peaks filtered after the reply came ("at or above -70.0 dBm"), so an empty list says
  /// none passed the filter rather than none were found.
  static func describe(_ reply: ControlReply, command: String, only: String? = nil) -> String {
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
        let level = decibels < 0.25
          ? String(format: "%.1f", PeakHold.unsignedZero(peak.level, decimals: 1))
          : String(format: "%.0f", PeakHold.unsignedZero(peak.level, decimals: 0))
        lines.append("\(n + 1)  \(frequency)  \(level) \(reply.unit ?? LevelUnit.dBm.name)")
      }
      if reply.peaks == nil {  // unknown, not none: the screen's labels aren't read
        lines.append(
          reply.labels == "unreadable"
            ? "Unknown, because the screen's labels can't be read now. A menu may be covering them."
            : "Unknown, because the screen's labels are still being read.")
      } else if reply.peaks?.isEmpty == true, let only {
        lines.append("None \(only).")
      } else if reply.peaks?.isEmpty == true, reply.resolution != nil {
        lines.append("None. The trace stayed within 6 dB of its noise.")
      }
      if let resolution = reply.resolution {
        lines.append(
          reply.from == "data"
            ? "Resolution: \(Frequency.format(resolution.hertz)) a point and \(resolution.decibels) dB, from the measured levels."
            : "Resolution: \(Frequency.format(resolution.hertz)) and \(resolution.decibels) dB per pixel, read from the screen.")
      }
      // Its picture (-o FILE.png), said as a screenshot's is. An app before 1.6.5 gives no size.
      if let file = reply.file {
        var saved = "Saved \(file)"
        if let width = reply.width, let height = reply.height { saved += ": \(width) × \(height)" }
        lines.append(saved)
      }
    case "sweep":
      if let now = reply.sweep {
        let points = now.points.map { " (\($0) points)" } ?? ""
        lines.append(
          "The tinySA sweeps \(now.label)\(points)" + (reply.previousSweep.map { ". It was \($0.label)" } ?? "") + ".")
        if let shift = reply.shift { lines.append(AnalyzerSetup.shiftNote(shift, swept: now)) }
      }
    case "screenshot":
      lines.append(
        "Saved \(reply.file ?? ""): \(reply.width ?? 0) × \(reply.height ?? 0)"
          + (reply.source.map { ", \($0)" } ?? ""))
    case "record-start":
      lines.append("Recording \(reply.id ?? "") to \(reply.file ?? ""). Stop it with record-stop --id \(reply.id ?? "").")
      if let cleared = cleanStartText(reply) { lines.append(cleared) }
    case "clear-peaks":
      let clock = DateFormatter()
      clock.dateFormat = "HH:mm:ss"
      lines.append(
        "Peaks cleared" + (reply.t.map { " at \(clock.string(from: Date(timeIntervalSince1970: $0)))" } ?? "") + ".")
    case "send":
      for sent in reply.replies ?? [] {
        lines.append("> \(sent.command)")
        if !sent.reply.isEmpty { lines.append(sent.reply) }
      }
    case "escape":
      lines.append(reply.note ?? "Back on the tinySA's main screen.")
    case "purpose":
      lines.append(reply.note ?? "The window shows what the session is doing.")
    case "on-end":
      lines.append(reply.note ?? "Set the commands to send when the session ends.")
    case "picture":
      lines.append(reply.note ?? "Picture settings updated.")
    case "hold":
      lines.append(reply.note ?? (reply.holding == true ? "The session holds the tinySA." : "The session released the tinySA."))
    case "mark":
      lines.append(reply.note ?? "Marked.")
    case "close":
      lines.append(
        reply.note ?? (reply.closed == true ? "Closed \(Edition.name)'s window." : "\(Edition.name)'s window stays open."))
    case "version":
      lines.append("\(Edition.name) \(reply.version ?? version)" + (reply.build.map { " (build \($0))" } ?? ""))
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
      if let cleared = cleanStartText(reply) { lines.append(cleared) }
      if let peaks = reply.peaks {
        let hold = reply.holdSeconds.map { $0 > 0 ? ", each level held \(Int($0)) s" : ", held until cleared" } ?? ""
        lines.append(peaks.isEmpty ? "No peaks held." : "Peaks held\(hold):")
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm:ss"
        for peak in peaks {
          let when = { (t: Double?) in t.map { clock.string(from: Date(timeIntervalSince1970: $0)) } ?? "?" }
          lines.append(
            String(format: "%d  %.3f MHz  %.1f ", peak.number ?? 0, Double(peak.frequency) / 1e6, peak.level)
              + (reply.unit ?? LevelUnit.dBm.name) + " at \(when(peak.at)), held \(when(peak.first))–\(when(peak.last))"
              + (peak.held == true ? ", still held at the end" : ""))
        }
      }
    }
    lines += (reply.notes ?? []).map { "Note: \($0)" }
    if let setUp = reply.setUp, !setUp.isEmpty {
      lines.append(
        "Set up first as recommended: \(setUp.joined(separator: ", ")). Use --no-reset to leave the settings as they are.")
    }
    return lines.joined(separator: "\n")
  }

  /// What a clean start did (`tracesCleared`, `quiet`), as a line: nil without one, or when nothing was cleared (the
  /// notes say why). `quiet` false says only that no quiet spell came in the time waited, which can be too short for
  /// one, not that signals kept coming.
  static func cleanStartText(_ reply: ControlReply) -> String? {
    guard let cleared = reply.tracesCleared else { return nil }
    let waited = reply.quietWaited.map { String(format: "%g", $0) }
    let start =
      switch (reply.quiet, waited) {
      case (true?, let waited?): "Started clean once the tinySA was quiet, after \(waited) s."
      case (false?, let waited?): "Started clean without a quiet spell, after waiting \(waited) s for one."
      default: "Started clean."
      }
    switch cleared.count {
    case 0: return start + " No trace on the tinySA held anything to clear."
    case 1: return start + " Trace \(cleared[0]) was cleared first."
    default:
      let names = cleared.dropLast().map(String.init).joined(separator: ", ") + " and \(cleared.last!)"
      return start + " Traces \(names) were cleared first."
    }
  }

  /// The tinySA's measuring as status says it: "RBW 300 kHz, sweep time 0.535 s, External gain −20.0 dB.", each part
  /// where it's known; nil with none.
  static func readingsText(_ reply: ControlReply) -> String? {
    var parts: [String] = []
    if let rbw = reply.rbw { parts.append("RBW \(Frequency.format(Int64(rbw.rounded())))") }
    if let time = reply.sweepTime { parts.append("sweep time \(String(format: "%g", (time * 1000).rounded() / 1000)) s") }
    if let gain = reply.externalGain {
      let text = gain == 0 ? "0" : (gain > 0 ? "+" : "\u{2212}") + String(format: "%.1f", abs(gain))
      parts.append("External gain \(text) dB")
    }
    return parts.isEmpty ? nil : parts.joined(separator: ", ") + "."
  }

  static func statusText(_ reply: ControlReply) -> String {
    var lines: [String] = []
    if reply.app == true {
      if reply.picture == true {
        lines.append(
          "\(Edition.name) \(reply.version ?? "")\(reply.build.map { " (build \($0))" } ?? "") is open, showing \(reply.source ?? "a picture")"
            + (reply.usb == true ? ", live over USB." : "."))
      } else {
        lines.append("\(Edition.name) \(reply.version ?? "")\(reply.build.map { " (build \($0))" } ?? "") is open, with no picture. \(reply.note ?? "")")
      }
      if let kept = reply.keptSeconds, kept > 0 {
        lines.append(
          "The last \(Int(kept)) s are kept for Record and capture. \(Int(reply.availableSeconds ?? 0)) s kept so far.")
      } else {
        lines.append("Instant replay memory is off, so capture has nothing to save. Turn it on in Settings › Recording.")
      }
      if let recordings = reply.recordings, recordings > 0 { lines.append("Recording now: \(recordings).") }
      if let notLive = reply.analyzer?.traceOne { lines.append(AnalyzerSetup.State.traceOneNote(notLive)) }
      if let span = reply.span, let shift = span.shift {
        lines.append(AnalyzerSetup.shiftNote(shift, swept: SweepRange(start: span.start, stop: span.stop)))
      }
      if let held = reply.referenceHeld {
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm:ss"
        let back = reply.referenceAutoAt.map { " AUTO goes back on at \(clock.string(from: Date(timeIntervalSince1970: $0)))" }
        lines.append(
          "Ref level held at \(ReferenceHold.text(held)) dBm, raised for a strong signal."
            + (back.map { "\($0), later if another strong signal comes or a recording is running." } ?? ""))
      }
      if let line = readingsText(reply) { lines.append(line) }
      if let held = reply.attenuationHeld {
        lines.append("Attenuation held at \(InputLimits.text(held, signed: false)) dB by the attenuation hold.")
      }
      switch reply.inputWarning {
      case "near": lines.append("The tinySA's input is near its compression level. Add attenuation.")
      case "compressing": lines.append("The tinySA's input is compressing, so levels read low. Add attenuation.")
      case "overLimit":
        lines.append("A signal is over the tinySA's input limit. Add attenuation or an external attenuator.")
      default: break
      }
      if let editing = reply.editing, editing > 0 {
        lines.append(
          editing == 1
            ? "A stopped recording is open in the editor and isn't saved yet."
            : "\(editing) stopped recordings are open in editors and aren't saved yet.")
      }
    } else {
      lines.append("\(Edition.name) isn't open, so record and screenshot use the tinySA directly.")
    }
    let devices = reply.devices ?? []
    lines.append(devices.isEmpty ? "No tinySA on USB." : "On USB: " + devices.joined(separator: ", ") + ".")
    if let feeder = reply.feeder { lines.append("Pictures fed by \(feeder).") }
    if let borrower = reply.borrower { lines.append("Borrowed by \(borrower).") }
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

/// A session's lines of JSON out, one at a time from any thread (replies, and its events as they come). Its first line
/// is its hello, or a reply saying why there's none: a line that comes before it waits and follows it, and a signal
/// that comes before it gets a reply saying so as the only line, never session.closed.
final class Printer: @unchecked Sendable {
  private let lock = NSLock()
  private let write: (ControlReply) -> Void
  /// The first line is out.
  private var begun = false
  /// A signal came before the first line: its reply said, nothing after it.
  private var over = false
  private var early: [ControlReply] = []

  init(
    write: @escaping (ControlReply) -> Void = {
      print($0.line())
      fflush(stdout)
    }
  ) {
    self.write = write
  }

  /// The session's first line, then the lines that came before it. False when a signal came first: it isn't said.
  @discardableResult
  func first(_ line: ControlReply) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard !over else { return false }
    write(line)
    if !begun {
      begun = true
      early.forEach(write)
      early.removeAll()
    }
    return true
  }

  /// A line after the first. One that comes before it (an event the app sent right behind its hello, read on another
  /// thread) waits for it.
  func line(_ reply: ControlReply) {
    lock.lock()
    defer { lock.unlock() }
    guard !over else { return }
    guard begun else {
      early.append(reply)
      return
    }
    write(reply)
  }

  /// A signal ends the session. True when it had begun, its first line out: session.closed follows. Before that,
  /// `refusal` is said as its first and only line, and false.
  func interrupt(saying refusal: ControlReply) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    if begun { return true }
    if !over {
      over = true
      write(refusal)
    }
    return false
  }
}

/// The process a session runs (`session -- COMMAND`), for the signals passed on to it.
final class PidBox: @unchecked Sendable {
  private let lock = NSLock()
  private var pid: pid_t?
  func set(_ value: pid_t?) { lock.lock(); pid = value; lock.unlock() }
  func get() -> pid_t? { lock.lock(); defer { lock.unlock() }; return pid }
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

/// The signals that came, counted from any thread.
final class SignalCount: @unchecked Sendable {
  private let lock = NSLock()
  private var count = 0
  /// This signal's number among them, from 1.
  func next() -> Int {
    lock.lock()
    defer { lock.unlock() }
    count += 1
    return count
  }
}

/// A recording's signals (Control-C, SIGTERM, SIGHUP), one after another, once where it runs reads its stop (an app
/// with `record-stop-line`, or the command line's own session, `here`): the first stops it and saves it, its span put
/// back; through the app a second quits at once (the app still saves it); here a second saves it at once, without
/// waiting for the screen's labels, and a third quits. Where the stop isn't read (an app before it), the first quits at
/// once, as it always did.
final class RecordingSignals: @unchecked Sendable {
  /// What the first asks: the stop on the request's connection, or read by the recording's own loop.
  let stopper = ControlClient.Stopper()
  /// What the second asks here: the wait for the screen's labels cut short, the GIF saved now.
  let saveNow = Flag()
  private let lock = NSLock()
  private var count = 0
  private var read = false
  private var here = false
  private var unsure = false
  private var sources: [DispatchSourceSignal] = []

  /// What a signal does.
  enum Step: Equatable { case stop, saveNow, quit }

  init() {
    sources = [SIGINT, SIGTERM, SIGHUP].map { number -> DispatchSourceSignal in
      signal(number, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler { [weak self] in self?.signalled(number) }
      source.resume()
      return source
    }
  }

  /// Where the recording runs, once known: whether here, and that it reads the stop.
  func stopIsRead(here: Bool) {
    lock.lock()
    read = true
    self.here = here
    lock.unlock()
  }

  /// Whether the recording may not have begun yet (a clean start's wait for a quiet spell, which the app may end any
  /// moment): a stop then records nothing, unless it has begun after all, so the first Control-C promises neither.
  func mayNotHaveBegun(_ maybe: Bool) {
    lock.lock()
    unsure = maybe
    lock.unlock()
  }

  /// The `count`th signal's step (from 1).
  static func step(_ count: Int, read: Bool, here: Bool) -> Step {
    guard read else { return .quit }
    switch count {
    case 1: return .stop
    case 2 where here: return .saveNow
    default: return .quit
    }
  }

  /// What a step says on the standard error: nil for quitting. `unsure`: the recording may not have begun yet.
  static func words(for step: Step, here: Bool, unsure: Bool) -> String? {
    switch step {
    case .stop:
      let stopping = unsure ? "stopping. If the recording has begun, it's saved." : "stopping and saving."
      return here
        ? "\(stopping) Press Control-C again to save without waiting for the screen's labels."
        : "\(stopping) Press Control-C again to quit at once."
    case .saveNow: return "saving now, without waiting for the screen's labels. Press Control-C again to quit at once."
    case .quit: return nil
    }
  }

  private func signalled(_ number: Int32) {
    lock.lock()
    count += 1
    let (count, read, here, unsure) = (count, read, here, unsure)
    lock.unlock()
    let step = Self.step(count, read: read, here: here)
    switch step {
    case .stop: stopper.stop()
    case .saveNow: saveNow.set()
    case .quit:
      GIFLeftovers.removeAll()  // a GIF being written here is lost: nothing of it left behind
      exit(128 + number)
    }
    if let words = Self.words(for: step, here: here, unsure: unsure) {
      FileHandle.standardError.write(Data("tinysa-screen: \(words)\n".utf8))
    }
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
