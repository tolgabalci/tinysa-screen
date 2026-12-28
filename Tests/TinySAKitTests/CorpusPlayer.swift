import CoreGraphics
import Foundation
import ImageIO
import XCTest

@testable import TinySAKit

/// The real-analyzer corpus: what a tinySA showed and said, each entry a folder in `Fixtures/corpus` with a
/// `manifest.json`, played through the app's own pipeline (the live screen's regions drawn into a `Framebuffer`, each
/// picture taken by the peak hold and the side list's log as the window's are). An entry is one quirk of the real
/// firmware that the stand-in analyzer doesn't have, with what must hold when it's played (`expect`).
///
/// The manifest:
///
///     {
///       "about": "what the analyzer did, in a sentence",
///       "analyzer": "tinySA Ultra+ ZS406", "firmware": "v1.4-345",
///       "source": one of
///         {"kind": "screens", "frames": [{"file": "screen-915.png", "t": 0, "labels": "915"}, …]}
///         {"kind": "stream", "start": "screen-keypad-center.png", "file": "stream-keypad-v1.4-345.bin"}
///         {"kind": "bytelog", "start": "screen-915.png", "file": "x.jsonl.deflate"}
///         {"kind": "gif", "file": "corpus:runs.gif", "scale": 2, "labels": "915"},
///       "labels": {"915": {"level0": 10, "perRow": -0.4166667, "start": 902000000, "stop": 928000000}},
///       "expect": {
///         "states": ["graph", "menu", "graph"],       the screens seen, in order, each once in a row
///         "final": "screen-keypad-center-45.png",      the last picture, pixel for pixel
///         "noPeaksFrom": 400,                          no peak picked up at or right of this column while a menu shows
///         "keepsPeaks": true,                          no peak held is lost while the screen isn't the graph
///         "scaleKnown": true,                          once read, the span stays known on the graph and under a menu
///         "minPeaksAtEnd": 2                           at least this many peaks held at the end
///       },
///       "knownFailure": "what still goes wrong"          expected to fail until it's fixed (then the test says so)
///     }
///
/// Files are found in `Fixtures` (the screens the other tests use, so an entry adds no pictures of its own when they
/// already show the quirk) or, written `corpus:NAME`, in the folder TINYSA_SCREEN_CORPUS names: long recordings kept on
/// this Mac, out of the repository, whose entries are skipped where it isn't set. A `bytelog` is the analyzer's bytes
/// as a debug build keeps them (TINYSA_SCREEN_BYTE_LOG: a JSON line each, {"t": seconds, "in" or "out": hex}), either
/// way; a picture is taken where the bytes pause after a drawing (15 ms), and the commands sent are kept for checks of
/// the console. `labels` names a span by its key: the labels Vision would read off a graph, given, so no test waits
/// for Vision.
struct CorpusEntry {
  struct Frame {
    var snapshot: Snapshot
    var time: Date
    var labels: GraphScale?
  }

  let name: String
  let manifest: [String: Any]
  var expect: [String: Any] { manifest["expect"] as? [String: Any] ?? [:] }
  var about: String { manifest["about"] as? String ?? name }

  static let start = Date(timeIntervalSinceReferenceDate: 200_000)

  static var folder: URL { Bundle.module.url(forResource: "corpus", withExtension: nil, subdirectory: "Fixtures")! }

  /// Every entry in the corpus, by name.
  static func all() throws -> [CorpusEntry] {
    let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    return try names.compactMap { name in
      let url = folder.appendingPathComponent(name).appendingPathComponent("manifest.json")
      guard FileManager.default.fileExists(atPath: url.path) else { return nil }
      let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
      return CorpusEntry(name: name, manifest: json as? [String: Any] ?? [:])
    }
  }

  enum Missing: Error { case file(String) }

