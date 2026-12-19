import XCTest

@testable import TinySAKit

/// The peaks' sounds (`PeakSoundQueue`), one at a time, none skipped: a batch's enters first, then enters and leaves
/// in turn, each when the one before has finished (a sonar one rung down) and no sooner than 0.25 s after it began,
/// catching up in quick runs whenever one waits while another plays, every return at one level, a ping cut short, versions and nudges never the same
/// twice; and which labels left and went for good (`NewLabels`).
final class PeakSoundQueueTests: XCTestCase {
  private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
  private let pop = PeakSoundQueue.Sound(name: "Pop", durations: [0.1])
  private let long = PeakSoundQueue.Sound(name: "Long", durations: [1.0])
  /// Pings 2.6 s long, 25 dB down at 1.2 s and rung down at 2 s; returns 2.4 s, rung down at 1.8 s.
  private let ping = PeakSoundQueue.Sound(
    name: "Ping", sonar: .ping, durations: Array(repeating: 2.6, count: 8), finishes: Array(repeating: 2.0, count: 8),
    trims: Array(repeating: 1.2, count: 8))
  private let back = PeakSoundQueue.Sound(
    name: "Return", sonar: .return, durations: Array(repeating: 2.4, count: 8), finishes: Array(repeating: 1.8, count: 8))

  private func peak(_ number: Int, column: Int, time: TimeInterval, byHand: Bool = false) -> PeakHold.Peak {
    var peak = PeakHold.Peak(column: column, row: 100, time: t0 + time)
    peak.number = number
    peak.byHand = byHand
    return peak
  }

  /// Numbers from 0 up to 1 that are the same every run for a seed (SplitMix64), for a test that mustn't hang on luck.
  private struct Seeded {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
      state &+= 0x9E37_79B9_7F4A_7C15
      var z = state
      z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
      z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
      return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
  }

  private func enter(_ label: Int) -> PeakSoundQueue.Event { .init(label: label, enter: true) }
  private func leave(_ label: Int) -> PeakSoundQueue.Event { .init(label: label, enter: false) }

  /// Everything the queue starts from `from`, asked at its own times, as the app's timer does.
  private func played(
    _ queue: inout PeakSoundQueue, from: TimeInterval = 0, holds: (PeakSoundQueue.Event) -> Bool = { _ in true }
  ) -> [(at: Double, start: PeakSoundQueue.Start)] {
    var starts: [(Double, PeakSoundQueue.Start)] = []
    var now = from
    while now <= from + 120, let due = queue.nextStart {
      now = max(now, due)
      if let start = queue.start(now: now, holds: holds).start { starts.append((now, start)) }
    }
    return starts
  }

  /// Two new labels and two gone in one picture play ping, return, ping, return, each after the first quick, as it
  /// waited while another played.
  func testEntersFirstThenInTurn() {
    var queue = PeakSoundQueue(random: { 0.5 })  // the rate 1, runs of 3
    queue.add([(ping, enter(1)), (ping, enter(2)), (back, leave(4)), (back, leave(5))])
    let starts = played(&queue)
    XCTAssertEqual(starts.map { ($0.start.event.enter ? "+" : "-") + "\($0.start.event.label)" }, ["+1", "-4", "+2", "-5"])
    XCTAssertEqual(starts.map(\.start.quick), [false, true, true, true])
    for (a, b) in zip(starts, starts.dropFirst()) {
      XCTAssertTrue(PeakSoundQueue.quickSonar.contains(b.at - a.at), "\(b.at - a.at)")
    }
    for (a, b) in zip(starts, starts.dropFirst()) {
      XCTAssertNotEqual(a.start.voice, b.start.voice, "each ringing on under the next")
    }
  }

  /// A quick sound that isn't sonar starts half the one before's length after it, never sooner than 0.25 s; once its
  /// run is over the next waits for the one before to end.
  func testASoundStartsNoSoonerThanAQuarterOfASecond() {
    var queue = PeakSoundQueue(random: { 0.5 })  // runs of 3
    queue.add([pop, pop, long, pop, pop])
    XCTAssertEqual(played(&queue).map(\.at), [0, 0.25, 0.5, 1.0, 1.25])
  }

