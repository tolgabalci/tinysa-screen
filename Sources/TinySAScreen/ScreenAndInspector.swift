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
/// shows through the panel and the title bar above it, as through the panels of Apple's Icon Composer. The picture is
/// opaque and starts below the title bar, and so do the list's rows (the safe area).
///
/// In the dark appearance the picture's surroundings carry on under the glass (`pictureUnderGlass`): the system's
/// background extension fills the title bar and the room under the panel with a soft mirror of the picture's edges, so
/// its colours glow through the glass, as Icon Composer's canvas does. The picture itself stays where it is, whole and
/// sharp, never under the panel. In the light appearance the window's title, dark, couldn't be read over the picture's
/// black, so there the title bar keeps the window's background.
///
/// The panel is one width, the list's (`listWidth`), and shows or hides at once. Shown, hidden or changing width, it
/// takes its room from the picture and gives it back: the window's frame stays as it is.
final class ScreenAndInspector: NSSplitViewController, PictureAndList {
  let screen: NSView
  let list: NSView
  private let picture: NSSplitViewItem
  private let inspector: NSSplitViewItem
  private let pane: PicturePane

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

  /// Whether the picture's surroundings carry on under the title bar and the panel now: asked for, in the dark
  /// appearance, on macOS 26 or later.
  var pictureIsUnderGlass: Bool { pane.extended }

  /// The material behind the whole window in the translucent look (`init`'s `seeThrough`), and the black over it.
  var materialBehind: NSVisualEffectView? { pane.material }
  var tintOverMaterial: NSView? { pane.tint }

