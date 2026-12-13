import TinySAKit
import XCTest

@testable import TinySAScreen

/// The check at launch puts an attenuation set by hand to 0 dB on AUTO without asking (the least attenuation: AUTO can
/// only add protection), and asks about the rest as before. More set by hand, AUTO, and the attenuation hold's own
/// level are left; with the check off, or Attenuation: Auto unchecked, nothing is done.
final class LaunchCheckAttenuationTests: XCTestCase {
  private func state(manual: Bool, attenuation: Double?, held: Bool = false, paused: Bool = false) -> AnalyzerSetup.State {
    var state = AnalyzerSetup.State(traces: AnalyzerTraces.State(AnalyzerTraces.suggested), markers: [], paused: paused)
    state.panel = AnalyzerSetup.Panel(manualAttenuation: manual)
    state.attenuation = attenuation
    state.attenuationHeld = held
    return state
  }

  private func check(_ state: AnalyzerSetup.State, items: Set<AnalyzerSetup.Item> = Set(AnalyzerSetup.Item.allCases),
    checkOn: Bool = true) -> (automatic: [AnalyzerSetup.Item], asked: [AnalyzerSetup.Item])
  {
    let split = AppDelegate.launchCheck(AnalyzerSetup.differences(state, items: items), checkOn: checkOn)
    return (split.automatic.map(\.item), split.asked.map(\.item))
  }

  func testZeroDecibelsByHandGoesOnAUTOWithoutAsking() {
    let zero = check(state(manual: true, attenuation: 0))
    XCTAssertEqual(zero.automatic, [.attenuation], "attenuate auto sent")
    XCTAssertEqual(zero.asked, [], "and not asked about")
    // With something else to ask about, that's asked as before, the attenuation not among it.
    let paused = check(state(manual: true, attenuation: 0, paused: true))
    XCTAssertEqual(paused.automatic, [.attenuation])
    XCTAssertEqual(paused.asked, [.sweeping])
  }

  func testEverythingElseIsLeft() {
    XCTAssertEqual(check(state(manual: true, attenuation: 20)).automatic, [], "20 dB by hand: neither sent")
    XCTAssertEqual(check(state(manual: true, attenuation: 20)).asked, [], "nor asked about")
    XCTAssertEqual(check(state(manual: true, attenuation: nil)).automatic, [], "a level not read")
    XCTAssertEqual(check(state(manual: false, attenuation: 7)).automatic, [], "AUTO")
    XCTAssertEqual(check(state(manual: true, attenuation: 0, held: true)).automatic, [], "the hold's own 0 dB")
    XCTAssertEqual(check(state(manual: true, attenuation: 0), checkOn: false).automatic, [], "Don't ask again")
    XCTAssertEqual(check(state(manual: true, attenuation: 0), checkOn: false).asked, [])
    var items = Set(AnalyzerSetup.Item.allCases)
    items.remove(.attenuation)
    XCTAssertEqual(check(state(manual: true, attenuation: 0), items: items).automatic, [], "Attenuation: Auto unchecked")
  }
}