  /// A new batch starts with an enter, though the last sound was an enter too.
  func testABatchStartsWithAnEnter() {
    var queue = PeakSoundQueue(random: { 0.5 })
    queue.add([(pop, enter(1))])
    _ = played(&queue)
    queue.add([(pop, enter(2)), (pop, leave(3))])
    XCTAssertEqual(played(&queue, from: 5).map(\.start.event), [enter(2), leave(3)])
  }

  /// None is skipped: with sounds waiting, the queue catches up in runs of 2 to 5 quick sounds, mostly 2 or 3, each
  /// then one at the natural pace. A quick sonar sound starts 0.55 to 0.9 s after the one before.
  func testItCatchesUpWithoutSkipping() {
    var queue = PeakSoundQueue()
    queue.add((1...10).map { (ping, enter($0)) })
    let starts = played(&queue)
    XCTAssertEqual(starts.map(\.start.event.label), Array(1...10), "every one, in order")
    let gaps = zip(starts, starts.dropFirst()).map { $1.at - $0.at }
    let quick = starts.dropFirst().map(\.start.quick)
    for (gap, isQuick) in zip(gaps, quick) {
      if isQuick {
        XCTAssertTrue(PeakSoundQueue.quickSonar.contains(gap), "\(gap)")
      } else {
        XCTAssertEqual(gap, 1.2, accuracy: 0.05, "after a run: 25 dB down")
      }
    }
    XCTAssertTrue(quick.first ?? false, "hurrying at once")
    XCTAssertTrue(quick.split(separator: false).dropLast().allSatisfy { (2...5).contains($0.count) })
    // Runs of up to 5, mostly 2 or 3, each followed by one at the natural pace.
    var seed: UInt64 = 7
    var busy = PeakSoundQueue(random: {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Double(seed >> 11) / Double(1 << 53)
    })
    busy.add((1...40).map { (ping, enter($0)) })
    let many = played(&busy)
    XCTAssertEqual(many.count, 40, "none skipped")
    let busyRuns = many.dropFirst().map(\.start.quick).split(separator: false).map(\.count)
    XCTAssertTrue(busyRuns.allSatisfy { (1...5).contains($0) })
    XCTAssertTrue(busyRuns.contains { $0 >= 4 }, "longer runs, sometimes")
    XCTAssertGreaterThan(busyRuns.filter { $0 <= 3 }.count, busyRuns.filter { $0 >= 4 }.count, "mostly 2 or 3")
    XCTAssertEqual([0.1, 0.5, 0.8, 0.9].map(PeakSoundQueue.quickRun), [2, 3, 4, 5])
    // Four in and four out hurry early too.
    var eight = PeakSoundQueue()
    eight.add((1...4).map { (ping, enter($0)) } + (5...8).map { (back, leave($0)) })
    XCTAssertTrue(played(&eight).contains { $0.start.quick })
    // Others catching up: at half the one before's length.
    var others = PeakSoundQueue(random: { 0.5 })
    others.add(Array(repeating: long, count: 20))
    let run = played(&others)
    XCTAssertEqual(run.count, 20)
    XCTAssertEqual(run[2].at - run[1].at, 0.5, accuracy: 0.01, "a quick one at half of 1 s, at its rate")
  }

  /// Two pings waiting play at the quick spacing, and one on its own rings out; so does one that comes after the last
  /// has rung down, though a run was under way. One that comes while another rings is quick. (Up to 1.8.0's trial,
  /// three new labels at once rang out one after another.)
  func testTwoPingsWaitingPlayQuickAndOneRingsOut() {
    var queue = PeakSoundQueue(random: { 0.5 })  // the rate 1, runs of 3
    queue.add([(ping, enter(1)), (ping, enter(2))])
    let two = played(&queue)
    XCTAssertEqual(two.map(\.start.quick), [false, true])
    XCTAssertTrue(PeakSoundQueue.quickSonar.contains(two[1].at - two[0].at))
    queue.add([(ping, enter(3))])
    let alone = played(&queue, from: 10)
    XCTAssertEqual(alone.map(\.at), [10])
    XCTAssertEqual(alone.map(\.start.quick), [false], "on its own: rings out, its light the natural one")
    // One more while it rings: quick.
    queue.add([(ping, enter(4))])
    let soon = played(&queue, from: 10.3)
    XCTAssertEqual(soon.map(\.start.quick), [true])
    XCTAssertTrue(PeakSoundQueue.quickSonar.contains(soon[0].at - 10), "\(soon[0].at - 10)")
  }

