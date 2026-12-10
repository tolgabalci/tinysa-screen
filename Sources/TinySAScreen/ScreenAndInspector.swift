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
  private let listPane: BelowTheTitleBar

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

  /// The material behind the picture's pane in the translucent look (`init`'s `seeThrough`), and the black over it.
  var materialBehind: NSVisualEffectView? { pane.material }
  var tintOverMaterial: NSView? { pane.tint }
  /// The same behind the list's pane, and the list's panel, which starts below the title bar.
  var materialBehindTheList: NSVisualEffectView? { listPane.backdrop?.material }
  var listPanel: NSView? { listPane.panel }

  /// What the window takes as its content: this controller, or with `frosted` the system's inspector as wide as the
  /// window with this controller on its glass.
  private(set) lazy var windowContent: NSViewController = {
    #if compiler(>=6.2)
      if frosted, #available(macOS 26, *) { return WholeWindowInspector(self) }
    #endif
    return self
  }()
  private let frosted: Bool

  /// - Parameters:
  ///   - pictureUnderGlass: The picture's surroundings carried on under the title bar and the panel, in the dark
  ///     appearance.
  ///   - seeThrough: The translucent look, a trial beside `pictureUnderGlass` and in its place: this material, which
  ///     shows what's behind the window, lies under the whole of it, the title bar, the panel and the picture, whose
  ///     black is drawn clear (`ScreenView.blackIsClear`), with black of this strength over it (0 none, 1 all black)
  ///     for the traces to be read against. The title bar is one strip of it from edge to edge, and the list's panel
  ///     starts below the title bar: no inspector's glass up under the toolbar's right end, which looked cut off there.
  ///   - frosted: The frost of the system's inspector under the whole window, a trial beside the others and in their
  ///     place: the window's content (`windowContent`) is the system's inspector as wide as the window, and the picture
  ///     and the list lie on its glass with nothing of their own under them, the title bar too. The picture's black is
  ///     drawn clear (`ScreenView.blackIsClear`), so the frost shows there and in the bands. One glass, the system's
  ///     own, so no seam. Not for pictures, where glass draws as a flat fill.
  ///   - listOnGlass: In the translucent look, the list on a panel of the system's glass. Without it the list lies
  ///     on the same material and tint as the picture, the two as one surface with no seam.
  ///   - forPictures: The list in a plain panel of the same place and size, for pictures of a window that's never
  ///     shown (`Showcase`). Off the screen the system's glass draws as a flat fill and takes what's behind it for
  ///     bright, so the list's text on it draws near black whatever the appearance. With `seeThrough` the translucent
  ///     look is laid out as on the screen, its panel without the glass: its material draws as a flat fill there, with
  ///     nothing of a desktop behind it.
  init(
    screen: NSView, list: NSView, listWidth: CGFloat, pictureUnderGlass: Bool = false,
    seeThrough: (material: NSVisualEffectView.Material, tint: CGFloat)? = nil, listOnGlass: Bool = true,
    frosted: Bool = false, forPictures: Bool = false
  ) {
    self.screen = screen
    self.list = list
    self.listWidth = listWidth
    var frost = false
    #if compiler(>=6.2)
      if #available(macOS 26, *) { frost = frosted && !forPictures }
    #endif
    self.frosted = frost
    let translucent = frost ? nil : seeThrough
    pane = PicturePane(
      screen, underGlass: pictureUnderGlass && translucent == nil && !forPictures && !frost, seeThrough: translucent,
      clear: frost)
    picture = NSSplitViewItem(viewController: pane)
    let panel = BelowTheTitleBar(list, over: translucent, onGlass: listOnGlass && !forPictures)
    // The system's inspector, whose glass runs the window's whole height. In the translucent look, and for pictures,
    // a plain pane: the look's panel starts below the title bar, which is one strip of one material across the window.
    // Frosted, a plain pane too: the whole of this is on the one inspector's glass.
    inspector =
      forPictures || translucent != nil || frost
      ? NSSplitViewItem(viewController: panel) : NSSplitViewItem(inspectorWithViewController: panel)
    listPane = panel
    super.init(nibName: nil, bundle: nil)
    // Side by side, with the thin divider a split view controller's own split view has.
    let panes = translucent == nil && !frost ? PanesOnly() : PanesWithNoLine()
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
/// title bar too, and the picture lies on it in the safe area. With `clear` the picture lies in the safe area with
/// nothing of the pane's under it: what the pane is on shows.
private final class PicturePane: NSViewController {
  private let screen: NSView
  private let underGlass: Bool
  private let seeThrough: (material: NSVisualEffectView.Material, tint: CGFloat)?
  private let clear: Bool
  /// The material behind the window, in the translucent look, and the black over it.
  private(set) var material: NSVisualEffectView?
  private(set) var tint: NSView?
  /// Whether the picture's surroundings carry on outside the safe area now.
  private(set) var extended = false
  /// Told as the picture is placed, and placed again as the appearance changes: whether its surroundings carry on.
  var placed: (Bool) -> Void = { _ in }

  init(
    _ screen: NSView, underGlass: Bool, seeThrough: (material: NSVisualEffectView.Material, tint: CGFloat)? = nil,
    clear: Bool = false
  ) {
    self.screen = screen
    self.underGlass = underGlass
    self.seeThrough = seeThrough
    self.clear = clear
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
    if seeThrough != nil || clear {
      // Under the title bar, as far as the pane goes. The list's pane has the same under it.
      let backdrop = seeThrough.map { Backdrop($0.material, tint: $0.tint, in: root) }
      screen.translatesAutoresizingMaskIntoConstraints = false
      root.addSubview(screen)
      let safe = root.safeAreaLayoutGuide
      NSLayoutConstraint.activate([
        screen.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
        screen.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
        screen.topAnchor.constraint(equalTo: safe.topAnchor),
        screen.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
      ])
      material = backdrop?.material
      tint = backdrop?.tint
      placed(false)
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

#if compiler(>=6.2)
  /// The system's inspector as wide as the window, for its frost under the whole of it (`ScreenAndInspector`'s
  /// `frosted`): the one pane beside it is empty and collapsed, so the inspector's glass takes the window from edge to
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

/// The same with no line drawn between the panes and no room for one: in the translucent look the title bar is one
/// strip across the window, and a divider would cut it. (Its own class: a split view that says how thick its divider
/// is lays its panes out another way, a point narrower.)
private final class PanesWithNoLine: PanesOnly {
  override var dividerThickness: CGFloat { 0 }
  override var dividerColor: NSColor { .clear }
  override func drawDivider(in rect: NSRect) {}
}

/// The translucent look's backdrop in a pane: a material that shows what's behind the window, filling `view`, and
/// black over all of it at the tint's strength, so the title bar, the bands and the picture's black are one evenness.
/// Each pane has its own, and side by side the two are one: both show the same desktop through the same material.
@MainActor
private struct Backdrop {
  let material = NSVisualEffectView()
  let tint = NSView()

  init(_ kind: NSVisualEffectView.Material, tint strength: CGFloat, in view: NSView) {
    material.material = kind
    material.blendingMode = .behindWindow
    material.state = .followsWindowActiveState
    tint.wantsLayer = true
    tint.layer?.backgroundColor = NSColor.black.withAlphaComponent(min(max(strength, 0), 1)).cgColor
    for layer in [material, tint] {
      layer.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(layer)
      NSLayoutConstraint.activate([
        layer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        layer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        layer.topAnchor.constraint(equalTo: view.topAnchor),
        layer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      ])
    }
  }
}

/// A view below the window's title bar, in a window whose content runs under it: `content` fills the view from the
/// title bar's bottom edge (the safe area) down.
///
/// With `over` (the translucent look), the look's backdrop fills the view, under the title bar too, and `content` is
/// on a panel of the system's glass that starts below the title bar (macOS 26 and later; straight on the backdrop
/// before).
private final class BelowTheTitleBar: NSViewController {
  private let content: NSView
  private let over: (material: NSVisualEffectView.Material, tint: CGFloat)?
  private let onGlass: Bool
  private(set) var backdrop: Backdrop?
  /// The glass panel `content` is on, in the translucent look.
  private(set) var panel: NSView?

  /// - Parameter onGlass: The content on a panel of the system's glass over the material: not for pictures of a
  ///   window that's never shown, where text on glass draws near black.
  init(_ content: NSView, over: (material: NSVisualEffectView.Material, tint: CGFloat)? = nil, onGlass: Bool = true) {
    self.content = content
    self.over = over
    self.onGlass = onGlass
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  override func loadView() {
    let root = NSView()
    view = root
    var holder = root
    if let over {
      backdrop = Backdrop(over.material, tint: over.tint, in: root)
      #if compiler(>=6.2)
        if onGlass, #available(macOS 26, *) {
          // Square to the window's edges, as the inspector's glass is.
          let glass = NSGlassEffectView()
          glass.cornerRadius = 0
          let inside = NSView()
          glass.contentView = inside
          glass.translatesAutoresizingMaskIntoConstraints = false
          root.addSubview(glass)
          NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            glass.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
            glass.bottomAnchor.constraint(equalTo: root.bottomAnchor),
          ])
          panel = glass
          holder = inside
        }
      #endif
    }
    content.translatesAutoresizingMaskIntoConstraints = false
    holder.addSubview(content)
    NSLayoutConstraint.activate([
      content.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
      content.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
      content.topAnchor.constraint(equalTo: holder === root ? root.safeAreaLayoutGuide.topAnchor : holder.topAnchor),
      content.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
    ])
  }
}