  /// - Parameters:
  ///   - pictureUnderGlass: The picture's surroundings carried on under the title bar and the panel, in the dark
  ///     appearance.
  ///   - seeThrough: The translucent look, a trial beside `pictureUnderGlass` and in its place: this material, which
  ///     shows what's behind the window, lies under the whole of it, the title bar, the panel and the picture, whose
  ///     black is drawn clear (`ScreenView.blackIsClear`), with black of this strength over it (0 none, 1 all black)
  ///     for the traces to be read against.
  ///   - forPictures: The list in a plain panel of the same place and size, for pictures of a window that's never
  ///     shown (`Showcase`). Off the screen the system's glass draws as a flat fill and takes what's behind it for
  ///     bright, so the list's text on it draws near black whatever the appearance.
  init(
    screen: NSView, list: NSView, listWidth: CGFloat, pictureUnderGlass: Bool = false,
    seeThrough: (material: NSVisualEffectView.Material, tint: CGFloat)? = nil, forPictures: Bool = false
  ) {
    self.screen = screen
    self.list = list
    self.listWidth = listWidth
    pane = PicturePane(
      screen, underGlass: pictureUnderGlass && seeThrough == nil && !forPictures,
      seeThrough: forPictures ? nil : seeThrough)
    picture = NSSplitViewItem(viewController: pane)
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
    // The picture's pane under the panel while its surroundings carry on there: the panel floats over it, and the
    // pane's safe area keeps the picture beside the panel.
    pane.placed = { [weak self] under in
      #if compiler(>=6.2)
        if #available(macOS 26, *) { self?.picture.automaticallyAdjustsSafeAreaInsets = under }
      #endif
    }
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

/// The picture's pane. The picture fills it from the title bar's bottom edge down (the safe area). With `underGlass`,
/// in the dark appearance on macOS 26 or later, the pane lies under the title bar and the side list's panel, and the
/// system's background extension fills what's outside the safe area with a soft mirror of the picture's edges.
///
/// With `seeThrough` (the translucent look), a material that shows what's behind the window fills the pane, under the
/// title bar and the panel too, and the picture lies on it in the safe area.
private final class PicturePane: NSViewController {
  private let screen: NSView
  private let underGlass: Bool
  private let seeThrough: (material: NSVisualEffectView.Material, tint: CGFloat)?
  /// The material behind the window, in the translucent look, and the black over it.
  private(set) var material: NSVisualEffectView?
  private(set) var tint: NSView?
  /// Whether the picture's surroundings carry on outside the safe area now.
  private(set) var extended = false
  /// Told as the picture is placed, and placed again as the appearance changes: whether its surroundings carry on.
  var placed: (Bool) -> Void = { _ in }

  init(
    _ screen: NSView, underGlass: Bool, seeThrough: (material: NSVisualEffectView.Material, tint: CGFloat)? = nil
  ) {
    self.screen = screen
    self.underGlass = underGlass
    self.seeThrough = seeThrough
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  /// Tells its pane as the appearance it's drawn in changes.
  private final class Root: NSView {
    var appearanceChanged: () -> Void = {}
    override func viewDidChangeEffectiveAppearance() {
      super.viewDidChangeEffectiveAppearance()
      appearanceChanged()
    }
  }

  override func loadView() {
    let root = Root()
    view = root
    if let seeThrough {
      // Under the title bar and the panel, as far as the pane goes: the pane lies under the panel (`placed`).
      let behind = NSVisualEffectView()
      behind.material = seeThrough.material
      behind.blendingMode = .behindWindow
      behind.state = .followsWindowActiveState
      behind.translatesAutoresizingMaskIntoConstraints = false
      // The same black over all of it, so the title bar, the bands and the picture's black are one evenness.
      let black = NSView()
      black.wantsLayer = true
      black.layer?.backgroundColor = NSColor.black.withAlphaComponent(min(max(seeThrough.tint, 0), 1)).cgColor
      black.translatesAutoresizingMaskIntoConstraints = false
      screen.translatesAutoresizingMaskIntoConstraints = false
      root.addSubview(behind)
      root.addSubview(black)
      root.addSubview(screen)
      tint = black
      let safe = root.safeAreaLayoutGuide
      NSLayoutConstraint.activate([
        behind.leadingAnchor.constraint(equalTo: root.leadingAnchor),
        behind.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        behind.topAnchor.constraint(equalTo: root.topAnchor),
        behind.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        black.leadingAnchor.constraint(equalTo: root.leadingAnchor),
        black.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        black.topAnchor.constraint(equalTo: root.topAnchor),
        black.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        screen.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
        screen.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
        screen.topAnchor.constraint(equalTo: safe.topAnchor),
        screen.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
      ])
      material = behind
      var under = false
      if #available(macOS 26, *) { under = true }
      placed(under)
      return
    }
    place()
    root.appearanceChanged = { [weak self] in self?.place() }
  }

  private var wanted: Bool {
    guard underGlass, #available(macOS 26, *) else { return false }
    return view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
  }

  private func place() {
    let extend = wanted
    guard extend != extended || screen.superview == nil else { return }
    for old in view.subviews {
      #if compiler(>=6.2)
        if #available(macOS 26, *) { (old as? NSBackgroundExtensionView)?.contentView = nil }
      #endif
      old.removeFromSuperview()
    }
    extended = false
    #if compiler(>=6.2)
      if extend, #available(macOS 26, *) {
        // The picture held to the safe area here. Left to place it, the extension moved it once and then left it
        // where it was as the panel hid, showed again or widened (in a window that's never shown, macOS 27.2).
        let surroundings = NSBackgroundExtensionView()
        surroundings.automaticallyPlacesContentView = false
        screen.translatesAutoresizingMaskIntoConstraints = false
        surroundings.contentView = screen
        surroundings.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(surroundings)
        let safe = surroundings.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
          surroundings.leadingAnchor.constraint(equalTo: view.leadingAnchor),
          surroundings.trailingAnchor.constraint(equalTo: view.trailingAnchor),
          surroundings.topAnchor.constraint(equalTo: view.topAnchor),
          surroundings.bottomAnchor.constraint(equalTo: view.bottomAnchor),
          screen.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
          screen.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
          screen.topAnchor.constraint(equalTo: safe.topAnchor),
          screen.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
        ])
        extended = true
      }
    #endif
    if !extended {
      screen.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(screen)
      NSLayoutConstraint.activate([
        screen.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        screen.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        screen.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
        screen.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      ])
    }
    placed(extended)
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
/// title bar's bottom edge (the safe area) down.
private final class BelowTheTitleBar: NSViewController {
  private let content: NSView

  init(_ content: NSView) {
    self.content = content
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  override func loadView() {
    let root = NSView()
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
