import CoreGraphics
import Foundation
import XCTest

@testable import TinySAKit

/// The peaks' labels on real recordings: every GIF in the folder TINYSA_SCREEN_LABELS names, played through a hold
/// held until cleared, at each Number of peaks in LABELS_COUNTS (10, 15 and 20 by default), the labels laid out at
/// every picture with the layout of the picture before kept, as the window does. It counts what a layout must never
/// do: labels over each other, arrows that cross, an arrow behind a label, a label more than two of its heights below
/// its peak. On demand (`scripts/scenarios.sh labels`), and only where that folder is. LABELS_ZERO=1 fails on any.
final class LabelReplayTests: XCTestCase {
  enum Fault: String, CaseIterable {
    case overlap = "labels over each other"
    case crossing = "arrows crossing"
    case behind = "an arrow behind a label"
    case farBelow = "a label far below its peak"
  }

  /// One picture's faults, each by the peaks' numbers it's between.
  static func faults(
    _ places: [PeakLabels.Place], tops: [CGPoint], numbers: [Int]
  ) -> [Fault: Set<[Int]>] {
    var found: [Fault: Set<[Int]>] = [:]
    for i in places.indices {
      let a = places[i]
      if a.rect.minY >= tops[i].y, a.rect.minY - tops[i].y > 2 * a.rect.height {
        found[.farBelow, default: []].insert([numbers[i]])
      }
      for j in places.indices where j != i {
        let b = places[j]
        if j > i, a.rect.intersects(b.rect) { found[.overlap, default: []].insert([numbers[i], numbers[j]]) }
        if j > i, let s = a.arrowStart, let t = b.arrowStart, PeakLabels.intersects(s, tops[i], t, tops[j]) {
          found[.crossing, default: []].insert([numbers[i], numbers[j]])
        }
        if let s = a.arrowStart, PeakLabels.crosses(s, tops[i], b.rect) {
          found[.behind, default: []].insert([numbers[i], numbers[j]])
        }
      }
    }
    return found
  }

  struct Tally {
    var seconds = 0.0
    var pictures = 0
    var layouts = 0
    /// Faults as they begin (a pair's fault that wasn't there the picture before), and the seconds a fault showed.
    var onsets: [Fault: Int] = [:]
    var faultySeconds: [Fault: Double] = [:]
    var unclear = 0
    var slowest = 0.0
    var spent = 0.0
    /// Pictures where the held line is more than a division under the live trace the picture itself drew, and those
    /// columns: never, unless a column of the trace wasn't read (1.8.0 dropped strong tops as readouts' text).
    var underLive = 0
    var underColumns = 0
    /// How far the lowest label below its peak is, in its own heights: the deepest, and the layouts past 2 and 4.
    var deepest = 0.0
    var pastTwo = 0
    var pastFour = 0

    mutating func add(_ other: Tally) {
      seconds += other.seconds
      pictures += other.pictures
      layouts += other.layouts
      for (k, v) in other.onsets { onsets[k, default: 0] += v }
      for (k, v) in other.faultySeconds { faultySeconds[k, default: 0] += v }
      unclear += other.unclear
      slowest = max(slowest, other.slowest)
      spent += other.spent
      underLive += other.underLive
      underColumns += other.underColumns
      deepest = max(deepest, other.deepest)
      pastTwo += other.pastTwo
      pastFour += other.pastFour
    }

    var line: String {
      let hours = max(seconds / 3600, 1e-9)
      let kinds = Fault.allCases.map { kind in
        String(
          format: "%@ %d (%.0f/h, %.0f%% of the time)", kind.rawValue, onsets[kind] ?? 0,
          Double(onsets[kind] ?? 0) / hours, 100 * (faultySeconds[kind] ?? 0) / max(seconds, 1e-9))
      }
      return String(
        format: "%.0f s, %d pictures, %d layouts (%.1f ms each, slowest %.0f ms), unclear %d; deepest label %.1f heights under its peak, layouts past 2 heights %d, past 4 %d; held line under the live trace in %d pictures (%d columns); ",
        seconds, pictures, layouts, 1000 * spent / Double(max(layouts, 1)), 1000 * slowest, unclear, deepest, pastTwo,
        pastFour, underLive, underColumns) + kinds.joined(separator: "; ")
    }
  }

