import AppKit
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// Record pressed as the window opens, before the tinySA's first picture.
final class RecordAtOpeningTests: XCTestCase {
  /// The recording starts as the picture comes: 10 presses of 13 in the first 1.7 s did nothing (up to 1.9.0).
  @MainActor func testAPressBeforeTheFirstPictureStartsWithIt() {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 320), styleMask: .titled, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    let recorder = FrameRecorder()
    let gifs = GIFController(recorder: recorder, window: window, view: ScreenView(frame: window.contentLayoutRect))
    XCTAssertTrue(gifs.canRecord)
    gifs.toggleRecording()
    gifs.toggleRecording()  // pressed again, as nothing shows yet
    XCTAssertFalse(gifs.isRecording, "no picture yet")
    recorder.add(Snapshot(width: 480, height: 320, pixels: [UInt32](repeating: 0, count: 480 * 320)), at: Date())
    RunLoop.current.run(until: Date().addingTimeInterval(0.15))
    XCTAssertTrue(gifs.isRecording)
  }
}
