import AppKit
import TinySAKit

/// The window's title as the first item of its toolbar, drawn by the app: the title over the subtitle, in the fonts and
/// colours of the title bar's own, as wide as its words. The title bar keeps its own title the same room however short
/// its words (on macOS 27, "tinySA Screen" over "v1.8.0" left 67 points empty beside it), so the window's own title
/// is hidden and this one takes only the room its words need: in full ("tinySA Screen v1.8.0" over the tagline), or
/// short (`TitleBar.compact`) as the window narrows (`AppDelegate.ToolbarFit`). The window keeps its title, which the
/// Window menu, Mission Control and VoiceOver name it by.
///
/// It's part of the title bar, not a button: a press on it is the title bar's, so a drag moves the window
/// (`mouseDownCanMoveWindow`) and a double-click zooms or minimizes it as the Mac's setting says, with no hover or press
/// of its own.
final class WindowTitleView: NSView {
  enum Form { case full, short }

  /// The title bar's own: the title bold at 13 points, the subtitle at 11 (read off AppKit's title bar on macOS 27, the
  /// same in both looks).
  static let titleFont = NSFont.systemFont(ofSize: 13, weight: .bold)
  static let subtitleFont = NSFont.systemFont(ofSize: 11)
  /// The room after the words, before the first button.
  static let after: CGFloat = 14
  /// The room before the words, after the window's buttons, as the title bar leaves before its own title (16 points
  /// from the zoom button in the app's own look, 27 in macOS 26's, less the toolbar's own room before its first item).
  static var before: CGFloat { ToolbarLook.glass ? 13 : 6 }

  private let titleField = NSTextField(labelWithString: "")
  private let subtitleField = NSTextField(labelWithString: "")
  private var widthConstraint: NSLayoutConstraint!

  /// The title and subtitle in full.
  var words = (title: "", subtitle: "") { didSet { update() } }
  var form = Form.full { didSet { update() } }

  init() {
    super.init(frame: NSRect(x: 0, y: 0, width: 100, height: 30))
    translatesAutoresizingMaskIntoConstraints = false
    for (field, font) in [(titleField, Self.titleFont), (subtitleField, Self.subtitleFont)] {
      field.font = font
      field.lineBreakMode = .byClipping
      field.translatesAutoresizingMaskIntoConstraints = false
      field.setAccessibilityElement(false)
      addSubview(field)
    }
    // Its width the toolbar's to take, not a size the window must keep: the fit (`AppDelegate.ToolbarFit`) decides
    // when it shortens or goes.
    widthConstraint = widthAnchor.constraint(equalToConstant: 0)
    widthConstraint.priority = .defaultHigh
    NSLayoutConstraint.activate([
      widthConstraint, heightAnchor.constraint(equalToConstant: 30),
      titleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.before),
      subtitleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.before),
      titleField.topAnchor.constraint(equalTo: topAnchor),
      subtitleField.topAnchor.constraint(equalTo: titleField.bottomAnchor),
    ])
    // The window's own title names it for VoiceOver.
    setAccessibilityElement(false)
    update()
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  /// The words `form` shows.
  func shown(_ form: Form) -> (title: String, subtitle: String) {
    form == .full ? words : TitleBar.compact(title: words.title, subtitle: words.subtitle)
  }

  /// The words' width in `form`, the widest of its two lines.
  func wordsWidth(_ form: Form) -> CGFloat {
    let shown = shown(form)
    let title = (shown.title as NSString).size(withAttributes: [.font: Self.titleFont]).width
    let subtitle = (shown.subtitle as NSString).size(withAttributes: [.font: Self.subtitleFont]).width
    return max(title, subtitle).rounded(.up) + 2
  }

  /// The item's width in `form`: its words and the room before and after them.
  func width(_ form: Form) -> CGFloat { Self.before + wordsWidth(form) + Self.after }

  private func update() {
    let shown = shown(form)
    if titleField.stringValue != shown.title { titleField.stringValue = shown.title }
    if subtitleField.stringValue != shown.subtitle { subtitleField.stringValue = shown.subtitle }
    let width = width(form)
    if widthConstraint.constant != width { widthConstraint.constant = width }
  }

  /// In the title bar's own inks: bright in the window in front, dimmer behind.
  override func viewWillDraw() {
    super.viewWillDraw()
    let front = ToolbarLook.isInFront(window)
    titleField.textColor = front ? .labelColor : .tertiaryLabelColor
    subtitleField.textColor = front ? .secondaryLabelColor : .tertiaryLabelColor
  }

  // MARK: The title bar's, not a button's

  /// Every press on it is its own, never its words' (a label would keep the window from moving).
  override func hitTest(_ point: NSPoint) -> NSView? {
    guard let superview else { return nil }
    return bounds.contains(convert(point, from: superview)) ? self : nil
  }

  override var mouseDownCanMoveWindow: Bool { true }
}
