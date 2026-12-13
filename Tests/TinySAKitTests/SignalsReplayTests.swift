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
  /// Why a hopping system forms or doesn't, sweep by sweep, through the side list itself (`PeakLog`), with the hold
  /// keeping `SIGNALS_WINDOW` seconds (60 by default, 0 for until cleared): the held line's tops, the channels, the
  /// plateaus, the largest level cluster, its raster and statistics, and the first test it fails, every
  /// `SIGNALS_EVERY` sweeps (25). `SIGNALS_DUMP` (a spacing in hertz) lists the channels at the end, each with how far
  /// it sits off a raster that far apart.
  func testHoppersDiagnosis() throws {
    let seconds = ProcessInfo.processInfo.environment["SIGNALS_WINDOW"].flatMap(Double.init) ?? 60
    let every = ProcessInfo.processInfo.environment["SIGNALS_EVERY"].flatMap(Int.init) ?? 25
    for url in try recordings() {
      for part in try SignalsReplay.parts(of: url) {
        var log = PeakLog()
        log.rbw = part.rbw
        var failures: [String: Int] = [:]
        var formedAt: Int?
        var n = 0
        Hoppers.trace = { SignalsReplay.report("    \($0)") }
        defer { Hoppers.trace = nil }
        SignalsReplay.report(
          String(
            format: "%@ %.3f–%.3f MHz, %d pictures, RBW %@, hold %.0f s", url.lastPathComponent,
            Double(part.scale.start) / 1e6, Double(part.scale.stop) / 1e6, part.frames.count,
            part.rbw.map { Plateaus.widthText($0) } ?? "unread", seconds))
        SignalsReplay.states(of: part, window: seconds > 0 ? seconds : nil) { state, _ in
          log.update(with: state)
          guard let scale = state.scale else { return }
          let signals = log.signals
          let last = signals.sweeps - 1
          guard last >= 0 else { return }
          let rule = Hoppers.Rule(
            minimum: Double(state.minimumRows) * abs(scale.perRow), columnHertz: part.columnHertz)
          let window = max(0, last - rule.window + 1)...last
          let members = signals.channels.members(
            frequency: { scale.frequency(column: $0 + part.graph.left, of: part.graph) },
            level: { scale.level(atRow: Double($0)) })
          let seenInWindow = members.filter { $0.bits.count(in: window) > 0 }
          let candidates = seenInWindow.filter { (Hoppers.share($0, in: window) ?? 1) < 0.5 }
          let clusters = Hoppers.levelClusters(candidates, within: rule.minimum).sorted { $0.count > $1.count }
          var why = "no cluster"
          var detail = ""
          if let cluster = clusters.first {
            if cluster.count < 8 {
              why = "cluster under 8"
            } else if let raster = Hoppers.Raster.fit(cluster, columnHertz: rule.columnHertz) {
              let on = cluster.filter { raster.fits($0.frequency) }
              let stats = Hoppers.Stats(on, window: window)
              let tolerance = Hoppers.tolerance(stats.union)
              let run = stats.run(tolerance: tolerance)
              detail = String(
                format: " raster %@ fits %d; sweeps %d, together %.2f, union %.2f (lower %.2f), channel %.3f, "
                  + "evenness %.2f, run %d", Hoppers.spacingText(Int64(raster.spacing)), on.count, stats.sweeps,
                stats.together, stats.union, stats.unionLowerBound, stats.channel, stats.evenness, run?.count ?? 0)
              why =
                on.count < 8 || Double(on.count) < Hoppers.Raster.share * Double(cluster.count) ? "raster fits too few"
                : stats.sweeps < Hoppers.evidence ? "under 30 sweeps"
                : stats.together > 2.5 ? "together over 2.5"
                : stats.unionLowerBound < 0.5 ? "union's lower bound under 0.5"
                : stats.union < 3 * stats.channel ? "union under 3 channels"
                : stats.evenness < 0.8 ? "evenness under 0.8"
                : (run?.count ?? 0) < 10 ? "run under 10"
                : last - (run?.upperBound ?? Int.min) > tolerance ? "run ended" : "passes"
            } else {
              // No raster: the provisional system's tests (`Hoppers.provisional`).
              let scattered = cluster.filter { (Hoppers.share($0, in: window) ?? 1) < Hoppers.scattered }
              let stats = Hoppers.Stats(scattered, window: window)
              let run = stats.run(tolerance: Hoppers.tolerance(stats.union))
              why =
                scattered.count < Hoppers.provisional ? "no raster, \(scattered.count) scattered"
                : stats.sweeps < Hoppers.evidence ? "no raster, under 30 sweeps"
                : stats.together > 2.5 ? "no raster, together over 2.5"
                : stats.unionLowerBound < 0.5 ? "no raster, union's lower bound under 0.5"
                : stats.union < 3 * stats.channel ? "no raster, union under 3 channels"
                : stats.evenness < 0.8 ? "no raster, evenness under 0.8"
                : (run?.count ?? 0) < 10 ? "no raster, run under 10" : "no raster, provisional passes"
              detail = String(
                format: " %d scattered: sweeps %d, together %.2f, union %.2f (lower %.2f), channel %.3f, evenness %.2f",
                scattered.count, stats.sweeps, stats.together, stats.union, stats.unionLowerBound, stats.channel,
                stats.evenness)
            }
          }
          if !signals.hoppers.active.isEmpty {
            why = "active"
            if formedAt == nil { formedAt = last }
          }
          failures[why, default: 0] += 1
          if n % every == 0 {
            let plateaus = log.lastSignals.plateaus
            let widths = plateaus.map { Plateaus.widthText($0.width * part.columnHertz, cut: $0.cut) }
            SignalsReplay.report(
              "  sweep \(last): \(members.count) channels, \(seenInWindow.count) seen in the window, "
                + "\(candidates.count) candidates, clusters \(clusters.prefix(3).map(\.count)), plateaus \(widths), "
                + "rows \(log.entries.filter(\.present).count) open: \(why)\(detail)")
          }
          n += 1
        }
        SignalsReplay.report(
          "  formed at sweep \(formedAt.map(String.init) ?? "never") of \(n); by sweep: "
            + failures.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        for g in log.signals.hoppers.groups {
          SignalsReplay.report("  #\(g.id) \(g.text.range), \(g.text.detail), \(g.active ? "active" : "ended")")
        }
        if let spacing = ProcessInfo.processInfo.environment["SIGNALS_DUMP"].flatMap(Double.init) {
          let scale = part.scale
          // Each channel, by frequency: its level, its sightings, and how far it sits off a raster `spacing` hertz
          // apart through the channels' circular mean.
          let channels = log.signals.channels.channels.sorted { $0.column < $1.column }
          let hertz = channels.map { Double(scale.frequency(column: $0.column + part.graph.left, of: part.graph)) }
          var (sx, sy) = (0.0, 0.0)
          for h in hertz { sx += cos(2 * .pi * h / spacing); sy += sin(2 * .pi * h / spacing) }
          let phase = atan2(sy, sx) / (2 * .pi) * spacing
          for (c, h) in zip(channels, hertz) {
            SignalsReplay.report(
              String(
                format: "    %.3f MHz, %.1f dBm, seen %d, off the raster %+.0f kHz", h / 1e6,
                scale.level(atRow: Double(c.row)), c.bits.seenCount, remainder(h - phase, spacing) / 1e3))
          }
        }
        let open = log.entries.filter { $0.system == nil }
        SignalsReplay.report(
          "  rows: \(open.count), \(open.filter { $0.width != nil }.count) wideband, "
            + "\(open.filter { $0.group != nil }.count) in a system")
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
            format: "%@ %.3f–%.3f MHz, %d pictures, RBW %@: %d rows, %d open, %d wide, %d systems",
            url.lastPathComponent, Double(part.scale.start) / 1e6, Double(part.scale.stop) / 1e6, part.frames.count,
            part.rbw.map { Plateaus.widthText($0) } ?? "unread", rows.count, rows.filter(\.present).count,
            rows.filter { $0.width != nil }.count, rows.filter { $0.system != nil }.count))
        // A block's row opened beside a row of the same signal, at the same second: the same signal twice.
        let twice = rows.filter { block in
          guard let width = block.width else { return false }
          return rows.contains { other in
            other.id != block.id && other.system == nil
              && Int(other.shownTime.timeIntervalSinceReferenceDate) == Int(block.shownTime.timeIntervalSinceReferenceDate)
              && abs(other.frequency - block.frequency) <= width / 2
          }
        }
        if !twice.isEmpty { SignalsReplay.report("  \(twice.count) block rows beside a row of theirs at the same second") }
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm:ss"
        clock.timeZone = TimeZone(identifier: "UTC")
        for block in twice {
          for other in rows where other.id != block.id && other.system == nil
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
