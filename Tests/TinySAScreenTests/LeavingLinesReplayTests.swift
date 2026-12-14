import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// Labels leaving keep their piece of the held line until they're gone, fading together (at once while leaving plays
/// no sound, `PeakSounds.leavesSound`, else with their sound): with a 10 s peak hold on a real reader's recordings,
/// the sonar on, the queue run on the recording's own clock (no sound played, no real wait), every label leaving drawn
/// has its piece at its opacity. `scripts/scenarios.sh leaving-replay`, the GIFs in TINYSA_SCREEN_SIGNALS (a reader's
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
    let ping = try XCTUnwrap(PeakSounds.queued("Sonar"))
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
          hold.state, at: start.addingTimeInterval(time), waits: true, leavesWait: PeakSounds.leavesSound)
        var events: [(PeakSoundQueue.Sound, PeakSoundQueue.Event)] = changes.entered.map {
          (ping, PeakSoundQueue.Event(label: $0, enter: true))
        }
        for label in changes.left {
          left += 1
          if !PeakSounds.leavesSound {
            view.startFade(label.id)  // no leave sound: at once, with those leaving with it
          } else if queue.cut(label.id, now: now, ending: PeakSounds.ending) != nil {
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
        // Each piece of the line drawn is a label's leaving, at its opacity; a label whose peak is on the line now
        // draws none.
        let (drawn, pieces) = (view.leavingDrawn, view.leavingPieces)
        var left = drawn
        for piece in pieces {
          if let k = left.firstIndex(of: piece) { left.remove(at: k) } else { mismatched += 1 }
        }
        missing += left.count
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
          format: "LEAVING %@: %d labels left, %d sounds, at most %d leaving at once, longest wait %.1f s, %d with no piece (its peak on the line), %d pieces with no label",
          url.lastPathComponent, left, sounded, busiest, waits, missing, mismatched))
      XCTAssertGreaterThan(left, 10, url.lastPathComponent)
      XCTAssertEqual(mismatched, 0, "\(url.lastPathComponent): each piece a label's, at its opacity")
    }
  }

  /// Every peak's piece of the held line, on a reader's recordings, is the whole peak as the line draws it: from its
  /// top down on both sides, however narrow the peak, flat its top or steep its edges, while the line holds its top.
  /// Gone, it's drawn out of the line as it is in the next picture and into it again, never hanging in the air.
  func testEveryPeaksPieceIsTheWholePeak() throws {
    try XCTSkipUnless(
      ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh leaving-replay")
    guard let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_SIGNALS"] else {
      throw XCTSkip("TINYSA_SCREEN_SIGNALS names no folder of recordings")
    }
    let urls = try FileManager.default.contentsOfDirectory(atPath: folder).sorted().filter { $0.hasSuffix(".gif") }
      .map { URL(fileURLWithPath: folder).appendingPathComponent($0) }
    for url in urls {
      let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
      let hold = PeakHold(readsLabels: false)
      hold.window = 10
      var (scale, graph): (GraphScale?, Graph?) = (nil, nil)
      var (pieces, oneSided, letGo, leavingDrawn, offTheLine) = (0, 0, 0, 0, 0)
      var keptByColumn: [Int: PeakHold.LineKept] = [:]
      var time = 0.0
      var example: String?
      for k in 0..<CGImageSourceGetCount(source) {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, k, nil) as? [String: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary as String] as? [String: Any]
        defer { time += (gif?[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double) ?? 0.1 }
        guard let image = CGImageSourceCreateImageAtIndex(source, k, nil), let snapshot = Snapshot(image) else { continue }
        if graph == nil { graph = Graph.find(on: snapshot) }
        if scale == nil, let graph { scale = GraphScale.read(graph, on: snapshot) }
        guard let scale else { continue }
        hold.add(snapshot, at: Date(timeIntervalSinceReferenceDate: 800_000_000 + time), labels: scale)
        guard let state = hold.state else { continue }
        let rows = state.lineRows
        // Each peak gone since the last picture: its kept piece, drawn over the line now, out of it and into it.
        for (column, kept) in keptByColumn where !state.peaks.contains(where: { abs($0.column - column) <= 3 }) {
          let runs = PeakHold.standing(kept, over: rows)
          guard let first = runs.first?.first, let last = runs.last?.last else { continue }
          leavingDrawn += 1
          // Where a line is drawn at its ends (none at the graph's edge, or under the tinySA's menu).
          func off(_ p: (i: Int, row: Int)) -> Bool {
            rows.indices.contains(p.i) && rows[p.i] != nil && rows[p.i] != p.row
          }
          if off(first) || off(last) {
            offTheLine += 1
            if let out = ProcessInfo.processInfo.environment["PIECES_LOG"], let h = FileHandle(forWritingAtPath: out) {
              let around = max(0, kept.start - 3)...min(rows.count - 1, kept.start + kept.rows.count + 3)
              let text = "OFF \(url.lastPathComponent) kept from \(kept.start): \(kept.rows.map { $0.map(String.init) ?? "-" }), "
                + "now from \(around.lowerBound): \(around.map { rows[$0].map(String.init) ?? "-" }), runs \(runs.map { $0.map { "\($0.i):\($0.row)" } })\n"
              h.seekToEndOfFile()
              h.write(text.data(using: .utf8)!)
              h.closeFile()
            }
          }
        }
        keptByColumn = [:]
        for peak in state.peaks {
          if let kept = PeakHold.kept(rows, under: peak, in: state.graph, scale: state.scale) { keptByColumn[peak.column] = kept }
        }
        for peak in state.peaks {
          let i = peak.column - state.graph.left
          guard let piece = PeakHold.linePiece(rows, under: peak, in: state.graph, scale: state.scale) else {
            letGo += 1
            continue
          }
          pieces += 1
          let pieceTop = piece.compactMap { rows[$0] }.min() ?? Int.max
          func goesOn(_ k: Int) -> Bool { rows.indices.contains(k) && rows[k] != nil }
          if (rows[piece.lowerBound] == pieceTop && goesOn(piece.lowerBound - 1))
            || (rows[piece.upperBound] == pieceTop && goesOn(piece.upperBound + 1))
          {
            oneSided += 1
            if example == nil {
              let around = max(0, i - 6)...min(rows.count - 1, i + 6)
              example = "column \(i), piece \(piece), rows \(around): \(around.map { rows[$0].map(String.init) ?? "-" })"
            }
          }
        }
      }
      let summary = "PIECES \(url.lastPathComponent): \(pieces) pieces, \(oneSided) one-sided, \(letGo) let go under"
        + " their peaks, \(leavingDrawn) leaving drawn, \(offTheLine) off the line; \(example ?? "")"
      print(summary)
      if let out = ProcessInfo.processInfo.environment["PIECES_LOG"], let h = FileHandle(forWritingAtPath: out) {
        h.seekToEndOfFile()
        h.write((summary + "\n").data(using: .utf8)!)
        h.closeFile()
      }
      XCTAssertEqual(oneSided, 0, url.lastPathComponent)
      XCTAssertEqual(offTheLine, 0, "\(url.lastPathComponent): every leaving peak grows out of the line")
      XCTAssertGreaterThan(leavingDrawn, 10, url.lastPathComponent)
    }
  }
}
