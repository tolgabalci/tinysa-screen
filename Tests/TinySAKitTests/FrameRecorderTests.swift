import ImageIO
import XCTest

@testable import TinySAKit

final class FrameRecorderTests: XCTestCase {
  let zero = Date(timeIntervalSinceReferenceDate: 800_000_000)

  /// A small screen, different for each `n`.
  func screen(_ n: Int, width: Int = 4) -> Snapshot {
    Snapshot(width: width, height: 2, pixels: (0..<(width * 2)).map { UInt32($0 + 1000 * n) })
  }

  func at(_ seconds: TimeInterval) -> Date { zero.addingTimeInterval(seconds) }

  /// A frame unpacked lets go of Foundation's unpacked bytes at once, not when the caller's pool drains: a recording's
  /// end replays its peaks over every frame in one loop (`Clip.peaksReplayed`), and before this a 30-minute recording
  /// at 20× took the Mac 630 MB more as it ended. Four hundred frames of a tinySA Ultra's screen (600 KB each
  /// unpacked), unpacked in one loop, leave the process's memory where it was, within tens of megabytes.
  /// A frame keeps the session's mark that its levels may be stale (`Snapshot.levelsMayBeStale`), so a replay passes it
  /// over as the window's hold did.
  func testAFrameKeepsItsStaleMark() {
    var screen = Snapshot(width: 4, height: 2, pixels: Array(repeating: 0, count: 8))
    screen.levelsMayBeStale = true
    XCTAssertEqual(RecordedFrame(screen, at: zero).snapshot()?.levelsMayBeStale, true)
    screen.levelsMayBeStale = false
    XCTAssertEqual(RecordedFrame(screen, at: zero).snapshot()?.levelsMayBeStale, false)
  }

