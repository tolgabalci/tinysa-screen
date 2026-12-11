import AppKit
import ImageIO
import TinySAKit

/// The picture that stands for a recording: its busiest frame (`BusiestFrame`), read from the GIF.
enum RecordingPicture {
  /// A frame of a GIF looked at small: 48 by 32, its pixels' brightness.
  static func small(_ source: CGImageSource, at index: Int) -> BusiestFrame.Small? {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 96,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { return nil }
    return small(image)
  }

  static func small(_ image: CGImage, width: Int = 48, height: Int = 32) -> BusiestFrame.Small? {
    var levels = [UInt8](repeating: 0, count: width * height)
    let drawn = levels.withUnsafeMutableBytes { bytes -> Bool in
      guard
        let context = CGContext(
          data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      context.interpolationQuality = .low
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    return drawn ? BusiestFrame.Small(width: width, height: height, levels: levels) : nil
  }

  /// The GIF's busiest frame, whole, and which frame it is. Nil for a file that isn't there or isn't a picture.
  static func busiest(of url: URL) -> (image: CGImage, index: Int)? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let count = CGImageSourceGetCount(source)
    guard count > 0 else { return nil }
    let looked = BusiestFrame.sampled(count)
    let frames = looked.compactMap { index in small(source, at: index).map { (index, $0) } }
    let picked = BusiestFrame.index(frames.map(\.1)).map { frames[$0].0 } ?? 0
    guard let image = CGImageSourceCreateImageAtIndex(source, picked, nil) else { return nil }
    return (image, picked)
  }
}

/// The toolbar's picture of the last recording: the recording's own frame, small, its corners round as the look's,
/// with a thin edge. Around it there's room for its glow (`ThumbnailGlow`), so the picture's size never changes as it
/// glows. It's drawn from the whole frame each time it's shown, so it's as sharp as the screen is.
@MainActor
enum RecordingThumbnail {
  /// The picture's size, the room around it for the glow, and its corners: a little more room in macOS 26's look,
  /// whose segments are taller than the app's own buttons.
  struct Metrics: Equatable {
    var picture: NSSize
    var margin: NSSize
    var corner: CGFloat
    /// How far the glow's halo spreads at its fullest.
    var halo: CGFloat

    var canvas: NSSize { NSSize(width: picture.width + 2 * margin.width, height: picture.height + 2 * margin.height) }

    /// Where the picture is in the canvas: what a segment of macOS 26's look lays out by (the image's alignment
    /// rectangle), so the glow's room lies over the segment's own padding and takes no width.
    var place: NSRect { NSRect(origin: NSPoint(x: margin.width, y: margin.height), size: picture) }

    /// The look's, `small` in macOS 26's look where the title bar is short of room (`ToolbarFit.linkShort`).
    @MainActor static func current(small: Bool = false) -> Metrics { ToolbarLook.glass ? (small ? glassSmall : glass) : own }
    static let own = Metrics(picture: NSSize(width: 27, height: 18), margin: NSSize(width: 5, height: 2), corner: 4, halo: 3)
    static let glass = Metrics(picture: NSSize(width: 27, height: 18), margin: NSSize(width: 5, height: 4), corner: 5, halo: 4.5)
    /// The system's segments are wider than the app's own buttons, and a segment as wide as the full picture's came
    /// at a wider window than the words GIF did before it. So from that step on the picture is 18 by 12.
    static let glassSmall = Metrics(picture: NSSize(width: 18, height: 12), margin: NSSize(width: 5, height: 4), corner: 3.5, halo: 4)
  }

