import AppKit
import ImageIO
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The room above a GIF's picture is what its own labels use, and the editor's preview is the GIF's picture, on real
/// inventories: raw captures (`LabelChurnReplayTests`'
/// folder, TINYSA_SCREEN_CHURN) played through the window's labels into a recorder, as a recording has them, and each
/// made into GIFs whose every frame is looked through for its highest label. `scripts/scenarios.sh gif-room`.
/// GIF_ROOM_LIGHT=1 makes the GIFs light, and GIF_ROOM_TIMES makes each dark and light, for their sizes and times.
/// GIF_ROOM_OUT names a folder for the GIFs, and GIF_ROOM_BEFORE one of an earlier run's, whose frames must be these
/// GIFs' but for empty rows on top.
@MainActor
final class GIFRoomReplayTests: XCTestCase {
  func testAGIFsRoomIsWhatItsLabelsUse() throws {
    let env = ProcessInfo.processInfo.environment
    try XCTSkipUnless(env["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh gif-room")
    guard let folder = env["TINYSA_SCREEN_CHURN"] else { throw XCTSkip("TINYSA_SCREEN_CHURN names no folder of captures") }
    let names = try FileManager.default.contentsOfDirectory(atPath: folder).sorted().filter { $0.hasSuffix(".gif") }
    XCTAssertFalse(names.isEmpty)
    let inline = PeakOverlay.inline
    PeakOverlay.inline = true
    defer { PeakOverlay.inline = inline }
    let out = env["GIF_ROOM_OUT"].map { URL(fileURLWithPath: $0) }
    let before = env["GIF_ROOM_BEFORE"].map { URL(fileURLWithPath: $0) }
    // The picture filling its view, a big window with free room, and a small one.
    let views = [CGSize(width: 1800, height: 1200), CGSize(width: 2001, height: 1358), CGSize(width: 960, height: 700)]
    let light = env["GIF_ROOM_LIGHT"] != nil
    ground = GIF.ground(light ? .light : .dark)
    // GIF_ROOM_TIMES: each capture's GIF made that many times, in the big window only, for how long it takes.
    if let times = env["GIF_ROOM_TIMES"].flatMap(Int.init) {
      for name in names {
        let clip = try clip(URL(fileURLWithPath: folder).appendingPathComponent(name), in: views[1])
        var options = GIFOptions(
          scale: 2, showsElapsed: true, showsProgress: true, speed: env["GIF_ROOM_SPEED"].flatMap(Double.init) ?? 5,
          peaks: PeakLook(readouts: .labels, wash: LabelWash(held: 1, fade: 3, strength: 0.55, color: .orange)))
        for k in 1...times {
          for appearance in PictureAppearance.allCases {
            options.appearance = appearance
            let began = Date()
            let gif = try XCTUnwrap(GIF.make(clip, options: options))
            let took = Date().timeIntervalSince(began)
            let colours = try Set(pictures(gif.data).flatMap { Set($0.pixels) }).count
            print(String(
              format: "GIFTIME %@ %@ %d: %.0f s recorded, %d images, %d high, %d colours, %d bytes, %.3f s", name,
              appearance.rawValue, k, clip.duration, gif.images, gif.height, colours, gif.bytes, took))
          }
        }
      }
      return
    }
    for name in names {
      for size in views {
        let clip = try clip(URL(fileURLWithPath: folder).appendingPathComponent(name), in: size)
        if size == views[0] { try stills(clip, name: String(name.dropLast(4)), out: out) }
        for speed in [20.0, 5] {
          // The slower ones with new labels washed and leaving ones fading, as the app's GIFs have them.
          let wash = speed < 20 ? LabelWash(held: 0.5, fade: 1, strength: 0.5, color: .orange) : nil
          var options = GIFOptions(
            scale: 2, showsElapsed: true, showsProgress: true, speed: speed,
            peaks: PeakLook(readouts: .labels, wash: wash), locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "UTC")!)
          options.appearance = light ? .light : .dark
          let began = Date()
          let gif = try XCTUnwrap(GIF.make(clip, options: options))
          let took = Date().timeIntervalSince(began)
          let label = "\(name.dropLast(4))-\(Int(size.width))x\(Int(size.height))-\(Int(speed))x"
          let strip = CaptionStrip(width: gif.width, scale: 2, options: options)?.height ?? 0
          let kept = gif.height - strip - 640
          let frames = try pictures(gif.data)
          let used = frames.map { used($0, room: kept) }.max() ?? 0
          print(String(
            format: "GIFROOM %@: the window's labels took %d, kept %d, used %d, %d images, %.2f s", label,
            clip.labelRoom() * 2, kept, used, gif.images, took))
          XCTAssertEqual(gif.labelRoom * 2, kept, label)
          why(clip, options: options, kept: kept, label: label)
          if env["GIF_ROOM_ONLY_MEASURE"] == nil, wash == nil {
            try preview(clip, options: options, gif: gif, frames: frames, label: label)
          }
          if let out { try gif.data.write(to: out.appendingPathComponent(label + ".gif")) }
          if let before {
            let was = try pictures(Data(contentsOf: before.appendingPathComponent(label + ".gif")))
            XCTAssertEqual(was.count, frames.count, label)
            let cut = (was.first?.height ?? 0) - gif.height
            XCTAssertGreaterThanOrEqual(cut, 0, label)
            for (k, (a, b)) in zip(was, frames).enumerated() where Array(a.pixels.dropFirst(cut * a.width)) != b.pixels {
              XCTFail("\(label): image \(k) isn't the one before with \(cut) rows off its top")
              break
            }
          } else if env["GIF_ROOM_ONLY_MEASURE"] == nil {
            XCTAssertLessThan(kept - used, 2, label)
          }
        }
      }
    }
  }

