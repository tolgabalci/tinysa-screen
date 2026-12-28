import Foundation

/// How a GIF is made from a clip.
public struct GIFOptions: Hashable, Sendable {
  /// GIF pixels to each pixel of the screen, across and down: 1, or 2 for twice the size with the pixels kept sharp.
  public var scale: Int
  /// A strip under the screen with the date, the time, or both, at its bottom right, and with `showsElapsed`, how far
  /// into the recording each moment is, of how long it is ("0:10 / 2:30"), at its bottom left, in a bar that fills as
  /// the GIF plays with `showsProgress`. No strip without any.
  public var showsDate: Bool
  public var showsTime: Bool
  public var showsElapsed: Bool
  public var showsProgress: Bool
  /// How many times faster than it happened it plays ("20×"), when that's more than once: in the strip left of the
  /// date and time, or without a strip, in the screen's top right corner.
  public var showsSpeed: Bool
  /// A line of its own in the strip, above the rest, for the clip's notes (a program's purpose, as it changed).
  public var showsNote: Bool = false
  /// Played in a loop, or once.
  public var loops: Bool
  /// Seconds the last frame is held at the end; longer than a second, "END OF RECORDING" shows in red in the strip.
  public var pauseAtEnd: TimeInterval
  /// Times faster than it happened it plays, 1 to 20: a minute at 10 plays in 6 seconds.
  public var speed: Double
  /// Frames a second of its playing at most, 1 to 10, for a smaller file when it plays faster; nil, every frame of the
  /// recording (up to 50 a second of playing, as many as players show).
  public var framesPerSecond: Int?
  /// The peak hold drawn over the screen as the window draws it, for a clip recorded with it on; nil, none.
  public var peaks: PeakLook?
  /// Allow label overflow: the GIF's labels laid out with the most room the window's labels took above the picture
  /// (`Clip.labelRoom`), and the GIF as tall as the most of it they use in any of its pictures, from its first to its
  /// last. Off, the GIF is never taller than the screen and its labels stay on it.
  public var labelsAbove = true
  /// Light or dark: the analyzer's own colours on its black, or the light window's on its plain sheet (`LightPicture`),
  /// the labels and the strip with it. The recording has the analyzer's own pictures, so it can be made either way.
  public var theme = PictureTheme.dark
  /// The formats of the date and time: the Mac's own, by default.
  public var locale: Locale
  public var timeZone: TimeZone
  /// Words kept in the file, not shown: where the picture came from, say.
  public var comment: String?

  public init(
    scale: Int = 1, showsDate: Bool = true, showsTime: Bool = true, showsElapsed: Bool = false,
    showsProgress: Bool = false, showsSpeed: Bool = false, loops: Bool = true,
    pauseAtEnd: TimeInterval = 0, speed: Double = 1, framesPerSecond: Int? = nil, peaks: PeakLook? = nil,
    locale: Locale = .current, timeZone: TimeZone = .current, comment: String? = nil
  ) {
    self.scale = scale
    self.showsDate = showsDate
    self.showsTime = showsTime
    self.showsElapsed = showsElapsed
    self.showsProgress = showsProgress
    self.showsSpeed = showsSpeed
    self.loops = loops
    self.pauseAtEnd = pauseAtEnd
    self.speed = speed
    self.framesPerSecond = framesPerSecond
    self.peaks = peaks
    self.locale = locale
    self.timeZone = timeZone
    self.comment = comment
  }

  /// The strip has something to say. The speed alone doesn't make one: it goes on the screen then.
  public var hasCaption: Bool { showsDate || showsTime || showsElapsed || showsProgress || showsNote }

  /// The rows of room for labels above the screen a GIF with these options has, of `room` the window's labels took:
  /// none without labels, or with Allow label overflow off.
  public func labelRoom(_ room: Int) -> Int { peaks?.readouts == .labels && labelsAbove ? max(0, room) : 0 }

  /// The speed as the GIF says it ("20×", "2.5×", in the language's digits), nil when it isn't shown: turned off, or
  /// played as it happened.
  public var speedMark: String? {
    let speed = (playingSpeed * 10).rounded() / 10
    guard showsSpeed, speed != 1 else { return nil }
    let formatter = NumberFormatter()
    formatter.locale = locale
    formatter.minimumFractionDigits = 0
    formatter.maximumFractionDigits = 1
    return (formatter.string(from: NSNumber(value: speed)) ?? String(speed)) + "\u{00D7}"
  }

  /// Seconds of playing between two of its moments, and the recording's seconds between them: for every frame, a tenth
  /// of a second of the recording, or a fiftieth of a second of playing when it plays faster than five times; with
  /// fewer frames a second, a frame's share of a second.
  public var step: TimeInterval {
    if let framesPerSecond { return 1 / Double(min(max(framesPerSecond, 1), 10)) }
    return max(0.1 / playingSpeed, Self.shortest)
  }
  public var stepOfRecording: TimeInterval { step * playingSpeed }
  /// The shortest an image of the GIF is: players take two hundredths of a second as they are, one as ten.
  static let shortest: TimeInterval = 0.02
  public var playingSpeed: Double { min(max(speed, 1), 20) }

  /// How long a clip plays as a GIF, the pause at the end included.
  public func playingTime(of duration: TimeInterval) -> TimeInterval {
    duration / playingSpeed + max(pauseAtEnd, 0)
  }
}

/// What the strip under a GIF's screen says at a moment: the date and time then; how far into the GIF that is, of how
/// long it is, in whole seconds of the recording, ticking with the clock; whether no picture came in the second before
/// it (or twice as long as pictures usually took, or the recording's time between two moments, when that's longer); and
/// the end.
public struct Caption: Hashable, Sendable {
  public var clock: Date
  public var elapsed: Int
  public var total: Int
  public var stale: Bool
  public var ended: Bool
  /// The clip's note then (a program's purpose), for the strip's line of notes.
  public var note: String?

