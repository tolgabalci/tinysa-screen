import XCTest

@testable import TinySAKit

final class InstrumentTests: XCTestCase {
  /// tinySAs and the NanoVNAs whose firmware speaks the same console; never another USB serial device.
  func testKnowsInstrumentsByTheirUSBName() {
    XCTAssertEqual(Instrument(product: "tinySA4"), .tinySA)
    XCTAssertEqual(Instrument(product: "tinySA"), .tinySA)
    XCTAssertEqual(Instrument(product: "NanoVNA-H4"), .nanoVNA)
    XCTAssertEqual(Instrument(product: "NanoVNA-H"), .nanoVNA)
    XCTAssertEqual(Instrument(product: "NanoVNA"), .nanoVNA)
    XCTAssertNil(Instrument(product: "NanoVNA-F"))
    XCTAssertNil(Instrument(product: "NanoVNA V2"))
    XCTAssertNil(Instrument(product: "USB Serial"))
  }

  func testScreenSizes() {
    XCTAssertEqual(ScreenSize.of(version: "tinySA4_v1.4-252-g2b4aa51"), .ultra)
    XCTAssertEqual(ScreenSize.of(version: "tinySA_v1.4-199"), .basic)
    XCTAssertEqual(ScreenSize.of(nanoVNA: "NanoVNA-H4"), .ultra)
    XCTAssertEqual(ScreenSize.of(nanoVNA: "NanoVNA-H"), .basic)
  }

  /// A `data` reply read over the live screen is given to a program only when it's numbers and nothing else. A tinySA
  /// lists a level a line. A NanoVNA lists a point a line, real then imaginary, as NanoVNA-D's source prints them
  /// ("%f %f"). Each instrument's reply is taken only in its own form, so text from among the screen's regions is never
  /// passed on as levels.
  func testADataReplyIsNumbersAsItsInstrumentListsThem() {
    let levels = "-7.862500e+01\r\n-7.900000e+01\r\n-8.012500e+01\r\n"
    let points = "0.999512 -0.003418\r\n0.998047 -0.007324\r\n-0.512207 0.846191\r\n"
    XCTAssertTrue(AnalyzerConsole.isNumberList(levels))
    XCTAssertTrue(AnalyzerConsole.isNumberList(levels, from: .tinySA))
    XCTAssertTrue(AnalyzerConsole.isNumberList(points, from: .nanoVNA))
    XCTAssertFalse(AnalyzerConsole.isNumberList(points), "a tinySA's levels are one a line")
    XCTAssertFalse(AnalyzerConsole.isNumberList(points, from: .tinySA))
    XCTAssertFalse(AnalyzerConsole.isNumberList(levels, from: .nanoVNA), "a NanoVNA's points are two numbers a line")
    // Neither takes what isn't numbers alone, a single line, or a line of another length.
    for instrument in [Instrument.tinySA, .nanoVNA] {
      XCTAssertFalse(AnalyzerConsole.isNumberList("", from: instrument))
      XCTAssertFalse(AnalyzerConsole.isNumberList("usage: data [array]", from: instrument))
      XCTAssertFalse(AnalyzerConsole.isNumberList("keypad active", from: instrument))
      XCTAssertFalse(AnalyzerConsole.isNumberList("-7.5e+01\nbulk not a level\n", from: instrument))
      XCTAssertFalse(AnalyzerConsole.isNumberList("0.5 -0.25\nbulk 0.5\n", from: instrument))
      XCTAssertFalse(AnalyzerConsole.isNumberList("0.5 -0.25 0.125\n0.5 -0.25 0.125\n", from: instrument))
    }
    XCTAssertFalse(AnalyzerConsole.isNumberList("-7.862500e+01\n"), "one level alone")
    XCTAssertFalse(AnalyzerConsole.isNumberList("0.999512 -0.003418\n", from: .nanoVNA), "one point alone")
    XCTAssertFalse(AnalyzerConsole.isNumberList("0.5 -0.25\n0.5\n", from: .nanoVNA), "a point cut short")
    XCTAssertTrue(AnalyzerConsole.isNumberList("0.5\t-0.25\n  0.5 -0.25  \n", from: .nanoVNA))
    // What a program gets as `values` already counts the numbers a line.
    let numbers = Automation.numbers(in: points, to: "data 0")
    XCTAssertEqual(numbers?.columns, 2)
    XCTAssertEqual(numbers?.values.count, 6)
  }

  func testShortVersions() {
    XCTAssertEqual(Session.shortVersion("tinySA4_v1.4-252-g2b4aa51"), "v1.4-252")
    XCTAssertEqual(Session.shortVersion("1.2.52"), "v1.2.52")
  }

