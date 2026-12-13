import ImageIO
import XCTest

@testable import TinySAKit

/// What a real tinySA showed across its range, span after span, replayed offscreen (`scripts/scenarios.sh bands`).
/// The recordings stay out of the repository, in the folders `TINYSA_SCREEN_BANDS` names (a colon between them): for
/// each span a GIF of the screen at scale 1 (`tinysa-screen capture --no-peaks --scale 1 --fps full --no-strip`, or
/// with the strip, which is cut off), from a few seconds before the span was set, and a line of the folder's
/// `index.txt`: `name|start|stop|…` (`902M`, `100k`,
/// `0`), and `rows<=N` among the rest for a span whose side list must hold no more rows than that. For every span the labels are read within seconds of the change, as the span and levels they show; the side
/// list's rows show a frequency and a level, one row a signal; and the Band menu checks the band the span is, or none.
/// 1.8.0: six spans of 29 went unread in the app for the 28 s after the change (868 MHz, 2.4 GHz, ADS-B, 5.15–5.35 GHz,
/// 0–6 GHz, 1 MHz at 915 MHz), and 5 GHz for minutes.
final class BandsTests: XCTestCase {
  struct Capture {
    var name: String
    var span: SweepRange
    /// The most rows its side list may end with (`rows<=N` in its line), where it once listed far more.
    var rows: Int?
  }

  /// The longest a new span's labels may take to be read, from the first frame that shows them: a sweep or two of
  /// the slowest span's (0–6 GHz, a few seconds a sweep).
  static let readWithin: TimeInterval = 8

  /// What the labels' layout got wrong, frame by frame, across every recording.
  private var labelFaults: [String] = []

  func testEverySpanReadsAndLists() throws {
    try onlyOnDemand("bands")
    guard let paths = ProcessInfo.processInfo.environment["TINYSA_SCREEN_BANDS"] else {
      throw XCTSkip("TINYSA_SCREEN_BANDS names the folder of the bands' recordings")
    }
    // Several folders, a colon between them: the bands, and the tinySA's other layouts (CENTER and SPAN, kHz spans,
    // 2 dB a division, the waterfall's sizes), each with its own index.txt.
    var report: [String] = []
    for path in paths.split(separator: ":").map(String.init) {
      let folder = URL(fileURLWithPath: path)
      let index = try String(contentsOf: folder.appendingPathComponent("index.txt"), encoding: .utf8)
      var captures: [Capture] = []
      for line in index.split(whereSeparator: \.isNewline) {
        let parts = line.split(separator: "|").map(String.init)
        guard parts.count >= 3, let start = Frequency.parseTyped(parts[1]), let stop = Frequency.parseTyped(parts[2])
        else { continue }
        let rows = parts.dropFirst(3).first { $0.hasPrefix("rows<=") }.flatMap { Int($0.dropFirst(6)) }
        captures.append(Capture(name: parts[0], span: SweepRange(start: start, stop: stop), rows: rows))
      }
      XCTAssertFalse(captures.isEmpty, "no spans in \(path)/index.txt")
      for capture in captures {
        let url = folder.appendingPathComponent("\(capture.name).gif")
        guard FileManager.default.fileExists(atPath: url.path) else { continue }
        report.append(try check(capture, frames: Self.frames(of: url)))
      }
    }
    print(report.joined(separator: "\n"))
    XCTAssertEqual(labelFaults, [], "label placement")
  }