  /// A file of the entry: its own folder's, the fixtures', or the local corpus's (nil where that isn't set).
  func url(_ name: String) throws -> URL? {
    if name.hasPrefix("corpus:") {
      guard let root = ProcessInfo.processInfo.environment["TINYSA_SCREEN_CORPUS"] else { return nil }
      return URL(fileURLWithPath: root).appendingPathComponent(String(name.dropFirst(7)))
    }
    let own = Self.folder.appendingPathComponent(self.name).appendingPathComponent(name)
    if FileManager.default.fileExists(atPath: own.path) { return own }
    let fixture = Self.folder.deletingLastPathComponent().appendingPathComponent(name)
    guard FileManager.default.fileExists(atPath: fixture.path) else { throw Missing.file(name) }
    return fixture
  }

  func data(_ name: String) throws -> Data? {
    guard let url = try url(name) else { return nil }
    let data = try Data(contentsOf: url)
    return name.hasSuffix(".deflate") ? try (data as NSData).decompressed(using: .zlib) as Data : data
  }

  func screen(_ name: String) throws -> Snapshot? {
    guard let url = try url(name), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    return Snapshot(image)
  }

  func labels(_ key: Any?) -> GraphScale? {
    guard let key = key as? String, let all = manifest["labels"] as? [String: [String: Double]],
      let l = all[key], let level0 = l["level0"], let perRow = l["perRow"], let start = l["start"], let stop = l["stop"]
    else { return nil }
    return GraphScale(level0: level0, perRow: perRow, start: Int64(start), stop: Int64(stop))
  }

  /// The commands a `bytelog` sent, with their times.
  private(set) var commands: [(time: Date, text: String)] = []

  /// The entry's pictures, in order; nil when its files are in a local corpus that isn't here.
  mutating func frames() throws -> [Frame]? {
    guard let source = manifest["source"] as? [String: Any], let kind = source["kind"] as? String else {
      throw Missing.file("source")
    }
    switch kind {
    case "screens":
      var out: [Frame] = []
      for frame in source["frames"] as? [[String: Any]] ?? [] {
        guard let file = frame["file"] as? String, let screen = try screen(file) else { return nil }
        let t = frame["t"] as? Double ?? Double(out.count)
        out.append(Frame(snapshot: screen, time: Self.start.addingTimeInterval(t), labels: labels(frame["labels"])))
      }
      return out
    case "stream":
      guard let file = source["file"] as? String, let bytes = try data(file) else { return nil }
      let size = ScreenSize.ultra
      let buffer = Framebuffer(size: size)
      if let start = source["start"] as? String, let first = try screen(start) { buffer.load(first) }
      var stream = ScreenStream(size: size)
      stream.feed(bytes) { buffer.apply($0) }
      return [Frame(snapshot: buffer.snapshot(), time: Self.start, labels: labels(source["labels"]))]
    case "bytelog":
      guard let file = source["file"] as? String, let text = try data(file) else { return nil }
      return try playLog(text, start: source["start"] as? String, labels: labels(source["labels"]))
    case "gif":
      guard let file = source["file"] as? String, let bytes = try data(file) else { return nil }
      let gif = try DecodedGIF(bytes)
      let scale = source["scale"] as? Int ?? 1
      let height = (source["height"] as? Int ?? 320) * scale
      var out: [Frame] = []
      var t = 0.0
      for image in gif.images {
        let width = gif.width / scale
        var pixels = [UInt32](repeating: 0, count: width * height / scale)
        for y in 0..<(height / scale) {
          for x in 0..<width {
            let c = image.canvas[(y * scale) * gif.width + x * scale]
            pixels[y * width + x] = Snapshot.pixel(r: UInt8(c & 255), g: UInt8(c >> 8 & 255), b: UInt8(c >> 16 & 255))
          }
        }
        out.append(
          Frame(
            snapshot: Snapshot(width: width, height: height / scale, pixels: pixels),
            time: Self.start.addingTimeInterval(t), labels: labels(source["labels"])))
        t += Double(max(image.delay, 1)) / 100
      }
      return out
    default:
      throw Missing.file("source kind \(kind)")
    }
  }

