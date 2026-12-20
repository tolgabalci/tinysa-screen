import TinySAKit
import XCTest

@testable import TinySAScreen

/// The MCP server's rules that need neither the app nor an analyzer: the tools each option allows, the arguments it
/// takes, the console commands it passes on, its files and its results for older clients. Its calls through the app,
/// the person first, run in scripts/mcp-check.py (no window, a stand-in analyzer).
final class MCPServerTests: XCTestCase {
  private func server(_ set: (inout MCPServer.Limits) -> Void = { _ in }) -> MCPServer {
    var limits = MCPServer.Limits(saveTo: FileManager.default.temporaryDirectory)
    set(&limits)
    return MCPServer(limits: limits)
  }

  private func tool(_ name: String, in server: MCPServer) -> MCPServer.Tool {
    guard let tool = server.tools.first(where: { $0.name == name }) else { fatalError("no tool \(name)") }
    return tool
  }

  func testTheToolsEachOptionAllows() {
    let plain: Set = [
      "status", "screenshot", "get_span", "peaks", "record", "record_start", "record_stop", "capture_last",
      "clear_peaks", "set_purpose", "read_sweeps", "mark", "set_span", "escape",
    ]
    XCTAssertEqual(Set(server().tools.map(\.name)), plain)
    // Read-only: nothing that changes the analyzer, however much else is allowed; reading as ever.
    let readOnly = Set(server { $0.readOnly = true; $0.allowSend = true; $0.allowHold = true }.tools.map(\.name))
    XCTAssertTrue(readOnly.isDisjoint(with: ["set_span", "escape", "send", "hold"]), "\(readOnly)")
    XCTAssertTrue(readOnly.contains("read_sweeps"))
    XCTAssertTrue(Set(server { $0.allowSend = true; $0.allowHold = true }.tools.map(\.name)).isSuperset(of: ["send", "hold"]))
    // Marked read-only (the client may call them without asking the person): the four that only read.
    XCTAssertEqual(Set(server().tools.filter(\.readOnly).map(\.name)), ["status", "screenshot", "get_span", "peaks"])
    let told = MCPServer.instructions(server { $0.readOnly = true }.limits)
    XCTAssertTrue(told.contains("no set_span, escape, send, hold or clean_start"), told)
  }

  /// What the peaks and recordings say of their numbers' source is in their descriptions too, as agents read them:
  /// `from`, and `unread` when sweeps were read but not each one.
  func testTheDescriptionsNameWhereThePeaksCameFrom() {
    let peaks = tool("peaks", in: server()).description
    XCTAssertTrue(peaks.contains("from: data") && peaks.contains("from: screen"), peaks)
    XCTAssertTrue(peaks.contains("unread"), peaks)
  }

  /// How old a tool's peaks can be is in its description and the server's instructions: a sweep's are its own, peaks'
  /// are held over its own seconds, and a recording starts with the window's unless clear_peaks comes just before.
  func testTheDescriptionsSayHowOldThePeaksCanBe() {
    let all = server()
    XCTAssertTrue(tool("read_sweeps", in: all).description.contains("Nothing is held from one sweep to the next"))
    XCTAssertTrue(tool("peaks", in: all).description.contains("never peaks held before the call"))
    XCTAssertTrue((tool("peaks", in: all).properties["image"]?["description"] as? String ?? "").contains("these peaks"))
    for name in ["record", "record_start"] {
      let description = tool(name, in: all).description
      XCTAssertTrue(description.contains("window") && description.contains("clear_peaks"), "\(name): \(description)")
    }
    XCTAssertTrue(tool("clear_peaks", in: all).description.contains("next recording"))
    XCTAssertTrue(tool("screenshot", in: all).description.contains("older than the call"), "the window's or a recording's")
    let instructions = MCPServer.instructions(all.limits)
    XCTAssertTrue(instructions.contains("Peaks have times") && instructions.contains("clear_peaks"), instructions)
    // The analyzer's own green trace (Max Decay) in a picture isn't the call's peaks: an agent took its spikes for missed
    // peaks.
    let image = tool("peaks", in: all).properties["image"]?["description"] as? String ?? ""
    XCTAssertTrue(image.contains("green trace") && image.contains("before the call"), image)
    XCTAssertTrue(tool("screenshot", in: all).description.contains("green trace"))
    XCTAssertTrue(instructions.contains("green spikes without labels aren't missed peaks"), instructions)
    XCTAssertTrue(instructions.contains("status says the app's version and build"), instructions)
  }

