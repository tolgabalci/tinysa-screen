import AppKit

/// The app's main window: one that macOS leaves where it's dragged.
///
/// AppKit keeps a frame for a window on each screen, and puts the window back in it when the window comes to that
/// screen (`NSWindow(NSScreenLayout)`: a display unplugged and plugged in again, Move to another display). On macOS 27
/// it did the same in the middle of a drag by the title bar: about 30 points after the pointer crossed to the other
/// screen the window jumped to where it last was there, at the size it had there, away from the pointer. Measured on
/// 2026-12-11 with a Dell at 1x left of a MacBook's screen at 2x: during such a drag the window gets a move event
/// from the window server about every 110 ms, each handled by `-[NSWindow _setFrameAfterMove:]`, and the first one on
/// the other screen calls `-[NSWindow(NSScreenLayout) _setFrame:fromAdjustmentToScreen:anchorIfNeeded:animate:]`.
/// A drag from the picture's empty space gets no such events and never jumped, and nothing of the app's own ran in
/// between (the same with its toolbar, its settings handler and its saved frame each turned off).
///
/// AppKit asks the window whether it takes part (`_isScreenLayoutAware`, which its menu and status bar windows
/// answer no to). This window answers no while it's being dragged, and yes otherwise, so a display that comes back
/// still finds it. With the answer no, the same drags crossed with the window under the pointer all the way, in both
/// looks, and AppKit's own frame for the window stayed right. Leaving out AppKit's change of the frame instead (an
/// override of `setFrame(_:display:animate:)`) stopped the jump too, but left `frame` and `screen` where the window
/// was before it crossed.
///
/// The method is AppKit's own and not public. Should a later macOS drop it or stop asking, nothing here breaks: the
/// window is dragged as macOS has it.
final class MainWindow: NSWindow {
  /// The mouse buttons down now (the left one is bit 0) and the time: tests give their own.
  static var buttonsDown: () -> Int = { NSEvent.pressedMouseButtons }
  static var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

  /// How long after the button comes up the window still counts as dragged: the window server's last word of a move
  /// comes after the release.
  static let settles: TimeInterval = 0.5

  private var lastDragged: TimeInterval?

  /// Whether the window is being dragged: the left button is down, or was within `settles`, and it isn't an edge
  /// being dragged to resize it (a resize is kept for its screen as ever).
  var isBeingDragged: Bool {
    guard !inLiveResize else { return false }
    let now = Self.uptime()
    if Self.buttonsDown() & 1 != 0 {
      lastDragged = now
      return true
    }
    guard let lastDragged else { return false }
    return now - lastDragged < Self.settles
  }

  /// AppKit's question, by its own name: whether the window has a frame kept for each screen and is put back in it.
  @objc(_isScreenLayoutAware) func takesPartInScreenLayouts() -> Bool {
    !isBeingDragged
  }
}
