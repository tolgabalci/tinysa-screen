import ImageIO
import XCTest

@testable import TinySAKit

final class IntegrationTests: XCTestCase {
  /// Text recognition made ready first, untimed: these tests wait a limited time for labels (`VisionWarm`).
  override class func setUp() {
    super.setUp()
    VisionWarm.once()
  }

  private var home: URL!
  private var saved: URL!
  /// The screen a test's feeder shows (`show`), sent again every 0.4 s once `feeding` has started it, as a feeder sends
  /// a picture each sweep: a picture stays live, and a hold has frames after it.
  private let showing = Locked("")
  /// Held while a picture is put, so the feeder never puts the screen before a switch after it.
  private let putting = NSLock()
  private let feederStops = Flag()
  private let feederStopped = DispatchSemaphore(value: 0)
  private var feederRuns = false

  override func setUpWithError() throws {
    saved = Integration.home
    home = FileManager.default.temporaryDirectory.appendingPathComponent("tinysa-screen-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    Integration.home = home
  }

  override func tearDownWithError() throws {
    // The feeder stopped first, so it never writes anywhere once the test's home is gone.
    feederStops.set()
    if feederRuns { _ = feederStopped.wait(timeout: .now() + 5) }
    Integration.home = saved
    try? FileManager.default.removeItem(at: home)
  }

  /// A process that runs while the test does, other than the test's own: ended with the test, however long that takes
  /// (a feeder named in the state file counts only while its process runs; one that ended half way, on a busy Mac,
  /// left the session to look for the analyzer on USB).
  private func otherProcess() throws -> Process {
    let sleeper = Process()
    sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
    sleeper.arguments = ["3600"]
    try sleeper.run()
    addTeardownBlock { sleeper.terminate() }
    return sleeper
  }

  func testBorrowRequest() throws {
    XCTAssertNil(BorrowRequest.current(), "No file, no request")
    let other = try otherProcess()
    try "\(other.processIdentifier) record.py\n".write(to: Integration.borrowFile, atomically: true, encoding: .utf8)
    XCTAssertEqual(BorrowRequest.current(), BorrowRequest(pid: other.processIdentifier, name: "record.py"))
    try "\(getpid()) myself".write(to: Integration.borrowFile, atomically: true, encoding: .utf8)
    XCTAssertNil(BorrowRequest.current(), "This process's own request")
    other.terminate()
    other.waitUntilExit()
    try "\(other.processIdentifier) gone".write(to: Integration.borrowFile, atomically: true, encoding: .utf8)
    XCTAssertNil(BorrowRequest.current(), "A process that has ended")
  }

  func testFeeder() throws {
    XCTAssertNil(FeedState.current(), "No state, no feeder")
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    func state(_ json: String) throws { try json.write(to: Integration.stateFile, atomically: true, encoding: .utf8) }
    try state(#"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor"}"#)
    XCTAssertEqual(FeedState.current()?.name, "Monitor")
    try state(#"{"state": "lent", "program": "record.py", "pid": \#(other.processIdentifier)}"#)
    XCTAssertEqual(FeedState.current()?.program, "record.py")
    try state(#"{"state": "stopped", "pid": \#(other.processIdentifier)}"#)
    XCTAssertNil(FeedState.current(), "A feeder that stopped")
    try state(#"{"state": "holding"}"#)
    XCTAssertNil(FeedState.current(), "No process to check")
  }

  /// tinySA Screen's own request to borrow the analyzer: made only where none stands, cleared only if it's its own.
  func testOwnBorrow() throws {
    XCTAssertTrue(OwnBorrow.ask())
    XCTAssertTrue(OwnBorrow.asked)
    XCTAssertEqual(try String(contentsOf: Integration.borrowFile, encoding: .utf8), "\(getpid()) tinySA Screen\n")
    XCTAssertTrue(OwnBorrow.ask(), "Asked already")
    OwnBorrow.end()
    XCTAssertFalse(FileManager.default.fileExists(atPath: Integration.borrowFile.path))

    let other = try otherProcess()
    try "\(other.processIdentifier) record.py\n".write(to: Integration.borrowFile, atomically: true, encoding: .utf8)
    XCTAssertFalse(OwnBorrow.ask(), "Another running program's request goes first")
    OwnBorrow.end()
    XCTAssertEqual(
      try String(contentsOf: Integration.borrowFile, encoding: .utf8), "\(other.processIdentifier) record.py\n",
      "Never removed or written over")
    other.terminate()
    other.waitUntilExit()
    XCTAssertTrue(OwnBorrow.ask(), "A request left by a program that ended is cleared")
    XCTAssertTrue(OwnBorrow.asked)
    OwnBorrow.end()

    // A note being written (empty a moment, as an exclusive create leaves it) stands; one left empty for long doesn't.
    FileManager.default.createFile(atPath: Integration.borrowFile.path, contents: Data())
    XCTAssertFalse(OwnBorrow.ask(), "A note on its way")
    XCTAssertEqual(try Data(contentsOf: Integration.borrowFile), Data(), "Left as it is")
    try FileManager.default.setAttributes(
      [.modificationDate: Date().addingTimeInterval(-10)], ofItemAtPath: Integration.borrowFile.path)
    XCTAssertTrue(OwnBorrow.ask(), "An empty note left long ago")
    OwnBorrow.end()
    XCTAssertFalse(
      FileManager.default.fileExists(atPath: Integration.borrowFile.path + ".\(getpid()).part"), "No part left over")
  }

  /// The window's choice of the analyzer's markers for a feeder: `on` with no file, as before the window said anything.
  func testFeedMarkers() throws {
    XCTAssertTrue(FeedMarkers.wanted)
    FeedMarkers.want(false)
    XCTAssertEqual(try String(contentsOf: Integration.markersFile, encoding: .utf8), "off\n")
    XCTAssertFalse(FeedMarkers.wanted)
    FeedMarkers.want(true)
    XCTAssertEqual(try String(contentsOf: Integration.markersFile, encoding: .utf8), "on\n")
    XCTAssertTrue(FeedMarkers.wanted)
  }

  func testAFeederSaysWhatItDidWithTheMarkers() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    func state(_ json: String) throws { try json.write(to: Integration.stateFile, atomically: true, encoding: .utf8) }
    try state(#"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor", "markers": "off"}"#)
    XCTAssertEqual(FeedState.current()?.markers, "off")
    try state(#"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor"}"#)
    XCTAssertNil(FeedState.current()?.markers, "A feeder that doesn't follow the window's choice")
    try state(#"{"state": "lent", "program": "tinySA Screen", "pid": \#(other.processIdentifier)}"#)
    XCTAssertEqual(FeedState.current()?.lentToUs, true)
    try state(#"{"state": "lent", "program": "record.py", "pid": \#(other.processIdentifier)}"#)
    XCTAssertEqual(FeedState.current()?.lentToUs, false)
  }

  /// A span asked for while a feeder holds a tinySA Ultra: the session asks the feeder for the analyzer with its own
  /// request, and takes the request back as it stops. Another program's request goes first.
  func testASpanBorrowsTheAnalyzerFromItsFeeder() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor"}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    func wait(for condition: () -> Bool) {
      let deadline = Date() + 5
      while !condition(), Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
    }
    let session = Session()
    session.devices = { [Device(path: "/dev/null-tinysa", product: "tinySA4", serialNumber: nil)] }
    session.start()
    defer { session.stop() }
    wait { session.status.feeder == "Monitor" && session.status.borrowable }
    XCTAssertTrue(session.status.borrowable, "A feeder with a tinySA Ultra on USB lends it")
    XCTAssertTrue(session.status.settable)

    // Another program's request stands: the span waits for it, not written over.
    let recorder = try otherProcess()
    try "\(recorder.processIdentifier) record.py\n".write(to: Integration.borrowFile, atomically: true, encoding: .utf8)
    session.sweep(SweepRange(start: 860_000_000, stop: 960_000_000)) { _ in }
    Thread.sleep(forTimeInterval: 0.6)
    XCTAssertEqual(
      try String(contentsOf: Integration.borrowFile, encoding: .utf8), "\(recorder.processIdentifier) record.py\n")

    // Once it's gone, the session asks for the analyzer itself.
    try FileManager.default.removeItem(at: Integration.borrowFile)
    wait { OwnBorrow.asked }
    XCTAssertTrue(OwnBorrow.asked, "tinySA Screen's request: \((try? String(contentsOf: Integration.borrowFile, encoding: .utf8)) ?? "none")")
    session.stop()
    XCTAssertFalse(FileManager.default.fileExists(atPath: Integration.borrowFile.path), "Its request taken back as it stops")
  }

  /// The app's own upkeep of the tinySA (tinySA Markers' placements and hand-back, Trace 2's reads and writes) never
  /// borrows it from a feeder: it fails at once, and no request is made. A borrow would leave the markers it set fixed
  /// under the feeder.
  func testTheAppsOwnUpkeepDoesntBorrowTheAnalyzer() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor"}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    let session = Session()
    session.devices = { [Device(path: "/dev/null-tinysa", product: "tinySA4", serialNumber: nil)] }
    session.start()
    defer { session.stop() }
    let deadline = Date() + 5
    while !(session.status.feeder == "Monitor" && session.status.borrowable), Date() < deadline {
      Thread.sleep(forTimeInterval: 0.02)
    }
    XCTAssertTrue(session.status.borrowable)
    let started = Date()
    guard case .failure(.unavailable(let why)) = session.console(["marker 1 300000000"], timeout: 5, borrows: false)
    else { return XCTFail("sent") }
    XCTAssertEqual(why, "Another program has the tinySA.")
    guard case .failure = session.between(["data 1"], timeout: 5, unchangedSince: nil).result else {
      return XCTFail("read")
    }
    XCTAssertLessThan(Date().timeIntervalSince(started), 3, "at once")
    XCTAssertFalse(OwnBorrow.asked)
  }

  /// Lent the analyzer by its feeder, the session finds it doesn't answer (here a port that isn't one): the work fails
  /// at once, saying why, and the note goes, rather than holding the feeder lent until the time limit.
  func testABorrowedAnalyzerThatDoesntAnswerIsGivenBackAtOnce() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    func feeder(_ state: String, _ program: String = "") throws {
      try #"{"state": "\#(state)", "program": "\#(program)", "pid": \#(other.processIdentifier), "name": "Monitor"}"#
        .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    }
    try feeder("holding")
    let session = Session()
    session.devices = { [Device(path: "/nonexistent/tinysa-test-port", product: "tinySA4", serialNumber: nil)] }
    session.start()
    defer { session.stop() }
    let deadline = Date() + 5
    while !session.status.borrowable, Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
    let failed = DispatchSemaphore(value: 0)
    let reason = ResultBox()
    session.sweep(SweepRange(start: 860_000_000, stop: 960_000_000)) { result in
      reason.set(result)
      failed.signal()
    }
    while !OwnBorrow.asked, Date() < deadline + 5 { Thread.sleep(forTimeInterval: 0.02) }
    XCTAssertTrue(OwnBorrow.asked)
    try feeder("lent", Integration.ownName)  // the feeder lends it
    XCTAssertEqual(failed.wait(timeout: .now() + 8), .success, "Given up within seconds, not the 30 s limit")
    guard case let .failure(error) = reason.get() else { return XCTFail("\(String(describing: reason.get()))") }
    XCTAssertTrue("\(error)".contains("didn't answer"), "\(error)")
    XCTAssertFalse(FileManager.default.fileExists(atPath: Integration.borrowFile.path), "Its note gone")
  }

  /// Two tinySA Ultras on USB, a feeder holding one: the borrow opens the one whose port the feeder had open as it was
  /// asked (here neither opens, being no ports), never the other; with that not known, it opens neither and says why.
  func testABorrowOpensTheAnalyzerItsFeederLent() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    func feeder(_ state: String, _ program: String = "") throws {
      try #"{"state": "\#(state)", "program": "\#(program)", "pid": \#(other.processIdentifier), "name": "Monitor"}"#
        .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    }
    final class Ports: @unchecked Sendable {
      let lock = NSLock()
      var heldByFeeder: String?
      var looked: [String] = []
    }
    for held in ["/nonexistent/tinysa-b", nil] {
      try feeder("holding")
      let ports = Ports()
      ports.heldByFeeder = held
      let session = Session()
      session.devices = {
        [
          Device(path: "/nonexistent/tinysa-a", product: "tinySA4", serialNumber: nil),
          Device(path: "/nonexistent/tinysa-b", product: "tinySA4", serialNumber: nil),
        ]
      }
      session.portUsers = { path in
        ports.lock.lock()
        defer { ports.lock.unlock() }
        ports.looked.append(path)
        return path == ports.heldByFeeder ? ["Monitor"] : []
      }
      session.start()
      let deadline = Date() + 5
      while !session.status.borrowable, Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
      let failed = DispatchSemaphore(value: 0)
      let reason = ResultBox()
      session.sweep(SweepRange(start: 860_000_000, stop: 960_000_000)) { result in
        reason.set(result)
        failed.signal()
      }
      while !OwnBorrow.asked, Date() < deadline + 5 { Thread.sleep(forTimeInterval: 0.02) }
      XCTAssertTrue(OwnBorrow.asked)
      ports.lock.lock()
      ports.heldByFeeder = nil  // the feeder lets go of it as it lends it
      ports.looked.removeAll()
      ports.lock.unlock()
      try feeder("lent", Integration.ownName)
      XCTAssertEqual(failed.wait(timeout: .now() + 8), .success)
      session.stop()
      guard case let .failure(error) = reason.get() else { return XCTFail("\(String(describing: reason.get()))") }
      ports.lock.lock()
      let looked = ports.looked
      ports.lock.unlock()
      if held != nil {
        XCTAssertTrue("\(error)".contains("didn't answer"), "\(error)")
        XCTAssertTrue(looked.contains("/nonexistent/tinysa-b"), "The feeder's: \(looked)")
        XCTAssertFalse(looked.contains("/nonexistent/tinysa-a"), "Not the other one: \(looked)")
      } else {
        XCTAssertTrue("\(error)".contains("can't tell which one Monitor uses"), "\(error)")
        XCTAssertTrue(looked.isEmpty, "Neither opened: \(looked)")
      }
      XCTAssertFalse(FileManager.default.fileExists(atPath: Integration.borrowFile.path), "Its note gone")
    }
  }

  /// An original tinySA fed by the feeder and an idle tinySA Ultra beside it: spans aren't offered, and one asked for
  /// fails at once (the Ultra isn't the analyzer whose pictures show); the feeder holding the Ultra, they are.
  func testAnIdleUltraBesideTheFeedersOriginalTinySAIsntBorrowed() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor"}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    // The third: the feeder opens the original's port a moment after it says it holds it (spans offered meanwhile, the
    // port looked at every few seconds): a span asked for then still isn't borrowed from it.
    for (held, offered, late) in [
      ("/nonexistent/tinysa-original", false, false), ("/nonexistent/tinysa-ultra", true, false),
      ("/nonexistent/tinysa-original", true, true),
    ] {
      let session = Session()
      session.devices = {
        [
          Device(path: "/nonexistent/tinysa-original", product: "tinySA", serialNumber: nil),
          Device(path: "/nonexistent/tinysa-ultra", product: "tinySA4", serialNumber: nil),
        ]
      }
      let opened = Date() + (late ? 0.2 : 0)
      session.portUsers = { $0 == held && Date() >= opened ? ["Monitor"] : [] }
      session.start()
      let deadline = Date() + 5
      while session.status.feeder != "Monitor", Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
      Thread.sleep(forTimeInterval: 0.3)
      XCTAssertEqual(session.status.borrowable, offered, held)
      if held.hasSuffix("original") {
        let failed = DispatchSemaphore(value: 0)
        let reason = ResultBox()
        session.sweep(SweepRange(start: 860_000_000, stop: 960_000_000)) { result in
          reason.set(result)
          failed.signal()
        }
        XCTAssertEqual(failed.wait(timeout: .now() + 3), .success, "At once")
        guard case let .failure(error) = reason.get() else { return XCTFail("\(String(describing: reason.get()))") }
        XCTAssertTrue("\(error)".contains("need a tinySA Ultra"), "\(error)")
        XCTAssertFalse(OwnBorrow.asked, "Not asked of the feeder")
      }
      session.stop()
    }
  }

  /// A feeder that doesn't lend the analyzer (written before lending was asked of feeders): the first span waits the
  /// lending time out and says why; after that the feeder isn't offered as one that lends, and spans fail at once.
  func testAFeederThatDoesntLendIsNotAskedAgain() throws {
    try onlyOnDemand("feeder")  // waits out the real lending and picture times
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Old Feeder"}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    let session = Session()
    session.devices = { [Device(path: "/nonexistent/tinysa-test-port", product: "tinySA4", serialNumber: nil)] }
    session.start()
    defer { session.stop() }
    let deadline = Date() + 5
    while !session.status.borrowable, Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
    XCTAssertTrue(session.status.borrowable, "Offered until it's known not to lend")
    let started = Date()
    let first = session.sweep(SweepRange(start: 860_000_000, stop: 960_000_000), timeout: 20)
    guard case let .failure(error) = first else { return XCTFail("\(first)") }
    XCTAssertTrue("\(error)".contains("doesn't lend"), "\(error)")
    XCTAssertFalse(session.status.lends, "Known not to lend as the work hears why (the window doesn't offer to retry)")
    XCTAssertGreaterThan(Date().timeIntervalSince(started), Session.lendWait - 1)
    XCTAssertFalse(FileManager.default.fileExists(atPath: Integration.borrowFile.path), "Its note gone")
    let settled = Date() + 2
    while session.status.borrowable, Date() < settled { Thread.sleep(forTimeInterval: 0.02) }
    XCTAssertFalse(session.status.borrowable)
    XCTAssertFalse(session.status.lends)
    let again = Date()
    _ = session.sweep(SweepRange(start: 860_000_000, stop: 960_000_000), timeout: 20)
    XCTAssertLessThan(Date().timeIntervalSince(again), 2, "Not waited for again")
  }

  /// A feeder that has lent the analyzer before and is slow once (the lending time running out) is still one that
  /// lends: the work says to try again, and the next span asks it again.
  func testAFeederThatLentBeforeIsntTakenForOneThatDoesnt() throws {
    try onlyOnDemand("feeder")  // waits out the real lending and picture times
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    func feeder(_ state: String, _ program: String = "") throws {
      try #"{"state": "\#(state)", "program": "\#(program)", "pid": \#(other.processIdentifier), "name": "Monitor"}"#
        .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    }
    try feeder("holding")
    let session = Session()
    session.devices = { [Device(path: "/nonexistent/tinysa-test-port", product: "tinySA4", serialNumber: nil)] }
    session.start()
    defer { session.stop() }
    let deadline = Date() + 5
    while !session.status.borrowable, Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
    // It lends once (the analyzer here doesn't answer, so the work fails at once, but the feeder has lent).
    let lent = DispatchSemaphore(value: 0)
    session.sweep(SweepRange(start: 860_000_000, stop: 960_000_000)) { _ in lent.signal() }
    while !OwnBorrow.asked, Date() < deadline + 5 { Thread.sleep(forTimeInterval: 0.02) }
    try feeder("lent", Integration.ownName)
    XCTAssertEqual(lent.wait(timeout: .now() + 8), .success)
    try feeder("holding")
    // Then it's slow: the lending time runs out.
    let slow = session.sweep(SweepRange(start: 860_000_000, stop: 960_000_000), timeout: 20)
    guard case let .failure(error) = slow else { return XCTFail("\(slow)") }
    XCTAssertTrue("\(error)".contains("Try again"), "\(error)")
    Thread.sleep(forTimeInterval: 0.5)
    XCTAssertTrue(session.status.lends, "Still one that lends")
    XCTAssertTrue(session.status.borrowable)
  }

  /// Without a tinySA Ultra on USB, a feeder's analyzer can't be borrowed for a span: the work fails at once, saying so.
  func testASpanNeedsATinySAUltra() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor"}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    let session = Session()
    session.devices = { [] }
    session.start()
    defer { session.stop() }
    let result = session.sweep(SweepRange(start: 860_000_000, stop: 960_000_000), timeout: 5)
    guard case let .failure(error) = result else { return XCTFail("Set without a tinySA Ultra: \(result)") }
    XCTAssertTrue("\(error)".contains("tinySA Ultra"), "\(error)")
    XCTAssertFalse(session.status.borrowable)
    XCTAssertFalse(FileManager.default.fileExists(atPath: Integration.borrowFile.path))
  }

  func testFeederThatPassesTapsOn() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    let pid = other.processIdentifier
    try #"{"state": "holding", "pid": \#(pid), "name": "Monitor", "taps": true}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    XCTAssertEqual(FeedState.current()?.taps, true)
    try #"{"state": "holding", "pid": \#(pid), "name": "Monitor"}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    XCTAssertNil(FeedState.current()?.taps, "A feeder from before taps")
  }

