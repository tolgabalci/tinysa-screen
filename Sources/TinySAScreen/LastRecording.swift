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
    if let crop, let pixels = pixels(image)?.readable { return ThumbnailPicture.graph(of: pixels, crop: crop) }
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
  /// a picture.
  static func busiest(of url: URL) -> (image: CGImage, index: Int, count: Int)? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let looked = looked(source) else { return nil }
    let picked = looked.tally.index.map { looked.indices[$0] } ?? 0
    guard let image = CGImageSourceCreateImageAtIndex(source, picked, nil) else { return nil }
    return (image, picked, looked.count)
  }

  /// The frames of a GIF as the busiest is looked for, which of them they are and how many it has. The part the
  /// small picture shows is found once, in the recording's middle frame, and every frame is scored by what stands
  /// in that part's graph and where its labels are. Nil for a GIF of no frames.
  static func looked(_ source: CGImageSource) -> (tally: BusiestFrame.Tally, indices: [Int], count: Int)? {
    let count = CGImageSourceGetCount(source)
    guard count > 0 else { return nil }
    let crop = CGImageSourceCreateImageAtIndex(source, count / 2, nil).flatMap(pixels).map(\.readable).flatMap(ThumbnailPicture.crop(of:))
    var tally = BusiestFrame.Tally()
    var indices: [Int] = []
    for index in BusiestFrame.sampled(count) {
      guard let image = CGImageSourceCreateImageAtIndex(source, index, nil), let small = Self.looked(image, crop: crop)
      else { continue }
      tally.add(small)
      indices.append(index)
    }
    return (tally, indices, count)
  }

  /// A frame made ready for the small picture: its pixels, the part the picture shows, and the peaks' labels in it,
  /// found once (`ThumbnailPicture.labels`), whatever sizes it's made small for.
  struct Prepared: @unchecked Sendable {
    let pixels: ThumbnailPicture.Pixels
    let crop: ThumbnailPicture.Crop
    let labels: ThumbnailPicture.Labels
  }

  /// `frame` made ready for the small picture. Nil for a frame that isn't the analyzer's screen.
  static func prepared(_ frame: CGImage) -> Prepared? {
    guard let pixels = pixels(frame)?.readable, let crop = ThumbnailPicture.crop(of: pixels) else { return nil }
    return Prepared(pixels: pixels, crop: crop, labels: ThumbnailPicture.labels(in: pixels, crop: crop))
  }

  /// A recording read for Last recording, all of it off the main thread: the frame that stands for it, decoded (a
  /// GIF's frame is made from the frames before it, and the 1039th of a recording of ten minutes took 2.6 s to
  /// draw the first time, on the main thread, as the picture was made small: 1.8.0), which frame it is and of how
  /// many, that frame small for each size asked (by `RecordingThumbnail.key`), and when the recording was made.
  struct Read: @unchecked Sendable {
    let url: URL
    let frame: CGImage
    let index: Int
    let count: Int
    let prepared: Prepared?
    let small: [String: NSImage]
    let recorded: (start: Date, end: Date)?
  }

  /// `url` read for Last recording, its frame made small for `sizes`. Nil for a file that isn't there or isn't a
  /// picture. Never on the main thread.
  static func read(_ url: URL, sizes: [NSSize]) -> Read? {
    guard let busiest = busiest(of: url), let frame = decoded(busiest.image) else { return nil }
    let prepared = prepared(frame)
    var small: [String: NSImage] = [:]
    if let prepared {
      for size in sizes { small[RecordingThumbnail.key(size)] = RecordingThumbnail.reduced(prepared, to: size) }
    }
    let recorded = GIFComment.text(of: url).flatMap(GIFComment.recorded(in:))
    return Read(
      url: url, frame: frame, index: busiest.index, count: busiest.count, prepared: prepared, small: small,
      recorded: recorded)
  }

  /// A frame drawn once into pixels of its own, so it's never decoded again where it's drawn.
  static func decoded(_ image: CGImage) -> CGImage? {
    guard var pixels = pixels(image), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
    let (width, height) = (pixels.width, pixels.height)
    return pixels.rgba.withUnsafeMutableBytes { buffer in
      CGContext(
        data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
    }
  }

  /// The analyzer's screen in a frame, with the room its labels took above it: the frame without the caption a GIF has
  /// under it. The frame itself where it's of another shape.
  static func screen(of frame: CGImage) -> CGImage {
    guard let height = ThumbnailPicture.screenHeight(width: frame.width, height: frame.height), height < frame.height
    else { return frame }
    let room = pixels(frame).map(\.readable).flatMap(ThumbnailPicture.room(of:)) ?? 0
    return frame.cropping(to: CGRect(x: 0, y: 0, width: frame.width, height: room + height)) ?? frame
  }
}

