import Foundation

/// A frame of a recording: the screen at a moment, packed (`pack`) to a few tens of kilobytes; in memory, or for a
/// long recording, in a file of its own (`SpillFile`).
public struct RecordedFrame: Sendable {
  public let time: Date
  public let width: Int
  public let height: Int
  /// The snapshot's `levelsMayBeStale`: replays pass it over for levels as the window did.
  public let levelsMayBeStale: Bool
  /// The snapshot's `traceIsOld`: replays take no levels from it, as the window took none.
  public let traceIsOld: Bool
  /// The snapshot's `floorMaySettle`: a replay lets go of a raised floor as the window did.
  public let floorMaySettle: Bool
  private let storage: Storage

  private enum Storage: Sendable {
    case memory(Data)
    case disk(SpillFile, offset: UInt64, count: Int)
  }

  init(_ snapshot: Snapshot, at time: Date) {
    self.time = time
    width = snapshot.width
    height = snapshot.height
    levelsMayBeStale = snapshot.levelsMayBeStale
    traceIsOld = snapshot.traceIsOld
    floorMaySettle = snapshot.floorMaySettle
    storage = .memory(Self.pack(snapshot.pixels))
  }

  /// A frame's pixels packed: its colours in a table, each pixel a byte saying which, and those bytes LZFSE. A screen
  /// of the analyzer's has a few dozen colours (115 at most in an RFID inventory's). Packing the pixels themselves with
  /// LZFSE took 3.0 ms and 47 KB a frame, about 1% of a core while Instant replay memory keeps frames; this takes
  /// 2.0 ms and 29 KB (61 frames of an RFID inventory, 1.8.0). A frame of more colours is packed as before.
  /// Laid out as `paletteMark`, the number of colours, the colours, then the packed bytes, each number 4 bytes.
  static func pack(_ pixels: [UInt32]) -> Data {
    let raw = pixels.withUnsafeBufferPointer { Data(buffer: $0) }
    func plain() -> Data { (try? (raw as NSData).compressed(using: .lzfse) as Data) ?? raw }
    guard !pixels.isEmpty else { return plain() }
    // Each colour's place in the table, found by a hash of the colour, the next free slot where that's taken.
    let slots = 1024
    var keys = [UInt32](repeating: 0, count: slots)
    var places = [UInt8](repeating: 0, count: slots)
    var used = [Bool](repeating: false, count: slots)
    var colours: [UInt32] = []
    colours.reserveCapacity(256)
    var indices = Data(count: pixels.count)
    let fits = indices.withUnsafeMutableBytes { out -> Bool in
      let out = out.bindMemory(to: UInt8.self)
      var last = pixels[0] &+ 1
      var place: UInt8 = 0
      for (i, colour) in pixels.enumerated() {
        if colour != last {
          last = colour
          var slot = Int((colour &* 2_654_435_761) >> 22) & (slots - 1)
          while used[slot] && keys[slot] != colour { slot = (slot + 1) & (slots - 1) }
          if !used[slot] {
            guard colours.count < 256 else { return false }
            used[slot] = true
            keys[slot] = colour
            places[slot] = UInt8(colours.count)
            colours.append(colour)
          }
          place = places[slot]
        }
        out[i] = place
      }
      return true
    }
    guard fits, let packed = try? (indices as NSData).compressed(using: .lzfse) as Data else { return plain() }
    var data = Data(capacity: 8 + 4 * colours.count + packed.count)
    withUnsafeBytes(of: paletteMark) { data.append(contentsOf: $0) }
    withUnsafeBytes(of: UInt32(colours.count)) { data.append(contentsOf: $0) }
    colours.withUnsafeBufferPointer { data.append(UnsafeBufferPointer(start: $0.baseAddress, count: $0.count)) }
    data.append(packed)
    // Never the size of the pixels themselves, which `snapshot()` takes as unpacked.
    return data.count == raw.count ? plain() : data
  }

  /// The start of a frame packed with its colours' table ("pal1").
  static let paletteMark: UInt32 = 0x316C_6170

