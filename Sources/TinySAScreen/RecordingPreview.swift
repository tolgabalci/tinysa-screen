import AppKit
import TinySAKit

/// Last recording's preview: a popover under the toolbar's picture while the pointer rests on it, in place of a
/// tooltip. It has the recording's frame at the screen's own pixels, when it was recorded, its file as a link that
/// opens it, and what a click and an Option-click do. The frame does what the link does. It stays while the pointer is over the picture or over the
/// preview itself, so its link can be clicked.
@MainActor
final class RecordingPreview: NSObject {
  /// What it shows.
  struct Content {
    var url: URL
    /// The recording's frame, the analyzer's screen without a GIF's caption (nil until it's read).
    var frame: CGImage?
    /// When the recording began and ended, where its file says.
    var recorded: (start: Date, end: Date)?
    /// The app a click opens it in.
    var viewer: String?
  }

  // MARK: Its words

  /// The times after the title: the start with its seconds, a dash and the end, by the Mac's 12 or 24 hours, with
  /// AM and PM where it's 12.
  static func times(_ recorded: (start: Date, end: Date), locale: Locale = .current, timeZone: TimeZone = .current) -> String {
    let format = DateFormatter()
    format.locale = locale
    format.timeZone = timeZone
    format.dateStyle = .none
    format.timeStyle = .medium
    return "\(format.string(from: recorded.start)) – \(format.string(from: recorded.end))"
  }

  /// The file as its link says it: the whole path, with the home folder as ~ only where the whole path doesn't
  /// fit the preview's room for it, two lines as wide as the frame (`fits`).
  static func path(_ url: URL, fits: (String) -> Bool) -> String {
    let whole = url.path
    return fits(whole) ? whole : (whole as NSString).abbreviatingWithTildeInPath
  }

  /// What a click and an Option-click do, as the toolbar's tooltips say such things: the keys, then what they do.
  /// These two lines and no more: the preview has its title, the frame, the path and these.
  /// Other keys, as the one that copies the recording, are in the menus and in Keyboard Shortcuts.
  static func hints(viewer: String?) -> [(keys: String, does: String)] {
    [
      ("\(Shortcut.openLastRecording.text) or click", viewer.map { "Opens in \($0)" } ?? "Opens the recording"),
      ("⌥-click", "Shows more options"),
    ]
  }

  /// What VoiceOver's help and a tooltip would say of the button: the same lines, with the file.
  static func help(_ url: URL, viewer: String?) -> String {
    (hints(viewer: viewer).map { "\($0.keys)  \($0.does)" } + [url.path]).joined(separator: "\n")
  }

  /// The frame's size in points: its own pixels on this screen (`backing` pixels a point), no smaller than the
  /// analyzer's 480 across, no larger than `most` (the room the screen has for it).
  static func pictureSize(pixels: NSSize, backing: CGFloat, most: NSSize) -> NSSize {
    guard pixels.width > 0, pixels.height > 0 else { return NSSize(width: 480, height: 320) }
    var width = max(pixels.width / max(backing, 1), 480)
    width = min(width, max(most.width, 240), max(most.height, 160) * pixels.width / pixels.height)
    return NSSize(width: width.rounded(), height: (width * pixels.height / pixels.width).rounded())
  }

  // MARK: When it shows

  /// How long the pointer rests on the picture before the preview shows, and how long after it has left both the
  /// picture and the preview the preview stays: time to cross from one to the other.
  static let rest: TimeInterval = 0.6
  static let grace: TimeInterval = 0.3

  /// What it shows now (nil: nothing to show, as while a GIF is being made).
  var content: () -> Content? = { nil }
  /// Where it points: a view of the toolbar and a rectangle in it.
  var anchor: () -> (view: NSView, rect: NSRect)? = { nil }
  /// Its link or its frame was clicked.
  var open: () -> Void = {}
  /// The recording's menu, for an Option-click or a right-click on its link or its frame, as on the toolbar's picture.
  var menu: () -> NSMenu? = { nil }

