import AppKit

/// The window's content: the analyzer's picture, and the peak list at its right while it shows (Peaks › Side List).
///
/// The window's content runs under its title bar, and frosted material (`Frost`) is behind the toolbar there and behind
/// the list, the two pieces meeting as one surface. The picture and the list begin below the title bar. The picture is
/// opaque and no material is under it, so the window server has nothing behind it to draw or blur.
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
  private let barFrost = Frost()
  /// The material behind the list, in the window while the list is.
  private let listFrost = Frost()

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
    listFrost.translatesAutoresizingMaskIntoConstraints = false
    addSubview(barFrost)
    addSubview(screen)
    NSLayoutConstraint.activate([
      barFrost.leadingAnchor.constraint(equalTo: leadingAnchor),
      barFrost.trailingAnchor.constraint(equalTo: trailingAnchor),
      barFrost.topAnchor.constraint(equalTo: topAnchor),
      barFrost.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
      screen.leadingAnchor.constraint(equalTo: leadingAnchor),
      screen.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
      screen.bottomAnchor.constraint(equalTo: bottomAnchor),
      screenToEdge,
    ])
    if Frost.whole {
      // The trial of a whole window frosted: the material under the picture too, darkened to keep it readable.
      let under = Frost()
      let wash = NSView()
      wash.wantsLayer = true
      wash.layer?.backgroundColor = NSColor.black.withAlphaComponent(Frost.washUnderPicture).cgColor
      for view in [under, wash] {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view, positioned: .below, relativeTo: screen)
        NSLayoutConstraint.activate([
          view.leadingAnchor.constraint(equalTo: screen.leadingAnchor),
          // One sheet under the picture and the list (`Frost.one`), or the picture's alone.
          view.trailingAnchor.constraint(equalTo: Frost.one ? trailingAnchor : screen.trailingAnchor),
          view.topAnchor.constraint(equalTo: screen.topAnchor),
          view.bottomAnchor.constraint(equalTo: screen.bottomAnchor),
        ])
      }
    }
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  /// Whether the list shows at the picture's right. Hidden, it's taken out of the window and the picture reaches the
  /// window's right edge.
  var listShown = false {
    didSet {
      guard listShown != oldValue else { return }
      if listShown {
        screenToEdge.isActive = false
        if Frost.one {
          list.appearance = NSAppearance(named: .darkAqua)  // on the picture's sheet, dark whatever the window's look
        } else {
          addSubview(listFrost)
        }
        addSubview(list)
        besideList = [
          screen.trailingAnchor.constraint(equalTo: list.leadingAnchor),
          list.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
          list.bottomAnchor.constraint(equalTo: bottomAnchor),
          list.trailingAnchor.constraint(equalTo: trailingAnchor),
          list.widthAnchor.constraint(equalToConstant: listWidth),
        ]
        listWidthConstraint = besideList.last  // the list's width
        if !Frost.one {
          besideList += [
            listFrost.leadingAnchor.constraint(equalTo: list.leadingAnchor),
            listFrost.trailingAnchor.constraint(equalTo: list.trailingAnchor),
            listFrost.topAnchor.constraint(equalTo: list.topAnchor),
            listFrost.bottomAnchor.constraint(equalTo: list.bottomAnchor),
          ]
        }
        NSLayoutConstraint.activate(besideList)
      } else {
        NSLayoutConstraint.deactivate(besideList)
        besideList = []
        listWidthConstraint = nil
        list.removeFromSuperview()
        listFrost.removeFromSuperview()
        screenToEdge.isActive = true
      }
    }
  }
}