/// Last recording's picture, read off the main thread once for each recording (`RecordingPicture.read`): the frame
/// that stands for it chosen, decoded and made small for each size the button takes, the labels in it found once.
/// The button gets it once (`got`), with no frame standing in for it meanwhile. A recording written again under the
/// same name is read again.
@MainActor
final class LastRecordingReader {
  /// Reads a recording for these sizes off the main thread, and hands it back on the main thread. Tests give their
  /// own.
  var read: (URL, [NSSize], @escaping @MainActor (RecordingPicture.Read?) -> Void) -> Void = { url, sizes, done in
    DispatchQueue.global(qos: .utility).async {
      let access = Preferences.saveFolder.open()
      let read = RecordingPicture.read(url, sizes: sizes)
      access.close()
      DispatchQueue.main.async { MainActor.assumeIsolated { done(read) } }
    }
  }
  /// Told as a recording has been read, for the button to show it.
  var got: (URL, RecordingPicture.Read?) -> Void = { _, _ in }

  /// The recording whose picture the button has, and the one being read with what to do once it's in.
  private(set) var shown: (url: URL, stamp: Date?)?
  private var reading: (url: URL, stamp: Date?)?
  private var then: (() -> Void)?

  /// Whether the button has the picture of `url` as written at `stamp`. If not, it's read, once however often it's
  /// asked, and `then` (the latest asked) is called once the button has it.
  func ready(_ url: URL, stamp: Date?, sizes: [NSSize], then: @escaping () -> Void) -> Bool {
    if let shown, shown.url == url, shown.stamp == stamp { return true }
    self.then = then
    if let reading, reading.url == url, reading.stamp == stamp { return false }
    reading = (url, stamp)
    read(url, sizes) { [weak self] read in
      guard let self, let reading = self.reading, reading.url == url, reading.stamp == stamp else { return }
      self.reading = nil
      self.shown = (url, stamp)
      self.got(url, read)
      let then = self.then
      self.then = nil
      then?()
    }
    return false
  }

  /// A recording shown without being read: the showcase's, which has no file.
  func shown(_ url: URL, stamp: Date?) {
    shown = (url, stamp)
    reading = nil
    then = nil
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
    /// The black left above the analyzer's screen inside the picture (a light GIF's sheet): the screen's own carried on, so a label at
    /// its very top stands clear of the picture's edge instead of running into it. Not on the screen or in a GIF. The
    /// edge's line takes its first point (`edge`), so what's clear of it is a point less: one in the smallest picture,
    /// two in the narrow one, three in the wide one.
    var top: CGFloat = 3
    /// The edge's line at rest, inside the picture's shape.
    static let edge: CGFloat = 1
    /// The black clear of the edge's line above the screen.
    var clearTop: CGFloat { top - Self.edge }

    /// The part of the picture the screen fills, under `top`.
    var screen: NSSize { NSSize(width: picture.width, height: picture.height - top) }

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
    /// Three to one, as tall as the look's buttons allow: 22 points in the app's own toolbar, whose items are 22
    /// points tall, its glow's room at its sides; 28 in the system's 36-point segments. The app's own was 24 points
    /// with 2 above and below for the glow, centred in a 22-point item, so its top and bottom 3 points were cut off,
    /// its edge with them (1.8.0).
    static let ownWide = Metrics(
      picture: NSSize(width: 66, height: 22), margin: NSSize(width: 5, height: 0), corner: 5, halo: 3, top: 4)
    static let glassWide = Metrics(
      picture: NSSize(width: 84, height: 28), margin: NSSize(width: 5, height: 4), corner: 7, halo: 4.5, top: 4)
    static let own = Metrics(picture: NSSize(width: 27, height: 18), margin: NSSize(width: 5, height: 2), corner: 4, halo: 3)
    static let glass = Metrics(picture: NSSize(width: 27, height: 18), margin: NSSize(width: 5, height: 4), corner: 5, halo: 4.5)
    /// The system's segments are wider than the app's own buttons, and a segment as wide as the full picture's came
    /// at a wider window than the words GIF did before it. So from that step on the picture is 18 by 12.
    static let glassSmall = Metrics(
      picture: NSSize(width: 18, height: 12), margin: NSSize(width: 5, height: 4), corner: 3.5, halo: 4, top: 2)
  }

