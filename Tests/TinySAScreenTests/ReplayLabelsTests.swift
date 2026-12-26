import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// A replay shows the labels as the window had them: raw captures (TINYSA_SCREEN_CHURN, the first REPLAY_SECONDS, 300,
/// of each) played through the window as they came, then replayed in it at 20 times that speed as the app does, its
/// layouts off the main thread, every drawing looked at. `scripts/scenarios.sh replay-labels`. REPLAY_SIZE the view's
/// size (1756x1341), REPLAY_PICTURES a folder for a picture of the longest arrow.
@MainActor
final class ReplayLabelsTests: XCTestCase {
  private struct Label: Equatable {
    var words: String
    /// Its box in the screen's pixels, from the picture's top left.
    var box: CGRect

    func isWhere(_ other: Label) -> Bool {
      abs(box.midX - other.box.midX) < 1 && abs(box.midY - other.box.midY) < 1
    }
  }

  /// The longest arrow of the layouts, noted on their own thread.
  private final class Longest: @unchecked Sendable {
    private let lock = NSLock()
    private var most: CGFloat = 0
    func note(_ length: CGFloat) { lock.withLock { most = max(most, length) } }
    var longest: CGFloat { lock.withLock { most } }
  }

  /// What a replay drew.
  private struct Replayed {
    var drawings = 0
    /// Labels at each picture's end, those in the same place as when it came (within a pixel), and those not drawn.
    var (labels, same, missing) = (0, 0, 0)
    /// Arrows over 4 of their labels' heights, and the longest, in heights.
    var (long, longest) = (0, CGFloat(0))
    var (asDrawn, laidOut) = (0, 0)
    /// Leaving labels under a label shown, in how many drawings.
    var under = 0
    /// Pictures with a label not whole in the view.
    var outside = 0
    /// The live screen's labels where they were before the replay.
    var back = 0
    var said: String {
      String(
        format: "%d drawings, %d of %d labels where they were (%.1f%%), %d not drawn, %d arrows over 4 heights, the longest %.1f; %d drawings as they were, %d laid out; %d with a label leaving under another, %d pictures with one cut off; %d live labels back",
        drawings, same, labels, 100 * Double(same) / Double(max(labels, 1)), missing, long, longest, asDrawn, laidOut, under, outside, back)
    }
  }

