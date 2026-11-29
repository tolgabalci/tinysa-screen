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
/// What the person allows, as they register it: `--read-only` (only tools that never change the analyzer),
/// `--allow-send` (console commands, from a list of safe ones), `--allow-hold` (holding the analyzer: let go by itself
/// after 10 minutes without a tool call, and at the end of a call once the window asked for it), `--save-to DIR` (where
/// its files go: never anywhere else, never over another file).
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
  /// paused analyzer itself).
  static let sendable: Set<String> = [
    "version", "info", "sweep", "frequencies", "data", "rbw", "attenuate", "ext_gain", "sweeptime", "marker", "trace",
    "vbat", "status", "waitscan", "pause", "calc", "lna", "spur", "avg", "leveloffset", "correction",
  ]
  /// Of those, the ones that only read when given no value.
  static let readOnlyAlone: Set<String> = ["leveloffset", "correction"]

  static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "mcp")

  let limits: Limits
  private let lock = NSLock()
  private var client = "an AI agent"
  private var sessionID: String?
  private var link: ControlClient.SessionConnection?
  private var holding = false
  private var holdWanted = false
  private var lastCall = Date()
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
      case "--read-only": limits.readOnly = true
      case "--allow-send": limits.allowSend = true
      case "--allow-hold": limits.allowHold = true
      case "--print-config": printConfig = true
      case "--save-to":
        guard let folder = args.popFirst() else { return CommandLineTool.fail("--save-to needs a folder") }
        limits.saveTo = URL(fileURLWithPath: CommandLineTool.absolute(folder))
      default:
        return CommandLineTool.fail(
          "Unknown option \"\(arg)\": mcp takes --read-only, --allow-send, --allow-hold, --save-to DIR, --print-config")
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
    // The client's input ended: the calls still running answered (it may still read), 10 s at most, the rest given
    // up; then the session ends.
    if inFlight.wait(timeout: .now() + 10) == .timedOut {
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

  func write(_ message: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes]) else { return }
    output.lock()
    FileHandle.standardOutput.write(data + Data("\n".utf8))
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
      reply(
        id ?? NSNull(),
        [
          "protocolVersion": asked.flatMap { versions.contains($0) ? $0 : nil } ?? versions[0],
          "capabilities": ["tools": ["listChanged": false], "resources": ["listChanged": false], "logging": [:]],
          "serverInfo": ["name": "tinysa-screen", "title": "tinySA Screen", "version": CommandLineTool.version],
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
            ["uri": "tinysa://screen", "name": "screen", "title": "The tinySA's screen now", "mimeType": "image/png"],
            ["uri": "tinysa://status", "name": "status", "title": "What tinySA Screen sees", "mimeType": "application/json"],
          ]
        ])
    case "resources/read":
      guard let id else { return }
      let uri = params["uri"] as? String ?? ""
      Thread { [self] in readResource(uri, id: id) }.start()
    default:
      if let id { fail(id, -32601, "No such method: \(method)") }
    }
  }

  private func readResource(_ uri: String, id: Any) {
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
        fail(id, -32603, answer.error ?? "The screen couldn't be read")
        return
      }
      reply(id, ["contents": [["uri": uri, "mimeType": "image/png", "blob": png.base64EncodedString()]]])
    default:
      fail(id, -32602, "No such resource: \(uri)")
    }
  }

  static func instructions(_ limits: Limits) -> String {
    var text =
      "tinySA Screen shows a tinySA spectrum analyzer's screen on the Mac and lets programs use the analyzer through "
      + "it. The person at its window comes first: they can keep the analyzer to themselves (your changes then wait, "
      + "or fail with held) or ask for it back (you let go). Read the screen with screenshot and peaks; the span with "
      + "get_span; every sweep's levels with read_sweeps. Record GIFs with record, or record_start and record_stop; "
      + "capture_last saves the seconds the app kept. Failures say why in a word (busy, held, keypad: try again later; "
      + "usage: the arguments)."
    if limits.readOnly { text += " This server is read-only: nothing that changes the analyzer." }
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
  static func string(_ description: String) -> [String: Any] { ["type": "string", "description": description] }

  static let gifOptions: [String: [String: Any]] = [
    "speed": number("Plays this many times faster than it happened (1 to 20; 1 by default).", minimum: 1, maximum: 20),
    "fps": integer("At most this many frames a second (1 to 10); every frame by default.", minimum: 1, maximum: 10),
    "min_playing": number("Plays at least this many seconds (slower than speed, if need be).", minimum: 0),
    "peaks": boolean("tinySA Screen's peaks held over the screen (true by default)."),
    "caption_purpose": boolean("A line under the screen saying the session's purpose (set_purpose) as it changes."),
  ]

  /// The tools this server offers, as its limits allow.
  var tools: [Tool] {
    var list = [
      Tool(
        name: "status", title: "Status",
        description: "What tinySA Screen sees: whether its window is open, the analyzer (model, firmware), the span as "
          + "last known, who holds the analyzer, programs waiting, the person keeping it or recording.",
        readOnly: true, idempotent: true),
      Tool(
        name: "screenshot", title: "Screenshot",
        description: "The analyzer's screen now, as a PNG image (tinySA Screen's peaks labelled on it unless peaks is "
          + "false).",
        properties: ["peaks": Self.boolean("Peaks labelled on it (true by default)."),
                     "scale": Self.integer("1: the screen's own size; 2: twice it (the default).", minimum: 1, maximum: 2)],
        readOnly: true),
      Tool(
        name: "get_span", title: "Get the span",
        description: "The span the analyzer sweeps: start and stop in hertz, and its points.",
        readOnly: true, idempotent: true),
      Tool(
        name: "peaks", title: "Peaks",
        description: "The highest peaks of the live trace held over some seconds, read from the screen: frequency (Hz) "
          + "and level (dBm) each, with how finely the screen resolves them.",
        properties: [
          "seconds": Self.number("How long to hold them (10 by default, up to 600).", minimum: 1, maximum: 600),
          "count": Self.integer("How many (5 by default, at most 9).", minimum: 1, maximum: 9),
          "above_dbm": Self.number("Only peaks above this level."),
          "image": Self.boolean("Also a screenshot with them labelled."),
        ], readOnly: true),
      Tool(
        name: "record", title: "Record a GIF",
        description: "Records the analyzer's screen for some seconds as a GIF in the server's folder: its file, a "
          + "still of its last frame, and every peak it held. Reports progress while it records.",
        properties: Self.gifOptions.merging([
          "seconds": Self.number("How long to record (1 to 300).", minimum: 1, maximum: 300)
        ]) { a, _ in a }, required: ["seconds"]),
      Tool(
        name: "record_start", title: "Start recording",
        description: "Starts recording a GIF, until record_stop: its id and file.",
        properties: Self.gifOptions.merging(["id": Self.string("A name for the recording (one is made otherwise).")]) {
          a, _ in a
        }),
      Tool(
        name: "record_stop", title: "Stop recording",
        description: "Stops a recording and makes its GIF: its file, a still (and keyframes if asked), every peak it "
          + "held.",
        properties: [
          "id": Self.string("The recording's id, from record_start."),
          "keyframes": Self.integer("Stills from through the recording besides its last frame (0 to 4).", minimum: 0, maximum: 4),
        ], required: ["id"]),
      Tool(
        name: "capture_last", title: "Save the last seconds",
        description: "A GIF of the seconds tinySA Screen's window kept (all of them, or the last ones asked), with a "
          + "still and the peak list.",
        properties: ["seconds": Self.number("How many of the kept seconds (1 to 300).", minimum: 1, maximum: 300)]),
      Tool(
        name: "clear_peaks", title: "Clear the peaks",
        description: "The session's held peaks cleared now (its recordings' too, or one's by id): held afresh from here.",
        properties: ["id": Self.string("Only this recording's.")]),
      Tool(
        name: "set_purpose", title: "Say what it's for",
        description: "What this session is doing, shown in tinySA Screen's window (and in a GIF's caption when asked).",
        properties: ["text": Self.string("A few words: \"step 2 of 5: 915 MHz\".")], required: ["text"]),
      Tool(
        name: "mark", title: "Mark the moment",
        description: "Notes the moment in this session's recordings running now (record_start's): record_stop's "
          + "result lists the marks, and the GIF's comment has them.",
        properties: ["text": Self.string("What happened: \"tag 2 in the field\".")], required: ["text"]),
    ]
    if !limits.readOnly {
      list += [
        Tool(
          name: "set_span", title: "Set the span",
          description: "Sets the span the analyzer sweeps (start and stop in hertz): the span after, and before.",
          properties: ["start": Self.integer("Start, in hertz.", minimum: 0), "stop": Self.integer("Stop, in hertz.", minimum: 1)],
          required: ["start", "stop"]),
        Tool(
          name: "escape", title: "Back to the main screen",
          description: "Closes a number keypad or a menu open on the analyzer (a keypad makes it refuse commands)."),
        Tool(
          name: "read_sweeps", title: "Read sweeps",
          description: "Each sweep's levels as the analyzer sweeps (data 2, the live trace): when it began and ended, "
            + "its highest level, its peaks from the levels themselves, and the levels when asked.",
          properties: [
            "sweeps": Self.integer("How many (1 to 20; 1 by default).", minimum: 1, maximum: 20),
            "levels": Self.boolean("Each sweep's levels too (dBm, one a point)."),
          ]),
      ]
      if limits.allowSend {
        list.append(
          Tool(
            name: "send", title: "Console commands",
            description: "The analyzer's console commands, as typed there, in order: each one's reply and times, "
              + "stopping at one it refuses. Only reads and measurement settings: "
              + Self.sendable.sorted().joined(separator: ", ") + " (leveloffset and correction only to read).",
            properties: [
              "commands": ["type": "array", "items": ["type": "string"], "minItems": 1, "maxItems": 50,
                           "description": "The commands: \"sweep\", \"data 2\"."],
              "wait_seconds": Self.number("How long to wait while the analyzer is held by someone else.", minimum: 0),
            ], required: ["commands"], destructive: true))
      }
      if limits.allowHold {
        list.append(
          Tool(
            name: "hold", title: "Hold the analyzer",
            description: "Holds the analyzer (no other program changes it) or lets go. Let go of by itself after 10 "
              + "minutes without a tool call, and at the end of a call once the person asks for it back.",
            properties: [
              "hold": Self.boolean("True to hold it, false to let go."),
              "wait_seconds": Self.number("How long to wait for it.", minimum: 0),
            ], required: ["hold"]))
      }
    }
    return list
  }

  /// A tool called: its result (content, structuredContent, isError). Logged with the client's name.
  func call(_ name: String, _ arguments: [String: Any], progress: Any?, cancelled: @escaping () -> Bool) -> [String: Any] {
    let who = lock.locked { client }
    Self.log.info("\(who, privacy: .public) called \(name, privacy: .public)")
    lock.locked { lastCall = Date() }
    guard let tool = tools.first(where: { $0.name == name }) else {
      return error("No tool \(name) here" + (["send", "hold"].contains(name) ? " (not allowed when this server was added)" : ""), code: "usage")
    }
    if let problem = Self.problem(with: arguments, for: tool) { return error(problem, code: "usage") }
    var result = callTool(name, arguments, progress: progress, cancelled: cancelled)
    // The person asked for the analyzer back: let go at the end of this call.
    if lock.locked({ holdWanted && holding }) {
      var letGo = ControlRequest(command: "hold")
      letGo.hold = false
      _ = ask(letGo, cancelled: { false })
      lock.locked {
        holding = false
        holdWanted = false
        notes.append("The person asked for the tinySA back: this session let go of its hold.")
      }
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
        structured["notes"] = said
        result["structuredContent"] = structured
      }
    }
    return result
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
      case "integer", "number": fits = value is NSNumber && !isBoolean(value)
      case "string": fits = value is String
      case "array": fits = value is [String]
      default: fits = true
      }
      if !fits { return "\(key): should be \(kind == "array" ? "a list of text" : kind)" }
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
    func gif(_ request: inout ControlRequest) {
      request.speed = number("speed")
      request.fps = int("fps")
      request.minPlaying = number("min_playing")
      request.peaks = bool("peaks")
      if bool("caption_purpose") == true { request.caption = "purpose" }
    }
    switch name {
    case "status":
      let reply = statusReply()
      var text = CommandLineTool.describe(reply, command: "status")
      if reply.app != true {  // this server never takes the analyzer itself: it opens the app
        text = "tinySA Screen isn't open: the tools that need the analyzer open it, without taking the focus.\n"
          + text.split(separator: "\n").dropFirst().joined(separator: "\n")
      }
      return result(reply, text: text)
    case "screenshot":
      let file = newFile("screenshot", "png")
      var request = ControlRequest(command: "screenshot", output: file.path, scale: int("scale") ?? 2)
      request.peaks = bool("peaks") ?? true
      let reply = ask(request, cancelled: cancelled)
      guard reply.ok else { return failed(reply) }
      return result(reply, text: "The screen at \(Self.time(reply.t0)): \(file.path)", images: [file])
    case "get_span":
      let reply = ask(ControlRequest(command: "sweep"), cancelled: cancelled)
      guard reply.ok, let span = reply.sweep else { return failed(reply) }
      return result(reply, text: "Sweeping \(span.label)" + (span.points.map { ", \($0) points" } ?? ""))
    case "set_span":
      guard let start = int("start"), let stop = int("stop") else { return error("start and stop: needed", code: "usage") }
      let reply = ask(ControlRequest(command: "sweep", start: Int64(start), stop: Int64(stop)), cancelled: cancelled)
      guard reply.ok else { return failed(reply) }
      return result(reply, text: CommandLineTool.describe(reply, command: "sweep"))
    case "peaks":
      var request = ControlRequest(command: "peaks", seconds: number("seconds") ?? 10)
      request.count = int("count") ?? 5
      var reply = ask(request, cancelled: cancelled)
      guard reply.ok else { return failed(reply) }
      if let above = number("above_dbm") { reply.peaks = reply.peaks?.filter { $0.level > above } }
      var images: [URL] = []
      if bool("image") == true {
        let file = newFile("peaks", "png")
        var shot = ControlRequest(command: "screenshot", output: file.path, scale: 2)
        shot.peaks = true
        if ask(shot, cancelled: cancelled).ok { images.append(file) }
      }
      return result(reply, text: CommandLineTool.describe(reply, command: "peaks"), images: images)
    case "record":
      let seconds = number("seconds") ?? 10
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
      return result(reply, text: "Recording \(reply.id ?? "") to \(reply.file ?? ""): stop it with record_stop")
    case "record_stop":
      var request = ControlRequest(command: "record-stop")
      request.id = arguments["id"] as? String
      let reply = ask(request, cancelled: cancelled)
      guard reply.ok, let file = reply.file.map(URL.init(fileURLWithPath:)) else { return failed(reply) }
      return result(
        reply, text: CommandLineTool.describe(reply, command: "record"),
        images: stills(file, keyframes: int("keyframes") ?? 0), gif: file)
    case "capture_last":
      let file = newFile("capture", "gif")
      let reply = ask(ControlRequest(command: "capture", seconds: number("seconds"), output: file.path), cancelled: cancelled)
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
      return result(reply, text: "The window now says what this session is doing")
    case "mark":
      var request = ControlRequest(command: "mark")
      request.text = arguments["text"] as? String
      let reply = ask(request, cancelled: cancelled)
      guard reply.ok else { return failed(reply) }
      return result(reply, text: reply.note ?? "Marked")
    case "escape":
      let reply = ask(ControlRequest(command: "escape"), cancelled: cancelled)
      guard reply.ok else { return failed(reply) }
      return result(reply, text: reply.note ?? "Back to the main screen")
    case "send":
      let commands = arguments["commands"] as? [String] ?? []
      for line in commands {
        let words = line.split(separator: " ")
        let word = words.first.map { String($0).lowercased() } ?? ""
        guard Self.sendable.contains(word), !(Self.readOnlyAlone.contains(word) && words.count > 1) else {
          return error("\"\(line)\" isn't among the commands this server passes on", code: "refused")
        }
      }
      var request = ControlRequest(command: "send", lines: commands)
      request.wait = number("wait_seconds")
      let reply = ask(request, cancelled: cancelled)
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
      let reply = ask(request, cancelled: cancelled)
      guard reply.ok else { return failed(reply) }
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
      request.peaks = true
      let ref = "mcp-\(UUID().uuidString.prefix(8))"
      request.ref = ref
      lock.locked { sweepEvents[ref] = [] }
      defer { lock.locked { _ = sweepEvents.removeValue(forKey: ref) } }
      let started = ask(request, cancelled: cancelled)
      guard started.ok else { return failed(started) }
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
      let levels = bool("levels") == true
      let span = sweeps.last?.sweep
      let listed: [[String: Any]] = sweeps.map { sweep in
        var one: [String: Any] = ["n": sweep.n ?? 0, "t0": sweep.t0 ?? 0, "t1": sweep.t1 ?? 0]
        if let values = sweep.levels, let top = values.indices.max(by: { values[$0] < values[$1] }) {
          one["max"] = ["level": values[top], "frequency": Self.frequency(of: top, in: span, points: values.count) as Any]
          if levels { one["levels"] = values }
        }
        one["peaks"] = (sweep.peaks ?? []).map { ["frequency": $0.frequency, "level": $0.level] }
        return one
      }
      var structured: [String: Any] = ["sweeps": listed, "missed": ended?.missed ?? 0, "from": "data"]
      if let span {
        structured["start"] = span.start
        structured["stop"] = span.stop
        structured["points"] = span.points as Any
      }
      if let note = ended?.note { structured["note"] = note }
      let text =
        "\(sweeps.count) sweep\(sweeps.count == 1 ? "" : "s") read"
        + (span.map { " (\($0.label))" } ?? "")
        + listed.compactMap { one in
          guard let max = one["max"] as? [String: Any], let level = max["level"] as? Double else { return nil }
          return String(format: "\n%d: highest %.1f dBm", one["n"] as? Int ?? 0, level)
            + ((max["frequency"] as? Int64).map { String(format: " at %.3f MHz", Double($0) / 1e6) } ?? "")
        }.joined()
      return ["content": [["type": "text", "text": text]], "structuredContent": structured, "isError": sweeps.isEmpty]
    default:
      return error("No tool \(name)", code: "usage")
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
        "description": "The GIF: open it from the server's folder",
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
      let file = gif.deletingPathExtension().appendingPathExtension(frames.count == 1 ? "png" : "\(index).png")
      guard let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)
      else { return nil }
      CGImageDestinationAddImage(destination, image, nil)
      return CGImageDestinationFinalize(destination) ? file : nil
    }
  }

  private func notifyProgress(_ token: Any, _ done: Double, total: Double) {
    write([
      "jsonrpc": "2.0", "method": "notifications/progress",
      "params": ["progressToken": token, "progress": done, "total": total],
    ])
  }

  /// `work`, with progress told every `every` seconds of `total` meanwhile (when the client asked for it).
  private func withProgress(_ token: Any?, total: Double, every: TimeInterval, _ work: () -> ControlReply) -> ControlReply {
    guard let token else { return work() }
    let done = Flag()
    let started = Date()
    Thread { [self] in
      while !done.isSet {
        Thread.sleep(forTimeInterval: every)
        if !done.isSet { notifyProgress(token, min(Date().timeIntervalSince(started), total), total: total) }
      }
    }.start()
    defer { done.set() }
    return work()
  }

  // MARK: The session

  private func statusReply() -> ControlReply {
    if let reply = try? ControlClient.send(ControlRequest(command: "status"), timeout: 5, quiet: nil) { return reply }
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
      do {
        return try ControlClient.send(request, timeout: CommandLineTool.answerTime(request), cancelled: cancelled)
          ?? .failure("tinySA Screen closed meanwhile", code: .unanswered)
      } catch {
        return .failure("tinySA Screen's answer couldn't be read: \(error.localizedDescription)", code: .unanswered)
      }
    }
  }

  private let opening = NSLock()

  /// The server's session in the open app: made the first time it's needed (the app opened, without the focus).
  private func openSession() -> Result<String, ControlReply> {
    opening.lock()
    defer { opening.unlock() }
    if let id = lock.locked({ sessionID }), lock.locked({ link?.endedByApp }) != true { return .success(id) }
    switch CommandLineTool.openWindow() {
    case .failure(let failure): return .failure(.failure(failure.message, code: .unavailable))
    case .success: break
    }
    let name = lock.locked { client }
    var opening = ControlRequest(command: "session", name: name)
    opening.pid = getpid()
    do {
      guard
        let (first, connection) = try ControlClient.openSession(
          opening, timeout: 30, event: { [weak self] event in self?.heard(event) })
      else { return .failure(.failure("tinySA Screen isn't open", code: .unavailable)) }
      guard first.ok, let id = first.session else { return .failure(first) }
      lock.locked {
        sessionID = id
        link = connection
      }
      say("tinySA Screen's session for \(name) is open (\(first.app == true ? "through its window" : "here"))")
      return .success(id)
    } catch {
      return .failure(.failure("tinySA Screen's answer couldn't be read: \(error.localizedDescription)", code: .unanswered))
    }
  }

  /// An event in the session: the person asking for the analyzer back (let go at the end of the call), a stream's
  /// sweeps (for read_sweeps), the rest told to the client and noted for the next result.
  private func heard(_ event: ControlReply) {
    let name = event.event ?? ""
    if let ref = event.ref, name == "sweep" || name == "sweeps.ended" {
      lock.locked { sweepEvents[ref]?.append(event) }
      return
    }
    if name.hasPrefix("peak.") || name == "peaks.changed" { return }
    var text = event.note ?? name
    switch name {
    case "hold.wanted":
      lock.locked { holdWanted = true }
      text = "The person (or a program) asks for the tinySA back: this session lets go at the end of the current call."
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
        if lock.locked({ holding && Date().timeIntervalSince(lastCall) > 600 }) {
          var letGo = ControlRequest(command: "hold")
          letGo.hold = false
          _ = ask(letGo, cancelled: { false })
          lock.locked {
            holding = false
            notes.append("This session let go of its hold: 10 minutes without a tool call.")
          }
          say("Let go of the tinySA: 10 minutes without a tool call", level: "notice")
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
