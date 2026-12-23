import AppKit
import SwiftUI
import TinySAKit

/// What the About box says: the app's version, build and copyright from its Info.plist, and where its links go.
struct AboutInfo: Equatable {
  var version: String?
  var build: String?
  var copyright: String?

  /// The app's own, from its bundle. A debug build run bare has no Info.plist, so it reads the repository's VERSION
  /// and Resources/Info.plist instead, with no build.
  static var app: AboutInfo {
    let info = Bundle.main.infoDictionary
    if let version = info?["CFBundleShortVersionString"] as? String, !version.isEmpty {
      return AboutInfo(
        version: version, build: info?["CFBundleVersion"] as? String,
        copyright: info?["NSHumanReadableCopyright"] as? String)
    }
    #if DEBUG
      let version = (try? String(contentsOf: AboutBox.repository.appendingPathComponent("VERSION"), encoding: .utf8))?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let plist = (try? Data(contentsOf: AboutBox.repository.appendingPathComponent("Resources/Info.plist")))
        .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
      return AboutInfo(version: version, build: nil, copyright: plist?["NSHumanReadableCopyright"] as? String)
    #else
      return AboutInfo(version: nil, build: nil, copyright: nil)
    #endif
  }

  /// "Version 1.8.0 (907)", the build left out where there's none.
  var versionLine: String {
    guard let version, !version.isEmpty else { return "Version (built from source)" }
    guard let build, !build.isEmpty else { return "Version \(version)" }
    return "Version \(version) (\(build))"
  }

  /// This version's release notes on GitHub, or the list of releases with no version.
  func whatsNew(repository: URL) -> URL {
    guard let version, !version.isEmpty else { return repository.appendingPathComponent("releases") }
    return repository.appendingPathComponent("releases/tag/v\(version)")
  }

  /// The guide to every menu, key and setting, what the README calls the app's help.
  static func help(repository: URL) -> URL { repository.appendingPathComponent("blob/main/docs/GUIDE.md") }

  /// The tinySA makers' own site.
  static let makers = URL(string: "https://tinysa.org")!
}

/// tinySA Screen › About tinySA Screen: the aurora art across the top, always dark, with the app's icon, name and
/// tagline on it, and under it the version, the links and the fine print in the window's look (Settings ›
/// Appearance › Theme).
struct AboutBox: View {
  var info: AboutInfo
  var open: (URL) -> Void

  static let width: CGFloat = 460
  static let artHeight: CGFloat = 200
  static let iconSize: CGFloat = 58
  static let margin: CGFloat = 22