  /// The picture of `frame` (a dark blank until the recording's frame is read), `dimmed` while the recording is being
  /// opened, its border glowing at `glow` (0 to 1) in `accent`.
  static func image(
    frame: CGImage?, glow: CGFloat = 0, accent: NSColor = .controlAccentColor, dimmed: Bool = false,
    metrics given: Metrics? = nil
  ) -> NSImage {
    let metrics = given ?? .current()
    let image = NSImage(size: metrics.canvas, flipped: false) { canvas in
      let place = canvas.insetBy(dx: metrics.margin.width, dy: metrics.margin.height)
      let shape = NSBezierPath(roundedRect: place.insetBy(dx: 0.5, dy: 0.5), xRadius: metrics.corner, yRadius: metrics.corner)
      let level = min(max(glow, 0), 1)
      // The glow under the picture: a ring of the accent with its halo, twice for a light's brightness.
      if level > 0 {
        for _ in 0..<2 {
          NSGraphicsContext.saveGraphicsState()
          let halo = NSShadow()
          halo.shadowOffset = .zero
          halo.shadowBlurRadius = metrics.halo * level
          halo.shadowColor = accent.withAlphaComponent(0.9 * level)
          halo.set()
          accent.withAlphaComponent(level).setStroke()
          shape.lineWidth = 1 + level
          shape.stroke()
          NSGraphicsContext.restoreGraphicsState()
        }
      }
      // The recording's frame, filling the picture's shape from its middle.
      NSGraphicsContext.saveGraphicsState()
      shape.addClip()
      NSColor.black.setFill()
      place.fill()
      if let frame {
        NSGraphicsContext.current?.imageInterpolation = .high
        let (w, h) = (CGFloat(frame.width), CGFloat(frame.height))
        let scale = max(place.width / w, place.height / h)
        let drawn = NSRect(
          x: place.midX - w * scale / 2, y: place.midY - h * scale / 2, width: w * scale, height: h * scale)
        NSImage(cgImage: frame, size: NSSize(width: w, height: h)).draw(
          in: drawn, from: .zero, operation: .sourceOver, fraction: dimmed ? 0.4 : 1)
      }
      NSGraphicsContext.restoreGraphicsState()
      // Its edge: thin and quiet, the accent and wider as it glows.
      let edge = NSColor.labelColor.withAlphaComponent(dimmed ? 0.25 : 0.5)
      (level > 0 ? LastRecordingButton.mixed(edge, accent, level) : edge).setStroke()
      shape.lineWidth = 1 + level
      shape.stroke()
      return true
    }
    image.isTemplate = false
    image.alignmentRect = metrics.place
    return image
  }
}

/// The glow of Last recording's border as a recording is made: brighter and bigger, dimmer, brighter, dimmer, and
/// then as it was. Two breaths of 2.5 seconds, eased in and out: 5 seconds. With Reduce Motion on nothing pulses:
/// one slow glow up, held, and a fade, in the same 5 seconds.
enum ThumbnailGlow {
  static let breath: TimeInterval = 2.5
  static let breaths = 2
  /// With Reduce Motion: up, held, and away.
  static let still: (up: TimeInterval, held: TimeInterval, away: TimeInterval) = (1.5, 2, 1.5)

  static func duration(reducedMotion: Bool) -> TimeInterval {
    reducedMotion ? still.up + still.held + still.away : breath * Double(breaths)
  }

  /// The glow's level, 0 to 1, `seconds` after it began: 0 before it and once it's over.
  static func level(at seconds: TimeInterval, reducedMotion: Bool) -> CGFloat {
    guard seconds > 0, seconds < duration(reducedMotion: reducedMotion) else { return 0 }
    /// From 0 to 1 as `x` goes from 0 to 1, slow at both ends.
    func eased(_ x: Double) -> Double { (1 - cos(.pi * min(max(x, 0), 1))) / 2 }
    if reducedMotion {
      if seconds < still.up { return CGFloat(eased(seconds / still.up)) }
      if seconds < still.up + still.held { return 1 }
      return CGFloat(eased(1 - (seconds - still.up - still.held) / still.away))
    }
    let phase = seconds.truncatingRemainder(dividingBy: breath) / breath
    return CGFloat(eased(phase < 0.5 ? phase * 2 : (1 - phase) * 2))
  }
}

/// The toolbar's Last recording: a small picture of the recording itself, a button in Replay and Record's group in
/// both looks (a segment of their platter in macOS 26's). A click opens the recording. An Option-click or a
/// right-click shows its menu (`alternateMenu`). As a recording is made its border glows for 5 seconds
/// (`ThumbnailGlow`), and a press ends the glow. While a GIF is being made it's the words that say so, dimmed, and
/// while the recording is being opened its picture is dimmed. Either way it takes no press then.
final class LastRecordingButton: ToolbarButton {
  /// What it shows.
  enum Shows: Equatable {
    /// The recording's picture: a button.
    case picture
    /// The same, dimmed, while the recording opens.
    case opening
    /// A GIF in the making: these words, dimmed.
    case busy(String)
  }

