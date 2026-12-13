import AppKit
import XCTest

@testable import TinySAScreen

/// The toolbar's groups in macOS 26's look: the system's segmented control, its segments following the buttons that
/// stay out of the window as their models. No window is made.
@MainActor
final class GlassSegmentsTests: XCTestCase {
  private final class Target: NSObject {
    var senders: [NSButton] = []
    @objc func act(_ sender: NSButton) { senders.append(sender) }
  }

  private func button(_ title: String, _ target: Target, toggle: Bool = false) -> ToolbarButton {
    let button = ToolbarButton()
    button.title = title
    button.image = NSImage(systemSymbolName: "circle", accessibilityDescription: nil)
    button.imagePosition = .imageLeading
    button.target = target
    button.action = #selector(Target.act(_:))
    if toggle { button.setButtonType(.pushOnPushOff) }
    button.setAccessibilityLabel(title)
    return button
  }

  /// A click on a segment as the control tells it: the segment's selection flipped, then its action sent.
  private func click(_ segments: GlassSegments, _ index: Int) {
    segments.setSelected(!segments.isSelected(forSegment: index), forSegment: index)
    _ = segments.sendAction(segments.action, to: segments.target)
  }

  /// A segment to a button, with its words, its tooltip and whether it can be used, as they change.
  func testTheSegmentsFollowTheirButtons() {
    _ = NSApplication.shared
    let target = Target()
    let (reset, clear) = (button("Reset", target), button("Clear Peaks", target))
    let segments = GlassSegments([reset, clear])
    XCTAssertEqual(segments.segmentCount, 2)
    XCTAssertEqual(segments.label(forSegment: 0), "Reset")
    XCTAssertEqual(segments.label(forSegment: 1), "Clear Peaks")

    clear.title = "Clear"
    clear.toolTip = "Clears the peaks"
    clear.isEnabled = false
    XCTAssertEqual(segments.label(forSegment: 1), "Clear")
    XCTAssertEqual(segments.toolTip(forSegment: 1), "Clears the peaks")
    XCTAssertFalse(segments.isEnabled(forSegment: 1))
    XCTAssertTrue(segments.isEnabled(forSegment: 0))
    XCTAssertEqual(segments.image(forSegment: 1)?.accessibilityDescription, "Clear Peaks", "VoiceOver's name")
  }

  /// A hidden button has no segment (Clear Peaks while the hold is off), and comes back in its place.
  func testAHiddenButtonHasNoSegment() {
    _ = NSApplication.shared
    let target = Target()
    let (peaks, clear) = (button("Peaks", target), button("Clear Peaks", target))
    clear.isHidden = true
    let segments = GlassSegments([peaks, clear])
    XCTAssertEqual(segments.segmentCount, 1)
    let one = segments.fittingSize.width
    clear.isHidden = false
    XCTAssertEqual(segments.segmentCount, 2)
    XCTAssertEqual(segments.label(forSegment: 1), "Clear Peaks")
    XCTAssertGreaterThan(segments.fittingSize.width, one + 40, "wider by Clear Peaks' segment")
    clear.isHidden = true
    XCTAssertEqual(segments.segmentCount, 1)
    XCTAssertEqual(segments.fittingSize.width, one, accuracy: 0.5)
  }

  /// Each button shows its words or its picture alone as it's told, whatever the rest of its group shows: the words go
  /// one button at a time as the room runs out, and the group is narrower by that button's words each time.
  func testEachSegmentGivesUpItsWordsOnItsOwn() {
    _ = NSApplication.shared
    let target = Target()
    let (peaks, clear) = (button("Peaks", target), button("Clear", target))
    let segments = GlassSegments([peaks, clear])
    let worded = segments.fittingSize.width
    clear.imagePosition = .imageOnly
    XCTAssertEqual(segments.label(forSegment: 1), "")
    XCTAssertEqual(segments.label(forSegment: 0), "Peaks", "Peaks keeps its word after Clear gives up its own")
    let one = segments.fittingSize.width
    XCTAssertLessThan(one, worded - 20)
    peaks.imagePosition = .imageOnly
    XCTAssertEqual(segments.label(forSegment: 0), "")
    XCTAssertLessThan(segments.fittingSize.width, one - 20)
    peaks.imagePosition = .imageLeading
    clear.imagePosition = .imageLeading
    XCTAssertEqual(segments.label(forSegment: 1), "Clear")
    XCTAssertEqual(segments.fittingSize.width, worded, accuracy: 0.5)
  }

