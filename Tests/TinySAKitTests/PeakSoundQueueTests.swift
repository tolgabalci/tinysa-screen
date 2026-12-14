import XCTest

@testable import TinySAKit

/// The peaks' sounds (`PeakSoundQueue`): every event in order, a quick run of them, four voices, softer for each one
/// playing, the sonar's spacing, a cap on those waiting, versions and nudges never the same twice; and which labels
/// went for good (`NewLabels.gone`).
final class PeakSoundQueueTests: XCTestCase {
  private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
  private let pop = PeakSoundQueue.Sound(name: "Pop", durations: [0.5])
  private let ping = PeakSoundQueue.Sound(name: "Ping", sonar: .ping, durations: Array(repeating: 2.6, count: 8))
  private let back = PeakSoundQueue.Sound(name: "Return", sonar: .return, durations: Array(repeating: 2.2, count: 8))

  private func peak(_ number: Int, column: Int, time: TimeInterval, byHand: Bool = false) -> PeakHold.Peak {
    var peak = PeakHold.Peak(column: column, row: 100, time: t0 + time)
    peak.number = number
    peak.byHand = byHand
    return peak
  }

  /// Everything the queue starts from 0 to `until`, asked at its own times, as the app's timer does.
  private func played(
    _ queue: inout PeakSoundQueue, until: TimeInterval = 60, holds: (PeakSoundQueue.Event) -> Bool = { _ in true }
  ) -> [(at: Double, start: PeakSoundQueue.Start)] {
    var starts: [(Double, PeakSoundQueue.Start)] = []
    var now = 0.0
    while now <= until, let due = queue.nextStart {
      now = max(now, due)
      if let start = queue.start(now: now, holds: holds).start { starts.append((now, start)) }
    }
    return starts
  }

  func testEveryEventPlaysInOrderAsAQuickRun() {
    var queue = PeakSoundQueue()
    let leave = PeakSoundQueue.Sound(name: "Tink", durations: [0.3])
    queue.add([pop, pop, leave])  // a picture: two came, one went
    let starts = played(&queue)
    XCTAssertEqual(starts.map(\.start.sound), ["Pop", "Pop", "Tink"], "enters first, none left out")
    XCTAssertEqual(starts.map(\.at), [0, 0.25, 0.5])
  }

  func testFourVoicesTheOldestStoppedAndEachPlayingMakesTheNextSofter() {
    var queue = PeakSoundQueue(random: { 0 })  // no nudge down, the rate 1.5 % low
    let long = PeakSoundQueue.Sound(name: "Long", durations: [5])
    queue.add([long, long, long, long])
    let first = played(&queue)
    XCTAssertEqual(first.map(\.start.voice), [0, 1, 2, 3])
    XCTAssertEqual(first.map(\.start.decibels), [0, -2, -4, -6], "2 dB softer for each one playing")
    queue.add([long])
    let fifth = played(&queue)
    XCTAssertEqual(fifth.first?.start.voice, 0, "the one that started first stops")
    XCTAssertEqual(fifth.first?.start.decibels, -6, "three still playing")
  }

  func testSonarIsSpacedAsHeardAndRingsOut() {
    var queue = PeakSoundQueue(random: { 0.5 })
    queue.add([ping, ping, back, back])
    let starts = played(&queue)
    XCTAssertEqual(starts.map(\.at), [0, 2.0, 3.1, 4.6], "ping to ping 2 s, to its return 1.1, return to return 1.5")
    XCTAssertTrue(starts.allSatisfy { $0.start.decibels <= 0 && $0.start.decibels >= -1.2 }, "no softening")
    queue.add([ping])
    XCTAssertEqual(queue.nextStart ?? 0, 4.6 + 1.6, accuracy: 1e-9, "return to ping 1.6 s")
    // A sonar sound after another sound: the quick run.
    queue.add([pop])
    _ = played(&queue)
    queue.add([ping])
    XCTAssertEqual(queue.nextStart ?? 0, 6.2 + 0.25 + 0.25, accuracy: 1e-9)
  }

  func testAtMostFourWait() {
    var queue = PeakSoundQueue()
    queue.add(Array(repeating: ping, count: 9))
    XCTAssertEqual(queue.waitingCount, PeakSoundQueue.mostWaiting)
    XCTAssertEqual(PeakSoundQueue.mostWaiting, 4)
    XCTAssertNotNil(queue.start(now: 0).start)
    queue.add([ping, ping])
    XCTAssertEqual(queue.waitingCount, 4, "one more, once one has gone")
  }

  private func enter(_ label: Int) -> PeakSoundQueue.Event { .init(label: label, enter: true) }
  private func leave(_ label: Int) -> PeakSoundQueue.Event { .init(label: label, enter: false) }

