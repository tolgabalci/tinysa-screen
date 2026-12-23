import Foundation
import ImageIO
import TinySAKit
import UniformTypeIdentifiers
import os

/// `tinysa-screen mcp`: tinySA Screen as an MCP server (the Model Context Protocol, over standard input and output),
/// for an AI agent's tools. One process for the agent's whole session, one tinySA Screen session in it, named after
/// the agent: each tool is one request through the open app (opened without the focus the first time a tool needs the
/// analyzer), never the analyzer's USB port itself, so the person at the window comes first as with any program.
///
/// What the person allows, as they register it: `--read-only` (no set_span, escape, send, hold or clean start, and its
/// pictures, peaks, GIFs and sweeps still apply the Recommended Setup first unless `reset` is false), `--allow-send`
/// (console commands, from a list of safe ones), `--allow-hold` (holding the analyzer: let go by itself after 10
/// minutes without a tool call, and once the window asks for it back: at once between calls, at the end of the one
/// running), `--save-to DIR` (where its files go: never anywhere else, never over another file). A change waits 30 s at
/// most for the person keeping the analyzer or another program holding it (`held`, `busy`). Once the person quit tinySA
/// Screen, the next call that needs it opens it again without the focus, as the first one did.
final class MCPServer: @unchecked Sendable {
  struct Limits {
    var readOnly = false
    var allowSend = false
    var allowHold = false
    var saveTo: URL
  }

  /// The console commands `send` passes on (with --allow-send): reads, and the settings of a measurement. Not the
  /// screen's keys (touch, release, menu: `escape` covers what's needed), nothing that saves, tests or erases, no writes
  /// to the calibration (leveloffset, correction), and no `resume` (it starts the traces over: tinySA Screen restarts a
  /// paused analyzer when the agent's session ends).
  static let sendable: Set<String> = [
    "version", "info", "sweep", "frequencies", "data", "rbw", "attenuate", "ext_gain", "sweeptime", "marker", "trace",
    "vbat", "status", "waitscan", "pause", "calc", "lna", "spur", "avg", "leveloffset", "correction",
  ]
  /// Of those, the ones that only read when given no value.
  static let readOnlyAlone: Set<String> = ["leveloffset", "correction"]

  /// Why `send` doesn't pass a command on (not among the safe ones, or a calibration value written); nil when it does.
  static func refusal(_ line: String) -> String? {
    let words = line.split(separator: " ")
    let word = words.first.map { String($0).lowercased() } ?? ""
    guard sendable.contains(word), !(readOnlyAlone.contains(word) && words.count > 1) else {
      return "\"\(line)\" isn't one of the commands this server allows."
    }
    return nil
  }

