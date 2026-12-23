import AppKit
import os

/// The window's content in either look: the analyzer's picture, and the side list at its right while it shows.
@MainActor
protocol PictureAndList: AnyObject {
  /// Whether the list shows at the picture's right.
  var listShown: Bool { get set }
  /// How wide the list is while it shows: wider with larger text.
  var listWidth: CGFloat { get set }
}

extension ScreenAndList: PictureAndList {}

/// The window's content in macOS 26's look, Liquid Glass: the analyzer's picture, and the side list at its right, on
/// one sheet of the system's glass that takes the whole window, the title bar too.
///
/// The glass is the system's inspector's (`NSSplitViewItem(inspectorWithViewController:)`), as wide as the window
/// (`windowContent`): a glass view made by the app isn't set up as the system sets up an inspector's. The picture and
/// the list lie on it with nothing of their own under them, so there's no seam between them. The picture's black is
/// drawn clear (`ScreenView.blackIsClear`), so the frost shows there and in the bands beside the picture, and its
/// traces, grid, words and waterfall stay opaque. The picture and the list's rows start below the title bar (the safe
/// area).
///
/// The list is one width (`listWidth`), and shows or hides at once. Shown, hidden or changing width, it takes its room
/// from the picture and gives it back: the window's frame stays as it is.
///
/// For pictures of a window that's never shown (`forPictures`) there's no glass, which draws as a flat fill off the
/// screen and takes what's behind it for bright, so the list's text on it would draw near black. The picture and the
/// list are in plain panes of the same place and size there, and the picture keeps its black.
final class ScreenAndInspector: NSSplitViewController, PictureAndList {
  let screen: NSView
  let list: NSView
  private let picture: NSSplitViewItem
  private let inspector: NSSplitViewItem

  var listWidth: CGFloat {
    didSet { fix(listWidth) }
  }

  var listShown: Bool {
    get { !inspector.isCollapsed }
    set {
      guard newValue == inspector.isCollapsed else { return }
      inspector.isCollapsed = !newValue
    }
  }

  /// On the system's glass: on macOS 26 or later, and not for pictures.
  let frosted: Bool

  /// What the window takes as its content: the system's inspector as wide as the window with this controller on its
  /// glass, or for pictures this controller itself.
  private(set) lazy var windowContent: NSViewController = {
    #if compiler(>=6.2)
      if frosted, #available(macOS 26, *) { return WholeWindowInspector(self) }
    #endif
    return self
  }()

