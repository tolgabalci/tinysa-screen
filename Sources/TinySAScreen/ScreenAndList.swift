import AppKit

/// The window's content: the analyzer's picture, and the peak list at its right while it shows (Peaks › Side List).
///
/// A hidden list is out of the window, not in it at no width. From 1.4.0 to 1.6.3 it stayed in, zero points wide at the
/// window's right edge, its content 300 points wide and centered there, and the window gave it every click in the 150
/// points of the picture under it: the picture never had those clicks, so the tinySA's menu buttons there got no touch.
///
/// In macOS 26's look (`glass`) the window's content runs under its title bar, and one translucent material lies under
/// all of it: it shows above the picture, behind the toolbar's glass, and through the list, whose panel so runs the
/// window's whole height. The picture and the list's rows start below the title bar (the safe area), so nothing covers
/// the picture.
final class ScreenAndList: NSView {
  let screen: NSView
  let list: NSView
  /// The material behind the title bar and the list, in macOS 26's look.
  private(set) var backdrop: NSVisualEffectView?
  /// Where the picture and the list start: the view's top, or below the title bar where the content runs under it.
  private var top: NSLayoutYAxisAnchor { backdrop == nil ? topAnchor : safeAreaLayoutGuide.topAnchor }
  /// How wide the list is while it shows: wider with larger text.
  var listWidth: CGFloat {
    didSet { listWidthConstraint?.constant = listWidth }
  }
  private var listWidthConstraint: NSLayoutConstraint?

  private lazy var screenToEdge = screen.trailingAnchor.constraint(equalTo: trailingAnchor)
  private var besideList: [NSLayoutConstraint] = []

  init(screen: NSView, list: NSView, listWidth: CGFloat, glass: Bool = false) {
    self.screen = screen
    self.list = list
    self.listWidth = listWidth
    super.init(frame: .zero)
    screen.translatesAutoresizingMaskIntoConstraints = false
    list.translatesAutoresizingMaskIntoConstraints = false
    if glass {
      // The sidebar's material, the desktop showing through it softly, as behind Finder's sidebar: dimmer in a window
      // behind, plain with Reduce Transparency, all the system's doing.
      let material = NSVisualEffectView()
      material.material = .sidebar
      material.blendingMode = .behindWindow
      material.state = .followsWindowActiveState
      material.translatesAutoresizingMaskIntoConstraints = false
      addSubview(material)
      NSLayoutConstraint.activate([
        material.leadingAnchor.constraint(equalTo: leadingAnchor),
        material.trailingAnchor.constraint(equalTo: trailingAnchor),
        material.topAnchor.constraint(equalTo: topAnchor),
        material.bottomAnchor.constraint(equalTo: bottomAnchor),
      ])
      backdrop = material
    }
    addSubview(screen)
    NSLayoutConstraint.activate([
      screen.leadingAnchor.constraint(equalTo: leadingAnchor),
      screen.topAnchor.constraint(equalTo: top),
      screen.bottomAnchor.constraint(equalTo: bottomAnchor),
      screenToEdge,
    ])
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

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
          list.topAnchor.constraint(equalTo: top),
          list.bottomAnchor.constraint(equalTo: bottomAnchor),
          list.trailingAnchor.constraint(equalTo: trailingAnchor),
          list.widthAnchor.constraint(equalToConstant: listWidth),
        ]
        listWidthConstraint = besideList.last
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
