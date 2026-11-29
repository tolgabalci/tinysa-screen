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
    XCTAssertEqual(sessions.takeEvents(holder.id).map(\.event), ["wanted"])
    XCTAssertEqual(sessions.takeEvents(holder.id), [], "taken once")
    let ended = sessions.endHold()
    XCTAssertEqual(ended?.holder.name, "record.py")
    XCTAssertEqual(ended?.onEnd, ["menu 1"])
    XCTAssertNil(sessions.holder, "the window ended it: nobody holds the analyzer")
    XCTAssertEqual(sessions.takeEvents(holder.id).map(\.event), ["ended"])
    XCTAssertEqual(sessions.remove(holder.id), [], "its end commands were sent when the window ended it")
    XCTAssertEqual(sessions.remove(looker.id), [])
    XCTAssertTrue(sessions.all.isEmpty)
    XCTAssertGreaterThanOrEqual(changes, 5)
  }

  /// Programs waiting their turn, in the order they came, each told apart; the person's recording counted only as it
  /// starts and stops.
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
    XCTAssertEqual(TitleBar.subtitle(recordingFor: [], using: [], keptByPerson: true), "Kept to yourself: programs wait")
    let waiter = Sessions.Waiter(name: "record.py", why: .person, ticket: 1)
    let again = Sessions.Waiter(name: "record.py", why: .person, ticket: 2)
    XCTAssertEqual(
      TitleBar.subtitle(recordingFor: [], using: [], keptByPerson: true, waiting: [waiter, again]),
      "record.py waiting (Keep the tinySA to Myself)")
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
    XCTAssertEqual(other.error, "record.py (process 8) holds the tinySA: step 3")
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
      recordingReply.error, "The person at tinySA Screen's window is recording: changes to the tinySA wait until it's done")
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

  /// Requests waiting their turn go on in the order they came once the person lets go.
  func testWaitersGoOnInOrder() {
    let automation = Automation(session: Session(), isApp: true, version: "test")
    automation.sessions.keptByPerson = true
    let order = OrderBox()
    let done = DispatchGroup()
    for name in ["first", "second", "third"] {
      done.enter()
      DispatchQueue.global().async {
        var request = ControlRequest(command: "picture", sweeps: 0)
        request.name = name
        request.wait = 10
        _ = automation.handle(request)
        order.append(name)
        done.leave()
      }
      // Each in line before the next comes.
      let deadline = Date().addingTimeInterval(2)
      while automation.sessions.waiting.last?.name != name, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
    }
    XCTAssertEqual(automation.sessions.waiting.map(\.name), ["first", "second", "third"])
    automation.sessions.keptByPerson = false
    XCTAssertEqual(done.wait(timeout: .now() + 5), .success)
    XCTAssertEqual(order.names, ["first", "second", "third"])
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
    let id = try XCTUnwrap(opened.first.session)
    XCTAssertEqual(opened.first.holder, Holder(name: "record.py", pid: 42, purpose: "a test run"))
    XCTAssertEqual(automation.sessions.holder?.name, "record.py")
    // Another program: busy, naming the holder.
    let busy = try XCTUnwrap(
      try ControlClient.send(ControlRequest(command: "send", lines: ["version"]), path: path, timeout: 5))
    XCTAssertEqual(busy.code, "busy")
    XCTAssertEqual(busy.holder?.pid, 42)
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
    XCTAssertTrue(events.wait(for: "wanted", timeout: 3))
    XCTAssertEqual(automation.sessions.endHold()?.onEnd, ["menu 1"])
    XCTAssertTrue(events.wait(for: "ended", timeout: 3))
    var after = ControlRequest(command: "escape")
    after.session = id
    XCTAssertEqual(try ControlClient.send(after, path: path, timeout: 5)?.code, "held")
    // The program goes: so does its session.
    opened.connection.end()
    let deadline = Date().addingTimeInterval(3)
    while !automation.sessions.all.isEmpty, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    XCTAssertTrue(automation.sessions.all.isEmpty)
  }

  /// From a program's trial: a setting read back (its usage, then its value) is a reply, the usage alone a refusal;
  /// events carry no "ok" (a program pairing replies by order mustn't take one for a reply), replies do, with the
  /// request's id; a purpose needs words; the analyzer is back only after it was gone, never as a session opens.
  func testWhatAProgramsTrialFound() {
    XCTAssertNil(AnalyzerConsole.refusal("usage: rbw 0.2..850|auto\n300kHz", to: "rbw"), "rbw read back")
    XCTAssertNil(AnalyzerConsole.refusal("usage: sweeptime 0.003..60\r\n0.535", to: "sweeptime"))
    XCTAssertEqual(AnalyzerConsole.refusal("usage: rbw 0.2..850|auto", to: "rbw 9999")?.code, .refused)
    XCTAssertEqual(AnalyzerConsole.refusal("keypad active", to: "sweeptime")?.code, .keypad)

    var event = ControlReply(ok: true)
    event.event = "back"
    event.note = "The tinySA is back"
    XCTAssertEqual(event.line(), #"{"event":"back","note":"The tinySA is back"}"#)
    var following = ControlReply(ok: true)
    following.event = "following"
    XCTAssertTrue(following.line().contains(#""ok":true"#), "a reply, not an event")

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
    XCTAssertNil(watch.event(picture: false, note: "Starting…"), "no picture yet as it opens: not gone")
    XCTAssertNil(watch.event(picture: true, note: nil), "the first picture: not back")
    XCTAssertEqual(watch.event(picture: false, note: "The tinySA went away")?.event, "gone")
    XCTAssertNil(watch.event(picture: false, note: "The tinySA went away"), "once")
    XCTAssertEqual(watch.event(picture: true, note: nil)?.event, "back")
    XCTAssertNil(watch.event(picture: true, note: nil))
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
    automation.endSessions(within: 1)
    XCTAssertLessThan(Date().timeIntervalSince(began), 3, "within its time, the analyzer away")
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
  func wait(for name: String, timeout: TimeInterval) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if lock.locked({ events.contains { $0.event == name } }) { return true }
      Thread.sleep(forTimeInterval: 0.05)
    }
    return false
  }
}