  /// A mark for the peaks' labels in a picture of `size` points (`ThumbnailPicture.marks`): a small box, a sixth of
  /// the picture's height, a little wider than tall, and how many at most: one for each 14 points across, 2 to 5.
  nonisolated static func mark(for size: NSSize) -> (width: Int, height: Int, most: Int) {
    let height = max(2, (size.height * 0.16).rounded())
    return (Int((height * 1.4).rounded()), Int(height), min(max(Int(size.width / 14), 2), 5))
  }

  /// A size as the small pictures made for it are kept.
  nonisolated static func key(_ size: NSSize) -> String { "\(size.width) × \(size.height)" }

  /// The sizes the picture takes in the look the app has: wide and narrow, and in macOS 26's look smaller again.
  static var sizes: [NSSize] {
    (ToolbarLook.glass ? [Metrics.glassWide, .glass, .glassSmall] : [Metrics.ownWide, .own]).map(\.screen)
  }

  /// A frame's part for the picture (`ThumbnailPicture.crop`) made `size` points, for screens of one and of two
  /// pixels a point, its labels drawn as a few small boxes apart from one another (`mark`). Nil for a frame that
  /// isn't the analyzer's screen, which is drawn whole instead.
  static func reduced(_ frame: CGImage, to size: NSSize) -> NSImage? {
    RecordingPicture.prepared(frame).flatMap { reduced($0, to: size) }
  }