  public init(
    clock: Date, elapsed: Int = 0, total: Int = 0, stale: Bool = false, ended: Bool = false, note: String? = nil
  ) {
    self.clock = clock
    self.elapsed = elapsed
    self.total = total
    self.stale = stale
    self.ended = ended
    self.note = note
  }
}

extension Clip {
  /// The strip's words at `moment` of a GIF of this clip, or of its part from `from` to `to` (the editor's): seconds
  /// counted on the clock's seconds, so the count and the clock tick together; stale when no picture came in the
  /// `window` up to it, or in twice the usual time between two (`pace`): on a sweep of a second, with nothing missing,
  /// the time flickered pink, and on a slower one it was pink most of the time (up to 1.9.0).
  public func caption(
    at moment: Date, from: Date? = nil, to: Date? = nil, window: TimeInterval = 1, ended: Bool = false
  ) -> Caption {
    func second(_ date: Date) -> Int { Int(date.timeIntervalSinceReferenceDate.rounded(.down)) }
    let start = from ?? self.start
    let total = second(to ?? end) - second(start)
    var low = 0
    var high = arrivals.count
    while low < high {
      let middle = (low + high) / 2
      if arrivals[middle] <= moment { low = middle + 1 } else { high = middle }
    }
    let stale = low == 0 || moment.timeIntervalSince(arrivals[low - 1]) >= max(window, 2 * (pace ?? 0))
    return Caption(
      clock: moment, elapsed: min(second(moment) - second(start), total), total: total, stale: stale, ended: ended,
      note: note(at: moment))
  }
}

/// A GIF made, and what it holds.
public struct GIFResult: Sendable {
  /// The file's bytes: empty when it was written as it was made (`GIF.write`).
  public let data: Data
  public let width: Int
  public let height: Int
  /// Images in the file: a frame of the screen, or the time ticking on.
  public let images: Int
  public let duration: TimeInterval
  /// The file's size.
  public var bytes: Int
  /// The room above the screen, in the screen's pixels: the most its labels use in any picture of it.
  public let labelRoom: Int
  /// The room above the screen its labels were laid out with, in the screen's pixels: what the window's took, or two
  /// rows where a third spared none drawn smaller. A preview laid out with another puts them elsewhere.
  public let layoutRoom: Int

  init(
    data: Data, width: Int, height: Int, images: Int, duration: TimeInterval, labelRoom: Int, layoutRoom: Int,
    bytes: Int? = nil
  ) {
    self.labelRoom = labelRoom
    self.layoutRoom = layoutRoom
    self.data = data
    self.width = width
    self.height = height
    self.images = images
    self.duration = duration
    self.bytes = bytes ?? data.count
  }
}

/// Animated GIFs of the screen, small without losing a pixel. Every frame is the screen exactly, in its own colours (a
/// tinySA's screen has fewer than the 256 a GIF holds), so nothing is dithered or blurred. Only the rows that changed
/// since the frame before are stored, across the whole width, every pixel in its own colour; a screen that keeps still
/// costs nothing. Images as wide as the GIF, without transparent pixels, are what a site that shrinks a GIF image by
/// image still shows rightly: groups.io fits each image to its width, so an image narrower than the GIF came out larger
/// than the rest and out of place, and the old screen showing through its transparent pixels piled up frame after
/// frame. (The smallest rectangle around each change, unchanged pixels transparent, made files a fifth to a half
/// smaller.)
///
/// It plays in real time, or as many times faster as asked: its moments are a tenth of a second of playing apart (or
/// further, with fewer frames a second), on whole multiples of that on the clock, each showing the screen as it was
/// then. So the clock and the count of seconds in the strip tick on the second, together, and no image is shorter
/// than half a tenth of a second (the first and last; the rest a tenth or more), which players differ on; a frame shows
/// up to a moment late. Seconds no picture came in tick on in pink.
public enum GIF {
  /// The GIF of a clip; nil without a frame, or once `stop` says to stop (a size no longer wanted).
  public static func make(
    _ clip: Clip, options: GIFOptions = GIFOptions(), progress: (Double) -> Void = { _ in },
    stop: () -> Bool = { false }
  ) -> GIFResult? {
    var images: [Image] = []
    guard let made = render(clip, options: options, progress: progress, stop: stop, each: { images.append($0) }) else {
      return nil
    }
    // The room above that no label used taken off the top: the first picture without it, the others that much higher.
    if made.unused > 0, let first = made.first {
      for k in images.indices {
        images[k].rows = images[k].rows.lowerBound - made.unused..<images[k].rows.upperBound - made.unused
      }
      images[0] = first
    }
    let data = file(
      images, palette: made.palette, width: made.width, height: made.height, duration: made.duration,
      loops: options.loops, comment: options.comment)
    return GIFResult(
      data: data, width: made.width, height: made.height, images: images.count, duration: made.duration,
      labelRoom: made.labelRoom, layoutRoom: made.layoutRoom)
  }

