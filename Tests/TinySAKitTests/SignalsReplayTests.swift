import Foundation
import XCTest

@testable import TinySAKit

/// The wideband and hopping detections on real recordings: every GIF in the folder TINYSA_SCREEN_SIGNALS names, each
/// band in it played through the hold. On demand (`scripts/scenarios.sh signals`), and only where that folder is.
final class SignalsReplayTests: XCTestCase {
  func recordings() throws -> [URL] {
    try onlyOnDemand("signals")
    guard let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_SIGNALS"] else {
      throw XCTSkip("TINYSA_SCREEN_SIGNALS names no folder of recordings")
    }
    let filter = ProcessInfo.processInfo.environment["TINYSA_SCREEN_SIGNALS_ONLY"]
    return try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
      .filter { $0.hasSuffix(".gif") && (filter.map($0.contains) ?? true) }
      .map { URL(fileURLWithPath: folder).appendingPathComponent($0) }
  }

  /// Each band's plateaus as its last sweep has them, and how many numbers they took over the band.
  func testPlateausOnRecordings() throws {
    for url in try recordings() {
      for part in try SignalsReplay.parts(of: url) {
        var tracker = Plateaus.Tracker()
        var numbers = Set<Int>()
        let perColumn = Double(part.scale.stop - part.scale.start) / GraphScale.columns(part.graph)
        var combs: [ClosedRange<Int>] = []
        let sweeps = SignalsReplay.sweeps(of: part)
        let debugAt = ProcessInfo.processInfo.environment["SIGNALS_DEBUG"].flatMap(Int.init)
        for (n, sweep) in sweeps.enumerated() {
          Plateaus.trace = n == debugAt.map({ min($0, sweeps.count - 1) }) ? { SignalsReplay.report("    \($0)") } : nil
          let rule = Plateaus.Rule(minimum: sweep.minimum)
          let found = tracker.update(
            held: sweep.held, floor: sweep.floor, rule: rule, live: sweep.live, liveFloor: sweep.liveFloor)
          numbers.formUnion(found.map(\.number))
          combs = Plateaus.analyse(held: sweep.held, floor: sweep.floor, rule: rule).combs
        }
        let band = String(
          format: "%@ %.3f–%.3f MHz, %d pictures", url.lastPathComponent, Double(part.scale.start) / 1e6,
          Double(part.scale.stop) / 1e6, part.frames.count)
        SignalsReplay.report("\(band), RBW \(part.rbw.map { Plateaus.widthText($0) } ?? "unread"): numbers \(numbers.sorted())")
        for p in tracker.plateaus {
          SignalsReplay.report(
            String(
              format: "  #%d %.3f MHz, %@, %.1f dBm (highest %.1f)%@%@%@ spikes %@", p.number,
              SignalsReplay.megahertz(p.centre, part), Plateaus.widthText(p.width * perColumn, cut: p.cut),
              SignalsReplay.level(p.top, part), SignalsReplay.level(Double(p.highest), part),
              p.cut ? " at the edge" : "", p.maybeTwo ? " maybe two" : "", p.builtUp ? " built up" : "",
              p.spikes.map { String(format: "%.2f", SignalsReplay.megahertz(Double($0), part)) }.description))
        }
        for c in combs {
          SignalsReplay.report(
            String(
              format: "  comb %.3f–%.3f MHz", SignalsReplay.megahertz(Double(c.lowerBound), part),
              SignalsReplay.megahertz(Double(c.upperBound), part)))
        }
      }
    }
  }

  /// Each band through the side list itself (`PeakLog`): its rows at the end, the wideband ones with their widths, and
  /// any two rows of one signal that began in the same second.
  func testSideListOnRecordings() throws {
    for url in try recordings() {
      for part in try SignalsReplay.parts(of: url) {
        var log = PeakLog()
        log.rbw = part.rbw
        // `SIGNALS_WINDOW`: the hold's seconds, 0 until cleared (60 by default).
        let seconds = ProcessInfo.processInfo.environment["SIGNALS_WINDOW"].flatMap(Double.init) ?? 60
        // `SIGNALS_AS_THE_LIST`: the log kept as the side list keeps it, only when an update says it changed.
        let asTheList = ProcessInfo.processInfo.environment["SIGNALS_AS_THE_LIST"] != nil
        // `SIGNALS_JOINS`: each join of a wideband signal's pieces, with the gap between them.
        if ProcessInfo.processInfo.environment["SIGNALS_JOINS"] != nil {
          PeakLog.joining = { gap, x, y in
            SignalsReplay.report(
              String(
                format: "  joined %.3f-%.3f and %.3f-%.3f MHz, gap %.0f kHz, RBW %@", Double(x.lowerBound) / 1e6,
                Double(x.upperBound) / 1e6, Double(y.lowerBound) / 1e6, Double(y.upperBound) / 1e6, Double(gap) / 1e3,
                part.rbw.map { Plateaus.widthText($0) } ?? "unread"))
          }
        }
        defer { PeakLog.joining = nil }
        SignalsReplay.states(of: part, window: seconds > 0 ? seconds : nil) { state, _ in
          if asTheList {
            var copy = log
            if copy.update(with: state) { log = copy }
          } else {
            log.update(with: state)
          }
        }
        let rows = log.entries
        SignalsReplay.report(
          String(
            format: "%@ %.3f–%.3f MHz, %d pictures, RBW %@: %d rows, %d open, %d wide",
            url.lastPathComponent, Double(part.scale.start) / 1e6, Double(part.scale.stop) / 1e6, part.frames.count,
            part.rbw.map { Plateaus.widthText($0) } ?? "unread", rows.count, rows.filter(\.present).count,
            rows.filter { $0.width != nil }.count))
        // Two rows of one signal, its frequency and level as the list shows them, from the same second.
        let sameSecond = rows.indices.flatMap { i in
          rows.indices.filter { j in
            j > i && rows[i].megahertz == rows[j].megahertz && rows[i].dBm == rows[j].dBm
              && Int(rows[i].shownTime.timeIntervalSinceReferenceDate)
                == Int(rows[j].shownTime.timeIntervalSinceReferenceDate)
          }.map { (rows[i], rows[$0]) }
        }
        for (a, b) in sameSecond {
          SignalsReplay.report("  rows \(a.id) and \(b.id), one signal from one second: \(a.megahertz) MHz \(a.dBm)")
        }
        // A block's row opened beside a row of the same signal, at the same second: the same signal twice.
        let twice = rows.filter { block in
          guard let width = block.width else { return false }
          return rows.contains { other in
            other.id != block.id
              && Int(other.shownTime.timeIntervalSinceReferenceDate) == Int(block.shownTime.timeIntervalSinceReferenceDate)
              && abs(other.frequency - block.frequency) <= width / 2
          }
        }
        if !twice.isEmpty { SignalsReplay.report("  \(twice.count) block rows beside a row of theirs at the same second") }
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm:ss"
        clock.timeZone = TimeZone(identifier: "UTC")
        for block in twice {
          for other in rows where other.id != block.id
            && Int(other.shownTime.timeIntervalSinceReferenceDate) == Int(block.shownTime.timeIntervalSinceReferenceDate)
            && abs(other.frequency - block.frequency) <= (block.width ?? 0) / 2
          {
            SignalsReplay.report(
              "    block row \(block.id) \(block.megahertz) MHz \(Plateaus.widthText(Double(block.width ?? 0))) "
                + "\(block.present ? "open" : "closed"), beside row \(other.id) \(other.megahertz) MHz "
                + "\(other.width.map { Plateaus.widthText(Double($0)) } ?? "narrow") \(other.present ? "open" : "closed"), "
                + "both from \(clock.string(from: block.shownTime)) into the recording")
          }
        }
        for row in rows where row.width != nil {
          SignalsReplay.report(
            "  \(PeakList_frequency(row)) \(PeakLog.afterFrequency(row) ?? "") \(row.dBm) \(row.present ? "open" : "closed")"
              + " \(PeakLog.lasted(row) ?? ""): \(PeakLog.signalTip(row) ?? "")")
        }
      }
    }
  }
}

/// A row's frequency as the list writes it (`PeakList.frequencyText`, in the app's target).
func PeakList_frequency(_ row: PeakLog.Entry) -> String {
  let (number, unit) = row.natural
  return "\(number) \(unit)"
}
