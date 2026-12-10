import AppKit

/// The window's content in either look: the analyzer's picture, and the side list at its right while it shows.
@MainActor
protocol PictureAndList: AnyObject {
  /// Whether the list shows at the picture's right.
  var listShown: Bool { get set }
  /// How wide the list is while it shows: wider with larger text.
  var listWidth: CGFloat { get set }
}

extension ScreenAndList: PictureAndList {}

/// The window's content in macOS 26's look: the analyzer's picture, and the side list as the system's own inspector
/// (`NSSplitViewItem(inspectorWithViewController:)`), a panel of the system's glass at the window's right.
///
/// The window's content runs under its title bar, so the panel runs the window's whole height: what's behind the window
/// shows through the panel and the title bar above it, as through the sidebars of the system's apps. The picture is
/// opaque and starts below the title bar, and so do the list's rows (the safe area).
///
/// The panel is one width, the list's (`listWidth`), and shows or hides at once. Shown, hidden or changing width, it
/// takes its room from the picture and gives it back: the window's frame stays as it is.
final class ScreenAndInspector: NSSplitViewController, PictureAndList {
  let screen: NSView
  let list: NSView
  /// The material above the picture, behind the title bar (`init`).
  private(set) var titleBarMaterial: NSVisualEffectView?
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

  /// - Parameters:
  ///   - materialAboveThePicture: The sidebar's translucent material behind the title bar above the picture too, in
  ///     place of the window's plain background there. The panel's glass is the system's either way.
  ///   - forPictures: The list in a plain panel of the same place and size, for pictures of a window that's never
  ///     shown (`Showcase`). Off the screen the system's glass draws as a flat fill and takes what's behind it for
  ///     bright, so the list's text on it draws near black whatever the appearance.
  init(
    screen: NSView, list: NSView, listWidth: CGFloat, materialAboveThePicture: Bool = false, forPictures: Bool = false
  ) {
    self.screen = screen
    self.list = list
    self.listWidth = listWidth
    var material: NSVisualEffectView?
    if materialAboveThePicture {
      let view = NSVisualEffectView()
      view.material = .sidebar
      view.blendingMode = .behindWindow
      view.state = .followsWindowActiveState
      material = view
    }
    titleBarMaterial = material
    picture = NSSplitViewItem(viewController: BelowTheTitleBar(screen, behind: material))
    let panel = BelowTheTitleBar(list)
    inspector =
      forPictures ? NSSplitViewItem(viewController: panel) : NSSplitViewItem(inspectorWithViewController: panel)
    super.init(nibName: nil, bundle: nil)
    // Side by side, with the thin divider a split view controller's own split view has.
    let panes = PanesOnly()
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

  /// The panel at one width, its narrowest and widest set in the order that never has the narrowest above the widest.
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
  /// clicks within a point of its divider, and the three points at its edge while the panel is hidden (to drag it back
  /// out): those are the picture's, where the tinySA's menu buttons are (`PanesOnly` for the divider's own line).
  override func splitView(
    _ splitView: NSSplitView, effectiveRect proposedEffectiveRect: NSRect, forDrawnRect drawnRect: NSRect,
    ofDividerAt dividerIndex: Int
  ) -> NSRect {
    .zero
  }
}

/// A split view whose clicks all go to its panes. The divider is a view of its own half a point wide, over the
/// picture's last column of pixels beside the list: a click there is the picture's.
private final class PanesOnly: NSSplitView {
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

/// A view below the window's title bar, in a window whose content runs under it: `content` fills the view from the
/// title bar's bottom edge (the safe area) down, and `behind`, if any, fills all of it under `content`.
private final class BelowTheTitleBar: NSViewController {
  private let content: NSView
  private let behind: NSView?

  init(_ content: NSView, behind: NSView? = nil) {
    self.content = content
    self.behind = behind
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  override func loadView() {
    let root = NSView()
    if let behind {
      behind.translatesAutoresizingMaskIntoConstraints = false
      root.addSubview(behind)
      NSLayoutConstraint.activate([
        behind.leadingAnchor.constraint(equalTo: root.leadingAnchor),
        behind.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        behind.topAnchor.constraint(equalTo: root.topAnchor),
        behind.bottomAnchor.constraint(equalTo: root.bottomAnchor),
      ])
    }
    content.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(content)
    NSLayoutConstraint.activate([
      content.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      content.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      content.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
      content.bottomAnchor.constraint(equalTo: root.bottomAnchor),
    ])
    view = root
  }
}
