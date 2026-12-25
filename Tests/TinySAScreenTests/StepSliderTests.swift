import AppKit
import SwiftUI
import XCTest

@testable import TinySAScreen

/// The sliders of whole steps (`StepSlider`), with no window: an arrow key and VoiceOver's increment and decrement
/// each move one step, whatever the range, and a value between steps comes to the nearest. 1.8.1: SwiftUI's stepped
/// slider never filled in the app's own look, and a continuous one rounded in its binding moved 0.45 an arrow key
/// over 1 to 10, which rounded back to where it was.
@MainActor
final class StepSliderTests: XCTestCase {
  private func key(_ special: Int, _ code: UInt16) -> NSEvent {
    let text = String(UnicodeScalar(UInt32(special)).map(Character.init) ?? " ")
    return NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
      characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
  }

  /// A slider over `range` at `start` whose binding notes each value it's given.
  private func slider(_ start: Int, in range: ClosedRange<Int>) -> (StepSlider.Control, () -> [Int]) {
    final class Box { var value: Int; var seen: [Int] = []; init(_ v: Int) { value = v } }
    let box = Box(start)
    let binding = Binding<Int>(get: { box.value }, set: { box.value = $0; box.seen.append($0) })
    let coordinator = StepSlider(value: binding, range: range, label: "Volume").makeCoordinator()
    let slider = StepSlider.Control(
      value: Double(start), minValue: Double(range.lowerBound), maxValue: Double(range.upperBound),
      target: coordinator, action: #selector(StepSlider.Coordinator.moved(_:)))
    slider.coordinator = coordinator
    objc_setAssociatedObject(slider, "coordinator", coordinator, .OBJC_ASSOCIATION_RETAIN)  // the target is weak
    return (slider, { box.seen })
  }

  func testArrowKeysMoveOneStep() {
    for range in [1...10, 1...11, 1...20, 0...5] {
      let start = range.lowerBound + 2
      let (slider, seen) = slider(start, in: range)
      slider.keyDown(with: key(NSRightArrowFunctionKey, 124))
      slider.keyDown(with: key(NSUpArrowFunctionKey, 126))
      slider.keyDown(with: key(NSLeftArrowFunctionKey, 123))
      slider.keyDown(with: key(NSDownArrowFunctionKey, 125))
      slider.keyDown(with: key(NSDownArrowFunctionKey, 125))
      XCTAssertEqual(seen(), [start + 1, start + 2, start + 1, start, start - 1], "\(range)")
      XCTAssertEqual(slider.doubleValue, Double(start - 1), "\(range): the knob on its step")
      slider.keyDown(with: key(NSEndFunctionKey, 119))
      XCTAssertEqual(seen().last, range.upperBound, "\(range): End")
      slider.keyDown(with: key(NSRightArrowFunctionKey, 124))
      XCTAssertEqual(seen().last, range.upperBound, "\(range): no further than its end")
      slider.keyDown(with: key(NSHomeFunctionKey, 115))
      XCTAssertEqual(seen().last, range.lowerBound, "\(range): Home")
    }
  }

  /// VoiceOver works with a slider's cell, so the cell moves a step at a time. Up to 1.9.0 the slider did and the cell
  /// didn't: VoiceOver's increment left the volume where it was in the app's own look (2026-12-25).
  func testVoiceOverMovesOneStep() throws {
    let (slider, seen) = slider(5, in: 1...10)
    XCTAssertFalse(slider.isAccessibilityElement(), "VoiceOver passes over the slider")
    let cell = try XCTUnwrap(slider.cell as? StepSlider.Cell)
    XCTAssertTrue(cell.isAccessibilityElement(), "to its cell")
    XCTAssertTrue(cell.accessibilityPerformIncrement())
    XCTAssertTrue(cell.accessibilityPerformIncrement())
    XCTAssertTrue(cell.accessibilityPerformDecrement())
    XCTAssertEqual(seen(), [6, 7, 6])
    slider.isEnabled = false
    XCTAssertFalse(cell.accessibilityPerformIncrement(), "disabled")
    XCTAssertEqual(seen(), [6, 7, 6])
  }

  /// VoiceOver says the slider's name and its value in words, from the cell too. Up to 1.9.0 it said neither
  /// (2026-12-25).
  func testVoiceOverSaysItsNameAndValue() throws {
    let host = NSHostingView(
      rootView: StepSlider(value: .constant(6), range: 1...20, label: "Speed", spoken: { "\($0) times" }))
    host.frame = NSRect(x: 0, y: 0, width: 200, height: 30)
    host.layoutSubtreeIfNeeded()
    func slider(in view: NSView) -> StepSlider.Control? {
      view as? StepSlider.Control ?? view.subviews.lazy.compactMap { slider(in: $0) }.first
    }
    let cell = try XCTUnwrap(slider(in: host)?.cell)
    XCTAssertEqual(cell.accessibilityLabel(), "Speed")
    XCTAssertEqual(cell.accessibilityValueDescription(), "6 times")
  }

  /// Dragged between steps, as the mouse puts it, it comes to the nearest step, the knob with it, and the binding
  /// hears of a new step only.
  func testBetweenStepsComesToTheNearest() {
    let (slider, seen) = slider(3, in: 1...10)
    for place in [3.3, 3.6, 4.2, 4.49, 2.51] {
      slider.doubleValue = place
      _ = slider.sendAction(slider.action, to: slider.target)
      XCTAssertEqual(slider.doubleValue, place.rounded(), "\(place)")
    }
    XCTAssertEqual(seen(), [4, 3])
  }

  /// The trackpad's pressure never moves the knob. Past the window's edge a pressure event's place is wrong, and AppKit
  /// moved the knob there: to the slider's start and back, over and over (1.8.2).
  func testPressureNeverMovesTheKnob() throws {
    let (slider, _) = slider(3, in: 1...10)
    slider.frame = NSRect(x: 0, y: 0, width: 184, height: 28)
    let cell = try XCTUnwrap(slider.cell as? StepSlider.Cell)
    let knob = cell.knobRect(flipped: slider.isFlipped)
    let start = NSPoint(x: knob.midX, y: knob.midY)
    let past = NSPoint(x: 600, y: knob.midY)
    func event(_ type: NSEvent.EventType) throws -> NSEvent {
      let event = try XCTUnwrap(NSEvent.mouseEvent(
        with: .leftMouseDragged, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        eventNumber: 1, clickCount: 1, pressure: 1))
      event.setValue(type.rawValue, forKey: "type")  // AppKit makes no pressure event for a program
      XCTAssertEqual(event.type, type)
      return event
    }
    let drag = try event(.leftMouseDragged), pressure = try event(.pressure)
    cell.event = { drag }
    XCTAssertTrue(cell.startTracking(at: start, in: slider))
    XCTAssertTrue(cell.continueTracking(last: start, current: past, in: slider))
    XCTAssertEqual(slider.doubleValue, 10, "dragged past its end")
    cell.event = { pressure }
    XCTAssertTrue(cell.continueTracking(last: past, current: NSPoint(x: -3000, y: 700), in: slider), "still dragged")
    XCTAssertEqual(slider.doubleValue, 10, "a pressure event's place isn't the pointer's")
    cell.event = { drag }
    XCTAssertTrue(cell.continueTracking(last: past, current: NSPoint(x: -3000, y: knob.midY), in: slider))
    XCTAssertEqual(slider.doubleValue, 1, "dragged to its start")
  }

  /// A press between steps goes to the place of the nearest, so the knob comes to rest on its value.
  func testAPressGoesToTheNearestStep() {
    for (x, place) in [(12.0, 12.0), (20, 12), (22, 32), (57, 52), (-40, 12), (400, 192), (185, 192)] {
      XCTAssertEqual(
        StepSlider.Cell.step(nearest: x, ends: 12...192, steps: 9), place, accuracy: 0.001, "pressed at \(x)")
    }
    XCTAssertEqual(StepSlider.Cell.step(nearest: 40, ends: 12...192, steps: 0), 40, "nowhere to go")
  }

  /// Tick marks only where the system draws its dots under a slider of steps, and then only their values.
  func testTicksOnlyWhereAsked() {
    let (slider, _) = slider(3, in: 1...10)
    XCTAssertEqual(slider.numberOfTickMarks, 0, "no ticks: the app's own look fills only a slider without them")
    slider.ticks = 10
    XCTAssertTrue(slider.allowsTickMarkValuesOnly)
    slider.ticks = 0
    XCTAssertFalse(slider.allowsTickMarkValuesOnly)
  }
}