  /// Runs a block later, and gives what cancels it: tests give their own clock.
  var later: (TimeInterval, @escaping @MainActor () -> Void) -> () -> Void = { seconds, block in
    let work = DispatchWorkItem { MainActor.assumeIsolated { block() } }
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    return { work.cancel() }
  }
  /// Puts the preview on the screen and takes it off: tests show nothing.
  var present: (RecordingPreviewController, NSView, NSRect) -> Void = { _, _, _ in }
  var dismiss: () -> Void = {}
  /// Whether the app is in front: nothing shows for a pointer over a window behind another app's.
  var appIsActive: () -> Bool = { NSApp.isActive }

  private(set) var shown: RecordingPreviewController?
  private var overPicture = false
  private var overPreview = false
  /// Pressed: nothing shows again until the pointer has left the picture.
  private var held = false
  private var cancelShow: (() -> Void)?
  private var cancelHide: (() -> Void)?
  private let popover = NSPopover()
  private var monitor: Any?

  override init() {
    super.init()
    popover.behavior = .applicationDefined
    popover.animates = true
    present = { [weak self] controller, view, rect in
      guard let self, view.window != nil else { return }
      self.popover.contentViewController = controller
      self.popover.contentSize = controller.view.fittingSize
      // Under the toolbar: the bottom edge of the picture, whichever way its view counts.
      self.popover.show(relativeTo: rect, of: view, preferredEdge: view.isFlipped ? .maxY : .minY)
    }
    dismiss = { [weak self] in self?.popover.close() }
  }

  /// The pointer came over the toolbar's picture, or left it.
  func pointer(overPicture over: Bool) {
    overPicture = over
    if over {
      cancelHide?()
      cancelHide = nil
      guard shown == nil, !held, cancelShow == nil else { return }
      cancelShow = later(Self.rest) { [weak self] in
        self?.cancelShow = nil
        self?.show()
      }
    } else {
      held = false
      cancelShow?()
      cancelShow = nil
      leaveSoon()
    }
  }

  /// The pointer came over the preview, or left it.
  func pointer(overPreview over: Bool) {
    overPreview = over
    if over {
      cancelHide?()
      cancelHide = nil
    } else {
      leaveSoon()
    }
  }

  /// The picture was pressed (a click, an Option-click, a right-click): the preview goes, and stays away until the
  /// pointer has left the picture.
  func pressed() {
    held = overPicture
    close()
  }

  private func leaveSoon() {
    guard shown != nil, !overPicture, !overPreview, cancelHide == nil else { return }
    cancelHide = later(Self.grace) { [weak self] in
      guard let self else { return }
      self.cancelHide = nil
      if !self.overPicture, !self.overPreview { self.close() }
    }
  }

  private func show() {
    guard shown == nil, overPicture, !held, appIsActive(), let content = content(), let anchor = anchor() else { return }
    let controller = RecordingPreviewController(content, screen: anchor.view.window?.screen)
    controller.open = { [weak self] in
      self?.close()
      self?.open()
    }
    controller.recordingMenu = { [weak self] in self?.menu() }
    controller.menuClosed = { [weak self] in self?.close() }
    controller.pointerOver = { [weak self] over in self?.pointer(overPreview: over) }
    shown = controller
    present(controller, anchor.view, anchor.rect)
    if let window = anchor.view.window { watch(window) }
  }

  /// The preview gone, whatever the pointer is over: its recording changed, the window moved, Escape, a press.
  func close() {
    cancelShow?()
    cancelShow = nil
    cancelHide?()
    cancelHide = nil
    overPreview = false
    guard shown != nil else { return }
    shown = nil
    dismiss()
    unwatch()
  }

  // MARK: What takes it away