  /// The GIF of a clip written to `file` as it's made, an image at a time: an hours-long recording's never all in
  /// memory (its images go to a file of their own beside it, then after the header and colours, known at the end).
  /// The result's `data` is empty, `bytes` its size. nil without a frame, or once `stop` says to stop; a file that
  /// can't be written throws.
  public static func write(
    _ clip: Clip, options: GIFOptions = GIFOptions(), to output: URL, progress: (Double) -> Void = { _ in },
    stop: () -> Bool = { false }
  ) throws -> GIFResult? {
    let images = FileManager.default.temporaryDirectory  // read back once, never renamed: anywhere does
      .appendingPathComponent("tinySA Screen GIF \(UUID().uuidString).images")
    guard FileManager.default.createFile(atPath: images.path, contents: nil) else {
      throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: images.path])
    }
    GIFLeftovers.add(images)
    defer {
      try? FileManager.default.removeItem(at: images)
      GIFLeftovers.remove(images)
    }
    let sink = try FileHandle(forWritingTo: images)
    var pending: Image?
    var count = 0
    var width = 0
    var failure: Error?
    // Each image's place in the file, to move them up by the room above no label used, known at the end.
    var places: [(at: UInt64, row: Int)] = []
    var at: UInt64 = 0
    var firstBytes = 0
    var firstUntil: TimeInterval = 0
    // Each write, and each piece read back below, in a pool of its own: Foundation's copies are let go of as they're
    // written, not when the caller's pool drains (until then they took as much again as the file).
    func put(_ image: Image, next: TimeInterval) {
      guard failure == nil else { return }
      do {
        let bytes = bytes(of: image, next: next, width: width)
        if places.isEmpty { (firstBytes, firstUntil) = (bytes.count, next) }
        places.append((at, image.rows.lowerBound))
        at += UInt64(bytes.count)
        try autoreleasepool { try sink.write(contentsOf: bytes) }
      } catch { failure = error }
    }
    let made = render(clip, options: options, progress: progress, stop: stop) { image in
      if let before = pending { put(before, next: image.time) }
      pending = image
      count += 1
    } started: { width = $0 }
    guard let made else {
      try? sink.close()
      return nil
    }
    if let last = pending { put(last, next: made.duration) }
    if failure == nil, made.unused > 0 {
      for place in places.dropFirst() {
        let row = place.row - made.unused
        try sink.seek(toOffset: place.at + UInt64(Self.rowInImage))
        try sink.write(contentsOf: [UInt8(row & 0xFF), UInt8(row >> 8 & 0xFF)])
      }
    }
    try sink.close()
    if let failure { throw failure }
    // The file: its header and colours, then the images, then its end.
    let partial = output.deletingLastPathComponent()
      .appendingPathComponent(".\(output.lastPathComponent).\(UUID().uuidString).gif")
    guard FileManager.default.createFile(
      atPath: partial.path,
      contents: Data(header(palette: made.palette, width: made.width, height: made.height, loops: options.loops,
        comment: options.comment)))
    else { throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: partial.path]) }
    GIFLeftovers.add(partial)
    defer { GIFLeftovers.remove(partial) }
    do {
      let out = try FileHandle(forWritingTo: partial)
      try out.seekToEnd()
      let source = try FileHandle(forReadingFrom: images)
      if made.unused > 0, let first = made.first {
        try out.write(contentsOf: bytes(of: first, next: firstUntil, width: width))
        try source.seek(toOffset: UInt64(firstBytes))
      }
      while try autoreleasepool(invoking: {
        guard let chunk = try source.read(upToCount: 1 << 20), !chunk.isEmpty else { return false }
        try out.write(contentsOf: chunk)
        return true
      }) {}
      try source.close()
      try out.write(contentsOf: Data([0x3B]))
      try out.close()
      // In place of any file there, at once: never neither.
      guard rename(partial.path, output.path) == 0 else {
        throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: output.path])
      }
    } catch {
      try? FileManager.default.removeItem(at: partial)
      throw error
    }
    let size = (try? FileManager.default.attributesOfItem(atPath: output.path)[.size] as? Int) ?? 0
    return GIFResult(
      data: Data(), width: made.width, height: made.height, images: count, duration: made.duration,
      labelRoom: made.labelRoom, layoutRoom: made.layoutRoom, bytes: size)
  }

  /// What `render` made: the colours the images use, the size, how long it plays.
  struct Rendered {
    var palette: [UInt32]
    var width: Int
    /// Without the rows `unused`.
    var height: Int
    var duration: TimeInterval
    /// The room above the screen its labels use, in the screen's pixels.
    var labelRoom: Int
    /// The room they were laid out with (`GIFResult.layoutRoom`).
    var layoutRoom: Int
    /// Rows at the top of the images as they came that no label used in any of them, known only at the end: only the
    /// first image covers them. They come off the file, with `first` in its place and the others' rows that much higher.
    var unused: Int
    var first: Image?
  }

  /// Whether a GIF's third row of room spares a picture's labels: fewer drawn smaller with the room the window's labels
  /// took than with two rows. Still as many smaller with it, it spares none, and the GIF keeps two rows.
  static func thirdRowSpares(smallerWithTwo two: Int, smallerWithRoom room: Int) -> Bool { room < two }

  /// The GIF's images, each to `each` as it's encoded (its width to `started` first); nil without a frame, or once
  /// `stop` says to stop.
  static func render(
    _ clip: Clip, options: GIFOptions, progress: (Double) -> Void, stop: () -> Bool, each: (Image) -> Void,
    started: (Int) -> Void = { _ in }
  ) -> Rendered? {
    guard let last = clip.frames.last else { return nil }
    let frames = clip.frames.filter { $0.width == last.width && $0.height == last.height }
    let (width, height) = (last.width, last.height)
    let scale = min(max(options.scale, 1), 4)
    var caption = CaptionStrip(width: width * scale, scale: scale, options: options)
    // Room for labels above the screen, as much as the window's labels took anywhere in the clip (`LabelRoom`), empty,
    // its labels laid out with that room as the window's were. They're laid out afresh over the GIF's own pictures, so
    // the label that took the most room in the window may go lower here (54 pixels above the screen there, 22 here, in
    // one inventory): what none of them used comes off the top at the end (`Rendered.unused`).
    var band = clip.hasPeaks ? options.labelRoom(clip.labelRoom()) * scale : 0
    let screenHeight = height * scale
    let events = timeline(clip, frames: frames, options: options)
    guard !events.isEmpty else { return nil }
    // The third row of room only where it spares a label that two would draw smaller: the owner, "the third level to
    // be used only as a last resort to having labels shrunk", "only if it's absolutely needed". The window may have had
    // it free, unscaled; the GIF pays for it in height. Every picture of peaks laid out once with two rows and once with
    // the room the window's labels took, each from the window's labels as the GIF starts: none spared, the GIF has two.
    let two = (LabelRoom.steps - 1) * Int(LabelRoom.step) * scale
    if band > two, let look = options.peaks {
      func layouts(above: Int) -> (picture: PeakPicture, memory: LabelMemory) {
        let picture = PeakPicture(
          width: width * scale, height: above + screenHeight, scale: scale, look: look, locale: options.locale,
          timeZone: options.timeZone, above: above, theme: options.theme)
        let memory = LabelMemory()
        if let window = clip.labels(at: clip.start) { memory.seed(window, scale: CGFloat(scale), above: CGFloat(above)) }
        return (picture, memory)
      }
      let (lower, full) = (layouts(above: two), layouts(above: band))
      var last: PeakHold.State?
      var spares = false
      for (k, event) in events.enumerated() {
        if k % 16 == 0, stop() { return nil }
        let state = clip.peaks(at: event.caption.clock)
        guard state != last else { continue }
        last = state
        guard let state else { continue }
        let two = lower.picture.labelsSmaller(state, memory: lower.memory)
        if Self.thirdRowSpares(smallerWithTwo: two, smallerWithRoom: full.picture.labelsSmaller(state, memory: full.memory)) {
          spares = true
          break
        }
      }
      if !spares { band = two }
    }
    let canvasWidth = width * scale
    let canvasHeight = band + screenHeight + (caption?.height ?? 0)
    started(canvasWidth)

    // The room above the screen, and each picture as it comes, in the GIF's own colours.
    let ground = Self.ground(options.theme)
    let light = options.theme == .light ? LightPicture.Painter() : nil
    var palette = Palette()
    var lzw = LZWEncoder()
    var shown: [UInt32]?
    var shownFrame = -1
    var shownCaption: [UInt32]?
    // The peak hold over the screen, drawn again each time it changed: its pixels, and the drawing shown last.
    let peakPicture = options.peaks.flatMap { look in
      clip.hasPeaks
        ? PeakPicture(
          width: canvasWidth, height: band + screenHeight, scale: scale, look: look, locale: options.locale,
          timeZone: options.timeZone, above: band, theme: options.theme) : nil
    }
    var peaks:
      (state: PeakHold.State?, pixels: [UInt32]?, drawing: Int, washes: [Int: Double], leaving: [PeakPicture.Leaving]) =
        (nil, nil, 0, [:], [])
    // New labels washed as they come (`LabelWash`), timed by the GIF's playing, shorter the faster it plays: when each
    // began, by its number on the picture, each followed on its own label (`NewLabels`). The labels on its first picture
    // were there before, so none of them is new.
    let wash = options.peaks?.readouts == .labels ? options.peaks?.wash?.at(speed: options.playingSpeed) : nil
    var newLabels = NewLabels()
    var washStarts: [Int: TimeInterval] = [:]
    // Labels leaving stay where they were and dissolve out over the wash's time (`PeakPicture.Leaving`): each as last
    // drawn, by its own number, and when it left, in playing time.
    let fadeOut = options.peaks?.wash.map {
      LabelWash(held: 0, fade: LabelWash.onScreen(speed: options.playingSpeed), strength: 1, color: $0.color)
    }
    let drawnLabels = PeakPicture.DrawnLabels()
    var drawnByID: [Int: PeakPicture.Drawn] = [:]
    var ids: [Int: Int] = [:]
    var leavingSince: [Int: (drawn: PeakPicture.Drawn, at: TimeInterval, gone: NewLabels.Gone)] = [:]
    // When the hold drawn last began: labels gone with their hold (another span, Clear Peaks) go at once, as in the
    // window. They faded over the new span's graph, for half a minute of it at 20× (up to 1.9.0).
    var holdBegan: Date?
    // The frame's state over the graph (a keypad, a menu): how far across the hold is drawn over it.
    var covered = (frame: -1, across: canvasWidth)
    var drawnPeaks: (drawing: Int, across: Int, pixels: [UInt32]?) = (0, canvasWidth, nil)
    // The first row of the room above any label used, and the first image's pixels, to encode again without the rest.
    var highest = band
    var firstOwn: (pixels: [UInt8], time: TimeInterval)?
    let labels = LabelMemory()  // a label stays where it was from one moment to the next, where it can
    // Where the window had them as the clip starts, its hold going on from the window's: the first picture as the screen
    // showed it, not laid out afresh (a hold captured afresh is another hold, and finds none of them).
    if let window = clip.labels(at: clip.start) { labels.seed(window, scale: CGFloat(scale), above: CGFloat(band)) }
    var shownPeaks: (pixels: [UInt32]?, drawing: Int, across: Int) = (nil, 0, canvasWidth)
    // Without a strip, the speed in the screen's top right corner, over everything.
    let corner = CaptionStrip.badgeCorner(on: frames.last?.snapshot())
    let badge =
      caption == nil
      ? options.speedMark.map {
        CaptionStrip.badge(
          $0, scale: scale, width: canvasWidth, right: corner.right * scale, top: corner.top * scale + band,
          theme: options.theme)
      } : nil
    for (k, event) in events.enumerated() {
      if k % 16 == 0, stop() { return nil }
      progress(Double(k) / Double(events.count))
      var pixels = shown
      // Each frame unpacked in a pool of its own: a GIF of a night's thousands of frames never holds them all.
      if event.frame != shownFrame, let snapshot = autoreleasepool(invoking: { frames[event.frame].snapshot() }) {
        pixels = light?.picture(of: snapshot).pixels ?? snapshot.pixels
      }
      guard let pixels else { continue }
      var strip: [UInt32]?
      if let words = caption?.words(event.caption) { strip = caption?.pixels(for: words) }
      if let peakPicture {
        let state = clip.peaks(at: event.caption.clock)
        var washes: [Int: Double] = [:]
        var leaving: [PeakPicture.Leaving] = []
        // Labels leaving fade in every way the peaks show, as tags too; new ones wash as labels.
        if let fadeOut {
          newLabels.noteSweep(state?.sweep)  // every picture's, though most change no label
          if state != peaks.state {
            // With Labels, a signal's tips are one label (`PeakHold.forLabels`), as the picture draws them.
            let labelled = state.map { peakPicture.look.readouts == .labels ? PeakHold.forLabels($0) : $0 }
            let picture = newLabels.next(
              labelled?.peaks ?? [], nearby: state.map { PeakLog.nearby($0.graph) } ?? 0, continuing: k > 0,
              now: event.caption.clock, clock: event.time, lasting: wash?.total ?? 0, since: state?.since)
            washStarts = picture.washes
            for label in picture.leftLabels {
              if let drawn = drawnByID[label.id] { leavingSince[label.id] = (drawn, event.time, label) }
            }
            let shown = Set(picture.ids.values)
            // One whose signal shows again, at its row's time or its place, goes at once, as in the window: a fading
            // copy beside the label shown again was one signal drawn twice (1.8.0 build 914).
            let nearby = state.map { PeakLog.nearby($0.graph) } ?? 0
            let sameHold = state != nil && (holdBegan == nil || holdBegan == state?.since)
            holdBegan = state?.since ?? holdBegan
            leavingSince =
              k > 0 && sameHold
              ? leavingSince.filter { !shown.contains($0.key) && !newLabels.showsAgain($0.value.gone, nearby: nearby) }
              : [:]
            ids = picture.ids
          }
          if let wash {
            washStarts = washStarts.filter { event.time - $0.value < wash.total }
            washes = washStarts.mapValues { wash.level(at: event.time - $0) }.filter { $0.value > 0 }
          }
          // In sixteenths: the dither's own steps.
          leavingSince = leavingSince.filter { event.time - $0.value.at < fadeOut.total }
          leaving = leavingSince.keys.sorted().compactMap { id in
            guard let label = leavingSince[id] else { return nil }
            let shown = (fadeOut.amount(at: event.time - label.at) * 16).rounded() / 16
            return shown > 0 ? PeakPicture.Leaving(drawn: label.drawn, shown: shown) : nil
          }
        }
        if state != peaks.state || washes != peaks.washes || leaving != peaks.leaving {
          peaks = (
            state,
            state.map {
              peakPicture.pixels(for: $0, memory: labels, washes: washes, leaving: leaving, drawn: drawnLabels)
            }, peaks.drawing + 1, washes, leaving
          )
          for (number, drawn) in drawnLabels.byNumber {
            guard let id = ids[number] else { continue }
            var drawn = drawn
            if drawn.line == nil, let before = drawnByID[id] { drawn.line = before.line }  // as it last held its peak
            drawnByID[id] = drawn
          }
        }
        // None over a keypad, and only the graph left of a menu, as the window draws it.
        if event.frame != covered.frame,
          let snapshot = autoreleasepool(invoking: { frames[event.frame].snapshot() })
        {
          covered = (event.frame, ScreenState.of(snapshot).peaksWidth(width) * scale)
        }
      }
      let across = peaks.pixels == nil ? 0 : covered.across
      if (peaks.drawing, across) != (drawnPeaks.drawing, drawnPeaks.across) {
        drawnPeaks = (peaks.drawing, across, Self.cut(peaks.pixels, across: across, width: canvasWidth))
        highest = min(highest, Self.clearGround(&drawnPeaks.pixels, band: band, width: canvasWidth, ground: ground))
      }

      // The rows that changed: the room above, the screen's at the GIF's size, and the strip's under it.
      let picked = band + screenHeight
      var rows: Range<Int>?
      if let shown {
        rows = changedRows(shown, pixels, width: width, height: height)
          .map { $0.lowerBound * scale + band..<$0.upperBound * scale + band }
      } else {
        rows = 0..<picked
      }
      if let strip {
        let stripHeight = strip.count / canvasWidth
        let changed =
          shownCaption.map { changedRows($0, strip, width: canvasWidth, height: stripHeight) } ?? 0..<stripHeight
        if let changed { rows = rows.spanning(changed.lowerBound + picked..<changed.upperBound + picked) }
      }
      if drawnPeaks.drawing != shownPeaks.drawing || drawnPeaks.across != shownPeaks.across {
        let none = [UInt32](repeating: 0, count: canvasWidth * picked)
        if let changed = changedRows(
          shownPeaks.pixels ?? none, drawnPeaks.pixels ?? none, width: canvasWidth, height: picked)
        {
          rows = rows.spanning(changed)
        }
      }
      guard let rows else { continue }  // nothing changed: the frame before stays up longer

      // Each pixel's own colour, across the whole width.
      var own = [UInt8](repeating: 0, count: canvasWidth * rows.count)
      var i = 0
      for y in rows {
        if y < band {
          // The room above the screen: its ground, the labels there.
          let top = y * canvasWidth
          for x in 0..<canvasWidth {
            let hold = drawnPeaks.pixels?[top + x] ?? 0
            own[i] = palette.index(PeakPicture.shown(hold, over: ground))
            i += 1
          }
        } else if y < picked, let over = drawnPeaks.pixels {
          let row = ((y - band) / scale) * width
          let top = y * canvasWidth
          for x in 0..<canvasWidth {
            let hold = over[top + x]
            own[i] = palette.index(PeakPicture.shown(hold, over: pixels[row + x / scale]))
            i += 1
          }
        } else if y < picked {
          let row = ((y - band) / scale) * width
          for x in 0..<canvasWidth {
            own[i] = palette.index(pixels[row + x / scale])
            i += 1
          }
        } else if let strip {
          let row = (y - picked) * canvasWidth
          for x in 0..<canvasWidth {
            own[i] = palette.index(strip[row + x])
            i += 1
          }
        }
      }
      if let badge { badge.cover(&own, rows: rows, width: canvasWidth) { palette.index($0) } }
      if shown == nil, band > 0 { firstOwn = (own, event.time) }
      each(encode(own, rows: rows, time: event.time, lzw: &lzw))
      shown = pixels
      shownFrame = event.frame
      shownCaption = strip
      shownPeaks = (drawnPeaks.pixels, drawnPeaks.drawing, drawnPeaks.across)
    }
    progress(1)

    // As long as the clip plays, or the last picture's shortest image if that's added past it.
    let duration = max(options.playingTime(of: clip.duration), (events.last?.time ?? 0) + GIFOptions.shortest)
    let unused = firstOwn == nil ? 0 : highest / scale * scale  // whole pixels of the screen
    let first = firstOwn.flatMap { first in
      unused > 0
        ? encode(
          Array(first.pixels.dropFirst(unused * canvasWidth)), rows: 0..<(canvasHeight - unused), time: first.time, lzw: &lzw)
        : nil
    }
    return Rendered(
      palette: palette.colors, width: canvasWidth, height: canvasHeight - unused, duration: duration,
      labelRoom: (band - unused) / scale, layoutRoom: band / scale, unused: unused, first: first)
  }

  /// A frame as the GIF shows it, the strip under it saying the date and time of `moment`.
  public static func still(_ screen: Snapshot, at moment: Date, options: GIFOptions) -> Snapshot {
    still(screen, caption: Caption(clock: moment), options: options)
  }

  /// A frame as the GIF shows it, the strip under it saying `caption`, the peak hold over it as `options.peaks` say:
  /// for a preview, or a screenshot. `above`: the room above the screen its labels are laid out with, in its pixels.
  /// `shown`: how much of it the picture keeps, for the editor's, whose labels are laid out with as much as the GIF's
  /// and whose height is the GIF's. A label that would go higher, as one can where a scrub lays them out afresh, has
  /// them laid out again within that.
  public static func still(
    _ screen: Snapshot, caption: Caption, options: GIFOptions, peaks: PeakHold.State? = nil,
    labels: LabelMemory? = nil, above: Int = 0, shown: Int? = nil
  ) -> Snapshot {
    still(
      screen, caption: caption, options: options, peaks: peaks, labels: labels, above: above,
      keeping: shown.map { .rows($0) } ?? .all)
  }

  /// How much of the room above the screen a still keeps: all of it, what its labels use, or so many of the screen's
  /// rows.
  private enum Keeping: Equatable {
    case all
    case used
    case rows(Int)
  }

  /// A frame as a program's picture shows it (`screenshot`, `peaks`): a still with the room above the screen its own
  /// labels want (`labelRoomWanted`), as much of it as they use. It goes by no window's labels, so the picture is the
  /// same with the window hidden, minimized or showing the tinySA's markers. None wanted, the screen's own height.
  public static func stillWithRoom(
    _ screen: Snapshot, caption: Caption, options: GIFOptions, peaks: PeakHold.State?
  ) -> Snapshot {
    let room = labelRoomWanted(screen, options: options, peaks: peaks)
    return still(screen, caption: caption, options: options, peaks: peaks, labels: nil, above: room, keeping: .used)
  }

  /// The room above `screen` the labels of `peaks` want in a picture of their own, in its pixels: the steps the window
  /// would take for them, laid out afresh (`LabelRoom.stepsWanted`), the third only to spare a label drawn smaller, as
  /// it makes the picture taller. None without labels, with Allow label overflow off, or over a keypad, where no peaks
  /// are drawn.
  static func labelRoomWanted(_ screen: Snapshot, options: GIFOptions, peaks: PeakHold.State?) -> Int {
    let step = Int(LabelRoom.step)
    guard let peaks, let look = options.peaks, options.labelRoom(step) > 0,
      ScreenState.of(screen).peaksWidth(screen.width) > 0
    else { return 0 }
    let scale = min(max(options.scale, 1), 4)
    func layout(_ steps: Int) -> (need: LabelRoom.Need, highest: CGFloat) {
      let above = steps * step * scale
      return PeakPicture(
        width: screen.width * scale, height: above + screen.height * scale, scale: scale, look: look,
        locale: options.locale, timeZone: options.timeZone, above: above
      ).labelNeed(peaks)
    }
    let now = layout(0)
    guard now.need.weight > 0 else { return 0 }
    // A step whose layout puts no label in the room above is no use.
    let more = (1...LabelRoom.steps).map { steps -> LabelRoom.Need? in
      let tried = layout(steps)
      return tried.highest < 0 ? tried.need : nil
    }
    return LabelRoom.stepsWanted(now.need, more, lastResort: LabelRoom.steps - 1) * step
  }

  /// What a picture has where the screen has nothing: the analyzer's black, or the light sheet.
  static func ground(_ theme: PictureTheme) -> UInt32 {
    theme == .light ? LightPicture.sheetPixel : PeakPicture.black
  }

  /// The hold's drawing `pixels` left clear where it shows only the `ground` in the room above the screen, its top
  /// `band` rows, all ground already (a line's edge): the first row of them with anything drawn, `band` when none has.
  static func clearGround(_ pixels: inout [UInt32]?, band: Int, width: Int, ground: UInt32) -> Int {
    guard band > 0, pixels != nil else { return band }
    var first = band
    for y in 0..<band {
      for i in (y * width)..<((y + 1) * width) where pixels![i] != 0 {
        if PeakPicture.shown(pixels![i], over: ground) == ground {
          pixels![i] = 0
        } else if first == band {
          first = y
        }
      }
    }
    return first
  }

  /// How many of the top `band` rows of a picture's `pixels` show nothing but its `ground`, in whole pixels of the
  /// screen (`scale`): the room above the screen its labels leave unused.
  static func unusedRows(_ pixels: [UInt32], band: Int, width: Int, scale: Int, ground: UInt32) -> Int {
    let lit = (0..<band).first { y in pixels[(y * width)..<((y + 1) * width)].contains { $0 != ground } }
    return (lit ?? band) / scale * scale
  }

  private static func still(
    _ screen: Snapshot, caption: Caption, options: GIFOptions, peaks: PeakHold.State?, labels: LabelMemory?, above: Int,
    keeping: Keeping
  ) -> Snapshot {
    let scale = min(max(options.scale, 1), 4)
    let width = screen.width * scale
    var strip = CaptionStrip(width: width, scale: scale, options: options)
    let screenHeight = screen.height * scale
    // `above`: room for the labels above the screen, in its pixels, its ground (`LabelRoom`): with labels only.
    let band = peaks != nil ? options.labelRoom(above) * scale : 0
    let picked = band + screenHeight
    var unused = keeping == .all ? 0 : band
    let ground = Self.ground(options.theme)
    let drawn = options.theme == .light ? LightPicture.Painter().picture(of: screen) : screen
    var pixels = [UInt32](repeating: ground, count: width * (picked + (strip?.height ?? 0)))
    for y in 0..<screenHeight {
      let row = (y / scale) * screen.width
      for x in 0..<width { pixels[(y + band) * width + x] = drawn.pixels[row + x / scale] }
    }
    let across = ScreenState.of(screen).peaksWidth(screen.width) * scale
    if let look = options.peaks, let peaks, across > 0 {
      let hold = PeakPicture(
        width: width, height: picked, scale: scale, look: look, locale: options.locale, timeZone: options.timeZone,
        above: band, theme: options.theme)
      // None over a keypad, and only the graph left of a menu, as the window draws it.
      let drawn = hold.pixels(for: peaks, memory: labels)
      for (i, pixel) in drawn.enumerated() where pixel != 0 && i % width < across {
        pixels[i] = PeakPicture.shown(pixel, over: pixels[i])
      }
      if keeping != .all { unused = unusedRows(pixels, band: band, width: width, scale: scale, ground: ground) }
    }
    if case .rows(let rows) = keeping {
      let over = band - max(0, rows) * scale
      guard unused >= over else {
        return still(screen, caption: caption, options: options, peaks: peaks, labels: nil, above: rows, keeping: .all)
      }
      unused = max(0, over)
    }
    if let words = strip?.words(caption), let colors = strip?.pixels(for: words) {
      for (i, color) in colors.enumerated() { pixels[picked * width + i] = color }
    }
    if strip == nil, let mark = options.speedMark {
      let corner = CaptionStrip.badgeCorner(on: screen)
      CaptionStrip.badge(
        mark, scale: scale, width: width, right: corner.right * scale, top: corner.top * scale + band,
        theme: options.theme
      )
        .cover(&pixels, rows: 0..<picked, width: width) { $0 }
    }
    if unused > 0 { pixels.removeFirst(unused * width) }
    return Snapshot(width: width, height: pixels.count / width, pixels: pixels)
  }

  /// The hold's pixels as far across as `across` (none at 0), `width` to a row.
  static func cut(_ pixels: [UInt32]?, across: Int, width: Int) -> [UInt32]? {
    guard let pixels, across > 0 else { return nil }
    guard across < width else { return pixels }
    var cut = pixels
    for i in cut.indices where i % width >= across { cut[i] = 0 }
    return cut
  }

  // MARK: The moments the GIF shows

  /// A moment of the GIF: seconds of its playing from its start, the frame on the screen, and what the strip says.
  struct Event: Equatable {
    var time: TimeInterval
    var frame: Int
    var caption: Caption
  }

  /// The moments to show: the start, then one each `step` of playing (`stepOfRecording` of the recording) on whole
  /// multiples of that on the clock, none closer than half a step (and the shortest image) to the start or the end;
  /// each the frame on the screen then. With a pause at the end, the end once more, held for it.
  static func timeline(_ clip: Clip, frames: [RecordedFrame], options: GIFOptions) -> [Event] {
    guard !frames.isEmpty else { return [] }
    let speed = options.playingSpeed
    let real = options.stepOfRecording
    let window = max(1, real)
    let start = clip.start.timeIntervalSinceReferenceDate
    let end = clip.end.timeIntervalSinceReferenceDate
    var instants = [clip.start]
    var n = (start / real).rounded(.down) + 1
    let edge = max(real / 2, GIFOptions.shortest * speed)
    if n * real - start < edge { n += 1 }
    while n * real <= end - edge {
      instants.append(Date(timeIntervalSinceReferenceDate: n * real))
      n += 1
    }
    var events: [Event] = []
    var frame = 0
    func onScreen(_ moment: Date) -> Int {
      while frame + 1 < frames.count, frames[frame + 1].time <= moment { frame += 1 }
      return frame
    }
    for instant in instants {
      events.append(
        Event(
          time: instant.timeIntervalSince(clip.start) / speed, frame: onScreen(instant),
          caption: clip.caption(at: instant, window: window)))
    }
    // Every frame: the last picture, when it came after the last moment (a recording stopped just after it), shown too,
    // at its own time or the shortest image after the moment before, the GIF that much longer if need be. With pictures
    // a step of the recording apart or more, each is in the GIF then, none left out.
    if options.framesPerSecond == nil, options.pauseAtEnd <= 0, let last = frames.last, let previous = events.last,
      previous.frame < frames.count - 1,
      last.time > instants[instants.count - 1], last.time <= clip.end
    {
      let at = max(last.time.timeIntervalSince(clip.start) / speed, previous.time + GIFOptions.shortest)
      events.append(
        Event(time: at, frame: frames.count - 1, caption: clip.caption(at: last.time, window: window)))
    }
    if options.pauseAtEnd > 0 {
      events.append(
        Event(
          time: clip.duration / speed, frame: onScreen(clip.end),
          caption: clip.caption(at: clip.end, window: window, ended: options.pauseAtEnd > 1)))
    }
    return events
  }

  // MARK: What changed

  /// The rows from the first where the pixels differ to the last, or nil when none do.
  static func changedRows<Pixel: Equatable>(_ old: [Pixel], _ new: [Pixel], width: Int, height: Int) -> Range<Int>? {
    var first = -1
    var last = -1
    old.withUnsafeBufferPointer { old in
      new.withUnsafeBufferPointer { new in
        for y in 0..<height {
          let row = y * width
          guard memcmp(old.baseAddress! + row, new.baseAddress! + row, width * MemoryLayout<Pixel>.stride) != 0 else {
            continue
          }
          if first < 0 { first = y }
          last = y
        }
      }
    }
    return first < 0 ? nil : first..<(last + 1)
  }

  // MARK: Encoding

  /// An image of the GIF: the rows it covers, across the whole width, and its compressed pixels.
  struct Image {
    var rows: Range<Int>
    var codeSize: Int
    var data: [UInt8]
    var time: TimeInterval
  }

  /// The image of the rows that changed, its codes just wide enough for the colours in it.
  static func encode(_ own: [UInt8], rows: Range<Int>, time: TimeInterval, lzw: inout LZWEncoder) -> Image {
    let codeSize = LZWEncoder.codeSize(for: Int(own.max() ?? 0) + 1)
    return Image(rows: rows, codeSize: codeSize, data: lzw.encode(own, codeSize: codeSize), time: time)
  }

  /// The whole file: header, colours, the loop (or none, to play once), a comment, the images with their delays.
  static func file(
    _ images: [Image], palette: [UInt32], width: Int, height: Int, duration: TimeInterval, loops: Bool = true,
    comment: String?
  ) -> Data {
    var out = header(palette: palette, width: width, height: height, loops: loops, comment: comment)
    for (k, image) in images.enumerated() {
      out += bytes(of: image, next: k + 1 < images.count ? images[k + 1].time : duration, width: width)
    }
    out.append(0x3B)
    return Data(out)
  }

  /// Data in sub-blocks of at most 255 bytes, then the end of them.
  static func blocks(_ bytes: [UInt8], into out: inout [UInt8]) {
    var at = 0
    while at < bytes.count {
      let n = min(255, bytes.count - at)
      out.append(UInt8(n))
      out += bytes[at..<(at + n)]
      at += n
    }
    out.append(0)
  }

  /// Where an image's first row is in its bytes (`bytes(of:next:width:)`), two of them: after its graphic control, its
  /// separator and its left edge.
  static let rowInImage = 8 + 1 + 2

  /// An image as the file holds it, shown until `next` (its delay): kept under the next image, no transparent colour.
  static func bytes(of image: Image, next: TimeInterval, width: Int) -> [UInt8] {
    var out: [UInt8] = []
    func le16(_ value: Int) { out += [UInt8(value & 0xFF), UInt8(value >> 8 & 0xFF)] }
    func centiseconds(_ seconds: TimeInterval) -> Int { Int((seconds * 100).rounded()) }
    let delay = min(max(centiseconds(next) - centiseconds(image.time), 2), 65535)
    // Graphic control: kept under the next image (disposal 1), the delay, no transparent colour.
    out += [0x21, 0xF9, 0x04, 0x04]
    le16(delay)
    out += [0, 0]
    out.append(0x2C)
    le16(0)
    le16(image.rows.lowerBound)
    le16(width)
    le16(image.rows.count)
    out.append(0)
    out.append(UInt8(image.codeSize))
    blocks(image.data, into: &out)
    return out
  }

  /// The file's start: header, colours, the loop (or none, to play once), a comment.
  static func header(palette: [UInt32], width: Int, height: Int, loops: Bool, comment: String?) -> [UInt8] {
    var out: [UInt8] = []
    func le16(_ value: Int) { out += [UInt8(value & 0xFF), UInt8(value >> 8 & 0xFF)] }
    let largest = max(palette.count - 1, 1)
    var tableBits = 1
    while 1 << tableBits <= largest { tableBits += 1 }

    out += Array("GIF89a".utf8)
    le16(width)
    le16(height)
    out += [0x80 | 0x70 | UInt8(tableBits - 1), 0, 0]  // a global colour table, 8 bits a colour
    for i in 0..<(1 << tableBits) {
      let (r, g, b) = i < palette.count ? Snapshot.rgb(palette[i]) : (0, 0, 0)
      out += [r, g, b]
    }
    if loops { out += [0x21, 0xFF, 0x0B] + Array("NETSCAPE2.0".utf8) + [0x03, 0x01, 0x00, 0x00, 0x00] }  // forever
    if let comment, !comment.isEmpty {
      out += [0x21, 0xFE]
      blocks(Array(comment.utf8), into: &out)
    }
    return out
  }
}

