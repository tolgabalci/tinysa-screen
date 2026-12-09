import AppKit

/// The window's content: the analyzer's picture, and the peak list at its right while it shows (Peaks › Side List).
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

  private lazy var screenToEdge = screen.trailingAnchor.constraint(equalTo: trailingAnchor)
  private var besideList: [NSLayoutConstraint] = []

  init(screen: NSView, list: NSView, listWidth: CGFloat) {
    self.screen = screen
    self.list = list
    self.listWidth = listWidth
    super.init(frame: .zero)
    screen.translatesAutoresizingMaskIntoConstraints = false
    list.translatesAutoresizingMaskIntoConstraints = false
    addSubview(screen)
    NSLayoutConstraint.activate([
      screen.leadingAnchor.constraint(equalTo: leadingAnchor),
      screen.topAnchor.constraint(equalTo: topAnchor),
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
          list.topAnchor.constraint(equalTo: topAnchor),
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