  func testLabelsOnRecordings() throws {
    try onlyOnDemand("labels")
    guard let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_LABELS"] else {
      throw XCTSkip("TINYSA_SCREEN_LABELS names no folder of recordings")
    }
    let env = ProcessInfo.processInfo.environment
    let counts = (env["LABELS_COUNTS"] ?? "10,15,20").split(separator: ",").compactMap { Int($0) }
    // The window's size of labels over the screen, at about 3 points to the screen's pixel.
    let scale = env["LABELS_SCALE"].flatMap(Int.init) ?? 3
    let filter = env["LABELS_ONLY"]
    let urls = try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
      .filter { $0.hasSuffix(".gif") && (filter.map($0.contains) ?? true) }
      .map { URL(fileURLWithPath: folder).appendingPathComponent($0) }
    let parts = try urls.map { ($0.lastPathComponent, try SignalsReplay.parts(of: $0)) }
    var totals: [Int: Tally] = [:]
    for count in counts {
      for (name, recording) in parts {
        var tally = Tally()
        for part in recording {
          tally.add(play(part, count: count, scale: scale, name: name))
        }
        SignalsReplay.report("\(name), \(count) peaks: \(tally.line)")
        totals[count, default: Tally()].add(tally)
      }
      SignalsReplay.report("ALL, \(count) peaks: \(totals[count]!.line)")
      if env["LABELS_ZERO"] != nil {
        let total = totals[count]!.onsets.values.reduce(0, +)
        XCTAssertEqual(total, 0, "\(count) peaks: \(totals[count]!.line)")
        XCTAssertEqual(totals[count]!.underLive, 0, "\(count) peaks: \(totals[count]!.line)")
      }
    }
  }

  func play(_ part: SignalsReplay.Part, count: Int, scale: Int, name: String) -> Tally {
    let hold = PeakHold(readsLabels: false)
    hold.window = nil
    hold.peakCount = count
    let picture = PeakPicture(
      width: 480 * scale, height: 320 * scale, scale: scale, look: PeakLook(readouts: .labels),
      locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "UTC")!)
    let memory = LabelMemory()
    var tally = Tally()
    var before: [Fault: Set<[Int]>] = [:]
    var last: Date?
    let describe = ProcessInfo.processInfo.environment["LABELS_DESCRIBE"] != nil
    for frame in part.frames {
      defer { last = frame.time }
      let step = last.map { frame.time.timeIntervalSince($0) } ?? 0
      tally.seconds += step
      tally.pictures += 1
      hold.add(frame.snapshot, at: frame.time, labels: part.scale)
      // The held line against the live trace this picture drew: never more than a division under it.
      if let state = hold.state, state.graph == part.graph {
        let graph = part.graph
        let division = graph.gridRows.count > 1 ? graph.gridRows[1] - graph.gridRows[0] : 24
        let screen = frame.snapshot
        var under = 0
        for i in state.rows.indices {
          guard let held = state.rows[i] else { continue }
          let x = graph.left + i
          guard let drawn = (graph.top...graph.bottom).first(where: { Graph.isTrace(screen.pixels[$0 * screen.width + x]) })
          else { continue }
          if held - drawn > division { under += 1 }
        }
        if under > 0 { tally.underLive += 1 }
        tally.underColumns += under
      }
      guard let state = hold.state, !state.peaks.isEmpty else {
        before = [:]
        continue
      }
      let started = Date()
      let (_, tops, places, _) = picture.labelLayout(state, memory: memory)
      let took = Date().timeIntervalSince(started)
      tally.layouts += 1
      tally.spent += took
      tally.slowest = max(tally.slowest, took)
      tally.unclear += places.filter(\.unclear).count
      let depth = zip(places, tops).map { place, top in
        place.rect.minY >= top.y ? Double((place.rect.minY - top.y) / place.rect.height) : 0
      }.max() ?? 0
      tally.deepest = max(tally.deepest, depth)
      if depth > 2 { tally.pastTwo += 1 }
      if depth > 4 { tally.pastFour += 1 }
      let found = Self.faults(places, tops: tops, numbers: state.peaks.map(\.number))
      for kind in Fault.allCases {
        let now = found[kind] ?? []
        if !now.isEmpty { tally.faultySeconds[kind, default: 0] += step }
        let new = now.subtracting(before[kind] ?? [])
        tally.onsets[kind, default: 0] += new.count
        if describe, !new.isEmpty {
          let at = frame.time.timeIntervalSince(part.frames[0].time)
          SignalsReplay.report(
            String(format: "  %@ %d peaks at %.1f s, %d labelled: %@ %@", name, count, at, state.peaks.count,
              kind.rawValue, new.map { $0.description }.sorted().joined(separator: " ")))
        }
      }
      before = found
    }
    return tally
  }
}