  /// `bytes` as `pack` made them with a table of colours: the frame's `count` pixels. Nil for bytes of another kind.
  static func unpackPalette(_ bytes: Data, count: Int) -> [UInt32]? {
    guard bytes.count > 8 else { return nil }
    let (mark, colours) = bytes.withUnsafeBytes {
      ($0.loadUnaligned(as: UInt32.self), $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self))
    }
    guard mark == paletteMark, colours >= 1, colours <= 256, bytes.count > 8 + 4 * Int(colours) else { return nil }
    let table: [UInt32] = bytes.withUnsafeBytes { raw in
      (0..<Int(colours)).map { raw.loadUnaligned(fromByteOffset: 8 + 4 * $0, as: UInt32.self) }
    }
    let packed = bytes.subdata(in: (bytes.startIndex + 8 + 4 * Int(colours))..<bytes.endIndex)
    guard
      let indices = autoreleasepool(invoking: { try? (packed as NSData).decompressed(using: .lzfse) as Data }),
      indices.count == count
    else { return nil }
    return indices.withUnsafeBytes { raw -> [UInt32]? in
      let places = raw.bindMemory(to: UInt8.self)
      var pixels = [UInt32](repeating: 0, count: count)
      for i in 0..<count {
        let place = Int(places[i])
        guard place < table.count else { return nil }
        pixels[i] = table[place]
      }
      return pixels
    }
  }

  private init(_ frame: RecordedFrame, storage: Storage) {
    time = frame.time
    width = frame.width
    height = frame.height
    levelsMayBeStale = frame.levelsMayBeStale
    traceIsOld = frame.traceIsOld
    floorMaySettle = frame.floorMaySettle
    self.storage = storage
  }

  public func snapshot() -> Snapshot? {
    let count = width * height
    var bytes: Data
    switch storage {
    case .memory(let packed): bytes = packed
    case .disk(let file, let offset, let size):
      guard let packed = file.read(at: offset, count: size) else { return nil }
      bytes = packed
    }
    if bytes.count != count * 4, let pixels = Self.unpackPalette(bytes, count: count) {
      var snapshot = Snapshot(width: width, height: height, pixels: pixels)
      snapshot.levelsMayBeStale = levelsMayBeStale
      snapshot.traceIsOld = traceIsOld
      snapshot.floorMaySettle = floorMaySettle
      return snapshot
    }
    if bytes.count != count * 4 {
      // In a pool of its own: Foundation's unpacked bytes are let go of here, not when the caller's pool drains. A
      // recording's end replays its peaks over every frame in one loop (`peaksReplayed`), and a 30-minute recording's
      // took the Mac 630 MB more as it ended, its frames' unpacked bytes all still held.
      guard
        let unpacked = autoreleasepool(invoking: { try? (bytes as NSData).decompressed(using: .lzfse) as Data })
      else { return nil }
      bytes = unpacked
    }
    guard bytes.count == count * 4 else { return nil }
    let pixels = bytes.withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)) }
    var snapshot = Snapshot(width: width, height: height, pixels: pixels)
    snapshot.levelsMayBeStale = levelsMayBeStale
    snapshot.traceIsOld = traceIsOld
    snapshot.floorMaySettle = floorMaySettle
    return snapshot
  }

  /// Bytes it takes in memory: none once it's in a file.
  public var size: Int {
    if case .memory(let packed) = storage { return packed.count }
    return 0
  }

  /// Its bytes are in a file (`spilled`).
  var onDisk: Bool {
    if case .disk = storage { return true }
    return false
  }

  /// The same frame, its bytes moved to `file`: itself if they can't be written there (or are there already).
  func spilled(to file: SpillFile) -> RecordedFrame {
    guard case .memory(let packed) = storage, let offset = file.append(packed) else { return self }
    return RecordedFrame(self, storage: .disk(file, offset: offset, count: packed.count))
  }
}

/// A file the frames of long recordings go to, so they don't fill the memory: in the temporary folder, deleted as soon
/// as it's opened (it's gone when the last frame in it is), written at its end and read anywhere. Safe from any thread.
final class SpillFile: @unchecked Sendable {
  private let fd: Int32
  private let lock = NSLock()
  private var end: UInt64 = 0

  init?(folder: URL = FileManager.default.temporaryDirectory) {
    let path = folder.appendingPathComponent("tinySA Screen frames \(UUID().uuidString)").path
    fd = open(path, O_RDWR | O_CREAT | O_EXCL, 0o600)
    guard fd >= 0 else { return nil }
    unlink(path)
  }

  deinit { close(fd) }

  /// Writes `data` at the end: where it starts, or nil (a full disk, say).
  func append(_ data: Data) -> UInt64? {
    lock.locked {
      let offset = end
      let written = data.withUnsafeBytes { pwrite(fd, $0.baseAddress, data.count, off_t(offset)) }
      guard written == data.count else { return nil }
      end += UInt64(data.count)
      return offset
    }
  }

  func read(at offset: UInt64, count: Int) -> Data? {
    var data = Data(count: count)
    let read = data.withUnsafeMutableBytes { pread(fd, $0.baseAddress, count, off_t(offset)) }
    return read == count ? data : nil
  }
}

/// The peak hold from a moment on, until the next: nil while it was off. Its state is in memory, or for a long
/// recording in a file (`SpillFile`, `MomentList`), read back when it's asked for; what a recording's end asks of every
/// moment (whether the hold was on, its period, what its labels said) stays beside it.
public struct PeakMoment: Sendable {
  public let time: Date
  /// The window held its peaks back then (a feeding program's markers still going off): the hold held on, but nothing
  /// was drawn, nor is in a GIF.
  public let hidden: Bool
  /// The hold was on then: `state` isn't nil.
  public let isOn: Bool
  /// Its state's period and labels (`state?.window`, `state?.scale`), without reading the state back.
  public let window: TimeInterval?
  public let scale: GraphScale?
  /// Its peaks labelled by hand (`PeakHold.Peak.byHand`), without reading the state back: a GIF's own hold labels them
  /// too.
  public let byHand: [PeakHold.Peak]
  /// The window's peaks paused then (`PeakHold.paused`): a GIF's own hold picks up no new peak there either.
  public let paused: Bool
  /// The tinySA's level unit then (`PeakHold.State.unit`): a GIF's own hold writes its levels in it too.
  public let unit: String?
  private let storage: Storage