  /// A sound plays only if its reason holds at its turn: an enter while its label shows, a leave while it's still
  /// gone. One left out leaves no gap.
  func testASoundWhoseReasonWentIsLeftOutAndLeavesNoGap() {
    var queue = PeakSoundQueue(random: { 0.5 })
    queue.add([(ping, enter(1)), (ping, enter(2)), (back, leave(3)), (ping, enter(4))])
    // Label 2 goes before its turn, and label 3 comes back.
    let starts = played(&queue) { $0 != self.enter(2) && $0 != self.leave(3) }
    XCTAssertEqual(starts.map(\.start.event.label), [1, 4])
    XCTAssertEqual(starts.map(\.at), [0, 2.0], "the next ping's time from the last that played")
    var other = PeakSoundQueue()
    other.add([(ping, enter(5))])
    XCTAssertEqual(other.start(now: 0) { _ in false }.dropped, [enter(5)])
    XCTAssertNil(other.nextStart)
  }

  /// A return alone, with no sound ringing or waiting, plays at half: one after a ping that rings, or in a run, as it
  /// is.
  func testALoneReturnPlaysAtHalf() {
    var queue = PeakSoundQueue(random: { 0 })  // no nudge down
    queue.add([(back, leave(1))])
    XCTAssertEqual(queue.start(now: 0).start?.decibels ?? 0, -6.02, accuracy: 0.01, "alone")
    var after = PeakSoundQueue(random: { 0 })
    after.add([(ping, enter(1)), (back, leave(2))])
    let pair = played(&after)
    XCTAssertEqual(pair.last?.start.decibels ?? -9, 0, accuracy: 1e-9, "the ping still rings")
    var run = PeakSoundQueue(random: { 0 })
    run.add([(back, leave(1)), (back, leave(2))])
    XCTAssertEqual(run.start(now: 0).start?.decibels ?? -9, 0, accuracy: 1e-9, "another waits")
    XCTAssertEqual(PeakSoundQueue.lone, -6.02, accuracy: 0.01)
  }

  /// A ping whose label goes while it rings is cut: where it is in its version, and the next keeps its time from the
  /// ping's start. A sound that isn't a ping, or a ping that has ended, isn't cut.
  func testAPingCutShortKeepsTheRhythm() {
    var queue = PeakSoundQueue(random: { 0.5 })  // the rate 1
    queue.add([(ping, enter(1)), (ping, enter(2))])
    XCTAssertEqual(queue.start(now: 0).start?.event, enter(1))
    let cut = queue.cut(1, now: 0.7, ending: 0.22)
    XCTAssertEqual(cut?.voice, 0)
    XCTAssertEqual(cut?.position ?? 0, 0.7, accuracy: 1e-9)
    XCTAssertEqual(queue.nextStart, 2.0, "the run keeps its time")
    XCTAssertNil(queue.cut(1, now: 0.8, ending: 0.22), "once")
    XCTAssertNil(queue.cut(2, now: 0.8, ending: 0.22), "not yet playing")
    var plain = PeakSoundQueue()
    plain.add([(pop, enter(3))])
    _ = plain.start(now: 0)
    XCTAssertNil(plain.cut(3, now: 0.1, ending: 0.22), "only pings")
    XCTAssertTrue(queue.removeEnter(of: 2))
    XCTAssertNil(queue.nextStart)
  }

  func testAVersionAndANudgeAreNeverTheSameTwiceInARow() {
    var queue = PeakSoundQueue()
    queue.add(Array(repeating: ping, count: 4))
    var starts = played(&queue).map(\.start)
    for _ in 0..<40 {
      queue.add([ping, back])
      starts += played(&queue).map(\.start)
    }
    let pings = starts.filter { $0.sound == "Ping" }
    XCTAssertGreaterThan(pings.count, 40)
    for (a, b) in zip(pings, pings.dropFirst()) {
      XCTAssertNotEqual(a.version, b.version)
      XCTAssertNotEqual(a.rate, b.rate)
    }
    XCTAssertEqual(Set(pings.map(\.version)).count, 8, "every version plays")
    XCTAssertTrue(pings.allSatisfy { abs($0.rate - 1) <= 0.004 && $0.decibels <= 0 && $0.decibels >= -1.2 })
    // Even a random number that never changes.
    var still = PeakSoundQueue(random: { 0.3 })
    still.add([ping, ping, pop, pop])
    let same = played(&still).map(\.start)
    XCTAssertNotEqual(same[0].version, same[1].version)
    XCTAssertNotEqual(same[0].rate, same[1].rate)
    XCTAssertNotEqual(same[2].rate, same[3].rate)
    XCTAssertTrue(same[2...].allSatisfy { abs($0.rate - 1) <= 0.015 && $0.decibels >= -1 - 2 * 3 })
  }

  /// Labels that come in one picture are one sound: the picture's `new`, however many.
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
    XCTAssertEqual(labels.leaving, t0 + 2 + NewLabels.back)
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
