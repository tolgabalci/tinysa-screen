import AppKit
import XCTest

@testable import TinySAScreen

/// A click that brings tinySA Screen forward (another app in front, or another of its windows) does only that: AppKit
/// gives the picture no such click, in any tool, and a right-click, which it gives all the same, taps nothing until the
/// window is in front. No window is shown: the view is made alone, and the tests' app is never the active one.
@MainActor
final class FirstClickTests: XCTestCase {
  private func click(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
    try XCTUnwrap(
      NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
        clickCount: 1, pressure: 1))
  }

  /// The view takes the click that brings the window forward, whatever the tool and whether clicks tap, so a drag from it
  /// can act; it keeps the rest of that click back itself (`PressRoutingTests`).
  func testTheClickThatBringsTheWindowForwardIsTheViews() throws {
    _ = NSApplication.shared
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    let down = try click(.leftMouseDown, at: NSPoint(x: 480, y: 320))
    for controllable in [true, false] {
      for tool in [ScreenView.Tool.none, .pointer, .pen] {
        view.controllable = controllable
        view.tool = tool
        XCTAssertTrue(view.acceptsFirstMouse(for: down), "clicks \(controllable ? "on" : "off"), \(tool)")
      }
    }
  }

  /// A note's button over the picture ("Make Trace 1 Live") doesn't take it either, as AppKit's buttons would.
  func testANotesButtonDoesntTakeIt() throws {
    _ = NSApplication.shared
    XCTAssertTrue(NSButton(title: "Fix", target: nil, action: nil).acceptsFirstMouse(for: nil), "AppKit's would")
    XCTAssertFalse(NoteButton(title: "Fix", target: nil, action: nil).acceptsFirstMouse(for: nil))
  }

  /// The app in front and the window the key one: a right-click is for the picture. A right-click doesn't bring them
  /// forward, so anything else is one on a window behind.
  func testAClickIsForThePictureOnlyWithTheWindowInFront() {
    XCTAssertTrue(ScreenView.clickIsForThePicture(appActive: true, windowKey: true))
    XCTAssertFalse(ScreenView.clickIsForThePicture(appActive: false, windowKey: true), "another app in front")
    XCTAssertFalse(ScreenView.clickIsForThePicture(appActive: true, windowKey: false), "Settings, say, in front")
    XCTAssertFalse(ScreenView.clickIsForThePicture(appActive: false, windowKey: false))
  }

  /// With the app not in front (as in the tests, unless one says otherwise), a right-click on the picture sends no long
  /// press, while a click the window takes (the second, once it's in front) taps as it did, and a right-click then too.
  func testARightClickBehindTapsNothing() throws {
    _ = NSApplication.shared
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    view.controllable = true
    var taps: [(Int, Int, Bool)] = []
    view.onTap = { x, y, released in taps.append((x, y, released)) }
    view.rightMouseDown(with: try click(.rightMouseDown, at: NSPoint(x: 480, y: 320)))
    view.rightMouseUp(with: try click(.rightMouseUp, at: NSPoint(x: 480, y: 320)))
    XCTAssertTrue(taps.isEmpty, "\(taps)")
    view.mouseDown(with: try click(.leftMouseDown, at: NSPoint(x: 480, y: 320)))
    view.mouseUp(with: try click(.leftMouseUp, at: NSPoint(x: 480, y: 320)))
    XCTAssertEqual(taps.map(\.2), [false, true], "a click the window takes: touched and let go")
    view.inFront = true
    view.rightMouseDown(with: try click(.rightMouseDown, at: NSPoint(x: 480, y: 320)))
    XCTAssertEqual(taps.map(\.2), [false, true, false], "the window in front: the right-click's long press")
  }
}
