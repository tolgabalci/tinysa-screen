import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// Labels leaving keep their piece of the held line until they're gone, fading together, however long they wait for
/// their sound: with a 10 s peak hold on a real reader's recordings, the sonar on, the queue run on the recording's own
/// clock (no sound played, no real wait), every label leaving drawn has its piece at its opacity, and no sound waits
/// past the catch-up's bound. `scripts/scenarios.sh leaving-replay`, the GIFs in TINYSA_SCREEN_SIGNALS (a reader's
/// raw recordings), pictures of the busiest moment into TINYSA_SCREEN_TEST_PICTURES.
@MainActor
final class LeavingLinesReplayTests: XCTestCase {
  func testLeavingLabelsKeepTheirLineOnARealRecording() throws {
    try XCTSkipUnless(
      ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh leaving-replay")
    guard let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_SIGNALS"] else {
      throw XCTSkip("TINYSA_SCREEN_SIGNALS names no folder of recordings")
    }
    let urls = try FileManager.default.contentsOfDirectory(atPath: folder).sorted().filter { $0.hasSuffix(".gif") }
      .map { URL(fileURLWithPath: folder).appendingPathComponent($0) }
    XCTAssertFalse(urls.isEmpty)
    let ping = try XCTUnwrap(PeakSounds.queued("Sonar Multipath"))
    let back = try XCTUnwrap(PeakSounds.queued("Sonar Return"))
    for url in urls {
      let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 960, height: 640), styleMask: [.titled], backing: .buffered,
        defer: false)
      let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
      view.peakReadouts = .labels
      window.contentView = view
      var now: CFTimeInterval = 0
      view.peaksClock = { now }
      let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
      let hold = PeakHold(readsLabels: false)
      hold.window = 10
      var queue = PeakSoundQueue()
      var happened: [PeakSoundQueue.Event: TimeInterval] = [:]
      var gone: [Int: NewLabels.Gone] = [:]
      var (scale, graph): (GraphScale?, Graph?) = (nil, nil)
      var (waits, missing, mismatched, busiest, pictures, left, sounded) = (0.0, 0, 0, 0, 0, 0, 0)
      var time = 0.0
      func play(until t: TimeInterval) {
        while let due = queue.nextStart, due <= t + 0.001 {
          now = max(due, now)
          let turn = queue.start(now: now) { event in
            if event.enter { return view.labelShows(event.label) }
            guard let label = gone[event.label] else { return true }
            return !view.labelOnGraph(event.label) && !view.labelShowsAgain(label)
          }
          for event in turn.dropped where !event.enter { gone[event.label] = nil }
          guard let start = turn.start else { continue }
          sounded += 1
          waits = max(waits, now - (happened[start.event] ?? now))
          let sound = start.event.enter ? ping : back
          let light = PeakSounds.light(enter: start.event.enter, lasting: sound.finishes[start.version] / start.rate)
          if start.event.enter { view.startWash(start.event.label, light) } else { view.startFade(start.event.label, light) }
        }
      }
      for k in 0..<CGImageSourceGetCount(source) {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, k, nil) as? [String: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary as String] as? [String: Any]
        defer { time += (gif?[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double) ?? 0.1 }
        guard let image = CGImageSourceCreateImageAtIndex(source, k, nil), let snapshot = Snapshot(image) else { continue }
        if graph == nil { graph = Graph.find(on: snapshot) }
        if scale == nil, let graph { scale = GraphScale.read(graph, on: snapshot) }
        guard let scale else { continue }
        play(until: time)
        now = time
        hold.add(snapshot, at: start.addingTimeInterval(time), labels: scale)
        view.show(image)
        let changes = view.showPeaks(
          hold.state, at: start.addingTimeInterval(time), waits: true, leavesWait: true)
        var events: [(PeakSoundQueue.Sound, PeakSoundQueue.Event)] = changes.entered.map {
          (ping, PeakSoundQueue.Event(label: $0, enter: true))
        }
        for label in changes.left {
          left += 1
          if queue.cut(label.id, now: now, ending: PeakSounds.ending) != nil {
            view.startFade(label.id, PeakSounds.light(enter: false, lasting: PeakSounds.ending))
          } else if queue.removeEnter(of: label.id) {
            view.startFade(label.id)
          } else {
            gone[label.id] = label
            events.append((back, PeakSoundQueue.Event(label: label.id, enter: false)))
          }
        }
        for (_, event) in events { happened[event] = time }
        queue.add(events, at: time)
        play(until: time)
        view.displayIfNeeded()
        // Every label leaving drawn has its piece of the line, at its opacity.
        let (drawn, pieces) = (view.leavingDrawn, view.leavingPieces)
        if drawn.count != pieces.count { missing += abs(drawn.count - pieces.count) }
        if drawn.sorted() != pieces.sorted() { mismatched += 1 }
        if drawn.count > busiest, drawn.count >= 2 {
          busiest = drawn.count
          if let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_TEST_PICTURES"],
            let picture = Showcase.picture(of: window)
          {
            let name = url.deletingPathExtension().lastPathComponent
            let out = URL(fileURLWithPath: folder).appendingPathComponent("leaving-\(name)-busiest.png")
            if let destination = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil) {
              CGImageDestinationAddImage(destination, picture, nil)
              CGImageDestinationFinalize(destination)
              pictures += 1
            }
          }
        }
      }
      print(
        String(
          format: "LEAVING %@: %d labels left, %d sounds, at most %d leaving at once, longest wait %.1f s, %d pieces missing, %d frames mismatched",
          url.lastPathComponent, left, sounded, busiest, waits, missing, mismatched))
      XCTAssertGreaterThan(left, 10, url.lastPathComponent)
      XCTAssertEqual(missing, 0, "\(url.lastPathComponent): every label leaving with its piece of the line")
      XCTAssertEqual(mismatched, 0, "\(url.lastPathComponent): each piece at its label's opacity")
      XCTAssertLessThanOrEqual(waits, PeakSoundQueue.late + 2.5, "\(url.lastPathComponent): the catch-up's bound")
    }
  }
}
