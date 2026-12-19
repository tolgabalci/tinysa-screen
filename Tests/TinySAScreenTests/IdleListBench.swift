#if DEBUG
  import AppKit
  import SwiftUI
  import XCTest

  @testable import TinySAKit
  @testable import TinySAScreen

  /// The side list's main-thread time a sweep at near idle (one signal standing, two labels held), by how many rows
  /// the list holds from before: the list in a window that's never shown, laid out and drawn after each sweep as the
  /// window is. On demand (TINYSA_SCREEN_IDLE_BENCH=1; IDLE_BENCH_ROWS="300,3000,10000", IDLE_BENCH_SWEEPS=60).
  /// IDLE_BENCH_NEW=1 brings a new signal with each sweep, as a busy band does, so a row comes every sweep.
  @MainActor
  final class IdleListBench: XCTestCase {
    let start = Date(timeIntervalSinceReferenceDate: 1_000_000)
    let graph = Graph(
      left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48, 72, 96, 120, 144, 168, 192, 216, 240])
    let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)

    static func cpu() -> Double {
      var info = thread_basic_info()
      var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
      _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
          thread_info(mach_thread_self(), thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
        }
      }
      return Double(info.user_time.seconds) + Double(info.user_time.microseconds) / 1e6
        + Double(info.system_time.seconds) + Double(info.system_time.microseconds) / 1e6
    }

    /// `count` closed rows of signals that came and went over the hours before `start`, across the span.
    func oldRows(_ count: Int) -> PeakLog {
      var log = PeakLog()
      for k in 0..<count {
        let column = graph.left + 5 + (k * 37) % (graph.right - graph.left - 10)
        let time = start.addingTimeInterval(-Double(count - k) * 7)
        let frequency = scale.frequency(column: column, of: graph)
        var row = PeakLog.Entry(
          id: k, number: 1 + k % 9, column: column, time: time, frequency: frequency,
          megahertz: String(format: "%.2f", Double(frequency) / 1e6), level: -60 - Double(k % 20),
          dBm: "\u{2212}\(60 + k % 20)", held: false)
        row.came = time
        row.began = time
        row.firstSeen = time
        row.lastSeen = time.addingTimeInterval(2 + Double(k % 5))
        row.sweeps = 3 + k % 5
        row.sweepsSeen = row.sweeps
        row.sweepsSinceBegan = row.sweeps + 1
        log.entries.append(row)
      }
      log.nextID = count
      return log
    }

    /// Sweep `n` at near idle: a signal standing at column 200, held and labelled, and a second label held at 300 from
    /// a signal gone.
    func sweep(_ n: Int, arriving: Bool = false) -> PeakHold.State {
      let time = start.addingTimeInterval(Double(n))
      var held: [Int?] = Array(repeating: 200, count: graph.right - graph.left)
      held[200 - graph.left] = 100
      held[300 - graph.left] = 120
      var live: [Int?] = (0..<(graph.right - graph.left)).map { 198 + ($0 * 7 + n) % 5 }
      live[200 - graph.left] = 101 + n % 2
      // A new signal this sweep, away from the others: its label, and its row.
      let newcomer = graph.left + 10 + (n * 53) % (graph.right - graph.left - 20)
      var peaks = [
        PeakHold.Peak(
          number: 1, column: 200, row: 100, frequency: scale.frequency(column: 200, of: graph), level: -35,
          time: start),
        PeakHold.Peak(
          number: 2, column: 300, row: 120, frequency: scale.frequency(column: 300, of: graph), level: -40,
          time: start.addingTimeInterval(-20)),
      ]
      if arriving, abs(newcomer - 200) > 8, abs(newcomer - 300) > 8 {
        held[newcomer - graph.left] = 110
        live[newcomer - graph.left] = 110
        peaks.append(
          PeakHold.Peak(
            number: 3, column: newcomer, row: 110, frequency: scale.frequency(column: newcomer, of: graph),
            level: -38, time: time))
      }
      var state = PeakHold.State(
        graph: graph, rows: held, scale: scale, peaks: peaks, since: start.addingTimeInterval(-100_000), window: 60)
      state.sweep = time
      state.liveRows = live
      state.liveTops = peaks.map(\.column).filter { $0 != 300 }
      state.liveFloor = 200
      state.minimumRows = 14
      return state
    }

    func testIdleSweepsByRows() throws {
      try XCTSkipUnless(ProcessInfo.processInfo.environment["TINYSA_SCREEN_IDLE_BENCH"] != nil)
      PeakLog.checkRows = false  // a benchmark: the log's bookkeeping isn't checked against every row
      _ = NSApplication.shared
      let env = ProcessInfo.processInfo.environment
      let sizes = (env["IDLE_BENCH_ROWS"] ?? "0,300,3000,10000").split(separator: ",").compactMap { Int($0) }
      let sweeps = Int(env["IDLE_BENCH_SWEEPS"] ?? "") ?? 60
      let drawn = env["IDLE_BENCH_NO_WINDOW"] == nil
      let arriving = env["IDLE_BENCH_NEW"] != nil
      Preferences.peakListOrder = .time
      Preferences.peakListReversed = false
      var report = ""
      for size in sizes {
        let list = PeakList()
        list.show(oldRows(size))
        // The rows from before came long ago, as in a long session: none of them new, with a mark and a count.
        list.now = { Date().addingTimeInterval(3600) }
        var window: NSWindow?
        if drawn {
          let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: list.width, height: 600), styleMask: [.titled],
            backing: .buffered, defer: false)
          w.contentView = NSHostingView(rootView: PeakListView(list: list))
          window = w
        }
        func draw() {
          guard let window else { return }
          window.contentView?.layoutSubtreeIfNeeded()
          window.displayIfNeeded()
          CATransaction.flush()
        }
        // Warm: a few sweeps, the window settled.
        for n in 0..<5 {
          list.update(sweep(n))
          draw()
          RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        var models: [Double] = []
        var totals: [Double] = []
        for n in 5..<(5 + sweeps) {
          let t0 = Self.cpu()
          list.update(sweep(n, arriving: arriving))
          let t1 = Self.cpu()
          draw()
          RunLoop.current.run(until: Date().addingTimeInterval(0.005))
          models.append(t1 - t0)
          totals.append(Self.cpu() - t0)
        }
        // The middle sweep's, the other programs' bursts on a busy Mac left out.
        func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] * 1000 }
        let line = String(
          format: "IDLE_BENCH rows %d: %.3f ms a sweep, of which list.update %.3f (medians; rows now %d)", size,
          median(totals), median(models), list.rows.count)
        print(line)
        report += line + "\n"
      }
      if let out = env["IDLE_BENCH_OUT"] { try report.write(toFile: out, atomically: true, encoding: .utf8) }
    }
  }
#endif