  #if !STORE_EDITION
    /// Who has the port is waited for however long it takes, and the port opened only once it's known no other program
    /// has it: a program that opened it without exclusive access doesn't refuse another open. On a busy Mac lsof took
    /// 5.7 s, and over 10 s once. Past `PortUsers.slow` the window says the session is checking, and only a hung lsof
    /// (past `PortUsers.limit`) is stopped, who has the port not known then. Here the times are scaled down: the note
    /// after 0.05 s, the answer after 0.4 s.
    func testWhoHasThePortIsWaitedForAndNeverTakenForFree() {
      XCTAssertNil(PortUsers.of("/dev/null", limit: 0.001), "hung: not known")

      let session = Session()
      session.devices = { [Device(path: "/dev/null", product: "tinySA4", serialNumber: "none")] }
      session.portUsersNote = 0.05
      let asks = LockedValue(0)
      session.portUsers = { _ in
        asks.locked { asks.value += 1 }
        Thread.sleep(forTimeInterval: 0.4)
        return []
      }
      session.start()
      defer { session.stop() }
      let checking = "Checking whether another program is using the tinySA…"
      var notes: [String] = []
      let until = Date() + 3
      while session.status.why != "not-answering", Date() < until {
        if let note = session.status.note, notes.last != note { notes.append(note) }
        Thread.sleep(forTimeInterval: 0.01)
      }
      XCTAssertTrue(notes.contains(checking), "the note while it checks: \(notes)")
      XCTAssertEqual(session.status.why, "not-answering", "the port opened once none was known to have it")
      XCTAssertEqual(asks.locked { asks.value }, 1, "one check, waited for")
    }
  #endif

  #if !STORE_EDITION
    /// Who has the tinySA's port, as the window's note names them: tinySA Screen's own command line by the program it
    /// works for (its --name, the console, else the program that ran it), as that program's session is named; the app
    /// itself as it is. A program by its script's name when an interpreter or a shell runs it.
    func testThePortsUsersAreNamedForTheirPrograms() throws {
      let send = ["/usr/local/bin/tinysa-screen", "send", "--stdin", "--name", "survey.py", "--hold"]
      XCTAssertEqual(
        PortUsers.commandLine(arguments: send, parent: "python3"), "survey.py via \(Edition.name)'s command line")
      XCTAssertEqual(
        PortUsers.commandLine(arguments: ["tinysa-screen", "peaks", "-s", "10"], parent: "bench.sh"),
        "bench.sh via \(Edition.name)'s command line")
      XCTAssertEqual(
        PortUsers.commandLine(arguments: ["tinysa-screen", "console", "--hold"], parent: "zsh"),
        "console via \(Edition.name)'s command line")
      XCTAssertNil(PortUsers.commandLine(arguments: ["tinysa-screen"], parent: "launchd"), "the app")
      XCTAssertNil(PortUsers.commandLine(arguments: ["tinysa-screen", "-psn_0_12345"], parent: "launchd"), "the app")
      XCTAssertNil(PortUsers.commandLine(arguments: ["tinysa-screen", "trace"], parent: nil), "no name to give")

      XCTAssertEqual(Programs.name(running: ["/usr/bin/python3", "/Users/me/survey.py", "--sleds", "2"]), "survey.py")
      XCTAssertEqual(Programs.name(running: ["python3.12", "-m", "bench.run"]), "bench.run")
      XCTAssertEqual(Programs.name(running: ["python3", "-c", "print(1)"]), "python3")
      XCTAssertEqual(Programs.name(running: ["-zsh"]), "zsh")
      XCTAssertEqual(Programs.name(running: ["/bin/bash", "./run.sh"]), "run.sh")
      XCTAssertEqual(Programs.name(running: ["/Applications/Tool.app/Contents/MacOS/Tool", "--x"]), "Tool")

      // A process of this user's: its arguments as it was started, and this process as its parent.
      let sleeper = Process()
      sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
      sleeper.arguments = ["30"]
      try sleeper.run()
      defer { sleeper.terminate() }
      XCTAssertEqual(Programs.arguments(of: sleeper.processIdentifier)?.last, "30")
      XCTAssertEqual(Programs.parent(of: sleeper.processIdentifier), getpid())
      XCTAssertEqual(Programs.name(sleeper.processIdentifier), "sleep")
    }
  #endif

  /// Tests never open an analyzer on the Mac they run on: a tinySA on its USB may be in someone's use,
  /// so in a test the instruments on USB are none, unless a stand-in's port is named. Listing them reads the IOKit
  /// registry only; no port is opened.
  func testNoAnalyzerOnUSBInTests() throws {
    try XCTSkipIf(ProcessInfo.processInfo.environment["TINYSA_SCREEN_STANDIN_PORT"] != nil, "a stand-in is named")
    XCTAssertEqual(DeviceFinder.instruments().map(\.path), [])
    XCTAssertEqual(DeviceFinder.tinySAs().map(\.path), [])
  }
}