  /// A frame made ready (`RecordingPicture.prepared`) made `size` points: its labels as they were found, once.
  /// Off the main thread as well as on it.
  nonisolated static func reduced(_ prepared: RecordingPicture.Prepared, to size: NSSize) -> NSImage? {
    let image = NSImage(size: size)
    // What `image` carries on above it: the light sheet, `Frost.lightSheet`, made here since that belongs to the main
    // thread.
    if prepared.pixels.light { image.backgroundColor = LightPicture.nsColor(LightPicture.sheet) }
    let mark = mark(for: size)
    for scale in [1, 2] {
      let (width, height) = (Int(size.width) * scale, Int(size.height) * scale)
      var small = ThumbnailPicture.reduced(
        prepared.pixels, crop: prepared.crop, width: width, height: height, labels: prepared.labels,
        mark: (mark.width * scale, mark.height * scale), most: mark.most)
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

  /// The glow at its fullest, alone (`LastRecordingButton`'s glow layer, whose opacity is the glow's level): the ring of
  /// the accent and its halo around the picture's shape, and the edge in the accent, as `image` draws them at a glow
  /// of 1. Clear inside the edge, where the picture is, so it looks the same either way up.
  static func glowRing(accent: NSColor, metrics: Metrics) -> NSImage {
    let image = NSImage(size: metrics.canvas, flipped: false) { canvas in
      let place = canvas.insetBy(dx: metrics.margin.width, dy: metrics.margin.height)
      let shape = NSBezierPath(roundedRect: place.insetBy(dx: 0.5, dy: 0.5), xRadius: metrics.corner, yRadius: metrics.corner)
      // The halo only outside the shape: `image` draws it under the picture.
      NSGraphicsContext.saveGraphicsState()
      let outside = NSBezierPath(rect: canvas)
      outside.append(NSBezierPath(roundedRect: place, xRadius: metrics.corner, yRadius: metrics.corner))
      outside.windingRule = .evenOdd
      outside.addClip()
      for _ in 0..<2 {
        NSGraphicsContext.saveGraphicsState()
        let halo = NSShadow()
        halo.shadowOffset = .zero
        halo.shadowBlurRadius = metrics.halo
        halo.shadowColor = accent.withAlphaComponent(0.9)
        halo.set()
        accent.setStroke()
        shape.lineWidth = 2
        shape.stroke()
        NSGraphicsContext.restoreGraphicsState()
      }
      NSGraphicsContext.restoreGraphicsState()
      accent.setStroke()
      shape.lineWidth = Metrics.edge + 1
      shape.stroke()
      return true
    }
    image.alignmentRect = metrics.place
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
    let small = given ?? frame.flatMap { reduced($0, to: metrics.screen) }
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
      (small.map(\.backgroundColor).flatMap { $0.alphaComponent > 0 ? $0 : nil } ?? .black).setFill()
      place.fill()
      if let small {
        // Made for this size: its pixels are the screen's. Black above it (`Metrics.top`).
        NSGraphicsContext.current?.imageInterpolation = .none
        let screen = NSRect(origin: place.origin, size: metrics.screen)
        small.draw(in: screen, from: .zero, operation: .sourceOver, fraction: dimmed ? 0.4 : 1)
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
      shape.lineWidth = Metrics.edge + level
      shape.stroke()
      return true
    }
    image.isTemplate = false
    image.alignmentRect = metrics.place
    return image
  }
}

/// The glow of Last recording's border as a recording is made: it comes up, breathes, and goes, one curve with no
/// restart in it. Seven breaths of 2.1 seconds, each eased in and out between full and a low of 40%, never out between
/// them (the glow of before dropped to nothing between its two breaths, which read as a flicker), then a fade from the
/// last breath's top: 14.7 seconds in all. With Reduce Motion on nothing breathes: the glow comes up, stays and fades,
/// in the same time.
enum ThumbnailGlow {
  /// One breath, up and back to the low: a fifth faster than the 2.5 seconds of before.
  static let breath: TimeInterval = 2.1
  static let breaths = 7
  /// The glow between breaths: dimmer, never out.
  static let low = 0.4
  /// With Reduce Motion: up, held, and away.
  static let still: (up: TimeInterval, held: TimeInterval, away: TimeInterval) = (1, 9.7, 4)

  static func duration(reducedMotion: Bool) -> TimeInterval {
    reducedMotion ? still.up + still.held + still.away : breath * Double(breaths)
  }

  /// The glow's level, 0 to 1, `seconds` after it began from the level `start` (a glow under way when another
  /// recording came: it carries on from where it is, never back to nothing): 0 once it's over.
  static func level(at seconds: TimeInterval, reducedMotion: Bool, from start: CGFloat = 0) -> CGFloat {
    let duration = duration(reducedMotion: reducedMotion)
    guard seconds < duration else { return 0 }
    let start = Double(min(max(start, 0), 1))
    guard seconds > 0 else { return CGFloat(start) }
    /// From 0 to 1 as `x` goes from 0 to 1, slow at both ends.
    func eased(_ x: Double) -> Double { (1 - cos(.pi * min(max(x, 0), 1))) / 2 }
    if reducedMotion {
      if seconds < still.up { return CGFloat(start + (1 - start) * eased(seconds / still.up)) }
      if seconds < still.up + still.held { return 1 }
      return CGFloat(eased(1 - (seconds - still.up - still.held) / still.away))
    }
    // The breaths: between the low and full, full at each breath's middle.
    let half = breath / 2
    let breathing = low + (1 - low) * (1 - cos(2 * .pi * seconds / breath)) / 2
    if seconds < half { return CGFloat(start + (1 - start) * eased(seconds / half)) }  // up to the first top, no dip
    if seconds > duration - half { return CGFloat(breathing * eased((duration - seconds) / half)) }  // the last top away
    return CGFloat(breathing)
  }
}

/// The toolbar's Last recording: a small picture of the recording itself, a button in Replay and Record's group in
/// both looks (a segment of their platter in macOS 26's). A click opens the recording. An Option-click or a
/// right-click shows its menu (`alternateMenu`). As a recording is made its border glows for 15 seconds
/// (`ThumbnailGlow`), and a press ends the glow. While a GIF is being made it's the words that say so, in the old
/// picture's place and in the ink of the other buttons' words (the Mac's spinner where they don't fit), and while the
/// recording is being opened its picture is dimmed. Either way it takes no press then.
final class LastRecordingButton: ToolbarButton {
  /// What it shows.
  enum Shows: Equatable {
    /// The recording's picture: a button.
    case picture
    /// The same, dimmed, while the recording opens.
    case opening
    /// A GIF in the making: these words, as bright as the other buttons' (`drawnEnabled`).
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

  /// Its words are drawn as a button's that can be used while a GIF is made, though it takes no press: dimmed as a
  /// button that can't be used, they were all but unreadable on the glass (1.8.0).
  override var drawnEnabled: Bool {
    if case .busy = shows { return true }
    return isEnabled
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
  /// How many times its picture was made small on the main thread, and how many pictures it has had: for tests.
  private(set) var picturesMade = 0
  private(set) var picturesShown = 0

  private func resized() {
    if measuring {
      drawDue = true
      image = Self.blank(metrics)
    } else {
      redraw()
      if glowing { placeGlow() }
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

  private static var wordsMade: [String: NSImage] = [:]
  /// The words of a GIF in the making as large as the picture at `metrics` and laid out as it is, so the toolbar fits
  /// as it does with the picture. Nil where they don't fit, and the spinner shows instead (`spinner`). A template, so
  /// each look draws them in the ink of the other buttons' words, in the font they have.
  static func words(_ words: String, _ metrics: RecordingThumbnail.Metrics) -> NSImage? {
    let font = ToolbarLook.font
    guard (words as NSString).size(withAttributes: [.font: font]).width <= metrics.canvas.width else { return nil }
    let fits = words
    let key = "\(fits) \(font.pointSize) \(metrics.canvas) \(metrics.place)"
    if let made = wordsMade[key] { return made }
    let image = NSImage(size: metrics.canvas, flipped: false) { rect in
      let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
      let size = (fits as NSString).size(withAttributes: attributes)
      (fits as NSString).draw(
        at: NSPoint(x: ((rect.width - size.width) / 2).rounded(), y: ((rect.height - size.height) / 2).rounded()),
        withAttributes: attributes)
      return true
    }
    image.alignmentRect = metrics.place
    image.isTemplate = true
    wordsMade[key] = image
    return image
  }

  /// The steps of the spinner's turn, and how many it takes a second: a turn a second.
  static let spinnerSteps = 12
  private static var spinnersMade: [String: NSImage] = [:]
  /// The Mac's sign of work under way, where a GIF in the making's words don't fit, in the picture's place and as large
  /// as it: twelve spokes, the one at `step` the strongest and those behind it fading. A template, in the buttons' ink
  /// as the words are.
  static func spinner(_ step: Int, _ metrics: RecordingThumbnail.Metrics) -> NSImage {
    let step = (step % spinnerSteps + spinnerSteps) % spinnerSteps
    let key = "\(step) \(metrics.canvas) \(metrics.place)"
    if let made = spinnersMade[key] { return made }
    let image = NSImage(size: metrics.canvas, flipped: false) { _ in
      let place = metrics.place
      let radius = min(place.width, place.height) * 0.42
      let center = NSPoint(x: place.midX, y: place.midY)
      for k in 0..<spinnerSteps {
        // Clockwise from the top.
        let angle = CGFloat.pi / 2 - 2 * CGFloat.pi * CGFloat(k) / CGFloat(spinnerSteps)
        let behind = CGFloat((step - k + spinnerSteps) % spinnerSteps)
        let spoke = NSBezierPath()
        spoke.lineWidth = max(1, radius * 0.24)
        spoke.lineCapStyle = .round
        spoke.move(to: NSPoint(x: center.x + cos(angle) * radius * 0.45, y: center.y + sin(angle) * radius * 0.45))
        spoke.line(to: NSPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius))
        NSColor.black.withAlphaComponent(1 - 0.8 * behind / CGFloat(spinnerSteps)).setStroke()
        spoke.stroke()
      }
      return true
    }
    image.alignmentRect = metrics.place
    image.isTemplate = true
    spinnersMade[key] = image
    return image
  }

  /// The spinner's turn while it shows, and its step.
  private var spinning: Timer?
  private(set) var spinnerStep = 0

  /// The spinner a step on: its timer's tick.
  func spin() {
    spinnerStep = (spinnerStep + 1) % Self.spinnerSteps
    if measuring { drawDue = true } else { redraw() }
  }

  /// The spinner stopped: as words take its place, and as the button hides (a save that failed or was cancelled, with
  /// no recording before it to show).
  func stopSpinning() {
    spinning?.invalidate()
    spinning = nil
  }

  #if DEBUG
    /// Told what it shows as it changes, for the showcase's watch of a save (`Showcase.watchSave`).
    static var watch: ((String) -> Void)?
  #else
    static let watch: ((String) -> Void)? = nil
  #endif

  /// The recording's frame, once read (`RecordingPicture`).
  var picture: CGImage? {
    didSet {
      guard picture !== oldValue else { return }
      picturesShown += 1
      Self.watch?("picture: a frame of \(picture.map { "\($0.width) × \($0.height)" } ?? "none")")
      redraw()
    }
  }

  /// The size its picture has now.
  var metrics: RecordingThumbnail.Metrics { .current(wide: wide, small: small) }

  /// A recording read off the main thread (`RecordingPicture.read`): its frame, made small for each size, shown as
  /// it is.
  func show(_ read: RecordingPicture.Read) {
    prepared = (read.frame, read.prepared)
    smalls = (read.frame, read.small.mapValues { Optional($0) })
    picture = read.frame
  }

  /// The frame made ready for the small picture, its labels found once, for a size not made with it.
  private var prepared: (frame: CGImage, prepared: RecordingPicture.Prepared?)?
  /// The frame made small, for each size it has had (`RecordingThumbnail.key`).
  private var smalls: (frame: CGImage, images: [String: NSImage?])?
  /// The frame's part made small for the size it has now: as it was read, or made here once for a size it hadn't.
  private func reducedPicture() -> NSImage? {
    guard let picture else { return nil }
    let size = metrics.screen
    let key = RecordingThumbnail.key(size)
    if let smalls, smalls.frame === picture, let made = smalls.images[key] { return made }
    if prepared?.frame !== picture { prepared = (picture, RecordingPicture.prepared(picture)) }
    let began = ProcessInfo.processInfo.systemUptime
    let image = prepared?.prepared.flatMap { RecordingThumbnail.reduced($0, to: size) }
    Self.watch?("picture made small, \(Int(size.width)) × \(Int(size.height)), in \(Int(((ProcessInfo.processInfo.systemUptime - began) * 1000).rounded())) ms")
    picturesMade += 1
    if smalls?.frame !== picture { smalls = (picture, [:]) }
    smalls?.images[key] = image
    return image
  }

  /// The button as `shows` has it.
  private func redraw() {
    switch shows {
    case .busy(let words):
      // The words in the old picture's place and as large as it, not beside it: in macOS 26's look a segment showed
      // both, the old recording's picture reading as the one being saved, and words of their own width changed the
      // toolbar's fit as saving began and ended (1.8.0).
      // Where the words don't fit, the Mac's spinner turns there instead.
      isEnabled = false
      if title != words { title = words }
      let image: NSImage
      if let worded = Self.words(words, metrics) {
        stopSpinning()
        image = worded
      } else {
        image = Self.spinner(spinnerStep, metrics)
        if spinning == nil {
          let timer = Timer(timeInterval: 1.0 / Double(Self.spinnerSteps), repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
              guard let self else { return timer.invalidate() }
              self.spin()
            }
          }
          RunLoop.main.add(timer, forMode: .common)
          spinning = timer
        }
      }
      image.accessibilityDescription = words
      self.image = image
      if imagePosition != .imageOnly { imagePosition = .imageOnly }
    case .picture, .opening:
      stopSpinning()
      isEnabled = shows == .picture
      if title != "Last recording" { title = "Last recording" }
      let image = RecordingThumbnail.image(
        frame: picture, reduced: reducedPicture(), glow: drawnGlow, accent: accent, dimmed: shows == .opening,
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
  /// The level a glow began from: a glow under way when another came carries on from there.
  private var startLevel: CGFloat = 0
  private var still = false
  /// The glow's end, once it has run its time.
  private var ending: Timer?
  /// Whether its border glows now, and how much (0 to 1), as its animation has it at the last `glowOn`.
  var glowing: Bool { began != nil }
  private(set) var glowLevel: CGFloat = 0
  /// A level of the glow drawn into the picture itself (`show(glow:)`), for the showcase's pictures of it: a picture
  /// of the window has no Core Animation in it.
  private var drawnGlow: CGFloat = 0

  /// The glow over the picture: its fullest glow (`RecordingThumbnail.glowRing`) in a layer whose opacity Core
  /// Animation takes through the breaths (`ThumbnailGlow`), so nothing the main thread does holds it, and the picture
  /// isn't drawn again for it. Over the button in the app's own look, and over its segment in macOS 26's. Clicks go
  /// through it.
  final class GlowView: NSView {
    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      layer?.opacity = 0
      layer?.contentsGravity = .resize
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
  private(set) var glowView: GlowView?
  /// The key of the glow's animation on its layer.
  static let glowKey = "glow"

  /// The colour it glows in: the theme colour (`ThemeColor`), as its appearance has it.
  private var accent: NSColor {
    var accent = NSColor.controlAccentColor
    effectiveAppearance.performAsCurrentDrawingAppearance {
      accent = ThemeColor.color.usingColorSpace(.sRGB) ?? accent
    }
    return accent
  }

  /// Its border glows: seven breaths in about 15 seconds, then it's as it was (`ThumbnailGlow`). One under way begins
  /// again from where it is, with no dip. Only while it shows the recording's picture.
  func drawAttention() {
    guard shows == .picture, picture != nil else { return }
    glowOn()
    let from = glowLevel
    ending?.invalidate()
    began = uptime()
    startLevel = from
    still = reducesMotion()
    let duration = ThumbnailGlow.duration(reducedMotion: still)
    if let layer = placeGlow()?.layer {
      let steps = max(Int((duration * 30).rounded()), 2)
      let animation = CAKeyframeAnimation(keyPath: "opacity")
      animation.values = (0...steps).map {
        NSNumber(value: Float(ThumbnailGlow.level(at: duration * Double($0) / Double(steps), reducedMotion: still, from: from)))
      }
      animation.keyTimes = (0...steps).map { NSNumber(value: Double($0) / Double(steps)) }
      animation.duration = duration
      animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil)
      animation.isRemovedOnCompletion = true
      layer.opacity = 0  // as it is once the animation is over
      layer.add(animation, forKey: Self.glowKey)
    }
    let ending = Timer(timeInterval: duration, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.endAttention() }
    }
    RunLoop.main.add(ending, forMode: .common)  // through a menu's or a resize's own loop too
    self.ending = ending
    Self.watch?(String(format: "glow begins: Core Animation, %.1f s from %.2f", duration, from))
  }

  /// The glow over the picture where the picture is now, at its size, made if it isn't there: over its segment,
  /// or over the button.
  @discardableResult private func placeGlow() -> GlowView? {
    let (host, rect): (NSView, NSRect)
    if let segments {
      guard let segment = segments.rect(of: self) else { return nil }
      (host, rect) = (segments, segment)
    } else {
      (host, rect) = (self, bounds)
    }
    let canvas = metrics.canvas
    let frame = NSRect(
      x: (rect.midX - canvas.width / 2).rounded(), y: (rect.midY - canvas.height / 2).rounded(), width: canvas.width,
      height: canvas.height)
    let view = glowView ?? GlowView(frame: frame)
    if view.superview !== host { host.addSubview(view) }
    view.frame = frame
    let scale = window?.backingScaleFactor ?? 2
    let ring = RecordingThumbnail.glowRing(accent: accent, metrics: metrics)
    var proposed = NSRect(origin: .zero, size: canvas)
    view.layer?.contents = ring.cgImage(
      forProposedRect: &proposed, context: nil, hints: [.ctm: NSAffineTransform(transform: AffineTransform(scale: scale))])
    view.layer?.contentsScale = scale
    glowView = view
    return view
  }

  /// The glow placed again as the segments are laid out: its segment may have moved.
  override func segmentLaidOut() {
    if glowing { placeGlow() }
  }

  /// The glow's level at this moment, as its animation has it (`ThumbnailGlow`), or over once it has run its time.
  func glowOn() {
    guard let began else { return glowLevel = 0 }
    let seconds = uptime() - began
    guard seconds < ThumbnailGlow.duration(reducedMotion: still) else { return endAttention() }
    glowLevel = ThumbnailGlow.level(at: seconds, reducedMotion: still, from: startLevel)
  }

  /// The glow ended, the button as it was: it ran its time, or the button was pressed.
  func endAttention() {
    if began != nil { Self.watch?("glow ends") }
    ending?.invalidate()
    ending = nil
    began = nil
    glowLevel = 0
    glowView?.layer?.removeAnimation(forKey: Self.glowKey)
    glowView?.removeFromSuperview()
    glowView = nil
    if drawnGlow != 0 { show(glow: 0) }
  }

  /// The button drawn at a level of the glow (0: none), in its picture itself: for the showcase's pictures of it.
  func show(glow level: CGFloat) {
    drawnGlow = level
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
