import AppKit
import TinySAKit
import XCTest

@testable import TinySAScreen

/// The toolbar's Max Decay button: on as the tinySA shows Max Decay's trace, dimmed where the window can't set the
/// traces, a click that hides or shows the trace and nothing else; and the person's choice with it, which wins over the
/// rule (Max Decay hidden while peaks are kept for under a minute) until the Peaks choice changes or, while peaks are
/// kept, Peak hold time crosses 1 minute. Settings come from a defaults suite of the test's own, never the app's.
@MainActor
final class MaxDecayButtonTests: XCTestCase {
  private typealias Trace = AnalyzerTraces.Trace

  private func defaults() throws -> (UserDefaults, () -> Void) {
    let suite = "tinysa-screen-tests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    Preferences.register(in: defaults)
    return (defaults, { defaults.removePersistentDomain(forName: suite) })
  }

  // MARK: The button

  func testTheButtonFollowsWhatTheTinySAShows() {
    let shown = DecayButton(trace: 2, state: Trace(on: true, mode: .maxDecay))
    XCTAssertTrue(shown.on)
    XCTAssertTrue(shown.enabled)
    XCTAssertEqual(shown.click, .set(hidden: true), "shown: a click hides it")
    XCTAssertEqual(shown.accessibilityValue, "Trace 2 shown")

    let hidden = DecayButton(trace: 2, state: Trace(on: false, mode: .maxDecay))
    XCTAssertFalse(hidden.on)
    XCTAssertEqual(hidden.click, .set(hidden: false), "hidden in Max Decay: a click shows it")
    XCTAssertEqual(hidden.accessibilityValue, "Trace 2 hidden")

    // Turned on at the tinySA (ENABLE) or by a program: the button shows it as soon as the set-up knows it.
    var followed = hidden
    followed.state?.on = true
    XCTAssertTrue(followed.on)

    // Not read yet: off, and a click shows it (the switch reads first and does nothing when it already shows).
    let unknown = DecayButton(trace: 2, state: nil)
    XCTAssertFalse(unknown.on)
    XCTAssertTrue(unknown.enabled)
    XCTAssertEqual(unknown.click, .set(hidden: false))
    XCTAssertEqual(unknown.accessibilityValue, "Trace 2, not read yet")
  }

  /// A trace in another mode is left as it is: setting Max Decay is a `calc` change, which restarts every trace's hold.
  func testATraceInAnotherModeIsLeftAsItIs() {
    let averaged = DecayButton(trace: 2, state: Trace(on: true, mode: .average16))
    XCTAssertFalse(averaged.on)
    XCTAssertTrue(averaged.enabled)
    XCTAssertEqual(
      averaged.click, .refused("Trace 2 is in Average of 16. To use Max Decay, choose it from the Trace 2 menu."))
    XCTAssertEqual(averaged.accessibilityValue, "Trace 2 in Average of 16")
    XCTAssertTrue(averaged.tip.hasSuffix("To use Max Decay, choose it from the Trace 2 menu."), averaged.tip)

    let offLive = DecayButton(trace: 2, state: Trace(on: false, mode: .live))
    XCTAssertEqual(offLive.click, .refused("Trace 2 is off. To use Max Decay, choose it from the Trace 2 menu."))
    let offHolding = DecayButton(trace: 3, state: Trace(on: false, mode: .maxHold))
    XCTAssertEqual(
      offHolding.click, .refused("Trace 3 is off in Max Hold. To use Max Decay, choose it from the Trace 3 menu."))
    // A mode not read (the trace on, its calc not answered): tried, and the switch leaves a trace not in Max Decay.
    XCTAssertEqual(DecayButton(trace: 2, state: Trace(on: true, mode: nil)).click, .set(hidden: true))
  }

  /// Dimmed with no tinySA Ultra over USB, a program holding it or a feeder's pictures, and the reason in its tooltip;
  /// a click already on its way shows as asked, and another click waits for it.
  func testItCantBeUsedWhereTheTracesCantBeSet() {
    let held = "record.py is using the tinySA. To take it back, choose View › Take the tinySA Back…"
    let locked = DecayButton(trace: 2, state: Trace(on: true, mode: .maxDecay), unavailable: held)
    XCTAssertTrue(locked.on, "still shows the trace as it is")
    XCTAssertFalse(locked.enabled)
    XCTAssertEqual(locked.click, .refused(held))
    XCTAssertTrue(locked.tip.hasSuffix("\n\n" + held), locked.tip)

    var asked = DecayButton(trace: 2, state: Trace(on: true, mode: .maxDecay), asked: true)
    XCTAssertFalse(asked.on, "a hide on its way shows at once")
    XCTAssertEqual(asked.click, .busy)
    asked.unavailable = held
    XCTAssertTrue(asked.enabled, "not dimmed while its own click is on its way")
    asked.asked = false
    XCTAssertTrue(asked.on)
  }