  func testAReplaysLabelsAreWhereTheWindowHadThem() throws {
    let env = ProcessInfo.processInfo.environment
    try XCTSkipUnless(env["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh replay-labels")
    guard let folder = env["TINYSA_SCREEN_CHURN"] else { throw XCTSkip("TINYSA_SCREEN_CHURN names no folder of captures") }
    let names = try FileManager.default.contentsOfDirectory(atPath: folder).sorted().filter { $0.hasSuffix(".gif") }
    XCTAssertFalse(names.isEmpty)
    let size = env["REPLAY_SIZE"].map { $0.split(separator: "x").compactMap { Double($0) } } ?? [1756, 1341]
    let inline = PeakOverlay.inline
    defer {
      PeakOverlay.inline = inline
      PeakOverlay.drewLabels = nil
    }
    for name in names {
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: size[0], height: size[1]), styleMask: [.titled], backing: .buffered,
        defer: false)
      window.isReleasedWhenClosed = false
      let view = ScreenView(frame: NSRect(x: 0, y: 0, width: size[0], height: size[1]))
      defer {
        // Nothing of this capture's is drawn in the next one's time: a layout still under way draws as it comes back, and
        // `drewLabels` took this view's labels for the next one's (15 of them "not drawn" in one picture).
        finish(view)
        view.showPeaks(nil, continuing: false)
        settle(view)
        window.close()
      }
      view.peakReadouts = .labels
      window.contentView = view
      var boxes: [(CGRect, String)] = []
      // The labels as last drawn, by the picture as it is now: a drawing that asks for more room comes just before the
      // picture goes where it leaves it.
      var last: [Label] {
        guard let picture = view.layer?.sublayers?.first(where: { $0.name == "picture" })?.frame else { return [] }
        let scale = picture.width / 480
        return boxes.map { box, words in
          Label(
            words: words,
            box: CGRect(
              x: (box.minX - picture.minX) / scale, y: (picture.maxY - box.maxY) / scale, width: box.width / scale,
              height: box.height / scale))
        }
      }
      var (under, outside) = (false, false)
      PeakOverlay.drewLabels = { [unowned view] drawn, leaving, _ in
        boxes = drawn
        outside = drawn.contains { !view.bounds.insetBy(dx: -1, dy: -1).contains($0.0) }
        under = leaving.contains { ghost in
          ghost.2 > 0 && drawn.contains { $0.0.insetBy(dx: 1, dy: 1).intersects(ghost.0.insetBy(dx: 1, dy: 1)) }
        }
      }
      // As it came.
      PeakOverlay.inline = true
      let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
      var came: [Date: [Label]] = [:]
      var longestLive: CGFloat = 0
      let clip = try record(
        URL(fileURLWithPath: folder).appendingPathComponent(name), in: view, from: start,
        seconds: env["REPLAY_SECONDS"].flatMap(Double.init) ?? 300
      ) { time in
        came[time] = last
        guard let layer = view.layer, let height = last.map(\.box.height).max() else { return }
        longestLive = max(longestLive, (arrows(in: layer).max() ?? 0) / (height * view.pictureArea.width / 480))
      }
      let live = clip.peaks(at: clip.end)
      PeakOverlay.inline = false
      view.peaksClock = CACurrentMediaTime

      func replay(_ clip: Clip) throws -> Replayed {
        var now = Replayed()
        // The live screen, its labels laid out.
        func showLive() -> [Label] {
          view.showPeaks(live, continuing: false)
          finish(view)
          return last
        }
        let labels = showLive()
        let before = view.replayed
        let layer = try XCTUnwrap(view.layer)
        func look() {
          view.displayIfNeeded()
          now.drawings += 1
          if under { now.under += 1 }
          let lengths = arrows(in: layer)
          let height = (last.map(\.box.height).max() ?? 24) * view.pictureArea.width / 480
          now.long += lengths.filter { $0 > 4 * height }.count
          guard let most = lengths.max(), most / height > now.longest else { return }
          now.longest = most / height
          guard let out = env["REPLAY_PICTURES"], let picture = Showcase.picture(of: window) else { return }
          let kind = clip.labelPlaces.isEmpty ? "laid-out" : "as-drawn"
          let url = URL(fileURLWithPath: out).appendingPathComponent("\(name.dropLast(4))-\(kind).png")
          guard let png = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
          CGImageDestinationAddImage(png, picture, nil)
          CGImageDestinationFinalize(png)
        }
        let wall = Date()
        for (k, frame) in clip.frames.enumerated() {
          guard let snapshot = frame.snapshot(), let image = snapshot.image() else { continue }
          let next = k + 1 < clip.frames.count ? clip.frames[k + 1].time : .distantFuture
          view.show(image)
          view.showPeaks(
            clip.peaks(at: frame.time), continuing: k > 0, speed: Replay.fastest, at: frame.time,
            replay: .init(labels: clip.labels(before: next)))
          // Each picture's drawn, and the room its labels ask for made, however late (`Replay` waits for the window).
          settle(view)
          look()
          let due = wall.addingTimeInterval(min(next, clip.end).timeIntervalSince(clip.start) / Replay.fastest)
          while Date() < due {
            RunLoop.main.run(until: min(due, Date().addingTimeInterval(0.004)))
            look()
          }
          for label in came[frame.time] ?? [] {
            now.labels += 1
            let shown = last.filter { $0.words == label.words }
            if shown.isEmpty { now.missing += 1 }
            if shown.contains(where: { $0.isWhere(label) }) { now.same += 1 }
          }
          if outside { now.outside += 1 }
        }
        now.asDrawn = view.replayed.asDrawn - before.asDrawn
        now.laidOut = view.replayed.laidOut - before.laidOut
        // The live screen again: its labels where they were.
        let after = showLive()
        now.back = labels.filter { label in after.contains { $0.words == label.words && $0.isWhere(label) } }.count
        XCTAssertEqual(now.back, labels.count, "\(name): the live screen's labels where they were, after a replay")
        return now
      }
      let asDrawn = try replay(clip)
      print("REPLAYED \(name): \(asDrawn.said)")
      XCTAssertEqual(asDrawn.laidOut, 0, name)
      XCTAssertEqual(asDrawn.same, asDrawn.labels, "\(name): every label where the window had it")
      XCTAssertEqual(asDrawn.under, 0, "\(name): no label leaving under one shown")
      XCTAssertEqual(asDrawn.outside, 0, name)
      XCTAssertLessThanOrEqual(asDrawn.longest, longestLive + 0.2, name)
      // The window made smaller since: as they were on the picture, none cut off at the window's top.
      view.setFrameSize(NSSize(width: size[0] * 0.6, height: size[1] * 0.6))
      let smaller = try replay(clip.last(100))
      view.setFrameSize(NSSize(width: size[0], height: size[1]))
      print("SMALLER \(name): \(smaller.said)")
      XCTAssertEqual(smaller.same, smaller.labels, "\(name): in a smaller window")
      XCTAssertEqual(smaller.outside, 0, "\(name): in a smaller window")
      // With none noted (the window hidden meanwhile), laid out again: no arrow across the graph while a layout's on
      // its way, as where a number's last signal was (1.8.1: 148 of 2,376 drawings with one over 4 heights).
      var bare = clip.last(200)
      bare.labelPlaces = []
      let layouts = Longest()
      PeakOverlay.probe = { p in
        layouts.note(p.places.indices.map { i in
          p.places[i].arrowStart.map { hypot($0.x - p.tops[i].x, $0.y - p.tops[i].y) / p.places[i].rect.height } ?? 0
        }.max() ?? 0)
      }
      defer { PeakOverlay.probe = nil }
      let laidOut = try replay(bare)
      print("LAID OUT \(name): \(laidOut.said)")
      XCTAssertEqual(laidOut.asDrawn, 0, name)
      XCTAssertLessThanOrEqual(laidOut.longest, max(layouts.longest, 2) + 1.5, "\(name): longer than any layout's")
    }
  }

  /// The labels drawn, and the picture where the room they ask for has it (`ScreenView.roomChanged`), as the window has
  /// both by the end of a turn.
  private func settle(_ view: ScreenView) {
    let picture = view.layer?.sublayers?.first { $0.name == "picture" }
    let end = Date().addingTimeInterval(1)
    repeat {
      view.drawPeaksNow()
      RunLoop.main.run(until: Date().addingTimeInterval(0.002))
      view.displayIfNeeded()
    } while picture?.frame != view.pictureArea && Date() < end
  }

  /// The labels as they stay: every layout under way back and drawn. Two follow a change of the window's size, seconds
  /// each for a crowd in a debug build, and half a second's wait compared labels of the first with the second's.
  private func finish(_ view: ScreenView) {
    let end = Date().addingTimeInterval(120)
    var quiet = 0
    while quiet < 3, Date() < end {
      settle(view)
      RunLoop.main.run(until: Date().addingTimeInterval(0.05))
      quiet = view.labelsLayingOut ? 0 : quiet + 1
    }
    XCTAssertFalse(view.labelsLayingOut, "a layout still under way after two minutes")
  }

  /// Every arrow drawn in `layer` now, by its length in points, those of labels leaving too.
  private func arrows(in layer: CALayer) -> [CGFloat] {
    (layer.sublayers ?? []).filter { !$0.isHidden }.flatMap { sub -> [CGFloat] in
      guard sub.name == "arrow" else { return arrows(in: sub) }
      guard let to = (sub as? CAShapeLayer)?.path.flatMap({ PeakOverlay.runs(of: $0).first?.first }),
        let from = (sub.sublayers?.first as? CAShapeLayer)?.path.flatMap({ PeakOverlay.runs(of: $0).first?.first })
      else { return [] }
      return [hypot(to.x - from.x, to.y - from.y)]
    }
  }

  /// A raw capture through the window as it came: its frames, its hold and its labels as drawn. `drew` after each
  /// picture.
  private func record(_ url: URL, in view: ScreenView, from start: Date, seconds: Double, drew: (Date) -> Void) throws -> Clip {
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    var now = 0.0
    view.peaksClock = { now }
    let recorder = FrameRecorder()
    recorder.keepRecent = seconds + 60
    view.labelsNoted = { recorder.noteLabels($0.at(start.addingTimeInterval(now + 0.01))) }
    let hold = PeakHold(readsLabels: false)
    hold.window = 60
    hold.peakCount = 15
    let id = recorder.begin(at: start, longest: 24 * 3600, uncapped: true)
    var (scale, graph): (GraphScale?, Graph?) = (nil, nil)
    for k in 0..<CGImageSourceGetCount(source) where now < seconds {
      let gif = (CGImageSourceCopyPropertiesAtIndex(source, k, nil) as? [String: Any])?[
        kCGImagePropertyGIFDictionary as String] as? [String: Any]
      defer { now += (gif?[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double) ?? 0.1 }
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
      settle(view)
      drew(time)
    }
    return try XCTUnwrap(recorder.end(id, at: start.addingTimeInterval(now)))
  }
}