/// The GIF's colours, in the order they first appear. A GIF holds 256; a colour beyond those (which a tinySA's screen
/// never has) takes the nearest one.
struct Palette {
  private(set) var colors: [UInt32] = []
  private var indices: [UInt32: UInt8] = [:]
  private var lastColor: UInt32?
  private var lastIndex: UInt8 = 0

  mutating func index(_ color: UInt32) -> UInt8 {
    if color == lastColor { return lastIndex }
    let index: UInt8
    if let known = indices[color] {
      index = known
    } else if colors.count < 256 {
      index = UInt8(colors.count)
      colors.append(color)
      indices[color] = index
    } else {
      index = nearest(color)
      indices[color] = index
    }
    lastColor = color
    lastIndex = index
    return index
  }

  private func nearest(_ color: UInt32) -> UInt8 {
    let (r, g, b) = Snapshot.rgb(color)
    var best = 0
    var bestDistance = Int.max
    for (i, other) in colors.enumerated() {
      let (r2, g2, b2) = Snapshot.rgb(other)
      let distance = (Int(r) - Int(r2)) * (Int(r) - Int(r2)) + (Int(g) - Int(g2)) * (Int(g) - Int(g2))
        + (Int(b) - Int(b2)) * (Int(b) - Int(b2))
      if distance < bestDistance {
        best = i
        bestDistance = distance
      }
    }
    return UInt8(best)
  }
}

extension Optional where Wrapped == Range<Int> {
  /// The rows from the first of both to the last of both.
  func spanning(_ other: Range<Int>) -> Range<Int> {
    guard let self else { return other }
    return min(self.lowerBound, other.lowerBound)..<max(self.upperBound, other.upperBound)
  }
}