  override init(frame: NSRect) {
    super.init(frame: frame)
    title = "Last recording"
    font = ToolbarLook.font
    imagePosition = .imageOnly
    redraw()
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  var shows = Shows.picture {
    didSet {
      guard shows != oldValue else { return }
      if shows != .picture { endAttention() }
      redraw()
    }
  }

  /// Its picture smaller: in macOS 26's look where the title bar is short of room (`RecordingThumbnail.Metrics`).
  var small = false {
    didSet {
      guard small != oldValue else { return }
      redraw()
      invalidateIntrinsicContentSize()
    }
  }

  /// The recording's frame, once read (`RecordingPicture`).
  var picture: CGImage? {
    didSet { if picture !== oldValue { redraw() } }
  }

  /// The button as `shows` has it.
  private func redraw() {
    switch shows {
    case .busy(let words):
      isEnabled = false
      if title != words { title = words }
      if imagePosition != .noImage { imagePosition = .noImage }
    case .picture, .opening:
      isEnabled = shows == .picture
      if title != "Last recording" { title = "Last recording" }
      let image = RecordingThumbnail.image(
        frame: picture, glow: glowLevel, accent: accent, dimmed: shows == .opening, metrics: .current(small: small))
      image.accessibilityDescription = accessibilityLabel()
      self.image = image
      if imagePosition != .imageOnly { imagePosition = .imageOnly }
    }
    needsDisplay = true
    window?.invalidateCursorRects(for: self)
  }

  /// As wide as its picture with the glow's room, whatever the title bar's room: it has nothing to shorten.
  override var intrinsicContentSize: NSSize {
    guard imagePosition == .imageOnly else { return super.intrinsicContentSize }
    return NSSize(width: RecordingThumbnail.Metrics.current(small: small).canvas.width, height: ToolbarLook.height)
  }

  override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }

  // MARK: Its menu

  /// The menu an Option-click or a right-click shows, made as it's asked for.
  var alternateMenu: (() -> NSMenu?)?

  override func mouseDown(with event: NSEvent) {
    endAttention()
    if event.modifierFlags.contains(.option), isEnabled, let menu = alternateMenu?() {
      MenuLook.adopt(menu)
      menu.popUp(positioning: nil, at: NSPoint(x: 0, y: isFlipped ? bounds.height + 4 : -4), in: self)
      return
    }
    super.mouseDown(with: event)
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    guard isEnabled, let menu = alternateMenu?() else { return nil }
    endAttention()
    MenuLook.adopt(menu)
    return menu
  }

  override func sendAction(_ action: Selector?, to target: Any?) -> Bool {
    endAttention()
    return super.sendAction(action, to: target)
  }

  // MARK: Its glow

  /// The time, and whether the Mac reduces motion: tests give their own.
  var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
  var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  private var began: TimeInterval?
  private var still = false
  private var ticker: Timer?
  /// Whether its border glows now, and how much (0 to 1).
  var glowing: Bool { began != nil }
  private(set) var glowLevel: CGFloat = 0

  /// The accent it glows in, as its appearance has it: the Mac's in macOS 26's look, the app's in its own.
  private var accent: NSColor {
    var accent = NSColor.controlAccentColor
    effectiveAppearance.performAsCurrentDrawingAppearance {
      accent = (ToolbarLook.glass ? NSColor.controlAccentColor : Look.accent).usingColorSpace(.sRGB) ?? accent
    }
    return accent
  }