  /// While it's shown: a press anywhere else or Escape takes it away, and so does the app leaving the front, another
  /// window of the app coming to it, and the toolbar's window moving or changing size.
  ///
  /// AppKit puts it whole on its window's display as it shows, and then only carries it along with the window, past
  /// the display's edge too. A drag says it's about to move the window. A move by a program, as a window manager's or
  /// through accessibility, says only that the window has moved.
  private func watch(_ window: NSWindow) {
    guard monitor == nil else { return }
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) {
      [weak self] event in
      guard let self, self.shown != nil else { return event }
      if event.type == .keyDown {
        guard event.keyCode == 53 else { return event }  // Escape closes it, and is its alone
        self.pressed()
        return nil
      }
      if event.window !== self.previewWindow { self.pressed() }
      return event
    }
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(left(_:)), name: NSApplication.didResignActiveNotification, object: nil)
    center.addObserver(self, selector: #selector(cameForward(_:)), name: NSWindow.didBecomeKeyNotification, object: nil)
    for name in [
      NSWindow.willMoveNotification, NSWindow.didMoveNotification, NSWindow.didResizeNotification,
      NSWindow.willCloseNotification,
    ] {
      center.addObserver(self, selector: #selector(left(_:)), name: name, object: window)
    }
    anchorWindow = window
  }

  private weak var anchorWindow: NSWindow?
  private var previewWindow: NSWindow? { popover.contentViewController?.view.window }

  private func unwatch() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    NotificationCenter.default.removeObserver(self)
  }

  @objc private func left(_ note: Notification) { close() }

  /// A window came to the front: the preview stays for its own (a click on its link) and the toolbar's.
  @objc private func cameForward(_ note: Notification) {
    guard let window = note.object as? NSWindow, window !== previewWindow, window !== anchorWindow else { return }
    close()
  }
}

/// The preview's content: the title and when it was recorded, the frame, the file as a link, and the two hints. The
/// frame and the link are clicked alike (`clicked(_:in:)`).
final class RecordingPreviewController: NSViewController {
  static let padding: CGFloat = 12
  static let textSize: CGFloat = 12

  let content: RecordingPreview.Content
  private let room: NSSize
  private let backing: CGFloat
  var open: () -> Void = {}
  var recordingMenu: () -> NSMenu? = { nil }
  /// The menu an Option-click or a right-click showed has closed.
  var menuClosed: () -> Void = {}
  /// Shows a menu at a point of a view, until it closes: tests see it and show nothing.
  var popUp: (NSMenu, NSPoint, NSView) -> Void = { menu, point, view in
    menu.popUp(positioning: nil, at: point, in: view)
  }
  var pointerOver: (Bool) -> Void = { _ in }

  private(set) var titleLabel = NSTextField(labelWithString: "")
  private(set) var timesLabel = NSTextField(labelWithString: "")
  private(set) var picture = PictureButton()
  private(set) var link = LinkButton()
  private(set) var hintLabels: [(keys: NSTextField, does: NSTextField)] = []