  /// One span's recording: its labels read, its rows, its band. A line for the report.
  private func check(_ capture: Capture, frames: [(screen: Snapshot, time: Date)]) throws -> String {
    let name = capture.name
    let expected = capture.span
    let slack = BandPreset.onScreenSlack(expected)
    func isExpected(_ scale: GraphScale) -> Bool {
      abs(scale.start - expected.start) <= slack && abs(scale.stop - expected.stop) <= slack
    }
    // The labels: read frame by frame, as the window's hold reads them, from the first frame whose labels are the new
    // span's (the frames before show the span before).
    // The change: the first frame whose labels differ from the first frame's (all of it, where it began before).
    var changed: Date?
    var read: (scale: GraphScale, at: Date, graph: Graph)?
    var unread = 0
    var first: Int?
    var levels: [Int: GraphScale] = [:]
    for frame in frames {
      guard let graph = Graph.find(on: frame.screen) else { continue }
      let print = graph.labelPrint(on: frame.screen)
      if first == nil { first = print }
      if changed == nil, print != first { changed = frame.time }
      guard let scale = GraphScale.read(graph, on: frame.screen) else {
        if changed != nil, read == nil { unread += 1 }
        continue
      }
      if isExpected(scale) {
        if read == nil { read = (scale, frame.time, graph) }
        // Its levels: the same at every read of the same labels (AUTO moves the reference level, and the labels
        // with it).
        if let known = levels[print] {
          XCTAssertTrue(known.agrees(with: scale), "\(name): the same labels read alike")
        }
        levels[print] = scale
      } else if read == nil {
        continue  // the span before
      } else {
        XCTFail("\(name): read as \(scale.start)–\(scale.stop) after showing \(expected.start)–\(expected.stop)")
      }
    }
    guard let read else {
      XCTFail("\(name): \(expected.label) never read (\(unread) frames unread)")
      return "\(name): never read"
    }
    let took = max(0, read.at.timeIntervalSince(changed ?? frames.first?.time ?? read.at))
    XCTAssertLessThanOrEqual(took, Self.readWithin, "\(name): read \(took) s after the span showed")
    // A division is the grid's spacing: 24 rows with the small waterfall, more with none, fewer with a bigger one.
    let rows = read.graph.gridRows
    let perDivision = read.scale.perRow * Double(rows.count > 1 ? rows[1] - rows[0] : 24)
    XCTAssertEqual(perDivision, perDivision.rounded(), accuracy: 0.01, "\(name): whole decibels a division")
    // The Band menu: the band the span is, or none.
    let bands = BandPreset.builtIn.flatMap { $0 }
    let onScreen = SweepRange(start: read.scale.start, stop: read.scale.stop)
    let checked = BandPreset.current(of: bands, said: expected, onScreen: onScreen)
    let band = bands.first { $0.range.matches(expected) }
    XCTAssertEqual(checked?.name, band?.name, "\(name): the Band menu's checkmark")
    XCTAssertEqual(
      BandPreset.current(of: bands, said: nil, onScreen: onScreen)?.name, band?.name,
      "\(name): the checkmark from the screen alone")
    // The rows: the frames from the change through a hold told the labels, into a side list.
    let hold = PeakHold(readsLabels: false)
    var log = PeakLog()
    // The labels as a GIF lays them out, frame after frame: none over another, over the tinySA's own words or against
    // its left panel.
    let picture = PeakPicture(width: 480, height: 320, scale: 1, look: PeakLook(readouts: .labels))
    let memory = LabelMemory()
    // Each frame told the scale its own labels read as (`levels`, by the labels' print): a waterfall opened or closed
    // changes the graph's rows and the levels a row stands for, which the window's hold reads again (D2c's sizes).
    var scale = read.scale
    for frame in frames where frame.time >= read.at {
      if let graph = Graph.find(on: frame.screen), let known = levels[graph.labelPrint(on: frame.screen)] { scale = known }
      hold.add(frame.screen, at: frame.time, labels: scale)
      _ = log.update(with: hold.state)
      if let state = hold.state, !state.peaks.isEmpty {
        let rects = picture.labelLayout(state, memory: memory).places.filter { !$0.unclear }.map(\.rect)
        let words = state.words.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        for (k, rect) in rects.enumerated() {
          if rect.minX < CGFloat(state.graph.left + PeakLabels.panelClearance) - 1e-6 {
            labelFaults.append("\(name): a label against the left panel at x \(rect.minX)")
          }
          if let over = words.first(where: { $0.intersects(rect) }) {
            labelFaults.append("\(name): a label over the tinySA's words at \(over)")
          }
          for other in rects[(k + 1)...] where other.intersects(rect.insetBy(dx: 0.5, dy: 0.5)) {
            labelFaults.append("\(name): two labels over one another")
          }
        }
      }
      if let timed = log.timed(hold.state) {
        for peak in timed.peaks where !peak.byHand {
          guard let row = log.row(forLabel: peak.number) else {
            XCTFail("\(name): peak \(peak.number) has no row")
            continue
          }
          XCTAssertEqual(peak.time, row.shownTime, "\(name): a label and its row, the same time")
        }
      }
    }
    // No more rows than the span's line allows: the modes frames' D2c, as a waterfall closed, once listed 100.
    if let most = capture.rows {
      XCTAssertLessThanOrEqual(log.entries.count, most, "\(name): \(log.entries.count) rows, no more than \(most)")
    }
    // Nothing at the tinySA's own signal at 0 Hz, on a span from 0 Hz.
    for row in log.entries where row.frequency <= 3 * (read.scale.stop - read.scale.start) / 450 {
      XCTFail("\(name): a row at \(row.natural.number) \(row.natural.unit), the tinySA's own signal at 0 Hz")
    }
    for (i, a) in log.entries.enumerated() {
      XCTAssertFalse(a.megahertz.isEmpty || a.dBm.isEmpty, "\(name): row \(a.id) shows a frequency and a level")
      for b in log.entries[(i + 1)...] where a.megahertz == b.megahertz && a.dBm == b.dBm {
        let (x, y) = (ScenarioRig.lasting(a, now: frames.last?.time ?? .now), ScenarioRig.lasting(b, now: frames.last?.time ?? .now))
        func told(_ e: PeakLog.Entry) -> String {
          let t0 = frames.first?.time ?? .now
          func at(_ d: Date?) -> String { d.map { String(format: "%.1f", $0.timeIntervalSince(t0)) } ?? "-" }
          return "id \(e.id) column \(e.column) \(at(e.shownTime))–\(at(e.lastSeen)) s, "
            + "\(e.present ? "seen" : "gone")\(e.held ? ", labelled" : "")"
        }
        XCTAssertFalse(
          x.overlaps(y), "\(name): rows \(a.id) and \(b.id) are one signal, \(a.megahertz) \(a.dBm) (\(told(a)); \(told(b)))")
      }
    }
    let shown = log.entries.sorted { ($0.duration ?? 0) > ($1.duration ?? 0) }.prefix(3)
      .map { "\($0.natural.number) \($0.natural.unit) \($0.dBm)\(PeakLog.lasted($0).map { " " + $0 } ?? "")" }
      .joined(separator: ", ")
    return String(
      format: "%@: read %.1f s after the change, %d frames unread, %+.0f dBm at the top, %.0f dB/div, band %@, %d rows (%@)",
      name, took, unread, read.scale.level0, -perDivision, band?.name ?? "none", log.entries.count, shown)
  }

  /// A GIF's frames, the screen's own pixels, each at its time from the first.
  static func frames(of url: URL) throws -> [(screen: Snapshot, time: Date)] {
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    var frames: [(Snapshot, Date)] = []
    var time = Date(timeIntervalSinceReferenceDate: 0)
    for i in 0..<CGImageSourceGetCount(source) {
      let properties = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]
      let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
      let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double)
      defer { time = time.addingTimeInterval(delay ?? 0.1) }
      guard let image = CGImageSourceCreateImageAtIndex(source, i, nil), image.width >= 480, image.height >= 320,
        let screen = image.cropping(to: CGRect(x: 0, y: 0, width: 480, height: 320)).flatMap(Snapshot.init)
      else { continue }
      frames.append((screen, time))
    }
    return frames
  }
}