  /// Its border glows: two breaths in 5 seconds, then it's as it was (`ThumbnailGlow`). One under way starts over.
  /// Only while it shows the recording's picture.
  func drawAttention() {
    guard shows == .picture else { return }
    ticker?.invalidate()
    began = uptime()
    still = reducesMotion()
    let ticker = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.glowOn() }
    }
    RunLoop.main.add(ticker, forMode: .common)  // through a menu's or a resize's own loop too
    self.ticker = ticker
    glowOn()
  }

  /// The glow as it is at this moment, or over.
  func glowOn() {
    guard let began else { return }
    let seconds = uptime() - began
    guard seconds < ThumbnailGlow.duration(reducedMotion: still) else { return endAttention() }
    show(glow: ThumbnailGlow.level(at: seconds, reducedMotion: still))
  }

  /// The glow ended, the button as it was: it ran its time, or the button was pressed.
  func endAttention() {
    ticker?.invalidate()
    ticker = nil
    began = nil
    if glowLevel != 0 { show(glow: 0) }
  }

  /// The button at a level of the glow (0: none).
  func show(glow level: CGFloat) {
    glowLevel = level
    if case .busy = shows { return }
    redraw()
  }

  /// A colour between two, `fraction` of the way to the second, in sRGB.
  static func mixed(_ a: NSColor, _ b: NSColor, _ fraction: CGFloat) -> NSColor {
    guard let from = a.usingColorSpace(.sRGB), let to = b.usingColorSpace(.sRGB) else { return a }
    let f = min(max(fraction, 0), 1)
    func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * f }
    return NSColor(
      srgbRed: mix(from.redComponent, to.redComponent), green: mix(from.greenComponent, to.greenComponent),
      blue: mix(from.blueComponent, to.blueComponent), alpha: mix(from.alphaComponent, to.alphaComponent))
  }
}

/// Last recording's menu, on an Option-click or a right-click: what else to do with the recording.
enum RecordingMenu {
  enum Item: Equatable {
    case openInBrowser, showInFinder, separator, copyFileName, copyFullPath, copyAnimatedGIF
  }

  /// The menu's items, in order.
  static let items: [Item] = [
    .openInBrowser, .showInFinder, .separator, .copyFileName, .copyFullPath, .separator, .copyAnimatedGIF,
  ]

  /// An item's title. Open in Chrome names the browser the recording opens in: Chrome where it's installed, else the
  /// Mac's browser ("Open in Safari").
  static func title(_ item: Item, browser: String) -> String {
    switch item {
    case .openInBrowser: "Open in \(browser)"
    case .showInFinder: "Show in Finder"
    case .copyFileName: "Copy File Name"
    case .copyFullPath: "Copy Full Path"
    case .copyAnimatedGIF: "Copy Animated GIF"
    case .separator: ""
    }
  }

  /// The browser Open in… opens the recording in, and its name: Chrome where it's installed, else the app the Mac
  /// opens web pages with. Nil with no browser at all.
  static func browser(
    chrome: URL? = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome"),
    fallback: URL? = URL(string: "https://github.com").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
  ) -> (app: URL, name: String)? {
    if let chrome { return (chrome, "Chrome") }
    guard let fallback else { return nil }
    return (fallback, name(ofApp: fallback))
  }

  /// An app's name as the menu says it: its file's name with no ".app", and Chrome for Google Chrome.
  static func name(ofApp url: URL) -> String {
    let name = url.deletingPathExtension().lastPathComponent
    return name == "Google Chrome" ? "Chrome" : name
  }

  /// The menu itself: `items` in order, each sending `action(item)` to `target`. Open in… is dimmed with no browser.
  @MainActor
  static func menu(browser: String?, target: AnyObject?, action: (Item) -> Selector) -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for item in items {
      guard item != .separator else {
        menu.addItem(.separator())
        continue
      }
      let entry = NSMenuItem(title: title(item, browser: browser ?? "Browser"), action: action(item), keyEquivalent: "")
      entry.target = target
      entry.isEnabled = item != .openInBrowser || browser != nil
      menu.addItem(entry)
    }
    return menu
  }

  /// The GIF on a pasteboard as a file and as GIF data, so it pastes animated where an app takes either.
  static func copyAnimated(_ url: URL, data: Data, to pasteboard: NSPasteboard = .general) {
    let item = NSPasteboardItem()
    item.setString(url.absoluteString, forType: .fileURL)
    item.setData(data, forType: NSPasteboard.PasteboardType("com.compuserve.gif"))
    pasteboard.clearContents()
    pasteboard.writeObjects([item])
  }
}
