import AppKit

/// A window moved with the mouse by the view that holds the press: the empty space around the picture, a drag on the
/// graph, a press the window claimed (`ScreenView`), and the side list's empty space (`ListSpace`).
/// `NSWindow.performDrag(with:)` never began a move from these views. Asked at the mouse-down itself, later with the
/// press's mouse-down, or with the drag's own event, AppKit said "Window move completed without beginning" and the
/// window stayed, in both looks. So the view moves the window itself: it makes one of these as the drag begins and
/// has it follow each drag it gets, until the mouse-up. The window keeps the point pressed under the mouse.
@MainActor
struct WindowDrag {
  /// Where the window was as the drag began, and where on the screen the press went down.
  let origin: NSPoint
  let from: NSPoint

  /// Where the mouse is on the screen. Not the events' own places, which are told from the window as it was when
  /// each was made and lag a window that moves. Tests say where.
  static var mouse: () -> NSPoint = { NSEvent.mouseLocation }

  /// Begun from a press's mouse-down in `window`, which hasn't moved since. Nil for a window that fills its screen.
  init?(_ window: NSWindow?, down: NSEvent) {
    guard let window, !window.styleMask.contains(.fullScreen) else { return nil }
    origin = window.frame.origin
    from = window.convertPoint(toScreen: down.locationInWindow)
  }

  /// The window to where the mouse is now.
  func follow(_ window: NSWindow?) {
    guard let window else { return }
    let mouse = Self.mouse()
    var frame = window.frame
    frame.origin = NSPoint(x: origin.x + mouse.x - from.x, y: origin.y + mouse.y - from.y)
    let screens = NSScreen.screens.map(\.visibleFrame)
    let under = NSScreen.screens.first { $0.frame.contains(mouse) }?.visibleFrame ?? window.screen?.visibleFrame
    let kept = Self.kept(frame, under: under, screens: screens, bar: max(window.barOverContent, 28))
    if kept.origin != window.frame.origin { window.setFrameOrigin(kept.origin) }
  }

  /// `frame` kept where its title bar can be reached, as macOS keeps a window it moves: its top no higher than the
  /// top of the screen the mouse is on (`under`, less the menu bar), its bar (`bar` points tall) no lower than the
  /// screens' bottom, and `reach` points of its width within the screens' left and right ends.
  nonisolated static func kept(_ frame: NSRect, under: NSRect?, screens: [NSRect], bar: CGFloat, reach: CGFloat = 80) -> NSRect {
    var frame = frame
    guard let first = screens.first else { return frame }
    let all = screens.dropFirst().reduce(first) { $0.union($1) }
    frame.origin.x = min(max(frame.origin.x, all.minX + reach - frame.width), all.maxX - reach)
    frame.origin.y = max(frame.origin.y, all.minY + bar - frame.height)
    if let under { frame.origin.y = min(frame.origin.y, under.maxY - frame.height) }
    return frame
  }
}