  /// record and record_start start clean when asked, waiting for a quiet spell first, and say so where agents read.
  func testRecordingsCanStartClean() {
    let all = server()
    for name in ["record", "record_start"] {
      let recording = tool(name, in: all)
      for key in ["clean_start", "quiet_for", "quiet_below_dbm", "quiet_wait"] {
        XCTAssertNotNil(recording.properties[key], "\(name): \(key)")
      }
      XCTAssertTrue(recording.description.contains("clean_start"), recording.description)
      let asked: [String: Any] = ["seconds": 5, "clean_start": true, "quiet_for": 0, "quiet_below_dbm": -70, "quiet_wait": 30]
      XCTAssertNil(MCPServer.problem(with: name == "record" ? asked : asked.filter { $0.key != "seconds" }, for: recording))
      let below: [String: Any] = name == "record" ? ["seconds": 5, "quiet_for": -1] : ["quiet_for": -1]
      XCTAssertEqual(MCPServer.problem(with: below, for: recording), "quiet_for: at least 0.0", "no wait below 0")
    }
    let instructions = MCPServer.instructions(all.limits)
    XCTAssertTrue(instructions.contains("clean_start"), instructions)
  }

  /// A read-only server doesn't start recordings clean: that clears the tinySA's held traces, the person's Traces 3
  /// and 4 too. Not offered, and refused when asked for (true), saying why and what to do instead. Asked not to
  /// (false), or the quiet spell's options alone, change nothing: left out, the recording goes on.
  func testAReadOnlyServerDoesntStartClean() throws {
    let readOnly = server { $0.readOnly = true }
    func arguments(_ given: [String: Any], for name: String, readOnly: Bool = true)
      -> Result<[String: Any], MCPServer.Problem>
    {
      MCPServer.readOnlyArguments(given, for: name, readOnly: readOnly)
    }
    func refusal(_ given: [String: Any], for name: String) -> String? {
      if case .failure(let problem) = arguments(given, for: name) { return problem.message }
      return nil
    }
    for name in ["record", "record_start"] {
      let recording = tool(name, in: readOnly)
      for key in ["clean_start", "quiet_for", "quiet_below_dbm", "quiet_wait"] {
        XCTAssertNil(recording.properties[key], "\(name): \(key)")
      }
      XCTAssertFalse(recording.description.contains("clean_start"), recording.description)
      XCTAssertTrue(recording.description.contains("clear_peaks"), recording.description)
      XCTAssertEqual(
        refusal(["seconds": 5, "clean_start": true], for: name),
        "clean_start: this server is read-only, so it doesn't clear the tinySA's traces. To start a recording with no "
          + "peaks from before, call clear_peaks just before it.")
      XCTAssertEqual(refusal(["clean_start": "yes"], for: name), "clean_start: should be true or false")
      let own: [String: Any] = name == "record" ? ["seconds": 5, "peaks": false] : ["peaks": false]
      for harmless: [String: Any] in [["clean_start": false, "quiet_wait": 5], ["quiet_for": 0], [:]] {
        let left = try arguments(harmless.merging(own) { a, _ in a }, for: name).get()
        XCTAssertEqual(Set(left.keys), Set(own.keys), "\(name) \(harmless): left out")
        XCTAssertNil(MCPServer.problem(with: left, for: recording), "\(name) \(harmless)")
      }
      XCTAssertEqual(try arguments(["clean_start": true], for: name, readOnly: false).get().count, 1, "not read-only")
    }
    XCTAssertEqual(try arguments(["clean_start": true], for: "peaks").get().count, 1, "not a recording: as given")
    let instructions = MCPServer.instructions(readOnly.limits)
    XCTAssertTrue(instructions.contains("no set_span, escape, send, hold or clean_start"), instructions)
    XCTAssertFalse(instructions.contains("with clean_start wait"), instructions)
  }

  /// Read-only leaves out the tools that change the analyzer on purpose, and says the others still set it up first.
  func testTheReadOnlyInstructionsSayTheSetupStillApplies() {
    let readOnly = MCPServer.instructions(server { $0.readOnly = true }.limits)
    XCTAssertTrue(readOnly.contains("no set_span, escape, send, hold or clean_start"), readOnly)
    XCTAssertTrue(readOnly.contains("Recommended Setup") && readOnly.contains("unless reset is false"), readOnly)
    XCTAssertFalse(readOnly.contains("no tools that change the analyzer"), "the setup still changes it")
  }