  /// A screen is packed by its few colours (`RecordedFrame.pack`): smaller than its pixels packed as they are, and
  /// unpacked pixel for pixel. A frame of more than 256 colours is packed as its pixels are, and unpacked whole too.
  func testAFrameIsPackedByItsColoursAndUnpackedExactly() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/screen-915.png")
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    let screen = try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))))
    let frame = RecordedFrame(screen, at: zero)
    XCTAssertEqual(frame.snapshot()?.pixels, screen.pixels)
    let plain = try (screen.pixels.withUnsafeBufferPointer { Data(buffer: $0) } as NSData).compressed(using: .lzfse)
    XCTAssertLessThan(frame.size, plain.length, "smaller than its pixels packed as they are")
    let many = (0..<(64 * 32)).map { UInt32($0 * 7) }
    XCTAssertEqual(RecordedFrame(Snapshot(width: 64, height: 32, pixels: many), at: zero).snapshot()?.pixels, many)
  }

  func testUnpackingFramesInOneLoopHoldsNoneOfThem() throws {
    let pixels = (0..<(480 * 320)).map { UInt32(($0 * 2_654_435_761) % 7_919) }
    let frame = RecordedFrame(Snapshot(width: 480, height: 320, pixels: pixels), at: zero)
    XCTAssertEqual(frame.snapshot()?.pixels, pixels, "packed, and unpacked whole")
    func footprint() -> Int {
      var info = task_vm_info_data_t()
      var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
      let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
          task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
      }
      return result == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }
    let before = footprint()
    var unpacked = 0
    for _ in 0..<400 { unpacked += frame.snapshot()?.pixels.count ?? 0 }
    let grown = footprint() - before
    XCTAssertEqual(unpacked, 400 * 480 * 320)
    XCTAssertLessThan(grown, 60 << 20, "\(grown >> 20) MB more after unpacking 400 frames in one loop")
  }

  /// A recording keeps the screen as it was when it began, and every frame after, until it ends.
  func testRecordingKeepsFramesFromItsStart() throws {
    let recorder = FrameRecorder()
    for t in 0..<3 { recorder.add(screen(t), at: at(Double(t))) }
    XCTAssertEqual(recorder.memory, 0, "nothing kept while nothing records")
    let id = recorder.begin(at: at(2.5))
    recorder.add(screen(3), at: at(3))
    recorder.add(screen(4), at: at(4))
    let clip = try XCTUnwrap(recorder.end(id, at: at(4.5)))
    XCTAssertEqual(clip.frames.map(\.time), [at(2), at(3), at(4)])
    XCTAssertEqual(clip.frames.first?.snapshot(), screen(2))
    XCTAssertEqual(clip.start, at(2.5))
    XCTAssertEqual(clip.end, at(4.5))
    XCTAssertEqual(recorder.memory, 0, "frames let go when the recording ends")
    XCTAssertNil(recorder.end(id), "ends once")
  }

  /// Another program's recording runs as long as it's asked (past the ten minutes the window's may), and frames past
  /// the memory limit go to a file of their own, read back exactly; the memory counts only those left in it.
  func testAProgramsRecordingIsUncappedAndSpillsToAFile() throws {
    let recorder = FrameRecorder()
    let id = recorder.begin(at: at(0), longest: 3600, uncapped: true)
    recorder.add(screen(0), at: at(0))
    let inMemory = recorder.memory
    XCTAssertGreaterThan(inMemory, 0)
    recorder.memoryLimit = inMemory  // the rest to the file
    for t in 1...20 { recorder.add(screen(t), at: at(Double(t) * 60)) }
    XCTAssertEqual(recorder.memory, inMemory, "the frames since in the file")
    let clip = try XCTUnwrap(recorder.end(id, at: at(1250)))
    XCTAssertEqual(clip.duration, 1250, "past the ten minutes")
    XCTAssertEqual(clip.frames.count, 21)
    for (t, frame) in clip.frames.enumerated() { XCTAssertEqual(frame.snapshot(), screen(t), "frame \(t)") }
    XCTAssertEqual(recorder.memory, 0, "let go when it ends")
    // The window's are held to ten minutes still.
    let capped = recorder.begin(at: at(2000), longest: 3600)
    recorder.add(screen(30), at: at(2000))
    XCTAssertEqual(try XCTUnwrap(recorder.end(capped, at: at(2900))).duration, 600)
  }

  /// The window's recording starts before it began: its clip has the seconds kept then, which it holds on to while it
  /// runs (the kept seconds alone would let them go), and only as many as asked.
  func testRecordingStartsBeforeItBegan() throws {
    let recorder = FrameRecorder()
    recorder.keepRecent = 10
    for t in 0...20 { recorder.add(screen(t), at: at(Double(t))) }
    let all = recorder.begin(at: at(20), before: 60)
    let some = recorder.begin(at: at(20), before: 3)
    XCTAssertEqual(recorder.clipStart(all), at(10))
    XCTAssertEqual(recorder.clipStart(some), at(17))
    for t in 21...100 { recorder.add(screen(t), at: at(Double(t))) }
    XCTAssertEqual(recorder.clipStart(all), at(10), "held on to while it runs")
    let clip = try XCTUnwrap(recorder.end(all, at: at(100)))
    XCTAssertEqual(clip.start, at(10), "as far back as the seconds kept went")
    XCTAssertEqual(clip.frames.first?.snapshot(), screen(10))
    XCTAssertEqual(clip.frames.count, 91)
    XCTAssertEqual(try XCTUnwrap(recorder.end(some, at: at(100))).start, at(17))
    XCTAssertEqual(recorder.started(all), nil)
    XCTAssertNil(recorder.clipStart(all))
    // Just opened: the seconds kept go back only as far as the first frame.
    let fresh = FrameRecorder()
    fresh.keepRecent = 60
    fresh.add(screen(0), at: at(100))
    let early = fresh.begin(at: at(103), before: 60)
    XCTAssertEqual(fresh.clipStart(early), at(100))
  }

  /// A recording runs as long as it asks, up to ten minutes; two minutes unless it asks.
  func testRecordingRunsAsLongAsAsked() throws {
    let recorder = FrameRecorder()
    let long = recorder.begin(at: at(0), longest: 240)
    let tenMinutes = recorder.begin(at: at(0), longest: 600)
    let longest = recorder.begin(at: at(0), longest: 900)
    for t in stride(from: 0, through: 800, by: 10) { recorder.add(screen(t), at: at(Double(t))) }
    XCTAssertEqual(try XCTUnwrap(recorder.end(long, at: at(800))).duration, 240)
    XCTAssertEqual(try XCTUnwrap(recorder.end(tenMinutes, at: at(800))).duration, 600)
    XCTAssertEqual(try XCTUnwrap(recorder.end(longest, at: at(800))).duration, 600, "ten minutes at most")
  }

  /// A recording runs two minutes at most.
  func testRecordingStopsAtTwoMinutes() throws {
    let recorder = FrameRecorder()
    let id = recorder.begin(at: at(0))
    for t in stride(from: 0, through: 150, by: 10) { recorder.add(screen(t), at: at(Double(t))) }
    let clip = try XCTUnwrap(recorder.end(id, at: at(150)))
    XCTAssertEqual(clip.duration, 120)
    XCTAssertEqual(clip.frames.last?.time, at(120))
  }

  /// With seconds kept, the latest of them are always there, and older ones go, except the screen as it was when the
  /// kept seconds begin.
  func testKeepsTheLatestSeconds() throws {
    let recorder = FrameRecorder()
    recorder.keepRecent = 5
    for t in 0...20 { recorder.add(screen(t), at: at(Double(t))) }
    XCTAssertEqual(recorder.recentSeconds(at: at(20)), 5)
    let clip = try XCTUnwrap(recorder.recent(at: at(20)))
    XCTAssertEqual(clip.frames.map(\.time), (15...20).map { at(Double($0)) })
    XCTAssertEqual(clip.duration, 5)
    let part = try XCTUnwrap(recorder.recent(2, at: at(20)))
    XCTAssertEqual(part.frames.map(\.time), [at(18), at(19), at(20)])
    recorder.keepRecent = 0
    XCTAssertNil(recorder.recent(at: at(20)))
    XCTAssertEqual(recorder.memory, 0)
  }

  /// Just switched on, the kept seconds are as many as have come.
  func testKeptSecondsGrowFromNothing() throws {
    let recorder = FrameRecorder()
    recorder.add(screen(0), at: at(0))
    recorder.keepRecent = 60
    for t in 1...10 { recorder.add(screen(t), at: at(Double(t))) }
    XCTAssertEqual(recorder.recentSeconds(at: at(10)), 10)
    XCTAssertEqual(try XCTUnwrap(recorder.recent(at: at(10))).duration, 10)
    XCTAssertEqual(recorder.keepRecent, 60)
    recorder.keepRecent = 600
    XCTAssertEqual(recorder.keepRecent, 600, "ten minutes")
    recorder.keepRecent = 900
    XCTAssertEqual(recorder.keepRecent, 600, "ten minutes at most")
  }

  /// A screen that doesn't change is kept once: the GIF shows it until the next change.
  func testSameScreenIsKeptOnce() throws {
    let recorder = FrameRecorder()
    recorder.keepRecent = 60
    recorder.add(screen(1), at: at(0))
    recorder.add(screen(1), at: at(1))
    recorder.add(screen(1), at: at(2))
    recorder.add(screen(2), at: at(3))
    let clip = try XCTUnwrap(recorder.recent(at: at(4)))
    XCTAssertEqual(clip.frames.map(\.time), [at(0), at(3)])
    XCTAssertEqual(clip.arrivals, [at(0), at(1), at(2), at(3)], "but each time a picture came is")
  }

  /// A screen of another size (another analyzer) starts afresh: one GIF has one size.
  func testAnotherSizeStartsAfresh() throws {
    let recorder = FrameRecorder()
    recorder.keepRecent = 60
    recorder.add(screen(1), at: at(0))
    recorder.add(screen(2, width: 6), at: at(1))
    let clip = try XCTUnwrap(recorder.recent(at: at(2)))
    XCTAssertEqual(clip.frames.count, 1)
    XCTAssertEqual(clip.frames.first?.width, 6)
  }

  /// A recording running as the screen's size changes ends there, its frames kept, saying why: it isn't thrown away.
  /// A recording begun after it has the new screen; the recording is ended once.
  func testARecordingEndsWhereTheScreensSizeChanges() throws {
    let recorder = FrameRecorder()
    recorder.add(screen(1), at: at(0))
    let id = recorder.begin(at: at(0.5), uncapped: true)
    recorder.add(screen(2), at: at(1))
    recorder.add(screen(3), at: at(2))
    recorder.add(screen(4, width: 6), at: at(3))  // another analyzer
    XCTAssertEqual(recorder.recordingCount, 0, "not recording since")
    XCTAssertEqual(recorder.started(id), at(0.5))
    let later = recorder.begin(at: at(3.5))
    recorder.add(screen(5, width: 6), at: at(4))
    let clip = try XCTUnwrap(recorder.end(id, at: at(10)))
    XCTAssertEqual(clip.frames.map(\.time), [at(0), at(1), at(2)])
    XCTAssertEqual(clip.frames.last?.snapshot(), screen(3))
    XCTAssertEqual(clip.end, at(3), "to where the size changed")
    XCTAssertTrue(clip.ending?.contains("size changed") == true)
    XCTAssertNil(recorder.end(id), "ended once")
    let after = try XCTUnwrap(recorder.end(later, at: at(5)))
    XCTAssertEqual(after.frames.map(\.width), [6, 6])
    XCTAssertNil(after.ending)
  }

  /// Frames closer than 50 ms: the later replaces the earlier.
  func testCloseFramesReplaceEachOther() throws {
    let recorder = FrameRecorder()
    recorder.keepRecent = 60
    recorder.add(screen(1), at: at(0))
    recorder.add(screen(2), at: at(1))
    recorder.add(screen(3), at: at(1.02))
    let clip = try XCTUnwrap(recorder.recent(at: at(2)))
    XCTAssertEqual(clip.frames.map(\.time), [at(0), at(1.02)])
    XCTAssertEqual(clip.frames.last?.snapshot(), screen(3))
  }

  /// The last seconds of a clip, and the frame on the screen at a moment of it.
  func testClipParts() throws {
    let frames = (0...10).map { RecordedFrame(screen($0), at: at(Double($0))) }
    let clip = try XCTUnwrap(Clip(frames: frames, from: at(0.5), to: at(10.5)))
    XCTAssertEqual(clip.frames.count, 11)
    let last = clip.last(3)
    XCTAssertEqual(last.start, at(7.5))
    XCTAssertEqual(last.frames.map(\.time), [at(7), at(8), at(9), at(10)])
    XCTAssertEqual(clip.frame(at: at(4.2))?.time, at(4))
    XCTAssertEqual(clip.last(100).start, clip.start)
    // Before the first frame there is nothing to show: the clip starts with it.
    let late = try XCTUnwrap(Clip(frames: Array(frames[3...]), from: at(0), to: at(5)))
    XCTAssertEqual(late.start, at(3))
    XCTAssertNil(Clip(frames: frames, from: at(-5), to: at(-1)))
  }

  /// Frames are packed in memory, and come back exactly.
  func testFramesArePackedAndExact() {
    var pixels = [UInt32](repeating: Snapshot.pixel(r: 0, g: 0, b: 0), count: 480 * 320)
    for i in stride(from: 0, to: pixels.count, by: 97) { pixels[i] = Snapshot.pixel(r: 255, g: UInt8(i % 256), b: 0) }
    let screen = Snapshot(width: 480, height: 320, pixels: pixels)
    let frame = RecordedFrame(screen, at: zero)
    XCTAssertLessThan(frame.size, 480 * 320 * 4 / 10)
    XCTAssertEqual(frame.snapshot(), screen)
  }

  /// An old picture (a feeding program's, left on the disk from an earlier run) doesn't take the place of newer frames.
  func testOlderFramesAreLeftOut() throws {
    let recorder = FrameRecorder()
    recorder.keepRecent = 60
    for t in 0...5 { recorder.add(screen(t), at: at(100 + Double(t))) }
    recorder.add(screen(99), at: at(10))
    recorder.add(screen(6), at: at(106))
    let clip = try XCTUnwrap(recorder.recent(at: at(107)))
    XCTAssertEqual(clip.frames.map(\.time), (100...106).map { at(Double($0)) })
  }
}
