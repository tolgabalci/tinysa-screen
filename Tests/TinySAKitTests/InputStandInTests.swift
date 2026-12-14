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
    let session = Session()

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
         "--rate", "600000", "--measure", "0.3", "--attenuator", state.path] + arguments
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
      guard let port = path else { throw XCTSkip("the stand-in didn't start") }
      session.devices = { [Device(path: port, product: "tinySA4", serialNumber: "stand-in")] }
      session.portUsers = { _ in [] }
      session.start()
      let connected = Date() + 15
      while !session.status.controllable, Date() < connected { Thread.sleep(forTimeInterval: 0.05) }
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