  /// A sweep's peaks are found in its own levels: a burst in one sweep isn't in the next sweep's.
  func testEachSweepsPeaksAreItsOwn() {
    let span = SweepRange(start: 902_000_000, stop: 928_000_000, points: 450)
    var quiet = Array(repeating: -80.0, count: 450)
    quiet[100] = -60
    var burst = quiet
    burst[30] = -7.59375
    XCTAssertEqual(MCPServer.peaks(in: burst, span: span).compactMap { $0["level"] as? Double }, [-7.59, -60])
    let after = MCPServer.peaks(in: quiet, span: span)
    XCTAssertEqual(after.compactMap { $0["level"] as? Double }, [-60], "the burst isn't held into the next sweep")
    XCTAssertEqual(after.first?["frequency"] as? Int64, MCPServer.frequency(of: 100, in: span, points: 450))
    XCTAssertNil(MCPServer.peaks(in: quiet, span: nil).first?["frequency"], "no span, no frequency")
  }

  /// Clients that see resources ask for their templates too (Codex does): an empty list, not an unknown method.
  func testTheResourceTemplatesAreAnEmptyList() throws {
    let s = server()
    var written = Data()
    s.sink = { written.append($0) }
    s.handle(["jsonrpc": "2.0", "id": 7, "method": "resources/templates/list"])
    let reply = try XCTUnwrap(try JSONSerialization.jsonObject(with: written) as? [String: Any])
    XCTAssertEqual(reply["id"] as? Int, 7)
    XCTAssertNil(reply["error"])
    XCTAssertEqual(((reply["result"] as? [String: Any])?["resourceTemplates"] as? [Any])?.count, 0)
  }

  /// Every tool that returns or saves a GIF or a picture takes a theme, the three of the command line's, and says when
  /// to ask for light. Another value is refused, named.
  func testTheThemeOfEveryGIFAndPicture() throws {
    let all = server { $0.allowSend = true; $0.allowHold = true }
    for name in ["screenshot", "peaks", "record", "record_start", "capture_last"] {
      let tool = tool(name, in: all)
      let theme = try XCTUnwrap(tool.properties["theme"], name)
      XCTAssertEqual(theme["enum"] as? [String], ["light", "dark", "window"])
      XCTAssertTrue((theme["description"] as? String)?.contains("light or white") == true, name)
      let needed: [String: Any] = name == "record" ? ["seconds": 5] : [:]
      XCTAssertNil(MCPServer.problem(with: needed.merging(["theme": "light"]) { a, _ in a }, for: tool))
      XCTAssertEqual(
        MCPServer.problem(with: needed.merging(["theme": "white"]) { a, _ in a }, for: tool), "theme: light, dark or window")
    }
  }

  func testTheArgumentsEachToolTakes() {
    let all = server { $0.allowSend = true; $0.allowHold = true }
    XCTAssertEqual(MCPServer.problem(with: ["x": 1], for: tool("screenshot", in: all)), "x: screenshot doesn't take it")
    XCTAssertEqual(MCPServer.problem(with: [:], for: tool("record", in: all)), "seconds: needed")
    XCTAssertNotNil(MCPServer.problem(with: ["seconds": 0], for: tool("record", in: all)))
    XCTAssertNil(MCPServer.problem(with: ["seconds": 3600], for: tool("record", in: all)), "record has no cap")
    XCTAssertNil(MCPServer.problem(with: ["seconds": 10, "caption": "step 2"], for: tool("record", in: all)))
    XCTAssertNotNil(MCPServer.problem(with: ["seconds": true], for: tool("record", in: all)), "a boolean isn't a number")
    XCTAssertNotNil(MCPServer.problem(with: ["sweeps": 21], for: tool("read_sweeps", in: all)), "20 sweeps at most")
    XCTAssertNotNil(MCPServer.problem(with: ["commands": [String]()], for: tool("send", in: all)), "1 command at least")
    XCTAssertEqual(
      MCPServer.problem(with: ["commands": Array(repeating: "status", count: 51)], for: tool("send", in: all)),
      "commands: at most 50")
    XCTAssertNil(MCPServer.problem(with: ["commands": ["sweep", "data 2"]], for: tool("send", in: all)))
    XCTAssertNotNil(MCPServer.problem(with: ["hold": 1], for: tool("hold", in: all)), "1 isn't true")
    // Whole numbers where the schema says integer: 1.5 refused, 2.0 taken (JSON Schema's integer), a boolean refused.
    XCTAssertEqual(
      MCPServer.problem(with: ["sweeps": 1.5], for: tool("read_sweeps", in: all)), "sweeps: should be a whole number")
    XCTAssertEqual(
      MCPServer.problem(with: ["seconds": 1, "count": 1.5], for: tool("peaks", in: all)), "count: should be a whole number")
    XCTAssertNotNil(MCPServer.problem(with: ["scale": 1.5], for: tool("screenshot", in: all)))
    XCTAssertNotNil(MCPServer.problem(with: ["fps": 2.5, "seconds": 5], for: tool("record", in: all)))
    XCTAssertNotNil(MCPServer.problem(with: ["id": "a", "keyframes": 0.5], for: tool("record_stop", in: all)))
    XCTAssertNil(MCPServer.problem(with: ["sweeps": NSNumber(value: 2.0)], for: tool("read_sweeps", in: all)))
    XCTAssertEqual(
      MCPServer.problem(with: ["seconds": 1, "count": true], for: tool("peaks", in: all)), "count: should be a whole number")
    XCTAssertNil(MCPServer.problem(with: ["seconds": 1.5], for: tool("peaks", in: all)), "seconds may be a fraction")
  }