  /// The taps file: a line for each click, the command and when, and a new file in one step (another inode, which a
  /// feeder reads from its start) when the app starts and when it has grown large.
  func testTapsLog() throws {
    FeedTaps.startOver()
    func inode() throws -> Int {
      try XCTUnwrap(FileManager.default.attributesOfItem(atPath: Integration.tapsFile.path)[.systemFileNumber] as? Int)
    }
    let first = try inode()
    XCTAssertEqual(try String(contentsOf: Integration.tapsFile, encoding: .utf8), "")
    FeedTaps.add("touch 240 160", at: Date(timeIntervalSince1970: 1_792_452_000.125))
    FeedTaps.add("release 240 160", at: Date(timeIntervalSince1970: 1_792_452_000.5))
    XCTAssertEqual(
      try String(contentsOf: Integration.tapsFile, encoding: .utf8),
      "touch 240 160 1792452000.125\nrelease 240 160 1792452000.500\n")
    XCTAssertEqual(try inode(), first, "Added to, not replaced")
    FeedTaps.startOver()
    XCTAssertNotEqual(try inode(), first)
    XCTAssertEqual(try String(contentsOf: Integration.tapsFile, encoding: .utf8), "")
    // Past the limit, the next click starts a new file.
    try String(repeating: "x", count: FeedTaps.limit + 1)
      .write(to: Integration.tapsFile, atomically: false, encoding: .utf8)
    let large = try inode()
    FeedTaps.add("touch 1 2")
    XCTAssertNotEqual(try inode(), large)
    XCTAssertTrue(try String(contentsOf: Integration.tapsFile, encoding: .utf8).hasPrefix("touch 1 2 "))
  }

