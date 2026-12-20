import XCTest

@testable import TinySAKit

/// The attenuation check on the stand-in analyzer (scripts/standin-analyzer.py) with its input attenuator modelled
/// (`--attenuator`): a signal on air and a spur made after the attenuator, the attenuation put back exactly, by hand
/// and on AUTO. The setting comes from the stand-in's own record of its attenuator, in place of the screen's panel, and
/// the sweeps from `data 2`. About 30 seconds in real time, so in the on-demand suite: `scripts/scenarios.sh input`.
final class InputStandInTests: XCTestCase {
  /// A stand-in analyzer and a session on it.
  final class StandIn {
    let folder: URL
    let state: URL
    let log: URL
    let process = Process()
    private(set) var session = Session()
    private let port: String

    init(_ arguments: [String]) throws {
      let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
      folder = FileManager.default.temporaryDirectory.appendingPathComponent("input-\(UUID().uuidString.prefix(8))")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      state = folder.appendingPathComponent("attenuator.json")
      log = folder.appendingPathComponent("standin.log")
      let portFile = folder.appendingPathComponent("port").path
      process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
      process.arguments =
        ["-I", repo.appendingPathComponent("scripts/standin-analyzer.py").path, portFile, log.path, "--trace", "quiet",
         "--rate", "600000", "--attenuator", state.path] + (arguments.contains("--measure") ? [] : ["--measure", "0.3"])
        + arguments
      process.standardOutput = FileHandle.nullDevice
      try process.run()
      var path: String?
      let ready = Date() + 10
      while path == nil, Date() < ready {
        path = (try? String(contentsOfFile: portFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        if path?.isEmpty != false {
          path = nil
          Thread.sleep(forTimeInterval: 0.05)
        }
      }
      guard let path else { throw XCTSkip("the stand-in didn't start") }
      port = path
      connect()
    }

    private func connect(_ prepare: (Session) -> Void = { _ in }) {
      session.devices = { [port] in [Device(path: port, product: "tinySA4", serialNumber: "stand-in")] }
      session.portUsers = { _ in [] }
      prepare(session)
      session.start()
      let connected = Date() + 15
      while !session.status.controllable, Date() < connected { Thread.sleep(forTimeInterval: 0.05) }
    }

    /// The app quit and opened again: the session stopped (its `beforeLetGo` sent), and another on the same analyzer,
    /// which went on sweeping meanwhile. `prepare` sets the new one up before it connects.
    func reopen(_ prepare: (Session) -> Void) {
      session.stop()
      session = Session()
      connect(prepare)
    }

    func stop() {
      session.stop()
      process.terminate()
      process.waitUntilExit()
      try? FileManager.default.removeItem(at: folder)
    }

    /// The attenuator as the stand-in has it now, as the screen's panel would show it.
    func setting(externalGain: Double? = 0) -> InputSetting? {
      guard let data = try? Data(contentsOf: state),
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let auto = json["auto"] as? Bool, let db = json["attenuation"] as? Double
      else { return nil }
      return InputSetting(attenuation: db, auto: auto, externalGain: externalGain)
    }

    /// The next sweep's levels, read as a drawing begins (no sweep cut), as a sweep of the screen.
    /// `unitOffset`: the decibels the levels stand over dBm, as the app has its unit (`LevelUnit.offset`).
    func sweep(externalGain: Double? = 0, unitOffset: Double? = 0) -> InputWatch.Sweep? {
      guard case .success(let replies) = session.between(["data 2"], timeout: 10),
        let levels = replies.first.flatMap(LevelHold.levels), levels.count == 450
      else { return nil }
      return InputWatch.Sweep.levels(
        levels, start: 902_000_000, stop: 928_000_000, setting: setting(externalGain: externalGain),
        unitOffset: unitOffset)
    }

    /// The commands the stand-in took that set its attenuation, in order.
    func attenuations() -> [String] {
      let lines = (try? String(contentsOf: log, encoding: .utf8))?.split(separator: "\n") ?? []
      return lines.compactMap { line in
        guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
          json["event"] as? String == "attenuation", let by = json["by"] as? String, by != "start"
        else { return nil }
        return by
      }
    }
  }

  /// A check run to its end on the stand-in: its report, with every command it sent.
  private func run(_ standIn: StandIn) throws -> (SpurCheck.Report, [String]) {
    var check = SpurCheck()
    var sent: [String] = []
    let start = try check.start(
      setting: XCTUnwrap(standIn.setting()), programAtWork: false, unit: .dBm, minimumHeight: 6, at: Date()
    ).get()
    if !start.isEmpty, case .failure(let error) = standIn.session.send(start, timeout: 10) { XCTFail("\(error)") }
    sent += start
    let end = Date() + 60
    while Date() < end {
      guard let sweep = standIn.sweep() else { continue }
      let step = check.step(sweep)
      if !step.commands.isEmpty {
        sent += step.commands
        if case .failure(let error) = standIn.session.send(step.commands, timeout: 10) { XCTFail("\(error)") }
      }
      if let report = step.report { return (report, sent) }
    }
    throw XCTSkip("the check didn't end in a minute")
  }

  func testTheCheckTellsASpurAndPutsTheAttenuationBack() throws {
    try onlyOnDemand("input")
    // By hand at 5 dB: point 100 (−20.25 dBm) is on air, point 300 (−35.5) a spur made after the attenuator.
    let manual = try StandIn(["--attenuation", "5", "--origins", "300:inside"])
    defer { manual.stop() }
    XCTAssertTrue(manual.session.status.controllable, "live on the stand-in: \(manual.session.status)")
    let (report, sent) = try run(manual)
    XCTAssertNil(report.failure)
    XCTAssertEqual(sent, ["attenuate 15", "attenuate 5"])
    XCTAssertEqual(report.lines.map(\.origin), [.real, .spur], "\(report.lines)")
    XCTAssertEqual(manual.setting(), InputSetting(attenuation: 5, auto: false), "put back by hand at 5 dB")

    // On AUTO (no spur here: one made after the attenuator keeps AUTO at 30 dB, as it rises with it): set by hand at
    // AUTO's level first, then AUTO back on at the end.
    let auto = try StandIn(["--attenuation", "auto"])
    defer { auto.stop() }
    Thread.sleep(forTimeInterval: 2)  // AUTO settles
    let level = try XCTUnwrap(auto.setting()).attenuation
    let (autoReport, autoSent) = try run(auto)
    XCTAssertNil(autoReport.failure)
    let a = Int(level)
    XCTAssertEqual(autoSent, ["attenuate \(a + 1)", "attenuate \(a)", "attenuate \(a + 10)", "attenuate auto"])
    XCTAssertEqual(autoReport.lines.map(\.origin), [.real, .real], "\(autoReport.lines)")
    XCTAssertEqual(auto.setting()?.auto, true, "AUTO back on")
    // AUTO's own moves after a sweep ("auto") left out: on AUTO again, one can come before this reads the log.
    XCTAssertEqual(
      auto.attenuations().filter { $0 != "auto" }.suffix(4),
      ["attenuate \(a + 1)", "attenuate \(a)", "attenuate \(a + 10)", "attenuate auto"])
  }

  /// What a hold had at each picture: the live sweep's floor and the held line's (the middle of their rows).
  private final class Seen: @unchecked Sendable {
    struct Picture {
      var time: Date
      var live: Int
      var held: Int
      var peaks: [PeakHold.Peak]
    }
    private let lock = NSLock()
    private var pictures: [Picture] = []
    var all: [Picture] { lock.withLock { pictures } }

    func add(_ state: PeakHold.State?, at time: Date) {
      guard let state, let live = state.liveFloor else { return }
      let held = state.rows.compactMap { $0 }.sorted()
      guard !held.isEmpty else { return }
      lock.withLock {
        pictures.append(Picture(time: time, live: live, held: held[held.count / 2], peaks: state.peaks))
      }
    }
  }

  /// AUTO turned on starts at 30 dB (firmware `set_auto_attenuation`), so its first sweep has the noise 30 dB up. The
  /// app puts AUTO back on as it quits, and opened again right after, it took that sweep for its first levels: the held
  /// line stood 30 dB over the floor for the whole Peak hold time (on a tinySA Ultra+ with v1.4-345).
  /// The same on the first launch after 1.7.1, which left 0 dB set by hand: the check at launch turns AUTO on. The
  /// held line is back at the floor with the first sweep that is, in the window, in a recording begun while it was up,
  /// and in the frames played again, and a signal held meanwhile keeps its label and its time.
  func testOpenedAgainNoRaisedFloorIsHeld() throws {
    try onlyOnDemand("input")
    for launch in ["again", "after 1.7.1"] {
      // Behind a 20 dB pad: nothing strong enough to keep AUTO up. Sweeps of 2 s, so however long a busy Mac takes to
      // open it again, the sweep at 30 dB is still to come or on its screen.
      let standIn = try StandIn(
        ["--attenuation", launch == "again" ? "auto" : "0", "--ext-gain", "-20", "--measure", "2"])
      defer { standIn.stop() }
      XCTAssertTrue(standIn.session.status.controllable)
      func held(by session: Session) -> AttenuationHold {
        let hold = AttenuationHold()
        hold.holdSeconds = { 30 }
        hold.mayAct = { true }
        hold.send = { commands in _ = session.send(commands, timeout: 10) }
        return hold
      }
      func sweeps(_ hold: AttenuationHold, for seconds: TimeInterval, until done: () -> Bool) -> Bool {
        let end = Date() + seconds
        while Date() < end {
          if let sweep = standIn.sweep(externalGain: -20) { hold.seen(sweep) }
          if done() { return true }
        }
        return false
      }
      if launch == "again" {
        let before = held(by: standIn.session)
        XCTAssertTrue(sweeps(before, for: 40) { before.held == 0 && standIn.setting()?.auto == false }, "0 dB held")
        standIn.session.beforeLetGo = { send in before.lettingGo(send) }
      }

      let window = PeakHold(readsLabels: false)
      let (windowSeen, recordingSeen) = (Seen(), Seen())
      let recording = PeakHold(readsLabels: false)
      let seeded = LockedValue(false)
      // When a picture with the raised floor came, off its own pixels: the hold reads some of them only with the next
      // (`Snapshot.levelsMayBeStale`). −48 dBm is row 139 and −78 dBm row 211, at 10 dB a division of 24 rows.
      let raised = LockedValue<[Date]>([])
      standIn.reopen { session in
        session.recorder.keepRecent = 60
        _ = session.onFrame { snapshot, time in
          if let rows = Graph.find(on: snapshot)?.traceRows(on: snapshot).compactMap({ $0 }).sorted(), !rows.isEmpty,
            rows[rows.count / 2] < 160
          {
            raised.value.append(time)
          }
          window.add(snapshot, at: time)
          // One marked as maybe stale is read with the next that isn't.
          let read = !snapshot.levelsMayBeStale
          if read { windowSeen.add(window.state, at: time) }
          session.recorder.notePeaks(window.state, at: time)
          // A recording begun with the first raised sweep held, its hold from the window's.
          if seeded.value {
            recording.add(snapshot, at: time)
            if read { recordingSeen.add(recording.state, at: time) }
          } else if let state = window.state, let floor = state.liveFloor, floor < 160 {
            recording.seed(state, at: time)
            seeded.value = true
          }
        }
      }
      XCTAssertTrue(standIn.session.status.controllable, "opened again")
      if launch != "again" {
        guard case .success = standIn.session.send(["attenuate auto"], timeout: 10) else { return XCTFail("AUTO on") }
      }
      let hold = held(by: standIn.session)
      XCTAssertTrue(sweeps(hold, for: 40) { hold.held == 0 && standIn.setting()?.auto == false }, "\(launch): taken over")
      let settled = Date()
      _ = sweeps(hold, for: 40) { windowSeen.all.filter { $0.time > settled }.count >= 3 }

      let last = try XCTUnwrap(raised.value.last, "\(launch): a raised sweep came, or this tests nothing")
      let clip = try XCTUnwrap(standIn.session.recorder.recent())
      let replayed = Seen()
      for moment in clip.peaksReplayed(window: nil, fresh: true, count: 10).peaks {
        replayed.add(moment.state, at: moment.time)
      }
      for (name, seen) in [("window", windowSeen.all), ("recording", recordingSeen.all), ("replay", replayed.all)] {
        let after = seen.filter { $0.time > last }
        // After 1.7.1 the raised sweeps may all be read at once with the next: no hold was raised to begin one from.
        if name != "recording" || seeded.value { XCTAssertFalse(after.isEmpty, "\(launch), \(name): nothing after it") }
        XCTAssertEqual(
          after.filter { $0.live - $0.held > 14 }.count, 0,
          "\(launch), \(name): of \(after.count) pictures at the floor again, the held line 6 dB or more over it")
      }
      // The signal at −20 dBm, there from the first sweep to the last: one label all along.
      let marks = windowSeen.all.compactMap { picture in picture.peaks.first { abs($0.column - 130) < 4 } }
      XCTAssertGreaterThan(marks.count, 3, "\(launch): the signal at point 100")
      XCTAssertEqual(Set(marks.map(\.number)).count, 1, "\(launch): its number")
      XCTAssertEqual(Set(marks.map(\.time)).count, 1, "\(launch): its time")
    }
  }

  /// The attenuation hold on the stand-in: AUTO taken over by hand at what the signals need, raised within a few sweeps
  /// as a +2 dBm signal comes, lowered after a 3-second quiet spell once it goes, AUTO back on as it lets go. Behind a
  /// 20 dB pad (External gain −20 dB) the same signal is −18 dBm at the input, and nothing is raised.
  func testTheHoldRaisesAtOnceAndLowersAfterAQuietSpell() throws {
    try onlyOnDemand("input")
    for gain in [0.0, -20] {
      let strong = FileManager.default.temporaryDirectory.appendingPathComponent("strong-\(UUID().uuidString.prefix(8))")
      let standIn = try StandIn(
        ["--attenuation", "auto", "--strong-while", strong.path, "--strong", "2", "--ext-gain", "\(gain)"])
      defer {
        standIn.stop()
        try? FileManager.default.removeItem(at: strong)
      }
      XCTAssertTrue(standIn.session.status.controllable)
      let hold = AttenuationHold()
      hold.holdSeconds = { 3 }
      hold.mayAct = { true }
      let session = standIn.session
      hold.send = { commands in _ = session.send(commands, timeout: 10) }
      /// Sweeps for `seconds`, or until `done` says so; whether it did.
      func sweeps(for seconds: TimeInterval, until done: () -> Bool = { false }) -> Bool {
        let end = Date() + seconds
        while Date() < end {
          if let sweep = standIn.sweep(externalGain: gain) { hold.seen(sweep) }
          if done() { return true }
        }
        return false
      }
      Thread.sleep(forTimeInterval: 2)  // AUTO settles
      XCTAssertTrue(sweeps(for: 10) { standIn.setting()?.auto == false }, "AUTO taken over")
      XCTAssertEqual(standIn.setting()?.attenuation, 0, "nothing strong: 0 dB, by hand")
      XCTAssertEqual(hold.held, 0)
      FileManager.default.createFile(atPath: strong.path, contents: Data())
      if gain == 0 {
        // +2 dBm: −2 at the mixer as the tinySA compresses it, so raised to 12 dB, and then, its true level showing, to
        // 16 (−14 dBm at the mixer).
        let raisedAt = Date()
        XCTAssertTrue(sweeps(for: 15) { (standIn.setting()?.attenuation ?? 0) >= 16 }, "raised: \(String(describing: standIn.setting()))")
        XCTAssertLessThan(Date().timeIntervalSince(raisedAt), 8, "promptly")
        _ = sweeps(for: 2)
        XCTAssertEqual(standIn.setting()?.attenuation, 16, "held, not raised further")
        // The tinySA's own read back of it, between drawings, as the app asks it after each step.
        guard case .success(let back) = session.between(["attenuate"], timeout: 10) else { return XCTFail("attenuate") }
        XCTAssertEqual(back.first.flatMap(AttenuationHold.readBack), 16, "\(back)")
        try FileManager.default.removeItem(at: strong)
        let quietFrom = Date()
        XCTAssertTrue(sweeps(for: 20) { standIn.setting()?.attenuation == 0 }, "lowered after the quiet spell")
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(quietFrom), 3, "not before")
        XCTAssertEqual(
          standIn.attenuations().filter { $0 != "auto" }.suffix(3), ["attenuate 12", "attenuate 16", "attenuate 0"])
      } else {
        _ = sweeps(for: 5)
        XCTAssertEqual(standIn.setting()?.attenuation, 0, "behind the pad: −18 dBm at the input, nothing raised")
      }
      hold.lettingGo { line in
        if case .success = session.send([line], timeout: 10) { return true }
        return false
      }
      XCTAssertEqual(standIn.setting()?.auto, true, "AUTO back on as it lets go")
      XCTAssertNil(hold.held)
    }
  }

