import XCTest

@testable import TinySAKit

final class ControlTests: XCTestCase {
  var folder: URL!

  override func setUpWithError() throws {
    // A short path: a Unix socket's path holds at most 103 bytes.
    folder = URL(fileURLWithPath: "/tmp/tsa-\(getpid())-\(Int.random(in: 0..<1_000_000))")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: folder)
  }

  /// A request goes to the server and its reply comes back; with no server, the client says so (nil).
  func testRequestAndReply() throws {
    let path = folder.appendingPathComponent("control.sock")
    XCTAssertNil(try ControlClient.send(ControlRequest(command: "status"), path: path, timeout: 2))
    let server = ControlServer(path: path) { request, _, _ in
      var reply = ControlReply(ok: true)
      reply.source = "\(request.command) \(request.seconds ?? 0) \(request.output ?? "")"
      return reply
    }
    try server.start()
    defer { server.stop() }
    let attributes = try FileManager.default.attributesOfItem(atPath: path.path)
    XCTAssertEqual(((attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0o777) & 0o077, 0, "this user only")
    let reply = try XCTUnwrap(
      try ControlClient.send(ControlRequest(command: "record", seconds: 5, output: "/x/y z.gif"), path: path, timeout: 5))
    XCTAssertEqual(reply.source, "record 5.0 /x/y z.gif")
    // A second copy of the app doesn't take the socket from the first.
    XCTAssertThrowsError(try ControlServer(path: path) { _, _, _ in ControlReply(ok: true) }.start()) {
      XCTAssertEqual($0 as? ControlServer.Failure, .taken)
    }
    server.stop()
    XCTAssertFalse(FileManager.default.fileExists(atPath: path.path))
    XCTAssertNil(try ControlClient.send(ControlRequest(command: "status"), path: path, timeout: 2))
  }

  /// A request worked on longer than the asker would wait: the app's spaces meanwhile say it's still at it, so the
  /// asker waits on; silence for as long as it allows is the app not answering (unanswered), and so is the app
  /// closing the connection first.
  func testAKeepAliveCarriesALongRequest() throws {
    let path = folder.appendingPathComponent("control.sock")
    let server = ControlServer(path: path, keepAlive: 0.2) { request, _, _ in
      Thread.sleep(forTimeInterval: request.seconds ?? 0)
      return ControlReply(ok: true)
    }
    try server.start()
    defer { server.stop() }
    let long = try XCTUnwrap(
      try ControlClient.send(ControlRequest(command: "status", seconds: 2), path: path, timeout: 0.6, quiet: 0.6))
    XCTAssertTrue(long.ok, long.error ?? "")
    let quick = try XCTUnwrap(
      try ControlClient.send(ControlRequest(command: "status", seconds: 2), path: path, timeout: 0.6, quiet: nil))
    XCTAssertEqual(quick.code, "unanswered", "a quick look waits no longer than asked")
    server.stop()

    let silent = folder.appendingPathComponent("silent.sock")
    let quiet = ControlServer(path: silent, keepAlive: 100) { _, _, _ in
      Thread.sleep(forTimeInterval: 2)
      return ControlReply(ok: true)
    }
    try quiet.start()
    defer { quiet.stop() }
    let started = Date()
    let unanswered = try XCTUnwrap(
      try ControlClient.send(ControlRequest(command: "status"), path: silent, timeout: 0.5, quiet: 0.5))
    XCTAssertEqual(unanswered.code, "unanswered")
    XCTAssertLessThan(Date().timeIntervalSince(started), 1.5)
    XCTAssertTrue(unanswered.error?.contains("didn't answer for") == true, unanswered.error ?? "")

    // Closed without a reply.
    let closing = folder.appendingPathComponent("closing.sock")
    let listener = socket(AF_UNIX, SOCK_STREAM, 0)
    var address = try ControlClient.address(closing)
    _ = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    Darwin.listen(listener, 1)
    defer { close(listener) }
    DispatchQueue.global().async {
      let client = accept(listener, nil, nil)
      _ = ControlClient.readLine(client, timeout: 2)
      close(client)
    }
    let closed = try XCTUnwrap(try ControlClient.send(ControlRequest(command: "status"), path: closing, timeout: 5))
    XCTAssertEqual(closed.code, "unanswered")
    XCTAssertTrue(closed.error?.contains("closed before answering") == true, closed.error ?? "")
  }

  /// Requests are read strictly: a field no request has is named (with the likely one meant), a value of the wrong
  /// kind too, the request's ref kept; "text" is purpose's words and "fps": "full" every frame, as programs wrote them.
  func testRequestsAreReadStrictly() throws {
    func problem(_ line: String) -> ControlReply? {
      if case .failure(let reply) = ControlRequest.parse(line) { return reply }
      return nil
    }
    let typo = try XCTUnwrap(problem(#"{"command":"record-start","minplaying":3,"ref":"a"}"#))
    XCTAssertEqual(typo.code, "usage")
    XCTAssertEqual(typo.field, "minplaying")
    XCTAssertEqual(typo.ref, "a")
    XCTAssertTrue(typo.error?.contains("minPlaying?") == true, typo.error ?? "")
    XCTAssertEqual(problem(#"{"command":"status","colour":"red"}"#)?.field, "colour")
    let kind = try XCTUnwrap(problem(#"{"command":"record-start","fps":"fast","ref":"b"}"#))
    XCTAssertEqual(kind.field, "fps")
    XCTAssertEqual(kind.ref, "b")
    XCTAssertTrue(kind.error?.contains("full") == true, kind.error ?? "")
    XCTAssertEqual(problem(#"{"command":"send","lines":"version"}"#)?.field, "lines")
    XCTAssertEqual(problem(#"{"seconds":3}"#)?.field, "command")
    XCTAssertEqual(problem("not json")?.code, "usage")
    XCTAssertEqual(try ControlRequest.parse(#"{"command":"purpose","text":"step 2"}"#).get().purpose, "step 2")
    XCTAssertEqual(
      try ControlRequest.parse(#"{"command":"purpose","text":"no","purpose":"yes"}"#).get().purpose, "yes",
      "purpose itself wins")
    let mark = try ControlRequest.parse(#"{"command":"mark","text":"antenna 2 on"}"#).get()
    XCTAssertEqual(mark.text, "antenna 2 on", "mark's words are its own")
    XCTAssertNil(mark.purpose)
    XCTAssertNil(mark.problem())
    XCTAssertEqual(
      try ControlRequest.parse(#"{"command":"status","text":"x"}"#).get().problem()?.field, "text",
      "no other request takes text")
    let full = try ControlRequest.parse(#"{"command":"record-start","fps":"full","output":"/tmp/a.gif"}"#).get()
    XCTAssertNil(full.fps, "every frame")
    XCTAssertEqual(try ControlRequest.parse(#"  {"command":"status","ref":"r"}"#).get().ref, "r", "spaces before it")
  }

  /// peaks takes a level to filter by and a picture of its own peaks, but no picture with followed peaks.
  func testPeaksTakeALevelAndAPicture() {
    var picture = ControlRequest(command: "peaks", seconds: 5, output: "/tmp/peaks.png", scale: 2)
    picture.above = -60
    XCTAssertNil(picture.validate())
    picture.follow = true
    XCTAssertEqual(picture.validate()?.field, "output", "a picture goes with peaks over seconds")
    var followed = ControlRequest(command: "peaks", seconds: 60)
    followed.follow = true
    followed.above = -60
    XCTAssertNil(followed.validate())
  }

  /// peaks takes the frequencies wanted as start and stop (the span stays as it is): both, in order, and not with
  /// followed peaks.
  func testPeaksTakeTheFrequenciesWanted() {
    var ranged = ControlRequest(command: "peaks", seconds: 5, start: 902_000_000, stop: 915_000_000)
    ranged.above = -60
    XCTAssertNil(ranged.validate())
    ranged.output = "/tmp/peaks.png"
    XCTAssertNil(ranged.validate(), "with a picture too")
    ranged.follow = true
    ranged.output = nil
    XCTAssertEqual(ranged.validate()?.field, "start", "followed peaks come as they change, every one")
    let half = ControlRequest(command: "peaks", start: 902_000_000)
    XCTAssertEqual(half.validate()?.field, "stop")
    XCTAssertEqual(half.validate()?.error, "stop: the frequencies need both a start and a stop")
    let upsideDown = ControlRequest(command: "peaks", start: 915_000_000, stop: 902_000_000)
    XCTAssertEqual(upsideDown.validate()?.error, "start: the start must be below the stop")
    XCTAssertFalse(Automation.changesAnalyzer(ranged), "it only looks, so a hold never keeps it out")
  }

  /// A clean start goes with record and record-start, its quiet spell's fields with it only; it changes the analyzer
  /// (its held traces cleared), so a hold keeps it out as it keeps out a span of a recording's own.
  func testACleanStartGoesWithRecordings() throws {
    var record = ControlRequest(command: "record", seconds: 10, output: "/tmp/a.gif")
    record.cleanStart = true
    XCTAssertNil(record.validate())
    XCTAssertTrue(Automation.changesAnalyzer(record))
    var started = try ControlRequest.parse(
      #"{"command":"record-start","cleanStart":true,"quietFor":0,"quietBelow":-70,"quietWait":30}"#
    ).get()
    XCTAssertNil(started.validate())
    XCTAssertEqual(started.quietBelow, -70)
    XCTAssertTrue(Automation.changesAnalyzer(started))
    started.cleanStart = nil
    XCTAssertEqual(started.validate()?.error, "quietFor: goes with cleanStart")
    started.quietFor = nil
    XCTAssertEqual(started.validate()?.error, "quietBelow: goes with cleanStart")
    started.quietBelow = nil
    started.quietWait = nil
    XCTAssertFalse(Automation.changesAnalyzer(started), "a recording alone only looks")
    var negative = record
    negative.quietFor = -1
    XCTAssertEqual(negative.validate()?.field, "quietFor")
    // Finite: a wait without end, or no number at all, isn't seconds or a level (the command line parses "inf").
    for (field, value) in [("quietFor", Double.infinity), ("quietWait", .infinity), ("quietWait", .nan),
                           ("quietBelow", -.infinity), ("quietBelow", .nan)] {
      var endless = record
      switch field {
      case "quietFor": endless.quietFor = value
      case "quietWait": endless.quietWait = value
      default: endless.quietBelow = value
      }
      XCTAssertEqual(endless.validate()?.field, field, "\(field) \(value)")
    }
    // Only a record, or a record-start that starts clean, reads a stop on its connection: the clean start's wait
    // ends there.
    XCTAssertTrue(Automation.readsStop(record))
    var plainStart = ControlRequest(command: "record-start")
    XCTAssertFalse(Automation.readsStop(plainStart))
    plainStart.cleanStart = true
    XCTAssertTrue(Automation.readsStop(plainStart))
    XCTAssertFalse(Automation.readsStop(ControlRequest(command: "peaks", seconds: 5)))
    var peaks = ControlRequest(command: "peaks", seconds: 5)
    peaks.cleanStart = true
    XCTAssertEqual(peaks.validate()?.error, "cleanStart: doesn't go with peaks")
  }

  /// The checks every way in makes before anything is done: a field the command doesn't take, a value out of range, a
  /// span half given or upside down; the field named, the ref kept.
  func testRequestsAreCheckedTheSameEveryWayIn() {
    func field(_ request: ControlRequest) -> String? { request.validate()?.field }
    XCTAssertNil(field(ControlRequest(command: "record", seconds: 30, output: "/tmp/a.gif")))
    XCTAssertEqual(field(ControlRequest(command: "version", seconds: 3)), "seconds")
    XCTAssertEqual(field(ControlRequest(command: "screenshot", output: "/tmp/a.png", date: false)), "date")
    XCTAssertEqual(field(ControlRequest(command: "record", seconds: 0.5, output: "/tmp/a.gif")), "seconds")
    XCTAssertNil(field(ControlRequest(command: "record", seconds: 9000, output: "/tmp/a.gif")), "no upper limit")
    XCTAssertNil(field(ControlRequest(command: "capture", seconds: 600, output: "/tmp/a.gif")), "ten minutes kept")
    XCTAssertEqual(field(ControlRequest(command: "capture", seconds: 601, output: "/tmp/a.gif")), "seconds")
    XCTAssertEqual(field(ControlRequest(command: "peaks", seconds: 900)), "seconds")
    var follow = ControlRequest(command: "peaks", seconds: 3600)
    follow.follow = true
    XCTAssertNil(field(follow), "followed: as long as asked")
    XCTAssertEqual(field(ControlRequest(command: "sweep", start: 902_000_000)), "stop")
    XCTAssertEqual(field(ControlRequest(command: "sweep", start: 928_000_000, stop: 902_000_000)), "start")
    var fast = ControlRequest(command: "record-start", output: "/tmp/a.gif")
    fast.speed = 30
    XCTAssertEqual(field(fast), "speed")
    var events = ControlRequest(command: "peaks")
    events.events = true
    XCTAssertEqual(field(events), "events")
    var common = ControlRequest(command: "status")
    common.name = "x.py"
    common.wait = 5
    common.ref = "r1"
    common.session = "s"
    XCTAssertNil(field(common), "who asks, in which session, its ref, a wait: on any request")
    var wrong = ControlRequest(command: "status", count: 3)
    wrong.ref = "r2"
    XCTAssertEqual(wrong.validate()?.ref, "r2")
    XCTAssertEqual(
      Set(ControlRequest.takes.keys), Set(Automation.commands), "every command says what it takes")
  }

  /// Failures a program can retry say so; a cancelled request has its own code.
  func testRetryableFailuresSaySo() throws {
    func object(_ reply: ControlReply) throws -> [String: Any] {
      try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(reply.line().utf8)) as? [String: Any])
    }
    for code in [ControlReply.Code.busy, .held, .keypad, .timeout] {
      XCTAssertEqual(try object(.failure("x", code: code))["retry"] as? Bool, true, code.rawValue)
    }
    for code in [ControlReply.Code.usage, .unavailable, .refused, .failed, .cancelled, .unanswered] {
      XCTAssertNil(try object(.failure("x", code: code))["retry"], code.rawValue)
    }
    XCTAssertNil(try object(ControlReply(ok: true))["retry"])
  }

  /// The socket reads requests as strictly, and says what was wrong.
  func testTheSocketSaysWhichFieldIsWrong() throws {
    let path = folder.appendingPathComponent("control.sock")
    let server = ControlServer(path: path) { _, _, _ in ControlReply(ok: true) }
    try server.start()
    defer { server.stop() }
    let fd = try ControlClient.connect(path)
    defer { close(fd) }
    ControlClient.write(#"{"command":"status","sekonds":3,"ref":"q"}"# + "\n", to: fd)
    let line = try XCTUnwrap(ControlClient.readLine(fd, timeout: 5))
    let reply = try XCTUnwrap(ControlReply.decode(line))
    XCTAssertEqual(reply.code, "usage")
    XCTAssertEqual(reply.field, "sekonds")
    XCTAssertEqual(reply.ref, "q")
    XCTAssertTrue(reply.error?.contains("seconds?") == true, reply.error ?? "")
  }

  /// A setting read back says its usage, then its value: the value given on its own. A command with arguments, a
  /// usage alone (a refusal) and any other reply have none.
  func testASettingReadBackHasItsValue() {
    XCTAssertEqual(Automation.value(of: "usage: rbw 0.2..850|auto\r\n300kHz\r\n", to: "rbw"), "300kHz")
    XCTAssertEqual(Automation.value(of: "usage: sweeptime 0.003..60\n0.535", to: "sweeptime"), "0.535")
    XCTAssertNil(Automation.value(of: "usage: rbw 0.2..850|auto\n300kHz", to: "rbw 300"), "set, not read")
    XCTAssertNil(Automation.value(of: "usage: rbw 0.2..850|auto", to: "rbw"), "the usage alone")
    XCTAssertNil(Automation.value(of: "tinySA4_v1.4-333\nHW Version:V0.5.4", to: "version"))
  }

  /// Keeping going, every command has its place in the reply: answered ones with their replies, a refused one with
  /// its code, one held back for a keypad with why; "ok" only when nothing was refused. Stopping at the first (the
  /// default), the reply ends at it. A batch's reply splits into each command's own, as its own send would be.
  func testKeepingGoingGivesEveryCommandItsPlace() throws {
    let at = Date(timeIntervalSince1970: 1_795_000_000)
    var run = ConsoleRun()
    run.sent = [
      ConsoleRun.Sent(command: "rbw", reply: "usage: rbw 0.2..850|auto\n300kHz", t0: at, t1: at + 0.01),
      ConsoleRun.Sent(command: "ext_gain", reply: "ext_gain?", t0: at + 0.02, t1: at + 0.03),
      ConsoleRun.Sent(command: "vbat", reply: "4123 mV", t0: at + 0.1, t1: at + 0.11),
    ]
    let lines = ["rbw", "ext_gain", "waitscan 1", "vbat"]
    run.refused = [1: (.refused, "The tinySA doesn't know \"ext_gain\""), 2: (.keypad, "A keypad is open")]
    let reply = Automation.reply(to: lines, run: run, keepingGoing: true)
    XCTAssertFalse(reply.ok)
    XCTAssertEqual(reply.code, "refused", "the first refusal on the whole")
    XCTAssertEqual(reply.command, "ext_gain")
    let replies = try XCTUnwrap(reply.replies)
    XCTAssertEqual(replies.map(\.command), lines, "every command in its place")
    XCTAssertEqual(replies[0].value, "300kHz")
    XCTAssertNil(replies[0].code)
    XCTAssertEqual(replies[1].code, "refused")
    XCTAssertEqual(replies[2].code, "keypad")
    XCTAssertEqual(replies[2].reply, "", "held back: never sent")
    XCTAssertEqual(replies[3].reply, "4123 mV")

    let parts = lines.indices.map { reply.part($0, ref: String($0 + 1)) }
    XCTAssertEqual(parts.map(\.ok), [true, false, false, true])
    XCTAssertEqual(parts.map(\.ref), ["1", "2", "3", "4"])
    XCTAssertEqual(parts[1].code, "refused")
    XCTAssertEqual(parts[3].replies?.first?.reply, "4123 mV")
    XCTAssertEqual(parts[3].t0, Automation.seconds(at + 0.1))
    let failed = ControlReply.failure("No analyzer", code: .unavailable).part(2, ref: "3")
    XCTAssertEqual(failed.code, "unavailable")
    XCTAssertEqual(failed.ref, "3")

    var stopping = ConsoleRun()
    stopping.sent = Array(run.sent.prefix(2))
    stopping.stopped = (1, .refused, "The tinySA doesn't know \"ext_gain\"")
    stopping.refused = [1: (.refused, "The tinySA doesn't know \"ext_gain\"")]
    let stopped = Automation.reply(to: lines, run: stopping, keepingGoing: false)
    XCTAssertEqual(stopped.replies?.map(\.command), ["rbw", "ext_gain"], "up to the one it stopped at")
    XCTAssertEqual(stopped.code, "refused")
  }

  /// A long request sees the asker go away.
  func testServerSeesTheAskerLeave() throws {
    let path = folder.appendingPathComponent("control.sock")
    let left = expectation(description: "the asker left")
    let server = ControlServer(path: path) { _, isOpen, _ in
      let deadline = Date().addingTimeInterval(5)
      while Date() < deadline {
        if !isOpen() {
          left.fulfill()
          break
        }
        Thread.sleep(forTimeInterval: 0.05)
      }
      return ControlReply(ok: true)
    }
    try server.start()
    defer { server.stop() }
    let fd = try ControlClient.connect(path)
    ControlClient.write(#"{"command":"record","seconds":30}"# + "\n", to: fd)
    Thread.sleep(forTimeInterval: 0.3)
    close(fd)
    wait(for: [left], timeout: 3)
  }

  /// An asker that closed only its sending side still waits for its reply, however often it's asked about. Gone after
  /// that, it's seen to go by the next write to it: the space written every few seconds while its request is worked
  /// on. Once its sending side had been seen closed, it used to be taken to wait for good.
  func testServerSeesAnAskerLeaveAfterItClosedItsSendingSide() throws {
    let path = folder.appendingPathComponent("control.sock")
    let closedItsSendingSide = DispatchSemaphore(value: 0)
    let seenWaiting = DispatchSemaphore(value: 0)
    let left = expectation(description: "the asker left")
    let server = ControlServer(path: path, keepAlive: 0.1) { _, isOpen, _ in
      _ = closedItsSendingSide.wait(timeout: .now() + 5)
      var waits = true
      for _ in 0..<10 {
        waits = waits && isOpen()
        Thread.sleep(forTimeInterval: 0.02)
      }
      XCTAssertTrue(waits, "its sending side closed: it still waits for the reply")
      seenWaiting.signal()
      let deadline = Date().addingTimeInterval(5)
      while Date() < deadline {
        if !isOpen() {
          left.fulfill()
          break
        }
        Thread.sleep(forTimeInterval: 0.02)
      }
      return ControlReply(ok: true)
    }
    try server.start()
    defer { server.stop() }
    let fd = try ControlClient.connect(path)
    ControlClient.write(#"{"command":"record","seconds":30}"# + "\n", to: fd)
    shutdown(fd, SHUT_WR)
    closedItsSendingSide.signal()
    XCTAssertEqual(seenWaiting.wait(timeout: .now() + 5), .success)
    close(fd)
    wait(for: [left], timeout: 6)
  }

  /// The same on a connection alone: a space tells an asker with its sending side closed from one that has gone, and
  /// is written once. After that only a write that fails says it has gone, whether it closed its sending side alone or
  /// shut the whole connection before closing it, as the command line does at a session's end. With the whole
  /// connection shut, a space still goes on macOS 27, so it counts as waiting until it closes: either answer will do
  /// there, as long as it's seen to go once it has closed.
  func testAnAskerGoneAfterAHalfCloseIsFoundByAWrite() {
    for how in [SHUT_WR, SHUT_RDWR] {
      var ends: [Int32] = [0, 0]
      XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0)
      var on: Int32 = 1
      XCTAssertEqual(setsockopt(ends[0], SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)), 0)
      let writer = ConnectionWriter(fd: ends[0])
      let connection = ControlConnection(fd: ends[0], writer: writer, buffered: [])
      XCTAssertTrue(connection.isOpen())
      shutdown(ends[1], how)
      var waits = true
      for _ in 0..<5 { waits = connection.isOpen() && waits }
      if how == SHUT_WR {
        XCTAssertTrue(waits, "it still waits for its reply")
        var bytes = [UInt8](repeating: 0, count: 16)
        XCTAssertEqual(recv(ends[1], &bytes, bytes.count, MSG_DONTWAIT), 1, "asked five times, one space written")
        XCTAssertTrue(writer.write(" "), "still there: a space goes")
        XCTAssertTrue(connection.isOpen())
      }
      close(ends[1])
      XCTAssertFalse(connection.send(ControlReply(ok: true)), "gone: the line doesn't go")
      XCTAssertFalse(connection.isOpen(), "and that says it has gone")
      XCTAssertEqual(writer.peer(), .gone)
      close(ends[0])
    }
    // One that never closed its sending side is asked each time, as ever.
    var ends: [Int32] = [0, 0]
    XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0)
    var on: Int32 = 1
    XCTAssertEqual(setsockopt(ends[0], SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)), 0)
    let connection = ControlConnection(fd: ends[0], writer: ConnectionWriter(fd: ends[0]), buffered: [])
    XCTAssertTrue(connection.isOpen())
    close(ends[1])
    XCTAssertFalse(connection.isOpen())
    close(ends[0])
  }

  /// Lines that come together in one read are each read, none lost: a session's events written at once (several
  /// peaks appearing in one frame, gone then back).
  func testLinesThatComeTogetherAreEachRead() throws {
    var ends: [Int32] = [0, 0]
    XCTAssertEqual(pipe(&ends), 0)
    defer { close(ends[0]); close(ends[1]) }
    let together =
      #"{"event":"peak.appeared"}"# + "\n" + #"{"event":"peak.appeared"}"# + "\n" + #"{"event":"analyzer.gone"}"# + "\n"
    XCTAssertTrue(ControlClient.write(together, to: ends[1]))
    let reader = ControlClient.LineReader(fd: ends[0])
    XCTAssertEqual(reader.next(timeout: 1), #"{"event":"peak.appeared"}"#)
    XCTAssertEqual(reader.next(timeout: 1), #"{"event":"peak.appeared"}"#)
    XCTAssertEqual(reader.next(timeout: 1), #"{"event":"analyzer.gone"}"#)
    XCTAssertNil(reader.next(timeout: 0.2), "nothing more")
    // A line in pieces is waited for whole.
    XCTAssertTrue(ControlClient.write(#"{"event":"#, to: ends[1]))
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
      _ = ControlClient.write(#""analyzer.back"}"# + "\n", to: ends[1])
    }
    XCTAssertEqual(reader.next(timeout: 2), #"{"event":"analyzer.back"}"#)
  }

  /// Something that isn't a request gets an error, not silence.
  func testGarbageGetsAnError() throws {
    let path = folder.appendingPathComponent("control.sock")
    let server = ControlServer(path: path) { _, _, _ in ControlReply(ok: true) }
    try server.start()
    defer { server.stop() }
    let fd = try ControlClient.connect(path)
    defer { close(fd) }
    ControlClient.write("hello\n", to: fd)
    let line = try XCTUnwrap(ControlClient.readLine(fd, timeout: 3))
    let reply = try JSONDecoder().decode(ControlReply.self, from: Data(line.utf8))
    XCTAssertFalse(reply.ok)
    XCTAssertNotNil(reply.error)
  }

  /// Commands other programs send through tinySA Screen: the ones it doesn't pass on, how long each may take, and how
  /// the analyzer's refusals are told from replies.
  func testTheAnalyzersConsoleForOtherPrograms() {
    XCTAssertNil(AnalyzerConsole.problem(with: "sweep 902000000 928000000 450"))
    XCTAssertNil(AnalyzerConsole.problem(with: "release"), "a touch left down lifted: always passed on")
    XCTAssertNil(AnalyzerConsole.problem(with: "touch 300 252"))
    for withheld in ["refresh on", "capture rle", "scanraw 1 2 3", "reset", "dfu", "clearconfig 1234", "touchcal"] {
      XCTAssertNotNil(AnalyzerConsole.problem(with: withheld), withheld)
    }
    XCTAssertNotNil(AnalyzerConsole.problem(with: "sweep\rreset"), "one command a line")
    XCTAssertNotNil(AnalyzerConsole.problem(with: "   "))
    XCTAssertEqual(AnalyzerConsole.timeout(for: "waitscan 1"), 30)
    XCTAssertEqual(AnalyzerConsole.timeout(for: "waitscan 3"), 90)
    XCTAssertEqual(AnalyzerConsole.timeout(for: "data 2"), 30)
    XCTAssertEqual(AnalyzerConsole.timeout(for: "marker 1 on"), 10)
    XCTAssertTrue(AnalyzerConsole.waitsForSweeps("waitscan 1"))
    XCTAssertFalse(AnalyzerConsole.waitsForSweeps("sweeptime"))
    // `wait` alone waits for a sweep in the firmware's shell, as waitscan does; `wait 5` waits 5 seconds.
    XCTAssertTrue(AnalyzerConsole.waitsForSweeps("wait"))
    XCTAssertFalse(AnalyzerConsole.waitsForSweeps("wait 5"))
    XCTAssertEqual(AnalyzerConsole.timeout(for: "wait"), 30)
    XCTAssertEqual(AnalyzerConsole.timeout(for: "wait 5"), 15)
    // The reference level moves the scale and starts no trace over: not counted as a setting changed.
    XCTAssertTrue(AnalyzerConsole.keepsTraces("trace reflevel 20"))
    XCTAssertTrue(AnalyzerConsole.keepsTraces("trace reflevel auto"))
    XCTAssertFalse(AnalyzerConsole.keepsTraces("trace reflevel"))
    XCTAssertFalse(AnalyzerConsole.keepsTraces("trace 2 calc maxh"))
    XCTAssertFalse(AnalyzerConsole.keepsTraces("sweep 902000000 928000000"))
    // A program's touches, let go as its request ends: `touch` with just its pixel, as the firmware takes it.
    XCTAssertEqual(AnalyzerConsole.remoteTouch("touch 240 160"), .down(x: 240, y: 160))
    XCTAssertEqual(AnalyzerConsole.remoteTouch("release 240 160"), .up)
    XCTAssertEqual(AnalyzerConsole.remoteTouch("release"), .up)
    for other in ["touch", "touch 240", "touch 240 160 1", "touchcal", "touchtest", "status"] {
      XCTAssertNil(AnalyzerConsole.remoteTouch(other), other)
    }
    // Over the live screen, only commands that read: a setting redraws the screen, its reply lost among the regions.
    let reads = ["data 2", "frequencies", "status", "vbat", "version", "info", "sweep", "rbw", "attenuate", "ext_gain"]
    for read in reads + ["sweeptime", "marker", "trace", "leveloffset", "correction"] {
      XCTAssertTrue(AnalyzerConsole.onlyReads(read), read)
    }
    // A program's `calc 2` or `level` goes the paused way: with nothing drawn (a trigger armed, the signal generator)
    // a read over the live screen would wait for a sweep that doesn't come. (The set-up's own read says it reads.)
    let settings = [
      "sweep 902000000 928000000 450", "rbw auto", "attenuate 0", "ext_gain -20", "sweeptime 0.1", "marker 1 off",
      "trace dBm", "menu 1", "pause", "resume", "waitscan 1", "calc 2 maxd", "touch 10 10", "level -30", "calc 9",
      "calc", "calc 2", "level",
    ]
    for setting in settings { XCTAssertFalse(AnalyzerConsole.onlyReads(setting), setting) }
    // The numbers a reply lists (send's `values`): data's levels, frequencies' hertz, scan's columns.
    XCTAssertEqual(Automation.numbers(in: "-7.862500e+01\n-7.900000e+01\n", to: "data 2")?.values, [-78.625, -79])
    XCTAssertEqual(Automation.numbers(in: "902000000\r\n902057906\r\n", to: "frequencies")?.values, [902_000_000, 902_057_906])
    let scan = Automation.numbers(in: "902000000 -7.8e+01\n902057906 -7.9e+01", to: "scan 902M 903M 2 3")
    XCTAssertEqual(scan?.values, [902_000_000, -78, 902_057_906, -79])
    XCTAssertEqual(scan?.columns, 2)
    XCTAssertNil(Automation.numbers(in: "keypad active", to: "data 2"), "not all numbers")
    XCTAssertNil(Automation.numbers(in: "902000000 -78\n902057906", to: "scan 1 2 2 3"), "lines of different lengths")
    XCTAssertNil(Automation.numbers(in: "300kHz", to: "rbw"), "another command")
    // A span set is read back after it (`sweep`): the analyzer's own idea of it.
    for set in ["sweep 902000000 928000000 450", "sweep start 900M", "scan 902M 928M 450", "span 26M"] {
      XCTAssertTrue(AnalyzerConsole.setsSpan(set), set)
    }
    for other in ["sweep", "frequencies", "data 2", "sweeptime 0.1", "marker 1 off", "status"] {
      XCTAssertFalse(AnalyzerConsole.setsSpan(other), other)
    }
    for set in ["attenuate auto", "attenuate 0", "ATTENUATE 10"] {
      XCTAssertTrue(AnalyzerConsole.setsAttenuation(set), set)
    }
    for other in ["attenuate", "trace reflevel auto", "sweep 1 2"] {
      XCTAssertFalse(AnalyzerConsole.setsAttenuation(other), other)
    }
    // A menu's button, another mode, a keypad's value or a preset may change the span or its points: read back too,
    // so `status` doesn't keep the span from before (a tinySA Ultra+ on v1.4-345 swept 0–900 MHz after `mode input`
    // and 25 points after `menu 6 6 1`, with the 902–928 MHz span and 450 points still said). PAUSE turns over.
    for may in ["menu 6 6 1", "mode input", "text 915M", "load 0", "recall 1", "menu 1"] {
      XCTAssertTrue(AnalyzerConsole.mayChangeSpan(may), may)
    }
    for not in ["menu", "mode", "sweep", "status", "marker 1 off"] {
      XCTAssertFalse(AnalyzerConsole.mayChangeSpan(not), not)
    }
    XCTAssertTrue(AnalyzerConsole.pressesPause("menu 1") && AnalyzerConsole.pressesPause("menu 6 1"))
    XCTAssertFalse(AnalyzerConsole.pressesPause("menu 1 2") || AnalyzerConsole.pressesPause("pause"))
    // PAUSE leaves the graph up: no picture taken the paused way after it, which would cut the sweep it resumes.
    XCTAssertFalse(Automation.changesScreen("menu 1") || Automation.changesScreen("menu 6 1"))
    XCTAssertTrue(Automation.changesScreen("menu 11 2") && Automation.changesScreen("menu 1 2"))
    // What a sweep's measuring takes is kept through a recorder's quiet bracket, learned afresh after a setting
    // that may change it.
    for keeps in ["calc 2 off", "calc 2 maxh", "waitscan 1", "data 2", "status", "menu 1", "marker 1 off", "trace dBm",
      "trace scale 10", "sweep", "rbw", "pause", "resume"]
    {
      XCTAssertTrue(AnalyzerConsole.keepsSweepTiming(keeps), keeps)
    }
    for changes in ["sweep 902M 928M 450", "span 1M", "points 290", "rbw 100", "sweeptime 0.1", "menu 2", "menu 1 3",
      "mode low input", "spur on", "recall 1", "attenuate 10", "dance"]
    {
      XCTAssertFalse(AnalyzerConsole.keepsSweepTiming(changes), changes)
    }
    XCTAssertEqual(AnalyzerConsole.refusal("keypad active", to: "sweeptime")?.code, .keypad)
    XCTAssertEqual(AnalyzerConsole.refusal("usb disk mode active", to: "sweep")?.code, .refused)
    XCTAssertEqual(AnalyzerConsole.refusal("firmware update active", to: "data 2")?.code, .refused)
    XCTAssertEqual(AnalyzerConsole.refusal("dance?", to: "dance 1")?.code, .refused, "a command it doesn't know")
    XCTAssertNil(AnalyzerConsole.refusal("902000000 928000000 450", to: "sweep"))
    XCTAssertNil(AnalyzerConsole.refusal("-7.862500e+01\n-7.900000e+01", to: "data 2"))
    XCTAssertNil(AnalyzerConsole.refusal("", to: "marker"), "no markers on: an empty reply")
  }

  /// send checks what it's given before the analyzer is asked anything; version names what this copy can do.
  func testSendAndVersionRequests() {
    let automation = Automation(session: Session(), isApp: false, version: "test", build: "7")
    automation.pictureWait = 0.3
    let none = automation.handle(ControlRequest(command: "send"))
    XCTAssertEqual(none.code, "usage")
    let withheld = automation.handle(ControlRequest(command: "send", lines: ["sweep", "capture rle"]))
    XCTAssertEqual(withheld.code, "refused")
    XCTAssertEqual(withheld.command, "capture rle")
    XCTAssertNil(withheld.replies, "nothing sent: the whole request checked first")
    let noAnalyzer = automation.handle(ControlRequest(command: "send", lines: ["version"]))
    XCTAssertEqual(noAnalyzer.code, "unavailable", noAnalyzer.error ?? "")
    let version = automation.handle(ControlRequest(command: "version"))
    XCTAssertTrue(version.ok)
    XCTAssertEqual(version.version, "test")
    XCTAssertEqual(version.build, "7")
    XCTAssertEqual(version.`protocol`, ControlReply.protocolVersion)
    XCTAssertEqual(version.commands, Automation.commands)
    XCTAssertEqual(version.events?.contains("session.closed"), true)
    // The open app another copy than the command line: said; the same, or a build from source, not.
    XCTAssertNotNil(
      VersionInfo.mismatch(app: VersionInfo(version: "1.6.0", build: "144"), cli: VersionInfo(version: "1.6.0", build: "150")))
    XCTAssertNil(
      VersionInfo.mismatch(app: VersionInfo(version: "1.6.0", build: "150"), cli: VersionInfo(version: "1.6.0", build: "150")))
    XCTAssertNil(
      VersionInfo.mismatch(app: VersionInfo(version: "1.6.0", build: "150"), cli: VersionInfo(version: "(built from source)", build: nil)))
    // An app before 1.6.0 says no build: told apart by its version (a build from source isn't).
    let released = VersionInfo(version: "1.6.0", build: "182")
    let older = VersionInfo.mismatch(app: VersionInfo(version: "1.5.0", build: nil), cli: released)
    XCTAssertEqual(older?.hasPrefix("\(Edition.name) 1.5.0 is open, but this command line is 1.6.0 (build 182)"), true)
    XCTAssertNil(VersionInfo.mismatch(app: VersionInfo(version: "1.6.0", build: nil), cli: released))
    XCTAssertNil(VersionInfo.mismatch(app: VersionInfo(version: "(built from source)", build: nil), cli: released))
    for feature in [
      "send", "send-stdin", "screenshot-bare", "escape", "picture", "error-codes", "command-times", "record-stop-line",
    ] {
      XCTAssertTrue(version.features?.contains(feature) == true, feature)
    }
    let rate = automation.handle(ControlRequest(command: "picture", sweeps: 1))
    XCTAssertEqual(rate.sweeps, 1)
    XCTAssertEqual(rate.every, 0)
    XCTAssertEqual(automation.handle(ControlRequest(command: "picture", every: -1)).code, "usage")
  }

  /// Requests are checked before anything is recorded, and a recording waits for a live picture.
  func testAutomationChecksRequests() throws {
    let automation = Automation(session: Session(), isApp: false, version: "test")
    automation.pictureWait = 0.3
    func error(_ request: ControlRequest) -> String? { automation.handle(request).error }
    XCTAssertEqual(
      error(ControlRequest(command: "dance")),
      "Unknown command \"dance\". Commands: " + Automation.commands.joined(separator: ", ") + ".")
    XCTAssertTrue(Automation.commands.starts(with: ["record", "record-start", "record-stop"]))
    XCTAssertEqual(automation.handle(ControlRequest(command: "dance")).code, "usage")
    XCTAssertEqual(error(ControlRequest(command: "record", output: "/tmp/x.gif")), "Record for at least 1 second.")
    XCTAssertEqual(
      error(ControlRequest(command: "record", seconds: 3601, output: "/tmp/x.gif")), "No picture from the tinySA. Starting…",
      "no limit for other programs: an hour and more")
    XCTAssertEqual(error(ControlRequest(command: "record", seconds: 5)), "Give an output path to save to.")
    XCTAssertEqual(error(ControlRequest(command: "record", seconds: 5, output: "x.gif")), "The output path must be absolute: x.gif")
    XCTAssertEqual(error(ControlRequest(command: "record", seconds: 5, output: "/nope/x.gif")), "The folder /nope doesn't exist.")
    XCTAssertEqual(error(ControlRequest(command: "record", seconds: 5, output: "/tmp")), "/tmp is a folder. Give a file name.")
    // The session isn't started: no picture comes.
    XCTAssertEqual(
      error(ControlRequest(command: "record", seconds: 5, output: folder.path + "/x.gif")), "No picture from the tinySA. Starting…")
    XCTAssertTrue(error(ControlRequest(command: "capture", output: folder.path + "/x.gif"))?.hasPrefix("\(Edition.name) isn't open") == true)
    let status = automation.handle(ControlRequest(command: "status"))
    XCTAssertTrue(status.ok)
    XCTAssertEqual(status.app, false)
    XCTAssertEqual(status.version, "test")
    XCTAssertNil(status.build, "none given")
    // The build that answers, so a program (an MCP agent's status) can tell which one it talks to.
    let built = Automation(session: Session(), isApp: false, version: "test", build: "324")
    XCTAssertEqual(built.handle(ControlRequest(command: "status")).build, "324")
  }

  /// A span needs both ends, in order; and without the analyzer on USB, sweep says why.
  func testSpanRequests() throws {
    XCTAssertEqual(try Automation.span(ControlRequest(command: "sweep")).get(), nil)
    XCTAssertEqual(
      try Automation.span(ControlRequest(command: "sweep", start: 902_000_000, stop: 928_000_000)).get(),
      SweepRange(start: 902_000_000, stop: 928_000_000))
    XCTAssertThrowsError(try Automation.span(ControlRequest(command: "sweep", start: 902_000_000)).get())
    XCTAssertThrowsError(try Automation.span(ControlRequest(command: "sweep", start: 928_000_000, stop: 902_000_000)).get())
    let automation = Automation(session: Session(), isApp: false, version: "test")
    automation.pictureWait = 0.2
    XCTAssertEqual(
      automation.handle(ControlRequest(command: "sweep", start: 5, stop: 1)).error,
      "start: the span's start must be below its stop")
    XCTAssertEqual(automation.handle(ControlRequest(command: "sweep")).error, "No picture from the tinySA. Starting…")
  }

  /// `sweep` without a span, while a program feeds the pictures, answers from the screen's labels, borrowing nothing.
  func testTheSpanOnAFedScreenIsReadFromItsLabels() throws {
    let screen = try Fixture.screen("screen-915.png")
    XCTAssertEqual(
      Automation.spanOnScreen((screen, Date())), SweepRange(start: 902_000_000, stop: 928_000_000))
    XCTAssertNil(Automation.spanOnScreen(nil))
  }

  /// The open app's status counts the recordings running, the window's Record among them, and those stopped and
  /// waiting in the editor, which quitting the app would save as they are.
  func testStatusCountsRecordingsAndTheEditor() throws {
    let automation = Automation(session: Session(), isApp: true, version: "test")
    var status = automation.handle(ControlRequest(command: "status"))
    XCTAssertEqual(status.recordings, 0)
    XCTAssertEqual(status.editing, 0)
    let recording = automation.session.recorder.begin(before: 60, longest: 300)  // as the window's Record does
    automation.editing = 2
    status = automation.handle(ControlRequest(command: "status"))
    XCTAssertEqual(status.recordings, 1)
    XCTAssertEqual(status.editing, 2)
    XCTAssertEqual(try JSONDecoder().decode(ControlReply.self, from: Data(status.line().utf8)).editing, 2)
    _ = automation.session.recorder.end(recording)
    automation.editing = 0
    status = automation.handle(ControlRequest(command: "status"))
    XCTAssertEqual(status.recordings, 0)
    XCTAssertEqual(status.editing, 0)
  }

  /// Status says who has the analyzer: the sessions and the one holding it, who waits and for what, the person keeping
  /// it or recording; nothing of an analyzer or a span it doesn't know (none on USB here, never a sweep asked for it).
  func testStatusSaysWhoHasTheAnalyzer() throws {
    let automation = Automation(session: Session(), isApp: true, version: "test")
    let holder = automation.openLocalSession(name: "record.py", pid: 7, purpose: "step 2", hold: true)
    defer { automation.closeLocalSession(holder) }
    let other = automation.openLocalSession(name: "logger.py", pid: 8, purpose: nil, hold: false)
    defer { automation.closeLocalSession(other) }
    automation.sessions.keptByPerson = true
    let waiting = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      var change = ControlRequest(command: "picture", sweeps: 0)
      change.session = other
      change.wait = 1
      _ = automation.handle(change)
      waiting.signal()
    }
    let deadline = Date().addingTimeInterval(2)
    while automation.sessions.waiting.isEmpty, Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
    let status = automation.handle(ControlRequest(command: "status"))
    XCTAssertEqual(status.`protocol`, ControlReply.protocolVersion)
    XCTAssertEqual(status.holder?.name, "record.py")
    XCTAssertEqual(status.sessions?.map(\.name), ["record.py", "logger.py"])
    XCTAssertEqual(status.waiting?.first?.name, "logger.py")
    XCTAssertEqual(status.personKeeps, true)
    XCTAssertEqual(status.personRecording, false)
    XCTAssertNil(status.analyzer, "none connected here")
    XCTAssertNil(status.span, "not known, and not asked for")
    XCTAssertNotNil(status.analyzers)
    automation.sessions.keptByPerson = false
    XCTAssertEqual(waiting.wait(timeout: .now() + 5), .success)
  }

  /// Replies are one line of JSON that reads back the same, saying what it is and when.
  func testReplyLine() throws {
    var reply = ControlReply(ok: true)
    reply.file = "/Users/me/a b.gif"
    reply.notes = ["one", "two"]
    let line = reply.line()
    XCTAssertFalse(line.contains("\n"))
    XCTAssertTrue(line.contains(#""file":"/Users/me/a b.gif""#))
    var read = try JSONDecoder().decode(ControlReply.self, from: Data(line.utf8))
    XCTAssertEqual(read.type, "reply")
    XCTAssertEqual(try XCTUnwrap(read.t), Date().timeIntervalSince1970, accuracy: 5)
    read.type = nil
    read.t = nil
    XCTAssertEqual(read, reply)
  }

  /// A session ended from the program's end shuts its connection, which wakes the thread reading the app's lines; that
  /// thread closes it once done with it. So a connection made at once (given the number the session's had, were it
  /// closed under its reader) gets its own reply, never read by the session's reader.
  func testEndingASessionNeverReadsAnotherConnection() throws {
    let path = folder.appendingPathComponent("control.sock")
    let server = ControlServer(path: path) { request, connection in
      guard request.command == "session" else {
        var reply = ControlReply(ok: true)
        reply.note = "for the other"
        return reply
      }
      connection.send(ControlReply(ok: true))
      while connection.isOpen() { Thread.sleep(forTimeInterval: 0.02) }
      return ControlReply(ok: true)
    }
    try server.start()
    defer { server.stop() }
    let seen = Seen()
    let opened = try XCTUnwrap(
      try ControlClient.openSession(ControlRequest(command: "session", name: "x"), path: path, timeout: 5) {
        seen.add($0)
      })
    XCTAssertTrue(opened.first.ok)
    opened.connection.end()
    for _ in 0..<5 {
      let reply = try XCTUnwrap(try ControlClient.send(ControlRequest(command: "status"), path: path, timeout: 5))
      XCTAssertEqual(reply.note, "for the other", "its own reply")
    }
    let done = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      opened.connection.waitUntilEnded()
      done.signal()
    }
    XCTAssertEqual(done.wait(timeout: .now() + 3), .success, "its reader woke and finished")
    XCTAssertFalse(opened.connection.endedByApp)
    XCTAssertFalse(opened.connection.write("status\n"), "nothing written once ended")
    XCTAssertFalse(seen.notes.contains("for the other"))
  }

  /// The command line's docs (docs/COMMAND-LINE.md): a section of it, from its heading to the next.
  private func docsSection(_ heading: String) throws -> String {
    let docs = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../docs/COMMAND-LINE.md").standardized
    let text = try String(contentsOf: docs, encoding: .utf8)
    return text.components(separatedBy: "## \(heading)\n").dropFirst().first?.components(separatedBy: "\n## ").first ?? ""
  }

  /// The names in a table's first column, `like` `these`.
  private func firstColumnNames(_ section: String) -> [String] {
    section.split(separator: "\n").filter { $0.hasPrefix("| `") }.flatMap { line -> [String] in
      let cell = line.dropFirst(2).split(separator: "|").first ?? ""
      return cell.split(separator: "`", omittingEmptySubsequences: false).enumerated().filter { $0.offset % 2 == 1 }
        .map { String($0.element) }
    }
  }

  /// Each feature name says what it promises in the docs, once, and the docs name no other.
  func testEachFeatureNameIsDocumented() throws {
    let documented = firstColumnNames(try docsSection("Feature names"))
    XCTAssertEqual(Set(documented), Set(Automation.features))
    XCTAssertEqual(documented.count, Automation.features.count, "each once")
  }

  /// Each event a session can get is in the docs' table of them.
  func testEachEventIsDocumented() throws {
    let documented = Set(firstColumnNames(try docsSection("Events")))
    XCTAssertEqual(documented, ControlReply.events)
  }

  /// status from the open app says the tinySA's RBW, sweep time and External gain as its set-up knows them, asking
  /// nothing of the analyzer; nothing while they aren't known, and nothing from the command line alone.
  func testStatusSaysTheReadingsTheAppKnows() {
    let app = Automation(session: Session(), isApp: true, version: "test")
    app.readings = { (300_000, 0.535, -20) }
    let reply = app.handle(ControlRequest(command: "status"))
    XCTAssertEqual(reply.rbw, 300_000)
    XCTAssertEqual(reply.sweepTime, 0.535)
    XCTAssertEqual(reply.externalGain, -20)
    app.readings = { (nil, nil, nil) }
    XCTAssertNil(app.handle(ControlRequest(command: "status")).rbw)
    let alone = Automation(session: Session(), isApp: false, version: "test")
    alone.readings = { (300_000, 0.535, -20) }
    XCTAssertNil(alone.handle(ControlRequest(command: "status")).rbw, "the window closed: not known")
  }
}

private final class Seen: @unchecked Sendable {
  private let lock = NSLock()
  private var lines: [ControlReply] = []
  func add(_ line: ControlReply) { lock.locked { lines.append(line) } }
  var notes: [String] { lock.locked { lines.compactMap(\.note) } }
}
