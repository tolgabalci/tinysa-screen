import CoreGraphics
import Foundation

/// One picture's layout inputs, as `LabelSceneDumpTests` saved them: what `PeakPicture.labelLayout` gives
/// `PeakLabels.place(forms:)`, plus what the bench needs to play labels leaving.
struct Scene {
  struct Peak {
    var number: Int
    var column: Int
    var row: Int
    var time: Double?
    var top: CGPoint
    /// Its label's size in each form: whole, one line, the frequency, its figures.
    var sizes: [CGSize]
    var byHand: Bool
    var lines: [String]
    /// Its piece of the held line, kept while its label leaves.
    var line: [[CGPoint]]
  }

  var t: Double
  var part: Int
  /// Nil for a picture with no peaks held.
  var since: Double?
  var graph: (left: Int, right: Int, top: Int, bottom: Int) = (0, 0, 0, 0)
  var bounds: CGRect = .zero
  var nearby = 3
  var peaks: [Peak] = []
  var order: [Int] = []
  var words: [CGRect] = []
  var trace: [CGPoint?] = []
  var others: [CGPoint] = []

  var tops: [CGPoint] { peaks.map(\.top) }
  /// How far a peak may have moved and still be the one its number was (`LabelMemory.near`).
  var near: Int { max(3, (graph.right - graph.left) / 50) }
  var sameGraph: [Int] { [graph.left, graph.right, graph.top, graph.bottom] }
}

struct Recording {
  var name: String
  var scale: Int
  var gap: CGFloat
  var scenes: [Scene]

  static func read(_ url: URL) throws -> Recording {
    let data = try Data(contentsOf: url)
    var reader = Reader(data: data)
    guard String(decoding: reader.bytes(4), as: UTF8.self) == "LSCN" else { throw Failure("not a scenes file: \(url.path)") }
    let version: UInt32 = reader.int()
    guard version == 1 else { throw Failure("version \(version)") }
    let scale = Int(reader.int() as Int32)
    let gap = CGFloat(reader.float())
    var scenes: [Scene] = []
    while !reader.atEnd {
      let kind: UInt8 = reader.int()
      let t = reader.double()
      let part = Int(reader.int() as Int32)
      var scene = Scene(t: t, part: part)
      if kind == 1 {
        scene.since = reader.double()
        let g = (0..<4).map { _ in Int(reader.int() as Int16) }
        scene.graph = (g[0], g[1], g[2], g[3])
        scene.bounds = reader.rect()
        scene.nearby = Int(reader.int() as Int16)
        let n = Int(reader.int() as Int16)
        for _ in 0..<n {
          let number = Int(reader.int() as Int32)
          let column = Int(reader.int() as Int16)
          let row = Int(reader.int() as Int16)
          let time = reader.double()
          let top = reader.point()
          let sizes = (0..<4).map { _ in CGSize(width: CGFloat(reader.float()), height: CGFloat(reader.float())) }
          let byHand = (reader.int() as UInt8) != 0
          let lines = reader.string().components(separatedBy: "\n")
          let runs = Int(reader.int() as UInt16)
          var line: [[CGPoint]] = []
          for _ in 0..<runs {
            let count = Int(reader.int() as UInt16)
            line.append((0..<count).map { _ in reader.point() })
          }
          scene.peaks.append(
            Scene.Peak(
              number: number, column: column, row: row, time: time.isNaN ? nil : time, top: top, sizes: sizes,
              byHand: byHand, lines: lines, line: line))
        }
        scene.order = (0..<n).map { _ in Int(reader.int() as Int16) }
        scene.words = (0..<Int(reader.int() as UInt16)).map { _ in reader.rect() }
        scene.trace = (0..<Int(reader.int() as UInt16)).map { _ in
          let p = reader.point()
          return p.x.isNaN ? nil : p
        }
        scene.others = (0..<Int(reader.int() as UInt16)).map { _ in reader.point() }
      }
      scenes.append(scene)
    }
    return Recording(name: url.deletingPathExtension().lastPathComponent, scale: scale, gap: gap, scenes: scenes)
  }
}

struct Failure: Error, CustomStringConvertible {
  var description: String
  init(_ description: String) { self.description = description }
}

struct Reader {
  let data: Data
  var at = 0

  var atEnd: Bool { at >= data.count }

  mutating func bytes(_ n: Int) -> [UInt8] {
    defer { at += n }
    return Array(data[(data.startIndex + at)..<(data.startIndex + at + n)])
  }

  mutating func int<T: FixedWidthInteger>() -> T {
    var value: T = 0
    let size = MemoryLayout<T>.size
    data.withUnsafeBytes { raw in
      value = raw.loadUnaligned(fromByteOffset: at, as: T.self)
    }
    at += size
    return T(littleEndian: value)
  }

  mutating func float() -> Float32 { Float32(bitPattern: int()) }
  mutating func double() -> Double { Double(bitPattern: int()) }
  mutating func point() -> CGPoint { CGPoint(x: CGFloat(float()), y: CGFloat(float())) }
  mutating func rect() -> CGRect {
    let (x, y, w, h) = (float(), float(), float(), float())
    return CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w), height: CGFloat(h))
  }
  mutating func string() -> String {
    let n = Int(int() as UInt16)
    return String(decoding: bytes(n), as: UTF8.self)
  }
}