  private enum Storage: Sendable {
    case off
    indirect case memory(PeakHold.State)
    case disk(SpillFile, offset: UInt64, count: Int)
  }

  public init(time: Date, state: PeakHold.State?, hidden: Bool = false) {
    self.time = time
    self.hidden = hidden
    isOn = state != nil
    window = state?.window
    scale = state?.scale
    byHand = state?.peaks.filter(\.byHand) ?? []
    paused = state?.paused ?? false
    unit = state?.unit
    storage = state.map { .memory($0) } ?? .off
  }

  private init(_ moment: PeakMoment, time: Date, storage: Storage) {
    self.time = time
    hidden = moment.hidden
    isOn = moment.isOn
    window = moment.window
    scale = moment.scale
    byHand = moment.byHand
    paused = moment.paused
    unit = moment.unit
    self.storage = storage
  }

  /// The hold then: nil while it was off.
  public var state: PeakHold.State? {
    switch storage {
    case .off: return nil
    case .memory(let state): return state
    case .disk(let file, let offset, let count):
      return file.read(at: offset, count: count).flatMap(PeakHold.State.init(packed:))
    }
  }

  /// The same moment at another time, its state where it is.
  func at(_ time: Date) -> PeakMoment { PeakMoment(self, time: time, storage: storage) }

  /// Bytes its state takes in memory: none once it's in a file, or while the hold was off.
  var size: Int {
    if case .memory(let state) = storage { return state.size }
    return 0
  }

  /// Its state is in a file (`spilled`).
  var onDisk: Bool {
    if case .disk = storage { return true }
    return false
  }

  /// The same moment, its state moved to `file`: itself if it can't be written there (or has none in memory).
  func spilled(to file: SpillFile) -> PeakMoment {
    guard case .memory(let state) = storage else { return self }
    let packed = state.packed
    guard let offset = file.append(packed) else { return self }
    return PeakMoment(self, time: time, storage: .disk(file, offset: offset, count: packed.count))
  }
}

/// Words a GIF's strip shows from a moment on, until the next: what a program said it was doing (its purpose).
public struct ClipNote: Hashable, Sendable {
  public let time: Date
  public let text: String?

  public init(time: Date, text: String?) {
    self.time = time
    self.text = text
  }
}

/// A label added by hand that a ⌘-click took away in the window, and when: a GIF's own hold, which keeps the window's
/// labels by hand (`PeakHold.keepByHand`), takes it away then too.
public struct HandDismissal: Hashable, Sendable {
  public let time: Date
  /// Its top's column on the screen.
  public let column: Int

  public init(time: Date, column: Int) {
    self.time = time
    self.column = column
  }
}

/// A stretch of the screen, recorded: its frames in order, the first being the screen as it was at `start`.
public struct Clip: Sendable {
  public let frames: [RecordedFrame]
  public let start: Date
  public let end: Date
  /// When pictures came, in order, a frame's or one the same as the frame before (which isn't kept twice): the
  /// seconds none came show in a GIF. From a little before the start, so its first second has the picture before.
  public let arrivals: [Date]
  /// The usual time from one picture to the next, the longer ones among them (three of four come within it); nil with too
  /// few to say.
  public let pace: TimeInterval?
  /// The peak hold over it: as it was at the start, then each change.
  public let peaks: [PeakMoment]
  /// Labels added by hand taken away while it recorded (and in the seconds before its start, as the window's hold
  /// it starts from may not have been noted without them yet).
  public let dismissals: [HandDismissal]
  /// Words for its strip, from moments on (a program's purpose as it changed): none unless given.
  public var notes: [ClipNote] = []
  /// The window's labels, as they were at its start and each time they changed: a GIF and the editor's preview start
  /// from them where their hold goes on from the window's (`labels(at:)`).
  public var labelPlaces: [LabelPlaces] = []

  /// The window's labels at a moment of it: the latest noted then.
  public func labels(at moment: Date) -> LabelPlaces? { labelPlaces.last { $0.time <= moment } }
  /// The latest noted before a moment of it.
  public func labels(before moment: Date) -> LabelPlaces? { labelPlaces.last { $0.time < moment } }

  /// The most room above the analyzer's picture the window's labels took between `from` and `to` (the clip's whole
  /// length unless given), in the screen's pixels: a GIF of it is that much taller, its labels with room above as the
  /// window's had (`LabelRoom`). None where they took none.
  public func labelRoom(from: Date? = nil, to: Date? = nil) -> Int {
    let (from, to) = (from ?? start, to ?? end)
    let first = labelPlaces.lastIndex { $0.time <= from } ?? labelPlaces.startIndex
    let highest = labelPlaces[first...].prefix { $0.time <= to }.flatMap(\.boxes.values).map(\.minY).min() ?? 0
    return highest < 0 ? Int((-highest).rounded(.up)) : 0
  }
  /// Why it ended before it was stopped (the screen's size changed: frames of two sizes don't make one GIF), or nil.
  public var ending: String?

