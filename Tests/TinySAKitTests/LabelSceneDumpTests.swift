import CoreGraphics
import Foundation
import XCTest

@testable import TinySAKit

/// The labels' layout inputs of every picture of real recordings, saved for the label bench (`Sources/LabelBench`):
/// every GIF in the folder TINYSA_SCREEN_LABELS names is played through a hold, as the labels replay plays it
/// (`LabelReplayTests`), at each Number of peaks in LABELS_COUNTS, held until cleared or for LABELS_HOLD seconds. Each
/// picture's peaks, their tops, their labels' sizes in every form, the graph, the analyzer's words, the held line,
/// the tops without labels, and each peak's piece of the held line go into SCENES_OUT, one file a recording and count.
/// The hold doesn't depend on where labels go, so the bench lays these out again with any method, thousands of times,
/// with no GIF to read. On demand only (`scripts/scenarios.sh labels`), and only where that folder is.
final class LabelSceneDumpTests: XCTestCase {
  func testDumpLabelScenes() throws {
    try onlyOnDemand("labels")
    let env = ProcessInfo.processInfo.environment
    guard let folder = env["TINYSA_SCREEN_LABELS"], let out = env["SCENES_OUT"] else {
      throw XCTSkip("TINYSA_SCREEN_LABELS and SCENES_OUT name no folders")
    }
    try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
    let counts = (env["LABELS_COUNTS"] ?? "10,15,20").split(separator: ",").compactMap { Int($0) }
    let scale = env["LABELS_SCALE"].flatMap(Int.init) ?? 3
    let window = env["LABELS_HOLD"].flatMap(Double.init)
    let filter = env["LABELS_ONLY"]
    let heldAsLive = env["SIGNALS_HELD_AS_LIVE"] != nil
    let urls = try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
      .filter { $0.hasSuffix(".gif") && (filter.map($0.contains) ?? true) }
      .map { URL(fileURLWithPath: folder).appendingPathComponent($0) }
    for url in urls {
      let parts = try SignalsReplay.parts(of: url)
      for count in counts {
        var data = Data()
        data.append(contentsOf: Array("LSCN".utf8))
        data.put(UInt32(1))
        data.put(Int32(scale))
        data.put(Float32(PeakLabels.labelGap * scale))
        var frames = 0
        var scenes = 0
        var offset = 0.0
        for (p, part) in parts.enumerated() {
          let hold = PeakHold(readsLabels: false)
          hold.window = window
          hold.peakCount = count
          hold.rbw = part.rbw
          let picture = PeakPicture(
            width: 480 * scale, height: 320 * scale, scale: scale, look: PeakLook(readouts: .labels),
            locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "UTC")!)
          let start = part.frames.first?.time ?? Date()
          var last = start
          for frame in part.frames {
            hold.add(frame.snapshot, at: frame.time, labels: part.scale)
            last = frame.time
            frames += 1
            let t = offset + frame.time.timeIntervalSince(start)
            guard let held = hold.state, !held.peaks.isEmpty else {
              data.put(UInt8(0))
              data.put(t)
              data.put(Int32(p))
              continue
            }
            var state = PeakHold.forLabels(held)
            if heldAsLive { state.words = state.words.filter { $0.x >= state.graph.right - 30 } }
            scenes += 1
            data.put(UInt8(1))
            data.put(t)
            data.put(Int32(p))
            data.put(state.since.timeIntervalSinceReferenceDate)
            for v in [state.graph.left, state.graph.right, state.graph.top, state.graph.bottom] { data.put(Int16(v)) }
            let around = picture.labelSurroundings(state)
            data.put(around.bounds)
            data.put(Int16(PeakLog.nearby(state.graph)))
            let labels = state.peaks.map {
              $0.label(locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "UTC")!, unit: state.unit)
            }
            let sizes = picture.labelSizes(labels, forms: [.full, .compact, .unit, .tag])
            data.put(Int16(state.peaks.count))
            for (k, peak) in state.peaks.enumerated() {
              data.put(Int32(peak.number))
              data.put(Int16(peak.column))
              data.put(Int16(peak.row))
              data.put(peak.time?.timeIntervalSinceReferenceDate ?? .nan)
              data.put(around.tops[k])
              for size in sizes[k] {
                data.put(Float32(size.width))
                data.put(Float32(size.height))
              }
              data.put(UInt8(peak.byHand ? 1 : 0))
              data.put(labels[k].joined(separator: "\n"))
              // Its whole peak in the line, broken where the line is (`PeakHold.kept`), in the picture's points, as the
              // window keeps it while the label leaves.
              let runs: [[CGPoint]] = state.kept(under: peak).map { kept -> [[CGPoint]] in
                var runs: [[CGPoint]] = [[]]
                for (j, row) in kept.rows.enumerated() {
                  guard let row else {
                    if !(runs.last?.isEmpty ?? true) { runs.append([]) }
                    continue
                  }
                  let x = state.graph.left + kept.start + j
                  runs[runs.count - 1].append(
                    CGPoint(x: CGFloat(x * scale + scale / 2), y: CGFloat(row * scale + scale / 2)))
                }
                return runs.filter { !$0.isEmpty }
              } ?? []
              data.put(UInt16(runs.count))
              for run in runs {
                data.put(UInt16(run.count))
                for point in run { data.put(point) }
              }
            }
            let order = state.peaks.indices.sorted {
              (state.peaks[$0].time ?? .distantPast, state.peaks[$0].number)
                < (state.peaks[$1].time ?? .distantPast, state.peaks[$1].number)
            }
            for i in order { data.put(Int16(i)) }
            data.put(UInt16(around.words.count))
            for words in around.words { data.put(words) }
            data.put(UInt16(around.trace.count))
            for point in around.trace { data.put(point ?? CGPoint(x: CGFloat.nan, y: .nan)) }
            data.put(UInt16(around.others.count))
            for point in around.others { data.put(point) }
          }
          offset += last.timeIntervalSince(start) + 1
        }
        let name = url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: " ", with: "_")
        let file = URL(fileURLWithPath: out).appendingPathComponent(
          "\(name)__\(count)__\(window.map { "\(Int($0))s" } ?? "held").scenes")
        try data.write(to: file)
        SignalsReplay.report("dumped \(file.lastPathComponent): \(frames) pictures, \(scenes) with peaks, \(data.count) bytes")
      }
    }
  }
}

extension Data {
  fileprivate mutating func put<T: FixedWidthInteger>(_ value: T) {
    Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
  }
  fileprivate mutating func put(_ value: Float32) { put(value.bitPattern) }
  fileprivate mutating func put(_ value: Double) { put(value.bitPattern) }
  fileprivate mutating func put(_ point: CGPoint) {
    put(Float32(point.x))
    put(Float32(point.y))
  }
  fileprivate mutating func put(_ rect: CGRect) {
    for v in [rect.minX, rect.minY, rect.width, rect.height] { put(Float32(v)) }
  }
  fileprivate mutating func put(_ string: String) {
    let bytes = Array(string.utf8)
    put(UInt16(bytes.count))
    append(contentsOf: bytes)
  }
}
