import Foundation

@testable import TinySAKit

/// The Mac's text recognition made ready once in a test process, with no time limit, before any test times a label
/// read. Its first read in a new test binary compiles its models for the Neural Engine, about 40 s, minutes on a busy
/// Mac, and a test that gave a read 60 s ran past that and failed (1.8.0, with two other runs going). Called from the
/// class setUp of each test class whose tests wait a limited time for labels to be read.
enum VisionWarm {
  private static let lock = NSLock()
  private static var done = false

  static func once() {
    lock.lock()
    defer { lock.unlock() }
    guard !done else { return }
    done = true
    guard let screen = try? Fixture.screen("screen-915.png"), let graph = Graph.find(on: screen) else { return }
    _ = GraphScale.read(graph, on: screen)
  }
}
