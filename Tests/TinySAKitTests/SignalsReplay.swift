import Foundation
import XCTest

@testable import TinySAKit

/// Real recordings played through the hold for the wideband and hopping detections (`Plateaus`, `Hoppers`): a GIF's
/// pictures, cut where the screen's labels change (another band), each part's scale read from its last picture.
struct SignalsReplay {
  /// A line of the replay's report: into the file SIGNALS_OUT names (swift test cuts long output short), else printed.
  static func report(_ line: String) {
    guard let path = ProcessInfo.processInfo.environment["SIGNALS_OUT"] else { return print("SIGNALS " + line) }
    let data = Data((line + "\n").utf8)
    if let handle = FileHandle(forWritingAtPath: path) {
      handle.seekToEndOfFile()
      handle.write(data)
      try? handle.close()
    } else {
      FileManager.default.createFile(atPath: path, contents: data)
    }
  }

  struct Part {
    var frames: [(snapshot: Snapshot, time: Date)]
    var graph: Graph
    var scale: GraphScale
    /// The RBW in hertz, as the screen's left panel shows it ("RBW:" then "300kHz"); nil where it couldn't be read.
    var rbw: Double?

    var columnHertz: Double { Double(scale.stop - scale.start) / GraphScale.columns(graph) }
    var rbwColumns: Double? { rbw.map { $0 / columnHertz } }
  }

  /// The RBW on a picture's left panel.
  static func rbw(on screen: Snapshot) -> Double? {
    guard let image = screen.image() else { return nil }
    let lines = LabelReader.lines(in: image, region: (0, 0, 31, 200), zoom: 8).map(\.text)
    guard let at = lines.firstIndex(where: { $0.uppercased().hasPrefix("RBW") }), at + 1 < lines.count else { return nil }
    let text = lines[at + 1].lowercased().replacingOccurrences(of: " ", with: "")
    for (unit, factor) in [("khz", 1e3), ("mhz", 1e6), ("hz", 1.0)] where text.hasSuffix(unit) {
      return Double(text.dropLast(unit.count)).map { $0 * factor }
    }
    return nil
  }

  /// The parts of a GIF a scale could be read for, in order.
  static func parts(of url: URL) throws -> [Part] {
    let gif = try DecodedGIF(Data(contentsOf: url))
    var frames: [(Snapshot, Date)] = []
    var t = 0.0
    let speed = ProcessInfo.processInfo.environment["SIGNALS_SPEED"].flatMap(Double.init) ?? 1
    let heldAsLive = ProcessInfo.processInfo.environment["SIGNALS_HELD_AS_LIVE"] != nil
    let start = Date(timeIntervalSinceReferenceDate: 0)
    // GIFs made at 2× are taken back to the screen's pixels.
    let k = max(1, gif.width / 480)
    // The screen alone: a strip a GIF adds under it (its times) left out.
    let (width, height) = (gif.width / k, min(gif.height / k, 320))
    for image in gif.images {
      var pixels = [UInt32](repeating: 0, count: width * height)
      for y in 0..<height {
        for x in 0..<width {
          let c = image.canvas[(y * k) * gif.width + x * k]
          pixels[y * width + x] = Snapshot.pixel(r: UInt8(c & 255), g: UInt8(c >> 8 & 255), b: UInt8(c >> 16 & 255))
        }
      }
      // SIGNALS_HELD_AS_LIVE: a GIF the app made, its held line (cyan) played as the live trace and its own labels'
      // words left out, so a hold rebuilds what the app held. The levels at the graph's right edge stay.
      if heldAsLive {
        for y in 0..<min(height, 214) {
          for x in 30..<min(width, 455) {
            let (r, g, b) = Snapshot.rgb(pixels[y * width + x])
            if r < 0x70, g > 0xC0, b > 0xE0 {
              pixels[y * width + x] = Snapshot.pixel(r: 0xFF, g: 0xFF, b: 0)
            } else if r > 0xC0, g > 0xC0 {
              pixels[y * width + x] = Snapshot.pixel(r: 0, g: 0, b: 0)
            }
          }
        }
      }
      frames.append((Snapshot(width: width, height: height, pixels: pixels), start.addingTimeInterval(t)))
      // A GIF made faster than it happened plays at its own speed with SIGNALS_SPEED (20 for 20×).
      t += Double(max(image.delay, 1)) / 100 * speed
    }
    // A GIF the app made: the grid's dots its own labels' boxes covered drawn again, where other pictures show them,
    // and its labels' edges left out, so the graph is found as in the app.
    if heldAsLive, let first = frames.first?.0 {
      let (w, h) = (first.width, min(first.height, 214))
      var seen = [UInt8](repeating: 0, count: w * h)
      for (snapshot, _) in frames {
        for i in 0..<(w * h) {
          let (r, g, b) = Snapshot.rgb(snapshot.pixels[i])
          if r >= 0x80, r <= 0xA8, abs(Int(r) - Int(g)) < 12, abs(Int(g) - Int(b)) < 12, seen[i] < 255 { seen[i] += 1 }
        }
      }
      let grid = Snapshot.pixel(r: 0x95, g: 0x93, b: 0x95)
      frames = frames.map { snapshot, time in
        var pixels = snapshot.pixels
        for i in 0..<(w * h) where i % w >= 30 && i % w < 455 {
          let (r, g, b) = Snapshot.rgb(pixels[i])
          let edge = Int(r) > Int(g) + 40 && Int(b) > Int(g) + 10
          let dark = r < 0x20 && g < 0x20 && b < 0x20
          if seen[i] >= 3, dark || edge { pixels[i] = grid } else if edge { pixels[i] = Snapshot.pixel(r: 0, g: 0, b: 0) }
        }
        return (Snapshot(width: snapshot.width, height: snapshot.height, pixels: pixels), time)
      }
    }
    var parts: [Part] = []
    var current: [(Snapshot, Date)] = []
    var labels: Int?
    var graph: Graph?
    func close() {
      guard let graph, let last = current.last else { return }
      // The last picture's labels, or failing that an earlier one's (a trace across them).
      let tries = stride(from: current.count - 1, through: 0, by: -max(1, current.count / 8)).prefix(8)
      let scale = tries.lazy.compactMap { GraphScale.read(graph, on: current[$0].0) }.first
      _ = last
      if ProcessInfo.processInfo.environment["SIGNALS_PARTS"] != nil {
        SignalsReplay.report("part of \(current.count) pictures, scale \(scale.map { "\($0)" } ?? "unread")")
      }
      guard let scale else { return }
      // The app's own reading of the panel first (AnalyzerSetup.readings), then a plain one.
      let rbw =
        tries.lazy.compactMap { AnalyzerSetup.readings(on: current[$0].0)?.rbw }.first
        ?? tries.lazy.compactMap { rbw(on: current[$0].0) }.first
      if ProcessInfo.processInfo.environment["SIGNALS_PARTS"] != nil { SignalsReplay.report("  RBW \(rbw.map { "\($0)" } ?? "unread")") }
      parts.append(Part(frames: current.map { (snapshot: $0.0, time: $0.1) }, graph: graph, scale: scale, rbw: rbw))
    }
    for frame in frames {
      guard let g = Graph.find(on: frame.0) else { continue }
      // SIGNALS_ONE_PART: one part however the screen's labels read (a GIF with labels drawn over them).
      let p = ProcessInfo.processInfo.environment["SIGNALS_ONE_PART"] != nil ? 0 : g.labelPrint(on: frame.0)
      if p != labels || (g != graph && !(heldAsLive && graph != nil)) {
        close()
        current = []
        labels = p
        graph = g
      }
      current.append(frame)
    }
    close()
    return parts
  }

