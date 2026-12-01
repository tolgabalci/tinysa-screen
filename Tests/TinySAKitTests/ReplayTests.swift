import XCTest

@testable import TinySAKit

/// Replay: the seconds kept played back in order, none left out, at up to its speed, then on through the frames that
/// came meanwhile until the live screen; stopped when asked.
final class ReplayTests: XCTestCase {
  /// A screen of its own: frames the same as the one before aren't kept twice.
  private func screen(_ n: Int) -> Snapshot {
    Snapshot(width: 8, height: 4, pixels: [UInt32](repeating: UInt32(n), count: 32))
  }

  private final class Shown: @unchecked Sendable {
    private let lock = NSLock()
    private var times: [Date] = []
    private var behind: [TimeInterval] = []
    func add(_ frame: Replay.Frame) {
      lock.lock()
      times.append(frame.time)
      behind.append(frame.behind)
      lock.unlock()
    }
    var all: [Date] {
      lock.lock()
      defer { lock.unlock() }
      return times
    }
    var lags: [TimeInterval] {
      lock.lock()
      defer { lock.unlock() }
      return behind
    }
  }

  func testTheTitleSaysHowLongItReplays() {
    XCTAssertEqual(Replay.title(60), "1 minute replay")
    XCTAssertEqual(Replay.title(45), "45 seconds replay")
    XCTAssertEqual(Replay.title(90), "1 minute 30 seconds replay")
    XCTAssertEqual(Replay.title(120.4), "2 minutes replay")
    XCTAssertEqual(Replay.title(1), "1 second replay")
    XCTAssertEqual(Replay.title(0.3), "1 second replay")
  }

  func testThePaceIsAtMostTheFastest() {
    let start = Date()
    let frames = (0..<5).map { (content: start.addingTimeInterval(Double($0)), wall: start.addingTimeInterval(Double($0) / 20)) }
    XCTAssertEqual(Replay.pace(frames, fastest: 20), 20, accuracy: 0.01)
    let slow = (0..<5).map { (content: start.addingTimeInterval(Double($0)), wall: start.addingTimeInterval(Double($0) / 8)) }
    XCTAssertEqual(Replay.pace(slow, fastest: 20), 8, accuracy: 0.01, "the Mac behind: as fast as it went")
    XCTAssertEqual(Replay.pace(Array(frames.prefix(1)), fastest: 20), 20)
  }

  func testItPlaysEveryFrameInOrderThenTheOnesThatCameMeanwhileToTheLiveScreen() throws {
    let recorder = FrameRecorder()
    recorder.keepRecent = 60
    let now = Date()
    var kept: [Date] = []
    for i in 0..<20 {  // the last 10 s, a frame every half second
      let time = now.addingTimeInterval(-10 + Double(i) * 0.5)
      recorder.add(screen(i), at: time)
      kept.append(time)
    }
    let replay = Replay(recorder: recorder, speed: 50)  // 10 s in a fifth of a second
    let shown = Shown()
    let ended = expectation(description: "caught up")
    let outcome = LockedValue<Bool?>(nil)
    let latestAtEnd = LockedValue<Date?>(nil)
    let seconds = try XCTUnwrap(
      replay.start(
        show: { frame, done in
          shown.add(frame)
          done()
        },
        ended: { caughtUp in
          latestAtEnd.value = recorder.latestSnapshot()?.time
          outcome.value = caughtUp
          ended.fulfill()
        }))
    XCTAssertEqual(seconds, 10, accuracy: 0.5)
    // The live screen goes on meanwhile: three more frames as it plays (further apart than the recorder's closest,
    // 50 ms, inside which a frame replaces the one before).
    var live: [Date] = []
    for i in 0..<3 {
      Thread.sleep(forTimeInterval: 0.08)
      let time = Date()
      recorder.add(screen(100 + i), at: time)
      live.append(time)
    }
    wait(for: [ended], timeout: 10)
    XCTAssertEqual(outcome.value, true, "caught up with the live screen")
    let times = shown.all
    XCTAssertEqual(Array(times.prefix(kept.count)), kept, "every kept frame, in order")
    XCTAssertEqual(times, kept + live.filter { $0 <= times.last! }, "then the frames that came, none left out")
    XCTAssertEqual(times.last, latestAtEnd.value, "up to the live screen's latest as it ended")
    XCTAssertEqual(shown.lags.last ?? -1, 0, accuracy: 0.001)
  }