  /// A click on a toggle's segment turns the button on, sends its action from the button, and leaves the segment
  /// selected; another click turns it off. A button turned on from elsewhere selects its segment.
  func testAClickTurnsAToggleOnAndOff() {
    _ = NSApplication.shared
    let target = Target()
    let (pointer, pen) = (button("Pointer", target, toggle: true), button("Pen", target, toggle: true))
    let segments = GlassSegments([pointer, pen])
    click(segments, 1)
    XCTAssertEqual(pen.state, .on)
    XCTAssertEqual(pointer.state, .off)
    XCTAssertTrue(target.senders.last === pen, "the action comes from the button")
    XCTAssertTrue(segments.isSelected(forSegment: 1))
    XCTAssertFalse(segments.isSelected(forSegment: 0))

    click(segments, 1)
    XCTAssertEqual(pen.state, .off)
    XCTAssertFalse(segments.isSelected(forSegment: 1))
    XCTAssertEqual(target.senders.count, 2)

    pointer.state = .on  // as the app turns it on (its shortcut, Esc turning it off)
    XCTAssertTrue(segments.isSelected(forSegment: 0))
    pointer.state = .off
    XCTAssertFalse(segments.isSelected(forSegment: 0))
  }

  /// A click on a button that acts sends its action and leaves nothing selected: the press shows, no state stays.
  /// A click on a button that acts leaves it off, in either look; a toggle turns on and off (1.8.0: AppKit turned
  /// Record on with a click, and a recording stopped from the File menu left it drawn on).
  func testAClickLeavesAnActionOff() {
    _ = NSApplication.shared
    let target = Target()
    let (record, waterfall) = (button("Record", target), button("Waterfall", target, toggle: true))
    record.performClick(nil)
    XCTAssertEqual(record.state, .off)
    XCTAssertEqual(target.senders.count, 1, "and it acted")
    waterfall.performClick(nil)
    XCTAssertEqual(waterfall.state, .on)
    waterfall.performClick(nil)
    XCTAssertEqual(waterfall.state, .off)
  }

  func testAClickOnAnActionLeavesNothingSelected() {
    _ = NSApplication.shared
    let target = Target()
    let (replay, record) = (button("Replay", target), button("Record", target))
    let segments = GlassSegments([replay, record])
    click(segments, 1)
    XCTAssertTrue(target.senders.last === record)
    XCTAssertEqual(record.state, .off)
    XCTAssertFalse(segments.isSelected(forSegment: 1))
    // Recording: the app turns Record on, in Stop's red, the one colour set here; off again, the system's accent.
    record.contentTintColor = .systemRed
    record.state = .on
    XCTAssertTrue(segments.isSelected(forSegment: 1))
    XCTAssertEqual(segments.selectedSegmentBezelColor, .systemRed)
    click(segments, 1)  // Stop: the app's to turn off, as the recording ends
    XCTAssertTrue(target.senders.last === record)
    XCTAssertTrue(segments.isSelected(forSegment: 1), "still on until the app says the recording ended")
    record.state = .off
    record.contentTintColor = nil
    XCTAssertFalse(segments.isSelected(forSegment: 1))
    XCTAssertNil(segments.selectedSegmentBezelColor)
  }

  /// A button that's on is on in the system's accent: no colour is set for the selected segment, alone on its platter
  /// or in a group, so the system draws it in the theme colour and follows it as it changes. No grey of the app's own.
  func testOnIsTheSystemsAccentEverywhere() {
    _ = NSApplication.shared
    let target = Target()
    let sideList = button("Side List", target, toggle: true)
    let alone = GlassSegments([sideList])
    XCTAssertNil(alone.selectedSegmentBezelColor)
    sideList.state = .on
    XCTAssertTrue(alone.isSelected(forSegment: 0))
    XCTAssertNil(alone.selectedSegmentBezelColor)

    let (pointer, pen) = (button("Pointer", target, toggle: true), button("Pen", target, toggle: true))
    let grouped = GlassSegments([pointer, pen])
    XCTAssertNil(grouped.selectedSegmentBezelColor)
    pointer.state = .on
    pen.state = .on
    XCTAssertTrue(grouped.isSelected(forSegment: 0) && grouped.isSelected(forSegment: 1))
    XCTAssertNil(grouped.selectedSegmentBezelColor)
    XCTAssertNil(GlassSegments([button("Reset", target)]).selectedSegmentBezelColor)
  }

  /// A button with a menu: its segment has the menu and its chevron, and a click that didn't show the menu sends the
  /// button's action, which shows it. A button that can't be used sends nothing.
  func testAMenuButtonsSegment() {
    _ = NSApplication.shared
    let target = Target()
    let band = button("Band", target)
    let menu = NSMenu(title: "Band")
    band.menuOnPress = menu
    let segments = GlassSegments([band])
    XCTAssertTrue(segments.menu(forSegment: 0) === menu)
    XCTAssertTrue(segments.showsMenuIndicator(forSegment: 0))
    click(segments, 0)
    XCTAssertTrue(target.senders.last === band)
    XCTAssertFalse(segments.isSelected(forSegment: 0))
    band.isEnabled = false
    click(segments, 0)
    XCTAssertEqual(target.senders.count, 1)
  }
}