  /// While a feeder that passes taps on has the analyzer, the window's clicks go to it, and a touch it was given is
  /// released when they stop going there; a feeder that doesn't pass taps on gets none, and its pictures take no
  /// clicks. (The feeder is there before the session starts, so the session never opens a USB port.)
  func testClicksGoToAFeederThatPassesTapsOn() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    func feeder(taps: Bool) throws {
      try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor", "taps": \#(taps)}"#
        .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    }
    func lines() throws -> [String] {
      try String(contentsOf: Integration.tapsFile, encoding: .utf8).split(separator: "\n")
        .map { $0.split(separator: " ").prefix(3).joined(separator: " ") }
    }
    func wait(for condition: () -> Bool) {
      let deadline = Date() + 5
      while !condition(), Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
    }
    try feeder(taps: true)
    let session = Session()
    session.start()
    defer { session.stop() }
    wait { session.status.controllable }
    XCTAssertTrue(session.status.controllable)
    XCTAssertEqual(session.status.feeder, "Monitor")
    session.touch(x: 100, y: 50)
    session.touch(x: 110, y: 50)
    session.release(x: 110, y: 50)
    XCTAssertEqual(try lines(), ["touch 100 50", "touch 110 50", "release 110 50"])

    session.touch(x: 5, y: 6)
    try feeder(taps: false)
    wait { !session.status.controllable }
    XCTAssertFalse(session.status.controllable)
    XCTAssertEqual(try lines().last, "release 5 6", "The touch it was given, released")
    session.touch(x: 7, y: 8)
    session.release(x: 7, y: 8)
    XCTAssertEqual(try lines().last, "release 5 6", "Nothing for a feeder that doesn't pass taps on")
  }

  /// A quick click's release is dated `shortestTouch` after its touch, so the feeder holds the touch that long (the
  /// analyzer loses a touch released before it has looked), and the next click's touch `shortestGap` after that release
  /// (two quick clicks, otherwise, could be one long press); a longer click keeps its own times.
  func testAQuickClickIsHeldTheShortestTouch() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor", "taps": true}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    func times() throws -> [Double] {
      try String(contentsOf: Integration.tapsFile, encoding: .utf8).split(separator: "\n")
        .compactMap { $0.split(separator: " ").last.flatMap { Double($0) } }
    }
    let session = Session()
    session.start()
    defer { session.stop() }
    let deadline = Date() + 5
    while !session.status.controllable, Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
    XCTAssertTrue(session.status.controllable)

    session.touch(x: 100, y: 50)
    session.release(x: 100, y: 50)
    var t = try times()
    XCTAssertEqual(t.count, 2)
    XCTAssertEqual(t[1] - t[0], Session.shortestTouch, accuracy: 0.005)
    session.touch(x: 100, y: 50)
    session.release(x: 100, y: 50)
    t = try times()
    XCTAssertEqual(t.count, 4)
    XCTAssertEqual(t[2] - t[1], Session.shortestGap, accuracy: 0.005)
    XCTAssertEqual(t[3] - t[2], Session.shortestTouch, accuracy: 0.005)

    let dated = t[3] + Session.shortestGap + 0.05 - Date().timeIntervalSince1970  // the clicks dated ahead, gone by
    if dated > 0 { Thread.sleep(forTimeInterval: dated) }
    session.touch(x: 10, y: 20)
    Thread.sleep(forTimeInterval: Session.shortestTouch + 0.2)
    session.release(x: 10, y: 20)
    t = try times()
    XCTAssertEqual(t.count, 6)
    XCTAssertGreaterThan(t[5] - t[4], Session.shortestTouch + 0.19)
    XCTAssertLessThan(t[5] - t[4], Session.shortestTouch + 0.4)
  }

  /// A feeder's picture of the analyzer's keypad never goes stale: the analyzer doesn't sweep while its keypad is open
  /// and draws nothing until a key is pressed, so no picture comes after it. A graph's picture does go stale.
  func testAKeypadPictureNeverGoesStale() throws {
    try onlyOnDemand("feeder")  // waits out the real lending and picture times
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor"}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    /// A fixture as the feeder's picture, put `ago` seconds ago (live when the session sees it: under the 6 s a picture
    /// stays new); returns when it is 7 s old.
    func picture(_ name: String, ago: TimeInterval = 3) throws -> Date {
      let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
      try? FileManager.default.removeItem(at: Integration.pictureFile)
      try FileManager.default.copyItem(at: url, to: Integration.pictureFile)
      let put = Date() - ago
      try FileManager.default.setAttributes([.modificationDate: put], ofItemAtPath: Integration.pictureFile.path)
      return put + 7
    }
    // Put now, so that it's live when the session first reads it, however slow a busy Mac makes that: taken as the
    // keypad then, the time on it never the feeder's pace.
    let keypadStale = try picture("screen-keypad.png", ago: 0)
    let session = Session()
    session.start()
    defer { session.stop() }
    Thread.sleep(until: keypadStale)
    XCTAssertEqual(session.status.feeder, "Monitor")
    XCTAssertNil(session.status.note, "The keypad, still what the analyzer shows")

    Thread.sleep(until: try picture("screen-915.png"))
    let note = try XCTUnwrap(session.status.note, "A graph with no picture after it for 7 s")
    XCTAssertTrue(note.hasPrefix("No new picture from Monitor since"), note)
  }

  /// `peaks` on a feeder's pictures: the highest peak of the live trace, with its frequency and level read from the
  /// screen's labels by the time it answers, the analyzer asked nothing. (The feeder is there before the session
  /// starts, so the session never opens a USB port.)
  func testPeaksOnAFeedersPictures() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor"}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    let burst = try XCTUnwrap(Bundle.module.url(forResource: "screen-915-burst.png", withExtension: nil, subdirectory: "Fixtures"))
    try FileManager.default.copyItem(at: burst, to: Integration.pictureFile)
    try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: Integration.pictureFile.path)  // live
    let session = Session()
    session.start()
    defer { session.stop() }
    let reply = Automation(session: session, isApp: false, version: "test").handle(ControlRequest(command: "peaks", seconds: 1))
    XCTAssertTrue(reply.ok, reply.error ?? "")
    XCTAssertEqual(reply.source, "Pictures from Monitor")
    XCTAssertEqual(reply.sweep?.start, 902_000_000)
    XCTAssertEqual(reply.sweep?.stop, 928_000_000)
    // The analyzer's marker: 902.231 MHz, −23.2 dBm.
    let top = try XCTUnwrap(reply.peaks?.first, "\(reply.notes ?? [])")
    XCTAssertEqual(Double(top.frequency), 902_231_000, accuracy: 60_000)
    XCTAssertEqual(top.level, -23.2, accuracy: 0.5)
  }

  /// A program's recording (record-start, record-stop) on a feeder's pictures: its GIF faster as asked but playing at
  /// least as long as asked, the session's purpose in a line of the strip, the peaks held over the screen as the window
  /// holds them, and every peak its hold had in the reply, read from the screen.
  func testAProgramsRecordingWithItsPeaksAndPurpose() throws {
    let session = try feeding("screen-915-burst.png")
    defer { session.stop() }
    let automation = Automation(session: session, isApp: false, version: "test")
    let id = automation.openLocalSession(name: "record.py", pid: getpid(), purpose: "step 1 of 2", hold: false)
    let output = home.appendingPathComponent("step.gif")
    var start = ControlRequest(command: "record-start", output: output.path)
    start.session = id
    start.id = "steps"  // peaks on unless asked not to
    start.speed = 20
    start.minPlaying = 3
    start.caption = "purpose"
    let started = automation.handle(start)
    XCTAssertTrue(started.ok, started.error ?? "")
    XCTAssertEqual(started.id, "steps")
    XCTAssertEqual(automation.handle(start).code, "usage", "one recording by that id at a time")
    Thread.sleep(forTimeInterval: 1.5)
    var purpose = ControlRequest(command: "purpose")
    purpose.session = id
    purpose.purpose = "step 2 of 2"
    XCTAssertTrue(automation.handle(purpose).ok)
    try show("screen-915.png")
    Thread.sleep(forTimeInterval: 1.5)
    var stop = ControlRequest(command: "record-stop")
    stop.id = "steps"
    stop.session = id  // a session's recording, stopped in it
    let reply = automation.handle(stop)
    XCTAssertTrue(reply.ok, reply.error ?? "")
    XCTAssertEqual(reply.id, "steps")
    XCTAssertEqual(reply.file, output.path)
    XCTAssertEqual(reply.from, "screen")
    XCTAssertEqual(reply.holdSeconds, 0, "held until cleared")
    // About 3 s recorded: at 20× it would play in a sixth of a second, so it plays the 3 s asked, at about 1×.
    let seconds = try XCTUnwrap(reply.seconds)
    XCTAssertEqual(seconds, 3, accuracy: 0.6)
    XCTAssertEqual(try XCTUnwrap(reply.speed), max(1, seconds / 3), accuracy: 0.05)
    // The burst's marker peak, 902.231 MHz at −23.2 dBm, held from the start.
    let top = try XCTUnwrap(reply.peaks?.max { $0.level < $1.level }, "\(reply.notes ?? [])")
    XCTAssertEqual(Double(top.frequency), 902_231_000, accuracy: 60_000)
    XCTAssertEqual(top.level, -23.2, accuracy: 0.5)
    XCTAssertNotNil(top.number)
    XCTAssertEqual(try XCTUnwrap(top.held), true, "still held at the end (the hold keeps a minute)")
    XCTAssertLessThanOrEqual(try XCTUnwrap(top.first), try XCTUnwrap(top.last))
    // The strip: its usual line and the purpose's, at twice the screen's size; the purpose there from the first image.
    let gif = try DecodedGIF(Data(contentsOf: output))
    XCTAssertEqual(gif.width, 960)
    XCTAssertEqual(gif.height, 2 * (320 + 32))
    func purposeInk(_ image: DecodedGIF.Image) -> Int {
      (640 * 960..<(640 + 32) * 960).filter { image.canvas[$0] & 0xFF > 128 }.count
    }
    XCTAssertGreaterThan(purposeInk(try XCTUnwrap(gif.images.first)), 50, "step 1 of 2, from the start")
    XCTAssertGreaterThan(purposeInk(try XCTUnwrap(gif.images.last)), 50, "step 2 of 2, at the end")
    XCTAssertEqual(automation.handle(stop).code, "usage", "stopped once")
    automation.closeLocalSession(id)
    if let keep = ProcessInfo.processInfo.environment["TINYSA_SCREEN_KEEP_TEST_GIFS"] {
      try? FileManager.default.copyItem(at: output, to: URL(fileURLWithPath: keep).appendingPathComponent("step.gif"))
    }
  }

  /// A program's recording with its frames, every state of its hold and of the hold made again for its GIF in the
  /// file (as a recording of hours has them): its peaks listed and its GIF made all the same.
  func testAProgramsRecordingWithItsHoldInAFile() throws {
    let session = try feeding("screen-915-burst.png")
    defer { session.stop() }
    session.recorder.secondsInMemory = 0
    let automation = Automation(session: session, isApp: false, version: "test")
    let id = automation.openLocalSession(name: "record.py", pid: getpid(), purpose: nil, hold: false)
    defer { automation.closeLocalSession(id) }
    let output = home.appendingPathComponent("filed.gif")
    var start = ControlRequest(command: "record-start", output: output.path)
    start.session = id
    start.id = "long"
    start.peakHold = 1  // each level a second: the hold changes as the burst goes
    XCTAssertTrue(automation.handle(start).ok)
    Thread.sleep(forTimeInterval: 1.5)
    try show("screen-915.png")
    Thread.sleep(forTimeInterval: 2.5)
    try show("screen-915-burst.png")
    Thread.sleep(forTimeInterval: 1.5)
    var stop = ControlRequest(command: "record-stop")
    stop.id = "long"
    stop.session = id
    let reply = automation.handle(stop)
    XCTAssertTrue(reply.ok, reply.error ?? "")
    XCTAssertEqual(reply.labels, "read", "\(reply.notes ?? [])")
    XCTAssertEqual(reply.from, "screen")
    XCTAssertEqual(reply.holdSeconds, 1)
    // The burst's peak, 902.231 MHz at −23.2 dBm, on the screen again as it ended.
    let bursts = (reply.peaks ?? []).filter { abs(Double($0.frequency) - 902_231_000) < 60_000 }
    XCTAssertFalse(bursts.isEmpty, "\(reply.peaks ?? [])")
    XCTAssertEqual(bursts.last?.held, true)
    for burst in bursts { XCTAssertEqual(burst.level, -23.2, accuracy: 0.5) }
    let gif = try DecodedGIF(Data(contentsOf: output))
    XCTAssertGreaterThan(gif.images.count, 2)
  }

  /// A screenshot with peaks: the screen's peaks held and labelled as the window draws them, in the hold's colour.
  func testAScreenshotWithPeaks() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor"}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    try FileManager.default.copyItem(
      at: try XCTUnwrap(Bundle.module.url(forResource: "screen-915-burst.png", withExtension: nil, subdirectory: "Fixtures")),
      to: Integration.pictureFile)
    try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: Integration.pictureFile.path)
    let session = Session()
    session.start()
    defer { session.stop() }
    let automation = Automation(session: session, isApp: false, version: "test")
    func shot(_ name: String, peaks: Bool) throws -> Snapshot {
      var request = ControlRequest(command: "screenshot", output: home.appendingPathComponent(name).path)
      request.peaks = peaks
      let reply = automation.handle(request)
      XCTAssertTrue(reply.ok, reply.error ?? "")
      let source = try XCTUnwrap(CGImageSourceCreateWithURL(home.appendingPathComponent(name) as CFURL, nil))
      return try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))))
    }
    let plain = try shot("plain.png", peaks: false)
    let held = try shot("peaks.png", peaks: true)
    XCTAssertEqual(plain.width, held.width)
    let cyan = held.pixels.indices.filter { i in
      let (r, g, b) = Snapshot.rgb(held.pixels[i])
      return held.pixels[i] != plain.pixels[i] && r < 100 && g > 180 && b > 180
    }
    XCTAssertGreaterThan(cyan.count, 50, "the hold's line drawn")
  }

  /// A program's pictures and GIFs in the theme it asks for, and their replies saying which: a screenshot, with peaks and
  /// without, the picture of peaks, and a capture. Dark unless asked, whatever the app's own are.
  func testAProgramsPicturesInTheThemeItAsksFor() throws {
    let session = try feeding("screen-915-burst.png")
    defer { session.stop() }
    session.recorder.keepRecent = 10
    let automation = Automation(session: session, isApp: false, version: "test")
    automation.peakSettings = { .init(window: 60, count: 5, look: PeakLook(readouts: .labels), theme: .light) }
    let deadline = Date().addingTimeInterval(10)
    while session.recorder.recentSeconds() < 1.2, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    // The sheet, or the analyzer's black, at the top left of the screen, where nothing is drawn.
    func corner(_ file: String) throws -> UInt8 {
      let source = try XCTUnwrap(CGImageSourceCreateWithURL(home.appendingPathComponent(file) as CFURL, nil))
      let picture = try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))))
      return Snapshot.rgb(picture.pixels[0]).r
    }
    for (asked, used) in [(nil, "dark"), ("light", "light"), ("window", "light")] as [(String?, String)] {
      for (command, name, peaks) in [
        ("screenshot", "s.png", true), ("screenshot", "n.png", false), ("capture", "c.gif", true),
      ] {
        var request = ControlRequest(command: command, output: home.appendingPathComponent(name).path)
        request.peaks = peaks
        request.theme = asked
        let reply = automation.handle(request)
        XCTAssertTrue(reply.ok, reply.error ?? "")
        XCTAssertEqual(reply.theme, used, "\(command) asked for \(asked ?? "none")")
        XCTAssertEqual(try corner(name), used == "light" ? LightPicture.sheetLevel : 0, "\(command) \(name)")
      }
    }
    var peaks = ControlRequest(command: "peaks", seconds: 1, output: home.appendingPathComponent("p.png").path)
    peaks.theme = "light"
    let reply = automation.handle(peaks)
    XCTAssertTrue(reply.ok, reply.error ?? "")
    XCTAssertEqual(reply.theme, "light")
    XCTAssertEqual(try corner("p.png"), LightPicture.sheetLevel)
  }

  /// With Peaks › tinySA Markers, a program's screenshot draws no peaks over the tinySA's markers, and makes no hold of
  /// the screen's own for them (it labelled a peak beside the markers).
  func testAScreenshotDrawsNoPeaksWithTinySAMarkersChosen() throws {
    let session = try feeding("screen-915-burst.png")
    defer { session.stop() }
    let automation = Automation(session: session, isApp: false, version: "test")
    automation.ownMarkersChosen = { true }
    let request = ControlRequest(command: "screenshot", output: home.appendingPathComponent("markers.png").path)
    guard case .success(let shot) = automation.screenshotPicture(request, cancelled: { false }) else {
      return XCTFail("no picture")
    }
    XCTAssertNil(shot.held)
    XCTAssertNil(shot.hold)
    automation.ownMarkersChosen = { false }
    guard case .success(let peaks) = automation.screenshotPicture(request, cancelled: { false }) else {
      return XCTFail("no picture")
    }
    XCTAssertNotNil(peaks.held, "the screen's own peaks otherwise")
  }

  /// A session's screenshot begun in order (`start`): its picture taken then, and with its labels still unread, the
  /// wait for them and its file left to run beside the console work, its reply then having the span its labels say.
  /// Without peaks there's nothing to wait for: done in order. Other requests are carried whole.
  func testAScreenshotsLabelsAreWaitedForBesideTheConsoleWork() throws {
    let session = try feeding("screen-915-burst.png")
    defer { session.stop() }
    let automation = Automation(session: session, isApp: false, version: "test")
    let output = home.appendingPathComponent("beside.png")
    var shot = ControlRequest(command: "screenshot", output: output.path)
    shot.ref = "s"
    guard case .beside(let rest)? = automation.start(shot, cancelled: { false }) else {
      return XCTFail("its labels unread as the picture is taken: the rest beside")
    }
    XCTAssertFalse(FileManager.default.fileExists(atPath: output.path), "the file made beside, later")
    let reply = rest()
    XCTAssertTrue(reply.ok, reply.error ?? "")
    XCTAssertEqual(reply.ref, "s")
    XCTAssertEqual(reply.sweep?.start, 902_000_000, "its labels read by then")
    XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
    shot.peaks = false
    guard case .done(let plain)? = automation.start(shot, cancelled: { false }) else {
      return XCTFail("nothing to wait for: in order")
    }
    XCTAssertTrue(plain.ok, plain.error ?? "")
    XCTAssertEqual(plain.ref, "s")
    XCTAssertNil(automation.start(ControlRequest(command: "status"), cancelled: { false }))
  }

  /// A screenshot's peaks are those held as its picture was taken, its labels put to them once read: not the hold's
  /// later ones, after the session's work goes on (its peaks cleared, the burst gone from the screen) while the labels
  /// are waited for beside it.
  func testAScreenshotsPeaksAreThoseOfItsPicture() throws {
    let session = try feeding("screen-915-burst.png")
    defer { session.stop() }
    let automation = Automation(session: session, isApp: false, version: "test")
    let id = automation.openLocalSession(name: "record.py", pid: getpid(), purpose: nil, hold: false)
    defer { automation.closeLocalSession(id) }
    var start = ControlRequest(command: "record-start", output: home.appendingPathComponent("held.gif").path)
    start.session = id
    XCTAssertTrue(automation.handle(start).ok)
    var request = ControlRequest(command: "screenshot", output: home.appendingPathComponent("held.png").path)
    request.session = id
    guard case .success(let shot) = automation.screenshotPicture(request, cancelled: { false }) else {
      return XCTFail("no picture")
    }
    XCTAssertTrue(shot.waits, "the recording's labels unread as the picture is taken")
    var clear = ControlRequest(command: "clear-peaks")
    clear.session = id
    XCTAssertTrue(automation.handle(clear).ok)
    try show("screen-915.png")
    Thread.sleep(forTimeInterval: 1.5)  // the recording's hold held afresh from the screen without the burst
    let drawn = try XCTUnwrap(automation.screenshotPeaks(shot, cancelled: { false }))
    XCTAssertNotNil(drawn.scale, "the picture's own labels")
    XCTAssertTrue(
      drawn.peaks.contains { abs(Double($0.frequency ?? 0) - 902_231_000) < 100_000 },
      "the burst's peak, as held with the picture: \(drawn.peaks.map { $0.frequency ?? 0 })")
  }

  /// A `peaks` picture (`output`) is the screen labelled with the request's own peaks, held over its seconds. A
  /// screenshot labels the window's hold, which goes back further: here the burst, gone from the screen before the
  /// request.
  func testAPeaksPictureLabelsItsOwnPeaks() throws {
    let session = try feeding("screen-915-burst.png")
    defer { session.stop() }
    let automation = Automation(session: session, isApp: false, version: "test")
    var screen: Snapshot?
    let deadline = Date().addingTimeInterval(5)
    while screen == nil, Date() < deadline {
      screen = session.recorder.latestSnapshot()?.snapshot
      Thread.sleep(forTimeInterval: 0.1)
    }
    let windowHold = PeakHold()
    windowHold.add(try XCTUnwrap(screen), at: Date().addingTimeInterval(-10))
    let burst = try XCTUnwrap(windowHold.labelsRead(by: Date().addingTimeInterval(90)).state?.peaks.first)
    automation.windowPeaks = { windowHold.state }
    try show("screen-915.png")
    Thread.sleep(forTimeInterval: 1.5)  // the burst gone from the screen
    /// The hold's cyan line drawn near the burst's peak.
    func cyanAtTheBurst(_ file: URL) throws -> Int {
      let source = try XCTUnwrap(CGImageSourceCreateWithURL(file as CFURL, nil))
      let picture = try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))))
      var count = 0
      for y in max(0, burst.row - 3)...(burst.row + 3) where y < picture.height {
        for x in max(0, burst.column - 3)...(burst.column + 3) where x < picture.width {
          let (r, g, b) = Snapshot.rgb(picture.pixels[y * picture.width + x])
          if r < 100 && g > 180 && b > 180 { count += 1 }
        }
      }
      return count
    }
    let shot = home.appendingPathComponent("window.png")
    XCTAssertTrue(automation.handle(ControlRequest(command: "screenshot", output: shot.path)).ok)
    XCTAssertGreaterThan(try cyanAtTheBurst(shot), 0, "a screenshot: the window's hold, the burst in it")
    let picture = home.appendingPathComponent("peaks.png")
    var request = ControlRequest(command: "peaks", seconds: 1, output: picture.path)
    request.above = -100
    let reply = automation.handle(request)
    XCTAssertTrue(reply.ok, reply.error ?? "")
    XCTAssertEqual(reply.file, picture.path)
    XCTAssertEqual(try cyanAtTheBurst(picture), 0, "the request's own hold: the burst went before it")
    XCTAssertFalse(reply.peaks?.contains { abs(Double($0.frequency) - 902_231_000) < 100_000 } ?? true)
    var none = ControlRequest(command: "peaks", seconds: 1)
    none.above = 50
    let above = automation.handle(none)
    XCTAssertTrue(above.ok, above.error ?? "")
    XCTAssertEqual(above.peaks?.count, 0, "nothing at or above +50 dBm")
  }

  /// A feeder showing `name` now, as its next picture: put in place in one step, already dated now (as a feeder writes
  /// it), so the session never sees it with the fixture's old date.
  private func show(_ name: String) throws {
    putting.lock()
    defer { putting.unlock() }
    showing.value = name
    XCTAssertTrue(try Self.put(name, in: Integration.feedFolder))
  }

  /// A fixture put in the feed folder as the picture, dated now, staged under a name of its own (a feeder thread and
  /// the test never share one).
  private static func put(_ name: String, in folder: URL) throws -> Bool {
    let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    let staged = folder.appendingPathComponent("next-\(UUID().uuidString).png")
    try FileManager.default.copyItem(at: url, to: staged)
    try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: staged.path)
    // rename(2), as a feeder puts its picture: FileManager's replace keeps the old file's dates.
    return rename(staged.path, folder.appendingPathComponent("screen.png").path) == 0
  }

  /// The feeder sending its screen again every 0.4 s, in this test's folder only, until the test ends.
  private func keepFeeding() {
    guard !feederRuns else { return }
    feederRuns = true
    let folder = Integration.feedFolder
    let (showing, putting, stops, stopped) = (showing, putting, feederStops, feederStopped)
    // As a feeder program of its own would, not starved by the test's own work on a busy Mac (GitHub's runner): a
    // picture older than 6 s is no longer live, and the session says no new picture came.
    let feeder = Thread {
      while !stops.isSet {
        Thread.sleep(forTimeInterval: 0.4)
        putting.lock()
        if !stops.isSet { _ = try? Self.put(showing.value, in: folder) }
        putting.unlock()
      }
      stopped.signal()
    }
    feeder.qualityOfService = .userInteractive
    feeder.start()
  }

  /// A feeder holding the analyzer, showing `name`: a session on its pictures, never on USB.
  private func feeding(_ name: String) throws -> Session {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor"}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    try show(name)
    keepFeeding()
    let session = Session()
    session.start()
    return session
  }

  /// Peaks cleared in the middle of a recording (clear-peaks): held afresh from there in the GIF, the peak held before
  /// still in the reply's list, no longer held, last held when it was cleared.
  func testClearingARecordingsPeaks() throws {
    let session = try feeding("screen-915-burst.png")
    defer { session.stop() }
    let automation = Automation(session: session, isApp: false, version: "test")
    let id = automation.openLocalSession(name: "record.py", pid: getpid(), purpose: nil, hold: false)
    defer { automation.closeLocalSession(id) }
    var start = ControlRequest(command: "record-start", output: home.appendingPathComponent("cleared.gif").path)
    start.session = id
    start.id = "power"
    XCTAssertTrue(automation.handle(start).ok)
    Thread.sleep(forTimeInterval: 1.5)
    try show("screen-915.png")
    Thread.sleep(forTimeInterval: 0.5)
    var clear = ControlRequest(command: "clear-peaks")
    clear.session = id
    let cleared = automation.handle(clear)
    XCTAssertTrue(cleared.ok, cleared.error ?? "")
    Thread.sleep(forTimeInterval: 1.5)
    var stop = ControlRequest(command: "record-stop")
    stop.id = "power"
    stop.session = id
    let reply = automation.handle(stop)
    XCTAssertTrue(reply.ok, reply.error ?? "")
    // Its moments in seconds since 1970 too, as every other reply's.
    XCTAssertLessThan(try XCTUnwrap(reply.t0), try XCTUnwrap(reply.t1))
    XCTAssertEqual(try XCTUnwrap(reply.t1) - reply.t0!, try XCTUnwrap(reply.seconds), accuracy: 0.05)
    let burst = try XCTUnwrap(
      reply.peaks?.first { abs(Double($0.frequency) - 902_231_000) < 100_000 },
      "\(reply.peaks ?? []) labels \(reply.labels ?? "?") notes \(reply.notes ?? [])")
    XCTAssertEqual(burst.held, false, "cleared, and not seen since")
    XCTAssertEqual(reply.labels, "read")
    XCTAssertEqual(reply.from, "screen")
    XCTAssertNotNil(reply.resolution, "how finely, as a peaks reply says")
    XCTAssertEqual(try XCTUnwrap(burst.last), try XCTUnwrap(cleared.t), accuracy: 0.5, "last held as it was cleared")
    XCTAssertEqual(try XCTUnwrap(reply.clears?.first), try XCTUnwrap(cleared.t), accuracy: 0.5, "the clear's time")
    XCTAssertEqual(Set(reply.peaks?.compactMap(\.key) ?? []).count, reply.peaks?.count, "each peak its own key")
    XCTAssertEqual(try XCTUnwrap(burst.since), try XCTUnwrap(reply.t0), accuracy: 0.5, "held from the start")
    var unknown = clear
    unknown.id = "nope"
    XCTAssertEqual(automation.handle(unknown).code, "usage")
    XCTAssertEqual(automation.handle(ControlRequest(command: "clear-peaks")).code, "usage", "which peaks")
  }

  /// `capture`'s peaks, as a recording's reply gives them: every peak held over the seconds kept, how finely they
  /// resolve, the clears, and how the labels read; while the labels are unread (the window's hold not having read them
  /// for those seconds), no peaks at all, unknown rather than none, and the labels "reading".
  func testACapturesPeaksSayWhetherTheyreKnown() throws {
    let session = try feeding("screen-915-burst.png")
    defer { session.stop() }
    session.recorder.keepRecent = 10  // as the window keeps them (Settings › Recording)
    let automation = Automation(session: session, isApp: false, version: "test")
    let deadline = Date().addingTimeInterval(10)
    while session.recorder.recentSeconds() < 1.5, Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
    let reply = automation.handle(ControlRequest(command: "capture", output: home.appendingPathComponent("c.gif").path))
    XCTAssertTrue(reply.ok, reply.error ?? "")
    XCTAssertEqual(reply.labels, "read", "\(reply.notes ?? [])")
    XCTAssertEqual(reply.from, "screen")
    XCTAssertNotNil(reply.resolution)
    XCTAssertEqual(reply.clears, [])
    let top = try XCTUnwrap(reply.peaks?.max { $0.level < $1.level })
    XCTAssertEqual(Double(top.frequency), 902_231_000, accuracy: 60_000)

    // The window's hold on over those seconds, its labels unread.
    let unread = PeakHold(readsLabels: false)
    unread.add(try XCTUnwrap(session.recorder.latestSnapshot()?.snapshot), at: Date())
    XCTAssertNil(unread.state?.scale)
    session.recorder.notePeaks(unread.state, at: Date().addingTimeInterval(-1))
    let again = ControlRequest(command: "capture", output: home.appendingPathComponent("u.gif").path)
    let unknown = automation.handle(again)
    XCTAssertTrue(unknown.ok, unknown.error ?? "")
    XCTAssertNil(unknown.peaks, "unknown, not none")
    XCTAssertEqual(unknown.labels, "reading")
    XCTAssertNil(unknown.resolution)
    XCTAssertEqual(unknown.notes?.count, 1, "\(unknown.notes ?? [])")
  }

  /// A recording begun while the window holds peaks carries them in (as the window held them, from when they came);
  /// after the session clears its peaks (as a program does before each recording, to start it clean), the next carries
  /// in none, the window's own hold left as it is.
  func testTheWindowsPeaksAreCarriedInUnlessCleared() throws {
    let session = try feeding("screen-915-burst.png")
    defer { session.stop() }
    let automation = Automation(session: session, isApp: false, version: "test")
    var screen: Snapshot?
    let deadline = Date().addingTimeInterval(5)
    while screen == nil, Date() < deadline {
      screen = session.recorder.latestSnapshot()?.snapshot
      Thread.sleep(forTimeInterval: 0.1)
    }
    // The window's hold had the burst's peak ten seconds ago.
    let windowHold = PeakHold()
    let then = Date().addingTimeInterval(-10)
    windowHold.add(try XCTUnwrap(screen), at: then)
    XCTAssertNotNil(windowHold.labelsRead(by: Date().addingTimeInterval(90)).state?.scale)
    automation.windowPeaks = { windowHold.state }
    let id = automation.openLocalSession(name: "record.py", pid: getpid(), purpose: nil, hold: false)
    defer { automation.closeLocalSession(id) }
    /// When the burst's peak came, as the recording's list says.
    func burstCame(_ name: String) throws -> Double {
      var start = ControlRequest(command: "record-start", output: home.appendingPathComponent(name).path)
      start.session = id
      start.id = name
      let started = automation.handle(start)
      XCTAssertTrue(started.ok, "\(name): \(started.error ?? "")")
      Thread.sleep(forTimeInterval: 1.5)
      var stop = ControlRequest(command: "record-stop")
      stop.id = name
      stop.session = id
      let reply = automation.handle(stop)
      if let keep = ProcessInfo.processInfo.environment["TINYSA_SCREEN_KEEP_TEST_GIFS"] {
        try? FileManager.default.copyItem(
          at: home.appendingPathComponent(name), to: URL(fileURLWithPath: keep).appendingPathComponent(name))
      }
      let peak = try XCTUnwrap(
        reply.peaks?.first { abs(Double($0.frequency) - 902_231_000) < 100_000 },
        "\(name): \(reply.error ?? "") \(reply.notes ?? []) labels \(reply.labels ?? "?") peaks "
          + "\((reply.peaks ?? []).map { "\($0.frequency) \($0.level) at \($0.at.map { $0 - then.timeIntervalSince1970 } ?? -1)" }) "
          + "seconds \(reply.seconds ?? -1)")
      return try XCTUnwrap(peak.at)
    }
    XCTAssertEqual(try burstCame("carried.gif"), then.timeIntervalSince1970, accuracy: 0.5, "the window's, carried in")
    var clear = ControlRequest(command: "clear-peaks")
    clear.session = id
    XCTAssertTrue(automation.handle(clear).ok, "nothing recording: the next one starts clean")
    XCTAssertGreaterThan(try burstCame("clean.gif"), then.timeIntervalSince1970 + 5, "its own, seen again")
    XCTAssertEqual(try burstCame("again.gif"), then.timeIntervalSince1970, accuracy: 0.5, "only the next one is clean")
    XCTAssertNotNil(windowHold.state?.peaks.first, "the window's own hold left as it is")
  }

  /// Peaks followed with events, alone and in a session: a peak appearing, then leaving the hold once its period is
  /// over, with times; in a session, as its events. (A new hold reads the screen's labels first: a peak is told of once
  /// they're read, which takes a while on a busy Mac, so the burst goes only after it's been told of.) The screen shown
  /// again every 0.4 s, as a feeder sends a picture each sweep: a peak leaves its hold only with a frame its period
  /// after it.
  func testFollowingPeaks() throws {
    let session = try feeding("screen-915-burst.png")
    defer { session.stop() }
    let automation = Automation(session: session, isApp: false, version: "test")
    let burst = { (line: ControlReply) in line.peaks?.contains { abs(Double($0.frequency) - 902_231_000) < 100_000 } == true }
    let lines = LineQueue()
    let switched = Flag()
    let gone = Flag()
    // Seconds enough for a slow Mac to read the labels first (GitHub's runner took most of 20 once); it ends as soon as
    // the burst has left.
    var follow = ControlRequest(command: "peaks", seconds: 90)
    follow.follow = true
    follow.events = true
    follow.peakHold = 1
    follow.ref = "f1"
    let asked = Date().timeIntervalSince1970 - 0.001
    let last = automation.handle(follow, cancelled: { gone.isSet }) { line in
      lines.add([line])
      if line.event == "peak.appeared", burst(line), !switched.isSet {
        switched.set()
        self.showing.value = "screen-915.png"
      }
      if line.event == "peak.left", burst(line) { gone.set() }
      return true
    }
    let seen = lines.take()
    // The reply first (it follows now), then its events: each with the request's ref, numbered from 1.
    XCTAssertNil(seen.first?.event, "the reply")
    XCTAssertEqual(seen.first?.ref, "f1")
    XCTAssertEqual(seen.dropFirst().map(\.seq), Array(1..<seen.count).map { Optional($0) })
    XCTAssertTrue(seen.dropFirst().allSatisfy { $0.ref == "f1" && $0.t != nil })
    XCTAssertTrue(seen.dropFirst().allSatisfy { ($0.t ?? 0) >= asked }, "nothing dated before it was asked")
    let appeared = try XCTUnwrap(seen.first { $0.event == "peak.appeared" && burst($0) }, "\(seen.map { $0.event ?? "" })")
    let left = try XCTUnwrap(seen.first { $0.event == "peak.left" && burst($0) }, "\(seen.map { $0.event ?? "" })")
    XCTAssertLessThan(try XCTUnwrap(appeared.t), try XCTUnwrap(left.t))
    XCTAssertTrue(last.ok || last.error == "Cancelled", last.error ?? "")
    if last.ok {
      XCTAssertEqual(last.event, "peaks.ended")
      XCTAssertEqual(last.seq, seen.count, "numbered after the last of its lines")
    }

    // In a session: its events.
    showing.value = "screen-915-burst.png"
    try show("screen-915-burst.png")
    let id = automation.openLocalSession(name: "watch.py", pid: getpid(), purpose: nil, hold: false)
    defer { automation.closeLocalSession(id) }
    var mine = follow
    mine.seconds = nil
    mine.session = id
    mine.ref = "f2"
    let following = automation.handle(mine)
    XCTAssertTrue(following.ok, following.error ?? "")
    XCTAssertNil(following.event, "a reply")
    XCTAssertEqual(following.ref, "f2")
    var events: [ControlReply] = []
    func waitFor(_ kind: String) -> Bool {
      // Long enough for a slow Mac's first reading of the labels; done as soon as it comes.
      let deadline = Date().addingTimeInterval(60)
      while Date() < deadline {
        events += automation.events(for: id)
        if events.contains(where: { $0.event == kind && burst($0) }) { return true }
        Thread.sleep(forTimeInterval: 0.1)
      }
      return false
    }
    XCTAssertTrue(waitFor("peak.appeared"), "\(events.map { $0.event ?? "" })")
    showing.value = "screen-915.png"
    XCTAssertTrue(waitFor("peak.left"), "\(events.map { $0.event ?? "" })")
    XCTAssertTrue(events.allSatisfy { $0.ref == "f2" }, "the events it started carry its ref")
    var stopFollowing = mine
    stopFollowing.follow = false
    XCTAssertTrue(automation.handle(stopFollowing).ok)
  }

  /// A session's peaks followed for some seconds: over then, said by peaks.ended with the follow's ref, and nothing
  /// after it. While the screen's labels are first read, the first peaks.changed says so (labels "reading", no peaks),
  /// never that none are held.
  func testASessionsFollowEndsWithItsSeconds() throws {
    let session = try feeding("screen-915-burst.png")
    defer { session.stop() }
    let automation = Automation(session: session, isApp: false, version: "test")
    let id = automation.openLocalSession(name: "watch.py", pid: getpid(), purpose: nil, hold: false)
    defer { automation.closeLocalSession(id) }
    var follow = ControlRequest(command: "peaks", seconds: 2)
    follow.follow = true
    follow.session = id
    follow.ref = "f"
    let asked = Date()
    let reply = automation.handle(follow)
    XCTAssertTrue(reply.ok, reply.error ?? "")
    var events: [ControlReply] = []
    let deadline = Date().addingTimeInterval(20)
    while !events.contains(where: { $0.event == "peaks.ended" }), Date() < deadline {
      events += automation.events(for: id)
      Thread.sleep(forTimeInterval: 0.1)
    }
    let ended = try XCTUnwrap(events.first { $0.event == "peaks.ended" }, "\(events.map { $0.event ?? "" })")
    XCTAssertEqual(ended.ref, "f")
    XCTAssertEqual(try XCTUnwrap(ended.t), asked.timeIntervalSince1970 + 2, accuracy: 1, "at its seconds' end")
    let first = try XCTUnwrap(events.first { $0.event == "peaks.changed" })
    XCTAssertEqual(first.labels, "reading")
    XCTAssertNil(first.peaks, "unknown, not none")
    // Before the labels are read, each says why there are no peaks: still reading them, or not able to.
    XCTAssertTrue(
      events.allSatisfy {
        $0.peaks != nil || $0.labels == "reading" || $0.labels == "unreadable" || $0.event == "peaks.ended"
      }, "\(events.map { ($0.event ?? "", $0.labels ?? "", $0.peaks?.count ?? -1) })")
    Thread.sleep(forTimeInterval: 1)
    XCTAssertEqual(automation.events(for: id).filter { $0.ref == "f" }, [], "followed no more")
  }

  /// Labels read only after a recording ended (a program's first read of them takes a while): its peaks still have
  /// their frequencies and levels, from its first frame.
  func testLabelsReadAfterTheRecordingEndedStillCount() throws {
    let url = try XCTUnwrap(Bundle.module.url(forResource: "screen-915-burst.png", withExtension: nil, subdirectory: "Fixtures"))
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    let screen = try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))))
    let start = Date().addingTimeInterval(-60)
    let recorder = FrameRecorder()
    let id = recorder.begin(at: start, longest: 60, uncapped: true)
    let live = PeakHold(readsLabels: false)  // no labels while it records
    var moments: [PeakMoment] = []
    for i in 0..<5 {
      let time = start.addingTimeInterval(Double(i))
      recorder.add(screen, at: time)
      live.add(screen, at: time)
      moments.append(PeakMoment(time: time, state: live.state))
    }
    let clip = try XCTUnwrap(recorder.end(id, at: start.addingTimeInterval(5)))
    // The labels read later, as the recording stops.
    let reader = PeakHold()
    reader.add(screen, at: Date())
    let read = reader.labelsRead(by: Date().addingTimeInterval(90)).state
    XCTAssertNotNil(read?.scale)
    moments.append(PeakMoment(time: Date(), state: read))
    let held = clip.with(peaks: Automation.within(clip, moments, ending: read))
    let replayed = held.peaksReplayed(window: nil, fresh: true, count: 9)
    XCTAssertTrue(replayed.peaks.allSatisfy { $0.state == nil || $0.state?.scale != nil }, "known from the first frame")
    let peak = try XCTUnwrap(PeakTally.of(replayed).first)
    XCTAssertEqual(Double(peak.frequency), 902_231_000, accuracy: 60_000)
    // Without bringing the late labels into the clip, nothing would be known.
    let lost = clip.with(peaks: moments).peaksReplayed(window: nil, fresh: true, count: 9)
    XCTAssertTrue(PeakTally.of(lost).isEmpty)
  }

  /// A program asking to borrow the analyzer (its note in ~/.tinysa-busy) while a session holds it: it waits, the app
  /// open or not, and the holder is told, once.
  func testABorrowerWaitsWhileASessionHolds() throws {
    let session = Session()
    let automation = Automation(session: session, isApp: true, version: "test")
    let id = automation.openLocalSession(name: "record.py", pid: getpid(), purpose: nil, hold: true)
    XCTAssertTrue(session.keepsAnalyzer, "kept from borrowers while held")
    let borrower = try otherProcess()
    try "\(borrower.processIdentifier) tinysa.py\n".write(to: Integration.borrowFile, atomically: true, encoding: .utf8)
    let events = automation.events(for: id)
    XCTAssertEqual(events.map(\.event), ["hold.wanted"])
    XCTAssertNotNil(events.first?.t)
    XCTAssertEqual(events.first?.by, "program")
    XCTAssertTrue(events.first?.note?.contains("tinysa.py") == true)
    XCTAssertEqual(automation.events(for: id), [], "once")
    automation.closeLocalSession(id)
    XCTAssertFalse(session.keepsAnalyzer, "let go with the hold")
  }

  /// A recording's id belongs to its session: another program may use the same id for its own, and can't stop or clear
  /// one that isn't its. A caption of its own words is the line under the screen.
  func testRecordingIdsAreEachSessionsOwn() throws {
    let session = try feeding("screen-915.png")
    defer { session.stop() }
    let automation = Automation(session: session, isApp: false, version: "test")
    let a = automation.openLocalSession(name: "a.py", pid: getpid(), purpose: nil, hold: false)
    defer { automation.closeLocalSession(a) }
    let b = automation.openLocalSession(name: "b.py", pid: getpid(), purpose: nil, hold: false)
    defer { automation.closeLocalSession(b) }
    func start(_ session: String, _ file: String, caption: String? = nil) -> ControlReply {
      var request = ControlRequest(command: "record-start", output: home.appendingPathComponent(file).path)
      request.session = session
      request.id = "r"
      request.caption = caption
      return automation.handle(request)
    }
    XCTAssertTrue(start(a, "a.gif").ok)
    let theirs = start(b, "b.gif", caption: "Step 2: 915 MHz")
    XCTAssertTrue(theirs.ok, theirs.error ?? "")
    XCTAssertEqual(start(a, "a2.gif").code, "usage", "its own id twice")
    Thread.sleep(forTimeInterval: 1)
    var stop = ControlRequest(command: "record-stop")
    stop.id = "r"
    XCTAssertEqual(automation.handle(stop).code, "usage", "no session: not either's")
    stop.session = b
    let stopped = automation.handle(stop)
    XCTAssertTrue(stopped.ok, stopped.error ?? "")
    XCTAssertEqual(stopped.file, home.appendingPathComponent("b.gif").path, "b's, not a's")
    XCTAssertEqual(automation.recordingsNow, ["a.py"])
    var clear = ControlRequest(command: "clear-peaks")
    clear.session = b
    clear.id = "r"
    XCTAssertEqual(automation.handle(clear).code, "usage", "a's isn't b's to clear")
    XCTAssertNil(ControlRequest(command: "record-start", output: "/tmp/x.gif").validate())
    var empty = ControlRequest(command: "record-start", output: "/tmp/x.gif")
    empty.caption = "  "
    XCTAssertEqual(empty.validate()?.field, "caption")
  }

  /// A `record` asked to stop early (the command line's first Control-C): stopped then and saved, its reply saying
  /// where it stopped; over the control socket, by the word `stop` on its connection. Asked before it began, nothing
  /// is recorded.
  func testARecordingStoppedEarlyIsSaved() throws {
    let session = try feeding("screen-915.png")
    defer { session.stop() }
    let automation = Automation(session: session, isApp: true, version: "test")
    let stop = Flag()
    DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { stop.set() }
    var request = ControlRequest(command: "record", seconds: 30, output: home.appendingPathComponent("early.gif").path)
    request.peaks = false
    let reply = automation.handle(stoppable: request, stopped: { stop.isSet })
    XCTAssertTrue(reply.ok, reply.error ?? "")
    XCTAssertLessThan(try XCTUnwrap(reply.seconds), 10, "stopped long before its 30 s")
    XCTAssertTrue(reply.notes?.contains { $0.hasPrefix("Stopped at") && $0.hasSuffix("of the 30 s asked for.") } == true)
    XCTAssertTrue(FileManager.default.fileExists(atPath: home.appendingPathComponent("early.gif").path))
    let before = automation.handle(stoppable: request, stopped: { true })
    XCTAssertEqual(before.code, "cancelled", "stopped before it began")
    // Stopped, then the wait for the labels given up (a second Control-C with the window closed): saved all the same.
    let hurried = Flag()
    DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { hurried.set() }
    request.output = home.appendingPathComponent("hurried.gif").path
    request.peaks = true
    let saved = automation.handle(stoppable: request, cancelled: { hurried.isSet }, stopped: { hurried.isSet })
    XCTAssertTrue(saved.ok, saved.error ?? "")
    XCTAssertTrue(FileManager.default.fileExists(atPath: home.appendingPathComponent("hurried.gif").path))
    request.peaks = false

    // Over the control socket: `stop` written on the request's connection.
    let folder = URL(fileURLWithPath: "/tmp/tsr-\(getpid())-\(Int.random(in: 0..<1_000_000))")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let path = folder.appendingPathComponent("control.sock")
    let server = ControlServer(path: path) { request, connection in automation.handle(request, on: connection) }
    try server.start()
    defer { server.stop() }
    let stopper = ControlClient.Stopper()
    DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { stopper.stop() }
    request.output = home.appendingPathComponent("socket.gif").path
    let asked = try XCTUnwrap(try ControlClient.send(request, path: path, timeout: 60, stopper: stopper))
    XCTAssertTrue(asked.ok, asked.error ?? "")
    XCTAssertLessThan(try XCTUnwrap(asked.seconds), 10)
    XCTAssertTrue(asked.notes?.contains { $0.hasPrefix("Stopped at") } == true, "\(asked.notes ?? [])")
    XCTAssertTrue(FileManager.default.fileExists(atPath: home.appendingPathComponent("socket.gif").path))

    // Written by another client: lines ending in CR LF, a blank one (and one of spaces) before the stop.
    let fd = try ControlClient.connect(path)
    defer { close(fd) }
    request.output = home.appendingPathComponent("crlf.gif").path
    let body = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
    XCTAssertTrue(ControlClient.write(body + "\r\n", to: fd))
    Thread.sleep(forTimeInterval: 1.5)
    XCTAssertTrue(ControlClient.write("\r\n  \r\nstop\r\n", to: fd))
    let line = try XCTUnwrap(ControlClient.LineReader(fd: fd).next(timeout: 60, quiet: 60))
    let byHand = try XCTUnwrap(ControlReply.decode(line))
    XCTAssertTrue(byHand.ok, byHand.error ?? "")
    XCTAssertLessThan(try XCTUnwrap(byHand.seconds), 10)
    XCTAssertTrue(byHand.notes?.contains { $0.hasPrefix("Stopped at") } == true, "\(byHand.notes ?? [])")
  }

  /// A `record` whose asker goes away while it runs (its program ended, a Control-C in its session, the app quitting)
  /// stops there and is saved with what it recorded, as a recording from `record-start` is. Up to 1.6.4 it was thrown
  /// away. Its session's end waits for the GIF and names it among the files, and so does the app's quitting.
  func testARecordWhoseAskerGoesIsSaved() throws {
    let session = try feeding("screen-915.png")
    defer { session.stop() }
    let automation = Automation(session: session, isApp: true, version: "test")
    func file(_ name: String) -> String { home.appendingPathComponent(name).path }
    func began(_ name: String) {
      let deadline = Date().addingTimeInterval(10)
      while !automation.recordingsNow.contains(name), Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
      Thread.sleep(forTimeInterval: 1.5)  // a few pictures in it
    }

    // The program gone (its connection closed).
    let gone = Flag()
    DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { gone.set() }
    var request = ControlRequest(command: "record", seconds: 30, output: file("gone.gif"))
    request.peaks = false
    let reply = automation.handle(request, cancelled: { gone.isSet })
    XCTAssertTrue(reply.ok, reply.error ?? "")
    XCTAssertLessThan(try XCTUnwrap(reply.seconds), 10, "stopped long before its 30 s")
    XCTAssertTrue(reply.notes?.contains { $0.hasPrefix("Stopped at") && $0.hasSuffix("of the 30 s asked for.") } == true)
    XCTAssertTrue(FileManager.default.fileExists(atPath: file("gone.gif")))
    XCTAssertEqual(automation.recordingsNow, [], "no longer named in the window")

    // Gone before it began: nothing is recorded, and no file is written.
    request.output = file("never.gif")
    XCTAssertEqual(automation.handle(request, cancelled: { true }).code, "cancelled")
    XCTAssertFalse(FileManager.default.fileExists(atPath: file("never.gif")))

    // Its session ending under it: the end waits for the GIF, which is among the files the session saved.
    let id = automation.openLocalSession(name: "a.py", pid: getpid(), purpose: nil, hold: false)
    request.session = id
    request.output = file("session.gif")
    let ended = Flag()
    let inSession = Locked<ControlReply?>(nil)
    let asked = request
    Thread { inSession.value = automation.handle(asked, cancelled: { ended.isSet }) }.start()
    began("a.py")
    ended.set()
    let closed = automation.closeLocalSession(id)
    XCTAssertEqual(closed.files, [file("session.gif")])
    XCTAssertTrue(FileManager.default.fileExists(atPath: file("session.gif")))
    // The close waits for the GIF. The asking thread stores its reply a moment after `handle` returns, so wait for it.
    let by = Date().addingTimeInterval(5)
    while inSession.value == nil, Date() < by { Thread.sleep(forTimeInterval: 0.01) }
    XCTAssertEqual(inSession.value?.ok, true, "answered by the time its session has closed")

    // The app quitting during one asked outside a session: stopped and saved before the app goes.
    request.session = nil
    request.name = "b.py"
    request.output = file("quit.gif")
    let quitting = request
    let atQuit = Locked<ControlReply?>(nil)
    Thread { atQuit.value = automation.handle(quitting) }.start()
    began("b.py")
    automation.finishRecordings()
    XCTAssertTrue(FileManager.default.fileExists(atPath: file("quit.gif")))
    XCTAssertLessThan(try XCTUnwrap(atQuit.value?.seconds), 10)
  }

  /// A recording that begins just as its session closes (the program gone while its `record-start` waited for the
  /// first picture) is let go at once, not left running until the app quits.
  func testARecordingBegunAsItsSessionClosesIsLetGo() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor"}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    let session = Session()  // no picture yet: a record-start waits for one
    session.start()
    defer { session.stop() }
    let automation = Automation(session: session, isApp: false, version: "test")
    let id = automation.openLocalSession(name: "record.py", pid: getpid(), purpose: nil, hold: false)
    var start = ControlRequest(command: "record-start", output: home.appendingPathComponent("late.gif").path)
    start.session = id
    start.id = "late"
    let replied = DispatchSemaphore(value: 0)
    let reply = Locked<ControlReply?>(nil)
    DispatchQueue.global().async {
      reply.value = automation.handle(start)
      replied.signal()
    }
    Thread.sleep(forTimeInterval: 0.5)  // waiting for its first picture
    automation.closeLocalSession(id)
    try show("screen-915-burst.png")  // the picture comes: it begins, its session closed meanwhile
    keepFeeding()
    XCTAssertEqual(replied.wait(timeout: .now() + 20), .success)
    XCTAssertEqual(reply.value?.ok, false, reply.value?.error ?? "")
    XCTAssertEqual(reply.value?.code, "cancelled")
    XCTAssertEqual(session.recorder.recordingCount, 0, "none left running")
  }

  /// A recording a session started is saved when the session ends.
  func testASessionsRecordingIsSavedWhenItEnds() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor"}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    try FileManager.default.copyItem(
      at: try XCTUnwrap(Bundle.module.url(forResource: "screen-915.png", withExtension: nil, subdirectory: "Fixtures")),
      to: Integration.pictureFile)
    try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: Integration.pictureFile.path)
    let session = Session()
    session.start()
    defer { session.stop() }
    let automation = Automation(session: session, isApp: false, version: "test")
    let id = automation.openLocalSession(name: "record.py", pid: getpid(), purpose: nil, hold: false)
    let output = home.appendingPathComponent("left.gif")
    var start = ControlRequest(command: "record-start", output: output.path)
    start.session = id
    XCTAssertTrue(automation.handle(start).ok)
    Thread.sleep(forTimeInterval: 1)
    XCTAssertEqual(automation.recordingsNow, ["record.py"], "named in the window while it records")
    let closed = automation.closeLocalSession(id)
    XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
    XCTAssertEqual(closed.files, [output.path], "what its session.closed says it saved")
    XCTAssertEqual(automation.recordingsNow, [])
  }

  /// Each live picture from a feeder goes to the frame handlers in the order they were added (the window's check for
  /// the analyzer's markers before its peak hold), and after the status it came with: what the feeder said of its
  /// markers is known as the picture is looked at.
  func testAFeedersPictureGoesToEachHandlerInTurnAfterItsStatus() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor", "markers": "on"}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    let screen = try XCTUnwrap(Bundle.module.url(forResource: "screen-915.png", withExtension: nil, subdirectory: "Fixtures"))
    try FileManager.default.copyItem(at: screen, to: Integration.pictureFile)
    try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: Integration.pictureFile.path)  // live
    let session = Session()
    final class Calls: @unchecked Sendable {
      let lock = NSLock()
      var order: [Int] = []
      var said: [String?] = []
    }
    let calls = Calls()
    for index in 0..<6 {
      _ = session.onFrame { _, _ in
        let said = session.status.feederMarkers
        calls.lock.lock()
        calls.order.append(index)
        if index == 0 { calls.said.append(said) }
        calls.lock.unlock()
      }
    }
    session.start()
    defer { session.stop() }
    let deadline = Date() + 5
    while calls.lock.withLock({ calls.order.count }) < 6, Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
    calls.lock.lock()
    defer { calls.lock.unlock() }
    XCTAssertEqual(Array(calls.order.prefix(6)), Array(0..<6), "In the order they were added")
    XCTAssertEqual(calls.said.first ?? nil, "on", "The feeder's word known as its first picture is looked at")
  }

  /// Frames go to their handlers beside the reading, in order: a handler slower than the pictures come doesn't hold
  /// the session up (each picture's frame is taken as it comes), and once `removeFrameHandler` returns, each frame taken
  /// before has reached it and no other will. `drainFrames` stores each frame taken so far.
  ///
  /// Measured by events, not by the clock, so a busy Mac can't break it: the slow handler is held at its first frame
  /// until the pictures are all taken (as slow as can be), and each new picture is waited for until the session has
  /// taken it (the feed is looked at ten times a second), five seconds at most.
  func testAFrameHandlerSlowerThanThePicturesHoldsNothingUpAndStopsWhenRemoved() throws {
    try FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let other = try otherProcess()
    try #"{"state": "holding", "pid": \#(other.processIdentifier), "name": "Monitor"}"#
      .write(to: Integration.stateFile, atomically: true, encoding: .utf8)
    let screen = try XCTUnwrap(Bundle.module.url(forResource: "screen-915.png", withExtension: nil, subdirectory: "Fixtures"))
    try FileManager.default.copyItem(at: screen, to: Integration.pictureFile)
    var dated = Date()
    var dates = [dated]
    try FileManager.default.setAttributes([.modificationDate: dated], ofItemAtPath: Integration.pictureFile.path)
    let session = Session()
    let handled = Locked<[Date]>([])
    let quick = Locked<[Date]>([])
    let reached = Locked(false)
    let open = Locked(false)
    let gate = DispatchSemaphore(value: 0)
    let token = session.onFrame { _, time in
      // Held at its first frame until the test lets it go: slower than any picture can come.
      reached.value = true
      if !open.value { _ = gate.wait(timeout: .now() + 60) }
      handled.value.append(time)
    }
    _ = session.onFrame { _, time in quick.value.append(time) }
    session.start()
    var released = false
    defer {
      if !released {
        open.value = true
        gate.signal()
      }
      session.stop()
    }
    /// Waits until the session has taken the picture dated `date`: true once it has.
    func taken(_ date: Date) -> Bool {
      let deadline = Date() + 5
      while Date() < deadline {
        if let came = session.pictureCame, abs(came.timeIntervalSince(date)) < 0.01 { return true }
        Thread.sleep(forTimeInterval: 0.01)
      }
      return false
    }
    XCTAssertTrue(taken(dated), "The first picture taken")
    let deadline = Date() + 5
    while !reached.value, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
    XCTAssertTrue(reached.value, "The slow handler has its first frame")
    // Ten more pictures, each dated a moment later, each taken while the slow handler still holds its first frame.
    for i in 1...10 {
      dated += 0.2
      dates.append(dated)
      try FileManager.default.setAttributes([.modificationDate: dated], ofItemAtPath: Integration.pictureFile.path)
      XCTAssertTrue(taken(dated), "Picture \(i) taken as it came, the slow handler holding nothing up")
    }
    XCTAssertEqual(handled.value, [], "The slow handler behind: every frame still waiting for it")
    XCTAssertEqual(quick.value, [], "The handlers after it wait their turn")
    // Let go, and removed: every frame taken before reaches it, in order, and the next handler too.
    open.value = true
    gate.signal()
    released = true
    session.removeFrameHandler(token)
    let atRemoval = handled.value
    XCTAssertEqual(atRemoval.count, dates.count, "Each picture a frame, none passed over while the handler was slow")
    for (got, sent) in zip(atRemoval, dates) { XCTAssertEqual(got.timeIntervalSince(sent), 0, accuracy: 0.01) }
    XCTAssertEqual(atRemoval, quick.value, "Once removed, each frame taken before reached it, in order")
    XCTAssertEqual(atRemoval, atRemoval.sorted())
    for i in 1...4 {
      dated += 0.2
      try FileManager.default.setAttributes([.modificationDate: dated], ofItemAtPath: Integration.pictureFile.path)
      XCTAssertTrue(taken(dated), "Picture \(i) after the removal taken")
    }
    session.drainFrames()
    XCTAssertEqual(handled.value, atRemoval, "No frame after it was removed")
    XCTAssertEqual(quick.value.count, atRemoval.count + 4, "The other handler still has its frames")
  }

  func testWatching() throws {
    FeedState.touchWatching()
    let first = try FileManager.default.attributesOfItem(atPath: Integration.watchingFile.path)[.modificationDate]
    XCTAssertNotNil(first)
    FeedState.stopWatching()
    XCTAssertFalse(FileManager.default.fileExists(atPath: Integration.watchingFile.path))
  }

  func testVersionNames() {
    XCTAssertEqual(Session.shortVersion("tinySA4_v1.4-252-g2b4aa51-dirty"), "v1.4-252")
    XCTAssertEqual(Session.shortVersion("tinySA_v1.4-199-gdeadbee"), "v1.4-199")
    XCTAssertEqual(ScreenSize.of(version: "tinySA4_v1.4-252"), .ultra)
    XCTAssertEqual(ScreenSize.of(version: "tinySA_v1.4-199"), .basic)
  }
}

private final class Flag: @unchecked Sendable {
  private let lock = NSLock()
  private var value = false
  var isSet: Bool { lock.withLock { value } }
  func set() { lock.withLock { value = true } }
}

/// A value read and written from more than one thread.
final class Locked<Value>: @unchecked Sendable {
  private let lock = NSLock()
  private var stored: Value
  init(_ value: Value) { stored = value }
  var value: Value {
    get { lock.locked { stored } }
    set { lock.locked { stored = newValue } }
  }
}
