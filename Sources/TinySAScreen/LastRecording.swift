import AppKit
import ImageIO
import TinySAKit

/// The picture that stands for a recording: its busiest frame (`BusiestFrame`), read from the GIF.
enum RecordingPicture {
  /// A picture's pixels (`ThumbnailPicture.Pixels`), as sRGB. Nil where it can't be drawn.
  static func pixels(_ image: CGImage) -> ThumbnailPicture.Pixels? {
    let (width, height) = (image.width, image.height)
    guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return false }
      context.interpolationQuality = .none
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    return drawn ? ThumbnailPicture.Pixels(width: width, height: height, rgba: bytes) : nil
  }

  /// A frame as the busiest is looked for: its graph's pixels where it's the analyzer's screen (`crop`), else the
  /// whole of it, small.
  static func looked(_ image: CGImage, crop: ThumbnailPicture.Crop?) -> BusiestFrame.Small? {
    if let crop, let pixels = pixels(image) { return ThumbnailPicture.graph(of: pixels, crop: crop) }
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

  /// The GIF's busiest frame, whole, which frame it is and of how many. Nil for a file that isn't there or isn't
  /// a picture. The part the small picture shows is found once, in the recording's middle frame, and every frame
  /// is scored by what stands in that part's graph.
  static func busiest(of url: URL) -> (image: CGImage, index: Int, count: Int)? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let count = CGImageSourceGetCount(source)
    guard count > 0 else { return nil }
    let crop = CGImageSourceCreateImageAtIndex(source, count / 2, nil).flatMap(pixels).flatMap(ThumbnailPicture.crop(of:))
    let looked = BusiestFrame.sampled(count)
    var tally = BusiestFrame.Tally()
    var indices: [Int] = []
    for index in looked {
      guard let image = CGImageSourceCreateImageAtIndex(source, index, nil), let small = Self.looked(image, crop: crop)
      else { continue }
      tally.add(small)
      indices.append(index)
    }
    let picked = tally.index.map { indices[$0] } ?? 0
    guard let image = CGImageSourceCreateImageAtIndex(source, picked, nil) else { return nil }
    return (image, picked, count)
  }

  /// The analyzer's screen in a frame: the frame without the caption a GIF has under it. The frame itself where
  /// it's of another shape.
  static func screen(of frame: CGImage) -> CGImage {
    guard let height = ThumbnailPicture.screenHeight(width: frame.width, height: frame.height), height < frame.height
    else { return frame }
    return frame.cropping(to: CGRect(x: 0, y: 0, width: frame.width, height: height)) ?? frame
  }
}