  /// The tools offer the numbers the app checks (`ControlRequest.Ranges`), so the two can't drift apart.
  func testTheToolsOfferTheRangesTheAppChecks() {
    let all = server { $0.allowSend = true; $0.allowHold = true }
    func bounds(_ name: String, _ key: String) -> [Double?] {
      let schema = tool(name, in: all).properties[key]
      return [(schema?["minimum"] as? NSNumber)?.doubleValue, (schema?["maximum"] as? NSNumber)?.doubleValue]
    }
    typealias R = ControlRequest.Ranges
    for gif in ["record", "record_start"] {
      XCTAssertEqual(bounds(gif, "speed"), [R.speed.lowerBound, R.speed.upperBound], gif)
      XCTAssertEqual(bounds(gif, "fps"), [Double(R.fps.lowerBound), Double(R.fps.upperBound)], gif)
    }
    XCTAssertEqual(bounds("peaks", "seconds"), [R.peaksSeconds.lowerBound, R.peaksSeconds.upperBound])
    XCTAssertEqual(bounds("peaks", "count"), [Double(R.count.lowerBound), Double(R.count.upperBound)])
    XCTAssertEqual(bounds("screenshot", "scale"), [Double(R.scale.lowerBound), Double(R.scale.upperBound)])
    XCTAssertEqual(bounds("capture_last", "seconds"), [R.captureSeconds.lowerBound, R.captureSeconds.upperBound])
    // Each end of a range the app takes, and one past it refused, with the same words.
    var request = ControlRequest(command: "record", seconds: 5)
    request.speed = R.speed.upperBound
    XCTAssertNil(request.validate())
    request.speed = R.speed.upperBound + 1
    XCTAssertEqual(request.validate()?.error?.contains("1 to 20"), true)
  }

  func testTheConsoleCommandsSendPassesOn() {
    for passed in ["data 2", "DATA 2", "sweep", "sweep 902000000 928000000 450", "rbw", "leveloffset", "correction",
                   "waitscan 1", "calc 2 maxh", "marker 1 off"] {
      XCTAssertNil(MCPServer.refusal(passed), passed)
    }
    // Not the screen's keys (they reach any button, its settings and self-test), nothing that saves, tests or
    // erases, no resume, the calibration only read.
    for withheld in ["touch 10 10", "release", "menu 1", "save 1", "saveconfig", "selftest", "resume", "reset",
                     "leveloffset 3", "correction 1 2 3", "usbdisk on", ""] {
      XCTAssertNotNil(MCPServer.refusal(withheld), withheld)
    }
  }

