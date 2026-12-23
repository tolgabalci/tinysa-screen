import XCTest

@testable import TinySAKit

/// Programs' sessions with tinySA Screen: who uses the analyzer and what for, holds, the person coming first, events,
/// and the window's subtitle naming them.
final class SessionsTests: XCTestCase {
  var folder: URL!

  override func setUpWithError() throws {
    // A short path: a Unix socket's path holds at most 103 bytes.
    folder = URL(fileURLWithPath: "/tmp/tss-\(getpid())-\(Int.random(in: 0..<1_000_000))")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: folder)
  }

  /// The registry: the holder, its end commands handed back once (none after the window ended its hold, which sent
  /// them then), and its events.
  func testTheRegistry() {
    let sessions = Sessions()
    var changes = 0
    sessions.onChange = { changes += 1 }
    let looker = Sessions.Entry(id: UUID(), name: "logger.py", pid: 7, purpose: nil, holds: false)
    var holder = Sessions.Entry(id: UUID(), name: "record.py", pid: 8, purpose: "step 3 of 9", holds: true)
    holder.onEnd = ["menu 1"]
    sessions.add(looker)
    sessions.add(holder)
    XCTAssertEqual(sessions.all.map(\.name), ["logger.py", "record.py"])
    XCTAssertEqual(sessions.holder?.name, "record.py")
    XCTAssertEqual(sessions.holder?.holder, Holder(name: "record.py", pid: 8, purpose: "step 3 of 9"))
    XCTAssertEqual(sessions.askHolderToLetGo()?.name, "record.py")
    XCTAssertNotNil(sessions.holder?.wanted)
    let wanted = sessions.takeEvents(holder.id)
    XCTAssertEqual(wanted.map(\.event), ["hold.wanted"])
    XCTAssertEqual(wanted.first?.by, "window")
    XCTAssertEqual(try XCTUnwrap(wanted.first?.t), Date().timeIntervalSince1970, accuracy: 5, "dated as it happened")
    XCTAssertEqual(sessions.takeEvents(holder.id), [], "taken once")
    let ended = sessions.endHold()
    XCTAssertEqual(ended?.holder.name, "record.py")
    XCTAssertEqual(ended?.onEnd, ["menu 1"])
    XCTAssertNil(sessions.holder, "the window ended it: nobody holds the analyzer")
    XCTAssertEqual(sessions.takeEvents(holder.id).map(\.event), ["hold.ended"])
    XCTAssertEqual(sessions.remove(holder.id), [], "its end commands were sent when the window ended it")
    XCTAssertEqual(sessions.remove(looker.id), [])
    XCTAssertTrue(sessions.all.isEmpty)
    XCTAssertGreaterThanOrEqual(changes, 5)
  }

  /// Programs waiting their turn, in the order they came, each told apart; the person's recording counted only as it
  /// starts and stops.
  /// A program that doesn't take its sweeps in time: past ten minutes' worth waiting, the oldest dropped and said
  /// (sweeps.dropped, in their place), the latest kept, its other events kept too.
  func testASweepBacklogIsDroppedAndSaid() {
    let sessions = Sessions()
    let reader = Sessions.Entry(id: UUID(), name: "slow.py", pid: 9, purpose: nil, holds: false)
    sessions.add(reader)
    var other = ControlReply(ok: true)
    other.event = "person.keeps"
    sessions.queue(other, for: reader.id)
    for n in 1...(Sessions.sweepBacklog + 1) {
      var sweep = ControlReply(ok: true)
      sweep.event = "sweep"
      sweep.ref = "t1"
      sweep.n = n
      sessions.queue(sweep, for: reader.id)
    }
    let events = sessions.takeEvents(reader.id)
    let sweeps = events.filter { $0.event == "sweep" }
    XCTAssertEqual(sweeps.count, Sessions.sweepBacklog / 2, "half of the backlog kept")
    XCTAssertEqual(sweeps.last?.n, Sessions.sweepBacklog + 1, "the latest kept")
    let dropped = events.filter { $0.event == "sweeps.dropped" }
    XCTAssertEqual(dropped.count, 1)
    XCTAssertEqual(dropped.first?.dropped, Sessions.sweepBacklog + 1 - Sessions.sweepBacklog / 2)
    XCTAssertEqual(dropped.first?.ref, "t1", "said for the stream it came from")
    XCTAssertEqual(events.first?.event, "person.keeps", "other events kept")
    XCTAssertEqual(events.firstIndex { $0.event == "sweeps.dropped" }, 1, "in the dropped sweeps' place")
    XCTAssertTrue(ControlReply.events.contains("sweeps.dropped"))
  }

  func testWaitingInLine() {
    let sessions = Sessions()
    var changes = 0
    sessions.onChange = { changes += 1 }
    let first = sessions.startWaiting("record.py", for: .person)
    let second = sessions.startWaiting("logger.py", for: .person)
    XCTAssertEqual(sessions.waiting.map(\.name), ["record.py", "logger.py"])
    XCTAssertTrue(sessions.isFirst(first))
    XCTAssertFalse(sessions.isFirst(second))
    sessions.waits(second, for: .recording)
    XCTAssertEqual(sessions.waiting.map(\.why), [.person, .recording])
    sessions.stopWaiting(first)
    XCTAssertTrue(sessions.isFirst(second))
    sessions.stopWaiting(second)
    XCTAssertTrue(sessions.waiting.isEmpty)
    changes = 0
    sessions.personRecordingSince = Date()
    sessions.personRecordingSince = Date()
    XCTAssertEqual(changes, 1, "told once as the recording starts")
    sessions.personRecordingSince = nil
    XCTAssertEqual(changes, 2)
  }

  /// The subtitle: who holds the analyzer and what for, who else uses it, who waits and why, then recordings.
  func testTheSubtitleNamesThePrograms() {
    var holder = Sessions.Entry(id: UUID(), name: "record.py", pid: 8, purpose: "step 3 of 9", holds: true)
    let looker = Sessions.Entry(id: UUID(), name: "logger.py", pid: 7, purpose: "a day's log", holds: false)
    XCTAssertEqual(
      TitleBar.subtitle(recordingFor: [], using: [looker, holder], keptByPerson: false),
      "record.py is using the tinySA: step 3 of 9")
    XCTAssertEqual(
      TitleBar.subtitle(recordingFor: [], using: [looker], keptByPerson: false), "logger.py (a day's log) using the tinySA")
    holder.purpose = nil
    XCTAssertEqual(
      TitleBar.subtitle(recordingFor: ["an agent"], using: [holder], keptByPerson: false),
      "record.py is using the tinySA · Recording for an agent")
    XCTAssertEqual(TitleBar.subtitle(recordingFor: [], using: [], keptByPerson: true), "Keep the tinySA to Myself is on")
    let waiter = Sessions.Waiter(name: "record.py", why: .person, ticket: 1)
    let again = Sessions.Waiter(name: "record.py", why: .person, ticket: 2)
    XCTAssertEqual(
      TitleBar.subtitle(recordingFor: [], using: [], keptByPerson: true, waiting: [waiter, again]),
      "record.py waiting for you")
    XCTAssertEqual(
      TitleBar.subtitle(
        recordingFor: [], using: [], keptByPerson: false,
        waiting: [Sessions.Waiter(name: "record.py", why: .recording, ticket: 1)]),
      "record.py waiting for your recording")
    XCTAssertEqual(
      TitleBar.subtitle(
        recordingFor: [], using: [holder], keptByPerson: false,
        waiting: [Sessions.Waiter(name: "logger.py", why: .holder("record.py"), ticket: 1)]),
      "record.py is using the tinySA · logger.py waiting their turn")
    XCTAssertEqual(TitleBar.subtitle(recordingFor: [], using: [], keptByPerson: false), TitleBar.tagline)
  }

  /// A request that would change the analyzer: refused at once with busy (naming the holder) while another program
  /// holds it, let through for the holder itself; waiting while the person keeps the analyzer or records (held after
  /// its wait), but not a session made before the recording; held for good once the window ends the hold.
  func testWhoMayChangeTheAnalyzer() throws {
    let automation = Automation(session: Session(), isApp: true, version: "test")
    automation.pictureWait = 0.3
    let sessions = automation.sessions
    let mine = Sessions.Entry(id: UUID(), name: "record.py", pid: 8, purpose: "step 3", holds: true)
    sessions.add(mine)
    let other = automation.handle(ControlRequest(command: "send", lines: ["version"]))
    XCTAssertEqual(other.code, "busy")
    XCTAssertEqual(other.holder?.name, "record.py")
    XCTAssertEqual(other.error, "record.py (process 8) is holding the tinySA for step 3.")
    var own = ControlRequest(command: "send", lines: ["version"])
    own.session = mine.id.uuidString
    XCTAssertEqual(automation.handle(own).code, "unavailable", "let through: no analyzer here")
    XCTAssertTrue(automation.handle(ControlRequest(command: "status")).ok, "looking is free")
    // Busy after its wait, if the holder still holds it then.
    var patient = ControlRequest(command: "escape")
    patient.wait = 0.3
    let began = Date()
    XCTAssertEqual(automation.handle(patient).code, "busy")
    XCTAssertGreaterThan(Date().timeIntervalSince(began), 0.25)
    _ = sessions.remove(mine.id)

    // The person keeps it: held after the wait, the window naming who waits meanwhile.
    sessions.keptByPerson = true
    var kept = ControlRequest(command: "send", lines: ["version"])
    kept.wait = 0.5
    kept.name = "logger.py"
    let named = expectation(description: "the waiting program named")
    sessions.onChange = {
      if sessions.waiting.map(\.name) == ["logger.py"], sessions.waiting.first?.why == .person {
        named.fulfill()
      }
    }
    let heldReply = automation.handle(kept)
    wait(for: [named], timeout: 1)
    sessions.onChange = nil
    XCTAssertEqual(heldReply.code, "held")
    XCTAssertTrue(sessions.waiting.isEmpty, "out of line once answered")
    // Let go while it waits: it goes on.
    var waiting = ControlRequest(command: "send", lines: ["version"])
    waiting.wait = 5
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) { sessions.keptByPerson = false }
    XCTAssertEqual(automation.handle(waiting).code, "unavailable", "went on once the person let go")

    // The person records: a session made before goes on (the recording shows its work), the rest wait.
    let before = Sessions.Entry(id: UUID(), name: "record.py", pid: 8, purpose: nil, holds: false)
    sessions.add(before)
    Thread.sleep(forTimeInterval: 0.01)
    sessions.personRecordingSince = Date()
    var going = ControlRequest(command: "send", lines: ["version"])
    going.session = before.id.uuidString
    XCTAssertEqual(automation.handle(going).code, "unavailable", "a session from before the recording goes on")
    var newcomer = ControlRequest(command: "picture", sweeps: 1)
    newcomer.wait = 0.3
    let recordingReply = automation.handle(newcomer)
    XCTAssertEqual(recordingReply.code, "held")
    XCTAssertEqual(
      recordingReply.error, "The person using \(Edition.name) is recording. Changes to the tinySA wait until the recording ends.")
    sessions.personRecordingSince = nil
    XCTAssertTrue(automation.handle(ControlRequest(command: "picture", sweeps: 1)).ok)
    _ = sessions.remove(before.id)

    // A hold the window ended: held for good.
    let ended = Sessions.Entry(id: UUID(), name: "record.py", pid: 8, purpose: nil, holds: true)
    sessions.add(ended)
    _ = sessions.endHold()
    var late = ControlRequest(command: "escape")
    late.session = ended.id.uuidString
    XCTAssertEqual(automation.handle(late).code, "held")
    XCTAssertNil(sessions.holder)
  }

  /// Two programs waiting to hold the analyzer behind a third: when it lets go, one holds it (never both), the other
  /// waits on in line and holds it in turn.
  func testOneHolderAtATime() {
    let automation = Automation(session: Session(), isApp: true, version: "test")
    final class Running: @unchecked Sendable {
      let lock = NSLock()
      var cancel = false
      var first: ControlReply?
    }
    func open(_ name: String, wait: Double?) -> Running {
      let running = Running()
      var request = ControlRequest(command: "session", name: name)
      request.hold = true
      request.wait = wait
      DispatchQueue.global().async {
        let last = automation.handle(request, cancelled: { running.lock.withLock { running.cancel } }) { line in
          running.lock.withLock { if running.first == nil { running.first = line } }
          return true
        }
        running.lock.withLock { if running.first == nil { running.first = last } }
      }
      return running
    }
    func holders() -> [String] { automation.sessions.all.filter { $0.holds && !$0.ended }.map(\.name) }
    func until(_ done: () -> Bool) { let end = Date() + 5; while !done(), Date() < end { Thread.sleep(forTimeInterval: 0.02) } }
    let first = open("first.py", wait: nil)
    until { holders() == ["first.py"] }
    XCTAssertEqual(holders(), ["first.py"])
    // Without a wait: busy at once, naming the holder.
    let impatient = open("impatient.py", wait: nil)
    until { impatient.lock.withLock { impatient.first != nil } }
    XCTAssertEqual(impatient.lock.withLock { impatient.first?.code }, "busy")
    let a = open("a.py", wait: 10)
    until { automation.sessions.waiting.count == 1 }
    let b = open("b.py", wait: 10)
    until { automation.sessions.waiting.count == 2 }
    XCTAssertEqual(automation.sessions.waiting.map(\.why), [.holder("first.py"), .holder("first.py")])
    first.lock.withLock { first.cancel = true }
    until { holders().count == 1 && holders() != ["first.py"] }
    Thread.sleep(forTimeInterval: 0.5)
    XCTAssertEqual(holders(), ["a.py"], "the first in line, alone")
    XCTAssertEqual(automation.sessions.waiting.map(\.name), ["b.py"])
    a.lock.withLock { a.cancel = true }
    until { holders() == ["b.py"] }
    XCTAssertEqual(holders(), ["b.py"], "then the next")
    b.lock.withLock { b.cancel = true }
    impatient.lock.withLock { impatient.cancel = true }
    until { automation.sessions.all.isEmpty }
  }

  /// A request that has just come waits behind those already waiting: as a hold is let go, the first in line takes the
  /// analyzer, not one that came after it (with no place in line yet, that one once counted as first). One that nothing
  /// holds back still goes on past a request a recording holds back.
  func testARequestJustComeWaitsItsTurn() {
    let automation = Automation(session: Session(), isApp: true, version: "test")
    let holder = automation.openLocalSession(name: "first.py", pid: 1, purpose: nil, hold: true)
    let waiter = automation.openLocalSession(name: "waiter.py", pid: 2, purpose: nil, hold: false)
    let late = automation.openLocalSession(name: "late.py", pid: 3, purpose: nil, hold: false)
    defer { for id in [holder, waiter, late] { automation.closeLocalSession(id) } }
    func take(_ session: String, wait: Double) -> ControlRequest {
      var request = ControlRequest(command: "hold")
      request.session = session
      request.hold = true
      request.wait = wait
      return request
    }
    let waited = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      _ = automation.handle(take(waiter, wait: 10))
      waited.signal()
    }
    let deadline = Date().addingTimeInterval(5)
    while automation.sessions.waiting.isEmpty, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
    XCTAssertEqual(automation.sessions.waiting.map(\.name), ["waiter.py"])
    // The hold let go, and at once another program asks for it.
    var letGo = ControlRequest(command: "hold")
    letGo.session = holder
    letGo.hold = false
    XCTAssertTrue(automation.handle(letGo).ok)
    XCTAssertEqual(automation.handle(take(late, wait: 1)).code, "busy", "in line after the one waiting before it")
    XCTAssertEqual(automation.sessions.holder?.name, "waiter.py", "the first in line holds it")
    XCTAssertEqual(waited.wait(timeout: .now() + 5), .success)

    // A recording holds back a session made since, not one made before it began.
    var released = letGo
    released.session = waiter
    XCTAssertTrue(automation.handle(released).ok)
    automation.sessions.personRecordingSince = Date()
    let since = automation.openLocalSession(name: "since.py", pid: 4, purpose: nil, hold: false)
    defer { automation.closeLocalSession(since) }
    let held = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      var change = ControlRequest(command: "picture", sweeps: 0)
      change.session = since
      change.wait = 1
      _ = automation.handle(change)
      held.signal()
    }
    while automation.sessions.waiting.isEmpty, Date() < deadline + 5 { Thread.sleep(forTimeInterval: 0.01) }
    var before = ControlRequest(command: "picture", sweeps: 0)
    before.session = late
    let began = Date()
    XCTAssertTrue(automation.handle(before).ok, "made before the recording: it goes on")
    XCTAssertLessThan(Date().timeIntervalSince(began), 0.5, "past the one the recording holds back")
    XCTAssertEqual(held.wait(timeout: .now() + 5), .success)
    automation.sessions.personRecordingSince = nil
  }

  /// Requests waiting their turn go on in the order they came once the person lets go: each leaves the line from its
  /// front as it goes on. (When each one's reply then comes is the threads' affair: on a busy Mac the first let in can
  /// answer after the second.)
  func testWaitersGoOnInOrder() {
    let automation = Automation(session: Session(), isApp: true, version: "test")
    automation.sessions.keptByPerson = true
    let done = DispatchGroup()
    let line = ["first", "second", "third"]
    for name in line {
      done.enter()
      DispatchQueue.global().async {
        var request = ControlRequest(command: "picture", sweeps: 0)
        request.name = name
        request.wait = 10
        _ = automation.handle(request)
        done.leave()
      }
      // Each in line before the next comes.
      let deadline = Date().addingTimeInterval(2)
      while automation.sessions.waiting.last?.name != name, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
    }
    XCTAssertEqual(automation.sessions.waiting.map(\.name), line)
    automation.sessions.keptByPerson = false
    // The line as it empties: never one gone before one that came before it.
    var seen = [line]
    let deadline = Date().addingTimeInterval(5)
    while seen.last?.isEmpty == false, Date() < deadline {
      let now = automation.sessions.waiting.map(\.name)
      if now != seen.last { seen.append(now) }
      Thread.sleep(forTimeInterval: 0.002)
    }
    XCTAssertEqual(seen.last, [], "all went on")
    XCTAssertTrue(seen.allSatisfy { Array(line.suffix($0.count)) == $0 }, "left from the front: \(seen)")
    XCTAssertEqual(done.wait(timeout: .now() + 5), .success)
  }

  /// A session over the control socket: its first line names it, the window's asking for the analyzer back and ending
  /// the hold come as events, and it's gone from the window once the program goes.
  func testASessionOverTheSocket() throws {
    let path = folder.appendingPathComponent("control.sock")
    let automation = Automation(session: Session(), isApp: true, version: "test")
    let server = ControlServer(path: path) { request, isOpen, send in
      automation.handle(request, cancelled: { !isOpen() }, send: send)
    }
    try server.start()
    defer { server.stop() }
    var request = ControlRequest(command: "session", name: "record.py")
    request.hold = true
    request.purpose = "a test run"
    request.pid = 42
    let events = EventBox()
    let opened = try XCTUnwrap(try ControlClient.openSession(request, path: path, timeout: 5) { events.add($0) })
    XCTAssertTrue(opened.first.ok, opened.first.error ?? "")
    // Its hello: what it talks to.
    XCTAssertEqual(opened.first.type, "hello")
    XCTAssertEqual(opened.first.`protocol`, ControlReply.protocolVersion)
    XCTAssertEqual(opened.first.version, "test")
    XCTAssertEqual(opened.first.app, true)
    XCTAssertNotNil(opened.first.t)
    let id = try XCTUnwrap(opened.first.session)
    XCTAssertEqual(opened.first.holder, Holder(name: "record.py", pid: 42, purpose: "a test run"))
    XCTAssertEqual(automation.sessions.holder?.name, "record.py")
    // Another program: busy, naming the holder; a session it makes is told in its hello who holds the analyzer.
    let busy = try XCTUnwrap(
      try ControlClient.send(ControlRequest(command: "send", lines: ["version"]), path: path, timeout: 5))
    XCTAssertEqual(busy.code, "busy")
    XCTAssertEqual(busy.holder?.pid, 42)
    let another = ControlRequest(command: "session", name: "logger.py")
    let looker = try XCTUnwrap(try ControlClient.openSession(another, path: path, timeout: 5) { _ in })
    XCTAssertEqual(looker.first.holder?.name, "record.py", "the holder, not itself")
    looker.connection.end()
    // Its purpose, as it changes.
    var purpose = ControlRequest(command: "purpose")
    purpose.session = id
    purpose.purpose = "step 4 of 9"
    XCTAssertEqual(try ControlClient.send(purpose, path: path, timeout: 5)?.ok, true)
    XCTAssertEqual(automation.sessions.holder?.purpose, "step 4 of 9")
    var onEnd = ControlRequest(command: "on-end", lines: ["capture"])
    onEnd.session = id
    XCTAssertEqual(try ControlClient.send(onEnd, path: path, timeout: 5)?.code, "refused", "withheld commands too")
    onEnd.lines = ["menu 1"]
    XCTAssertEqual(try ControlClient.send(onEnd, path: path, timeout: 5)?.ok, true)
    // The window asks for it back, then ends the hold: events in the session.
    automation.sessions.askHolderToLetGo()
    XCTAssertTrue(events.wait(for: "hold.wanted", timeout: 3))
    XCTAssertEqual(automation.sessions.endHold()?.onEnd, ["menu 1"])
    XCTAssertTrue(events.wait(for: "hold.ended", timeout: 3))
    // Events as events: typed, numbered in order from 1, dated, with no "ok" on the wire.
    XCTAssertEqual(events.all.map(\.type), ["event", "event"])
    XCTAssertEqual(events.all.map(\.seq), [1, 2])
    XCTAssertTrue(events.all.allSatisfy { $0.t != nil })
    var after = ControlRequest(command: "escape")
    after.session = id
    XCTAssertEqual(try ControlClient.send(after, path: path, timeout: 5)?.code, "held")
    // The program goes: so does its session.
    opened.connection.end()
    let deadline = Date().addingTimeInterval(3)
    while !automation.sessions.all.isEmpty, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    XCTAssertTrue(automation.sessions.all.isEmpty)
  }

  /// A session's hello says who holds the analyzer as it begins, as `holder` does everywhere: the session itself when
  /// it holds it, another program, or nobody (no holder given).
  func testTheHelloNamesWhoHoldsTheAnalyzer() {
    let automation = Automation(session: Session(), isApp: true, version: "test")
    let looker = automation.openLocalSession(name: "logger.py", pid: 6, purpose: nil, hold: false)
    defer { automation.closeLocalSession(looker) }
    XCTAssertNil(automation.hello(session: looker).holder, "nobody holds it")
    let holder = automation.openLocalSession(name: "record.py", pid: 7, purpose: "step 1", hold: true)
    defer { automation.closeLocalSession(holder) }
    XCTAssertEqual(automation.hello(session: holder).holder, Holder(name: "record.py", pid: 7, purpose: "step 1"))
    XCTAssertEqual(automation.hello(session: looker).holder?.name, "record.py", "another program's hold")
  }

  /// From a program's trial: a setting read back (its usage, then its value) is a reply, the usage alone a refusal;
  /// events carry no "ok" (a program pairing replies by order mustn't take one for a reply), replies do, with the
  /// request's ref; each line says what it is (`type`) and when (`t`); a purpose needs words; the analyzer is back
  /// only after it was gone, never as a session opens, and gone says why.
  func testWhatAProgramsTrialFound() throws {
    XCTAssertNil(AnalyzerConsole.refusal("usage: rbw 0.2..850|auto\n300kHz", to: "rbw"), "rbw read back")
    XCTAssertNil(AnalyzerConsole.refusal("usage: sweeptime 0.003..60\r\n0.535", to: "sweeptime"))
    XCTAssertEqual(AnalyzerConsole.refusal("usage: rbw 0.2..850|auto", to: "rbw 9999")?.code, .refused)
    XCTAssertEqual(AnalyzerConsole.refusal("keypad active", to: "sweeptime")?.code, .keypad)

    func object(_ line: ControlReply) throws -> [String: Any] {
      try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(line.line().utf8)) as? [String: Any])
    }
    var event = ControlReply(ok: true)
    event.event = "analyzer.back"
    event.note = "The tinySA is back."
    event.seq = 3
    let sent = try object(event)
    XCTAssertNil(sent["ok"], "an event isn't a reply")
    XCTAssertEqual(sent["type"] as? String, "event")
    XCTAssertEqual(sent["seq"] as? Int, 3)
    XCTAssertEqual(try XCTUnwrap(sent["t"] as? Double), Date().timeIntervalSince1970, accuracy: 5)
    XCTAssertEqual(ControlReply.decode(event.line())?.event, "analyzer.back", "read back without its ok")
    var reply = ControlReply(ok: true)
    reply.ref = "s7"
    let answered = try object(reply)
    XCTAssertEqual(answered["type"] as? String, "reply")
    XCTAssertEqual(answered["ok"] as? Bool, true)
    XCTAssertEqual(answered["ref"] as? String, "s7")
    var dated = ControlReply(ok: true)
    dated.t = 1_795_000_123.456
    XCTAssertEqual(try object(dated)["t"] as? Double, 1_795_000_123.456, "a line's own time kept")

    let automation = Automation(session: Session(), isApp: false, version: "test")
    var asked = ControlRequest(command: "version")
    asked.ref = "r1"
    XCTAssertEqual(automation.handle(asked).ref, "r1")
    var wrong = ControlRequest(command: "dance")
    wrong.ref = "r2"
    XCTAssertEqual(automation.handle(wrong).ref, "r2", "failures too")

    let id = automation.openLocalSession(name: "record.py", pid: 1, purpose: nil, hold: false)
    var purpose = ControlRequest(command: "purpose")
    purpose.session = id
    XCTAssertEqual(automation.handle(purpose).code, "usage")
    purpose.purpose = "  "
    XCTAssertEqual(automation.handle(purpose).code, "usage")
    purpose.purpose = "step 2 of 9"
    XCTAssertTrue(automation.handle(purpose).ok)
    automation.closeLocalSession(id)

    var watch = PictureWatch()
    let live = Status(source: "tinySA ULTRA+ ZS406 · v1.4-252", note: nil, why: "usb", controllable: true)
    XCTAssertNil(live.why, "no why while live")
    let away = Status(source: "", note: "The tinySA was disconnected. Plug it in again, or switch it on.", why: "usb", controllable: false)
    XCTAssertNil(watch.event(Status(source: "", note: "Starting…", controllable: false)), "no picture yet: not gone")
    XCTAssertNil(watch.event(live), "the first picture: not back")
    let gone = try XCTUnwrap(watch.event(away))
    XCTAssertEqual(gone.event, "analyzer.gone")
    XCTAssertEqual(gone.reason, "usb")
    XCTAssertEqual(gone.note, away.note)
    XCTAssertNil(watch.event(away), "once")
    XCTAssertNil(watch.event(live, newest: Date().addingTimeInterval(-10)), "live again, but no picture since: not yet")
    let back = try XCTUnwrap(watch.event(live, newest: Date().addingTimeInterval(1)) {
      SweepRange(start: 902_000_000, stop: 928_000_000)
    })
    XCTAssertEqual(back.event, "analyzer.back")
    XCTAssertEqual(back.source, live.source)
    XCTAssertEqual(back.sweep, SweepRange(start: 902_000_000, stop: 928_000_000))
    XCTAssertNil(watch.event(live))
    let lent = Status(source: "", note: "tinysa.py is using the tinySA.", why: "lent", controllable: false)
    XCTAssertEqual(watch.event(lent)?.reason, "lent")
    XCTAssertNotNil(watch.event(live))
    XCTAssertEqual(watch.event(Status(source: "", note: "Something new", controllable: false))?.reason, "other")
  }

  /// A session's request that waits says what for, once, with its ref: the person keeping the analyzer, or another
  /// program's hold (named); the reply still says how it ended (held, busy).
  func testASessionsWaitingRequestSaysWhatFor() throws {
    let automation = Automation(session: Session(), isApp: true, version: "test")
    let id = automation.openLocalSession(name: "record.py", pid: 1, purpose: nil, hold: false)
    defer { automation.closeLocalSession(id) }
    automation.sessions.keptByPerson = true
    var request = ControlRequest(command: "picture", sweeps: 0)
    request.session = id
    request.wait = 0.6
    request.ref = "w1"
    let reply = automation.handle(request)
    XCTAssertEqual(reply.code, "held")
    XCTAssertEqual(reply.ref, "w1")
    let events = automation.events(for: id).filter { $0.event == "request.waiting" }
    XCTAssertEqual(events.count, 1, "once")
    XCTAssertEqual(events.first?.ref, "w1")
    XCTAssertEqual(events.first?.`for`, "person")
    XCTAssertNotNil(events.first?.t)
    automation.sessions.keptByPerson = false

    let holder = automation.openLocalSession(name: "other.py", pid: 2, purpose: "its test", hold: true)
    defer { automation.closeLocalSession(holder) }
    request.ref = "w2"
    XCTAssertEqual(automation.handle(request).code, "busy")
    let more = automation.events(for: id).filter { $0.event == "request.waiting" }
    XCTAssertEqual(more.map(\.`for`), ["holder"])
    XCTAssertEqual(more.first?.ref, "w2")
    XCTAssertEqual(more.first?.holder?.name, "other.py")
    request.wait = nil
    XCTAssertEqual(automation.handle(request).code, "busy", "without a wait: busy at once")
    XCTAssertEqual(automation.events(for: id).filter { $0.event == "request.waiting" }, [], "and no waiting said")
  }

  /// A session lets go of its hold and takes it back, staying on: other programs' changes go through meanwhile and
  /// wait (or are busy) once it holds again; taking it is said by the reply and a hold.granted event with its ref;
  /// taking it while another holds it waits as asked; a session whose hold the window ended can't take it back.
  func testASessionLetsGoOfTheHoldAndTakesItBack() throws {
    let automation = Automation(session: Session(), isApp: true, version: "test")
    let id = automation.openLocalSession(name: "record.py", pid: 1, purpose: nil, hold: true)
    defer { automation.closeLocalSession(id) }
    let other = automation.openLocalSession(name: "other.py", pid: 2, purpose: nil, hold: false)
    defer { automation.closeLocalSession(other) }
    var change = ControlRequest(command: "picture", sweeps: 0)
    change.session = other
    XCTAssertEqual(automation.handle(change).code, "busy")

    var letGo = ControlRequest(command: "hold")
    letGo.session = id
    letGo.hold = false
    let released = automation.handle(letGo)
    XCTAssertTrue(released.ok, released.error ?? "")
    XCTAssertEqual(released.holding, false)
    XCTAssertNil(automation.sessions.holder)
    XCTAssertEqual(automation.sessions.all.count, 2, "still on")
    XCTAssertTrue(automation.handle(change).ok, "another program's change goes through now")

    var take = letGo
    take.hold = true
    take.ref = "h1"
    let taken = automation.handle(take)
    XCTAssertTrue(taken.ok, taken.error ?? "")
    XCTAssertEqual(taken.holding, true)
    XCTAssertEqual(taken.ref, "h1")
    XCTAssertEqual(automation.sessions.holder?.name, "record.py")
    XCTAssertEqual(automation.events(for: id).filter { $0.event == "hold.granted" }.map(\.ref), ["h1"])
    XCTAssertEqual(automation.handle(change).code, "busy", "held again")
    XCTAssertTrue(automation.handle(take).holding == true, "taking it again: it holds it")
    XCTAssertEqual(automation.events(for: id).filter { $0.event == "hold.granted" }, [], "granted once")

    // Let go again; the other takes it; taking it back waits as asked, then busy.
    _ = automation.handle(letGo)
    var otherTakes = ControlRequest(command: "hold")
    otherTakes.session = other
    otherTakes.hold = true
    XCTAssertEqual(automation.handle(otherTakes).holding, true)
    take.wait = 0.5
    take.ref = "h2"
    let refused = automation.handle(take)
    XCTAssertEqual(refused.code, "busy")
    XCTAssertEqual(refused.ref, "h2")
    XCTAssertEqual(automation.events(for: id).filter { $0.event == "request.waiting" }.map(\.`for`), ["holder"])
    var otherLetsGo = otherTakes
    otherLetsGo.hold = false
    _ = automation.handle(otherLetsGo)

    // Not in a session; no hold said.
    XCTAssertEqual(automation.handle(ControlRequest(command: "hold")).code, "usage")
    var vague = ControlRequest(command: "hold")
    vague.session = id
    XCTAssertEqual(automation.handle(vague).code, "usage")

    // Ended by the window: not taken back.
    take.wait = nil
    XCTAssertEqual(automation.handle(take).holding, true)
    automation.sessions.endHold()
    XCTAssertEqual(automation.handle(take).code, "held")
  }

  /// Every session hears the person keep the analyzer and let go, and start and stop recording (once each change),
  /// told whether its own changes wait meanwhile.
  func testEverySessionHearsThePerson() {
    let automation = Automation(session: Session(), isApp: true, version: "test")
    let first = automation.openLocalSession(name: "record.py", pid: 1, purpose: nil, hold: true)
    defer { automation.closeLocalSession(first) }
    let sessions = automation.sessions
    sessions.keptByPerson = true
    sessions.keptByPerson = true
    XCTAssertEqual(automation.events(for: first).map(\.event), ["person.keeps"], "once")
    sessions.keptByPerson = false
    XCTAssertEqual(automation.events(for: first).map(\.event), ["person.released"])
    Thread.sleep(forTimeInterval: 0.01)
    sessions.personRecordingSince = Date()
    let recording = automation.events(for: first)
    XCTAssertEqual(recording.map(\.event), ["person.recording"])
    XCTAssertTrue(recording.first?.note?.contains("still go through") == true, "made before it: its work is recorded")
    let later = automation.openLocalSession(name: "logger.py", pid: 2, purpose: nil, hold: false)
    defer { automation.closeLocalSession(later) }
    sessions.personRecordingSince = nil
    XCTAssertEqual(automation.events(for: first).map(\.event), ["person.recording-ended"])
    XCTAssertEqual(automation.events(for: later).map(\.event), ["person.recording-ended"])
    sessions.personRecordingSince = Date().addingTimeInterval(-3600)  // as if it began before both were made
    XCTAssertTrue(automation.events(for: later).first?.note?.contains("wait") == true, "made since: its changes wait")
    XCTAssertTrue(automation.events(for: first).allSatisfy { $0.t != nil })
    sessions.personRecordingSince = nil
  }

  /// A session ends by asking (end): its connection's last line is session.closed, with the end's ref and why, then
  /// the app closes it; the end's reply comes once it has, and the session is gone. A program that goes away ends its
  /// session too. The app quitting ends each one, saying "app-quit".
  func testASessionEndsByAskingAndAsTheAppQuits() throws {
    let path = folder.appendingPathComponent("control.sock")
    let automation = Automation(session: Session(), isApp: true, version: "test")
    let server = ControlServer(path: path) { request, isOpen, send in
      automation.handle(request, cancelled: { !isOpen() }, send: send)
    }
    try server.start()
    defer { server.stop() }
    func open(_ name: String, _ events: EventBox) throws -> (id: String, connection: ControlClient.SessionConnection) {
      let opened = try XCTUnwrap(
        try ControlClient.openSession(ControlRequest(command: "session", name: name), path: path, timeout: 5) {
          events.add($0)
        })
      return (try XCTUnwrap(opened.first.session), opened.connection)
    }
    let events = EventBox()
    let first = try open("a.py", events)
    var end = ControlRequest(command: "end")
    end.session = first.id
    end.ref = "e1"
    let reply = try XCTUnwrap(try ControlClient.send(end, path: path, timeout: 10))
    XCTAssertTrue(reply.ok, reply.error ?? "")
    XCTAssertTrue(events.wait(for: "session.closed", timeout: 3))
    let closed = try XCTUnwrap(events.all.last)
    XCTAssertEqual(closed.reason, "ended")
    XCTAssertEqual(closed.ref, "e1")
    XCTAssertEqual(closed.files, [])
    XCTAssertEqual(closed.onEnd, [])
    first.connection.waitUntilEnded()
    XCTAssertTrue(first.connection.endedByApp, "the app closed it, after its last line")
    XCTAssertTrue(automation.sessions.all.isEmpty)
    XCTAssertEqual(try ControlClient.send(end, path: path, timeout: 5)?.code, "usage", "ended already")

    // Gone without asking: ended all the same.
    let quiet = EventBox()
    let second = try open("b.py", quiet)
    XCTAssertEqual(automation.sessions.all.count, 1)
    second.connection.end()
    var deadline = Date().addingTimeInterval(3)
    while !automation.sessions.all.isEmpty, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    XCTAssertTrue(automation.sessions.all.isEmpty)

    // The app quitting.
    let told = EventBox()
    let third = try open("c.py", told)
    automation.endSessions()
    XCTAssertTrue(told.wait(for: "session.closed", timeout: 3))
    XCTAssertEqual(told.all.last?.reason, "app-quit")
    deadline = Date().addingTimeInterval(3)
    while !third.connection.endedByApp, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    XCTAssertTrue(third.connection.endedByApp)
    XCTAssertTrue(automation.sessions.all.isEmpty)
  }

  /// `close` asked in a session: the window closes as the session ends, not at once (closing it quits the app, which
  /// would end the session under its program). Up to 1.6.4 it waited 2 s for every session to end, its own among them,
  /// then failed with busy, naming the session that asked.
  func testCloseInASessionClosesTheWindowAsTheSessionEnds() throws {
    let path = folder.appendingPathComponent("control.sock")
    let automation = Automation(session: Session(), isApp: true, version: "test")
    let closes = Locked(0)
    automation.onClose = {
      closes.value += 1
      var reply = ControlReply(ok: true)
      reply.closed = true
      return reply
    }
    let server = ControlServer(path: path) { request, isOpen, send in
      automation.handle(request, cancelled: { !isOpen() }, send: send)
    }
    try server.start()
    defer { server.stop() }
    let events = EventBox()
    let opened = try XCTUnwrap(
      try ControlClient.openSession(ControlRequest(command: "session", name: "a.py"), path: path, timeout: 5) {
        events.add($0)
      })
    var close = ControlRequest(command: "close")
    close.session = try XCTUnwrap(opened.first.session)
    let asked = Date()
    let reply = try XCTUnwrap(try ControlClient.send(close, path: path, timeout: 10))
    XCTAssertTrue(reply.ok, reply.error ?? "")
    XCTAssertEqual(reply.closed, false, "not yet")
    XCTAssertEqual(reply.note?.contains("when this session ends"), true, reply.note ?? "")
    XCTAssertLessThan(Date().timeIntervalSince(asked), 1.5, "answered at once, not after a wait for its own end")
    XCTAssertEqual(closes.value, 0, "the window stays while the session goes on")
    var end = ControlRequest(command: "end")
    end.session = close.session
    XCTAssertEqual(try ControlClient.send(end, path: path, timeout: 10)?.ok, true)
    XCTAssertTrue(events.wait(for: "session.closed", timeout: 3))
    XCTAssertEqual(events.all.last?.reason, "ended")
    let deadline = Date().addingTimeInterval(3)
    while closes.value == 0, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    XCTAssertEqual(closes.value, 1, "closed as the session ended")

    // A session that never asked leaves the window open.
    let quiet = EventBox()
    let second = try XCTUnwrap(
      try ControlClient.openSession(ControlRequest(command: "session", name: "b.py"), path: path, timeout: 5) {
        quiet.add($0)
      })
    end.session = second.first.session
    XCTAssertEqual(try ControlClient.send(end, path: path, timeout: 10)?.ok, true)
    XCTAssertTrue(quiet.wait(for: "session.closed", timeout: 3))
    Thread.sleep(forTimeInterval: 0.3)
    XCTAssertEqual(closes.value, 1)
  }

  /// Quiet access: the session holding the analyzer turns the live screen off for its hold (pictures by its rate), the
  /// window saying so; it ends with the hold. Nobody else can.
  func testTheHolderTurnsTheLiveScreenOff() {
    let session = Session()
    let automation = Automation(session: session, isApp: true, version: "test")
    let looker = automation.openLocalSession(name: "logger.py", pid: 1, purpose: nil, hold: false)
    defer { automation.closeLocalSession(looker) }
    var quiet = ControlRequest(command: "picture", sweeps: 1)
    quiet.live = false
    XCTAssertEqual(automation.handle(quiet).code, "usage", "not in a session")
    quiet.session = looker
    XCTAssertEqual(automation.handle(quiet).code, "usage", "not holding it")
    let holder = automation.openLocalSession(name: "record.py", pid: 2, purpose: "step 1", hold: true)
    defer { automation.closeLocalSession(holder) }
    quiet.session = holder
    let reply = automation.handle(quiet)
    XCTAssertTrue(reply.ok, reply.error ?? "")
    XCTAssertEqual(reply.live, false)
    XCTAssertEqual(reply.sweeps, 1)
    XCTAssertTrue(session.quiet)
    XCTAssertTrue(
      TitleBar.subtitle(recordingFor: [], using: automation.sessions.all, keptByPerson: false)
        .contains("Live screen off"))
    var letGo = ControlRequest(command: "hold")
    letGo.session = holder
    letGo.hold = false
    XCTAssertTrue(automation.handle(letGo).ok)
    XCTAssertFalse(session.quiet, "it ends with the hold")
    var live = quiet
    live.live = true
    XCTAssertEqual(automation.handle(live).code, "usage", "no longer the holder")
  }

  /// A request begun in order and finished beside the console work (a screenshot waiting for its labels): the lines
  /// after it are answered meanwhile, its reply comes when it's done, and the input's end waits for it.
  func testARequestFinishedBesideLetsTheNextLinesGoOn() {
    let order = OrderBox()
    var input = [#"{"command":"screenshot","output":"/tmp/x.png","ref":"s"}"#, "vbat"][...]
    let ending = SessionInput.run(
      next: { input.popFirst() }, peek: { input.first }, prepare: { _ in },
      carry: { request in
        var reply = ControlReply(ok: true)
        reply.ref = request.ref
        return reply
      },
      out: { order.append($0.ref ?? "?") },
      start: { request in
        guard request.command == "screenshot" else { return nil }
        return .beside {
          Thread.sleep(forTimeInterval: 0.3)  // its labels read
          var reply = ControlReply(ok: true)
          reply.ref = request.ref
          return reply
        }
      })
    XCTAssertEqual(order.names, ["2", "s"], "the console command after it first, its own reply before the end")
    XCTAssertFalse(ending.asked)
  }

  /// Peaks followed stop with their last line: whatever the hold says after it (a frame, or labels read, mid-way as it
  /// stopped) brings no line after peaks.ended.
  func testNoLineOfAFollowAfterItsLast() {
    var queued: [String] = []
    let going = Automation.Following(hold: PeakHold(readsLabels: false), events: false, ref: "f")
    going.deliver(nil, at: Date()) { queued.append($0.event ?? "?") }
    XCTAssertEqual(queued, ["peaks.changed"], "nothing held: said")
    queued.removeAll()
    let followed = Automation.Following(hold: PeakHold(readsLabels: false), events: false, ref: "f")
    var ended = ControlReply(ok: true)
    ended.event = "peaks.ended"
    followed.stop(last: ended) { queued.append($0.event ?? "?") }
    followed.deliver(nil, at: Date()) { queued.append($0.event ?? "?") }
    XCTAssertEqual(queued, ["peaks.ended"], "its last line last, nothing after it")
  }

  /// While the screen's labels are unknown, a follow says whether they're being read or can't be, as that changes: a
  /// hold whose labels aren't read and none is under way (as after a read that failed) says "unreadable", no peaks.
  func testAFollowSaysWhenItsLabelsCantBeRead() throws {
    let hold = PeakHold(readsLabels: false)
    hold.add(try Fixture.screen("screen-915.png"), at: Date())
    XCTAssertNil(hold.state?.scale)
    XCTAssertFalse(hold.readingLabels)
    let followed = Automation.Following(hold: hold, events: false, ref: "f")
    var lines: [ControlReply] = []
    followed.deliver(hold.state, at: Date()) { lines.append($0) }
    followed.deliver(hold.state, at: Date()) { lines.append($0) }
    XCTAssertEqual(lines.map(\.labels), ["unreadable"], "said once, as it doesn't change")
    XCTAssertNil(lines.first?.peaks, "unknown, so none given")
  }

  /// Which of a session's requests run beside its console work: none that use the console (a recording's own span is
  /// set through it, a screenshot shows the screen as the commands before it left it), nor what must stay in order.
  func testWhatRunsBesideTheConsoleWork() {
    for command in ["record-stop", "capture", "status", "version", "record", "peaks"] {
      XCTAssertTrue(Automation.runsBeside(ControlRequest(command: command)), command)
    }
    for command in [
      "send", "escape", "sweep", "screenshot", "picture", "record-start", "clear-peaks", "purpose", "on-end", "close",
      "session",
    ] {
      XCTAssertFalse(Automation.runsBeside(ControlRequest(command: command)), command)
    }
    XCTAssertFalse(Automation.runsBeside(ControlRequest(command: "record", start: 902_000_000, stop: 928_000_000)))
    var clean = ControlRequest(command: "record", seconds: 10)
    clean.cleanStart = true
    XCTAssertFalse(Automation.runsBeside(clean), "a clean start's clear goes in order with the console work")
    var follow = ControlRequest(command: "peaks")
    follow.follow = true
    XCTAssertFalse(Automation.runsBeside(follow), "following starts in order")
  }

  /// The app quitting: every session ended, its end commands taken once (its own end then sends nothing twice), the
  /// hold let go of.
  func testTheAppQuittingEndsEverySession() {
    let session = Session()
    let automation = Automation(session: session, isApp: true, version: "test")
    let holder = automation.openLocalSession(name: "record.py", pid: 1, purpose: nil, hold: true)
    _ = automation.openLocalSession(name: "logger.py", pid: 2, purpose: nil, hold: false)
    var onEnd = ControlRequest(command: "on-end", lines: ["resume"])
    onEnd.session = holder
    XCTAssertTrue(automation.handle(onEnd).ok)
    XCTAssertTrue(session.keepsAnalyzer)
    let began = Date()
    automation.endSessions(endCommandsTimeout: 1)
    XCTAssertLessThan(Date().timeIntervalSince(began), 3, "its own sessions not waited for, the analyzer away")
    XCTAssertTrue(automation.sessions.all.isEmpty)
    XCTAssertFalse(session.keepsAnalyzer)
  }

  /// Failures say what kind they are with the codes there are: wrong requests usage, a missing picture or nothing to
  /// capture unavailable.
  func testFailuresHaveTheirCodes() {
    let automation = Automation(session: Session(), isApp: true, version: "test")
    automation.pictureWait = 0.2
    XCTAssertEqual(automation.handle(ControlRequest(command: "record", output: "/tmp/x.gif")).code, "usage")
    XCTAssertEqual(automation.handle(ControlRequest(command: "record", seconds: 5, output: "x.gif")).code, "usage")
    XCTAssertEqual(automation.handle(ControlRequest(command: "record", seconds: 5, output: "/nope/x.gif")).code, "usage")
    XCTAssertEqual(automation.handle(ControlRequest(command: "record", seconds: 5, output: "/tmp/x.gif")).code, "unavailable")
    XCTAssertEqual(automation.handle(ControlRequest(command: "peaks", seconds: 1)).code, "unavailable")
    XCTAssertEqual(automation.handle(ControlRequest(command: "peaks", seconds: 9999)).code, "usage")
    XCTAssertEqual(automation.handle(ControlRequest(command: "capture", output: "/tmp/x.gif")).code, "unavailable")
    XCTAssertEqual(automation.handle(ControlRequest(command: "sweep", start: 928_000_000, stop: 902_000_000)).code, "usage")
  }

  /// close: nothing to close with no window; the app's answer otherwise.
  func testClose() {
    let automation = Automation(session: Session(), isApp: false, version: "test")
    let none = automation.handle(ControlRequest(command: "close"))
    XCTAssertTrue(none.ok)
    XCTAssertNotNil(none.note)
    automation.onClose = {
      var reply = ControlReply(ok: true)
      reply.closed = true
      return reply
    }
    XCTAssertEqual(automation.handle(ControlRequest(command: "close")).closed, true)
    let version = automation.handle(ControlRequest(command: "version"))
    for feature in ["session", "hold", "purpose", "on-end", "events", "wait", "show", "close"] {
      XCTAssertTrue(version.features?.contains(feature) == true, feature)
    }
  }

  /// The session protocol on the control socket itself: after its first line, a session's connection takes its
  /// requests as `send --stdin` does. Written together with the session request, none is lost; each is answered there
  /// by its ref (a plain line's: its number, counted from the line after the session request), plain lines written
  /// together as one job, each answered on its own; `end` ends it, session.closed carrying its ref.
  func testASessionsConnectionTakesItsRequests() throws {
    let path = folder.appendingPathComponent("control.sock")
    let automation = Automation(session: Session(), isApp: true, version: "test")
    automation.pictureWait = 0.3  // no analyzer: its commands fail at once, not after 15 s
    let server = ControlServer(path: path) { request, connection in automation.handle(request, on: connection) }
    try server.start()
    defer { server.stop() }
    let lines = [
      #"{"command":"session","name":"socket.py"}"#,
      #"{"command":"status","ref":"s"}"#,
      "vbat", "version",
      #"{"command":"purpose","purpose":"step 2","ref":"p"}"#,
      #"{"command":"status","colour":"red","ref":"bad"}"#,
      #"{"command":"session","name":"inside","ref":"nested"}"#,
      #"{"command":"end","ref":"z"}"#,
      "after the end: not read",
    ]
    let got = try Self.converse(path, writing: lines.joined(separator: "\n") + "\n")
    XCTAssertEqual(got.first?.type, "hello")
    var replies: [String: ControlReply] = [:]
    for reply in got where reply.type == "reply" { replies[reply.ref ?? "?"] = reply }
    XCTAssertEqual(Set(replies.keys), ["s", "2", "3", "p", "bad", "nested"], "each by its ref, and only those")
    XCTAssertEqual(replies["nested"]?.code, "usage", "no session inside a session")
    XCTAssertEqual(replies["s"]?.ok, true)
    XCTAssertEqual(replies["s"]?.sessions?.first?.name, "socket.py", "asked in the session, as the session")
    XCTAssertEqual(replies["2"]?.code, replies["3"]?.code, "one job: the analyzer isn't there, so both fail alike")
    XCTAssertEqual(replies["2"]?.ok, false)
    XCTAssertEqual(replies["p"]?.ok, true)
    XCTAssertEqual(replies["bad"]?.code, "usage")
    XCTAssertEqual(replies["bad"]?.field, "colour")
    let closed = try XCTUnwrap(got.last)
    XCTAssertEqual(closed.event, "session.closed")
    XCTAssertEqual(closed.reason, "ended")
    XCTAssertEqual(closed.ref, "z")
    XCTAssertTrue(automation.sessions.all.isEmpty)
  }

  /// The input's end ends a session on the socket too: a program that closes its sending side gets session.closed
  /// ("ended") and its replies first; one that goes away is gone.
  func testASessionOnTheSocketEndsWithItsInput() throws {
    let path = folder.appendingPathComponent("control.sock")
    let automation = Automation(session: Session(), isApp: true, version: "test")
    let server = ControlServer(path: path) { request, connection in automation.handle(request, on: connection) }
    try server.start()
    defer { server.stop() }
    let got = try Self.converse(
      path, writing: #"{"command":"session","name":"halfway.py"}"# + "\n" + #"{"command":"status","ref":"s"}"# + "\n",
      closingSendingSide: true)
    XCTAssertEqual(got.filter { $0.type == "reply" }.map(\.ref), ["s"])
    XCTAssertEqual(got.last?.event, "session.closed")
    XCTAssertEqual(got.last?.reason, "ended")
    // Gone: its connection closed whole after its hello.
    let fd = try ControlClient.connect(path)
    XCTAssertTrue(ControlClient.write(#"{"command":"session","name":"gone.py"}"# + "\n", to: fd))
    XCTAssertEqual(ControlClient.LineReader(fd: fd).next(timeout: 5).flatMap(ControlReply.decode)?.type, "hello")
    XCTAssertEqual(automation.sessions.all.map(\.name), ["gone.py"])
    close(fd)
    let deadline = Date().addingTimeInterval(5)
    while !automation.sessions.all.isEmpty, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    XCTAssertTrue(automation.sessions.all.isEmpty, "its session ended with it")
  }

  /// A request of a session that has ended (or never was) is refused, not carried out after it: a program gone leaves
  /// what it wrote unread, and a script's stale TINYSA_SCREEN_SESSION names no session.
  func testAnEndedSessionsRequestsAreRefused() {
    let automation = Automation(session: Session(), isApp: true, version: "test")
    let id = automation.openLocalSession(name: "gone.py", pid: 42, purpose: nil, hold: false)
    var purpose = ControlRequest(command: "purpose")
    purpose.session = id
    purpose.purpose = "step 1"
    purpose.ref = "p"
    XCTAssertEqual(automation.handle(purpose).ok, true, "while it lasts")
    _ = automation.closeLocalSession(id)
    let after = automation.handle(purpose)
    XCTAssertEqual(after.code, "cancelled")
    XCTAssertEqual(after.ref, "p")
    purpose.session = UUID().uuidString
    XCTAssertEqual(automation.handle(purpose).code, "cancelled", "no such session")
  }

  /// A relative output in a session's request: from the program's folder (`cwd`), else the home folder.
  func testASessionsRelativeOutputs() {
    XCTAssertEqual(SessionInput.absolute("a.gif", from: "/tmp/work"), "/tmp/work/a.gif")
    XCTAssertEqual(SessionInput.absolute("/x/a.gif", from: "/tmp/work"), "/x/a.gif")
    XCTAssertEqual(SessionInput.absolute("~/a.gif", from: "/tmp/work"), NSHomeDirectory() + "/a.gif")
    XCTAssertEqual(SessionInput.absolute("gifs/a.gif", from: nil), NSHomeDirectory() + "/gifs/a.gif")
  }

  /// Writes to the socket and reads every line back up to session.closed (or the connection's end).
  static func converse(_ path: URL, writing text: String, closingSendingSide: Bool = false) throws -> [ControlReply] {
    let fd = try ControlClient.connect(path)
    defer { close(fd) }
    XCTAssertTrue(ControlClient.write(text, to: fd))
    if closingSendingSide { shutdown(fd, SHUT_WR) }
    let reader = ControlClient.LineReader(fd: fd)
    var got: [ControlReply] = []
    while let line = reader.next(timeout: 20) {
      guard let reply = ControlReply.decode(line) else { continue }
      got.append(reply)
      if reply.event == "session.closed" { break }
    }
    return got
  }
}

private final class OrderBox: @unchecked Sendable {
  private let lock = NSLock()
  private var list: [String] = []
  func append(_ name: String) { lock.locked { list.append(name) } }
  var names: [String] { lock.locked { list } }
}

private final class EventBox: @unchecked Sendable {
  private let lock = NSLock()
  private var events: [ControlReply] = []
  func add(_ event: ControlReply) { lock.locked { events.append(event) } }
  var all: [ControlReply] { lock.locked { events } }
  func wait(for name: String, timeout: TimeInterval) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if lock.locked({ events.contains { $0.event == name } }) { return true }
      Thread.sleep(forTimeInterval: 0.05)
    }
    return false
  }
}