  /// After a run of quick pings, the next waits only until the last has fallen 25 dB, at its rate, its light still
  /// lasting its whole ring-down. A ping with no ping waiting rings out: a return waits for its ring-down.
  func testAfterARunThePingBeforeIsFollowedAt25DBDown() {
    var queue = PeakSoundQueue(random: { 0.5 })  // the rate 1, runs of 3
    queue.add((1...5).map { (ping, enter($0)) })
    let starts = played(&queue)
    XCTAssertEqual(starts.map(\.start.quick), [false, true, true, true, false])
    XCTAssertEqual(starts[4].at - starts[3].at, 1.2, accuracy: 0.05, "25 dB down, not rung down at 2 s")
    XCTAssertNotEqual(starts[4].start.voice, starts[3].start.voice, "it rings on under the next")
    // A return waiting after a run: the ping rings down first.
    var mixed = PeakSoundQueue(random: { 0.5 })
    mixed.add((1...4).map { (ping, enter($0)) } + [(back, enter(5))])
    let then = played(&mixed)
    XCTAssertEqual(then.map(\.start.quick), [false, true, true, true, false])
    XCTAssertEqual(then[4].at - then[3].at, 2.0, accuracy: 0.05, "rung down")
    // One on its own rings out: the next to come after waits for its ring-down, not its 25 dB.
    var lone = PeakSoundQueue(random: { 0.5 })
    lone.add([(ping, enter(1))])
    XCTAssertEqual(played(&lone).count, 1)
    XCTAssertEqual(lone.enterPlaying(at: 1.9)?.at, 0, "still ringing at 1.9 s")
    XCTAssertNil(lone.enterPlaying(at: 2.01))
  }

  /// A sound plays only if its reason holds at its turn: an enter while its label shows, a leave while it's still
  /// gone. One left out leaves no gap.
  func testASoundWhoseReasonWentIsLeftOutAndLeavesNoGap() {
    var queue = PeakSoundQueue(random: { 0.5 })
    queue.add([(ping, enter(1)), (ping, enter(2)), (back, leave(3)), (ping, enter(4))])
    // Label 3 comes back before its turn, label 2 leaves before its turn.
    let starts = played(&queue) { $0 != self.enter(2) && $0 != self.leave(3) }
    XCTAssertEqual(starts.map(\.start.event.label), [1, 4])
    XCTAssertEqual(starts.last?.at ?? 0, 0.725, accuracy: 1e-9, "the next's time from the last that played, quick")
    var other = PeakSoundQueue()
    other.add([(ping, enter(5))])
    XCTAssertEqual(other.start(now: 0) { _ in false }.dropped, [enter(5)])
    XCTAssertNil(other.nextStart)
  }

  /// Every return plays at one level, on its own or in a run.
  func testAReturnPlaysAtOneLevel() {
    var queue = PeakSoundQueue(random: { 0 })  // no nudge down
    queue.add([(back, leave(1))])
    XCTAssertEqual(queue.start(now: 0).start?.decibels ?? -9, 0, accuracy: 1e-9, "on its own")
    var run = PeakSoundQueue(random: { 0 })
    run.add([(back, leave(1)), (back, leave(2))])
    XCTAssertEqual(run.start(now: 0).start?.decibels ?? -9, 0, accuracy: 1e-9, "in a run")
  }