  func testItPlaysNoFasterThanItsSpeed() throws {
    let recorder = FrameRecorder()
    recorder.keepRecent = 60
    let now = Date()
    for i in 0..<6 { recorder.add(screen(i), at: now.addingTimeInterval(-5 + Double(i))) }
    let replay = Replay(recorder: recorder, speed: 20)  // 5 s in a quarter of a second
    let ended = expectation(description: "caught up")
    let began = Date()
    let finished = LockedValue<Date?>(nil)
    _ = try XCTUnwrap(
      replay.start(
        show: { _, done in done() },
        ended: { _ in
          finished.value = Date()
          ended.fulfill()
        }))
    wait(for: [ended], timeout: 5)
    let took = try XCTUnwrap(finished.value).timeIntervalSince(began)
    XCTAssertGreaterThanOrEqual(took, 0.24, "5 s at 20×: a quarter of a second at least")
    XCTAssertLessThan(took, 2)
  }

  func testStoppedItEndsWhereItIs() throws {
    let recorder = FrameRecorder()
    recorder.keepRecent = 60
    let now = Date()
    for i in 0..<40 { recorder.add(screen(i), at: now.addingTimeInterval(-40 + Double(i))) }
    let replay = Replay(recorder: recorder, speed: 20)  // 40 s: two seconds
    let shown = Shown()
    let ended = expectation(description: "stopped")
    let outcome = LockedValue<Bool?>(nil)
    _ = try XCTUnwrap(
      replay.start(
        show: { frame, done in
          shown.add(frame)
          if shown.all.count == 3 { replay.stop() }
          done()
        },
        ended: { caughtUp in
          outcome.value = caughtUp
          ended.fulfill()
        }))
    wait(for: [ended], timeout: 5)
    XCTAssertEqual(outcome.value, false)
    XCTAssertLessThanOrEqual(shown.all.count, 4)
  }

  func testStoppedWhileWaitingForAFarFrameItEndsAtOnce() throws {
    let recorder = FrameRecorder()
    recorder.keepRecent = 60
    let now = Date()
    recorder.add(screen(1), at: now.addingTimeInterval(-50))
    recorder.add(screen(2), at: now.addingTimeInterval(-10))  // 40 s on: two seconds away at 20×
    let replay = Replay(recorder: recorder, speed: 20)
    let ended = expectation(description: "stopped")
    let stoppedAt = LockedValue<Date?>(nil)
    let endedAt = LockedValue<Date?>(nil)
    _ = try XCTUnwrap(
      replay.start(
        show: { _, done in
          done()
          stoppedAt.value = Date()
          replay.stop()  // during the wait for the next, far frame
        },
        ended: { _ in
          endedAt.value = Date()
          ended.fulfill()
        }))
    wait(for: [ended], timeout: 5)
    let took = try XCTUnwrap(endedAt.value).timeIntervalSince(try XCTUnwrap(stoppedAt.value))
    XCTAssertLessThan(took, 0.5, "not the two seconds to the next frame")
  }

  func testNothingKeptNothingToReplay() {
    let recorder = FrameRecorder()
    XCTAssertNil(Replay(recorder: recorder).start(show: { _, done in done() }, ended: { _ in }))
    recorder.keepRecent = 60
    XCTAssertNil(Replay(recorder: recorder).start(show: { _, done in done() }, ended: { _ in }), "no frame yet")
  }
}
