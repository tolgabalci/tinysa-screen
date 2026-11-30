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

  func testShortVersions() {
    XCTAssertEqual(Session.shortVersion("tinySA4_v1.4-252-g2b4aa51"), "v1.4-252")
    XCTAssertEqual(Session.shortVersion("1.2.52"), "v1.2.52")
  }

  /// Who has the tinySA's port, as the window's note names them: tinySA Screen's own command line by the program it
  /// works for (its --name, the console, else the program that ran it), as that program's session is named; the app
  /// itself as it is. A program by its script's name when an interpreter or a shell runs it.
  func testThePortsUsersAreNamedForTheirPrograms() throws {
    let send = ["/usr/local/bin/tinysa-screen", "send", "--stdin", "--name", "survey.py", "--hold"]
    XCTAssertEqual(
      PortUsers.commandLine(arguments: send, parent: "python3"), "survey.py, through tinySA Screen's command line")
    XCTAssertEqual(
      PortUsers.commandLine(arguments: ["tinysa-screen", "peaks", "-s", "10"], parent: "bench.sh"),
      "bench.sh, through tinySA Screen's command line")
    XCTAssertEqual(
      PortUsers.commandLine(arguments: ["tinysa-screen", "console", "--hold"], parent: "zsh"),
      "console, through tinySA Screen's command line")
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

  /// Tests never open an analyzer on the Mac they run on: a tinySA on its USB is in someone else's use (a bench's),
  /// so in a test the instruments on USB are none, unless a stand-in's port is named. Listing them reads the IOKit
  /// registry only; no port is opened.
  func testNoAnalyzerOnUSBInTests() throws {
    try XCTSkipIf(ProcessInfo.processInfo.environment["TINYSA_SCREEN_STANDIN_PORT"] != nil, "a stand-in is named")
    XCTAssertEqual(DeviceFinder.instruments().map(\.path), [])
    XCTAssertEqual(DeviceFinder.tinySAs().map(\.path), [])
  }
}