  /// How long before the start the arrivals go back: further than a GIF's moments look back.
  static let arrivalsBefore: TimeInterval = 30

  /// The frames from the screen as it was at `start` to `end`; `start` moves up to the first frame when there is none
  /// before it. Nil without a frame. Without `arrivals`, pictures came with the frames only.
  public init?(
    frames all: [RecordedFrame], from start: Date, to end: Date, arrivals: [Date]? = nil, peaks: [PeakMoment] = [],
    dismissals: [HandDismissal] = []
  ) {
    let from = all.lastIndex { $0.time <= start } ?? all.firstIndex { $0.time > start } ?? all.endIndex
    let frames = all[from...].prefix { $0.time <= end }
    guard let first = frames.first else { return nil }
    self.frames = Array(frames)
    self.start = max(start, first.time)
    self.end = max(end, self.start)
    let earliest = self.start.addingTimeInterval(-Self.arrivalsBefore)
    let latest = self.end
    let arrivals = (arrivals ?? all.map(\.time)).filter { $0 >= earliest && $0 <= latest }
    self.arrivals = arrivals
    let gaps = zip(arrivals, arrivals.dropFirst()).map { $1.timeIntervalSince($0) }.sorted()
    pace = gaps.count >= 4 ? gaps[(gaps.count - 1) * 3 / 4] : nil
    let clipStart = self.start
    let held = peaks.lastIndex { $0.time <= clipStart } ?? peaks.startIndex
    self.peaks = Array(peaks[held...].prefix { $0.time <= latest })
    self.dismissals = dismissals.filter { $0.time >= clipStart.addingTimeInterval(-5) && $0.time <= latest }
  }

  public var duration: TimeInterval { end.timeIntervalSince(start) }

  /// Its last `seconds`.
  public func last(_ seconds: TimeInterval) -> Clip {
    var clip =
      Clip(
        frames: frames, from: max(start, end.addingTimeInterval(-seconds)), to: end, arrivals: arrivals, peaks: peaks,
        dismissals: dismissals)
      ?? self
    clip.notes = notes
    clip.labelPlaces = labelPlaces
    return clip
  }

  /// The clip with another peak hold over it (a program's own), its notes kept.
  public func with(peaks moments: [PeakMoment]) -> Clip {
    var clip =
      Clip(frames: frames, from: start, to: end, arrivals: arrivals, peaks: moments, dismissals: dismissals) ?? self
    clip.notes = notes
    clip.labelPlaces = labelPlaces
    return clip
  }

  /// The words for its strip at a moment: nil before the first, or where none were given.
  public func note(at moment: Date) -> String? {
    notes.last { $0.time <= moment }?.text
  }

  /// The peak hold as drawn at a moment of it: nil while it was off, or held back from the window then.
  public func peaks(at moment: Date) -> PeakHold.State? {
    guard let held = held(at: moment), !held.hidden else { return nil }
    return held.state
  }

  /// What the recording's hold had at a moment, drawn or held back.
  func held(at moment: Date) -> PeakMoment? {
    var low = 0
    var high = peaks.count
    while low < high {
      let middle = (low + high) / 2
      if peaks[middle].time <= moment { low = middle + 1 } else { high = middle }
    }
    return low == 0 ? nil : peaks[low - 1]
  }

  /// The peak hold was on at some time of it, for a GIF to draw.
  public var hasPeaks: Bool { peaks.contains(where: \.isOn) }

  /// How long the recording's peak hold held each level when it ended, the last period it had: seconds, 0 for until
  /// cleared; nil when the hold was never on.
  public var lastHoldSeconds: Int? {
    guard let last = peaks.last(where: \.isOn) else { return nil }
    return last.window.map { Int($0.rounded()) } ?? 0
  }

