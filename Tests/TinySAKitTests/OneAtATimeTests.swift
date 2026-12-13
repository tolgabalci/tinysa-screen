import XCTest

@testable import TinySAKit

final class OneAtATimeTests: XCTestCase {
  /// Asked five times while its work runs, it runs once more when that ends, with the latest asked: never two at once.
  func testOneAtATimeWithTheLatestNext() {
    let gate = DispatchSemaphore(value: 0)
    let done = DispatchSemaphore(value: 0)
    let ran = LockedValue<[Int]>([])
    let atOnce = LockedValue(0)
    let most = LockedValue(0)
    let reads = OneAtATime<Int>("test") { input in
      atOnce.value += 1
      most.value = max(most.value, atOnce.value)
      if input == 0 { gate.wait() }  // the first held until asked again
      ran.value.append(input)
      atOnce.value -= 1
      done.signal()
    }
    reads.run(0)
    for k in 1...5 { reads.run(k) }
    gate.signal()
    XCTAssertEqual(done.wait(timeout: .now() + 2), .success)
    XCTAssertEqual(done.wait(timeout: .now() + 2), .success)
    XCTAssertEqual(done.wait(timeout: .now() + 0.2), .timedOut, "no third")
    XCTAssertEqual(ran.value, [0, 5], "the first, then the latest asked meanwhile")
    XCTAssertEqual(most.value, 1, "never two at once")
    XCTAssertFalse(reads.busy)
    reads.run(6)
    XCTAssertEqual(done.wait(timeout: .now() + 2), .success)
    XCTAssertEqual(ran.value, [0, 5, 6], "and again once idle")
  }
}