  /// The tooltip names the trace it toggles (Trace 3 in magenta under tinySA Markers), what Max Decay does, the rule
  /// and how long the person's choice stays, in sentence case without semicolons or em dashes.
  func testTheTooltipNamesTheTraceAndTheRule() {
    let two = DecayButton(trace: AnalyzerTraces.decayTrace(keeping: nil), state: nil).tip
    XCTAssertTrue(two.hasPrefix("⌘D\nShows or hides the tinySA's Max Decay trace, Trace 2 in green. "), two)
    XCTAssertTrue(two.contains("While peaks are held for under a minute, \(Edition.name) hides it"), two)
    XCTAssertTrue(
      two.contains(
        "A choice made here stays until the Peaks choice changes or, while peaks are kept, Peak hold time crosses 1 "
          + "minute."), two)
    let three = DecayButton(trace: AnalyzerTraces.decayTrace(keeping: AnalyzerMarkers.holdTrace), state: nil).tip
    XCTAssertTrue(three.contains("Trace 3 in magenta"), three)
    XCTAssertTrue(three.contains("TRACE › TRACE 3"), three)
    for tip in [two, three] {
      XCTAssertFalse(tip.contains(";"), tip)
      XCTAssertFalse(tip.contains("—"), tip)
    }
  }

  // MARK: The person's choice and the rule

  func testThePersonsChoiceWinsUntilWhatTheRuleGoesByChanges() {
    let labels30 = DecayRule.Basis(peaks: "labels", holdSeconds: 30)
    XCTAssertTrue(labels30.underAMinute)
    XCTAssertFalse(DecayRule.Basis(peaks: "labels", holdSeconds: 60).underAMinute)
    XCTAssertFalse(DecayRule.Basis(peaks: "labels", holdSeconds: 0).underAMinute, "until cleared")
    XCTAssertEqual(DecayRule.Basis(peaks: "labels", holdSeconds: 45), labels30, "45 s is still under a minute")
    let shown = DecayRule.Choice(hidden: false, basis: labels30)
    XCTAssertTrue(DecayRule.hidden(rule: true, choice: nil, basis: labels30), "no choice: the rule")
    XCTAssertFalse(DecayRule.hidden(rule: true, choice: shown, basis: labels30), "the person's choice wins")
    XCTAssertTrue(
      DecayRule.hidden(rule: true, choice: shown, basis: DecayRule.Basis(peaks: "list", holdSeconds: 30)),
      "another Peaks choice: the rule again")
    XCTAssertFalse(
      DecayRule.hidden(rule: false, choice: shown, basis: DecayRule.Basis(peaks: "labels", holdSeconds: 120)),
      "crossed 1 minute: the rule again")
    // Peaks › None: nothing kept, so the hold time isn't counted and a crossing changes nothing.
    let none30 = DecayRule.Basis(peaks: DecayRule.Basis.none, holdSeconds: 30)
    XCTAssertFalse(none30.underAMinute)
    XCTAssertEqual(none30, DecayRule.Basis(peaks: DecayRule.Basis.none, holdSeconds: 120))
    XCTAssertEqual(none30, DecayRule.Basis(peaks: DecayRule.Basis.none, holdSeconds: 0))
    let hiddenUnderNone = DecayRule.Choice(hidden: true, basis: none30)
    XCTAssertTrue(
      DecayRule.hidden(
        rule: false, choice: hiddenUnderNone, basis: DecayRule.Basis(peaks: DecayRule.Basis.none, holdSeconds: 120)),
      "hidden under None: stays hidden through a crossing")
    XCTAssertFalse(
      DecayRule.hidden(rule: false, choice: hiddenUnderNone, basis: DecayRule.Basis(peaks: "labels", holdSeconds: 120)),
      "Labels chosen: the rule again")
  }