  /// A part played through a hold that keeps `window` seconds, each state given to `each` with its picture's time.
  /// `SIGNALS_REPEAT` plays it that many times end to end, each time later by its length, for a long session.
  static func states(of part: Part, window: TimeInterval? = 60, _ each: (PeakHold.State, Date) -> Void) {
    let hold = PeakHold(readsLabels: false)
    hold.window = window
    let times = max(1, ProcessInfo.processInfo.environment["SIGNALS_REPEAT"].flatMap(Int.init) ?? 1)
    guard let first = part.frames.first?.time, let last = part.frames.last?.time else { return }
    let length = last.timeIntervalSince(first) + 0.2
    for k in 0..<times {
      for frame in part.frames {
        let time = frame.time.addingTimeInterval(Double(k) * length)
        hold.add(frame.snapshot, at: time, labels: part.scale)
        if let state = hold.state { each(state, time) }
      }
    }
  }

  /// What one sweep gives the detections.
  struct Sweep {
    var held: [Int?]
    var live: [Int?]
    var floor: Int
    var liveFloor: Int
    var minimum: Int
    var time: Date
  }

  /// A part played through a hold that keeps `window` seconds.
  static func sweeps(of part: Part, window: TimeInterval? = 60) -> [Sweep] {
    let hold = PeakHold(readsLabels: false)
    hold.window = window
    let minimum = Int((PeakRule.standard.minimumHeight / abs(part.scale.perRow)).rounded())
    var out: [Sweep] = []
    for frame in part.frames {
      hold.add(frame.snapshot, at: frame.time, labels: part.scale)
      guard let state = hold.state, let floor = PeakHold.floorRow(in: state) else { continue }
      let live = part.graph.traceRows(on: frame.snapshot)
      let sorted = live.compactMap { $0 }.sorted()
      guard !sorted.isEmpty else { continue }
      out.append(
        Sweep(
          held: state.rows, live: live, floor: floor, liveFloor: sorted[sorted.count / 2], minimum: minimum,
          time: frame.time))
    }
    return out
  }

  /// A column's frequency in megahertz.
  static func megahertz(_ column: Double, _ part: Part) -> Double {
    let span = Double(part.scale.stop - part.scale.start)
    return (Double(part.scale.start) + span * column / GraphScale.columns(part.graph)) / 1e6
  }

  /// A row's level in dBm.
  static func level(_ row: Double, _ part: Part) -> Double {
    part.scale.level(atRow: row)
  }
}