  /// The clip with its peak hold made again from its frames, each level held `window` seconds (nil: until cleared)
  /// all through, its `count` highest peaks by `rule`: a GIF holds for one period however the window's changed while it
  /// recorded. With `fresh`, nothing is held before `start` (its own start unless given), as if Clear Peaks had been
  /// pressed there; else it starts from what the recording's hold held at the clip's start, which lasts as the period
  /// lets it. Clear Peaks pressed while it recorded starts it over there too, and while the hold was off there's none.
  /// Each frame's frequencies and levels are its labels as the recording's hold had read them then (not read again); a
  /// span it read only after a moment is known from its first frame. With `inMemory`, only that many seconds of its
  /// states stay in memory behind the one being made, the older ones in a file (`MomentList`): a recording of hours.
  public func peaksReplayed(
    window: TimeInterval?, from start: Date? = nil, fresh: Bool, count: Int, rule: PeakRule = .standard,
    passingOverMarkers: Bool = false, inMemory: TimeInterval? = nil
  ) -> Clip {
    guard hasPeaks else { return self }
    let from = fresh ? max(start ?? self.start, self.start) : self.start
    // Where the recording's hold started over and stayed empty until its next state: Clear Peaks, or turned off. A
    // start over for another period (the next state at once, with another period) is no stop: the GIF holds for one.
    var stops: [(at: Date, until: Date)] = []
    var period: TimeInterval??
    for (k, moment) in peaks.enumerated() {
      if moment.isOn {
        period = .some(moment.window)
        continue
      }
      let next = peaks[(k + 1)...].first(where: \.isOn)
      if case .some(let before) = period, let after = next, after.window != before,
        after.time.timeIntervalSince(moment.time) < 3
      {
        continue
      }
      stops.append((moment.time, next?.time ?? .distantFuture))
    }
    let hold = PeakHold(readsLabels: false)
    hold.window = window
    hold.peakCount = count
    hold.rule = rule
    hold.passesOverMarkers = passingOverMarkers  // a window recording's, as the window's hold does
    // Each span as the recording's hold first had it read, with the labels on the screen then: known from the start.
    var before: GraphScale?
    for moment in peaks {
      let scale = moment.scale
      defer { before = scale }
      guard let scale, scale != before, let screen = frame(at: moment.time)?.snapshot() else { continue }
      hold.know(scale, for: screen)
    }
    if !fresh, let then = held(at: from)?.state { hold.seed(then, at: from) }  // held back from the window or not
    // Labels added by hand taken away in the window: here too from then on, and not kept from a note before it.
    var dismissal = dismissals.startIndex
    func dismiss(until time: Date) {
      while dismissal < dismissals.endIndex, dismissals[dismissal].time <= time {
        hold.dismissByHand(near: dismissals[dismissal].column)
        dismissal += 1
      }
    }
    dismiss(until: from)
    var moments = MomentList(seconds: inMemory)
    moments.append(PeakMoment(time: self.start, state: nil))
    var stop = stops.startIndex
    var off: Date?  // the hold off, or just cleared, until then
    while stop < stops.endIndex, stops[stop].at <= from {
      off = stops[stop].until > from ? stops[stop].until : nil
      stop += 1
    }
    // The next stop: started over then, nothing held until the recording's hold had its next state, and from then the
    // screen as it was then, when that came before `limit` (the next frame, or the end). A screen that didn't change
    // brings no frame of its own, so the frame before is the one held again.
    func clear(before limit: Date) {
      hold.reset()
      moments.append(PeakMoment(time: stops[stop].at, state: nil))
      let until = stops[stop].until
      stop += 1
      off = until
      guard until < limit, stop == stops.endIndex || stops[stop].at > until, let screen = frame(at: until)?.snapshot()
      else { return }
      off = nil
      let noted = held(at: until)
      hold.pause(noted?.paused ?? false, at: until)  // paused where the window's peaks were
      hold.unit = noted?.unit.map(LevelUnit.init)  // its levels in the unit the window's were
      hold.add(screen, at: until, labels: noted?.scale)
      let state = hold.state
      let hidden = noted?.hidden ?? false
      if moments.last?.state != state || moments.last?.hidden != hidden {
        moments.append(PeakMoment(time: until, state: state, hidden: hidden))
      } else if let state {
        moments.refreshLast(state)
      }
    }
    let first = frames.lastIndex { $0.time <= from } ?? frames.startIndex
    var after = peaks.startIndex  // past the recording's hold as it was just after the frame
    for i in first..<frames.endIndex {
      var time = max(frames[i].time, from)
      while stop < stops.endIndex, stops[stop].at <= time { clear(before: time) }
      let next = i + 1 < frames.endIndex ? frames[i + 1].time : .distantFuture
      // Held again from the frame on the screen when the recording's hold had its next state, from then.
      if let until = off {
        guard min(next, end) > until else { continue }
        off = nil
        time = max(time, until)
      }
      guard let screen = frames[i].snapshot() else { continue }
      while after < peaks.endIndex, peaks[after].time < next { after += 1 }
      dismiss(until: time)
      // Labelled by hand in the window by then: labelled in the GIF's hold too, held as long as it holds them, unless
      // taken away since the window's note.
      if after > peaks.startIndex {
        let note = peaks[after - 1]
        let since = dismissals.filter { $0.time > note.time && $0.time <= time }
        hold.keepByHand(note.byHand.filter { peak in !since.contains { abs($0.column - peak.column) <= 2 } })
      }
      // Paused where the window's peaks were when this frame came (a pause pressed after it counts from the next):
      // no new peak picked up there, as the window showed.
      hold.pause(held(at: time)?.paused ?? false, at: time)
      // Its levels in the unit the window's were in then ("−58 dBµV"), not dBm.
      hold.unit = (after > peaks.startIndex ? peaks[after - 1].unit : held(at: time)?.unit).map(LevelUnit.init)
      hold.add(screen, at: time, labels: after > peaks.startIndex ? peaks[after - 1].scale : nil)
      let state = hold.state
      // Held back from the window then (as noted just after this frame, as its labels are): the GIF's hold holds on
      // all the same, its peaks not drawn.
      let hidden = after > peaks.startIndex && peaks[after - 1].hidden
      if moments.last?.state != state || moments.last?.hidden != hidden {
        moments.append(PeakMoment(time: time, state: state, hidden: hidden))
      } else if let state {
        moments.refreshLast(state)
      }
    }
    while stop < stops.endIndex, stops[stop].at <= end { clear(before: end) }
    var clip =
      Clip(frames: frames, from: self.start, to: end, arrivals: arrivals, peaks: moments.all, dismissals: dismissals)
      ?? self
    clip.notes = notes
    clip.labelPlaces = labelPlaces
    return clip
  }