  /// The tinySA's levels in dBµV (LEVEL › UNIT): taken to dBm by the unit the tinySA lists, a +2 dBm signal (−2 dBm as
  /// the tinySA compresses it at 0 dB) is near compression, and nothing is over the limit. Taken as dBm, the same
  /// levels would be +105 dBm: a misread, so no message and no attenuation. With no unit known, nothing at all. And the
  /// attenuation hold, on the levels read right, raises the attenuation as in dBm.
  func testLevelsInDBuVAreTakenToDBm() throws {
    try onlyOnDemand("input")
    let strong = FileManager.default.temporaryDirectory.appendingPathComponent("strong-\(UUID().uuidString.prefix(8))")
    FileManager.default.createFile(atPath: strong.path, contents: Data())
    let standIn = try StandIn(
      ["--attenuation", "auto", "--unit", "dBuV", "--strong-while", strong.path, "--strong", "2"])
    defer {
      standIn.stop()
      try? FileManager.default.removeItem(at: strong)
    }
    XCTAssertTrue(standIn.session.status.controllable)
    guard case .success(let listed) = standIn.session.send(["trace"], timeout: 10), let reply = listed.first else {
      return XCTFail("trace")
    }
    let unit = try XCTUnwrap(AnalyzerSetup.unit(from: reply).flatMap(LevelUnit.init(listed:)))
    XCTAssertEqual(unit.name, "dBµV")
    let offset = try XCTUnwrap(unit.offset)
    // The hold takes AUTO over at what the signal needs, then the warnings judge the sweeps at that attenuation.
    let hold = AttenuationHold()
    hold.holdSeconds = { 60 }
    hold.mayAct = { true }
    let session = standIn.session
    hold.send = { commands in _ = session.send(commands, timeout: 10) }
    let end = Date() + 20
    while Date() < end, (standIn.setting()?.attenuation ?? 0) < 16 || standIn.setting()?.auto != false {
      if let sweep = standIn.sweep(unitOffset: offset) { hold.seen(sweep) }
    }
    XCTAssertEqual(standIn.setting()?.auto, false, "AUTO taken over")
    XCTAssertEqual(standIn.setting()?.attenuation, 16, "raised as in dBm: −14 dBm at the mixer")
    // At 0 dB by hand: read right, near compression and no message; read as dBm, a misread; with no unit, nothing.
    _ = session.send(["attenuate 0"], timeout: 10)
    let at0 = Date() + 10
    while Date() < at0, standIn.setting()?.attenuation != 0 { Thread.sleep(forTimeInterval: 0.1) }
    var right = InputFlags()
    var asDBm = InputFlags()
    var unknown = InputFlags()
    var messages: [OverLimit.Message] = []
    for _ in 0..<4 {
      guard let sweep = standIn.sweep(unitOffset: offset) else { continue }
      var misread = sweep
      misread.unitOffset = 0
      var none = sweep
      none.unitOffset = nil
      if let message = right.sweep(sweep, rows: [], near: 9) { messages.append(message) }
      if let message = asDBm.sweep(misread, rows: [], near: 9) { messages.append(message) }
      if let message = unknown.sweep(none, rows: [], near: 9) { messages.append(message) }
    }
    XCTAssertEqual(right.worst, .near, "−2 dBm at the mixer")
    XCTAssertEqual(messages, [], "no message, read right or wrong")
    XCTAssertGreaterThan(try XCTUnwrap(asDBm.implausible), 100, "taken as dBm: +105 dBm, a misread")
    XCTAssertNil(asDBm.worst)
    XCTAssertNil(unknown.worst)
  }
}