  static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "mcp")
  /// The ranges the app checks, offered in the tools' schemas (`ControlRequest.Ranges`).
  typealias R = ControlRequest.Ranges
  /// How long a change waits for the analyzer while the person keeps it or another program holds it, unless the tool
  /// says (wait_seconds): then it fails, `held` or `busy`, and no call hangs on the person.
  static let patience: TimeInterval = 30

  let limits: Limits
  private let lock = NSLock()
  private var client = "an AI agent"
  private var sessionID: String?
  private var link: ControlClient.SessionConnection?
  private var holding = false
  private var holdWanted = false
  /// When the latest call ended (or began, while one runs), and how many run now.
  private var lastCall = Date()
  private var callsRunning = 0
  /// The protocol version agreed (`initialize`): older ones get no `structuredContent` and no resource links.
  var protocolVersion = "2025-06-18"
  /// The person quit tinySA Screen: the next call that needs it opens it again, and its result says so.
  private var appQuit = false
  /// Opens the app's window without the focus when it's closed (another one in tests).
  var openWindow: () -> Result<Bool, WindowFailure> = CommandLineTool.openWindow
  /// What a result's notes say once a call opened tinySA Screen again after the person quit it.
  static let openedAgain = "\(Edition.name) was quit, and this call opened it again."
  /// The latest a `record` running now may end (its seconds, then its GIF made): let finish if the client goes.
  private var recordingUntil = Date.distantPast
  private var notes: [String] = []
  private var cancelled: [String: Flag] = [:]
  private var sweepEvents: [String: [ControlReply]] = [:]
  private var minimumLevel = 1  // logging/setLevel: 0 debug … 7 emergency

  init(limits: Limits) {
    self.limits = limits
  }

  // MARK: Running

  static func run(_ arguments: [String]) -> Int32 {
    var limits = Limits(saveTo: defaultFolder())
    var args = arguments[...]
    var printConfig = false
    while let arg = args.popFirst() {
      switch arg {
      case "--help", "-h":
        print(Help.page("mcp") ?? Help.overview)
        return 0
      case "--read-only": limits.readOnly = true
      case "--allow-send": limits.allowSend = true
      case "--allow-hold": limits.allowHold = true
      case "--print-config": printConfig = true
      case "--save-to":
        guard let folder = args.popFirst() else { return CommandLineTool.fail("--save-to needs a folder") }
        limits.saveTo = URL(fileURLWithPath: CommandLineTool.absolute(folder))
      default:
        return CommandLineTool.fail(
          "Unknown option \"\(arg)\". mcp takes --read-only, --allow-send, --allow-hold, --save-to DIR and --print-config.")
      }
    }
    if printConfig {
      var mcpArgs = ["mcp"]
      if limits.readOnly { mcpArgs.append("--read-only") }
      if limits.allowSend { mcpArgs.append("--allow-send") }
      if limits.allowHold { mcpArgs.append("--allow-hold") }
      if limits.saveTo != defaultFolder() { mcpArgs += ["--save-to", limits.saveTo.path] }
      let config: [String: Any] = ["mcpServers": ["tinysa-screen": ["command": commandPath(), "args": mcpArgs]]]
      let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      let data = (try? JSONSerialization.data(withJSONObject: config, options: options)) ?? Data()
      print(String(decoding: data, as: UTF8.self))
      return 0
    }
    signal(SIGPIPE, SIG_IGN)
    return MCPServer(limits: limits).serve()
  }

  /// Where its files go unless told: a folder of its own in the user's Pictures.
  static func defaultFolder() -> URL {
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/tinySA Screen MCP")
  }

  /// The command to register: the path it was run by (Homebrew's link stays the same through updates).
  static func commandPath() -> String {
    let invoked = CommandLine.arguments[0]
    if invoked.contains("/") { return CommandLineTool.absolute(invoked) }
    for folder in (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") {
      let candidate = "\(folder)/\(invoked)"
      if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
    }
    return Bundle.main.executablePath ?? invoked
  }

  /// Messages read until the client goes (its standard input ends): then the session ends, its recordings saved.
  func serve() -> Int32 {
    let input = InputLines()
    while let line = input.next() {
      let text = line.trimmingCharacters(in: .whitespaces)
      guard !text.isEmpty else { continue }
      guard let data = text.data(using: .utf8), let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
      else {
        write(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Not JSON"]])
        continue
      }
      handle(message)
    }
    // The client's input ended: the calls still running answered (it may still read), 10 s at most, except a
    // recording under way (`record`), finished and its GIF saved; the rest given up. Then the session ends, its
    // recordings from record_start saved too.
    let finishBy = max(Date().addingTimeInterval(10), lock.locked { recordingUntil })
    if inFlight.wait(timeout: .now() + max(finishBy.timeIntervalSinceNow, 0)) == .timedOut {
      lock.locked { cancelled.values.forEach { $0.set() } }
      _ = inFlight.wait(timeout: .now() + 3)
    }
    endSession()
    return 0
  }

  /// Tool calls running now.
  private let inFlight = DispatchGroup()

  // MARK: Messages

  private let output = NSLock()
  /// Where the messages go: standard output, or a test's own list.
  var sink: (Data) -> Void = { FileHandle.standardOutput.write($0) }

  func write(_ message: [String: Any]) {
    var message = message
    // A value JSON can't hold (a Swift optional, say) would stop the process: an error reply instead, and logged.
    if !JSONSerialization.isValidJSONObject(message) {
      Self.log.error("A message couldn't be written as JSON: \(String(describing: message["id"] ?? message["method"] ?? ""), privacy: .public)")
      guard let id = message["id"] else { return }
      message = ["jsonrpc": "2.0", "id": id, "error": ["code": -32603, "message": "Couldn't write \(Edition.name)'s reply as JSON."]]
    }
    guard let data = try? JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes]) else { return }
    output.lock()
    sink(data + Data("\n".utf8))
    output.unlock()
  }

  private func reply(_ id: Any, _ result: [String: Any]) {
    write(["jsonrpc": "2.0", "id": id, "result": result])
  }

  private func fail(_ id: Any, _ code: Int, _ message: String) {
    write(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]])
  }

  /// A log message to the client (`notifications/message`), at its level or above.
  private func say(_ text: String, level: String = "info") {
    let levels = ["debug", "info", "notice", "warning", "error", "critical", "alert", "emergency"]
    guard (levels.firstIndex(of: level) ?? 1) >= lock.locked({ minimumLevel }) else { return }
    write([
      "jsonrpc": "2.0", "method": "notifications/message",
      "params": ["level": level, "logger": "tinysa-screen", "data": text],
    ])
  }

  func handle(_ message: [String: Any]) {
    let method = message["method"] as? String ?? ""
    let id = message["id"]
    let params = message["params"] as? [String: Any] ?? [:]
    switch method {
    case "initialize":
      if let info = params["clientInfo"] as? [String: Any], let name = info["name"] as? String, !name.isEmpty {
        lock.locked { client = name }
      }
      let asked = params["protocolVersion"] as? String
      let versions = ["2025-06-18", "2025-03-26", "2024-11-05"]
      let agreed = asked.flatMap { versions.contains($0) ? $0 : nil } ?? versions[0]
      lock.locked { protocolVersion = agreed }
      reply(
        id ?? NSNull(),
        [
          "protocolVersion": agreed,
          "capabilities": ["tools": ["listChanged": false], "resources": ["listChanged": false], "logging": [:]],
          "serverInfo": ["name": "tinysa-screen", "title": Edition.name, "version": CommandLineTool.version],
          "instructions": Self.instructions(limits),
        ])
    case "notifications/initialized", "notifications/roots/list_changed": break
    case "ping": reply(id ?? NSNull(), [:])
    case "logging/setLevel":
      let levels = ["debug", "info", "notice", "warning", "error", "critical", "alert", "emergency"]
      lock.locked { minimumLevel = levels.firstIndex(of: params["level"] as? String ?? "info") ?? 1 }
      reply(id ?? NSNull(), [:])
    case "tools/list":
      reply(id ?? NSNull(), ["tools": tools.map(\.listing)])
    case "tools/call":
      guard let id else { return }
      let key = "\(id)"
      let flag = Flag()
      lock.locked { cancelled[key] = flag }
      let progress = (params["_meta"] as? [String: Any])?["progressToken"]
      let name = params["name"] as? String ?? ""
      let arguments = params["arguments"] as? [String: Any] ?? [:]
      inFlight.enter()
      Thread { [self] in
        let result = call(name, arguments, progress: progress, cancelled: { flag.isSet })
        lock.locked { _ = cancelled.removeValue(forKey: key) }
        if !flag.isSet { reply(id, result) }  // cancelled: no answer, as the protocol says
        inFlight.leave()
      }.start()
    case "notifications/cancelled":
      if let request = params["requestId"] { lock.locked { cancelled["\(request)"]?.set() } }
    case "resources/list":
      reply(
        id ?? NSNull(),
        [
          "resources": [
            ["uri": "tinysa://screen", "name": "screen", "title": "Current tinySA screen", "mimeType": "image/png"],
            ["uri": "tinysa://status", "name": "status", "title": "\(Edition.name) status", "mimeType": "application/json"],
          ]
        ])
    case "resources/read":
      guard let id else { return }
      let uri = params["uri"] as? String ?? ""
      Thread { [self] in readResource(uri, id: id) }.start()
    case "resources/templates/list":  // asked by clients that see resources; it has none
      reply(id ?? NSNull(), ["resourceTemplates": [Any]()])
    default:
      if let id { fail(id, -32601, "No such method: \(method)") }
    }
  }

  private func readResource(_ uri: String, id: Any) {
    Self.log.notice("\(self.lock.locked { self.client }, privacy: .public) read \(uri, privacy: .public)")
    switch uri {
    case "tinysa://status":
      let status = statusReply()
      reply(id, ["contents": [["uri": uri, "mimeType": "application/json", "text": status.line()]]])
    case "tinysa://screen":
      let file = limits.saveTo.appendingPathComponent(".screen-\(UUID().uuidString).png")
      defer { try? FileManager.default.removeItem(at: file) }
      var request = ControlRequest(command: "screenshot", output: file.path)
      request.peaks = true
      let answer = ask(request, cancelled: { false })
      guard answer.ok, let png = try? Data(contentsOf: file) else {
        fail(id, -32603, answer.error ?? "Couldn't read the screen.")
        return
      }
      reply(id, ["contents": [["uri": uri, "mimeType": "image/png", "blob": png.base64EncodedString()]]])
    default:
      fail(id, -32602, "No such resource: \(uri)")
    }
  }

  static func instructions(_ limits: Limits) -> String {
    var text =
      "\(Edition.name) shows a tinySA spectrum analyzer's screen on the Mac and lets programs use the analyzer through "
      + "it. The person at its window comes first. They can keep the analyzer to themselves, and then your changes "
      + "wait or fail with held. They can also ask for it back, and then this server lets go of your hold, at once "
      + "between calls or as the running call ends. Read the screen with screenshot and peaks, the span with "
      + "get_span, and each sweep's levels, 1 to 20 sweeps a call, with read_sweeps. Record GIFs with record, or with "
      + "record_start and record_stop. capture_last saves the seconds the app kept. Each failure has a code: busy, "
      + "held, keypad and timeout mean try again later, and usage means the arguments are wrong. Peaks have times. "
      + "read_sweeps gives each sweep's own peaks, and peaks holds them over its own seconds only. A recording starts "
      + "with the peaks \(Edition.name)'s window holds, so it can list peaks from before it began. Each peak's first "
      + "and at say when it came, and clear_peaks just before a recording starts it with none. In any picture, the "
      + "analyzer's own green trace, Trace 2 in Max Decay, can show signals from before the call, so green spikes "
      + "without labels aren't missed peaks. GIFs and pictures are dark, as the analyzer's screen is, and theme: light "
      + "makes one light when the person asks for light or white."
    if !limits.readOnly {
      text += " record and record_start with clean_start wait for a quiet spell, clear that trace and start with no "
        + "peaks from before."
    }
    text += " status says the app's version and build."
    if limits.readOnly {
      text += " This server is read-only, with no set_span, escape, send, hold or clean_start. Its screenshots, peaks, "
        + "sweeps and recordings still apply Settings › Recommended Setup first, changing only what differs, unless "
        + "reset is false. Peaks and sweeps make Trace 1 live either way."
    }
    if !limits.allowSend { text += " Console commands (send) are off." }
    if !limits.allowHold { text += " Holding the analyzer (hold) is off." }
    return text
  }

  // MARK: Tools

  struct Tool {
    var name: String
    var title: String
    var description: String
    var properties: [String: [String: Any]] = [:]
    var required: [String] = []
    var readOnly = false
    var destructive = false
    var idempotent = false

    var listing: [String: Any] {
      [
        "name": name, "title": title, "description": description,
        "inputSchema": ["type": "object", "properties": properties, "required": required, "additionalProperties": false],
        "annotations": [
          "title": title, "readOnlyHint": readOnly, "destructiveHint": destructive, "idempotentHint": idempotent,
          "openWorldHint": false,
        ],
      ]
    }
  }

  static func number(_ description: String, minimum: Double? = nil, maximum: Double? = nil) -> [String: Any] {
    var schema: [String: Any] = ["type": "number", "description": description]
    if let minimum { schema["minimum"] = minimum }
    if let maximum { schema["maximum"] = maximum }
    return schema
  }
  static func integer(_ description: String, minimum: Int? = nil, maximum: Int? = nil) -> [String: Any] {
    var schema: [String: Any] = ["type": "integer", "description": description]
    if let minimum { schema["minimum"] = minimum }
    if let maximum { schema["maximum"] = maximum }
    return schema
  }
  static func boolean(_ description: String) -> [String: Any] { ["type": "boolean", "description": description] }
  static func string(_ description: String, of choices: [String]? = nil) -> [String: Any] {
    var schema: [String: Any] = ["type": "string", "description": description]
    if let choices { schema["enum"] = choices }
    return schema
  }

  /// Which peaks get labels, for one call: Settings › Peaks' Minimum height and Relative height otherwise.
  static let ruleOptions: [String: [String: Any]] = [
    "min_height_db": number(
      "Labels only peaks at least this many dB over the noise floor and the dips beside them (Settings › Peaks › "
        + "Minimum height, 6 by default).", minimum: R.minHeight.lowerBound, maximum: R.minHeight.upperBound),
    "relative_height_percent": number(
      "Labels only peaks at least this share of the way from the noise floor up to the strong peaks, 0 for none "
        + "(Settings › Peaks › Relative height, 33 by default).", minimum: R.relativeHeight.lowerBound,
      maximum: R.relativeHeight.upperBound),
  ]

  /// Labels above the screen in a GIF or a picture (`what`).
  static func labelOverflowOption(_ what: String) -> [String: Any] {
    boolean(
      "Lets labels that crowd near the top go above the screen, the \(what) taller for them. False keeps the \(what) "
        + "the screen's height. Settings › GIFs › Allow label overflow by default (on).")
  }

  /// The theme of a GIF or a picture (`what`).
  static func themeOption(_ what: String) -> [String: Any] {
    string(
      "The \(what)'s theme. light has dark words and traces on a light grey background: use it when the person asks for a "
        + "light or white \(what), or one for a white page. dark, the default, has the analyzer's own colours on black. "
        + "window matches the GIFs the person makes in \(Edition.name) (Settings › GIFs › Theme). It never changes the "
        + "window's own theme. The result's theme says which it has.",
      of: ControlRequest.ThemeChoice.allCases.map(\.rawValue))
  }

  static let gifOptions: [String: [String: Any]] = [
    "speed": number(
      "Playback speed as a multiple of real time (\(R.said(R.speed)), 1 by default).", minimum: R.speed.lowerBound,
      maximum: R.speed.upperBound),
    "fps": integer(
      "Maximum frames per second (\(R.said(R.fps))). Every frame by default.", minimum: R.fps.lowerBound,
      maximum: R.fps.upperBound),
    "min_playing": number("Minimum playing time in seconds, slowing the speed if needed.", minimum: 0),
    "peaks": boolean("Draws the held peaks over the screen (true by default)."),
    "label_overflow": labelOverflowOption("GIF"),
    "theme": themeOption("GIF"),
    "caption_purpose": boolean("Shows the session's purpose (set_purpose) in a caption under the screen as it changes."),
    "caption": string("A fixed caption under the screen. To follow the purpose instead, use caption_purpose."),
    "reset": resetOption,
  ].merging(ruleOptions) { a, _ in a }

  /// Whether a recording starts clean, and how it waits for a quiet spell first.
  static let cleanStartOptions: [String: [String: Any]] = [
    "clean_start": boolean(
      "Clears the analyzer's held traces first, such as Trace 2 in Max Decay, and starts with no peaks from before. "
        + "The tinySA clears every held trace at once, Traces 3 and 4 too. Before clearing, it waits for "
        + "\(Int(QuietSpell.seconds)) s with no signal on the live trace, up to \(Int(QuietSpell.longest)) s. The "
        + "result's tracesCleared lists the traces shown that were cleared, and quiet says whether a quiet spell came."),
    "quiet_for": number("With clean_start, the quiet spell to wait for, in seconds (0 not to wait).", minimum: 0),
    "quiet_below_dbm": number(
      "With clean_start, a signal is a point at or above this level. Without it, one \(Int(QuietSpell.margin)) dB or "
        + "more above the sweep's noise floor."),
    "quiet_wait": number("With clean_start, how long to wait for the quiet spell before starting anyway, in seconds.", minimum: 0),
  ]

  /// A read-only server's recording arguments: a clean start asked for (`clean_start` true) refused, as it clears the
  /// tinySA's held traces, the person's Traces 3 and 4 too. Asked not to (false), or only its quiet spell's options
  /// given, it changes nothing, so they're left out and the rest goes on as given. Any other tool's, or a server that
  /// isn't read-only, as given.
  static func readOnlyArguments(_ arguments: [String: Any], for tool: String, readOnly: Bool)
    -> Result<[String: Any], Problem>
  {
    guard readOnly, ["record", "record_start"].contains(tool) else { return .success(arguments) }
    if let asked = arguments["clean_start"] {
      guard isBoolean(asked) else { return .failure(Problem("clean_start: should be true or false")) }
      if asked as? Bool == true {
        return .failure(
          Problem(
            "clean_start: this server is read-only, so it doesn't clear the tinySA's traces. To start a recording "
              + "with no peaks from before, call clear_peaks just before it."))
      }
    }
    return .success(arguments.filter { cleanStartOptions[$0.key] == nil })
  }

  /// Why a tool's arguments are refused.
  struct Problem: Error, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
  }

  /// Whether a tool's work sets the analyzer up as recommended first.
  static let resetOption = boolean(
    "Applies Settings › Recommended Setup first, changing only what differs (true by default). With false, the "
      + "settings stay as they are, but Trace 1 is still made live for peaks.")

  /// The tools this server offers, as its limits allow.
  var tools: [Tool] {
    var list = [
      Tool(
        name: "status", title: "Status",
        description: "What \(Edition.name) sees: whether its window is open, the analyzer's model and firmware, the last "
          + "known span, who holds the analyzer, programs waiting, and whether the person is keeping the analyzer or "
          + "recording.",
        readOnly: true, idempotent: true),
      Tool(
        name: "screenshot", title: "Screenshot",
        description: "The analyzer's screen now, as a PNG image with \(Edition.name)'s held peaks labelled unless peaks is "
          + "false. They're a running recording's, else the window's while its peak hold is on, so they can be older "
          + "than the call, else the screen's own peaks now. For peaks held over seconds of your own, use peaks with "
          + "image. The analyzer's own green trace, Trace 2 in Max Decay, can also show older signals. "
          + "It may apply Settings › Recommended Setup first, unless reset is false.",
        properties: [
          "peaks": Self.boolean("Labels the peaks (true by default)."),
          "scale": Self.integer(
            "1 for the screen's own size, 2 for twice it (the default).", minimum: R.scale.lowerBound,
            maximum: R.scale.upperBound),
          "label_overflow": Self.labelOverflowOption("picture"),
          "theme": Self.themeOption("picture"),
          "reset": Self.resetOption,
        ].merging(Self.ruleOptions) { a, _ in a },
        readOnly: true),
      Tool(
        name: "get_span", title: "Get the span",
        description: "The span the analyzer sweeps: start and stop in hertz, and its points. With FREQUENCY › SHIFT "
          + "FREQ on, shift says how many hertz the screen's frequencies, and the peaks, are moved from it.",
        readOnly: true, idempotent: true),
      Tool(
        name: "peaks", title: "Peaks",
        description: "The highest peaks of the live trace held over some seconds, each with its frequency (Hz) and "
          + "level (dBm), and how finely they're resolved. Only these seconds count, never peaks held before the "
          + "call. They come from the measured levels (from: data) when a program reads every sweep meanwhile, and "
          + "otherwise from the screen (from: screen). When some sweeps weren't read, unread says how many. "
          + "It may apply Settings › Recommended Setup first, unless reset is false.",
        properties: [
          "seconds": Self.number(
            "How long to hold them (10 by default, up to \(Int(R.peaksSeconds.upperBound))).",
            minimum: R.peaksSeconds.lowerBound, maximum: R.peaksSeconds.upperBound),
          "count": Self.integer(
            "How many (5 by default, at most \(R.count.upperBound)).", minimum: R.count.lowerBound,
            maximum: R.count.upperBound),
          "above_dbm": Self.number("Only peaks at or above this level (dBm)."),
          "image": Self.boolean(
            "Also returns a picture of the screen with these peaks labelled, held over the same seconds. The analyzer's "
              + "own green trace in it, Trace 2 in Max Decay, can still show signals from before the call."),
          "label_overflow": Self.labelOverflowOption("picture"),
          "theme": Self.themeOption("picture"),
          "reset": Self.resetOption,
        ].merging(Self.ruleOptions) { a, _ in a }, readOnly: true),
      Tool(
        name: "record", title: "Record a GIF",
        description: "Records the analyzer's screen as a GIF in the server's folder. Returns the file, a still of the "
          + "last frame and every peak it held, and reports progress while recording. While \(Edition.name)'s window "
          + "holds peaks, the recording starts with them, so its list can have peaks from before it began. Each "
          + "peak's first and at say when it came. Call clear_peaks just before to start with none"
          + (limits.readOnly
            ? ". " : ", or use clean_start to also clear the analyzer's own held traces, such as its green Trace 2. ")
          + "It may apply Settings › Recommended Setup first, unless reset is false.",
        properties: Self.gifOptions.merging(
          ["seconds": Self.number("How long to record, in seconds (at least 1).", minimum: 1)], uniquingKeysWith: { a, _ in a }
        ).merging(limits.readOnly ? [:] : Self.cleanStartOptions) { a, _ in a }, required: ["seconds"]),
      Tool(
        name: "record_start", title: "Start recording",
        description: "Starts recording a GIF until record_stop. Returns its id and file. Like record, it starts with "
          + "the peaks \(Edition.name)'s window holds, unless clear_peaks comes just before"
          + (limits.readOnly ? ". " : " or clean_start is true. ")
          + "It may apply Settings › Recommended Setup first, unless reset is false.",
        properties: Self.gifOptions.merging(
          ["id": Self.string("A name for the recording. One is made up if not given.")], uniquingKeysWith: { a, _ in a }
        ).merging(limits.readOnly ? [:] : Self.cleanStartOptions) { a, _ in a }),
      Tool(
        name: "record_stop", title: "Stop recording",
        description: "Stops a recording and makes its GIF. Returns the file, a still (and keyframes if asked) and every "
          + "peak it held.",
        properties: [
          "id": Self.string("The recording's id, from record_start."),
          "keyframes": Self.integer("Extra stills from across the recording, besides the last frame (0 to 4).", minimum: 0, maximum: 4),
        ], required: ["id"]),
      Tool(
        name: "capture_last", title: "Save the last seconds",
        description: "Saves the seconds \(Edition.name)'s window kept as a GIF, all of them or the last ones asked for, "
          + "with a still and the peak list.",
        properties: [
          "seconds": Self.number(
            "How many of the kept seconds (\(R.said(R.captureSeconds))).", minimum: R.captureSeconds.lowerBound,
            maximum: R.captureSeconds.upperBound),
          "theme": Self.themeOption("GIF"),
        ].merging(Self.ruleOptions) { a, _ in a }),
      Tool(
        name: "clear_peaks", title: "Clear the peaks",
        description: "Clears the session's held peaks now, including its recordings' peaks or one recording's by id, "
          + "and starts holding them again. The session's next recording then starts with no peaks, not the window's.",
        properties: ["id": Self.string("Clears only this recording's peaks.")]),
      Tool(
        name: "set_purpose", title: "Set the purpose",
        description: "Says what this session is doing. \(Edition.name)'s window shows it, and a GIF's caption can too.",
        properties: ["text": Self.string("A few words, such as \"step 2 of 5: 915 MHz\".")], required: ["text"]),
      Tool(
        name: "read_sweeps", title: "Read sweeps",
        description: "Reads each sweep's levels (data 2, the live trace) between sweeps. Returns when each sweep "
          + "began and ended, its highest level, up to 5 peaks found in that sweep's own levels, and the levels when "
          + "asked. Nothing is held from one sweep to the next. For peaks held over time, use peaks. "
          + "It may apply Settings › Recommended Setup first, unless reset is false.",
        properties: [
          "sweeps": Self.integer("How many (1 to 20, 1 by default).", minimum: 1, maximum: 20),
          "reset": Self.resetOption,
          "levels": Self.boolean("Also returns each sweep's levels (dBm, one per point)."),
        ].merging(Self.ruleOptions) { a, _ in a }),
      Tool(
        name: "mark", title: "Mark the moment",
        description: "Notes the moment in this session's running recordings (from record_start). The result of "
          + "record_stop lists the marks, and the GIF's comment includes them.",
        properties: ["text": Self.string("What happened, such as \"switched to antenna B\".")], required: ["text"]),
    ]
    if !limits.readOnly {
      list += [
        Tool(
          name: "set_span", title: "Set the span",
          description: "Sets the span the analyzer sweeps (start and stop in hertz). Returns the span after and before "
            + "the change.",
          properties: ["start": Self.integer("Start, in hertz.", minimum: 0), "stop": Self.integer("Stop, in hertz.", minimum: 1)],
          required: ["start", "stop"]),
        Tool(
          name: "escape", title: "Return to the main screen",
          description: "Closes a number keypad, a menu, the SD card's file browser, the keyboard for a name or the "
            + "Version screen on the analyzer. An open keypad makes the analyzer refuse commands."),
      ]
      if limits.allowSend {
        list.append(
          Tool(
            name: "send", title: "Console commands",
            description: "Sends console commands to the analyzer in order, as typed there, and returns each reply and "
              + "its times. Stops at a command the analyzer refuses. Only reads and measurement settings are allowed: "
              + Self.sendable.sorted().joined(separator: ", ") + ". leveloffset and correction can only be read. "
              + "pause, or waitscan in the same call as a setting, leaves the analyzer paused until the session ends.",
            properties: [
              "commands": ["type": "array", "items": ["type": "string"], "minItems": 1, "maxItems": 50,
                           "description": "The commands, such as \"sweep\" and \"data 2\"."],
              "wait_seconds": Self.number(
                "How long to wait while the person keeps the analyzer or another program holds it (30 s by default).",
                minimum: 0),
            ], required: ["commands"], destructive: true))
      }
      if limits.allowHold {
        list.append(
          Tool(
            name: "hold", title: "Hold the analyzer",
            description: "Holds the analyzer so no other program can change it, or releases it. The hold ends after "
              + "10 minutes without a tool call, or when the person asks for the analyzer back, at once between "
              + "calls or when the current call ends.",
            properties: [
              "hold": Self.boolean("True to hold it, false to release it."),
              "wait_seconds": Self.number("How long to wait for it (30 s by default).", minimum: 0),
            ], required: ["hold"]))
      }
    }
    return list
  }

  /// A tool called: its result (content, structuredContent, isError), as the protocol version agreed has it. Logged
  /// with the client's name, its arguments and how it went.
  func call(_ name: String, _ arguments: [String: Any], progress: Any?, cancelled: @escaping () -> Bool) -> [String: Any] {
    let who = lock.locked { () -> String in
      callsRunning += 1
      lastCall = Date()
      return client
    }
    defer {
      lock.locked {
        callsRunning -= 1
        lastCall = Date()
      }
    }
    var result: [String: Any]
    if let tool = tools.first(where: { $0.name == name }) {
      var arguments = arguments
      var refused: String?
      switch Self.readOnlyArguments(arguments, for: name, readOnly: limits.readOnly) {
      case .success(let left): arguments = left
      case .failure(let problem): refused = problem.message
      }
      if let problem = refused ?? Self.problem(with: arguments, for: tool) {
        result = error(problem, code: "usage")
      } else {
        // The analyzer asked for back and not let go yet: before this call, not after it.
        if lock.locked({ holdWanted && holding }) { letGo(Self.letGoForPerson) }
        result = callTool(name, arguments, progress: progress, cancelled: cancelled)
        // Asked for back during this call: let go at its end.
        if lock.locked({ holdWanted && holding }) { letGo(Self.letGoForPerson) }
      }
    } else {
      result = error(
        "No tool \(name) here." + (["send", "hold"].contains(name) ? " It wasn't allowed when this server was added." : ""),
        code: "usage")
    }
    let said = lock.locked { () -> [String] in
      defer { notes.removeAll() }
      return notes
    }
    if !said.isEmpty {
      var content = result["content"] as? [[String: Any]] ?? []
      content.append(["type": "text", "text": "Meanwhile: " + said.joined(separator: " ")])
      result["content"] = content
      if var structured = result["structuredContent"] as? [String: Any] {
        structured["notes"] = (structured["notes"] as? [String] ?? []) + said  // the reply's own notes first
        result["structuredContent"] = structured
      }
    }
    let failed = result["isError"] as? Bool == true
    let code = (result["structuredContent"] as? [String: Any])?["code"] as? String
    let outcome = failed ? "failed" + (code.map { " (\($0))" } ?? "") : "ok"
    Self.log.notice(
      "\(who, privacy: .public) called \(name, privacy: .public) \(Self.logged(arguments), privacy: .public): \(outcome, privacy: .public)"
    )
    return shaped(result)
  }

  static let letGoForPerson = "The person asked for the tinySA back, so this session let go of its hold."

  /// Arguments as the Mac's log shows them: compact JSON, cut short past 500 characters.
  static func logged(_ arguments: [String: Any]) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: arguments, options: [.sortedKeys, .withoutEscapingSlashes])
    else { return "{}" }
    let text = String(decoding: data, as: UTF8.self)
    return text.count > 500 ? String(text.prefix(500)) + "…" : text
  }

  /// A result as the protocol version agreed has it: before 2025-06-18, no `structuredContent` and no resource links
  /// (the GIF's file named in the text instead).
  func shaped(_ result: [String: Any]) -> [String: Any] {
    guard lock.locked({ protocolVersion }) < "2025-06-18" else { return result }
    var result = result
    result.removeValue(forKey: "structuredContent")
    if let content = result["content"] as? [[String: Any]] {
      result["content"] = content.map { item -> [String: Any] in
        guard item["type"] as? String == "resource_link" else { return item }
        let file = (item["uri"] as? String).flatMap(URL.init(string:))?.path ?? ""
        return ["type": "text", "text": "The GIF: \(file)"]
      }
    }
    return result
  }

  /// The hold let go of, once (the analyzer asked for back, or 10 minutes without a tool call): said in the next
  /// result and as a log message.
  private func letGo(_ why: String) {
    let held = lock.locked { () -> Bool in
      defer {
        holding = false
        holdWanted = false
      }
      return holding
    }
    guard held else { return }
    var request = ControlRequest(command: "hold")
    request.hold = false
    _ = ask(request, cancelled: { false })
    lock.locked { notes.append(why) }
    say(why, level: "notice")
  }

  /// Whether a JSON value is true or false (an NSNumber holding 1 also casts to Bool in Swift: only CFBoolean is one).
  static func isBoolean(_ value: Any) -> Bool {
    guard let number = value as? NSNumber else { return false }
    return CFGetTypeID(number) == CFBooleanGetTypeID()
  }

  /// Arguments the tool doesn't take, or of the wrong kind: named.
  static func problem(with arguments: [String: Any], for tool: Tool) -> String? {
    for key in arguments.keys.sorted() where tool.properties[key] == nil { return "\(key): \(tool.name) doesn't take it" }
    for key in tool.required where arguments[key] == nil { return "\(key): needed" }
    for (key, value) in arguments {
      guard let schema = tool.properties[key], let kind = schema["type"] as? String else { continue }
      let fits: Bool
      switch kind {
      case "boolean": fits = isBoolean(value)
      case "integer":  // 2.0 is a whole number too, as JSON Schema has it; 1.5 isn't
        let number = isBoolean(value) ? nil : (value as? NSNumber)?.doubleValue
        fits = number.map { $0.isFinite && $0.rounded() == $0 } ?? false
      case "number": fits = value is NSNumber && !isBoolean(value)
      case "string": fits = value is String
      case "array": fits = value is [String]
      default: fits = true
      }
      let said = ["boolean": "true or false", "integer": "a whole number", "number": "a number", "string": "text",
                  "array": "a list of text"]
      if !fits { return "\(key): should be \(said[kind] ?? kind)" }
      if let choices = schema["enum"] as? [String], let text = value as? String, !choices.contains(text) {
        return "\(key): " + choices.dropLast().joined(separator: ", ") + " or " + (choices.last ?? "")
      }
      if let list = value as? [Any] {
        if let least = schema["minItems"] as? Int, list.count < least { return "\(key): at least \(least)" }
        if let most = schema["maxItems"] as? Int, list.count > most { return "\(key): at most \(most)" }
      }
      if let number = value as? NSNumber, !isBoolean(value) {
        if let minimum = schema["minimum"] as? Double, number.doubleValue < minimum { return "\(key): at least \(minimum)" }
        if let minimum = schema["minimum"] as? Int, number.doubleValue < Double(minimum) { return "\(key): at least \(minimum)" }
        if let maximum = schema["maximum"] as? Double, number.doubleValue > maximum { return "\(key): at most \(maximum)" }
        if let maximum = schema["maximum"] as? Int, number.doubleValue > Double(maximum) { return "\(key): at most \(maximum)" }
      }
    }
    return nil
  }

  private func callTool(_ name: String, _ arguments: [String: Any], progress: Any?, cancelled: @escaping () -> Bool)
    -> [String: Any]
  {
    func number(_ key: String) -> Double? { (arguments[key] as? NSNumber)?.doubleValue }
    func int(_ key: String) -> Int? { (arguments[key] as? NSNumber)?.intValue }
    func bool(_ key: String) -> Bool? { arguments[key].flatMap { Self.isBoolean($0) ? ($0 as? Bool) : nil } }
    func rule(_ request: inout ControlRequest) {
      request.minHeight = number("min_height_db")
      request.relativeHeight = number("relative_height_percent")
    }
    func gif(_ request: inout ControlRequest) {
      rule(&request)
      request.speed = number("speed")
      request.fps = int("fps")
      request.minPlaying = number("min_playing")
      request.peaks = bool("peaks")
      request.labelOverflow = bool("label_overflow")
      request.theme = arguments["theme"] as? String
      request.reset = bool("reset")
      request.cleanStart = bool("clean_start")
      request.quietFor = number("quiet_for")
      request.quietBelow = number("quiet_below_dbm")
      request.quietWait = number("quiet_wait")
      if let text = arguments["caption"] as? String, !text.isEmpty { request.caption = text }
      if bool("caption_purpose") == true { request.caption = "purpose" }
    }
    switch name {
    case "status":
      let reply = statusReply()
      guard reply.ok else { return failed(reply) }  // open, but it didn't answer
      var text = CommandLineTool.describe(reply, command: "status")
      if reply.app != true {  // this server never takes the analyzer itself: it opens the app
        text = "\(Edition.name) isn't open. Tools that need the analyzer open it without taking the focus.\n"
          + text.split(separator: "\n").dropFirst().joined(separator: "\n")
      }
      return result(reply, text: text)
    case "screenshot":
      let file = newFile("screenshot", "png")
      var request = ControlRequest(command: "screenshot", output: file.path, scale: int("scale") ?? 2)
      request.peaks = bool("peaks") ?? true
      request.labelOverflow = bool("label_overflow")
      request.theme = arguments["theme"] as? String
      request.reset = bool("reset")
      rule(&request)
      let reply = withProgress(progress, total: nil, every: 2) { ask(request, cancelled: cancelled) }
      guard reply.ok else { return failed(reply) }
      var out = result(reply, text: "The screen at \(Self.time(reply.t0)): \(file.path)", images: [file])
      if let span = reply.sweep { out = adding(["span": Self.flat(span)], to: out) }
      return out
    case "get_span":
      let reply = ask(ControlRequest(command: "sweep"), cancelled: cancelled)
      guard reply.ok, let span = reply.sweep else { return failed(reply) }
      var text = "Sweeping \(span.label)" + (span.points.map { ", \($0) points" } ?? "")
      var flat = Self.flat(span)
      if let shift = reply.shift {
        text += ". " + AnalyzerSetup.shiftNote(shift, swept: span)
        flat["shift"] = shift
      }
      return adding(flat, to: result(reply, text: text))
    case "set_span":
      guard let start = int("start"), let stop = int("stop") else { return error("start and stop: needed", code: "usage") }
      let reply = ask(ControlRequest(command: "sweep", start: Int64(start), stop: Int64(stop)), cancelled: cancelled)
      guard reply.ok else { return failed(reply) }
      return result(reply, text: CommandLineTool.describe(reply, command: "sweep"))
    case "peaks":
      let seconds = number("seconds") ?? 10
      let above = number("above_dbm")
      var request = ControlRequest(command: "peaks", seconds: seconds)
      request.count = int("count") ?? 5
      request.reset = bool("reset")
      request.above = above
      rule(&request)
      // The picture is the app's: the screen labelled with these peaks, held over the same seconds, not a screenshot
      // with the window's hold.
      let picture = bool("image") == true ? newFile("peaks", "png") : nil
      if let picture {
        request.output = picture.path
        request.scale = 2
        request.labelOverflow = bool("label_overflow")
        request.theme = arguments["theme"] as? String
      }
      var reply = withProgress(progress, total: seconds, every: 1) { ask(request, cancelled: cancelled) }
      if !reply.ok, reply.code == ControlReply.Code.usage.rawValue, reply.error?.contains("doesn't go with peaks") == true {
        // An app from before 1.6.2, still open after an update, takes neither: asked again without them (it refuses
        // before its seconds start), with no picture.
        request.above = nil
        request.output = nil
        request.scale = nil
        request.labelOverflow = nil
        request.theme = nil
        reply = withProgress(progress, total: seconds, every: 1) { ask(request, cancelled: cancelled) }
      }
      guard reply.ok else { return failed(reply) }
      if let above { reply.peaks = reply.peaks?.filter { $0.level >= above } }  // as the app does
      let images = [picture].compactMap { $0 }.filter { FileManager.default.fileExists(atPath: $0.path) }
      let text = CommandLineTool.describe(reply, command: "peaks", only: above.map { "at or above \($0) dBm" })
      return result(reply, text: text, images: images)
    case "record":
      let seconds = number("seconds") ?? 10
      let quietWait = bool("clean_start") == true ? (number("quiet_wait") ?? QuietSpell.longest) : 0
      lock.locked { recordingUntil = max(recordingUntil, Date().addingTimeInterval(seconds + quietWait + 120)) }
      let file = newFile("recording", "gif")
      var request = ControlRequest(command: "record", seconds: seconds, output: file.path)
      gif(&request)
      let reply = withProgress(progress, total: seconds, every: 1) { ask(request, cancelled: cancelled) }
      guard reply.ok else { return failed(reply) }
      return result(reply, text: CommandLineTool.describe(reply, command: "record"), images: stills(file, keyframes: 0), gif: file)
    case "record_start":
      var request = ControlRequest(command: "record-start", output: newFile("recording", "gif").path)
      request.id = arguments["id"] as? String
      gif(&request)
      let reply = ask(request, cancelled: cancelled)
      guard reply.ok else { return failed(reply) }
      let started = "Recording \(reply.id ?? "") to \(reply.file ?? ""). Stop it with record_stop."
      let notes = (reply.notes ?? []).map { "\nNote: \($0)" }.joined()
      return result(
        reply, text: started + (CommandLineTool.cleanStartText(reply).map { "\n" + $0 } ?? "") + notes)
    case "record_stop":
      var request = ControlRequest(command: "record-stop")
      request.id = arguments["id"] as? String
      let reply = withProgress(progress, total: nil, every: 2) { ask(request, cancelled: cancelled) }
      guard reply.ok, let file = reply.file.map(URL.init(fileURLWithPath:)) else { return failed(reply) }
      return result(
        reply, text: CommandLineTool.describe(reply, command: "record"),
        images: stills(file, keyframes: int("keyframes") ?? 0), gif: file)
    case "capture_last":
      let file = newFile("capture", "gif")
      var request = ControlRequest(command: "capture", seconds: number("seconds"), output: file.path)
      request.theme = arguments["theme"] as? String
      rule(&request)
      let reply = withProgress(progress, total: nil, every: 2) { ask(request, cancelled: cancelled) }
      guard reply.ok else { return failed(reply) }
      return result(reply, text: CommandLineTool.describe(reply, command: "capture"), images: stills(file, keyframes: 0), gif: file)
    case "clear_peaks":
      var request = ControlRequest(command: "clear-peaks")
      request.id = arguments["id"] as? String
      let reply = ask(request, cancelled: cancelled)
      guard reply.ok else { return failed(reply) }
      return result(reply, text: "Peaks cleared at \(Self.time(reply.t))")
    case "set_purpose":
      var request = ControlRequest(command: "purpose")
      request.purpose = arguments["text"] as? String
      let reply = ask(request, cancelled: cancelled)
      guard reply.ok else { return failed(reply) }
      return result(reply, text: "The window shows what this session is doing.")
    case "mark":
      var request = ControlRequest(command: "mark")
      request.text = arguments["text"] as? String
      let reply = ask(request, cancelled: cancelled)
      guard reply.ok else { return failed(reply) }
      return result(reply, text: reply.note ?? "Marked.")
    case "escape":
      let reply = ask(ControlRequest(command: "escape"), cancelled: cancelled)
      guard reply.ok else { return failed(reply) }
      return result(reply, text: reply.note ?? "Back on the main screen.")
    case "send":
      let commands = arguments["commands"] as? [String] ?? []
      if let refusal = commands.lazy.compactMap(Self.refusal).first { return error(refusal, code: "refused") }
      var request = ControlRequest(command: "send", lines: commands)
      request.wait = number("wait_seconds")
      let reply = withProgress(progress, total: nil, every: 2) { ask(request, cancelled: cancelled) }
      var structured = (try? JSONSerialization.jsonObject(with: Data(reply.line().utf8))) as? [String: Any] ?? [:]
      if !reply.ok {
        structured["stopped"] = ["command": reply.command ?? "", "code": reply.code ?? "failed", "error": reply.error ?? ""]
      }
      let text = CommandLineTool.describe(reply, command: "send") + (reply.ok ? "" : "\nStopped: [\(reply.code ?? "failed")] \(reply.error ?? "")")
      return ["content": [["type": "text", "text": text]], "structuredContent": structured, "isError": !reply.ok && (reply.replies ?? []).isEmpty]
    case "hold":
      var request = ControlRequest(command: "hold")
      request.hold = bool("hold") ?? true
      request.wait = number("wait_seconds")
      let reply = withProgress(progress, total: nil, every: 2) { ask(request, cancelled: cancelled) }
      guard reply.ok else {
        // Not held: who it waited for (the person keeping it, or the program holding it).
        var fields: [String: Any] = ["holding": false]
        if let waitedFor = reply.code == ControlReply.Code.held.rawValue ? "the person" : reply.holder?.name {
          fields["waiting_for"] = waitedFor
        }
        return adding(fields, to: failed(reply))
      }
      lock.locked {
        holding = reply.holding == true
        if !holding { holdWanted = false }
      }
      if holding { startHoldWatch() }
      return result(reply, text: reply.holding == true ? "Holding the tinySA" : "Not holding the tinySA")
    case "read_sweeps":
      let count = int("sweeps") ?? 1
      var request = ControlRequest(command: "trace")
      request.sweeps = count
      request.reset = bool("reset")
      let ref = "mcp-\(UUID().uuidString.prefix(8))"
      request.ref = ref
      lock.locked { sweepEvents[ref] = [] }
      defer { lock.locked { _ = sweepEvents.removeValue(forKey: ref) } }
      let started = ask(request, cancelled: cancelled)
      guard started.ok else { return failed(started) }
      // (A stream that fails before its first sweep ends with why: its code, said at once below.)
      // Its sweeps come as the session's events: waited for, the progress told.
      let deadline = Date().addingTimeInterval(Double(count) * 10 + 30)
      var sweeps: [ControlReply] = []
      var ended: ControlReply?
      while Date() < deadline, ended == nil, !cancelled() {
        let got = lock.locked { sweepEvents[ref] ?? [] }
        sweeps = got.filter { $0.event == "sweep" }
        ended = got.first { $0.event == "sweeps.ended" }
        if let progress { notifyProgress(progress, Double(sweeps.count), total: Double(count)) }
        Thread.sleep(forTimeInterval: 0.1)
      }
      if cancelled() {
        var stop = ControlRequest(command: "trace")
        stop.follow = false
        _ = ask(stop, cancelled: { false })
      }
      if sweeps.isEmpty, let ended, let code = ended.code {
        return error(ended.note ?? "Couldn't read any sweep.", code: code)  // a keypad open, say: at once, with why
      }
      let levels = bool("levels") == true
      let span = sweeps.last?.sweep
      var asked = ControlRequest(command: "trace")
      rule(&asked)
      let peakRule = asked.rule(over: Preferences.peakRule())
      let listed: [[String: Any]] = sweeps.map { sweep in
        var one: [String: Any] = ["n": sweep.n ?? 0, "t0": sweep.t0 ?? 0, "t1": sweep.t1 ?? 0]
        // Read from its picture, its read held back while the Mac was behind the drawing: coarser levels.
        if sweep.source == "screen" { one["source"] = "screen" }
        let own = sweep.sweep ?? span
        if let values = sweep.levels, let top = values.indices.max(by: { values[$0] < values[$1] }) {
          var max: [String: Any] = ["level": values[top]]
          if let frequency = Self.frequency(of: top, in: own, points: values.count) { max["frequency"] = frequency }
          one["max"] = max
          if levels { one["levels"] = values }
        }
        // The sweep's own peaks, never held from the sweeps before (the app's stream holds them: not asked for here).
        one["peaks"] = sweep.levels.map { Self.peaks(in: $0, span: own, rule: peakRule) } ?? []
        return one
      }
      var structured: [String: Any] = ["sweeps": listed, "missed": ended?.missed ?? 0, "from": "data"]
      if let unread = ended?.unread, unread > 0 { structured["unread"] = unread }
      if let span { structured.merge(Self.flat(span)) { a, _ in a } }
      if let note = ended?.note { structured["note"] = note }
      let text =
        "\(sweeps.count) sweep\(sweeps.count == 1 ? "" : "s") read"
        + (span.map { " (\($0.label))" } ?? "")
        + listed.compactMap { one in
          guard let max = one["max"] as? [String: Any], let level = max["level"] as? Double else { return nil }
          return String(format: "\n%d: highest %.1f dBm", one["n"] as? Int ?? 0, PeakHold.unsignedZero(level, decimals: 1))
            + ((max["frequency"] as? Int64).map { String(format: " at %.3f MHz", Double($0) / 1e6) } ?? "")
            + (one["source"] as? String == "screen" ? " (from the screen)" : "")
        }.joined()
      return ["content": [["type": "text", "text": text]], "structuredContent": structured, "isError": sweeps.isEmpty]
    default:
      return error("No tool \(name)", code: "usage")
    }
  }

  /// A span as the tools give it: start and stop in hertz, and its points when known.
  static func flat(_ span: SweepRange) -> [String: Any] {
    var flat: [String: Any] = ["start": span.start, "stop": span.stop]
    if let points = span.points { flat["points"] = points }
    return flat
  }

  /// A result with more in its structured content.
  private func adding(_ fields: [String: Any], to result: [String: Any]) -> [String: Any] {
    var result = result
    var structured = result["structuredContent"] as? [String: Any] ?? [:]
    structured.merge(fields) { _, new in new }
    result["structuredContent"] = structured
    return result
  }

  /// A sweep's own peaks, highest first, at most `count`: found in its levels by the screen's rules (`LevelHold.peaks`,
  /// `rule`), each with its level to 0.01 dB, as the analyzer gives it, and its frequency when the span is known.
  static func peaks(
    in levels: [Double], span: SweepRange?, count: Int = 5, rule: PeakRule = .standard
  ) -> [[String: Any]] {
    LevelHold.peaks(in: levels, count: count, rule: rule).map { point in
      var peak: [String: Any] = ["level": PeakHold.unsignedZero((levels[point] * 100).rounded() / 100, decimals: 2)]
      if let frequency = frequency(of: point, in: span, points: levels.count) { peak["frequency"] = frequency }
      return peak
    }
  }

  static func frequency(of point: Int, in span: SweepRange?, points: Int) -> Int64? {
    guard let span else { return nil }
    guard points > 1 else { return span.start }
    return span.start + Int64((Double(span.stop - span.start) * Double(point) / Double(points - 1)).rounded())
  }

  static func time(_ seconds: Double?) -> String {
    guard let seconds else { return "now" }
    let clock = DateFormatter()
    clock.dateFormat = "HH:mm:ss"
    return clock.string(from: Date(timeIntervalSince1970: seconds))
  }

  // MARK: Results

  private func result(_ reply: ControlReply, text: String, images: [URL] = [], gif: URL? = nil) -> [String: Any] {
    var content: [[String: Any]] = [["type": "text", "text": text]]
    for image in images {
      guard let png = try? Data(contentsOf: image), png.count <= 8 << 20 else { continue }
      content.append(["type": "image", "data": png.base64EncodedString(), "mimeType": "image/png"])
    }
    if let gif {
      content.append([
        "type": "resource_link", "uri": gif.absoluteString, "name": gif.lastPathComponent, "mimeType": "image/gif",
        "description": "The recorded GIF, in the server's folder",
      ])
    }
    let structured = (try? JSONSerialization.jsonObject(with: Data(reply.line().utf8))) as? [String: Any] ?? [:]
    return ["content": content, "structuredContent": structured, "isError": false]
  }

  private func failed(_ reply: ControlReply) -> [String: Any] {
    var structured = (try? JSONSerialization.jsonObject(with: Data(reply.line().utf8))) as? [String: Any] ?? [:]
    structured["ok"] = false
    let retry = reply.code.flatMap(ControlReply.Code.init(rawValue:))?.retryable == true ? " (try again later)" : ""
    return [
      "content": [["type": "text", "text": "[\(reply.code ?? "failed")] \(reply.error ?? "Failed")\(retry)"]],
      "structuredContent": structured, "isError": true,
    ]
  }

  private func error(_ message: String, code: String) -> [String: Any] {
    failed(.failure(message, code: ControlReply.Code(rawValue: code) ?? .failed))
  }

  /// A file of the server's own: in its folder, named for what it holds and when, never one already there.
  private func newFile(_ kind: String, _ type: String) -> URL {
    try? FileManager.default.createDirectory(at: limits.saveTo, withIntermediateDirectories: true)
    let stamp = DateFormatter()
    stamp.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
    let base = "\(kind) \(stamp.string(from: Date()))"
    var file = limits.saveTo.appendingPathComponent("\(base).\(type)")
    var n = 2
    while FileManager.default.fileExists(atPath: file.path) {
      file = limits.saveTo.appendingPathComponent("\(base) \(n).\(type)")
      n += 1
    }
    return file
  }

  /// Stills of a GIF, as PNG files beside it: its last frame, and `keyframes` from through it before that.
  private func stills(_ gif: URL, keyframes: Int) -> [URL] {
    guard let source = CGImageSourceCreateWithURL(gif as CFURL, nil) else { return [] }
    let count = CGImageSourceGetCount(source)
    guard count > 0 else { return [] }
    var frames = (1...max(keyframes, 0) + 1).map { k in
      keyframes == 0 ? count - 1 : min(count - 1, (count - 1) * k / (keyframes + 1))
    }
    if keyframes > 0 { frames = Array(Set(frames + [count - 1])).sorted() }
    return frames.compactMap { index in
      guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { return nil }
      let file = Self.unused(gif.deletingPathExtension().appendingPathExtension(frames.count == 1 ? "png" : "\(index).png"))
      guard let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)
      else { return nil }
      CGImageDestinationAddImage(destination, image, nil)
      return CGImageDestinationFinalize(destination) ? file : nil
    }
  }

  /// A file of this name, or with a number added to it: never one already there.
  static func unused(_ file: URL) -> URL {
    var candidate = file
    var n = 2
    while FileManager.default.fileExists(atPath: candidate.path) {
      let base = file.deletingPathExtension().lastPathComponent
      candidate = file.deletingLastPathComponent().appendingPathComponent("\(base) \(n).\(file.pathExtension)")
      n += 1
    }
    return candidate
  }

  private func notifyProgress(_ token: Any, _ done: Double, total: Double?) {
    var params: [String: Any] = ["progressToken": token, "progress": done]
    if let total { params["total"] = total }
    write(["jsonrpc": "2.0", "method": "notifications/progress", "params": params])
  }

  /// `work`, with progress told every `every` seconds meanwhile (when the client asked for it): seconds of `total`, or
  /// with no total the seconds gone by (the work's length unknown: labels waited for, a GIF made, a wait for the
  /// analyzer).
  private func withProgress(_ token: Any?, total: Double?, every: TimeInterval, _ work: () -> ControlReply) -> ControlReply {
    guard let token else { return work() }
    let done = Flag()
    let started = Date()
    Thread { [self] in
      while !done.isSet {
        Thread.sleep(forTimeInterval: every)
        let gone = Date().timeIntervalSince(started)
        if !done.isSet { notifyProgress(token, total.map { min(gone, $0) } ?? gone, total: total) }
      }
    }.start()
    defer { done.set() }
    return work()
  }

  // MARK: The session

  /// The open app's status, waited for as any other request is (a busy Mac answers late), or what can be known without
  /// it when it isn't open. An app that's open and doesn't answer gives a failure that says so: up to 1.7 an answer
  /// over 5 s late was taken for the app not being open.
  private func statusReply() -> ControlReply {
    let request = ControlRequest(command: "status")
    if let reply = try? ControlClient.send(request, timeout: CommandLineTool.answerTime(request)) { return reply }
    // The app not open: what can be known without opening the analyzer (its USB port stays as it is).
    let automation = Automation(session: Session(), isApp: false, version: CommandLineTool.version, build: CommandLineTool.build)
    return automation.handle(ControlRequest(command: "status"))
  }

  /// A request in the server's session, through the open app (opened first, without the focus, when it isn't).
  func ask(_ request: ControlRequest, cancelled: @escaping () -> Bool) -> ControlReply {
    switch openSession() {
    case .failure(let reply): return reply
    case .success(let id):
      var request = request
      request.session = id
      request.name = lock.locked { client }
      if request.wait == nil { request.wait = Self.patience }  // the person keeping it: held after that, not a hang
      do {
        return try ControlClient.send(request, timeout: CommandLineTool.answerTime(request), cancelled: cancelled)
          ?? .failure("\(Edition.name) closed before answering.", code: .unanswered)
      } catch {
        return .failure("Couldn't read \(Edition.name)'s answer. \(error.localizedDescription)", code: .unanswered)
      }
    }
  }

  private let opening = NSLock()

  /// The server's session in the open app: made the first time it's needed (the app opened, without the focus).
  private func openSession() -> Result<String, ControlReply> {
    opening.lock()
    defer { opening.unlock() }
    if let id = lock.locked({ sessionID }), lock.locked({ link?.endedByApp }) != true { return .success(id) }
    // Opened without the focus when it's closed, after the person quit it too: the result's notes say so then.
    switch openWindow() {
    case .failure(let failure): return .failure(.failure(failure.message, code: .unavailable))
    case .success(let openedHere):
      // Opened here after a quit: said. Still closing, or opened by the person meanwhile: known once it answers.
      let reopened = lock.locked { () -> Bool in
        guard openedHere, appQuit else { return false }
        appQuit = false
        notes.append(Self.openedAgain)
        return true
      }
      if reopened { say(Self.openedAgain) }
    }
    let name = lock.locked { client }
    var opening = ControlRequest(command: "session", name: name)
    opening.pid = getpid()
    do {
      guard
        let (first, connection) = try ControlClient.openSession(
          opening, timeout: 30, event: { [weak self] event in self?.heard(event) })
      else { return .failure(.failure("\(Edition.name) isn't open.", code: .unavailable)) }
      guard first.ok, let id = first.session else { return .failure(first) }
      lock.locked {
        sessionID = id
        link = connection
        appQuit = false  // open again, by this call or by the person
      }
      if first.app == true, let appVersion = first.version,
        let warning = VersionInfo.mismatch(
          app: VersionInfo(version: appVersion, build: first.build),
          cli: VersionInfo(version: CommandLineTool.version, build: CommandLineTool.build))
      {
        lock.locked { notes.append(warning) }
        say(warning, level: "warning")
      }
      say("Opened the \(Edition.name) session for \(name) \(first.app == true ? "through its window" : "without the app").")
      return .success(id)
    } catch {
      return .failure(.failure("Couldn't read \(Edition.name)'s answer. \(error.localizedDescription)", code: .unanswered))
    }
  }

  /// An event in the session: the person asking for the analyzer back (let go at the end of the call), a stream's
  /// sweeps (for read_sweeps), the rest told to the client and noted for the next result.
  func heard(_ event: ControlReply) {
    let name = event.event ?? ""
    if let ref = event.ref, name == "sweep" || name == "sweeps.ended" {
      lock.locked { sweepEvents[ref]?.append(event) }
      return
    }
    if name.hasPrefix("peak.") || name == "peaks.changed" { return }
    var text = event.note ?? name
    switch name {
    case "hold.wanted":
      let idle = lock.locked { () -> Bool in
        holdWanted = true
        return holding && callsRunning == 0
      }
      if idle {
        // No call running (the agent may not call again for a while): let go now.
        Thread { [self] in letGo(Self.letGoForPerson) }.start()
        text = "The person or a program wants the tinySA back, so this session is letting go of it now."
      } else {
        text = "The person or a program wants the tinySA back, so this session lets go when the current call ends."
      }
    case "hold.ended":
      lock.locked {
        holding = false
        holdWanted = false
      }
    case "session.closed":
      lock.locked {
        sessionID = nil
        link = nil
        holding = false
        if event.reason == "app-quit" { appQuit = true }  // the person quit it: said when a call opens it again
      }
    default: break
    }
    lock.locked { notes.append(text) }
    say(text, level: ["analyzer.gone", "hold.wanted", "hold.ended", "session.closed"].contains(name) ? "warning" : "info")
  }

  private var watching = false

  /// A hold let go of by itself after 10 minutes without a tool call.
  private func startHoldWatch() {
    guard lock.locked({ !watching }) else { return }
    lock.locked { watching = true }
    Thread { [self] in
      while lock.locked({ holding }) {
        Thread.sleep(forTimeInterval: 5)
        if lock.locked({ holding && callsRunning == 0 && Date().timeIntervalSince(lastCall) > 600 }) {
          letGo("This session let go of its hold after 10 minutes without a tool call.")
        }
      }
      lock.locked { watching = false }
    }.start()
  }

  /// The client gone: the session ended through its handshake (its recordings saved, its end commands sent).
  private func endSession() {
    guard let id = lock.locked({ sessionID }) else { return }
    var end = ControlRequest(command: "end")
    end.session = id
    _ = try? ControlClient.send(end, timeout: 60)
    lock.locked { link }?.end()
  }
}

extension NSLock {
  /// `body` under the lock.
  fileprivate func locked<T>(_ body: () throws -> T) rethrows -> T {
    lock()
    defer { unlock() }
    return try body()
  }
}
