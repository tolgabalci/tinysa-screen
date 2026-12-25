import XCTest

@testable import TinySAKit

/// A program's long recording: its frames and its peak hold's states go to a file once they're older than the window
/// could still ask for (`FrameRecorder.secondsInMemory`, `MomentList`), each read back as it was, so the recording's
/// GIF and its peaks are the same wherever they were kept.
final class PeakMomentsTests: XCTestCase {
  let start = Date(timeIntervalSinceReferenceDate: 800_000_000.125)
  static let span = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)

  func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

  /// A screen like the analyzer's for sweep `n`: a dotted grid every 24 rows from x = 30, a noise floor around row 204
  /// that differs from sweep to sweep, and a burst that hops (none every fifth sweep).
  func screen(_ n: Int) -> Snapshot {
    var screen = Snapshot(
      width: 480, height: 320, pixels: Array(repeating: Snapshot.pixel(r: 0, g: 0, b: 0), count: 480 * 320))
    let grey = Snapshot.pixel(r: 0x83, g: 0x81, b: 0x83)
    let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
    for y in stride(from: 0, through: 240, by: 24) {
      for x in stride(from: 30, to: 480, by: 2) { screen.pixels[y * 480 + x] = grey }
    }
    for y in stride(from: 0, through: 240, by: 2) { screen.pixels[y * 480 + 30] = grey }
    var seed = UInt64(n) &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    for x in 30..<480 {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      let row = 200 + Int(seed >> 33) % 9
      for y in row...(row + 3) { screen.pixels[y * 480 + x] = yellow }
    }
    if n % 5 != 4 {
      let column = 60 + (n * 97) % 380
      for y in (90 + n % 30)...204 { screen.pixels[y * 480 + column] = yellow }
    }
    return screen
  }

  /// A program's recording of `sweeps` sweeps a second apart, as a session makes one: each screen to the recorder and
  /// to a hold of `window` seconds, whose changes the recorder keeps; what's older than `inMemory` seconds in the file
  /// (nil: as long as the recorder keeps things in memory unless told, ten minutes). Its clip, and each state its hold
  /// had, as it was noted.
  func recorded(
    sweeps: Int, window: TimeInterval?, inMemory: TimeInterval?
  ) throws -> (clip: Clip, states: [PeakHold.State?]) {
    let recorder = FrameRecorder()
    XCTAssertEqual(recorder.secondsInMemory, 600, "as long as the window may keep or record")
    if let inMemory { recorder.secondsInMemory = inMemory }
    let hold = PeakHold(readsLabels: false)
    hold.window = window
    var states: [PeakHold.State?] = []
    let id = recorder.begin(at: at(0), longest: 3600, uncapped: true)
    for n in 0..<sweeps {
      let screen = screen(n)
      if n == 3 { hold.know(Self.span, for: screen) }  // its labels read a few sweeps in
      if n == sweeps / 2 { hold.reset() }  // Clear Peaks half way
      recorder.add(screen, at: at(Double(n)))
      hold.add(screen, at: at(Double(n)))
      if n == sweeps / 2 {
        recorder.notePeaks(nil, at: at(Double(n) - 0.5))
        states.append(nil)
      }
      recorder.notePeaks(hold.state, at: at(Double(n)), hidden: n % 11 == 10)
      states.append(hold.state)
      if let inMemory {
        // A sweep a second: the seconds' frames and states, and the ones on the screen as they began.
        XCTAssertLessThanOrEqual(recorder.peaksMemory, (Int(inMemory) + 3) * 19_000, "sweep \(n): its states in memory")
        XCTAssertLessThanOrEqual(recorder.memory, (Int(inMemory) + 2) * 40_000, "sweep \(n): its frames in memory")
      }
    }
    return (try XCTUnwrap(recorder.end(id, at: at(Double(sweeps)))), states)
  }

  /// A GIF made of a recording shows what the window showed while its peaks were paused: no new peak picked up, and
  /// one picked up once they played again. Up to 1.8.0's build 605 a GIF's own hold knew nothing of Pause and labelled
  /// a signal that came up meanwhile.
  func testAGIFFollowsTheWindowsPause() throws {
    /// The grid and the floor, a signal at each of `columns`, and a pixel under the graph that differs each sweep, as
    /// the analyzer's screen does (an unchanged screen brings no frame).
    func picture(_ columns: [Int], _ n: Int) -> Snapshot {
      var screen = self.screen(4)
      let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
      screen.pixels[310 * 480 + 5 + n] = yellow
      for column in columns { for y in 100...204 { screen.pixels[y * 480 + column] = yellow } }
      return screen
    }
    let recorder = FrameRecorder()
    let hold = PeakHold(readsLabels: false)
    hold.window = 60
    var now = at(0)  // the window notes a change with no frame's time (a pause) at the time it happened
    hold.onChange = { state, time in recorder.notePeaks(state, at: time ?? now) }
    let id = recorder.begin(at: at(0), longest: 60)
    func sweep(_ n: Int, _ columns: [Int]) {
      let screen = picture(columns, n)
      now = at(Double(n))
      recorder.add(screen, at: at(Double(n)))
      hold.add(screen, at: at(Double(n)), labels: Self.span)
    }
    for n in 0..<3 { sweep(n, [100]) }
    now = at(2.5)
    hold.pause(true, at: now)
    for n in 3..<6 { sweep(n, [100, 300]) }  // a signal comes up while paused
    XCTAssertEqual(hold.state?.peaks.map(\.column), [100], "the window picks up nothing new")
    let clip = try XCTUnwrap(recorder.end(id, at: at(6)))
    let gif = clip.peaksReplayed(window: 60, fresh: false, count: 5)
    XCTAssertEqual(gif.peaks(at: at(5.5))?.peaks.map(\.column), [100], "nor does the GIF")
    // Played again: picked up in both.
    let more = recorder.begin(at: at(6), longest: 60)
    now = at(6.5)
    hold.pause(false, at: now)
    for n in 7..<9 { sweep(n, [100, 300]) }
    XCTAssertEqual(Set(hold.state?.peaks.map(\.column) ?? []), [100, 300])
    let after = try XCTUnwrap(recorder.end(more, at: at(9)))
    let replayed = after.peaksReplayed(window: 60, fresh: false, count: 5)
    XCTAssertEqual(Set(replayed.peaks(at: at(8.5))?.peaks.map(\.column) ?? []), [100, 300])
  }

  /// A GIF lets go of a held level when the window did, in short: on for 3 sweeps, Record as it stopped, a Peak
  /// hold time of 3 s. The window holds it until 3 s after its last sweep, the GIF did until 3 s after its first
  /// (`testAGIFLetsGoOfALevelWhenTheWindowDidFromTheFile` has the long case, the states in a file too).
  func testAGIFLetsGoOfALevelWhenTheWindowDid() throws {
    func picture(_ on: Bool, _ n: Int) -> Snapshot {
      var screen = self.screen(4)
      let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
      screen.pixels[310 * 480 + 5 + n % 400] = yellow  // a pixel under the graph: a frame for every sweep
      if on { for y in 100...204 { screen.pixels[y * 480 + 300] = yellow } }
      return screen
    }
    let recorder = FrameRecorder()
    let hold = PeakHold(readsLabels: false)
    hold.window = 3
    var now = at(0)
    hold.onChange = { state, time in recorder.notePeaks(state, at: time ?? now) }
    var id: UUID?
    var held: [Int: Bool] = [:]
    for n in 0..<7 {
      if n == 3 { id = recorder.begin(at: at(3), longest: 60) }
      let screen = picture(n < 3, n)
      now = at(Double(n))
      recorder.add(screen, at: now)
      hold.add(screen, at: now, labels: Self.span)
      held[n] = hold.state?.peaks.contains { $0.column == 300 } ?? false
    }
    XCTAssertEqual(held[4], true, "until 3 s after its last sweep, at 2 s")
    XCTAssertEqual(held[5], false)
    let clip = try XCTUnwrap(recorder.end(try XCTUnwrap(id), at: at(7)))
    let gif = clip.peaksReplayed(window: 3, fresh: false, count: 5)
    for n in 3..<7 {
      let there = gif.peaks(at: at(Double(n) + 0.5))?.peaks.contains { $0.column == 300 } ?? false
      XCTAssertEqual(there, held[n], "\(n) s")
    }
  }

  /// A GIF lets go of a held level when the window did. A signal on for 20 s that stopped before the recording
  /// began: with a Peak hold time of 30 s the window holds its peak until 30 s after its last sweep. A GIF's hold
  /// begins from the window's state, which said only when each level first came in, so the GIF let it go 30 s after
  /// its first sweep, 19 s early here. The state now says when each level was last reached too, and the note of an
  /// unchanged state keeps the latest (this picture's state never changes while the signal is on). On demand: 112
  /// sweeps, the states in memory and in a file.
  func testAGIFLetsGoOfALevelWhenTheWindowDidFromTheFile() throws {
    try onlyOnDemand("recording")
    func picture(_ on: Bool, _ n: Int) -> Snapshot {
      var screen = self.screen(4)
      let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
      screen.pixels[310 * 480 + 5 + n % 400] = yellow  // a pixel under the graph: a frame for every sweep
      if on { for y in 100...204 { screen.pixels[y * 480 + 300] = yellow } }
      return screen
    }
    for inMemory in [nil, 5.0] as [TimeInterval?] {
      let recorder = FrameRecorder()
      if let inMemory { recorder.secondsInMemory = inMemory }  // the notes before then in the file
      let hold = PeakHold(readsLabels: false)
      hold.window = 30
      var now = at(0)
      hold.onChange = { state, time in recorder.notePeaks(state, at: time ?? now) }
      var id: UUID?
      var held: [Int: Bool] = [:]  // the window's: whether the peak at column 300 is held after each sweep
      for n in 0..<56 {
        if n == 22 { id = recorder.begin(at: at(22), longest: 60) }
        let screen = picture(n < 20, n)
        now = at(Double(n))
        recorder.add(screen, at: now)
        hold.add(screen, at: now, labels: Self.span)
        held[n] = hold.state?.peaks.contains { $0.column == 300 } ?? false
      }
      XCTAssertEqual(held[48], true, "30 s after its last sweep, at 19 s")
      XCTAssertEqual(held[49], false)
      XCTAssertEqual(hold.state?.lastReached.count, 450, "four bytes a column")
      let clip = try XCTUnwrap(recorder.end(try XCTUnwrap(id), at: at(56)))
      let gif = clip.peaksReplayed(window: 30, fresh: false, count: 5)
      for n in 22..<56 {
        let there = gif.peaks(at: at(Double(n) + 0.5))?.peaks.contains { $0.column == 300 } ?? false
        XCTAssertEqual(there, held[n], "\(n) s, states in memory for \(inMemory.map { "\($0) s" } ?? "all")")
      }
      // A GIF with a hold time of its own goes by that, from the last sweep too.
      let short = clip.peaksReplayed(window: 10, fresh: false, count: 5)
      XCTAssertEqual(short.peaks(at: at(28.5))?.peaks.contains { $0.column == 300 }, true)
      XCTAssertEqual(short.peaks(at: at(29.5))?.peaks.contains { $0.column == 300 }, false)
    }
    // Until cleared nothing is let go, and a state says when each level was last reached all the same
    // (`testAGIFFromAWindowHeldUntilCleared`).
    let forever = PeakHold(readsLabels: false)
    forever.window = nil
    forever.add(picture(true, 0), at: at(0), labels: Self.span)
    XCTAssertEqual(forever.state?.lastReached.count, 450)
  }

  /// A GIF with a hold time of its own, from the window's peaks held until cleared, lets go of a level that long
  /// after it was last reached, not after it first came in: on from 0 to 19 s, Record at 22 s, the GIF's 10 s holds
  /// it to 29 s (build 616: not at all, the window held it until cleared). On demand: 40 sweeps.
  func testAGIFFromAWindowHeldUntilCleared() throws {
    try onlyOnDemand("recording")
    func picture(_ on: Bool, _ n: Int) -> Snapshot {
      var screen = self.screen(4)
      let yellow = Snapshot.pixel(r: 255, g: 255, b: 0)
      screen.pixels[310 * 480 + 5 + n % 400] = yellow  // a pixel under the graph: a frame for every sweep
      if on { for y in 100...204 { screen.pixels[y * 480 + 300] = yellow } }
      return screen
    }
    let recorder = FrameRecorder()
    let forever = PeakHold(readsLabels: false)
    forever.window = nil
    var now = at(0)
    forever.onChange = { state, time in recorder.notePeaks(state, at: time ?? now) }
    var id: UUID?
    for n in 0..<40 {
      if n == 22 { id = recorder.begin(at: at(22), longest: 60) }
      now = at(Double(n))
      recorder.add(picture(n < 20, n), at: now)
      forever.add(picture(n < 20, n), at: now, labels: Self.span)
    }
    XCTAssertEqual(forever.state?.peaks.contains { $0.column == 300 }, true, "held until cleared")
    let clip = try XCTUnwrap(recorder.end(try XCTUnwrap(id), at: at(40)))
    let gif = clip.peaksReplayed(window: 10, fresh: false, count: 5)
    for n in 22..<40 {
      let there = gif.peaks(at: at(Double(n) + 0.5))?.peaks.contains { $0.column == 300 } ?? false
      XCTAssertEqual(there, n < 29, "\(n) s")
    }
  }

  /// A state packed for the file and read back is the same state: every row, every time to its last bit, its peaks,
  /// its labels, with or without each of them.
  func testAStateReadBackFromItsBytesIsTheSame() throws {
    try onlyOnDemand("recording")
    let (clip, _) = try recorded(sweeps: 40, window: 7, inMemory: nil)
    let held = clip.peaks.compactMap(\.state)
    XCTAssertGreaterThan(held.count, 30)
    XCTAssertTrue(held.contains { $0.scale == nil } && held.contains { $0.scale != nil })
    XCTAssertTrue(held.contains { !$0.peaks.isEmpty })
    for state in held {
      let back = try XCTUnwrap(PeakHold.State(packed: state.packed))
      XCTAssertEqual(back, state)
      func bits(_ times: [Date?]) -> [UInt64?] { times.map { $0?.timeIntervalSinceReferenceDate.bitPattern } }
      XCTAssertEqual(bits(back.times), bits(state.times))
      XCTAssertEqual(back.lastReached, state.lastReached, "which == leaves out")
    }
    XCTAssertTrue(held.contains { $0.lastReached.contains { $0 != PeakHold.State.never } })
    XCTAssertLessThan(try XCTUnwrap(held.last).packed.count, 8_000, "a tinySA Ultra's line, about 7 KB")

    // Made by hand: nothing seen in some columns, no times, numbers of any size, no labels, peaks without theirs.
    let graph = Graph(left: -3, right: 9, top: 0, bottom: 240, gridRows: [0, 24, 240])
    let odd = PeakHold.State(
      graph: graph, rows: [nil, 0, 239, nil, Int.max, Int.min, -1], times: [nil, .distantPast, .distantFuture, at(0.1)],
      scale: nil,
      peaks: [
        PeakHold.Peak(number: 7, column: 3, row: 9, frequency: nil, level: nil, time: nil),
        PeakHold.Peak(number: 1, column: -4, row: 0, frequency: .max, level: -0.0, time: at(1e-9)),
      ], since: at(-1e6), window: nil, quietSpot: (-5, 1 << 40))
    let oddBack = try XCTUnwrap(PeakHold.State(packed: odd.packed))
    XCTAssertEqual(oddBack, odd)
    XCTAssertEqual(oddBack.peaks[1].level?.sign, .minus, "minus zero, as it was")
    var small = odd
    small.rows = [nil, 12, Int(Int16.max), -32_767]  // two bytes a row
    small.scale = Self.span
    small.window = 0.5
    XCTAssertEqual(PeakHold.State(packed: small.packed), small)
    var edge = small
    edge.rows = [Int(Int16.min)]  // what two bytes keep for "nothing seen": whole, then
    XCTAssertEqual(PeakHold.State(packed: edge.packed), edge)
    let empty = PeakHold.State(graph: graph, rows: [], scale: nil, peaks: [], since: start, window: 60)
    XCTAssertEqual(PeakHold.State(packed: empty.packed), empty)

    // Bytes that aren't a state's: none of it missing, nothing after it, no other format.
    let bytes = small.packed
    for count in 0..<bytes.count { XCTAssertNil(PeakHold.State(packed: bytes.prefix(count)), "\(count) bytes of it") }
    XCTAssertNil(PeakHold.State(packed: bytes + [0]))
    XCTAssertNil(PeakHold.State(packed: [5] + bytes.dropFirst()), "a format to come")
    XCTAssertNil(PeakHold.State(packed: [3] + bytes.dropFirst()), "format 3 has no last-reached seconds: left over")
    XCTAssertNil(PeakHold.State(packed: [2] + bytes.dropFirst()), "format 2 has no threshold: it's left over")
    XCTAssertNil(PeakHold.State(packed: [1] + bytes.dropFirst()), "format 1 has no by-hand flags: they're left over")
    // The threshold's row travels with the state, and a state packed before it had one reads back with none.
    var judged = small
    judged.threshold = 150
    XCTAssertEqual(PeakHold.State(packed: judged.packed)?.threshold, 150)
    XCTAssertNotEqual(PeakHold.State(packed: judged.packed), small, "a state with a threshold isn't one without")
    // Format 4's addition is the count of the last-reached seconds and four bytes each; format 3's a flag and the
    // threshold's row, 8 bytes.
    var reached = small
    reached.lastReached = [PeakHold.State.never, 800_000_019, 0, .max]
    XCTAssertEqual(PeakHold.State(packed: reached.packed)?.lastReached, reached.lastReached)
    XCTAssertEqual(reached.packed.count, small.packed.count + 16)
    var three = [UInt8](empty.packed.dropLast(4))  // the count, with none to follow
    three[0] = 3
    XCTAssertEqual(PeakHold.State(packed: Data(three)), empty, "as format 3 wrote it")
    var before = [UInt8](empty.packed.dropLast(9 + 4))
    before[0] = 2
    XCTAssertEqual(PeakHold.State(packed: Data(before)), empty, "as format 2 wrote it")
    XCTAssertNil(PeakHold.State(packed: Data(repeating: 0xFF, count: 400)))
  }

  /// A list's states older than its seconds are in the file, the one held at that moment and the later ones in memory;
  /// each moment still says when, whether the hold was on, hidden, its period and its labels, and gives its state as
  /// it was. Moments let go are no longer counted.
  func testAListsOlderStatesAreInAFile() throws {
    let (clip, _) = try recorded(sweeps: 30, window: 5, inMemory: nil)
    let moments = clip.peaks
    XCTAssertFalse(moments.contains(where: \.onDisk), "a short recording: all in memory")
    let one = try XCTUnwrap(moments.map(\.size).max())
    XCTAssertGreaterThan(one, 14_000, "a tinySA Ultra's line: 450 rows and 450 times")
    XCTAssertLessThan(one, 17_000)
    var list = MomentList(seconds: 3)
    for moment in moments { list.append(moment) }
    XCTAssertEqual(list.count, moments.count)
    let latest = try XCTUnwrap(moments.last).time
    for (kept, moment) in zip(list.all, moments) {
      XCTAssertEqual(kept.time, moment.time)
      XCTAssertEqual(kept.hidden, moment.hidden)
      XCTAssertEqual(kept.isOn, moment.state != nil)
      XCTAssertEqual(kept.window, moment.state?.window)
      XCTAssertEqual(kept.scale, moment.state?.scale)
      XCTAssertEqual(kept.state, moment.state)
      XCTAssertEqual(kept.size, kept.onDisk ? 0 : moment.size)
      // In the file: those whose next had come 3 seconds before the latest (a sweep a second: 4 seconds old or more).
      let age = latest.timeIntervalSince(kept.time)
      XCTAssertEqual(kept.onDisk, kept.isOn && age > 3.5, "\(age) s old")
    }
    XCTAssertEqual(list.memory, moments.suffix(4).reduce(0) { $0 + $1.size })
    XCTAssertTrue(moments.contains { !$0.isOn } && moments.contains(where: \.hidden), "off and held back among them")
    // At another time, its state where it is.
    let moved = try XCTUnwrap(list.all.first(where: \.onDisk)).at(at(99))
    XCTAssertEqual(moved.time, at(99))
    XCTAssertTrue(moved.onDisk)
    XCTAssertNotNil(moved.state)

    list.removeFirst(list.count)  // all but its last
    XCTAssertEqual(list.count, 1)
    XCTAssertEqual(list.memory, try XCTUnwrap(moments.last).size)
    list.append(try XCTUnwrap(moments.last).at(latest.addingTimeInterval(1)))
    XCTAssertFalse(list.all.contains(where: \.onDisk), "the last seconds in memory")

    // Told how far back instead: those no longer held at that moment; the one held then, and the latest, stay.
    var told = MomentList()
    for moment in moments { told.append(moment) }
    XCTAssertFalse(told.all.contains(where: \.onDisk), "all in memory until told")
    told.file(before: at(10.5))
    XCTAssertEqual(told.all.filter(\.onDisk).map(\.time), moments.filter { $0.isOn && $0.time < at(10) }.map(\.time))
    told.file(before: .distantFuture)
    XCTAssertEqual(told.all.filter { $0.isOn && !$0.onDisk }.count, 1, "the latest alone in memory")
    XCTAssertEqual(told.last?.onDisk, false)
    for (kept, moment) in zip(told.all, moments) { XCTAssertEqual(kept.state, moment.state) }
  }

  /// A program's long recording takes no more memory than its last minutes do (checked sweep by sweep): its older
  /// frames and its hold's older states are in the file. Its clip has every frame and every state, in order, as it
  /// was. Once it has ended, they're let go.
  func testAProgramsLongRecordingIsKeptOutOfMemory() throws {
    try onlyOnDemand("recording")
    let (clip, states) = try recorded(sweeps: 120, window: 20, inMemory: 8)
    XCTAssertEqual(clip.frames.count, 120)
    XCTAssertEqual(clip.frames.filter(\.onDisk).count, 111, "all but its last 8 seconds, and the frame as they began")
    for (n, frame) in clip.frames.enumerated() where n % 7 == 0 {
      XCTAssertEqual(frame.snapshot(), screen(n), "frame \(n)")
    }
    XCTAssertEqual(clip.peaks.count, states.count)
    XCTAssertEqual(clip.peaks.filter { $0.isOn && !$0.onDisk }.count, 9)
    for (moment, state) in zip(clip.peaks, states) { XCTAssertEqual(moment.state, state) }
    XCTAssertTrue(clip.hasPeaks)
    XCTAssertEqual(clip.lastHoldSeconds, 20)
    XCTAssertEqual(clip.peaks(at: at(50.5)), states[50], "the hold then")
    XCTAssertNil(clip.peaks(at: at(59.7)), "cleared half way")
    XCTAssertEqual(clip.peaks(at: at(80.5)), states[81], "and after (the clear is a moment too)")
  }

  /// The window's own stay in memory: the seconds it keeps and its own recordings, however long a program has been
  /// recording beside them; and with no program recording, nothing goes to a file at all.
  func testWhatTheWindowCanAskForStaysInMemory() throws {
    try onlyOnDemand("recording")
    let recorder = FrameRecorder()
    recorder.secondsInMemory = 5
    recorder.keepRecent = 5
    let hold = PeakHold(readsLabels: false)
    func sweep(_ n: Int) {
      recorder.add(screen(n), at: at(Double(n)))
      hold.add(screen(n), at: at(Double(n)))
      recorder.notePeaks(hold.state, at: at(Double(n)))
    }
    for n in 0..<20 { sweep(n) }
    let kept = try XCTUnwrap(recorder.recent(at: at(19)))
    XCTAssertFalse(kept.frames.contains(where: \.onDisk) || kept.peaks.contains(where: \.onDisk), "no program records")
    let window = recorder.begin(at: at(19.5), before: 5, longest: 600)  // the window's Record, 5 seconds before it
    let program = recorder.begin(at: at(19.5), longest: 3600, uncapped: true)
    for n in 20..<50 { sweep(n) }
    let own = try XCTUnwrap(recorder.end(window, at: at(49.5)))
    XCTAssertEqual(own.start, at(14.5))
    XCTAssertFalse(own.frames.contains(where: \.onDisk), "the window's recording: its frames in memory")
    XCTAssertFalse(own.peaks.contains(where: \.onDisk), "and its hold's states")
    for n in 50..<70 { sweep(n) }  // the program's alone now: older than 5 seconds, to the file
    let long = try XCTUnwrap(recorder.end(program, at: at(69.5)))
    XCTAssertEqual(long.frames.count, 51)
    XCTAssertEqual(long.frames.filter(\.onDisk).map(\.time), (19..<64).map { at(Double($0)) })
    // Its hold's states too: those no longer held 5 seconds before the last sweep (the hold doesn't change on every
    // sweep, and the state held then, from a sweep before, stays).
    let changes = long.peaks.map(\.time)
    let older = zip(changes, changes.dropFirst()).filter { $0.1 <= at(64) }.map(\.0)
    XCTAssertEqual(long.peaks.filter(\.onDisk).map(\.time), older)
    XCTAssertGreaterThan(older.count, 30)
    for (n, frame) in zip(19..., long.frames) where n % 5 == 0 {
      XCTAssertEqual(frame.snapshot(), screen(n), "frame \(n)")
    }
    // The program's ended: what the window keeps is in memory again as it comes, and the file's go with their seconds.
    for n in 70..<80 { sweep(n) }
    let after = try XCTUnwrap(recorder.recent(at: at(79)))
    XCTAssertFalse(after.frames.contains(where: \.onDisk) || after.peaks.contains(where: \.onDisk))
  }

  /// The GIF's hold made again from the frames is the same whether the recording's states, and its own, were in
  /// memory or in the file; so are the peaks a reply lists, and the GIF, byte for byte.
  func testAReplayItsPeaksAndItsGIFAreTheSameFromTheFile() throws {
    try onlyOnDemand("recording")
    let (inMemory, _) = try recorded(sweeps: 24, window: 6, inMemory: nil)
    let (inFile, _) = try recorded(sweeps: 24, window: 6, inMemory: 0)
    XCTAssertFalse(inMemory.peaks.contains(where: \.onDisk) || inMemory.frames.contains(where: \.onDisk))
    XCTAssertEqual(inFile.peaks.filter { $0.isOn && !$0.onDisk }.count, 1, "the latest alone in memory")
    XCTAssertEqual(inFile.frames.filter { !$0.onDisk }.count, 1)
    func same(_ a: Clip, _ b: Clip, _ what: String) {
      XCTAssertEqual(a.peaks.count, b.peaks.count, what)
      for (x, y) in zip(a.peaks, b.peaks) {
        XCTAssertEqual(x.time, y.time, what)
        XCTAssertEqual(x.hidden, y.hidden, what)
        XCTAssertEqual(x.state, y.state, what)
      }
      XCTAssertEqual(PeakTally.of(a), PeakTally.of(b), what)
    }
    same(inMemory, inFile, "as recorded")
    for (window, fresh) in [(TimeInterval?.none, true), (6, false)] {
      let whole = inMemory.peaksReplayed(window: window, from: at(4), fresh: fresh, count: 5)
      XCTAssertFalse(whole.peaks.contains(where: \.onDisk))
      XCTAssertGreaterThan(whole.peaks.count, 12)
      XCTAssertFalse(PeakTally.of(whole).isEmpty)
      let filed = inFile.peaksReplayed(window: window, from: at(4), fresh: fresh, count: 5, inMemory: 0)
      XCTAssertGreaterThan(filed.peaks.filter(\.onDisk).count, 12)
      same(whole, filed, "held \(window.map { "\($0) s" } ?? "until cleared"), \(fresh ? "fresh" : "carried on")")
      let some = inFile.peaksReplayed(window: window, from: at(4), fresh: fresh, count: 5, inMemory: 2)
      same(whole, some, "2 s in memory")
    }
    let options = GIFOptions(scale: 1, framesPerSecond: 1, peaks: PeakLook())  // an image a sweep
    let replayed = inMemory.peaksReplayed(window: 6, fresh: false, count: 5)
    let fromFile = inFile.peaksReplayed(window: 6, fresh: false, count: 5, inMemory: 0)
    let gif = try XCTUnwrap(GIF.make(replayed, options: options))
    XCTAssertGreaterThan(gif.images, 20)
    XCTAssertEqual(try XCTUnwrap(GIF.make(fromFile, options: options)).data, gif.data, "the hold made again")
    XCTAssertEqual(
      try XCTUnwrap(GIF.make(inFile, options: options)).data, try XCTUnwrap(GIF.make(inMemory, options: options)).data,
      "the hold as recorded")
    XCTAssertNotEqual(
      try XCTUnwrap(GIF.make(replayed, options: GIFOptions(scale: 1, framesPerSecond: 1))).data, gif.data,
      "its peaks are drawn")
  }

  /// A hold's moments fitted to a clip keep their states where they are (none read back to be kept anew).
  func testMomentsFittedToAClipKeepTheirStatesInTheFile() throws {
    try onlyOnDemand("recording")
    let (clip, states) = try recorded(sweeps: 20, window: nil, inMemory: 0)
    let fitted = Automation.within(clip, clip.peaks, ending: states.last ?? nil)
    XCTAssertEqual(fitted.count, clip.peaks.count + 1)
    XCTAssertEqual(fitted.dropLast().map(\.onDisk), clip.peaks.map(\.onDisk))
    XCTAssertEqual(fitted.filter(\.onDisk).count, clip.peaks.filter(\.isOn).count - 1)
    for (moment, state) in zip(fitted, states) { XCTAssertEqual(moment.state, state) }
    XCTAssertEqual(fitted.last?.time, clip.end)
    XCTAssertEqual(fitted.last?.state, states.last ?? nil)
  }
}