  init(screen: NSView, list: NSView, listWidth: CGFloat, forPictures: Bool = false) {
    self.screen = screen
    self.list = list
    self.listWidth = listWidth
    var frost = false
    #if compiler(>=6.2)
      if #available(macOS 26, *) { frost = !forPictures }
    #endif
    frosted = frost
    picture = NSSplitViewItem(viewController: BelowTheTitleBar(screen, inSafeArea: true))
    // A plain pane, not an inspector of its own: the whole of this is on the one inspector's glass.
    inspector = NSSplitViewItem(viewController: BelowTheTitleBar(list, inSafeArea: false))
    super.init(nibName: nil, bundle: nil)
    // Side by side, with no line between them.
    let panes = PanesWithNoLine()
    panes.isVertical = true
    panes.dividerStyle = .thin
    splitView = panes
    inspector.canCollapse = true
    // Hidden until asked for. Shown, it takes its room from the picture, never by resizing the window, and a window
    // dragged narrow doesn't hide it.
    inspector.isCollapsed = true
    inspector.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
    inspector.canCollapseFromWindowResize = false
    fix(listWidth)
    addSplitViewItem(picture)
    addSplitViewItem(inspector)
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  /// The list at one width, its narrowest and widest set in the order that never has the narrowest above the widest.
  private func fix(_ width: CGFloat) {
    if width > inspector.maximumThickness {
      inspector.maximumThickness = width
      inspector.minimumThickness = width
    } else {
      inspector.minimumThickness = width
      inspector.maximumThickness = width
    }
  }

  /// No part of the window is the divider's to drag, and none shows the pointer that drags one. A split view takes the
  /// clicks within a point of its divider, and the three points at its edge while the list is hidden (to drag it back
  /// out): those are the picture's, where the tinySA's menu buttons are (`PanesOnly` for the divider's own line).
  override func splitView(
    _ splitView: NSSplitView, effectiveRect proposedEffectiveRect: NSRect, forDrawnRect drawnRect: NSRect,
    ofDividerAt dividerIndex: Int
  ) -> NSRect {
    .zero
  }
}

#if compiler(>=6.2)
  /// The system's inspector as wide as the window, for its frost under the whole of it (`ScreenAndInspector`): the one pane beside it is empty and collapsed, so the inspector's glass takes the window from edge to
  /// edge and up under the title bar. The glass is the system's own, set up as it sets up an inspector's, which a
  /// glass view made here isn't.
  @available(macOS 26, *)
  private final class WholeWindowInspector: NSSplitViewController {
    init(_ content: NSViewController) {
      super.init(nibName: nil, bundle: nil)
      let panes = PanesOnly()
      panes.isVertical = true
      panes.dividerStyle = .thin
      splitView = panes
      let nothing = NSViewController()
      nothing.view = NSView()
      let beside = NSSplitViewItem(viewController: nothing)
      beside.canCollapse = true
      beside.isCollapsed = true
      let whole = NSSplitViewItem(inspectorWithViewController: content)
      whole.maximumThickness = NSSplitViewItem.unspecifiedDimension
      whole.canCollapse = false
      addSplitViewItem(beside)
      addSplitViewItem(whole)
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// No band of the window's left edge is the divider's, to drag the empty pane out.
    override func splitView(
      _ splitView: NSSplitView, effectiveRect proposedEffectiveRect: NSRect, forDrawnRect drawnRect: NSRect,
      ofDividerAt dividerIndex: Int
    ) -> NSRect { .zero }
  }
#endif

/// A split view whose clicks all go to its panes. The divider is a view of its own half a point wide, over the
/// picture's last column of pixels beside the list: a click there is the picture's.
private class PanesOnly: NSSplitView {
  override func hitTest(_ point: NSPoint) -> NSView? {
    let hit = super.hitTest(point)
    if let hit, hit !== self, arrangedSubviews.contains(where: { hit.isDescendant(of: $0) }) { return hit }
    let here = superview.map { convert(point, from: $0) } ?? point
    for pane in arrangedSubviews where !pane.isHidden && pane.frame.contains(here) {
      if let inPane = pane.hitTest(here) { return inPane }
    }
    return hit
  }
}

/// The same with no line drawn between the panes and no room for one: the picture and the list are on one sheet of
/// glass, which a divider would cut. (Its own class: a split view that says how thick its divider is lays its panes
/// out another way, a point narrower.)
private final class PanesWithNoLine: PanesOnly {
  override var dividerThickness: CGFloat { 0 }
  override var dividerColor: NSColor { .clear }
  override func drawDivider(in rect: NSRect) {}
}

/// A view below the window's title bar, in a window whose content runs under it: `content` fills the view from the
/// title bar's bottom edge (the safe area) down, with nothing under it. With `inSafeArea` it keeps to the safe area at
/// its sides and bottom too, as the picture does. The list reaches the pane's own edges there.
private final class BelowTheTitleBar: NSViewController {
  private let content: NSView
  private let inSafeArea: Bool

  init(_ content: NSView, inSafeArea: Bool) {
    self.content = content
    self.inSafeArea = inSafeArea
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  override func loadView() {
    let root = UnderTheBar()
    view = root
    content.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(content)
    let safe = root.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      content.leadingAnchor.constraint(equalTo: inSafeArea ? safe.leadingAnchor : root.leadingAnchor),
      content.trailingAnchor.constraint(equalTo: inSafeArea ? safe.trailingAnchor : root.trailingAnchor),
      content.topAnchor.constraint(equalTo: safe.topAnchor),
      content.bottomAnchor.constraint(equalTo: inSafeArea ? safe.bottomAnchor : root.bottomAnchor),
    ])
  }
}

/// A pane's own view, in a window whose content runs under its title bar. In macOS 26's look the toolbar's own room,
/// between and around its groups of buttons, lets a press through to what's under it, which is this view. The
/// system moves the window by a drag there, as by the title bar, since the view lets it (`mouseDownCanMoveWindow`).
/// A double-click there never reached the title bar, so the view does what the title bar does with one
/// (`TitleBarDoubleClick`).
final class UnderTheBar: NSView {
  /// What a double-click under the title bar does: the title bar's own, but for tests.
  var doubleClicked: (NSWindow) -> Void = TitleBarDoubleClick.perform

  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2, let window, isUnderTheBar(convert(event.locationInWindow, from: nil)) {
      return doubleClicked(window)
    }
    super.mouseDown(with: event)
  }