  /// As kept in the settings: the choice stands through a hold time on the same side of a minute, and ends as Peak hold
  /// time crosses 1 minute or the Peaks choice changes. The peaks off only while Trace 1 isn't live count as shown.
  func testTheKeptChoiceAndTheSettings() throws {
    let (defaults, done) = try defaults()
    defer { done() }
    defaults.set(30, forKey: Preferences.Key.peakWindow)
    XCTAssertTrue(Preferences.decayHidden(in: defaults), "Labels held for 30 s: hidden by the rule")
    XCTAssertNil(Preferences.decayChoice(in: defaults))
    let basis = Preferences.decayBasis(in: defaults)
    XCTAssertEqual(basis, DecayRule.Basis(peaks: "labels", underAMinute: true))
    Preferences.setDecayChoice(DecayRule.Choice(hidden: false, basis: basis), in: defaults)
    XCTAssertEqual(Preferences.decayChoice(in: defaults), DecayRule.Choice(hidden: false, basis: basis))
    XCTAssertFalse(Preferences.decayHidden(in: defaults), "shown with the button")
    XCTAssertTrue(Preferences.hidesDecay(in: defaults), "the rule alone still hides it")
    defaults.set(10, forKey: Preferences.Key.peakWindow)
    XCTAssertFalse(Preferences.decayHidden(in: defaults), "10 s: still under a minute, the choice stands")
    defaults.set(120, forKey: Preferences.Key.peakWindow)
    XCTAssertNotEqual(Preferences.decayBasis(in: defaults), basis)
    XCTAssertFalse(Preferences.decayHidden(in: defaults), "2 minutes: the rule, which shows it")
    defaults.set(30, forKey: Preferences.Key.peakWindow)
    defaults.set(PeakDisplay.box.rawValue, forKey: Preferences.Key.peakDisplay)
    XCTAssertTrue(Preferences.decayHidden(in: defaults), "Box: another Peaks choice, the rule hides it")
    defaults.set(PeakDisplay.labels.rawValue, forKey: Preferences.Key.peakDisplay)
    // The window's peaks off while Trace 1 isn't live: shown as Labels still, so the choice stands.
    defaults.set(false, forKey: Preferences.Key.peakHold)
    XCTAssertFalse(Preferences.decayHidden(in: defaults, peaksOff: .labels))
    XCTAssertEqual(Preferences.decayBasis(in: defaults).peaks, "none", "Peaks › None")
    XCTAssertFalse(Preferences.decayHidden(in: defaults), "None: the rule, nothing kept")
    // Hidden with the button under None: the hold time crossing 1 minute either way keeps it hidden.
    Preferences.setDecayChoice(
      DecayRule.Choice(hidden: true, basis: Preferences.decayBasis(in: defaults)), in: defaults)
    XCTAssertTrue(Preferences.decayHidden(in: defaults))
    defaults.set(300, forKey: Preferences.Key.peakWindow)
    XCTAssertTrue(Preferences.decayHidden(in: defaults), "None, 5 minutes: still hidden as chosen")
    defaults.set(0, forKey: Preferences.Key.peakWindow)
    XCTAssertTrue(Preferences.decayHidden(in: defaults), "None, until cleared: still hidden")
    defaults.set(10, forKey: Preferences.Key.peakWindow)
    XCTAssertTrue(Preferences.decayHidden(in: defaults), "None, 10 s: still hidden")
    defaults.set(30, forKey: Preferences.Key.peakWindow)
    defaults.set(true, forKey: Preferences.Key.analyzerMarkers)
    XCTAssertEqual(Preferences.decayBasis(in: defaults).peaks, "markers")
    XCTAssertTrue(Preferences.decayHidden(in: defaults), "tinySA Markers: the rule hides Trace 3")
    Preferences.setDecayChoice(nil, in: defaults)
    XCTAssertNil(Preferences.decayChoice(in: defaults))
  }