  /// A byte log played: the regions drawn as they came, a picture where the bytes paused after a drawing.
  private mutating func playLog(_ text: Data, start: String?, labels: GraphScale?) throws -> [Frame]? {
    let size = ScreenSize.ultra
    let buffer = Framebuffer(size: size)
    if let start, let first = try screen(start) { buffer.load(first) }
    var stream = ScreenStream(size: size)
    var out: [Frame] = []
    var drawn = false
    var last: Double?
    var first: Double?
    var typed = ""
    for line in String(decoding: text, as: UTF8.self).split(separator: "\n") {
      guard let json = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
        let t = json["t"] as? Double
      else { continue }
      first = first ?? t
      let time = Self.start.addingTimeInterval(t - first!)
      if let last, drawn, t - last >= 0.015 {
        out.append(Frame(snapshot: buffer.snapshot(), time: time, labels: labels))
        drawn = false
      }
      last = t
      if let hex = json["out"] as? String {
        typed += String(decoding: Self.bytes(hex), as: UTF8.self)
        while let end = typed.firstIndex(where: { $0 == "\r" || $0 == "\n" }) {
          let command = typed[..<end].trimmingCharacters(in: .whitespaces)
          if !command.isEmpty { commands.append((time, command)) }
          typed = String(typed[typed.index(after: end)...])
        }
      } else if let hex = json["in"] as? String {
        stream.feed(Self.bytes(hex)) { event in
          buffer.apply(event)
          if case .text = event {} else { drawn = true }
        }
      }
    }
    if drawn, let last, let first {
      out.append(Frame(snapshot: buffer.snapshot(), time: Self.start.addingTimeInterval(last - first), labels: labels))
    }
    return out
  }

  static func bytes(_ hex: String) -> [UInt8] {
    var out: [UInt8] = []
    out.reserveCapacity(hex.utf8.count / 2)
    var high: UInt8?
    for c in hex.utf8 {
      let v: UInt8 = c >= 97 ? c - 87 : c >= 65 ? c - 55 : c - 48
      if let h = high {
        out.append(h << 4 | v)
        high = nil
      } else {
        high = v
      }
    }
    return out
  }
}

extension Framebuffer {
  /// Starts from a picture: the screen as a capture would leave it.
  func load(_ screen: Snapshot) {
    var bytes: [UInt8] = []
    bytes.reserveCapacity(screen.pixels.count * 2)
    for pixel in screen.pixels {
      let (r, g, b) = Snapshot.rgb(pixel)
      let v = UInt16(r >> 3) << 11 | UInt16(g >> 2) << 5 | UInt16(b >> 3)
      bytes.append(UInt8(v >> 8))
      bytes.append(UInt8(v & 255))
    }
    bulk(x: 0, y: 0, width: screen.width, height: screen.height, pixels: bytes[...])
  }
}

/// An entry played through the hold and the side list's log, as the window takes each picture.
struct CorpusRun {
  struct Seen {
    var time: Date
    var screen: ScreenState
    var state: PeakHold.State?
  }

  private(set) var seen: [Seen] = []
  private(set) var log = PeakLog()
  let hold = PeakHold(readsLabels: false)

  init(_ frames: [CorpusEntry.Frame], count: Int = 10, window: TimeInterval? = 60) {
    hold.peakCount = count
    hold.window = window
    var log = PeakLog()
    hold.onChange = { state, _ in _ = log.update(with: state) }
    var oldTraces = OldTraceWatch()
    for frame in frames {
      let screen = ScreenState.of(frame.snapshot)
      var snapshot = frame.snapshot
      snapshot.traceIsOld = oldTraces.isOld(snapshot, at: frame.time)  // as the session marks it
      hold.add(snapshot, at: frame.time, labels: screen == .graph ? frame.labels : nil)
      seen.append(Seen(time: frame.time, screen: screen, state: hold.state))
    }
    hold.onChange = nil
    self.log = log
  }
}