/// The toolbar's picture of the last recording: the graph and the top half of the waterfall of the recording's own
/// frame (`ThumbnailPicture`), three times as wide as tall while the title bar has the room, its corners round as
/// the look's, with a thin edge. Around it there's room for its glow (`ThumbnailGlow`), so the picture's size never
/// changes as it glows. It's made small for the screen's own pixels, at one and at two a point, so a trace stays
/// a sharp line.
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

    /// The look's: `wide` while the title bar has the room (`ToolbarFit.linkWide`), and `small` in macOS 26's look
    /// where it's short of it (`ToolbarFit.linkShort`).
    @MainActor static func current(wide: Bool = true, small: Bool = false) -> Metrics {
      if ToolbarLook.glass { return small ? glassSmall : wide ? glassWide : glass }
      return wide ? ownWide : own
    }
    /// Three to one, as tall as the look's buttons allow: 24 points in the app's own 28-point buttons, 28 in the
    /// system's 36-point segments.
    static let ownWide = Metrics(picture: NSSize(width: 72, height: 24), margin: NSSize(width: 5, height: 2), corner: 5, halo: 3)
    static let glassWide = Metrics(picture: NSSize(width: 84, height: 28), margin: NSSize(width: 5, height: 4), corner: 7, halo: 4.5)
    static let own = Metrics(picture: NSSize(width: 27, height: 18), margin: NSSize(width: 5, height: 2), corner: 4, halo: 3)
    static let glass = Metrics(picture: NSSize(width: 27, height: 18), margin: NSSize(width: 5, height: 4), corner: 5, halo: 4.5)
    /// The system's segments are wider than the app's own buttons, and a segment as wide as the full picture's came
    /// at a wider window than the words GIF did before it. So from that step on the picture is 18 by 12.
    static let glassSmall = Metrics(picture: NSSize(width: 18, height: 12), margin: NSSize(width: 5, height: 4), corner: 3.5, halo: 4)
  }

  /// A frame's part for the picture (`ThumbnailPicture.crop`) made `size` points, for screens of one and of two
  /// pixels a point. Nil for a frame that isn't the analyzer's screen, which is drawn whole instead.
  static func reduced(_ frame: CGImage, to size: NSSize) -> NSImage? {
    guard let pixels = RecordingPicture.pixels(frame), let crop = ThumbnailPicture.crop(of: pixels) else { return nil }
    let image = NSImage(size: size)
    for scale in [1, 2] {
      let (width, height) = (Int(size.width) * scale, Int(size.height) * scale)
      var small = ThumbnailPicture.reduced(pixels, crop: crop, width: width, height: height)
      guard small.width == width, small.height == height, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
      let made = small.rgba.withUnsafeMutableBytes { buffer in
        CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
      }
      guard let made else { return nil }
      let rep = NSBitmapImageRep(cgImage: made)
      rep.size = size
      image.addRepresentation(rep)
    }
    return image
  }

  /// The picture of `frame` (a dark blank until the recording's frame is read), `dimmed` while the recording is being
  /// opened, its border glowing at `glow` (0 to 1) in `accent`. `reduced`: the frame's part already made small for
  /// this size (`reduced(_:to:)`), which a button keeps while it glows.
  static func image(
    frame: CGImage?, reduced given: NSImage? = nil, glow: CGFloat = 0, accent: NSColor = .controlAccentColor,
    dimmed: Bool = false, metrics givenMetrics: Metrics? = nil
  ) -> NSImage {
    let metrics = givenMetrics ?? .current()
    let small = given ?? frame.flatMap { reduced($0, to: metrics.picture) }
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
      if let small {
        // Made for this size: its pixels are the screen's.
        NSGraphicsContext.current?.imageInterpolation = .none
        small.draw(in: place, from: .zero, operation: .sourceOver, fraction: dimmed ? 0.4 : 1)
      } else if let frame {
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
      resized()
    }
  }

  /// Its picture three times as wide as tall, while the title bar has the room (`ToolbarFit.linkWide`).
  var wide = true {
    didSet {
      guard wide != oldValue else { return }
      resized()
    }
  }

  /// While the toolbar measures its steps: the button takes each size asked, a blank of that size standing in for its
  /// picture, and is drawn once, as measuring ends. Measuring switches it between sizes for every step, and the
  /// picture made again at each size kept the main thread over a second a fit (1.8.0: the app hung recording in a
  /// narrow window in Liquid Glass).
  var measuring = false {
    didSet {
      guard !measuring, oldValue, drawDue else { return }
      drawDue = false
      redraw()
    }
  }
  private var drawDue = false
  /// How many times its picture was made small: for tests.
  private(set) var picturesMade = 0

  private func resized() {
    if measuring {
      drawDue = true
      if case .busy = shows {} else { image = Self.blank(metrics) }
    } else {
      redraw()
    }
    invalidateIntrinsicContentSize()
  }

  private static var blanks: [String: NSImage] = [:]
  /// A blank as large as the picture at `metrics`, laid out as the picture is: by its alignment rectangle.
  private static func blank(_ metrics: RecordingThumbnail.Metrics) -> NSImage {
    let key = "\(metrics.canvas) \(metrics.place)"
    if let made = blanks[key] { return made }
    let image = NSImage(size: metrics.canvas)
    image.alignmentRect = metrics.place
    blanks[key] = image
    return image
  }

  /// The recording's frame, once read (`RecordingPicture`).
  var picture: CGImage? {
    didSet { if picture !== oldValue { redraw() } }
  }

  /// The size its picture has now.
  var metrics: RecordingThumbnail.Metrics { .current(wide: wide, small: small) }

  /// The frame's part made small for the size it has now, kept while the picture and the size stay: the glow
  /// draws the button thirty times a second.
  private var reducedKept: (frame: CGImage, size: NSSize, image: NSImage?)?
  private func reducedPicture() -> NSImage? {
    guard let picture else { return nil }
    let size = metrics.picture
    if let kept = reducedKept, kept.frame === picture, kept.size == size { return kept.image }
    let image = RecordingThumbnail.reduced(picture, to: size)
    picturesMade += 1
    reducedKept = (picture, size, image)
    return image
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
        frame: picture, reduced: reducedPicture(), glow: glowLevel, accent: accent, dimmed: shows == .opening,
        metrics: metrics)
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
    return NSSize(width: metrics.canvas.width, height: ToolbarLook.height)
  }

  override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }

  // MARK: Its menu

  /// The menu an Option-click or a right-click shows, made as it's asked for.
  var alternateMenu: (() -> NSMenu?)?

  override func mouseDown(with event: NSEvent) {
    endAttention()
    pressBegan?()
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
    pressBegan?()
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

  /// The colour it glows in: the theme colour (`ThemeColor`), as its appearance has it.
  private var accent: NSColor {
    var accent = NSColor.controlAccentColor
    effectiveAppearance.performAsCurrentDrawingAppearance {
      accent = ThemeColor.color.usingColorSpace(.sRGB) ?? accent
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
    case openInViewer, showInFinder, separator, copyFileName, copyFullPath, copyAnimatedGIF
  }

  /// The menu's items, in order.
  static let items: [Item] = [
    .openInViewer, .showInFinder, .separator, .copyFileName, .copyFullPath, .separator, .copyAnimatedGIF,
  ]

  /// An item's title. The first names the app a click opens the recording in (`LastRecordingOpener.viewer`), as the
  /// tooltip's last line does: "Open in Chrome" where that's the browser the Mac opens it with, "Open in Safari"
  /// where it's Safari.
  static func title(_ item: Item, viewer: String) -> String {
    switch item {
    case .openInViewer: "Open in \(viewer)"
    case .showInFinder: "Show in Finder"
    case .copyFileName: "Copy File Name"
    case .copyFullPath: "Copy Full Path"
    case .copyAnimatedGIF: "Copy Animated GIF"
    case .separator: ""
    }
  }

  /// An app's name as the menu says it: its file's name with no ".app", and Chrome for Google Chrome.
  static func name(ofApp url: URL) -> String {
    let name = url.deletingPathExtension().lastPathComponent
    return name == "Google Chrome" ? "Chrome" : name
  }

  /// The menu itself: `items` in order, each sending `action(item)` to `target`. With no app known for the recording
  /// the first says Open, and the Mac decides.
  @MainActor
  static func menu(viewer: String?, target: AnyObject?, action: (Item) -> Selector) -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for item in items {
      guard item != .separator else {
        menu.addItem(.separator())
        continue
      }
      let words = item == .openInViewer && viewer == nil ? "Open" : title(item, viewer: viewer ?? "")
      let entry = NSMenuItem(title: words, action: action(item), keyEquivalent: "")
      entry.target = target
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
