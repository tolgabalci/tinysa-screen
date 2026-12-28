import Foundation
import XCTest

@testable import TinySAKit

/// Every entry of the real-analyzer corpus (`CorpusEntry`), played through the hold and the side list's log, with what
/// its manifest expects. An entry whose files are in a local corpus that isn't here is skipped, and said.
final class CorpusTests: XCTestCase {
  /// On demand only (`scripts/scenarios.sh`): not part of `swift test`'s ordinary run.
  override func setUpWithError() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh runs these")
  }

  func testEveryEntry() throws {
    let entries = try CorpusEntry.all()
    XCTAssertFalse(entries.isEmpty)
    var skipped: [String] = []
    for var entry in entries {
      guard let frames = try entry.frames() else {
        skipped.append(entry.name)
        continue
      }
      XCTAssertFalse(frames.isEmpty, "\(entry.name): no pictures")
      if let known = entry.manifest["knownFailure"] as? String {
        // Fails until it's fixed, and then says so: take the line out of the manifest.
        XCTExpectFailure("\(entry.name): \(known)") { check(entry, CorpusRun(frames), frames) }
      } else {
        check(entry, CorpusRun(frames), frames)
      }
    }
    if !skipped.isEmpty { print("Corpus entries in TINYSA_SCREEN_CORPUS, not here: \(skipped.joined(separator: ", "))") }
  }

  private func check(_ entry: CorpusEntry, _ run: CorpusRun, _ frames: [CorpusEntry.Frame]) {
    let name = entry.name
    let expect = entry.expect
    if let states = expect["states"] as? [String] {
      var seen: [String] = []
      for s in run.seen.map({ "\($0.screen)" }) where seen.last != s { seen.append(s) }
      XCTAssertEqual(seen, states, "\(name): the screens seen")
    }
    if let file = expect["final"] as? String {
      do {
        if let want = try entry.screen(file), let last = frames.last?.snapshot {
          let a = Self.rgb565(last)
          let b = Self.rgb565(want)
          XCTAssertEqual(a.count, b.count, name)
          let wrong = zip(a, b).filter { $0 != $1 }.count
          XCTAssertEqual(wrong, 0, "\(name): the last picture differs from \(file) in \(wrong) bytes")
        }
      } catch { XCTFail("\(name): \(error)") }
    }
    if let edge = expect["noPeaksFrom"] as? Int {
      var before: Set<Int> = []
      for s in run.seen {
        let columns = Set(s.state?.peaks.map(\.column) ?? [])
        if s.screen == .menu {
          for c in columns.subtracting(before) where c >= edge - 2 {
            XCTFail("\(name): a peak picked up at column \(c), under the menu, at \(s.time.timeIntervalSince(CorpusEntry.start)) s")
          }
        }
        before = columns
      }
    }
    if expect["keepsPeaks"] as? Bool == true {
      var held: Set<Int> = []
      for s in run.seen {
        let columns = Set(s.state?.peaks.map(\.column) ?? [])
        if s.screen != .graph {
          let lost = held.filter { c in !columns.contains { abs($0 - c) <= 2 } }
          XCTAssertTrue(lost.isEmpty, "\(name): peaks at \(lost.sorted()) lost on the \(s.screen) screen")
        }
        held = columns
      }
    }
    if expect["scaleKnown"] as? Bool == true {
      // Once read, the span stays known on the graph and under a menu over it.
      var known = false
      for s in run.seen where s.screen == .graph || s.screen == .menu {
        if s.state?.scale != nil { known = true } else if known {
          XCTFail("\(name): the span went unknown on the \(s.screen) screen at \(s.time.timeIntervalSince(CorpusEntry.start)) s")
        }
      }
    }
    if let most = expect["heldFloorAtMost"] as? Double {
      for s in run.seen {
        guard let state = s.state, let scale = state.scale else { continue }
        // The held line's middle, unless it's on the graph's last row, where the level isn't known.
        let held = state.rows.compactMap { $0 }.sorted()
        guard !held.isEmpty, held[held.count / 2] < state.graph.bottom - 1 else { continue }
        let floor = scale.level(atRow: Double(held[held.count / 2]))
        XCTAssertLessThanOrEqual(
          floor, most, "\(name): the noise held too high at \(s.time.timeIntervalSince(CorpusEntry.start)) s")
      }
    }
    if let least = expect["minPeaksAtEnd"] as? Int {
      XCTAssertGreaterThanOrEqual(run.seen.last?.state?.peaks.count ?? 0, least, "\(name): peaks held at the end")
    }
  }

  /// A byte log of the live screen plays to the same picture as its bytes fed at once: the keypad's stream cut into
  /// pieces with pauses between them, as a debug build's byte log keeps them.
  func testAByteLogPlaysAsItsStream() throws {
    let bytes = [UInt8](try Fixture.data("stream-keypad-v1.4-345.bin"))
    var lines: [String] = []
    var t = 1_796_000_000.0
    lines.append("{\"t\":\(t),\"out\":\"\(Self.hex(Array("text 45\r".utf8)))\"}")
    for piece in stride(from: 0, to: bytes.count, by: 700) {
      t += piece % 2100 == 0 ? 0.05 : 0.002
      lines.append("{\"t\":\(t),\"in\":\"\(Self.hex(Array(bytes[piece..<min(piece + 700, bytes.count)])))\"}")
    }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("corpus-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try lines.joined(separator: "\n").write(to: folder.appendingPathComponent("keypad.jsonl"), atomically: true, encoding: .utf8)
    setenv("TINYSA_SCREEN_CORPUS", folder.path, 1)
    defer { unsetenv("TINYSA_SCREEN_CORPUS") }
    var entry = CorpusEntry(
      name: "byte-log", manifest: ["source": ["kind": "bytelog", "start": "screen-keypad-center.png", "file": "corpus:keypad.jsonl"]])
    let frames = try XCTUnwrap(try entry.frames())
    XCTAssertGreaterThan(frames.count, 1, "a picture at each pause after a drawing")
    XCTAssertEqual(entry.commands.map(\.text), ["text 45"])
    let want = try Fixture.screen("screen-keypad-center-45.png")
    XCTAssertEqual(Self.rgb565(try XCTUnwrap(frames.last).snapshot), Self.rgb565(want))
    XCTAssertTrue(zip(frames, frames.dropFirst()).allSatisfy { $0.time < $1.time }, "in order")
  }

  static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

  static func rgb565(_ screen: Snapshot) -> [UInt16] {
    screen.pixels.map { pixel in
      let (r, g, b) = Snapshot.rgb(pixel)
      return UInt16(r >> 3) << 11 | UInt16(g >> 2) << 5 | UInt16(b >> 3)
    }
  }
}
