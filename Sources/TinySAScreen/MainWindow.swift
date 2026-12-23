import AppKit

/// The app's main window: one move for a press in its title bar, the window server's.
///
/// For a press in a window's title bar the window server moves the window by itself: as the pointer first moves it
/// begins the move and tells AppKit (`NSWindow.willMoveNotification`). In a window whose content runs under its title
/// bar (`.fullSizeContentView`, as this one's does in both looks), AppKit also asks for a drag by hand at the press,
/// whenever the press lands on a view in the bar: `performDrag(with:)`, from its title bar's or the view's own
/// `mouseDown`. On macOS 27 that second request goes wrong. AppKit is never told a move began, so it takes every step
/// of the drag for the end of a move, and at the first step on another screen it puts the window where it keeps it
/// for that screen: the window jumped away from the pointer, to where it last was there and at the size it had there.
/// At the release AppKit logs "Window move completed without beginning".
///
/// Shown on 2026-12-11 with a plain AppKit window given this window's properties one at a time, a display at 1x left
/// of one at 2x: no jump until the content ran under the title bar and the press was on a view in it, and with
/// AppKit's own calls recorded, `performWindowDragWithEvent:` at the press in every run that jumped and in none that
/// didn't. A drag asked from the content, as the picture's empty space asks one, is fine: the window server starts
/// nothing of its own there.
///
/// So a drag asked for a press in the title bar is held here. If the window server begins the move as the pointer
/// first moves, the request is dropped. If none has begun by the pointer's second movement (a system that leaves the
/// move to the program), it's asked then.
final class MainWindow: ThemedWindow {
  /// macOS's own move: tests give their own.
  static var perform: (MainWindow, NSEvent) -> Void = { $0.systemDrag(with: $1) }

  /// The pointer's movements the window server is given to begin the move itself.
  static let waits = 2

  /// The drag asked for a press in the title bar, held; whether a move began since the press; the pointer's
  /// movements since.
  private(set) var asked: NSEvent?
  private var moveBegan = false
  private var movements = 0
  private var watching: NSObjectProtocol?

  override init(
    contentRect: NSRect, styleMask style: NSWindow.StyleMask, backing backingStoreType: NSWindow.BackingStoreType,
    defer flag: Bool
  ) {
    super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
    watching = NotificationCenter.default.addObserver(
      forName: NSWindow.willMoveNotification, object: self, queue: nil
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.moveBegan = true }
    }
  }

  deinit {
    if let watching { NotificationCenter.default.removeObserver(watching) }
  }

  /// Whether a press is in the title bar's strip, above the room the content has below the bar.
  func isInTitleBar(_ event: NSEvent) -> Bool {
    event.locationInWindow.y > contentLayoutRect.maxY
  }

  override func performDrag(with event: NSEvent) {
    guard event.type == .leftMouseDown, isInTitleBar(event) else { return Self.perform(self, event) }
    asked = event
  }

  private func systemDrag(with event: NSEvent) {
    super.performDrag(with: event)
  }

  /// The mouse followed, for a held request: a new press starts over, the pointer's movements drop the request once
  /// the window server has begun the move or ask it at the second, and the release ends it.
  func follow(_ event: NSEvent) {
    switch event.type {
    case .leftMouseDown:
      asked = nil
      moveBegan = false
      movements = 0
    case .leftMouseDragged:
      guard let down = asked else { return }
      movements += 1
      if moveBegan {
        asked = nil
      } else if movements >= Self.waits {
        asked = nil
        Self.perform(self, down)
      }
    case .leftMouseUp:
      asked = nil
    default:
      break
    }
  }

  override func sendEvent(_ event: NSEvent) {
    // A right-click or Control-click on a platter of macOS 26's look: the platter's, for Last recording's menu. What
    // the window finds there isn't the platter's control, so the press was taken for the toolbar's own menu below and
    // dropped (1.8.0: no menu, nothing logged).
    if Self.isContextClick(event), let platter = platter(at: event.locationInWindow), platter.contextClick(event) {
      return
    }
    // The toolbar's own menu (Icon and Text, Icon Only, Text Only) never opens: its choices don't suit a toolbar that
    // fits its buttons to the window itself.
    if opensToolbarsMenu(event) { return }
    if handlesTitleBarDoubleClick, isDoubleClickOnFreeRoom(event) { return doubleClicked(self) }
    follow(event)
    super.sendEvent(event)
  }

  /// Whether an event would open the toolbar's own menu: a right-click, or a click with Control, in the title bar's
  /// strip, on anything but a control. The app's buttons there are controls, and keep their own menus (Last
  /// recording's). From macOS 15 the toolbar is also told not to offer the menu (`allowsDisplayModeCustomization`);
  /// macOS 13 and 14 have no such switch, and there this is what keeps it shut.
  func opensToolbarsMenu(_ event: NSEvent) -> Bool {
    guard Self.isContextClick(event), isInTitleBar(event) else { return false }
    return !Self.isOnAControl(contentView?.superview?.hitTest(event.locationInWindow))
  }

  // MARK: A double-click on the title bar's free room

  /// Whether the window does what a title bar does with a double-click on the bar's free room, which a clear title bar
  /// leaves alone in the app's own look: in the store edition, where AppKit's own switch for it, which isn't public,
  /// can't be used (`TitleBarDoubleClick.handledByTitleBar`).
  var handlesTitleBarDoubleClick = false
  /// What it does: the title bar's own, but for tests.
  var doubleClicked: (NSWindow) -> Void = TitleBarDoubleClick.perform

  /// A double-click's second press in the title bar's strip, on none of its buttons nor on anything in the toolbar:
  /// the title there is the title bar's already, and answering it here too would zoom the window and put it back.
  func isDoubleClickOnFreeRoom(_ event: NSEvent) -> Bool {
    guard event.type == .leftMouseDown, event.clickCount == 2, !Self.isContextClick(event), isInTitleBar(event) else {
      return false
    }
    let hit = contentView?.superview?.hitTest(event.locationInWindow)
    return !Self.isOnAControl(hit) && !isOnAToolbarItem(hit)
  }

  /// Whether a view is in one of the toolbar's items that have a view.
  private func isOnAToolbarItem(_ view: NSView?) -> Bool {
    guard let view else { return false }
    return toolbar?.items.contains { $0.view.map(view.isDescendant(of:)) ?? false } ?? false
  }

  /// A right-click, or a click with Control.
  static func isContextClick(_ event: NSEvent) -> Bool {
    event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
  }

  /// The toolbar's platter (macOS 26's look) at a point of the window, if any.
  func platter(at point: NSPoint) -> GlassSegments? {
    for item in toolbar?.items ?? [] {
      guard let platter = item.view as? GlassSegments, platter.window === self else { continue }
      if platter.convert(platter.bounds, to: nil).contains(point) { return platter }
    }
    return nil
  }

  /// Whether a view is a control or inside one.
  static func isOnAControl(_ view: NSView?) -> Bool {
    var view = view
    while let here = view {
      if here is NSControl { return true }
      view = here.superview
    }
    return false
  }
}