  /// The frame on the screen at a moment of it.
  public func frame(at moment: Date) -> RecordedFrame? {
    frames.last { $0.time <= moment } ?? frames.first
  }
}

/// Keeps frames of the screen for GIFs: those of a recording from when it begins until it ends (at most `longest`
/// seconds, or as long as it asks, up to `longestAllowed`), and with `keepRecent` on, the latest seconds all the time,
/// so a moment just seen can still be saved, and a recording can start before it began. Frames come from the
/// session's thread, after each sweep is drawn or each picture fed; a frame like the one before isn't kept twice. Safe
/// to use from any thread.
public final class FrameRecorder: @unchecked Sendable {
  /// The longest a recording runs unless it asks for longer: what the command line's recordings are held to.
  public static let longest: TimeInterval = 120
  /// The longest a recording may ask to run, and the most seconds kept: ten minutes. Other programs' recordings
  /// (`uncapped`) run as long as they're asked to.
  public static let longestAllowed: TimeInterval = 600
  /// Bytes of frames kept in memory at most: past this, new frames go to a file (`SpillFile`) until frames are let go.
  public var memoryLimit = 256 << 20
  /// How long a frame, and a state of the peak hold, stays in memory whoever keeps it: as long as the window may keep
  /// or record (`longestAllowed`). Older than that, and before the window's own recordings running, only another
  /// program's recording still wants it, which reads it once, as it ends: it goes to the file (`SpillFile`).
  public var secondsInMemory = FrameRecorder.longestAllowed
  /// A frame within this of the one before replaces it: a new frame every 50 ms is more than a GIF can show.
  static let closest: TimeInterval = 0.05

  private let lock = NSLock()
  private var frames: [RecordedFrame] = []
  /// The screen as it is now, kept as it is even when nothing records: a recording begins with it.
  private var latest: (snapshot: Snapshot, time: Date, stored: Bool)?
  /// When pictures came, the same as the one before or not, while frames are kept: for a GIF to show the seconds
  /// none came in.
  private var arrivals: [Date] = []
  /// The peak hold's changes while frames are kept, and always the latest, so a recording knows it from its start.
  private var peakMoments = MomentList()
  /// Labels added by hand taken away in the window (`noteDismissed`), for clips.
  private var dismissals: [HandDismissal] = []
  private var labelPlaces: [LabelPlaces] = []

  /// The window's labels as drawn from `labels.time` on (`LabelPlaces`), for GIFs and the editor's preview to start
  /// from: kept as long as the frames they're over.
  public func noteLabels(_ labels: LabelPlaces) {
    lock.locked {
      if let last = labelPlaces.last, last == labels { return }
      labelPlaces.append(labels.at(max(labels.time, labelPlaces.last?.time ?? labels.time)))
    }
  }

  /// The labels noted from `start` to `end`: the latest before it, then each.
  private func labels(from start: Date, to end: Date) -> [LabelPlaces] {
    let first = labelPlaces.lastIndex { $0.time <= start } ?? labelPlaces.startIndex
    return Array(labelPlaces[first...].prefix { $0.time <= end })
  }
  private var keepSeconds: TimeInterval = 0
  private struct Recording {
    /// Where its clip starts: when it began, or before, as far back as the seconds kept then went.
    var from: Date
    var began: Date
    var longest: TimeInterval
    /// Another program's, as long as it asks: its frames are read once, as it ends (the window's are trimmed and
    /// played in the editor).
    var uncapped: Bool
  }
  private var recordings: [UUID: Recording] = [:]
  /// Recordings ended by another screen's size, their clips kept for whoever ends them.
  private var cut: [UUID: (clip: Clip?, began: Date)] = [:]
  /// Where frames go past the memory limit, or once only a program's recording wants them: made when first needed,
  /// let go with the frames in it.
  private var spill: SpillFile?
  private var inMemory = 0
  /// The frames before this one are in the file (`fileOld`).
  private var filed = 0

  public init() {}

  /// How many of the latest seconds are kept, for capturing later and for a recording to start before it began: 0 for
  /// none, at most `longestAllowed`.
  public var keepRecent: TimeInterval {
    get { lock.locked { keepSeconds } }
    set {
      lock.locked {
        keepSeconds = min(max(newValue, 0), Self.longestAllowed)
        if keepSeconds > 0 { storeLatest() }
        prune(now: Date())
      }
    }
  }