  /// `screen`: the screen it shows on, for its pixels a point and the room it has (the main one's when nil).
  init(_ content: RecordingPreview.Content, screen: NSScreen?, backing: CGFloat? = nil, room: NSSize? = nil) {
    self.content = content
    let visible = (screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
    // Room for the frame: the screen's, less the toolbar above, the words under it and a margin.
    self.room = room ?? NSSize(width: min(960, visible.width - 80), height: visible.height - 260)
    self.backing = backing ?? (screen ?? NSScreen.main)?.backingScaleFactor ?? 2
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  /// The frame's size in points.
  var pictureSize: NSSize {
    let pixels = content.frame.map { NSSize(width: $0.width, height: $0.height) } ?? NSSize(width: 960, height: 640)
    return RecordingPreview.pictureSize(pixels: pixels, backing: backing, most: room)
  }

  override func loadView() {
    let size = pictureSize
    let font = NSFont.systemFont(ofSize: Self.textSize)
    let heading = NSFont.systemFont(ofSize: Self.textSize + 1, weight: .semibold)

    titleLabel.stringValue = "Last Recording"
    titleLabel.font = heading
    titleLabel.textColor = .labelColor
    timesLabel.stringValue = content.recorded.map { RecordingPreview.times($0) } ?? ""
    timesLabel.font = .monospacedDigitSystemFont(ofSize: Self.textSize + 1, weight: .regular)
    timesLabel.textColor = .secondaryLabelColor
    timesLabel.isHidden = content.recorded == nil
    let top = NSStackView(views: [titleLabel, timesLabel])
    top.orientation = .horizontal
    top.spacing = 8
    top.alignment = .firstBaseline

    // The frame at the screen's own pixels: each of the GIF's pixels a whole number of the screen's where it can.
    picture.wantsLayer = true
    picture.layer?.backgroundColor = NSColor.black.cgColor
    picture.layer?.contents = content.frame
    picture.layer?.contentsGravity = .resize
    picture.layer?.magnificationFilter = .nearest
    picture.layer?.minificationFilter = .trilinear
    picture.layer?.cornerRadius = 4
    picture.layer?.masksToBounds = true
    picture.setAccessibilityElement(true)
    picture.setAccessibilityRole(.button)
    picture.setAccessibilityLabel("The recording's picture")
    picture.setAccessibilityHelp(RecordingPreview.hints(viewer: content.viewer).first.map { "\($0.keys)  \($0.does)" })
    picture.translatesAutoresizingMaskIntoConstraints = false
    picture.clicked = { [weak self, unowned picture] event in self?.clicked(event, in: picture) }
    picture.menuAsked = { [weak self, unowned picture] event in self?.showMenu(event, in: picture) }

    // The file, in the heading's font: its whole path where it fits two lines as wide as the frame, else with ~ for
    // the home folder.
    let width = size.width
    link.font = heading
    link.wrapWidth = width
    link.title = RecordingPreview.path(content.url) { path in LinkButton.lines(path, font: heading, width: width) <= 2 }
    link.toolTip = content.url.path
    link.target = self
    link.action = #selector(linkPressed(_:))
    link.menuAsked = { [weak self, unowned link] event in self?.showMenu(event, in: link) }
    link.setAccessibilityLabel("Open \(content.url.lastPathComponent)")

    let hints = NSGridView()
    hints.rowSpacing = 2
    hints.columnSpacing = 10
    for hint in RecordingPreview.hints(viewer: content.viewer) {
      let keys = NSTextField(labelWithString: hint.keys)
      keys.font = font
      keys.textColor = .secondaryLabelColor
      let does = NSTextField(labelWithString: hint.does)
      does.font = font
      does.textColor = .labelColor
      hints.addRow(with: [keys, does])
      hintLabels.append((keys, does))
    }
    // As wide as its words: the stack let the grid be as wide as the frame, and the room to spare went to either
    // column, so what each does was put anywhere in its row, at the preview's right edge on a later opening.
    hints.widthAnchor.constraint(equalToConstant: hints.fittingSize.width).isActive = true

    let stack = NSStackView(views: [top, picture, link, hints])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    stack.setCustomSpacing(10, after: picture)
    stack.setCustomSpacing(6, after: link)
    stack.edgeInsets = NSEdgeInsets(top: Self.padding, left: Self.padding, bottom: Self.padding, right: Self.padding)
    stack.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      picture.widthAnchor.constraint(equalToConstant: size.width),
      picture.heightAnchor.constraint(equalToConstant: size.height),
      link.widthAnchor.constraint(lessThanOrEqualToConstant: size.width),
    ])
    let root = PointerView()
    root.pointerOver = { [weak self] over in self?.pointerOver(over) }
    root.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: root.topAnchor), stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
      stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      root.widthAnchor.constraint(equalToConstant: size.width + 2 * Self.padding),
    ])
    view = root
  }

  @objc private func linkPressed(_ sender: Any?) { clicked(NSApp.currentEvent, in: link) }

  /// The link or the frame was clicked: with Option, the recording's menu, else it opens, as a click on the toolbar's
  /// picture does. ⌘O opens it from the File menu.
  func clicked(_ event: NSEvent?, in view: NSView) {
    if let event, event.modifierFlags.contains(.option) { return showMenu(event, in: view) }
    open()
  }

  /// The recording's menu at the pointer (an Option-click or a right-click), the preview gone once it closes.
  func showMenu(_ event: NSEvent?, in view: NSView) {
    guard let menu = recordingMenu() else { return }
    MenuLook.adopt(menu)
    let point = event.map { view.convert($0.locationInWindow, from: nil) } ?? NSPoint(x: 0, y: view.bounds.midY)
    popUp(menu, point, view)
    menuClosed()
  }

  /// The recording's frame, clicked as the link is: the pointing hand over it, its edge in the theme colour under the
  /// pointer, and darker while it's pressed. A click takes effect as it's let go over the frame.
  final class PictureButton: NSView {
    var clicked: (NSEvent?) -> Void = { _ in }
    var menuAsked: (NSEvent?) -> Void = { _ in }
    private(set) var hovering = false { didSet { if hovering != oldValue { restyle() } } }
    private(set) var isPressed = false { didSet { if isPressed != oldValue { restyle() } } }
    /// Its edge, under the pointer and while pressed.
    let edge = CALayer()
    /// The frame darkened while pressed.
    let shade = CALayer()
    static let edgeWidth: CGFloat = 2
    static let shading: Float = 0.25

    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      for part in [shade, edge] {
        part.cornerRadius = 4
        part.actions = ["opacity": NSNull(), "borderColor": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer?.addSublayer(part)
      }
      shade.backgroundColor = NSColor.black.cgColor
      shade.opacity = 0
      edge.borderWidth = Self.edgeWidth
      edge.opacity = 0
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    override func layout() {
      super.layout()
      shade.frame = bounds
      edge.frame = bounds
    }

    /// The edge's colour: the theme colour, a little lighter under the pointer and darker pressed, as a button's.
    var edgeColor: NSColor { Look.accentFill(hovering: hovering && !isPressed, pressed: isPressed) }

    private func restyle() {
      effectiveAppearance.performAsCurrentDrawingAppearance { edge.borderColor = edgeColor.cgColor }
      edge.opacity = hovering || isPressed ? 1 : 0
      shade.opacity = isPressed ? Self.shading : 0
    }

    override func viewDidChangeEffectiveAppearance() {
      super.viewDidChangeEffectiveAppearance()
      restyle()
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      trackingAreas.forEach(removeTrackingArea)
      addTrackingArea(
        NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func inside(_ event: NSEvent) -> Bool { bounds.contains(convert(event.locationInWindow, from: nil)) }

    /// The button is down after a press on the frame: dragged off, the frame isn't pressed, and let go there, nothing.
    private var down = false

    override func mouseDown(with event: NSEvent) {
      if event.modifierFlags.contains(.control) { return menuAsked(event) }
      if event.modifierFlags.contains(.option) { return clicked(event) }
      down = true
      isPressed = true
    }

    override func mouseDragged(with event: NSEvent) {
      guard down else { return }
      isPressed = inside(event)
    }

    override func mouseUp(with event: NSEvent) {
      guard down else { return }
      down = false
      isPressed = false
      if inside(event) { clicked(event) }
    }

    override func rightMouseDown(with event: NSEvent) { menuAsked(event) }

    override func accessibilityPerformPress() -> Bool {
      clicked(nil)
      return true
    }
  }

  /// A view that says when the pointer is over it.
  final class PointerView: NSView {
    var pointerOver: (Bool) -> Void = { _ in }

    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      trackingAreas.forEach(removeTrackingArea)
      addTrackingArea(
        NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { pointerOver(true) }
    override func mouseExited(with event: NSEvent) { pointerOver(false) }
  }

  /// A link: words in a bright link colour that a click follows, underlined under the pointer, the pointing hand
  /// over them. Up to two lines `wrapWidth` wide, broken after a slash, the end of the second left out where it's
  /// longer still. With no `wrapWidth`, one line, its middle left out where it's too long.
  final class LinkButton: NSButton {
    private var hovering = false { didSet { if hovering != oldValue { restyle() } } }
    /// The width to wrap at, or 0 for one line.
    var wrapWidth: CGFloat = 0 {
      didSet {
        restyle()
        invalidateIntrinsicContentSize()
      }
    }
    static let mostLines = 2

    /// The link's colour: the system's link blue made lighter in the dark and deeper in the light, so it reads
    /// clearly on the preview's background in either.
    static let ink = NSColor(name: "Last recording's link") { appearance in
      appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.45, green: 0.76, blue: 1, alpha: 1) : NSColor(srgbRed: 0, green: 0.36, blue: 0.86, alpha: 1)
    }

    override init(frame: NSRect) {
      super.init(frame: frame)
      isBordered = false
      setButtonType(.momentaryChange)
      lineBreakMode = .byTruncatingMiddle
      alignment = .left
      focusRingType = .exterior
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// The words, as given: what the link shows has a place to break after each slash too (`breakable`), which
    /// `attributedTitle` keeps.
    private var words = ""
    override var title: String {
      get { words }
      set {
        words = newValue
        restyle()
      }
    }
    override var font: NSFont? { didSet { restyle() } }

    /// `text` with a place to break after each slash, so a path wraps between its folders.
    static func breakable(_ text: String) -> String { text.replacingOccurrences(of: "/", with: "/\u{200B}") }

    /// How many lines `text` takes in `font`, `width` wide, broken after its slashes.
    static func lines(_ text: String, font: NSFont, width: CGFloat) -> Int {
      let style = NSMutableParagraphStyle()
      style.lineBreakMode = .byWordWrapping
      let height = NSAttributedString(string: breakable(text), attributes: [.font: font, .paragraphStyle: style])
        .boundingRect(with: NSSize(width: width, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading])
        .height
      let line = NSLayoutManager().defaultLineHeight(for: font)
      return max(1, Int((height / line).rounded()))
    }

    private func restyle() {
      let style = NSMutableParagraphStyle()
      let wraps = wrapWidth > 0
      style.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingMiddle
      var attributes: [NSAttributedString.Key: Any] = [
        .foregroundColor: Self.ink, .font: font ?? NSFont.systemFont(ofSize: 12), .paragraphStyle: style,
      ]
      if hovering { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
      cell?.wraps = wraps
      cell?.truncatesLastVisibleLine = wraps
      lineBreakMode = style.lineBreakMode
      attributedTitle = NSAttributedString(string: wraps ? Self.breakable(words) : words, attributes: attributes)
      invalidateIntrinsicContentSize()
    }

    /// Wrapping, as tall as its lines, two at most, and as wide as the widest.
    override var intrinsicContentSize: NSSize {
      guard wrapWidth > 0, let font else { return super.intrinsicContentSize }
      let line = NSLayoutManager().defaultLineHeight(for: font)
      let drawn = attributedTitle.boundingRect(
        with: NSSize(width: wrapWidth, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading])
      return NSSize(
        width: min(wrapWidth, drawn.width.rounded(.up) + 2),
        height: min(drawn.height, line * CGFloat(Self.mostLines)).rounded(.up))
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      trackingAreas.forEach(removeTrackingArea)
      addTrackingArea(
        NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    /// A right-click or a Control-click: the recording's menu.
    var menuAsked: (NSEvent?) -> Void = { _ in }
    override func rightMouseDown(with event: NSEvent) { menuAsked(event) }
    override func mouseDown(with event: NSEvent) {
      if event.modifierFlags.contains(.control) { return menuAsked(event) }
      super.mouseDown(with: event)
    }
  }
}
