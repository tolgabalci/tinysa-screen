import Foundation
import XCTest

extension XCTestCase {
  /// Whether the on-demand suite is running (`scripts/scenarios.sh` sets TINYSA_SCREEN_SCENARIOS).
  static var onDemand: Bool { ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil }

  /// A slow test that runs only in the on-demand suite, which runs as its area's files change (check.sh calls
  /// `scripts/scenarios.sh --changed`) and in full before a release: not in `swift test`'s ordinary run.
  func onlyOnDemand(_ area: String) throws {
    try XCTSkipUnless(Self.onDemand, "scripts/scenarios.sh \(area) runs this")
  }
}