  /// Whether a point of the view is under the window's title bar: above the safe area, which starts at the bar's
  /// bottom edge.
  func isUnderTheBar(_ point: NSPoint) -> Bool {
    bounds.contains(point) && (isFlipped ? point.y < safeAreaRect.minY : point.y > safeAreaRect.maxY)
  }
}

/// What a double-click on a window's title bar does, as System Settings › Desktop & Dock says: zoom the window,
/// minimize it, or nothing.
enum TitleBarDoubleClick: Equatable {
  case zoom, minimize, nothing

  /// The Mac's setting, as its own defaults have it: "Minimize" and "None" by name, and anything else zooms (Zoom, or
  /// Fill on the Macs that have it, or no setting at all). Before the setting had names, a switch said minimize.
  static func setting(_ defaults: UserDefaults = .standard) -> TitleBarDoubleClick {
    switch defaults.string(forKey: "AppleActionOnDoubleClick") {
    case "Minimize": return .minimize
    case "None": return .nothing
    case .some: return .zoom
    case nil: return defaults.bool(forKey: "AppleMiniaturizeOnDoubleClick") ? .minimize : .zoom
    }
  }

  #if !STORE_EDITION
    /// The window's title bar told to handle a double-click though it's clear: whether AppKit has the switch.
    ///
    /// A clear title bar (`titlebarAppearsTransparent`) handles a double-click only on what it has under the pointer
    /// itself, its title or an item's view. On its empty room (the toolbar's flexible space, the strip beside the
    /// window's buttons) it leaves the double-click to the content under it. Recorded on macOS 27 in the app's own
    /// look: at the free room the title bar's click recognizer isn't even asked, at the title it is and zooms. The
    /// own look's content under the bar is a frosted sheet with nothing to say about double-clicks, so there the
    /// title bar is told to handle them itself, with AppKit's own switch for it (not public; where a macOS hasn't
    /// got it, the double-click on the free room does nothing, as before). In macOS 26's look the press comes through
    /// to the content, which does it (`UnderTheBar`).
    /// `key`: the switch's name (tests give one AppKit hasn't). Where the window has no such switch nothing is set,
    /// nothing can fail, and the log says once what that costs.
    @MainActor @discardableResult static func handledByTitleBar(of window: NSWindow, key: String = switchKey) -> Bool {
      let setter = "set" + key.prefix(1).uppercased() + key.dropFirst() + ":"
      guard window.responds(to: Selector((setter))), window.responds(to: Selector((key))) else {
        missing(key)
        return false
      }
      window.setValue(true, forKey: key)
      return true
    }

    /// AppKit's switch, a property of NSWindow that isn't public.
    static let switchKey = "titlebarHandlesDoubleClickWhenTransparent"

    /// What's said when the switch isn't there, and where (the log's "window" category; tests listen instead).
    static let missingNote =
      "this macOS has no titlebarHandlesDoubleClickWhenTransparent: in the app's own look a double-click on the "
      + "title bar's free room doesn't zoom"
    @MainActor static var missing: (String) -> Void = { _ in
      Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "window").error("\(missingNote, privacy: .public)")
    }

    /// Whether the window's clear title bar handles a double-click itself: nil where AppKit hasn't the switch.
    @MainActor static func isHandledByTitleBar(of window: NSWindow, key: String = switchKey) -> Bool? {
      guard window.responds(to: Selector((key))) else { return nil }
      return window.value(forKey: key) as? Bool
    }
  #endif

  /// Who does it on the title bar's free room, for the showcase's report.
  @MainActor static func handler(of window: MainWindow) -> String {
    #if STORE_EDITION
      window.handlesTitleBarDoubleClick ? "the window's" : "the content's"
    #else
      isHandledByTitleBar(of: window).map { $0 ? "the title bar's" : "the content's" } ?? "no switch"
    #endif
  }

  @MainActor static func perform(on window: NSWindow) {
    switch setting() {
    case .zoom: window.performZoom(nil)
    case .minimize: window.performMiniaturize(nil)
    case .nothing: break
    }
  }
}