  /// The screen at a moment. Moments only go forward: a frame older than the latest (an old picture a feeding program
  /// left on the disk, say) is left out, so it can't take the place of newer ones.
  public func add(_ snapshot: Snapshot, at time: Date) {
    lock.locked {
      if let latest, time < latest.time { return }
      if keepSeconds > 0 || !recordings.isEmpty { arrivals.append(time) }
      if let latest, latest.snapshot == snapshot { return }
      if let size = frames.last.map({ ($0.width, $0.height) }), size != (snapshot.width, snapshot.height) {
        // Another screen: frames of two sizes don't make one GIF. Each recording running ends where it changed, its
        // clip kept, with why, for whoever ends it (its frames keep what they're in).
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm:ss"
        for (id, recording) in recordings {
          var clip = Clip(
            frames: frames, from: recording.from, to: min(time, recording.began.addingTimeInterval(recording.longest)),
            arrivals: arrivals, peaks: peakMoments.all, dismissals: dismissals)
          clip?.labelPlaces = labels(from: recording.from, to: time)
          clip?.ending =
            "Recording stopped at \(clock.string(from: time)) because the screen size changed"
          cut[id] = (clip, recording.began)
        }
        recordings.removeAll()
        frames.removeAll()
        inMemory = 0
        filed = 0
        spill = nil
      }
      latest = (snapshot, time, false)
      if keepSeconds > 0 || !recordings.isEmpty { storeLatest() }
      prune(now: time)
    }
  }

  /// The peak hold as it is from `time` on (nil: off), for GIFs to draw it as the window does.
  /// `hidden`: the window held them back (a feeding program's markers still going off), the hold holding on.
  public func notePeaks(_ state: PeakHold.State?, at time: Date, hidden: Bool = false) {
    lock.locked {
      if let last = peakMoments.last, last.state == state, last.hidden == hidden {
        if let state { peakMoments.refreshLast(state) }  // the same hold, its levels reached again
        return
      }
      peakMoments.append(PeakMoment(time: max(time, peakMoments.last?.time ?? time), state: state, hidden: hidden))
      prune(now: time)
    }
  }

  /// A label added by hand at the screen's column `column` taken away in the window at `time` (a ⌘-click on it): GIFs
  /// take it away then too.
  public func noteDismissed(column: Int, at time: Date) {
    lock.locked {
      dismissals.append(HandDismissal(time: time, column: column))
      prune(now: time)
    }
  }

  /// Whether there is a picture to record.
  public var hasSnapshot: Bool { lock.locked { latest != nil } }

  /// The screen as it is now, and since when.
  public func latestSnapshot() -> (snapshot: Snapshot, time: Date)? {
    lock.locked { latest.map { ($0.snapshot, $0.time) } }
  }

  /// Recordings running now.
  public var recordingCount: Int { lock.locked { recordings.count } }

  /// Begins a recording: its frames are kept, from the screen as it is now, until it ends, `longest` seconds on at
  /// most (up to `longestAllowed`). Its clip starts `before` seconds earlier, as far back as the latest seconds kept
  /// go: the window's Record takes them all, to trim later.
  public func begin(
    at time: Date = Date(), before: TimeInterval = 0, longest: TimeInterval = FrameRecorder.longest,
    uncapped: Bool = false
  ) -> UUID {
    lock.locked {
      let id = UUID()
      let back = min(max(before, 0), keepSeconds)
      recordings[id] = Recording(
        from: time.addingTimeInterval(-back), began: time,
        longest: uncapped ? max(longest, 1) : min(max(longest, 1), Self.longestAllowed), uncapped: uncapped)
      storeLatest()
      return id
    }
  }

  /// When a recording began.
  public func started(_ id: UUID) -> Date? { lock.locked { recordings[id]?.began ?? cut[id]?.began } }

  /// Where a recording's clip starts so far: as far before it began as it asked, or at the first frame kept, if that
  /// came later (the seconds kept hadn't been coming that long).
  public func clipStart(_ id: UUID) -> Date? {
    lock.locked {
      if let ended = cut[id] { return ended.clip?.start }
      guard let recording = recordings[id] else { return nil }
      return max(recording.from, min(frames.first?.time ?? recording.began, recording.began))
    }
  }

  /// Ends a recording: its clip, from as far before it began as it asked (and the frames went) to now, at most its
  /// `longest` seconds after it began; nil if no frame came.
  public func end(_ id: UUID, at time: Date = Date()) -> Clip? {
    lock.locked {
      if let ended = cut.removeValue(forKey: id) { return ended.clip }  // ended by another screen's size
      guard let recording = recordings.removeValue(forKey: id) else { return nil }
      let end = min(time, recording.began.addingTimeInterval(recording.longest))
      var clip = Clip(
        frames: frames, from: recording.from, to: end, arrivals: arrivals, peaks: peakMoments.all,
        dismissals: dismissals)
      clip?.labelPlaces = labels(from: recording.from, to: end)
      prune(now: time)
      return clip
    }
  }