  /// A ping whose label leaves while it rings is cut: where it is in its version, and the next waits for the ending.
  /// A sound that isn't a ping, or a ping that has rung down, isn't cut.
  func testAPingCutShort() {
    var queue = PeakSoundQueue(random: { 0.5 })  // the rate 1
    queue.add([(ping, enter(1)), (ping, enter(2))])
    XCTAssertEqual(queue.start(now: 0).start?.event, enter(1))
    let cut = queue.cut(1, now: 0.7, ending: 0.42)
    XCTAssertEqual(cut?.voice, 0)
    XCTAssertEqual(cut?.position ?? 0, 0.7, accuracy: 1e-9)
    XCTAssertEqual(queue.nextStart ?? 0, 1.12, accuracy: 1e-9, "the next once the ending is done")
    XCTAssertNil(queue.cut(1, now: 0.8, ending: 0.42), "once")
    XCTAssertNil(queue.cut(2, now: 0.8, ending: 0.42), "not yet playing")
    XCTAssertTrue(queue.removeEnter(of: 2))
    XCTAssertNil(queue.nextStart)
    var plain = PeakSoundQueue()
    plain.add([(pop, enter(3))])
    _ = plain.start(now: 0)
    XCTAssertNil(plain.cut(3, now: 0.05, ending: 0.42), "only pings")
    var rung = PeakSoundQueue(random: { 0.5 })
    rung.add([(ping, enter(4))])
    _ = rung.start(now: 0)
    XCTAssertNil(rung.cut(4, now: 2.1, ending: 0.42), "rung down")
  }

  func testAVersionAndANudgeAreNeverTheSameTwiceInARow() {
    // 100 queues, each with numbers of its own that are the same every run: 45 pings each, never a version or a nudge
    // twice in a row. Every version plays, counted over them all: 45 pings of one queue miss one of the eight now and
    // then (about 1 queue in 130), which says nothing about the rule.
    var versions: Set<Int> = []
    for seed in 1...100 {
      var numbers = Seeded(seed: UInt64(seed))
      var queue = PeakSoundQueue(random: { numbers.next() })
      var starts: [PeakSoundQueue.Start] = []
      var from = 0.0
      for k in 0..<45 {
        queue.add([(ping, enter(2 * k)), (back, leave(2 * k + 1))])
        let run = played(&queue, from: from)
        starts += run.map(\.start)
        from = (run.last?.at ?? from) + 3
      }
      let pings = starts.filter { $0.sound == "Ping" }
      XCTAssertEqual(pings.count, 45, "seed \(seed)")
      for (a, b) in zip(pings, pings.dropFirst()) {
        XCTAssertNotEqual(a.version, b.version, "seed \(seed)")
        XCTAssertNotEqual(a.rate, b.rate, "seed \(seed)")
      }
      XCTAssertTrue(
        pings.allSatisfy { abs($0.rate - 1) <= 0.004 && $0.decibels <= 0 && $0.decibels >= -1.2 }, "seed \(seed)")
      versions.formUnion(pings.map(\.version))
    }
    XCTAssertEqual(versions, Set(0..<8), "every version plays")
    // Even a random number that never changes.
    var still = PeakSoundQueue(random: { 0.3 })
    still.add([ping, ping, pop, pop])
    let same = played(&still).map(\.start)
    XCTAssertNotEqual(same[0].version, same[1].version)
    XCTAssertNotEqual(same[0].rate, same[1].rate)
    XCTAssertNotEqual(same[2].rate, same[3].rate)
    XCTAssertTrue(same[2...].allSatisfy { abs($0.rate - 1) <= 0.015 && $0.decibels >= -1 })
  }

  /// Labels that come in one picture are one sound: the picture's `new`, however many.
  /// A label may be gone two sweeps and come back as itself, never less than 1.5 s: at half-second sweeps 1.5 s, at
  /// 5 s sweeps 10 s, so a label missing from one slow sweep stays itself, with no sound.
  func testALabelsGraceFollowsTheSweeps() {
    func run(sweep: TimeInterval) -> (back: TimeInterval, gone: Int, new: Set<Int>) {
      var labels = NewLabels()
      let a = peak(1, column: 100, time: 0)
      let b = peak(2, column: 300, time: 0)
      _ = labels.next([a, b], nearby: 7, continuing: false, now: t0, since: t0, sweep: t0)
      for k in 1...4 {
        _ = labels.next([a, b], nearby: 7, now: t0 + Double(k) * sweep, since: t0, sweep: t0 + Double(k) * sweep)
      }
      // One sweep without label 2, then back.
      var gone = 0
      _ = labels.next([a], nearby: 7, now: t0 + 5 * sweep, since: t0, sweep: t0 + 5 * sweep)
      gone += labels.gone(now: t0 + 5.9 * sweep)
      let back = labels.next([a, b], nearby: 7, now: t0 + 6 * sweep, since: t0, sweep: t0 + 6 * sweep)
      gone += back.gone + labels.gone(now: t0 + 20 * sweep)
      return (labels.back, gone, back.new)
    }
    let quick = run(sweep: 0.54)
    XCTAssertEqual(quick.back, 1.5, "half-second sweeps: unchanged")
    XCTAssertEqual(quick.gone, 0)
    let slow = run(sweep: 5)
    XCTAssertEqual(slow.back, 10, accuracy: 1e-9, "two 5 s sweeps")
    XCTAssertEqual(slow.gone, 0, "a slow sweep's blink isn't a leave")
    XCTAssertEqual(slow.new, [], "nor a new label")
    // Gone longer than two slow sweeps: it went.
    var labels = NewLabels()
    let a = peak(1, column: 100, time: 0)
    for k in 0...4 { _ = labels.next([a], nearby: 7, continuing: k > 0, now: t0 + Double(k) * 5, since: t0, sweep: t0 + Double(k) * 5) }
    _ = labels.next([], nearby: 7, now: t0 + 25, since: t0, sweep: t0 + 25)
    XCTAssertEqual(labels.gone(now: t0 + 34.9), 0)
    XCTAssertEqual(labels.gone(now: t0 + 35), 1)
  }

