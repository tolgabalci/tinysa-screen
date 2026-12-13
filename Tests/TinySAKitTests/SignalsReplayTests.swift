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
          let rule = Plateaus.Rule(minimum: sweep.minimum, rbwColumns: part.rbwColumns)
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

  /// Each band's hopping systems as its last sweep has them, through the side list's own glue (`SideListSignals`).
  func testHoppersOnRecordings() throws {
    for url in try recordings() {
      for part in try SignalsReplay.parts(of: url) {
        var signals = SideListSignals()
        var lastState: PeakHold.State?
        SignalsReplay.states(of: part) { state, time in
          _ = signals.take(state, at: time, rbw: part.rbw)
          lastState = state
        }
        let tracker = signals.hoppers
        let channels = signals.channels
        let band = String(
          format: "%@ %.3f–%.3f MHz, %d pictures, %d channels, RBW %@", url.lastPathComponent,
          Double(part.scale.start) / 1e6, Double(part.scale.stop) / 1e6, part.frames.count, channels.channels.count,
          part.rbw.map { Plateaus.widthText($0) } ?? "unread")
        SignalsReplay.report("\(band): \(tracker.groups.count) systems, \(tracker.active.count) active")
        for g in tracker.groups {
          SignalsReplay.report(
            "  #\(g.id) \(g.text.range), \(g.text.detail), \(String(format: "%.1f dBm", g.level)), "
              + "\(g.active ? "active" : "ended"), \(String(format: "%.0f s", g.duration)): \(g.tooltip)")
        }
        // Why: the last sweep's candidates, by level, and what the tests make of them.
        guard let state = lastState, let scale = state.scale else { continue }
        let rule = Hoppers.Rule(
          minimum: Double(state.minimumRows) * abs(scale.perRow), columnHertz: part.columnHertz)
        let last = signals.sweeps - 1
        let window = max(0, last - rule.window + 1)...max(0, last)
        let members = channels.members(
          frequency: { scale.frequency(column: $0 + part.graph.left, of: part.graph) },
          level: { scale.level(atRow: Double($0)) })
        let candidates = members.filter { $0.bits.count(in: window) > 0 && (Hoppers.share($0, in: window) ?? 1) < 0.5 }
        for cluster in Hoppers.levelClusters(candidates, within: rule.minimum) where cluster.count >= 4 {
          let raster = Hoppers.Raster.fit(cluster, columnHertz: rule.columnHertz)
          let on = raster.map { r in cluster.filter { r.fits($0.frequency) } } ?? []
          let stats = Hoppers.Stats(on, window: window)
          SignalsReplay.report(
            String(
              format: "  cluster of %d at %.1f dBm: raster %@ fits %d; together %.2f, union %.2f (lower %.2f) over %d, "
                + "channel %.2f, evenness %.2f", cluster.count, Hoppers.median(cluster.map(\.level)) ?? 0,
              raster.map { Hoppers.spacingText(Int64($0.spacing)) } ?? "none", on.count, stats.together, stats.union,
              stats.unionLowerBound, stats.sweeps, stats.channel, stats.evenness))
        }
        let shares = channels.channels.compactMap { $0.bits.catchRate(at: last) }.sorted()
        if !shares.isEmpty {
          SignalsReplay.report(
            String(format: "  channels' catch rates: median %.2f, max %.2f", shares[shares.count / 2], shares.last!))
        }
      }
    }
  }
  /// Each band through the side list itself (`PeakLog`): its rows at the end, the wideband ones with their widths, and
  /// the hopping systems.
  func testSideListOnRecordings() throws {
    for url in try recordings() {
      for part in try SignalsReplay.parts(of: url) {
        var log = PeakLog()
        log.rbw = part.rbw
        SignalsReplay.states(of: part) { state, _ in log.update(with: state) }
        let rows = log.entries
        SignalsReplay.report(
          String(
            format: "%@ %.3f–%.3f MHz, %d pictures, RBW %@: %d rows, %d open, %d wide, %d systems",
            url.lastPathComponent, Double(part.scale.start) / 1e6, Double(part.scale.stop) / 1e6, part.frames.count,
            part.rbw.map { Plateaus.widthText($0) } ?? "unread", rows.count, rows.filter(\.present).count,
            rows.filter { $0.width != nil }.count, rows.filter { $0.system != nil }.count))
        for row in rows where row.width != nil || row.system != nil {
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
  if let system = row.system { return system.range }
  let (number, unit) = row.natural
  return "\(number) \(unit)"
}