  /// The latest seconds kept (`keepRecent`), or the last `seconds` of them; nil when none are kept.
  public func recent(_ seconds: TimeInterval? = nil, at time: Date = Date()) -> Clip? {
    lock.locked {
      guard keepSeconds > 0 else { return nil }
      let span = min(seconds ?? keepSeconds, keepSeconds)
      var clip = Clip(
        frames: frames, from: time.addingTimeInterval(-span), to: time, arrivals: arrivals, peaks: peakMoments.all,
        dismissals: dismissals)
      clip?.labelPlaces = labels(from: time.addingTimeInterval(-span), to: time)
      return clip
    }
  }

  /// How many seconds `recent` gives now: `keepRecent`, or less while the frames haven't been coming that long.
  public func recentSeconds(at time: Date = Date()) -> TimeInterval {
    lock.locked {
      guard keepSeconds > 0, let first = frames.first else { return 0 }
      return max(0, min(keepSeconds, time.timeIntervalSince(first.time)))
    }
  }

  /// Bytes the kept frames take in memory (not those in a file).
  public var memory: Int { lock.locked { inMemory } }

  /// Bytes the peak hold's states kept take in memory (not those in a file), about.
  public var peaksMemory: Int { lock.locked { peakMoments.memory } }

  /// What only a program's recording still wants goes to the file: the frames and the hold's states no longer on the
  /// screen `secondsInMemory` ago, nor at the start of a recording of the window's own. Under the lock.
  private func fileOld(now: Date) {
    guard recordings.values.contains(where: \.uncapped) else { return }
    var horizon = now.addingTimeInterval(-secondsInMemory)
    for recording in recordings.values where !recording.uncapped { horizon = min(horizon, recording.from) }
    while filed + 1 < frames.count, frames[filed + 1].time <= horizon {
      if frames[filed].size > 0 {
        if spill == nil { spill = SpillFile() }
        guard let spill else { break }
        inMemory -= frames[filed].size
        frames[filed] = frames[filed].spilled(to: spill)
        inMemory += frames[filed].size  // still there if it couldn't be written
      }
      filed += 1
    }
    peakMoments.file(before: horizon)
  }

  private func storeLatest() {
    guard let current = latest, !current.stored else { return }
    var frame = RecordedFrame(current.snapshot, at: current.time)
    // Past the memory limit (a long recording), into the file.
    if inMemory + frame.size > memoryLimit {
      if spill == nil { spill = SpillFile() }
      if let spill { frame = frame.spilled(to: spill) }
    }
    if let previous = frames.last, frames.count > 1,
      (0..<Self.closest).contains(current.time.timeIntervalSince(previous.time))
    {
      inMemory -= previous.size
      frames[frames.count - 1] = frame
    } else {
      frames.append(frame)
    }
    inMemory += frame.size
    latest?.stored = true
  }

  /// Drops frames no longer needed: those before the oldest recording's start and the seconds kept, except the one
  /// on the screen at that moment.
  private func prune(now: Date) {
    var from = recordings.values.map(\.from).min()
    if keepSeconds > 0 {
      let cut = now.addingTimeInterval(-keepSeconds)
      from = from.map { min($0, cut) } ?? cut
    }
    guard let from else {
      frames.removeAll()
      inMemory = 0
      filed = 0
      spill = nil  // gone with the last frame in it (a clip still made from it keeps it)
      arrivals.removeAll()
      dismissals.removeAll()
      if labelPlaces.count > 1 { labelPlaces.removeFirst(labelPlaces.count - 1) }
      if peakMoments.count > 1 { peakMoments.removeFirst(peakMoments.count - 1) }
      latest?.stored = false
      return
    }
    if let i = frames.lastIndex(where: { $0.time <= from }), i > 0 {
      inMemory -= frames[..<i].reduce(0) { $0 + $1.size }
      frames.removeFirst(i)
      filed = max(0, filed - i)
      if !frames.contains(where: \.onDisk) { spill = nil }  // none in the file now: a new one when needed
    }
    let earliest = from.addingTimeInterval(-Clip.arrivalsBefore)
    if let i = arrivals.firstIndex(where: { $0 >= earliest }), i > 0 { arrivals.removeFirst(i) }
    if let i = peakMoments.all.lastIndex(where: { $0.time <= from }), i > 0 { peakMoments.removeFirst(i) }
    dismissals.removeAll { $0.time < from.addingTimeInterval(-5) }
    if let i = labelPlaces.lastIndex(where: { $0.time <= from }), i > 0 { labelPlaces.removeFirst(i) }
    // How each was drawn is for the replay of the seconds kept: a long recording goes on without it.
    let replayed = now.addingTimeInterval(-keepSeconds)
    var k = (labelPlaces.lastIndex { $0.time <= replayed } ?? 0) - 1
    while k >= 0, !labelPlaces[k].drawn.isEmpty {
      labelPlaces[k] = labelPlaces[k].withoutDrawn
      k -= 1
    }
    fileOld(now: now)
  }
}
