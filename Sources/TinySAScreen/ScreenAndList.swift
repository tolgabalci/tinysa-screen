import AppKit

/// The window's content in the app's own look: the analyzer's picture, and the peak list at its right while it shows
/// (Peaks › Side List).
///
/// The whole window is frosted (`Frost`). The window's content runs under its title bar, where one sheet of the
/// material is behind the toolbar. Below it a second sheet is under the picture and the list, the two on one surface
/// with no line between them, under a wash of black that keeps the traces readable, or of a very light grey while the
/// window is light (`Frost.wash`). The picture's black is drawn clear (`ScreenView.blackIsClear`), and its traces, grid
/// and words stay opaque, in light colours while the window is light (`LightPicture`). The list follows the window.
///
/// A hidden list is out of the window, not in it at no width. From 1.4.0 to 1.6.3 it stayed in, zero points wide at the
/// window's right edge, its content 300 points wide and centered there, and the window gave it every click in the 150
/// points of the picture under it: the picture never had those clicks, so the tinySA's menu buttons there got no touch.
final class ScreenAndList: NSView {
  let screen: NSView
  let list: NSView
  /// How wide the list is while it shows: wider with larger text.
  var listWidth: CGFloat {
    didSet { listWidthConstraint?.constant = listWidth }
  }
  private var listWidthConstraint: NSLayoutConstraint?

  /// The material behind the toolbar, the window's whole width.
  let barFrost = Frost()
  /// The wash over it, in the light look only.
  let barWash = NSView()
  /// The material under the picture and the list, and the wash over it.
  let sheet = Frost()
  let wash = NSView()

  private lazy var screenToEdge = screen.trailingAnchor.constraint(equalTo: trailingAnchor)
  private var besideList: [NSLayoutConstraint] = []

  init(screen: NSView, list: NSView, listWidth: CGFloat) {
    self.screen = screen
    self.list = list
    self.listWidth = listWidth
    super.init(frame: .zero)
    screen.translatesAutoresizingMaskIntoConstraints = false
    list.translatesAutoresizingMaskIntoConstraints = false
    barFrost.translatesAutoresizingMaskIntoConstraints = false
    barWash.translatesAutoresizingMaskIntoConstraints = false
    barWash.wantsLayer = true
    addSubview(barFrost)
    addSubview(barWash)
    addSubview(screen)
    NSLayoutConstraint.activate([
      barFrost.leadingAnchor.constraint(equalTo: leadingAnchor),
      barFrost.trailingAnchor.constraint(equalTo: trailingAnchor),
      barFrost.topAnchor.constraint(equalTo: topAnchor),
      barFrost.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
      barWash.leadingAnchor.constraint(equalTo: barFrost.leadingAnchor),
      barWash.trailingAnchor.constraint(equalTo: barFrost.trailingAnchor),
      barWash.topAnchor.constraint(equalTo: barFrost.topAnchor),
      barWash.bottomAnchor.constraint(equalTo: barFrost.bottomAnchor),
      screen.leadingAnchor.constraint(equalTo: leadingAnchor),
      screen.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
      screen.bottomAnchor.constraint(equalTo: bottomAnchor),
      screenToEdge,
    ])
    wash.wantsLayer = true
    for view in [sheet, wash] {
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view, positioned: .below, relativeTo: screen)
      NSLayoutConstraint.activate([
        view.leadingAnchor.constraint(equalTo: leadingAnchor),
        view.trailingAnchor.constraint(equalTo: trailingAnchor),
        view.topAnchor.constraint(equalTo: screen.topAnchor),
        view.bottomAnchor.constraint(equalTo: bottomAnchor),
      ])
    }
    updateWash()
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  private var transparencyWatch: NSObjectProtocol?

  /// The materials and their washes as the window's appearance and the Mac's transparency have them now.
  func updateWash() {
    let light = !Look.isDark(effectiveAppearance)
    let reduces = Frost.reducesTransparency()
    for frost in [barFrost, sheet] { frost.material = Frost.material(light: light, reducesTransparency: reduces) }
    wash.layer?.backgroundColor = Frost.wash(light: light, reducesTransparency: reduces).cgColor
    barWash.layer?.backgroundColor = Frost.barWash(light: light, reducesTransparency: reduces).cgColor
    barWash.isHidden = !light || reduces
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateWash()
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    updateWash()
    if let transparencyWatch { NSWorkspace.shared.notificationCenter.removeObserver(transparencyWatch) }
    transparencyWatch = nil
    guard window != nil else { return }
    transparencyWatch = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in MainActor.assumeIsolated { self?.updateWash() } }
  }

  /// Whether the list shows at the picture's right. Hidden, it's taken out of the window and the picture reaches the
  /// window's right edge.
  var listShown = false {
    didSet {
      guard listShown != oldValue else { return }
      if listShown {
        screenToEdge.isActive = false
        addSubview(list)
        besideList = [
          screen.trailingAnchor.constraint(equalTo: list.leadingAnchor),
          list.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
          list.bottomAnchor.constraint(equalTo: bottomAnchor),
          list.trailingAnchor.constraint(equalTo: trailingAnchor),
          list.widthAnchor.constraint(equalToConstant: listWidth),
        ]
        listWidthConstraint = besideList.last  // the list's width
        NSLayoutConstraint.activate(besideList)
      } else {
        NSLayoutConstraint.deactivate(besideList)
        besideList = []
        listWidthConstraint = nil
        list.removeFromSuperview()
        screenToEdge.isActive = true
      }
    }
  }
}