  /// The window's own looks at the rule: shown with the button under a 30 s hold (the rule noted as acted on with the
  /// choice, as the click does), nothing flips it back, not the hold changed to 45 s nor a program letting go; crossing
  /// 1 minute and back hides it again, said in the window; another Peaks choice applies the rule too.
  func testTheRuleLeavesThePersonsChoiceUntilItsBasisChanges() throws {
    let (defaults, done) = try defaults()
    defer { done() }
    defaults.set(30, forKey: Preferences.Key.peakWindow)
    var rule = DecayRule()
    func look() -> DecayRule.Step { rule.look(hidden: Preferences.decayHidden(in: defaults), markers: false) }
    XCTAssertEqual(look(), .nothing, "at launch: noted, hidden")
    // The click: the choice kept, the rule noted as acted on with it, the switch sent by the button itself.
    Preferences.setDecayChoice(
      DecayRule.Choice(hidden: false, basis: Preferences.decayBasis(in: defaults)), in: defaults)
    rule.done(hidden: false, markers: false)
    XCTAssertEqual(look(), .nothing, "the choice's own change of the settings: nothing more sent")
    defaults.set(45, forKey: Preferences.Key.peakWindow)
    XCTAssertEqual(look(), .nothing, "45 s: still under a minute")
    rule.waits()  // a program held the tinySA meanwhile
    XCTAssertEqual(look(), .act(hidden: false, announce: false), "it let go: shown, as chosen, nothing said")
    rule.done(hidden: false, markers: false)
    defaults.set(90, forKey: Preferences.Key.peakWindow)
    XCTAssertEqual(look(), .nothing, "crossed 1 minute: the rule shows it too")
    // The window drops the choice once it no longer stands, so going back doesn't bring it back.
    if Preferences.decayChoice(in: defaults)?.basis != Preferences.decayBasis(in: defaults) {
      Preferences.setDecayChoice(nil, in: defaults)
    }
    defaults.set(30, forKey: Preferences.Key.peakWindow)
    XCTAssertEqual(look(), .act(hidden: true, announce: true), "back under a minute: the rule hides it again")
    rule.done(hidden: true, markers: false)
    // Shown with the button again, then Box chosen: the rule applies again and hides it.
    Preferences.setDecayChoice(
      DecayRule.Choice(hidden: false, basis: Preferences.decayBasis(in: defaults)), in: defaults)
    rule.done(hidden: false, markers: false)
    defaults.set(PeakDisplay.box.rawValue, forKey: Preferences.Key.peakDisplay)
    XCTAssertEqual(look(), .act(hidden: true, announce: true), "another Peaks choice: the rule applies again")
  }

  /// Reset and the check at launch go by the person's choice: shown with the button under a 30 s hold, Trace 2 in Max
  /// Decay isn't something to set up, and hidden it would be.
  func testResetAndTheLaunchCheckDontUndoIt() throws {
    let (defaults, done) = try defaults()
    defer { done() }
    defaults.set(30, forKey: Preferences.Key.peakWindow)
    let shown = AnalyzerSetup.State(
      traces: AnalyzerTraces.State([
        Trace(on: true, mode: .live), Trace(on: true, mode: .maxDecay), Trace(on: false, mode: .live),
        Trace(on: false, mode: .live),
      ]))
    func traceTwoDiffers() -> Bool {
      AnalyzerSetup.differences(
        shown, items: [.trace2], hidingDecay: Preferences.decayHidden(in: defaults)
      ).contains { $0.item == .trace2 }
    }
    XCTAssertTrue(traceTwoDiffers(), "the rule alone: Trace 2 should be hidden")
    Preferences.setDecayChoice(
      DecayRule.Choice(hidden: false, basis: Preferences.decayBasis(in: defaults)), in: defaults)
    XCTAssertFalse(traceTwoDiffers(), "shown with the button: as wanted")
    XCTAssertEqual(
      AnalyzerTraces.setUp(
        from: shown.traces, only: [2], hidingDecay: Preferences.decayHidden(in: defaults)),
      ["trace 2 freeze off"], "Reset sends nothing that hides it")
  }

  // MARK: The Peaks menu

  /// Clear Peaks comes after Side List and Pause Peaks, ahead of only the sounds' items: the toolbar button's action,
  /// name and shortcut.
  func testThePeaksMenuEndsWithClearPeaks() throws {
    let all = AppDelegate.peaksMenu()
    XCTAssertEqual(all.items.suffix(3).map { $0.isSeparatorItem ? "-" : $0.title }, ["-", "Peak Sounds", "Edit Sounds…"])
    let menu = NSMenu()
    for item in all.items.dropLast(3) {
      all.removeItem(item)
      menu.addItem(item)
    }
    let last = try XCTUnwrap(menu.items.last)
    XCTAssertEqual(last.title, "Clear Peaks")
    XCTAssertEqual(last.action, #selector(AppDelegate.clearPeakHold(_:)))
    XCTAssertEqual(last.keyEquivalent, Shortcut.clearPeaks.key)
    XCTAssertEqual(last.keyEquivalentModifierMask, Shortcut.clearPeaks.modifiers)
    XCTAssertEqual(menu.items[menu.items.count - 2].title, "Pause Peaks")
    XCTAssertEqual(menu.items[menu.items.count - 3].title, "Side List")
    XCTAssertTrue(menu.items[menu.items.count - 4].isSeparatorItem)
    XCTAssertEqual(menu.items.filter { $0.action == #selector(AppDelegate.clearPeakHold(_:)) }.count, 1)
  }
}