  func testLabelsThatComeAndGoTogetherAreOnePicture() {
    var labels = NewLabels()
    let old = [peak(1, column: 40, time: -100), peak(2, column: 200, time: -50)]
    _ = labels.next(old, nearby: 7, continuing: false, now: t0, since: t0)
    let three = [peak(3, column: 100, time: 1), peak(4, column: 300, time: 1), peak(5, column: 400, time: 1)]
    let came = labels.next(old + three, nearby: 7, now: t0 + 1, since: t0)
    XCTAssertEqual(came.new, [3, 4, 5])
    XCTAssertEqual(came.gone, 0)
    // Two go in one picture: gone once away a sweep, none before.
    let leaving = labels.next([old[0], three[0]], nearby: 7, now: t0 + 2, since: t0)
    XCTAssertEqual(leaving.leftLabels.map(\.column).sorted(), [200, 300, 400], "told as they leave, for a ping's cut")
    XCTAssertTrue(leaving.leftLabels.allSatisfy { $0.at == t0 + 2 })
    XCTAssertEqual(leaving.gone, 0)
    XCTAssertEqual(labels.leaving, t0 + 2 + labels.back)
    XCTAssertEqual(labels.back, 1.5, "no sweeps known: the least")
    XCTAssertEqual(labels.gone(now: t0 + 3), 0, "may come back")
    XCTAssertEqual(labels.gone(now: t0 + 3.5), 3, "one old and two of the three, together")
    XCTAssertNil(labels.leaving)
    // One away a moment, back as itself: never gone.
    _ = labels.next([old[0]], nearby: 7, now: t0 + 4, since: t0)
    XCTAssertEqual(labels.next([old[0], three[0]], nearby: 7, now: t0 + 4.5, since: t0).gone, 0)
    XCTAssertEqual(labels.gone(now: t0 + 9), 0)
  }

  /// A label added by hand isn't counted as it goes, nor the labels of a hold started over (Clear Peaks, another
  /// span) or hidden.
  func testNoLeaveForAHandLabelAHoldStartedOverOrHidden() {
    var labels = NewLabels()
    let shown = [peak(1, column: 40, time: -100), peak(2, column: 200, time: -50, byHand: true)]
    _ = labels.next(shown, nearby: 7, continuing: false, now: t0, since: t0)
    _ = labels.next([shown[0]], nearby: 7, now: t0 + 1, since: t0)
    XCTAssertEqual(labels.gone(now: t0 + 3), 0, "by hand")
    _ = labels.next(shown, nearby: 7, now: t0 + 4, since: t0)
    let over = labels.next([peak(1, column: 300, time: 5)], nearby: 7, now: t0 + 5, since: t0 + 5)
    XCTAssertEqual(over.new, [1], "the new hold's labels come")
    XCTAssertEqual(labels.gone(now: t0 + 9), 0, "the old hold's didn't go")
    labels.reset()
    XCTAssertEqual(labels.gone(now: t0 + 20), 0, "hidden")
  }
}