  func testItsFilesAreNeverOneAlreadyThere() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mcp-files-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let still = folder.appendingPathComponent("recording.png")
    XCTAssertEqual(MCPServer.unused(still), still)
    try Data().write(to: still)
    XCTAssertEqual(MCPServer.unused(still).lastPathComponent, "recording 2.png")
    try Data().write(to: folder.appendingPathComponent("recording 2.png"))
    XCTAssertEqual(MCPServer.unused(still).lastPathComponent, "recording 3.png")
  }

  func testResultsForAnOlderClient() {
    let s = server()
    let result: [String: Any] = [
      "content": [
        ["type": "text", "text": "Recorded"],
        ["type": "resource_link", "uri": "file:///tmp/a%20b.gif", "name": "a b.gif", "mimeType": "image/gif"],
      ],
      "structuredContent": ["ok": true], "isError": false,
    ]
    XCTAssertNotNil(s.shaped(result)["structuredContent"], "2025-06-18: as it is")
    s.protocolVersion = "2025-03-26"
    let older = s.shaped(result)
    XCTAssertNil(older["structuredContent"])
    let content = older["content"] as? [[String: Any]] ?? []
    XCTAssertEqual(content.compactMap { $0["type"] as? String }, ["text", "text"])
    XCTAssertEqual(content.last?["text"] as? String, "The GIF: /tmp/a b.gif")
  }

  /// The person quit tinySA Screen while an agent used it: the agent's next call opens it again without the focus, as
  /// its first call did, and the call's result says so. Up to 1.6.4 the server refused until the person opened it.
  func testACallOpensTheAppAgainAfterThePersonQuitIt() throws {
    // A home of the test's own: no call here reaches an open tinySA Screen.
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("mcp-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    let saved = Integration.home
    Integration.useHome(home)
    defer {
      Integration.useHome(saved)
      try? FileManager.default.removeItem(at: home)
    }
    let s = server()
    let written = Written()
    s.sink = { written.add($0) }
    let opened = Written()
    s.openWindow = {
      opened.add(Data())
      return .failure(WindowFailure(message: "No window is opened in a test."))
    }
    var closed = ControlReply(ok: true)
    closed.event = "session.closed"
    closed.reason = "app-quit"
    s.heard(closed)
    let refused = s.ask(ControlRequest(command: "span"), cancelled: { false })
    XCTAssertEqual(opened.count, 1, "the call tried to open the app")
    XCTAssertEqual(refused.code, ControlReply.Code.unavailable.rawValue)
    XCTAssertEqual(refused.error, "No window is opened in a test.", "the window's own failure, not a refusal")

    // Opened by the call: said once, in a message to the client and in the next result's notes.
    s.heard(closed)
    s.openWindow = { .success(true) }
    _ = s.ask(ControlRequest(command: "span"), cancelled: { false })  // no app answers in the test's home
    XCTAssertTrue(written.text.contains(MCPServer.openedAgain), written.text)
    let before = written.text.components(separatedBy: MCPServer.openedAgain).count
    _ = s.ask(ControlRequest(command: "span"), cancelled: { false })
    XCTAssertEqual(written.text.components(separatedBy: MCPServer.openedAgain).count, before, "not said again")

    // Opened by the person meanwhile: nothing to say.
    let quiet = Written()
    s.sink = { quiet.add($0) }
    s.heard(closed)
    s.openWindow = { .success(false) }
    _ = s.ask(ControlRequest(command: "span"), cancelled: { false })
    XCTAssertFalse(quiet.text.contains(MCPServer.openedAgain), quiet.text)
  }

  func testSpansAndTheLog() {
    XCTAssertEqual(
      MCPServer.flat(SweepRange(start: 902_000_000, stop: 928_000_000, points: 450)) as NSDictionary,
      ["start": 902_000_000, "stop": 928_000_000, "points": 450] as NSDictionary)
    XCTAssertNil(MCPServer.flat(SweepRange(start: 1, stop: 2))["points"], "points only when known")
    XCTAssertEqual(MCPServer.logged(["b": 1, "a": "x"]), #"{"a":"x","b":1}"#)
    XCTAssertTrue(MCPServer.logged(["commands": Array(repeating: "status", count: 200)]).hasSuffix("…"))
    XCTAssertEqual(MCPServer.frequency(of: 449, in: SweepRange(start: 902_000_000, stop: 928_000_000), points: 450), 928_000_000)
    XCTAssertNil(MCPServer.frequency(of: 3, in: nil, points: 450))
  }
}

/// What a server wrote, from any thread.
private final class Written: @unchecked Sendable {
  private let lock = NSLock()
  private var data: [Data] = []

  func add(_ more: Data) {
    lock.lock()
    data.append(more)
    lock.unlock()
  }

  var count: Int {
    lock.lock()
    defer { lock.unlock() }
    return data.count
  }

  var text: String {
    lock.lock()
    defer { lock.unlock() }
    return data.map { String(decoding: $0, as: UTF8.self) }.joined()
  }
}