  /// Programs' pictures of the clip (`GIF.stillWithRoom`) every half a minute: as tall as their labels need, never with
  /// more of them drawn smaller than on the screen's own height.
  private func stills(_ clip: Clip, name: String, out: URL?) throws {
    for scale in [1, 2] {
      let options = GIFOptions(
        scale: scale, showsDate: false, showsTime: false, peaks: PeakLook(readouts: .labels),
        locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "UTC")!)
      var said: [String] = []
      for seconds in stride(from: 20.0, to: clip.duration, by: 30) {
        let moment = clip.start.addingTimeInterval(seconds)
        guard let screen = clip.frame(at: moment)?.snapshot(), let state = clip.peaks(at: moment) else { continue }
        let caption = Caption(clock: moment)
        let flat = GIF.still(screen, caption: caption, options: options, peaks: state)
        let began = Date()
        let roomy = GIF.stillWithRoom(screen, caption: caption, options: options, peaks: state)
        let took = Date().timeIntervalSince(began)
        func need(_ above: Int) -> LabelRoom.Need {
          PeakPicture(
            width: 480 * scale, height: 320 * scale + above, scale: scale, look: options.peaks!, locale: options.locale,
            timeZone: options.timeZone, above: above
          ).labelNeed(state).need
        }
        let room = roomy.height - flat.height
        let (before, after) = (need(0), need(GIF.labelRoomWanted(screen, options: options, peaks: state) * scale))
        XCTAssertLessThanOrEqual(after.weight, before.weight, "\(name) at \(seconds) s")
        said.append(String(
          format: "%.0f s: %d (smaller %d→%d, below %d→%d, far %d→%d, %.0f ms)", seconds, room, before.smaller,
          after.smaller, before.below, after.below, before.far, after.far, took * 1000))
        if let out, room > 0 {
          try flat.png()?.write(to: out.appendingPathComponent("still-\(name)-\(Int(seconds))s-\(scale)x-before.png"))
          try roomy.png()?.write(to: out.appendingPathComponent("still-\(name)-\(Int(seconds))s-\(scale)x-after.png"))
        }
      }
      print("STILLS \(name) at \(scale)x, rows above the screen: " + said.joined(separator: "; "))
    }
  }

  /// The editor's preview, played from the GIF's start, is the GIF: each of its moments the same picture.
  private func preview(_ clip: Clip, options: GIFOptions, gif: GIFResult, frames: [Snapshot], label: String) throws {
    let source = try XCTUnwrap(CGImageSourceCreateWithData(gif.data as CFData, nil))
    var (ends, time): ([Double], Double) = ([], 0)
    for k in frames.indices {
      let info = (CGImageSourceCopyPropertiesAtIndex(source, k, nil) as? [String: Any])?[
        kCGImagePropertyGIFDictionary as String] as? [String: Any]
      time += (info?[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double) ?? 0
      ends.append(time)
    }
    let above = options.labelRoom(clip.labelRoom())
    let memory = LabelMemory()
    if let window = clip.labels(at: clip.start) { memory.seed(window, scale: 2, above: CGFloat(above * 2)) }
    var (same, moments, taller) = (0, 0, 0)
    for event in GIF.timeline(clip, frames: clip.frames, options: options) {
      guard let screen = clip.frames[event.frame].snapshot() else { continue }
      let peaks = clip.peaks(at: event.caption.clock)
      let still = GIF.still(
        screen, caption: event.caption, options: options, peaks: peaks, labels: memory, above: above, shown: gif.labelRoom)
      let shown = frames[min(ends.firstIndex { $0 > event.time + 0.005 } ?? frames.count - 1, frames.count - 1)]
      moments += 1
      if still == shown { same += 1 }
      // Scrubbed to: laid out afresh, the same size.
      if moments % 20 == 0 {
        let scrubbed = GIF.still(
          screen, caption: event.caption, options: options, peaks: peaks, above: above, shown: gif.labelRoom)
        if scrubbed.height != gif.height { taller += 1 }
      }
    }
    print("  preview \(label): the GIF's picture at \(same) of \(moments) moments")
    XCTAssertEqual(same, moments, label)
    XCTAssertEqual(taller, 0, label)
  }

  /// The window's labels where they took the most room, against the GIF's own layout then.
  private func why(_ clip: Clip, options: GIFOptions, kept: Int, label: String) {
    guard let most = clip.labelPlaces.min(by: { a, b in
      (a.boxes.values.map(\.minY).min() ?? 0) < (b.boxes.values.map(\.minY).min() ?? 0)
    }), let top = most.boxes.min(by: { $0.value.minY < $1.value.minY }) else { return }
    let next = clip.labelPlaces.first { $0.time > most.time }?.time ?? clip.end
    let events = GIF.timeline(clip, frames: clip.frames, options: options)
    let picture = PeakPicture(
      width: 960, height: 640 + kept, scale: 2, look: options.peaks!, locale: options.locale, timeZone: options.timeZone,
      above: kept)
    let memory = LabelMemory()
    if let window = clip.labels(at: clip.start) { memory.seed(window, scale: 2, above: CGFloat(kept)) }
    var said: [String] = []
    var last: PeakHold.State?
    for event in events {
      guard let state = clip.peaks(at: event.caption.clock), state != last else { continue }
      last = state
      let labelled = PeakHold.forLabels(state)
      let layout = picture.labelLayout(labelled, memory: memory)
      guard event.caption.clock >= most.time, event.caption.clock < next || said.isEmpty else { continue }
      let highest = zip(labelled.peaks, layout.places).min { $0.1.rect.minY < $1.1.rect.minY }
      let same = zip(labelled.peaks, layout.places).first { $0.0.number == top.key }?.1.rect
      said.append(String(
        format: "GIF at %.1f s: its highest #%d at %.0f, that label at %@", event.caption.clock.timeIntervalSince(clip.start),
        highest?.0.number ?? 0, ((highest?.1.rect.minY ?? 0) - CGFloat(kept)) / 2,
        same.map { String(format: "%.0f, %.0f high", ($0.minY - CGFloat(kept)) / 2, $0.height / 2) } ?? "none"))
    }
    print(String(
      format: "  the window's most: #%d at %.0f, %.0f high, from %.1f s for %.1f s; ", top.key, top.value.minY,
      top.value.height, most.time.timeIntervalSince(clip.start), next.timeIntervalSince(most.time))
      + said.prefix(2).joined(separator: "; "))
  }

  /// A raw capture as the window recorded it: its frames, its hold and its labels' places in a view of `size`.
  private func clip(_ url: URL, in size: CGSize) throws -> Clip {
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let view = ScreenView(frame: NSRect(origin: .zero, size: size))
    view.peakReadouts = .labels
    window.contentView = view
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    var now = 0.0
    view.peaksClock = { now }
    let recorder = FrameRecorder()
    view.labelsNoted = { recorder.noteLabels($0.at(start.addingTimeInterval(now))) }
    let hold = PeakHold(readsLabels: false)
    hold.window = 60
    hold.peakCount = 15
    let id = recorder.begin(at: start, longest: 24 * 3600, uncapped: true)  // the whole capture
    var (scale, graph): (GraphScale?, Graph?) = (nil, nil)
    for k in 0..<CGImageSourceGetCount(source) {
      let gif = (CGImageSourceCopyPropertiesAtIndex(source, k, nil) as? [String: Any])?[
        kCGImagePropertyGIFDictionary as String] as? [String: Any]
      let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double) ?? 0.1
      defer { now += delay }
      guard let image = CGImageSourceCreateImageAtIndex(source, k, nil), let snapshot = Snapshot(image) else { continue }
      if graph == nil { graph = Graph.find(on: snapshot) }
      if scale == nil, let graph { scale = GraphScale.read(graph, on: snapshot) }
      let time = start.addingTimeInterval(now)
      recorder.add(snapshot, at: time)
      guard let scale else { continue }
      hold.add(snapshot, at: time, labels: scale)
      recorder.notePeaks(hold.state, at: time)
      view.show(image)
      _ = view.showPeaks(hold.state, at: time)
      view.displayIfNeeded()
      RunLoop.main.run(until: Date().addingTimeInterval(0.002))  // the labels' room made (`ScreenView.roomChanged`)
      view.displayIfNeeded()
    }
    return try XCTUnwrap(recorder.end(id, at: start.addingTimeInterval(now)))
  }

  private func pictures(_ gif: Data) throws -> [Snapshot] {
    let source = try XCTUnwrap(CGImageSourceCreateWithData(gif as CFData, nil))
    return (0..<CGImageSourceGetCount(source)).compactMap { k in
      autoreleasepool { CGImageSourceCreateImageAtIndex(source, k, nil).flatMap { Snapshot($0) } }
    }
  }

  /// What the GIFs have where nothing is drawn.
  private var ground = PeakPicture.black

  /// How many of the top `room` rows there are from the first that isn't all ground.
  private func used(_ picture: Snapshot, room: Int) -> Int {
    for y in 0..<max(0, room)
    where picture.pixels[(y * picture.width)..<((y + 1) * picture.width)].contains(where: { $0 != ground }) {
      return room - y
    }
    return 0
  }
}