  /// The fine print: dimmer than a value, and still 4.5 to 1 against the window in either appearance.
  static let fine = Look.ink(0.55, dark: 0.5)

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      art
      VStack(alignment: .leading, spacing: 0) {
        Text(info.versionLine)
          .font(.system(size: 11.5))
          .foregroundStyle(Color(nsColor: Look.secondary))
          .textSelection(.enabled)
        HStack(spacing: 16) {
          AboutLink(title: "GitHub", size: 12, tip: "The app's source, issues and releases on GitHub.") {
            open(AppDelegate.repository)
          }
          AboutLink(title: "Help", size: 12, tip: "The guide to every menu, key and setting.") {
            open(AboutInfo.help(repository: AppDelegate.repository))
          }
          AboutLink(title: "What's New", size: 12, tip: whatsNewTip) {
            open(info.whatsNew(repository: AppDelegate.repository))
          }
        }
        .padding(.top, 12)
        .padding(.bottom, 12)
        VStack(alignment: .leading, spacing: 5) {
          HStack(spacing: 0) {
            Text("Not affiliated with or endorsed by the makers of the tinySA (")
            AboutLink(title: "tinysa.org", size: 10.5, tip: "The tinySA makers' own website.") {
              open(AboutInfo.makers)
            }
            Text(").")
          }
          if let copyright = info.copyright {
            Text(copyright)
          }
        }
        .font(.system(size: 10.5))
        .foregroundStyle(Color(nsColor: Self.fine))
      }
      .padding(.top, 14)
      .padding(.horizontal, Self.margin)
      .padding(.bottom, 20)
    }
    .frame(width: Self.width, alignment: .leading)
    .background(Color(nsColor: Look.window))
    .fixedSize()
  }

  private var whatsNewTip: String {
    guard let version = info.version, !version.isEmpty else { return "The release notes of every version." }
    return "What's new in \(version)."
  }

  /// The art, cropped to the box's width, darker towards its bottom, with the icon at its lower left and the name
  /// and tagline beside it. Dark whatever the window's look.
  private var art: some View {
    ZStack(alignment: .bottomLeading) {
      Group {
        if let picture = Self.artPicture {
          Image(nsImage: picture)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fill)
        } else {
          Color.black
        }
      }
      .frame(width: Self.width, height: Self.artHeight)
      .clipped()
      .accessibilityHidden(true)
      LinearGradient(
        stops: [
          .init(color: Color(.sRGB, red: 0, green: 0, blue: 0, opacity: 0), location: 0.35),
          .init(color: Color(.sRGB, red: 10 / 255, green: 12 / 255, blue: 18 / 255, opacity: 0.92), location: 1),
        ],
        startPoint: .top, endPoint: .bottom
      )
      .frame(width: Self.width, height: Self.artHeight)
      .accessibilityHidden(true)
      HStack(spacing: 14) {
        Image(nsImage: Self.icon)
          .resizable()
          .interpolation(.high)
          .frame(width: Self.iconSize, height: Self.iconSize)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(Edition.name)
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(.white)
          Text(TitleBar.tagline)
            .font(.system(size: 13))
            .foregroundStyle(Color(.sRGB, red: 0xdf / 255, green: 0xe8 / 255, blue: 1, opacity: 1))
        }
        .accessibilityElement(children: .combine)
      }
      .padding(.leading, Self.margin)
      .padding(.bottom, 14)
    }
    .frame(width: Self.width, height: Self.artHeight)
    .environment(\.colorScheme, .dark)
  }

  // MARK: Pictures

  #if DEBUG
    /// The repository, for a debug build run bare, which has no Resources of its own.
    static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
  #endif

  /// A file of the app's Resources, or in a debug build run bare the repository's.
  static func resource(_ name: String, _ type: String) -> URL? {
    if let own = Bundle.main.url(forResource: name, withExtension: type) { return own }
    #if DEBUG
      let file = repository.appendingPathComponent("Resources/\(name).\(type)")
      return FileManager.default.fileExists(atPath: file.path) ? file : nil
    #else
      return nil
    #endif
  }

  /// The aurora (Resources/AboutArt.jpg, twice the art's size in points), read once.
  static let artPicture: NSImage? = resource("AboutArt", "jpg").flatMap(NSImage.init(contentsOf:))

  /// The app's icon: the app's own, or the repository's picture of it in a debug build run bare, whose own icon is a
  /// program's.
  static var icon: NSImage {
    if resource("AppIcon", "icns") == nil, let picture = resource(Edition.current.icon, "png").flatMap(NSImage.init(contentsOf:)) {
      return picture
    }
    return NSApp.applicationIconImage ?? NSImage()
  }
}

/// A link of the About box: words in the app's link colour that a click follows, underlined under the pointer, the
/// pointing hand over them, dimmed while pressed. An AppKit button, each link a view of its own with its own tooltip,
/// so the tooltip follows the pointer from link to link: SwiftUI's `help` left the first link's tooltip up after the
/// pointer had moved on to another, its tooltips' areas made again each time a link's underline changed.
private struct AboutLink: NSViewRepresentable {
  var title: String
  var size: CGFloat
  var tip: String
  var action: () -> Void

  func makeNSView(context: Context) -> Button { Button() }

  func updateNSView(_ button: Button, context: Context) {
    button.followed = action
    button.style(title, size: size)
    if button.toolTip != tip { button.toolTip = tip }
  }

  final class Button: NSButton {
    var followed: () -> Void = {}
    private var words = ""
    private var size: CGFloat = 12
    /// Under the pointer. It changes only the drawing, never the title or the layout, so nothing about the link's
    /// areas changes as the pointer comes and goes: restyling the title on each enter and exit made a quick move from
    /// one link to the next miss an enter or leave a tooltip up.
    private var hovering = false {
      didSet { if hovering != oldValue { needsDisplay = true } }
    }

    /// Whether the link draws its underline: under the pointer.
    @objc var underlined: Bool { hovering }

    init() {
      super.init(frame: .zero)
      isBordered = false
      setButtonType(.momentaryChange)  // pressed, it shows its alternate title: the words dimmed
      focusRingType = .exterior
      target = self
      action = #selector(follow)
      setAccessibilityRole(.link)
      setContentHuggingPriority(.required, for: .horizontal)
      setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    @objc private func follow() { followed() }

    func style(_ words: String, size: CGFloat) {
      guard words != self.words || size != self.size else { return }
      (self.words, self.size) = (words, size)
      restyle()
    }

    private func restyle() {
      func styled(dimmed: Bool) -> NSAttributedString {
        var attributes: [NSAttributedString.Key: Any] = [
          .font: NSFont.systemFont(ofSize: size),
          .foregroundColor: RecordingPreviewController.LinkButton.ink.withAlphaComponent(dimmed ? 0.55 : 1),
        ]
        return NSAttributedString(string: words, attributes: attributes)
      }
      attributedTitle = styled(dimmed: false)
      attributedAlternateTitle = styled(dimmed: true)
      invalidateIntrinsicContentSize()
      needsDisplay = true
    }

    /// As big as its words, with none of a button's room around them, so a link reads as the words around it.
    override var intrinsicContentSize: NSSize {
      let size = attributedTitle.size()
      return NSSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
    }

    /// The words, dimmed while pressed and underlined under the pointer.
    override func draw(_ dirtyRect: NSRect) {
      let words = NSMutableAttributedString(attributedString: isHighlighted ? attributedAlternateTitle : attributedTitle)
      if hovering {
        words.addAttribute(
          .underlineStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: 0, length: words.length))
      }
      words.draw(at: NSPoint(x: 0, y: (bounds.height - words.size().height) / 2))
    }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 3, yRadius: 3).fill() }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    /// The button's own area for the pointer's underline. Only it is replaced: AppKit keeps the tooltip's area on the
    /// same view, and removing every area took the tooltip away.
    private var pointerArea: NSTrackingArea?

    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      if let pointerArea { removeTrackingArea(pointerArea) }
      let area = NSTrackingArea(
        rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
      addTrackingArea(area)
      pointerArea = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
  }
}

/// The About window: one at a time, made as it's first asked for, with a close button alone, not resizable, opening
/// in the middle of the screen the main window is on. ⌘W and Escape close it.
@MainActor
final class AboutWindow: NSObject, NSWindowDelegate {
  static let shared = AboutWindow()
  private(set) var window: NSWindow?

  /// The window, closed by Escape as by its close button.
  final class Panel: ThemedWindow {
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
  }

  /// Shows the window over `screen` (the main window's), or brings it in front where it's open.
  func show(over screen: NSScreen?) {
    let window = make(over: screen)
    #if DEBUG
      if Showcase.aboutAsked { return }  // the pictures: drawn, never shown
    #endif
    window.makeKeyAndOrderFront(nil)
  }

  /// The window, made when first asked for, not yet shown.
  func make(over screen: NSScreen?) -> NSWindow {
    if let window { return window }
    let content = NSHostingView(
      rootView: AboutBox(info: .app) { url in
        NSWorkspace.shared.open(url)
      })
    let window = Panel(
      contentRect: NSRect(origin: .zero, size: content.fittingSize), styleMask: [.titled, .closable],
      backing: .buffered, defer: false)
    window.contentView = content
    window.title = "About \(Edition.name)"  // for the Window menu and VoiceOver: the bar shows none
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.backgroundColor = Look.window
    window.standardWindowButton(.miniaturizeButton)?.isHidden = true
    window.standardWindowButton(.zoomButton)?.isHidden = true
    window.isReleasedWhenClosed = false
    window.tabbingMode = .disallowed
    window.collectionBehavior.insert(.fullScreenNone)
    if let visible = (screen ?? NSScreen.main)?.visibleFrame {
      window.setFrameOrigin(Self.centred(window.frame.size, in: visible))
    } else {
      window.center()
    }
    window.delegate = self
    self.window = window
    return window
  }

  /// Where a window `size` big goes to sit in the middle of `visible`, a screen's room for windows, on whole points.
  nonisolated static func centred(_ size: NSSize, in visible: NSRect) -> NSPoint {
    NSPoint(x: (visible.midX - size.width / 2).rounded(), y: (visible.midY - size.height / 2).rounded())
  }

  func windowWillClose(_ notification: Notification) {
    window = nil
  }
}
