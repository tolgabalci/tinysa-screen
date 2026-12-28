import Foundation
import os

/// The highest level the analyzer's live trace has reached at each point of the graph, held on the Mac: from the
/// screen's pixels after each sweep, so the analyzer's own traces, markers and settings are left as they are, and fed
/// pictures work as well as the analyzer on USB. Its highest peaks are found and, once the screen's labels are read,
/// given their frequency and level. The hold starts over when the span changes; when the levels change (the reference
/// level, by hand or by the analyzer's automatic reference level, the decibels a division, the waterfall's size), what
/// it holds moves to where those levels are now. It can keep only the latest seconds. Frames come from the session's
/// thread; `onChange` is called there. What changes the hold wholesale is logged (subsystem
/// io.github.tolgabalci.tinysa-screen, category "peak hold").
public final class PeakHold: @unchecked Sendable {
  public struct Peak: Equatable, Sendable {
    /// Its number on the screen, as an analyzer's marker stays on its peak: kept while the hold holds the peak (moved
    /// a few columns at most), the lowest free one for a new peak.
    public var number = 0
    /// Where on the screen (its own pixels).
    public var column: Int
    public var row: Int
    /// Read from the screen's labels; nil until they are.
    public var frequency: Int64?
    public var level: Double?
    /// When its level came in: the sweep that first reached it, held since.
    public var time: Date?
    /// Labelled by hand (a ⌘-click on its peak), not picked by the rule: drawn filled in the labels' colour, and
    /// counted on top of the peak count. It stays while its peak is held.
    public var byHand = false
    /// A signal's tips joined as one (`together`): its column is between them, where a label right above goes, and
    /// this is a real tip's, the highest nearest that middle, where an arrow to it points. Nil for a single top.
    public var tip: Int?
  }

  public struct State: Equatable, Sendable {
    public var graph: Graph
    /// The highest row reached in each column (the top is row 0), nil where nothing has been seen.
    public var rows: [Int?]
    /// When each column's highest row came in: the sweep that first reached it.
    public var times: [Date?]
    public var scale: GraphScale?
    /// The highest peaks, highest first, each with its number.
    public var peaks: [Peak]
    /// When the hold started (over).
    public var since: Date
    /// How long it keeps a level: nil for until it starts over.
    public var window: TimeInterval?
    /// The emptiest place in the graph for a box of readouts (the analyzer writes its own markers' readouts at the
    /// top): its top left corner, in the screen's pixels.
    public var quietSpot = (x: 0, y: 0)
    /// Where a box `width` wide starts, across, for that place: one at the graph's right side ends clear of the level
    /// labels, however wide it's drawn.
    public func readoutsLeft(width: Double) -> Double {
      let furthest = Double(graph.right - 36) - width
      return max(0, quietSpot.x > graph.left + 4 ? furthest : min(Double(quietSpot.x), furthest))
    }
    /// The tinySA's level unit when known (`PeakHold.unit`): the levels' text says it ("−58 dBµV"); dBm when not known.
    public var unit: String?
    /// The tinySA's own words on the graph, in the screen's pixels (`PeakHold.words`): a measurement's readouts at its
    /// top, the levels down its right edge. Labels keep off them.
    public var words: [Words] = []

    public init(
      graph: Graph, rows: [Int?], times: [Date?]? = nil, scale: GraphScale?, peaks: [Peak], since: Date,
      window: TimeInterval?, quietSpot: (x: Int, y: Int) = (0, 0), unit: String? = nil
    ) {
      self.graph = graph
      self.rows = rows
      self.times = times ?? Array(repeating: nil, count: rows.count)
      self.scale = scale
      self.peaks = peaks
      self.since = since
      self.window = window
      self.quietSpot = quietSpot
      self.unit = unit
    }

    /// The hold paused (`PeakHold.paused`): no new peak is picked up.
    public var paused = false

    /// The second each column's held level was last reached in (since the reference date, as the hold files its
    /// levels; `never` where nothing is held or it isn't known). A level is let go that long after it was last
    /// reached, not after it first came in (`times`), so a hold begun from this state (`PeakHold.seed`, a GIF's) lets
    /// go of each level when this one does, and held until cleared, a GIF with a time of its own lets go of it that
    /// long after it was last reached. Four bytes a column, a tenth more for a state. Left out of `==`: a level
    /// reached again is the same hold. What notes states keeps the latest (`FrameRecorder`).
    public var lastReached: [Int32] = []
    public static let never = Int32.min

    /// The latest sweep the hold took in: when the tinySA drew it (the frame's time given to `add`), and the columns of
    /// its live tops, each standing the rule's Minimum height over its valleys and the floor, as the side list's
    /// Duration tells a signal there from none (`PeakLog`). Left out of `==`: a state that changed only by a sweep is
    /// the same hold, for GIFs as for the window.
    public var sweep: Date?
    public var liveTops: [Int] = []
    /// That sweep's floor: the middle of its own rows (most of a sweep is the floor, however many peaks the hold
    /// holds), for a plain click's Minimum height (`plainPick`). Left out of `==` too.
    public var liveFloor: Int?
    /// That sweep's own rows, from the graph's left, and the rows the rule's Minimum height spans: where the side list
    /// tells whether a row's signal was there in the sweep (`PeakLog.see`). Left out of `==` too.
    public var liveRows: [Int?] = []
    public var minimumRows = 0
    /// The peaks that left the peaks with this sweep, by number, and why, in words: the flight recorder's reason for a
    /// label gone (`whyLeft`). Left out of `==` too.
    public var left: [Int: String] = [:]
    /// How many columns either side of a row's own its signal is looked for in that sweep: two, or the RBW's width in
    /// columns where it's known and wider (`PeakHold.rbw`). Left out of `==` too.
    public var reach = 2
    /// The hertz between the sweep's points where that's coarser than a column (a sweep of 25 points), for the
    /// frequencies' decimals: a column's resolution claims more than the sweep has (`PeakHold.points`).
    public var resolution: Double?

    /// The row of the level a top must reach to be a peak: the rule's Minimum height over the held line's floor
    /// (`PeakHold.thresholdRow`). The held line is drawn no lower than 1 dB under it (`lineRows`), so every peak
    /// rises out of it, and a custom label goes only on a top at or above it. Nil before a rule has judged the
    /// state: the line as it's held.
    public var threshold: Int?

    /// The held line as it's drawn: each column's held level, or 1 dB under the threshold where that's higher, so
    /// where nothing reaches a peak's height the line is flat, and what does stands out of it. Around a labelled peak
    /// that's under the threshold (one labelled by hand whose floor has risen since), or barely over it, the line
    /// is the held one from valley to valley, so the label never points at something the line covers. Only how the line looks: the
    /// peaks, the list and what programs read go by `rows`.
    public var lineRows: [Int?] { PeakHold.lineRows(of: self) }

    public static func == (a: State, b: State) -> Bool {
      a.graph == b.graph && a.rows == b.rows && a.times == b.times && a.scale == b.scale && a.peaks == b.peaks
        && a.since == b.since && a.window == b.window && a.quietSpot == b.quietSpot && a.unit == b.unit
        && a.paused == b.paused && a.threshold == b.threshold && a.words == b.words
    }
  }

  /// The tinySA's words on the graph lately, by when each was last seen, and how long one counts after it was.
  private var wordsSeen: [Words: Date] = [:]
  static let wordsHeld: TimeInterval = 5

  /// A box of the tinySA's own words on its screen, in its pixels.
  public struct Words: Hashable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
      (self.x, self.y, self.width, self.height) = (x, y, width, height)
    }
  }

  /// The tinySA's own words on the graph: its white and light grey text (a measurement's readouts, the levels at its
  /// right edge), found as the boxes its bright pixels make, letters a few pixels apart joined into words. The grid's
  /// dots are a darker grey, and the traces have a colour. Two traces drawn on one another can make white (green and
  /// magenta), but as a thin line, not a box of letters, so only boxes of letters' size and density count.
  public static func words(on screen: Snapshot, graph: Graph) -> [Words] {
    let (left, right) = (max(graph.left, 0), min(graph.right, screen.width))
    let (top, bottom) = (max(graph.top, 0), min(graph.bottom, screen.height))
    guard right > left, bottom > top else { return [] }
    let width = right - left
    var bright = [Bool](repeating: false, count: width * (bottom - top))
    for y in top..<bottom {
      for x in left..<right {
        let (r, g, b) = Snapshot.rgb(screen.pixels[y * screen.width + x])
        if r > 190, g > 190, b > 190 { bright[(y - top) * width + x - left] = true }
      }
    }
    // Boxes of bright pixels, those within 3 columns and 2 rows of one another joined.
    var boxes: [(minX: Int, minY: Int, maxX: Int, maxY: Int, count: Int)] = []
    var seen = [Bool](repeating: false, count: bright.count)
    for start in bright.indices where bright[start] && !seen[start] {
      var box = (minX: Int.max, minY: Int.max, maxX: Int.min, maxY: Int.min, count: 0)
      var stack = [start]
      seen[start] = true
      while let i = stack.popLast() {
        let (x, y) = (i % width, i / width)
        box = (min(box.minX, x), min(box.minY, y), max(box.maxX, x), max(box.maxY, y), box.count + 1)
        for dy in -2...2 {
          for dx in -3...3 {
            let (nx, ny) = (x + dx, y + dy)
            guard nx >= 0, nx < width, ny >= 0, ny < bottom - top else { continue }
            let j = ny * width + nx
            if bright[j], !seen[j] {
              seen[j] = true
              stack.append(j)
            }
          }
        }
      }
      boxes.append(box)
    }
    return boxes.compactMap { box in
      let height = box.maxY - box.minY + 1
      let wide = box.maxX - box.minX + 1
      // Letters: a dozen bright pixels or more, a line's height, no wider than the tinySA's longest readout, and dense
      // as letters are (a thin line of two traces drawn on one another isn't).
      guard box.count >= 12, (4...24).contains(height), (4...200).contains(wide), box.count * 12 >= wide * height else {
        return nil
      }
      return Words(x: box.minX + left, y: box.minY + top, width: wide, height: height)
    }
  }

  /// A second's highest rows (or the whole hold's), and when each came in.
  private struct Bucket {
    var second: Int
    var rows: [Int?]
    var times: [Date?]
  }

  /// The most peaks a hold finds and labels.
  public static let mostPeaks = 20

  /// The most the readouts' box takes, in the screen's pixels, for `peaks` peaks: past ten, two columns of them. As a
  /// GIF of the screen's own size has it, with AM and PM. A larger picture's is two thirds of it.
  public static func readoutSize(peaks: Int) -> (width: Int, height: Int) {
    peaks > 10 ? (340, 6 + 10 * ((peaks + 1) / 2 + 1)) : (170, 6 + 10 * (peaks + 1))
  }

  /// Called with each new state (or nil when reset), on the thread that added the frame or read the labels: with the
  /// frame's own time when a frame changed it (for GIFs, which go by their frames' times, to have it from that frame
  /// on), nil when labels read later or a start over did.
  public var onChange: ((State?, Date?) -> Void)?

  private let lock = NSLock()
  private var holdWindow: TimeInterval?
  private var count = 5
  private var labelRule = PeakRule.standard
  private var current: State?
  /// The highest rows of each second (or one bucket for the whole hold), under the labels `rowsScale` was read from.
  private var buckets: [Bucket] = []
  /// The rows since the labels changed to ones not read yet, kept apart (and shown alone) until they are read: then
  /// they join the held rows under the same span and levels (a menu covered the labels for a while), or replace them
  /// under others (another span), so neither the old span's levels show over the new one nor the new one's first
  /// sweeps are lost.
  private var apart: [Bucket] = []
  /// When the held rows began, and the ones kept apart.
  private var heldSince: Date?
  private var apartSince: Date?
  /// Whether every sweep kept apart came with a menu over the labels (the same span under them). Only then do they
  /// join the held rows if the labels held before come back unread meanwhile; otherwise (zero span, then back to the
  /// span, say) they were another layout's, and go.
  private var apartUnderMenu = true
  /// The peaks last numbered, whose numbers the next ones keep; none when what's shown starts over.
  private var numbered: [Peak] = []
  /// The tops of the held line labelled by hand (`label(at:_:)`), where each was last found (`handTops`): kept while
  /// their peaks are held; none when the hold starts over (Clear Peaks, another span, another level unit).
  private var hand: [Top] = []

  /// A top of the held line: its column and row on the screen. A label added by hand keeps the column it was put at
  /// (`placed`) and the rows its top stood over its valleys then (`standing`), to follow it by (`handTops`); nil until
  /// it's first followed.
  public struct Top: Equatable, Sendable {
    public var column: Int
    public var row: Int
    public var placed: Int?
    public var standing: Int?

    public init(column: Int, row: Int, placed: Int? = nil, standing: Int? = nil) {
      self.column = column
      self.row = row
      self.placed = placed
      self.standing = standing
    }
  }
  /// The labels' fingerprint now, the spans and levels read for each fingerprint seen (a menu over the labels changes it
  /// for a while), and the ones the held rows belong to.
  private var labels: Int?
  private var scales: [Int: GraphScale] = [:]
  private var rowsScale: GraphScale?
  /// The graph the held rows are on, as `rowsScale` was read on it: the waterfall's size changes the graph's rows.
  private var rowsGraph: Graph?
  private var reading = false
  private var unread: Frame?
  /// The latest frame, and the number of the latest one a read has had: `labelsRead(by:)` reads the latest once more
  /// when no read has had it.
  private var latest: Frame?
  private var frames = 0
  private var tried = 0
  /// When labels that couldn't be read (a trace across them, say) are read again from a later frame, and the wait
  /// before the next try, doubling up to `longestWait` while they still can't.
  private var retry = (at: Date.distantPast, after: 2.0)
  /// The tinySA's RBW in hertz, where known (the set-up's reading): how wide a signal spreads, for the side list's
  /// look at a row's own frequency (`State.reach`). Nil while not known, as after a span set until it's read.
  nonisolated(unsafe) public var rbw: Double?

  /// The sweep's points where known (the set-up's span): another number starts the hold over, as a trace of 25 points
  /// is drawn in straight lines between them, and its coarse dips stayed held at 450 (1.8.0, modes finding M-14).
  public var points: Int? {
    get { lock.locked { pointsKnown } }
    set {
      let over = lock.locked { () -> Bool in
        defer { pointsKnown = newValue }
        guard let before = pointsKnown, let newValue, before != newValue else { return false }
        startOver()
        return true
      }
      if over {
        note("Another number of sweep points (\(newValue ?? 0)): starting over")
        onChange?(nil, nil)
      }
    }
  }
  private var pointsKnown: Int?

  /// The span is known to have changed (`readLabelsSoon`): the labels read again every sweep until a read succeeds,
  /// not after doubling waits. With waits of up to 30 s, a few misreads after a change of band left them unread for
  /// minutes (1.8.0). For `eagerSweeps` sweeps at most, so labels that never read (a layout the reading doesn't know)
  /// aren't read at every sweep for good: then after waits of `longestWait` at most.
  private var eager = false
  private var eagerSweeps = 0
  static let eagerSweepsMost = 60
  /// The longest wait before labels that couldn't be read are read again from a later frame. It was 30 s, and labels
  /// that showed only their times for over two minutes at 5 GHz were waiting out those waits (1.8.0).
  static let longestWait: TimeInterval = 5
  /// The graph's axis is time (zero span, `sweep cw`: start and stop the same), with no frequencies to read: its
  /// labels aren't read at all. Its TIME label changes with every sweep ("55.7ms", "55.9ms"), so the labels "changed"
  /// at every sweep and were read again each time, never once read (1.8.0).
  private var timeAxis = false
  /// How the labels are read: the Mac's text recognition, or a test's own.
  var readScale: (Graph, Snapshot) -> GraphScale? = { GraphScale.read($0, on: $1) }

  /// The span was set (the session set it): the hold starts over at once, and the screen's labels, about to change,
  /// are read every sweep until read, or with zero span's time axis (`timeAxis`) not read at all. It started over only
  /// when the new labels were read, and a span whose labels weren't read (0–30 MHz) left its held line over the next
  /// span's, labelled "902 MHz 10 dBm" (1.8.0, modes finding M-02).
  public func readLabelsSoon(timeAxis: Bool = false) {
    lock.locked {
      startOver()
      self.timeAxis = timeAxis
      eager = !timeAxis
      eagerSweeps = 0
      retry = (Date.distantPast, 0)
      if timeAxis { unread = nil }
    }
    note("A span set: starting over")
    onChange?(nil, nil)
  }

  /// Whether the graph's axis is time (zero span), as the set-up says it, the span set another way (the tinySA's own
  /// menu, a program's `sweep cw`): its labels aren't read while it is.
  public var showsTimeAxis: Bool {
    get { lock.locked { timeAxis } }
    set {
      lock.locked {
        guard timeAxis != newValue else { return }
        timeAxis = newValue
        if newValue {
          unread = nil
        } else {
          retry = (Date.distantPast, 0)
        }
      }
    }
  }

  /// Waits for the labels' reads under way (the tests).
  func drainReads() { readingQueue.sync {} }

  private let readingQueue = DispatchQueue(label: "Reading the screen's labels", qos: .utility)

  /// A frame whose labels may be read: its number counts the frames added.
  private struct Frame {
    var screen: Snapshot
    var graph: Graph
    var print: Int
    var number: Int
  }

  /// Whether it reads the screen's labels itself, with the Mac's text recognition: a hold replayed from a recording
  /// is told them (`know(_:for:)`) instead.
  private let readsLabels: Bool

  public init(readsLabels: Bool = true) {
    self.readsLabels = readsLabels
  }

  /// Whether a screen with the analyzer's own markers on its graph is passed over, nothing read from it: for the
  /// window's hold and its GIFs, which the analyzer's markers never show with (while they're on, or going after the
  /// window's peaks were chosen again). Their readouts over the graph's top, four lines of them for eight markers,
  /// read as the trace's tops below the first two lines, and were held as levels there after the markers went.
  public var passesOverMarkers: Bool {
    get { lock.locked { passOver } }
    set { lock.locked { passOver = newValue } }
  }
  private var passOver = false

  /// Whether the live trace may be hidden under white where the tinySA's own holds meet it (`Graph.traceRows`'
  /// `whiteHidesLive`): the hold that places tinySA Markers, with their Trace 3 in Max Decay drawn over it.
  public var whiteHidesLive: Bool {
    get { lock.locked { whiteHides } }
    set { lock.locked { whiteHides = newValue } }
  }
  private var whiteHides = false

  private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "peak hold")

  /// What changes the hold wholesale, for the Mac's log (`/usr/bin/log show --predicate 'subsystem ==
  /// "io.github.tolgabalci.tinysa-screen"' --last 1h`; zsh's own `log` is another command): the live hold's, not a
  /// replay's.
  private func note(_ message: @autoclosure () -> String) {
    guard readsLabels else { return }
    let message = message()
    Self.log.notice("\(message, privacy: .public)")
  }

  /// The peaks numbered before what's shown was kept apart (the labels changed to ones not read yet), numbered again
  /// when the labels turn out to be the same span's.
  private var numberedBefore: [Peak]?
  /// The numbers of the peaks the rule picked at the latest numbering, labelled by hand too or not: while paused,
  /// only these stay (`number`). Set aside and brought back with `numberedBefore`.
  private var ruleNumbers: Set<Int> = []
  private var ruleNumbersBefore: Set<Int>?

  /// The span and levels the labels of `screen` say, read before (by the recording's own hold): not read again.
  public func know(_ scale: GraphScale, for screen: Snapshot) {
    guard let graph = Graph.find(on: screen) else { return }
    let print = graph.labelPrint(on: screen)
    lock.locked { scales[print] = scale }
  }

  /// What a screen's labels say, as read (by now, after the screen moved on too), or nil.
  public func knownScale(for screen: Snapshot) -> GraphScale? {
    guard let graph = Graph.find(on: screen) else { return nil }
    let print = graph.labelPrint(on: screen)
    return lock.locked { scales[print] }
  }

  /// How long a level is held: nil (the default) until the hold starts over, or the latest seconds. Another time
  /// keeps what's held: a longer one lets each level go that long after it came in, and a shorter one lets go at
  /// once of what's already older than it, and nothing else. Up to 1.8.0 any change started the hold over, and with
  /// it every label and the side list's rows.
  public var window: TimeInterval? {
    get { lock.locked { holdWindow } }
    set {
      let new = newValue.map { max(1, $0) }
      let (changed, state) = lock.locked { () -> (Bool, State?) in
        guard new != holdWindow else { return (false, nil) }
        let before = holdWindow
        let untilCleared = Self.highest(apartSince == nil ? buckets : apart, count: latestRows?.count ?? 0)
        holdWindow = new
        buckets = Self.rebucketed(buckets, window: new, now: lastSweep)
        apart = Self.rebucketed(apart, window: new, now: lastSweep)
        // Held until cleared, a level keeps only when it first came in: the latest sweep's levels came in then too,
        // so a signal still on the air stays held under the new time (it was let go, and came back as a new peak),
        // timed from when it first came in where the latest sweep reached the same level.
        if before == nil, let new, let lastSweep, let latest = latestRows {
          var set = apartSince == nil ? buckets : apart
          // Each held level where it was last reached, timed from when it first came in.
          if apartSince == nil, reached.count == latest.count {
            for i in reached.indices {
              guard let when = reached[i], let row = untilCleared.rows[i] else { continue }
              Self.place(
                row, came: untilCleared.times[i] ?? when, column: i, of: latest.count, at: when, window: new, in: &set)
            }
          }
          Self.add(latest, at: lastSweep, window: new, to: &set)
          for i in latest.indices where latest[i] != nil && latest[i] == untilCleared.rows[i] {
            if let first = untilCleared.times[i] { set[set.count - 1].times[i] = first }
          }
          let second = Int(lastSweep.timeIntervalSinceReferenceDate.rounded(.down))
          set.removeAll { Double(second - $0.second) >= new }
          if apartSince == nil { buckets = set } else { apart = set }
        }
        // Until cleared from a time: each held level's last reach carried over, so a time given again lets it go that
        // long after it, and not from when it first came in (a level not reached since Until cleared was chosen went
        // at once).
        reached =
          new == nil && before != nil && apartSince == nil
          ? untilCleared.last.map { $0 == State.never ? nil : Date(timeIntervalSinceReferenceDate: Double($0)) } : []
        // What's held now, by the new time: the line and its peaks at once, not at the next sweep.
        guard var state = current else { return (true, nil) }
        state.window = new
        let held = Self.highest(apartSince == nil ? buckets : apart, count: state.rows.count)
        state.rows = held.rows
        state.times = held.times
        state.lastReached = lastReached(held.last)
        state.threshold = Self.thresholdRow(in: state, rule: labelRule)
        let rule = picked(in: state)
        state.peaks = number(byHand(rule, in: state), rule: rule, width: state.graph.right - state.graph.left)
        current = state
        return (true, state)
      }
      guard changed else { return }
      note("Hold period now \(newValue.map { "\(Int($0)) s" } ?? "until cleared"): what's held is kept")
      if let state { onChange?(state, nil) }
    }
  }

  /// Settings › Peaks › Line at peak minimum turned on or off (`flatLine`): the line's threshold worked out again and
  /// the custom labels kept or let go by it, drawn at once, paused or not (a paused hold takes in no sweep that would).
  public func flatLineChanged() {
    let state: State? = lock.locked {
      guard var state = current else { return nil }
      state.threshold = Self.thresholdRow(in: state, rule: labelRule)
      let rule = picked(in: state)
      state.peaks = number(byHand(rule, in: state), rule: rule, width: state.graph.right - state.graph.left)
      current = state
      return state
    }
    if let state { onChange?(state, nil) }
  }

  /// When the latest sweep was taken in: what a new hold time counts the held levels' ages from.
  private var lastSweep: Date?
  /// The latest sweep's own levels, for a hold until cleared given a time (`window`).
  private var latestRows: [Int?]?
  /// Held until cleared: when each column last reached the level held, for when it's given a time (`window`).
  private var reached: [Date?] = []

  /// A state's `lastReached`: with a time, the buckets' (`held`); until cleared, `reached`, so a hold begun from the
  /// state with a time of its own (a GIF's) lets go of each level that long after it was last reached. Under the lock.
  private func lastReached(_ held: [Int32]) -> [Int32] {
    guard holdWindow == nil else { return held }
    guard apartSince == nil, !reached.isEmpty else { return [] }
    return reached.map { time in
      time.map { Int32(clamping: Int($0.timeIntervalSinceReferenceDate.rounded(.down))) } ?? State.never
    }
  }

  /// `row`, which came in at `came`, held in `column` of the bucket for `time` (made, in order, if there's none).
  private static func place(
    _ row: Int, came: Date, column: Int, of count: Int, at time: Date, window: TimeInterval, in set: inout [Bucket]
  ) {
    guard column < count else { return }
    let key = HoldBuckets.key(time, window: window)
    let at: Int
    if let found = set.firstIndex(where: { $0.second == key }) {
      at = found
    } else {
      at = set.firstIndex { $0.second > key } ?? set.count
      set.insert(
        Bucket(second: key, rows: Array(repeating: nil, count: count), times: Array(repeating: nil, count: count)), at: at)
    }
    if row < set[at].rows[column] ?? .max || (row == set[at].rows[column] && came < set[at].times[column] ?? .distantFuture) {
      set[at].rows[column] = row
      set[at].times[column] = came
    }
  }
  /// What the latest picture without a menu showed beside where a menu goes (`Graph.sidePrint`): the labels as
  /// they are known, for telling under a menu whether they changed.
  private var labelsSide: Int?

  /// `set`'s levels in the buckets another hold time keeps them in (`HoldBuckets`): each in the bucket of when it
  /// came in, a column's highest of a bucket kept, the earlier where two are as high. With a time and a latest
  /// sweep, without the buckets already older than the time.
  private static func rebucketed(_ set: [Bucket], window: TimeInterval?, now: Date?) -> [Bucket] {
    guard let count = set.last?.rows.count else { return [] }
    var places: [Int: Int] = [:]
    var out: [Bucket] = []
    for bucket in set where bucket.rows.count == count {
      for i in 0..<count {
        guard let row = bucket.rows[i] else { continue }
        let time = bucket.times[i]
        let came = time ?? Date(timeIntervalSinceReferenceDate: Double(bucket.second))
        let key = window.map { HoldBuckets.key(came, window: $0) } ?? 0
        let at: Int
        if let known = places[key] {
          at = known
        } else {
          at = out.count
          places[key] = at
          out.append(
            Bucket(
              second: key, rows: Array(repeating: nil, count: count), times: Array(repeating: nil, count: count)))
        }
        if row < out[at].rows[i] ?? .max {
          out[at].rows[i] = row
          out[at].times[i] = time
        }
      }
    }
    out.sort { $0.second < $1.second }
    if let window, let now {
      let second = Int(now.timeIntervalSinceReferenceDate.rounded(.down))
      out.removeAll { Double(second - $0.second) >= window }
    }
    return out
  }

  /// How many of the highest peaks to find. Another count keeps what's held: more, and the peaks labelled stay
  /// with the next highest added. Fewer, and only those beyond the count go, the lowest first, as the rule ranks
  /// them. At once, not at the next sweep.
  public var peakCount: Int {
    get { lock.locked { count } }
    set {
      let state = lock.locked { () -> State? in
        let new = max(0, min(newValue, Self.mostPeaks))
        guard new != count else { return nil }
        count = new
        guard var state = current, apartSince == nil else { return nil }
        let rule = picked(in: state)
        state.peaks = number(byHand(rule, in: state), rule: rule, width: state.graph.right - state.graph.left)
        current = state
        return state
      }
      if let state { onChange?(state, nil) }
    }
  }

  /// Which tops get labels (`PeakRule`): from the next frame, as the count.
  public var rule: PeakRule {
    get { lock.locked { labelRule } }
    set { lock.locked { labelRule = newValue } }
  }

  public var state: State? { lock.locked { current } }

  /// How many buckets the held rows are in (for tests: a long period's stay few).
  var bucketCount: Int { lock.locked { buckets.count } }

  /// Whether the screen's labels are being read, or wait to be (a frame whose labels aren't read yet): false for a hold
  /// that reads none, and once a read of the labels shown has failed (a menu over them, say), until they're tried
  /// again from a later frame.
  public var readingLabels: Bool { lock.locked { readsLabels && (reading || unread != nil) } }

  /// Starts from `state`, as a hold had it (a recording's at its start, `now`): each column's highest row held from
  /// when it came in and from when it was last reached, so the period lets go of it when that hold did, the peaks
  /// keeping their numbers. Held only from when it first came in, a level whose signal had stopped before, or was
  /// under the tinySA's menu, went from a GIF up to a whole period before it went from the window.
  public func seed(_ state: State, at now: Date? = nil) {
    lock.locked {
      startOver()
      let count = state.rows.count
      let none = [Int?](repeating: nil, count: count)
      var seconds: [Int: Bucket] = [:]
      func file(_ row: Int, column: Int, at time: Date) {
        let key = holdWindow.map { HoldBuckets.key(time, window: $0) } ?? 0
        var bucket = seconds[key] ?? Bucket(second: key, rows: none, times: Array(repeating: nil, count: count))
        if bucket.rows[column] == nil {
          bucket.rows[column] = row
          bucket.times[column] = time
        }
        seconds[key] = bucket
      }
      for i in state.rows.indices {
        guard let row = state.rows[i] else { continue }
        let time = i < state.times.count ? state.times[i] ?? state.since : state.since
        file(row, column: i, at: time)
        // Where it was last reached, when the state says (`State.lastReached`): held from then, as the state's own
        // hold holds it, and not only from when it first came in. Never later than `now`: what reached it since
        // comes with the frames from then.
        guard holdWindow != nil, i < state.lastReached.count, state.lastReached[i] != State.never else { continue }
        var last = Date(timeIntervalSinceReferenceDate: Double(state.lastReached[i]))
        if let now { last = min(last, now) }
        if last > time { file(row, column: i, at: last) }
      }
      buckets = seconds.keys.sorted().compactMap { seconds[$0] }
      heldSince = state.since
      rowsScale = state.scale
      numbered = state.peaks
      ruleNumbers = Set(state.peaks.map(\.number))
      hand = state.peaks.filter(\.byHand).map { Top(column: $0.column, row: $0.row) }
      // Its last sweep's floor: up with the attenuation as a recording begins, it comes down in the recording.
      if let row = state.liveFloor { floorSeen = Floor(row: row, from: state.since, through: state.sweep ?? now ?? .distantFuture) }
      current = state
    }
  }

  /// Starts the hold over.
  /// The tinySA's level unit, when the app knows it (`UnitWatch`): the levels' text says it, and in a unit that isn't
  /// decibels the hold stands aside.
  public var unit: LevelUnit? {
    get { lock.locked { unitKnown } }
    set { lock.locked { unitKnown = newValue } }
  }
  private var unitKnown: LevelUnit?
  /// The print of the unit the hold's levels are in (`LevelUnit.print`), and the unit it last stood aside for (said
  /// once).
  private var unitPrint: UInt64?
  /// Another print seen once (`unitPrint` not yet changed): a unit is taken as changed only when two pictures in a row
  /// show its new print, as the tinySA redraws its left panel (RBW, MEASURE, MULTI BAND, a marker) a word at a time and
  /// a picture can come with "dBm" half drawn.
  private var unitPrintSeen: UInt64?
  private var asideSaid: String?
  /// Pictures marked as maybe stale (`Snapshot.levelsMayBeStale`), waiting for the first that isn't: read then, in
  /// order, when the labels before the mark, on each of them and after it are the same, the scale unchanged, so their
  /// traces are at the levels the labels say. Up to 1.7 they were passed over for good, and a burst in those sweeps got
  /// no label. The last picture read that wasn't marked, for the labels before the mark.
  private var staleWaiting: [(screen: Snapshot, time: Date, labels: GraphScale?)] = []
  private var lastUnmarked: Snapshot?
  /// The most marked pictures kept waiting: the session's mark lasts 20 s at most, a few sweeps a second.
  static let staleWaitingMost = 200

  /// MULTI BAND on (FREQUENCY › MULTI BAND), as the set-up reads the panel: the tinySA joins several bands on one axis,
  /// and its frequency line names no start or stop ("902.000MHz 2.0MHz/"), so the labels can't be read. The peaks
  /// stand aside while it's on, starting over as it begins (another axis, as another span), and the labels are read
  /// again once it's off.
  public var multiBand: Bool {
    get { lock.locked { multiBandOn } }
    set { lock.locked { multiBandOn = newValue } }
  }
  private var multiBandOn = false
  /// Standing aside for MULTI BAND, said once.
  private var multiBandSaid = false

  /// Paused: no new peak is picked up, and that's all. The peaks held go on by their usual rules: their levels and
  /// times follow the sweeps, and each is let go when Peak hold time says, paused or not. Played again, new peaks are
  /// picked up as before: one whose level came in while paused is timed from the sweep that picks it up
  /// (`pickedUp`). A label added by hand while paused is the person's own, and stays. Cleared while paused, the hold
  /// has no peaks until it's played again.
  public var paused: Bool {
    get { lock.locked { pausedAt != nil } }
    set { pause(newValue, at: Date()) }
  }

  /// Paused or played again at `time` (`paused`).
  public func pause(_ newValue: Bool, at time: Date) {
    do {
      let state = lock.locked { () -> State? in
        guard newValue != (pausedAt != nil) else { return nil }
        if newValue {
          pausedAt = time
        } else if let since = pausedAt {
          lastPause = (since, time)
          pausedAt = nil
        }
        current?.paused = newValue
        return current
      }
      note(newValue ? "Paused: no new peaks picked up" : "Played again")
      if let state { onChange?(state, nil) }
    }
  }
  private var pausedAt: Date?
  /// The latest pause, from Pause to Play, and the peaks picked up since whose levels came in during it, by number:
  /// the sweep that picked each up, which its time shows until its level rises (`number`).
  private var lastPause: (from: Date, to: Date)?
  private var pickedUp: [Int: Date] = [:]

  public func reset() {
    lock.locked { startOver() }
    note("Cleared (Clear Peaks, or the hold turned off): starting over")
    onChange?(nil, nil)
  }

  /// The pictures marked as maybe stale that waited for `screen`, the first after them that isn't: read now, before it,
  /// if the labels didn't change across them, else passed over (their traces may be at other levels than their labels
  /// say).
  private func readStaleWaiting(before screen: Snapshot) {
    let (waited, before) = lock.locked { () -> ([(screen: Snapshot, time: Date, labels: GraphScale?)], Snapshot?) in
      defer {
        staleWaiting.removeAll()
        lastUnmarked = screen
      }
      return (staleWaiting, lastUnmarked)
    }
    guard !waited.isEmpty else { return }
    func print(_ picture: Snapshot) -> Int? {
      guard ScreenState.of(picture) == .graph else { return nil }
      return Graph.find(on: picture).map { $0.labelPrint(on: picture) }
    }
    guard let now = print(screen), let before, print(before) == now, waited.allSatisfy({ print($0.screen) == now })
    else {
      note("\(waited.count) pictures marked as maybe stale passed over: the labels changed across them")
      return
    }
    for (picture, time, labels) in waited {
      var read = picture
      read.levelsMayBeStale = false
      add(read, at: time, labels: labels)
    }
    lock.locked { lastUnmarked = screen }
  }

  /// The live trace's own floor (the middle of a sweep's rows) as high as it has lately stood: its row under
  /// `rowsScale`, and the first and the last sweep it stood there.
  private struct Floor {
    var row: Int
    var from: Date
    var through: Date
  }
  private var floorSeen: Floor?
  /// How far a sweep's floor comes down to be another attenuation's: AUTO moves it by more than 5 dB at a time, and a
  /// floor's own middle stays within 2 dB from sweep to sweep.
  static let floorStep = 6.0
  /// How far over its floor a sweep's noise reaches, with room: 9.9 dB at most in 281 sweeps of noise alone on a tinySA
  /// Ultra+. What stands higher is a signal's, its level the same at any attenuation.
  static let floorNoise = 15.0

  /// A sweep's floor, `row`: where it's down with the attenuation (`mayHaveMoved`, `Snapshot.floorMaySettle`), the
  /// noise held at the floor before goes, so the line is down with it. AUTO attenuation's first sweep has the noise
  /// 30 dB up, and opened again right after quitting, the app held that sweep's as its line for the whole Peak hold
  /// time (on a tinySA Ultra+ with v1.4-345). Signals stay, with their numbers and times: what
  /// stands clear of that noise, what came in before it, and what `rows`, this sweep's, still reach. Under the lock.
  private func floorCame(_ row: Int, rows: [Int?], mayHaveMoved: Bool, at time: Date, graph: Graph) -> String? {
    let division = graph.gridRows.count > 1 ? Double(graph.gridRows[1] - graph.gridRows[0]) : 10
    let perDecibel = rowsScale.flatMap { $0.perRow != 0 ? 1 / abs($0.perRow) : nil } ?? division / 10
    let step = Int((Self.floorStep * perDecibel).rounded())
    guard var seen = floorSeen else {
      floorSeen = Floor(row: row, from: time, through: time)
      return nil
    }
    let down = row - seen.row
    guard down >= step, mayHaveMoved else {
      if down <= -step || down >= step { seen.from = time }  // another floor, up, or down with no attenuation set
      seen.row = mayHaveMoved && down < step ? min(seen.row, row) : row
      seen.through = time
      floorSeen = seen
      return nil
    }
    let highest = seen.row - Int((Self.floorNoise * perDecibel).rounded())
    var columns = Set<Int>()
    for b in buckets.indices where buckets[b].rows.count == rows.count {
      for i in rows.indices {
        guard let held = buckets[b].rows[i], held > highest, let came = buckets[b].times[i], came >= seen.from,
          came <= seen.through, rows[i].map({ $0 - held >= step }) ?? true
        else { continue }
        buckets[b].rows[i] = nil
        buckets[b].times[i] = nil
        if i < reached.count { reached[i] = nil }
        columns.insert(i)
      }
    }
    floorSeen = Floor(row: row, from: time, through: time)
    guard !columns.isEmpty else { return nil }
    return "The floor came down \(Int((Double(down) / perDecibel).rounded())) dB with the attenuation: the noise held at it let go, \(columns.count) of \(rows.count) columns"
  }

  /// Nothing held; the labels read again from the next frame (their fingerprint forgotten, the spans read kept).
  private func startOver() {
    floorSeen = nil
    staleWaiting.removeAll()
    buckets.removeAll()
    apart.removeAll()
    lastSweep = nil
    latestRows = nil
    reached = []
    labelsSide = nil
    heldSince = nil
    wordsSeen = [:]
    apartSince = nil
    apartUnderMenu = true
    numbered.removeAll()
    ruleNumbers.removeAll()
    ruleNumbersBefore = nil
    pickedUp.removeAll()
    hand.removeAll()
    numberedBefore = nil
    current = nil
    labels = nil
    rowsScale = nil
    rowsGraph = nil
    latest = nil
  }

  /// Labels read, now or before, on `graph`: the rows kept apart join the held ones under the same span and levels. At
  /// other levels of the same span (the reference level changed, by hand or by the analyzer's automatic reference
  /// level, the decibels a division, the waterfall's size), the held ones move first to where their levels are now;
  /// under another span the ones kept apart replace them.
  private func settle(_ scale: GraphScale, at time: Date, graph: Graph) {
    defer {
      rowsScale = scale
      rowsGraph = graph
      apart.removeAll()
      apartSince = nil
      apartUnderMenu = true
      numberedBefore = nil
    }
    guard let rowsScale, rowsScale != scale else {
      buckets += apart
      if let numberedBefore { (numbered, ruleNumbers) = (numberedBefore, ruleNumbersBefore ?? ruleNumbers) }
      return
    }
    guard rowsScale.start == scale.start, rowsScale.stop == scale.stop else {
      note(
        "Another span, \(Self.span(scale)) (was \(Self.span(rowsScale))): starting over"
          + (apartSince.map { ", from \(Self.clock($0))" } ?? ""))
      buckets = apart
      floorSeen = nil
      heldSince = apartSince ?? time
      numbered.removeAll()  // another span's peaks aren't the ones before
      hand.removeAll()
      return
    }
    note(
      "Other levels, \(Self.levels(scale)) (were \(Self.levels(rowsScale))): what's held moved to them, "
        + "\(Self.span(scale)) as before")
    let from = rowsGraph ?? graph
    buckets = buckets.map { Self.move($0, from: rowsScale, to: scale, on: graph, from: from) } + apart
    if var seen = floorSeen {
      seen.row = Self.moved(seen.row, from: rowsScale, to: scale, on: graph)
      floorSeen = seen
    }
    hand = hand.map { top in
      // Measured again at its next look, in the new scale's rows.
      Top(column: top.column, row: Self.moved(top.row, from: rowsScale, to: scale, on: graph), placed: top.placed)
    }
    if let numberedBefore { (numbered, ruleNumbers) = (numberedBefore, ruleNumbersBefore ?? ruleNumbers) }
  }

  /// A bucket's rows at other levels: each where its level is now, at the graph's top or bottom when it's beyond them
  /// (as the analyzer draws a trace beyond them). A row that was on the graph's bottom line is let go: the analyzer
  /// draws a level under the graph there, so what the level was isn't known, and held at the bottom's level it
  /// stood as a flat line over the floor once the graph reached down to the floor again (the reference level
  /// back down after tinySA Markers had raised it for their readouts).
  private static func move(
    _ bucket: Bucket, from old: GraphScale, to new: GraphScale, on graph: Graph, from before: Graph
  ) -> Bucket {
    var bucket = bucket
    for i in bucket.rows.indices {
      guard let row = bucket.rows[i] else { continue }
      // On the bottom line of the graph it was held on (the waterfall's size may have moved the bottom since). A trace
      // under the graph is drawn on its last row, the one above the grid's bottom line: at 5 dB a division a ZS406's
      // noise stood at row 239 of 240, and back at 10 dB it was held as a flat line at −40 dBm (up to 1.9.0).
      if row >= before.bottom - 1 {
        bucket.rows[i] = nil
        bucket.times[i] = nil
      } else {
        bucket.rows[i] = moved(row, from: old, to: new, on: graph)
      }
    }
    return bucket
  }

  /// A row at other levels: where its level is now, at the graph's top or bottom when it's beyond them.
  private static func moved(_ row: Int, from old: GraphScale, to new: GraphScale, on graph: Graph) -> Int {
    let level = old.level(atRow: Double(row))
    let moved = ((level - new.level0) / new.perRow).rounded()
    return Int(min(max(moved, Double(graph.top)), Double(graph.bottom)))
  }

  /// For the log: "902.000–928.000 MHz".
  private static func span(_ scale: GraphScale) -> String {
    String(format: "%.3f–%.3f MHz", Double(scale.start) / 1e6, Double(scale.stop) / 1e6)
  }

  /// For the log: "+10.0 dBm at row 0, -0.417 dB a row".
  private static func levels(_ scale: GraphScale) -> String {
    String(format: "%+.1f dBm at row 0, %.3f dB a row", scale.level0, scale.perRow)
  }

  /// For the log: "rows 0–240, 24 a division".
  private static func rows(_ graph: Graph) -> String {
    let step = graph.gridRows.count > 1 ? graph.gridRows[1] - graph.gridRows[0] : 0
    return "rows \(graph.top)–\(graph.bottom), \(step) a division"
  }

  private static func clock(_ time: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm:ss.SSS"
    return formatter.string(from: time)
  }

  /// The peaks the rule picks on `state`'s held line. While paused, as many as there can be, so that a new signal
  /// stronger than a peak held doesn't take its place among them: `number` keeps the ones held. Under the lock.
  private func picked(in state: State) -> [Peak] {
    Self.peaks(
      in: state, count: pausedAt == nil ? count : max(count, Self.mostPeaks), rule: labelRule,
      keeping: pausedAt == nil && Self.keepsAtCount ? numbered.filter { !$0.byHand } : [])
  }

  /// Numbers for the peaks found (highest first), as an analyzer's markers stay on their peaks: a peak within 2 % of
  /// the graph's width of one numbered before keeps its number (the nearest, each number once; half a megahertz of a
  /// 26 MHz span), a new one takes the lowest number free, the higher new peak first. `rule`: the ones among them the
  /// rule picked (nil: as at the numbering before). While paused (`paused`) only the peaks the rule had picked before
  /// stay, the peak count of them at most, with the labels by hand: a new one isn't picked up. A peak picked up after
  /// a pause, at `time`, whose level came in during it shows that time until its level rises. Under the lock.
  private func number(_ found: [Peak], rule: [Peak]? = nil, width: Int, at time: Date? = nil) -> [Peak] {
    let old = numbered.map { ($0.number, $0.column) }
    var found = found
    var (numbers, kept) = Self.numbersKept(for: found.map(\.column), keeping: old, width: width)
    if pausedAt != nil {
      var room = count
      let stays = found.indices.map { k -> Bool in
        if kept[k], ruleNumbers.contains(numbers[k]), room > 0 {
          room -= 1
          return true
        }
        return found[k].byHand
      }
      found = found.indices.filter { stays[$0] }.map { found[$0] }
      (numbers, kept) = Self.numbersKept(for: found.map(\.column), keeping: old, width: width)
    }
    var peaks = found.indices.map { k -> Peak in
      var peak = found[k]
      peak.number = numbers[k]
      return peak
    }
    if pausedAt == nil, let rule {
      let columns = Set(rule.map(\.column))
      ruleNumbers = Set(peaks.filter { columns.contains($0.column) }.map(\.number))
    } else {
      // Paused, or numbered again with no new picking: those of before still there.
      ruleNumbers.formIntersection(peaks.indices.filter { kept[$0] }.map { peaks[$0].number })
    }
    // Picked up now, after a pause, with a level that came in during it: timed from this sweep.
    if let time {
      for k in peaks.indices where !kept[k] {
        if pausedAt == nil, let pause = lastPause, let came = peaks[k].time, came >= pause.from, came < pause.to {
          pickedUp[peaks[k].number] = time
        } else {
          pickedUp[peaks[k].number] = nil
        }
      }
    }
    pickedUp = pickedUp.filter { entry in peaks.contains { $0.number == entry.key } }
    for k in peaks.indices {
      if let since = pickedUp[peaks[k].number], let came = peaks[k].time, came < since { peaks[k].time = since }
    }
    numbered = peaks
    return peaks
  }

  /// The numbers for peaks found at `columns` (highest first), those numbered before at theirs (`old`), across a graph
  /// `width` columns wide (`number`): the levels' peaks are numbered so too (`LevelPeaks`, a sweep point a column).
  static func numbers(for columns: [Int], keeping old: [(number: Int, column: Int)], width: Int) -> [Int] {
    numbersKept(for: columns, keeping: old, width: width).numbers
  }

  /// `numbers`, and which of the peaks found kept a number from before.
  static func numbersKept(for columns: [Int], keeping old: [(number: Int, column: Int)], width: Int)
    -> (numbers: [Int], kept: [Bool])
  {
    let near = max(3, width / 50)
    var numbers = [Int?](repeating: nil, count: columns.count)
    for old in old.sorted(by: { $0.number < $1.number }) {
      let candidates = columns.indices.filter { numbers[$0] == nil && abs(columns[$0] - old.column) <= near }
      if let k = candidates.min(by: { abs(columns[$0] - old.column) < abs(columns[$1] - old.column) }) {
        numbers[k] = old.number
      }
    }
    let kept = numbers.map { $0 != nil }
    var taken = Set(numbers.compactMap { $0 })
    for k in columns.indices where numbers[k] == nil {
      let free = (1...).first { !taken.contains($0) } ?? 1
      numbers[k] = free
      taken.insert(free)
    }
    return (numbers.map { $0 ?? 0 }, kept)
  }

  /// `rows`, which came in at `time`, into the bucket for its second, or its stretch of seconds for a long period
  /// (`HoldBuckets`); one bucket for the whole hold without a window.
  private static func add(_ rows: [Int?], at time: Date, window: TimeInterval?, to set: inout [Bucket]) {
    let key = window.map { HoldBuckets.key(time, window: $0) } ?? 0
    if set.last?.second != key || set.last?.rows.count != rows.count {
      let none = [Int?](repeating: nil, count: rows.count)
      set.append(Bucket(second: key, rows: none, times: Array(repeating: nil, count: rows.count)))
    }
    var last = set[set.count - 1]
    for i in rows.indices {
      if let row = rows[i], row < last.rows[i] ?? .max {
        last.rows[i] = row
        last.times[i] = time
      }
    }
    set[set.count - 1] = last
  }

  /// The highest row of each column over some buckets, when it first came in, and when it came into the latest
  /// bucket that has it (`State.lastReached`).
  private static func highest(_ set: [Bucket], count: Int) -> (rows: [Int?], times: [Date?], last: [Int32]) {
    var held = [Int?](repeating: nil, count: count)
    var times = [Date?](repeating: nil, count: count)
    var last = [Int32](repeating: State.never, count: count)
    for bucket in set where bucket.rows.count == count {
      let second = Int32(clamping: bucket.second)
      for i in held.indices {
        guard let row = bucket.rows[i], row <= held[i] ?? .max else { continue }
        if row < held[i] ?? .max {
          held[i] = row
          times[i] = bucket.times[i]
          last[i] = second
        } else {
          last[i] = max(last[i], second)
        }
      }
    }
    return (held, times, last)
  }

  /// The screen after a sweep. What covers the graph isn't the trace: with a keypad over it nothing is read (the
  /// analyzer doesn't sweep while one is open), and with a menu down its right side nothing from under the menu (its
  /// buttons and their edges read as levels at the top of the graph, held there as peaks), the graph the one held
  /// (found with the menu over it, it's narrower, and the hold would start over). `labels`: what its labels say, as
  /// read before (a hold replayed from a recording, as the recording's own hold had read them then), not read again.
  public func add(_ screen: Snapshot, at time: Date, labels known: GraphScale? = nil) {
    // The copy of the screen may still be stale (`Snapshot.levelsMayBeStale`): its labels over a trace drawn at other
    // levels. Kept till the next picture that isn't, and read then if the scale didn't change, live and in replays
    // alike (`staleWaiting`).
    guard !screen.levelsMayBeStale else {
      let full = lock.locked { () -> Bool in
        staleWaiting.append((screen, time, known))
        guard staleWaiting.count > Self.staleWaitingMost else { return false }
        staleWaiting.removeFirst()
        return true
      }
      if full { note("Over \(Self.staleWaitingMost) pictures marked as maybe stale: the oldest passed over") }
      return
    }
    readStaleWaiting(before: screen)
    // Another level unit (its print under the reference level changed: LEVEL › UNIT): levels of two units never mixed,
    // so the hold starts over, live and in replays alike. In a unit that isn't decibels (V, Vpp, W, RAW), it stands
    // aside: its rules, heights in decibels, don't apply.
    let covered = ScreenState.of(screen)
    let unitSeen = covered == .graph || covered == .menu ? LevelUnit.print(on: screen) : nil
    let (event, aside) = lock.locked { () -> (String?, Bool) in
      var event: String?
      if let unitSeen {
        if let held = unitPrint, held != unitSeen {
          if unitPrintSeen == unitSeen {
            startOver()
            event = "The level unit changed: starting over"
            unitPrint = unitSeen
            unitPrintSeen = nil
          } else {
            unitPrintSeen = unitSeen  // once: the next picture says whether it stays
          }
        } else {
          unitPrint = unitSeen
          unitPrintSeen = nil
        }
      }
      if multiBandOn {
        if !multiBandSaid {
          multiBandSaid = true
          startOver()
          event = "MULTI BAND is on: the peaks stand aside, as its labels can't be read"
        }
        return (event, true)
      }
      multiBandSaid = false
      guard let unit = unitKnown, !unit.isDecibels else {
        asideSaid = nil
        return (event, false)
      }
      if asideSaid != unit.name {
        asideSaid = unit.name
        startOver()
        event = "Levels are in \(unit.name): the peaks stand aside, as their rules work in decibels"
      }
      return (event, true)
    }
    if let event {
      note(event)
      onChange?(nil, nil)
    }
    guard !aside else { return }
    // Only a screen with the graph on it (alone or beside a menu): a keypad, the file browser or a form has none, and
    // the signal generator's form's button edges were taken for a grid (the hold started over and read its "labels").
    guard covered.drawsSweeps else { return }
    let held = covered == .menu ? lock.locked { current?.graph } : nil
    guard let graph = held ?? Graph.find(on: screen) else { return }
    if passesOverMarkers, AnalyzerMarkers.shown(on: screen, graph: graph, menuOpen: covered == .menu) { return }
    var rows = graph.traceRows(on: screen, whiteHidesLive: whiteHidesLive)
    if covered == .menu {
      let menu = Self.menuLeft(screen)
      for i in rows.indices where graph.left + i >= menu { rows[i] = nil }
    }
    // New labels over the trace drawn for the ones before (`Snapshot.traceIsOld`): the labels are taken in, and what's
    // held moves to them, but there's no level in it and no sweep.
    let newSweep = !screen.traceIsOld
    if !newSweep { rows = rows.map { _ in nil } }
    // The labels' fingerprint. Under the tinySA's menu the levels at the right edge, which it goes by, are covered,
    // so every menu looked like other labels: what was held went apart, labels came with their times alone and the
    // list took nothing until the menu closed. What the menu leaves in sight (`sidePrint`) says whether the span
    // or the levels changed: unchanged, the labels are the ones known before the menu opened.
    let side = graph.sidePrint(on: screen, upTo: Self.menuEdge(screen))
    var print = graph.labelPrint(on: screen)
    let state = lock.locked { () -> State? in
      // Where the span and the levels are written unchanged (the span under the graph, the panel's reference level and
      // scale): the labels are the ones known, whatever the levels at the right edge look like. Under the menu those
      // are covered; out of it, a trace across them (a strong signal at the graph's top right, Max Decay's held tops)
      // hides some of their pixels for a sweep. That sweep was taken for other labels: what was held went apart, and
      // every held label left and came back (1.8.0 build 891). Not where nothing is written there (a picture with no
      // panel), nor once the graph's rows have changed (the waterfall's size), which moves the levels at the right
      // edge while the panel reads the same.
      if let labels, let side, labelsSide == side, (current?.graph ?? graph) == graph { print = labels }
      if covered != .menu { labelsSide = side }
      if let known { scales[print] = known }
      // Another layout: the grid's rows elsewhere with the same columns (the waterfall's size changed) keeps what's
      // held, moved to the levels there, when both layouts' labels have been read; else it starts over.
      if let current, current.graph != graph {
        let sameColumns = current.graph.left == graph.left && current.graph.right == graph.right
        // The waterfall's size changed: the new layout's labels, once read (now, or as they're read), move what's
        // held to its levels, and what comes meanwhile is kept apart, as for any change of labels. It started over
        // when the new layout's labels weren't read yet, and every peak went (1.8.0, on a tinySA Ultra+).
        if sameColumns, rowsScale != nil {
          note(
            "The graph's rows changed (\(Self.rows(current.graph)), now \(Self.rows(graph)): the waterfall's size): "
              + "what's held moves with the levels"
              + (scales[print] == nil ? " once they're read" : ""))
        } else {
          note(
            "The graph changed (columns \(current.graph.left)–\(current.graph.right), \(Self.rows(current.graph)); "
              + "now \(graph.left)–\(graph.right), \(Self.rows(graph))): starting over")
          startOver()
        }
      }
      frames += 1
      let frame = Frame(screen: screen, graph: graph, print: print, number: frames)
      latest = frame
      // The labels: read before for this fingerprint, or to be read now (nil meanwhile, so no readouts from labels
      // that have changed, and what comes meanwhile is kept apart from what was held).
      let changed = print != labels && labels != nil
      if eager {
        eagerSweeps += 1
        if eagerSweeps > Self.eagerSweepsMost { eager = false }
      }
      if print != labels {
        labels = print
        // Read before, by this process or another (on disk): known at once.
        if scales[print] == nil, readsLabels, LabelCache.enabled, let known = LabelCache.shared.scale(for: print) {
          scales[print] = known
        }
        // Read now: after a span set, or with no read that failed still waiting out its wait (labels that never read
        // and change at every sweep are read once in `longestWait`, not at every sweep).
        if eager {
          retry = (time, 0)
          if scales[print] == nil, !timeAxis { unread = frame }
        } else if time >= retry.at {
          retry = (time.addingTimeInterval(max(retry.after, 2)), max(retry.after, 2))
          if scales[print] == nil, !timeAxis { unread = frame }
        }
      } else if scales[print] == nil, !timeAxis, !reading, unread == nil, time >= retry.at {
        let after = eager ? 0 : min(max(2 * retry.after, 2), Self.longestWait)
        retry = (time.addingTimeInterval(after), after)
        unread = frame
      }
      let scale = scales[print]
      if changed { note(scale == nil ? "The labels changed: reading them" : "The labels changed to ones read before") }
      if changed, apartSince != nil, !apartUnderMenu {
        // The labels changed again before the ones shown meanwhile were read, with no menu over them (zero span, then
        // back to the span, say): what came meanwhile was another layout's, never to join the held rows.
        note("The labels changed again before they were read: what came meanwhile is let go")
        apart.removeAll()
        apartSince = time
        apartUnderMenu = true
      }
      if let scale {
        settle(scale, at: time, graph: graph)
      } else if changed, apartSince == nil, !buckets.isEmpty {
        note("Meanwhile only what comes in shows, the rest held apart")
        apartSince = time
        numberedBefore = numbered
        ruleNumbersBefore = ruleNumbers
        numbered.removeAll()  // what's shown now may be another span: its peaks aren't the ones before
      }
      if heldSince == nil { heldSince = time }
      if newSweep {
        lastSweep = time
        latestRows = rows
      }
      let second = Int(time.timeIntervalSinceReferenceDate.rounded(.down))
      let live = rows.compactMap { $0 }.sorted()
      let liveFloor = live.isEmpty ? nil : live[live.count / 2]
      if apartSince == nil, let liveFloor,
        let said = floorCame(liveFloor, rows: rows, mayHaveMoved: screen.floorMaySettle, at: time, graph: graph)
      {
        note(said)
      }
      if apartSince == nil {
        Self.add(rows, at: time, window: holdWindow, to: &buckets)
        if holdWindow == nil, let held = buckets.last, held.rows.count == rows.count {
          if reached.count != rows.count { reached = Array(repeating: nil, count: rows.count) }
          for i in rows.indices where rows[i] != nil && rows[i] == held.rows[i] { reached[i] = time }
        }
      } else {
        Self.add(rows, at: time, window: holdWindow, to: &apart)
        if covered != .menu { apartUnderMenu = false }
      }
      if let holdWindow {
        buckets.removeAll { Double(second - $0.second) >= holdWindow }
        apart.removeAll { Double(second - $0.second) >= holdWindow }
      }
      var held = Self.highest(apartSince == nil ? buckets : apart, count: rows.count)
      // What's held the same as before: the same arrays, shared (a long recording keeps a state a change, its arrays
      // not copied for every sweep).
      if let before = current {
        if held.rows == before.rows { held.rows = before.rows }
        if held.times == before.times { held.times = before.times }
        if held.last == before.lastReached { held.last = before.lastReached }
      }
      var state = State(
        graph: graph, rows: held.rows, times: held.times, scale: scale,
        peaks: [], since: apartSince ?? heldSince ?? time, window: holdWindow, unit: unitKnown?.name)
      // The tinySA's words seen in the last moments, not those of this picture alone: words a trace crosses now and
      // then (drawn over them, not read) would let a label move onto them and back, picture by picture.
      for box in Self.words(on: screen, graph: graph) { wordsSeen[box] = time }
      wordsSeen = wordsSeen.filter { time.timeIntervalSince($0.value) < Self.wordsHeld && $0.value <= time }
      state.words = wordsSeen.keys.sorted { ($0.y, $0.x, $0.width, $0.height) < ($1.y, $1.x, $1.width, $1.height) }
      state.paused = pausedAt != nil
      state.lastReached = lastReached(held.last)
      state.threshold = Self.thresholdRow(in: state, rule: labelRule)
      let rule = picked(in: state)
      let before = numbered
      state.peaks = number(byHand(rule, in: state), rule: rule, width: graph.right - graph.left, at: time)
      state.left = Self.whyLeft(before, now: state.peaks, in: state, rule: labelRule, count: count)
      // For the peaks there are, not as many as there may be: room for 15, two columns, put the box of four in the
      // middle of the graph, over a peak and its number (up to 1.9.0).
      state.quietSpot = Self.quietSpot(
        screen, graph: graph, size: Self.readoutSize(peaks: state.peaks.count),
        tops: state.peaks.map { ($0.column, $0.row) }, staying: current?.graph == graph ? current?.quietSpot : nil)
      state.sweep = newSweep ? time : lastSweep
      state.liveTops = Self.liveTops(rows, graph: graph, scale: scale, rule: labelRule)
      state.liveRows = rows
      if let scale, scale.stop > scale.start {
        let perColumn = Double(scale.stop - scale.start) / GraphScale.columns(graph)
        if let rbw { state.reach = max(2, Int((rbw / perColumn).rounded(.up))) }
        // Fewer points than columns only (450 points are a hair coarser than a column: still a column's). Under the
        // lock already: not `points`, which takes it.
        if let points = pointsKnown, points > 1, Double(points) < GraphScale.columns(graph) {
          let between = Double(scale.stop - scale.start) / Double(points - 1)
          if between > perColumn { state.resolution = between }
        }
      }
      state.minimumRows = Self.minimumRows(labelRule, in: state)
      state.liveFloor = liveFloor
      current = state
      return state
    }
    onChange?(state, time)
    readLabelsIfNeeded()
  }

  /// The peaks picked by the rule, with those labelled by hand found again on the held line (`handTops`) and kept on
  /// top of them (one the rule picks too is marked so), highest first; the ones whose peaks went let go. While what's
  /// shown is kept apart (labels changed, not read yet), they wait, unshown. Under the lock.
  private func byHand(_ picked: [Peak], in state: State) -> [Peak] {
    guard !hand.isEmpty, apartSince == nil else { return picked }
    hand = Self.handTops(hand, in: state, rule: labelRule)
    return Self.adding(hand, to: picked, in: state)
  }

  /// `picked` with a peak for each of `tops` (labelled by hand), highest first: a picked one on the same peak (`samePeak`)
  /// is it, marked by hand; the others are added, their frequency, level and time as the hold has them. Then those a
  /// label would show alike are one (`together`), marked by hand if any was: one label a signal.
  static func adding(_ tops: [Top], to picked: [Peak], in state: State) -> [Peak] {
    var peaks = picked
    for top in tops {
      if let i = peaks.firstIndex(where: { samePeak(Top(column: $0.column, row: $0.row), top, in: state) }) {
        peaks[i].byHand = true
        continue
      }
      // At the held line's top there now (a level let go and a lower one within 3 dB held instead: `handTops`).
      let i = top.column - state.graph.left
      let row = i >= 0 && i < state.rows.count ? state.rows[i] ?? top.row : top.row
      var peak = Peak(column: top.column, row: row, time: i >= 0 && i < state.times.count ? state.times[i] : nil)
      peak.byHand = true
      if let scale = state.scale {
        peak.frequency = scale.frequency(column: top.column, of: state.graph)
        peak.level = scale.level(atRow: Double(row))
      }
      peaks.append(peak)
    }
    return together(peaks, in: state).sorted { $0.row < $1.row }
  }

  /// Rows for `decibels` on `state`'s graph: by its scale, or, before the labels are read, at 10 dB a division.
  static func rows(_ decibels: Double, in state: State) -> Int {
    if let scale = state.scale, scale.perRow != 0 { return max(2, Int((decibels / abs(scale.perRow)).rounded())) }
    let division = state.graph.gridRows.count > 1 ? state.graph.gridRows[1] - state.graph.gridRows[0] : 10
    return max(2, Int((decibels / 10 * Double(division)).rounded()))
  }

  /// Rows for the rule's minimum height: a dip that deep between two tops makes them two peaks.
  static func heightRows(_ rule: PeakRule, in state: State) -> Int { rows(rule.minimum, in: state) }

  /// Whether two tops are one peak of `state`'s held line: one within the other's own stretch of it (`stretch`), from
  /// its top down to its valley either side. Two signals a label would show alike are joined apart from this
  /// (`together`).
  static func samePeak(_ a: Top, _ b: Top, in state: State) -> Bool {
    stretch(of: a, in: state).contains(b.column) || stretch(of: b, in: state).contains(a.column)
  }

  /// The columns of `top`'s own peak on `state`'s held line: from it down either side to the bottom of its valley, the
  /// nearest point where the line rises again by more than a ripple (1 dB, `rows`), or goes higher than the top. A
  /// flat floor is the valley's bottom where it begins, so a top across it is another peak, however shallow.
  static func stretch(of top: Top, in state: State) -> ClosedRange<Int> {
    let ripple = rows(1, in: state)
    func valley(_ step: Int) -> Int {
      var bottom = (column: top.column, row: top.row)
      var column = top.column + step
      while case let i = column - state.graph.left, i >= 0, i < state.rows.count, let row = state.rows[i] {
        if row < top.row || bottom.row - row > ripple { break }
        if row > bottom.row { bottom = (column, row) }
        column += step
      }
      return bottom.column
    }
    return valley(-1)...valley(1)
  }

  /// The tops labelled by hand found again on `state`'s held line, each on its own peak and never more than 2 columns
  /// from where it was put (a signal drifts a column or two; a label that went further would wander along the floor):
  /// the highest point there, then up the line to its top across a ripple's dip (1 dB) but no deeper one. Its peak was
  /// let go (its level not reached again for the Peak hold time, or its signal gone into the noise), and so is its
  /// label, when that point is lower than the rule's minimum height under the highest it had, its top is more than
  /// 3 dB under it, or its top no longer stands over its own valleys (`standing`) by the smaller of 3 dB and half what
  /// it stood when it was put. Each keeps the highest row it had, to measure from.
  static func handTops(_ tops: [Top], in state: State, rule: PeakRule = .standard) -> [Top] {
    let slack = rows(3, in: state)
    let height = heightRows(rule, in: state)
    let ripple = rows(1, in: state)
    let row = { (column: Int) -> Int? in
      let i = column - state.graph.left
      return i >= 0 && i < state.rows.count ? state.rows[i] : nil
    }
    var found: [Top] = []
    for top in tops {
      let placed = top.placed ?? top.column
      let within = (placed - 2)...(placed + 2)
      var start: Top?
      for column in within {
        guard let r = row(column) else { continue }
        if start.map({ r < $0.row || (r == $0.row && abs(column - top.column) < abs($0.column - top.column)) }) ?? true {
          start = Top(column: column, row: r)
        }
      }
      guard var best = start, best.row <= top.row + height else { continue }
      // Up the line to its top: to the nearest higher point either side, across no dip deeper than a ripple.
      while true {
        var up: Top?
        for step in [-1, 1] {
          var column = best.column + step
          while within.contains(column), let r = row(column), r <= best.row + ripple {
            if r < best.row {
              if up.map({ r < $0.row }) ?? true { up = Top(column: column, row: r) }
              break
            }
            column += step
          }
        }
        guard let up else { break }
        best = up
      }
      let stands = standing(of: best, in: state)
      let stood = top.standing ?? stands
      // With the line at peak minimum, a top fallen under the line lets go of its label: no label points at what the
      // line covers.
      if let line = thresholdRow(in: state, rule: rule), best.row > line { continue }
      guard best.row <= top.row + slack, stands >= max(1, min(slack, stood / 2)),
        !found.contains(where: { samePeak($0, best, in: state) })
      else { continue }
      found.append(Top(column: best.column, row: min(best.row, top.row), placed: placed, standing: stood))
    }
    return found
  }

  /// The rows `top` stands over the higher of its valleys' bottoms, either side of its own stretch (`stretch`): 0 for
  /// a point on a slope.
  static func standing(of top: Top, in state: State) -> Int {
    let stretch = stretch(of: top, in: state)
    let row = { (column: Int) -> Int in
      let i = column - state.graph.left
      return i >= 0 && i < state.rows.count ? state.rows[i] ?? top.row : top.row
    }
    return max(0, min(row(stretch.lowerBound), row(stretch.upperBound)) - top.row)
  }

  /// What a ⌘-click at the screen's pixel `x`, `y` labels on `state`'s held line.
  public enum HandPick: Equatable, Sendable {
    /// This top, not labelled yet.
    case top(Top)
    /// No top of the held line there.
    case none
    /// Its peak is labelled already (by the rule or by hand).
    case labelled
    /// A label added by hand on its peak, taken away: this top's.
    case removed(Top)
    /// A top there, but under the held line as it's drawn (the level a peak must reach): nothing to label, since
    /// the line covers it.
    case underLine
  }

  /// The tops of the held line a click at the screen's pixel `x`, `y` may mean, the likelier first. Under the line, the
  /// top of the peak the click is inside: up the line from the column clicked to its own top, however far below the
  /// line the click is, when the click's column is in that peak's stretch (`stretch`). Then the line's point nearest
  /// the click, within the tinySA's marker pickup distance (20 of its pixels, `DragPickup.markerDistance`), and up the
  /// line from there to its own top, within those columns (the highest point within reach could be another peak's steep
  /// side, higher up). None with no line within reach and the click not under it.
  static func climbs(at x: Int, _ y: Int, in state: State) -> [Top] {
    let reach = DragPickup.markerDistance
    let graph = state.graph
    var tops: [Top] = []
    // Up the line from index `i` to its own top, staying within `reach` columns of the click when `near`.
    func climb(_ i: Int, _ row: Int, near: Bool) -> Top {
      var (i, row) = (i, row)
      while true {
        let neighbours = [i - 1, i + 1].filter { $0 >= 0 && $0 < state.rows.count }
        guard let up = neighbours.compactMap({ j in state.rows[j].map { (j, $0) } }).filter({ $0.1 < row }).min(by: {
          $0.1 < $1.1
        }), !near || abs(graph.left + up.0 - x) < reach
        else { break }
        (i, row) = up
      }
      return Top(column: graph.left + i, row: row)
    }
    // Inside a peak: under the line at the click's column.
    let at = x - graph.left
    if at >= 0, at < state.rows.count, let row = state.rows[at], y > row {
      let top = climb(at, row, near: false)
      if stretch(of: top, in: state).contains(x) { tops.append(top) }
    }
    // The line's point nearest the click, within reach.
    let (first, last) = (max(graph.left, x - reach + 1), min(graph.right - 1, x + reach - 1))
    guard first <= last else { return tops }
    var start: (i: Int, row: Int)?
    var nearest = Int.max
    for column in first...last {
      let i = column - graph.left
      guard i >= 0, i < state.rows.count, let row = state.rows[i] else { continue }
      let (dx, dy) = (column - x, row - y)
      let distance = dx * dx + dy * dy
      guard distance < reach * reach else { continue }
      if distance < nearest || (distance == nearest && row < start?.row ?? .max) {
        (start, nearest) = ((i, row), distance)
      }
    }
    if let (i, row) = start {
      let top = climb(i, row, near: true)
      if !tops.contains(top) { tops.append(top) }
    }
    return tops
  }

  /// What a ⌘-click at the screen's pixel `x`, `y` labels on `state`'s held line: the first of the tops the click may
  /// mean (`climbs`: the peak it's inside, then the line nearest it, up to its own top) that stands at least 2 rows over
  /// the deeper of its valleys (a peak, not a ripple of the floor). `.labelled` when a label is on its peak already: on
  /// the same peak (`samePeak`), or one a label would show alike (`together`: the same megahertz and decibels).
  /// Only a top at or above the threshold line (`State.threshold`), a true peak: one under it is `.underLine`,
  /// and labels nothing.
  public static func handPick(at x: Int, _ y: Int, in state: State) -> HandPick {
    var under = false
    for top in climbs(at: x, y, in: state) where standsAsAPeak(top, in: state) {
      guard standsOverTheLine(top, in: state) else {
        under = true
        continue
      }
      return pick(top, in: state)
    }
    return under ? .underLine : .none
  }

  /// What a plain click at the screen's pixel `x`, `y` labels: as a ⌘-click (`handPick`), a top and not a ripple (2
  /// rows over its valleys), but only one standing `rule`'s Minimum height over the floor: the live sweep's
  /// (`liveFloor`), else the held line's lowest point. Not over its valleys: in a wall of strong peaks, as a busy band
  /// held for minutes, the dips between neighbours are shallow, and the held line's middle is the wall, so up to 1.8 a
  /// plain click on any of them went to the tinySA. A click on the floor or in the empty graph is `.none`, and the
  /// tinySA's tap, so its menu still opens.
  public static func plainPick(at x: Int, _ y: Int, in state: State, rule: PeakRule) -> HandPick {
    guard let floor = state.liveFloor ?? state.rows.compactMap({ $0 }).max() else { return .none }
    let minimum = minimumRows(rule, in: state)
    for top in climbs(at: x, y, in: state)
    where standsAsAPeak(top, in: state) && floor - top.row >= minimum && standsOverTheLine(top, in: state) {
      return pick(top, in: state)
    }
    return .none
  }

  /// `rule`'s Minimum height in the graph's rows: its decibels at the labels' scale, or a grid division as 10 dB
  /// before they're read. 2 at least.
  static func minimumRows(_ rule: PeakRule, in state: State) -> Int {
    if let scale = state.scale, scale.perRow != 0 { return max(2, Int((rule.minimum / abs(scale.perRow)).rounded())) }
    let division = state.graph.gridRows.count > 1 ? state.graph.gridRows[1] - state.graph.gridRows[0] : 10
    return max(2, Int((rule.minimum / 10 * Double(division)).rounded()))
  }

  /// Whether `top` stands at least 2 rows over the deeper of the valleys either side, as `peaks(in:)` reckons them.
  static func standsAsAPeak(_ top: Top, in state: State) -> Bool {
    let (i, row) = (top.column - state.graph.left, top.row)
    guard i >= 0, i < state.rows.count else { return false }
    var left = row
    var j = i - 1
    while j >= 0 {
      if let r = state.rows[j] {
        if r < row { break }
        left = max(left, r)
      }
      j -= 1
    }
    var right = row
    j = i + 1
    while j < state.rows.count {
      if let r = state.rows[j] {
        if r < row { break }
        right = max(right, r)
      }
      j += 1
    }
    return max(left, right) - row >= 2
  }

  /// `top` to be labelled, or `.labelled` when its peak has a label already.
  private static func pick(_ top: Top, in state: State) -> HandPick {
    let graph = state.graph
    let top = Top(column: top.column, row: top.row)
    if state.peaks.contains(where: { samePeak(Top(column: $0.column, row: $0.row), top, in: state) }) {
      return .labelled
    }
    if let scale = state.scale, scale.perRow != 0 {
      let megahertz = { (column: Int) in Int((Double(scale.frequency(column: column, of: graph)) / 1e6).rounded()) }
      let decibels = { (row: Int) in Int(scale.level(atRow: Double(row)).rounded()) }
      if state.peaks.contains(where: {
        megahertz($0.column) == megahertz(top.column) && decibels($0.row) == decibels(top.row)
      }) {
        return .labelled
      }
    }
    return .top(top)
  }

  /// A ⌘-click on the held line at the screen's pixel `x`, `y`: the top there labelled (`handPick`), kept while its
  /// peak is held, on top of the peak count. What it picked, or why it didn't. `plain`: a plain click, which labels only
  /// what `plainPick` takes (a label added by hand is taken away as by a ⌘-click).
  @discardableResult
  public func label(at x: Int, _ y: Int, plain: Bool = false) -> HandPick {
    let (pick, state) = lock.locked { () -> (HandPick, State?) in
      guard var state = current, apartSince == nil else { return (.none, nil) }
      let decided = decision(at: x, y, plain: plain, in: state)
      if let i = decided.remove { return (.removed(removeByHand(at: i, in: &state)), state) }
      let pick = decided.pick
      guard case .top(let top) = pick else { return (pick, nil) }
      let stood = Self.standing(of: top, in: state)
      hand.append(Top(column: top.column, row: top.row, placed: top.column, standing: stood))
      state.peaks = number(
        Self.adding(hand, to: state.peaks.filter { !$0.byHand }, in: state),
        width: state.graph.right - state.graph.left)
      current = state
      return (pick, state)
    }
    switch pick {
    case .top(let top): note("Labelled by hand at column \(top.column), row \(top.row)")
    case .removed(let top): note("The label added by hand at column \(top.column), row \(top.row) taken away")
    case .none, .labelled, .underLine: break
    }
    if let state { onChange?(state, nil) }
    return pick
  }

  /// Whether a click at the screen's pixel `x`, `y` would add a label by hand or take one away (`plain`: a plain
  /// click's, else a ⌘-click's), changing nothing: the same decision `label(at:_:plain:)` acts on, for the pointer to
  /// show what a click will do.
  public func wouldLabel(at x: Int, _ y: Int, plain: Bool) -> Bool {
    lock.locked {
      guard let state = current, apartSince == nil else { return false }
      let decided = decision(at: x, y, plain: plain, in: state)
      if decided.remove != nil { return true }
      if case .top = decided.pick { return true }
      return false
    }
  }

  /// What a click at `x`, `y` does: on a label added by hand (its peak, or its box, which the window clicks as its
  /// peak), takes it away (`remove`: its place in `hand`); else what it picks. Under the lock.
  private func decision(at x: Int, _ y: Int, plain: Bool, in state: State) -> (remove: Int?, pick: HandPick) {
    for top in Self.climbs(at: x, y, in: state) {
      if let i = handIndex(near: top, in: state) { return (i, .none) }
    }
    return (nil, plain ? Self.plainPick(at: x, y, in: state, rule: labelRule) : Self.handPick(at: x, y, in: state))
  }

  /// Where in `hand` the label added by hand on `top`'s peak is: a column or two off, or on the same peak.
  private func handIndex(near top: Top, in state: State) -> Int? {
    hand.firstIndex { abs($0.column - top.column) <= 2 || Self.samePeak($0, top, in: state) }
  }

  /// The label added by hand at `i` in `hand` taken out, with `state`'s peaks as the rule picks them and the labels by
  /// hand left, made `current`: the one taken out. Under the lock.
  private func removeByHand(at i: Int, in state: inout State) -> Top {
    let gone = hand.remove(at: i)
    let rule = picked(in: state)
    state.peaks = number(Self.adding(hand, to: rule, in: state), rule: rule, width: state.graph.right - state.graph.left)
    current = state
    return gone
  }

  /// A label added by hand that another hold took away at the screen's column `column` (the window's, a ⌘-click on
  /// it, as a recording noted it): taken away here too, as its states have it from now on.
  public func dismissByHand(near column: Int) {
    let state = lock.locked { () -> State? in
      guard var state = current else {
        hand.removeAll { abs($0.column - column) <= 2 }
        return nil
      }
      let i = column - state.graph.left
      let row = i >= 0 && i < state.rows.count ? state.rows[i] ?? 0 : 0
      guard let found = handIndex(near: Top(column: column, row: row), in: state) else { return nil }
      _ = removeByHand(at: found, in: &state)
      return state
    }
    if let state { onChange?(state, nil) }
  }

  /// Tops labelled by hand where another hold had them (the window's, as a recording noted it): labelled here too
  /// when they aren't yet, and kept while this hold holds their peaks.
  public func keepByHand(_ peaks: [Peak]) {
    lock.locked {
      for peak in peaks where peak.byHand {
        // The same top (a column or two off as each hold found it), not a peak beside it.
        guard !hand.contains(where: { abs($0.column - peak.column) <= 2 }) else { continue }
        hand.append(Top(column: peak.column, row: peak.row))
      }
    }
  }

  /// Where the analyzer's menu begins, its buttons down the screen's right side (80 pixels of the tinySA Ultra's 480),
  /// a little to the left for their edges.
  public static func menuLeft(_ screen: Snapshot) -> Int { menuLeft(width: screen.width) }
  public static func menuLeft(width: Int) -> Int { width - width / 6 - 6 }

  /// The tinySA's menu's left edge, exactly: its buttons are 80 pixels wide down the screen's right edge on every
  /// model (the firmware's MENU_BUTTON_WIDTH), and the graph is drawn up to them. The hold is drawn up to here and
  /// no further (`ScreenState.peaksWidth`). The trace is read a little short of it (`menuLeft`), clear of the
  /// buttons' edges.
  public static func menuEdge(_ screen: Snapshot) -> Int { menuEdge(width: screen.width) }
  public static func menuEdge(width: Int) -> Int { max(0, width - 80) }

  private func readLabelsIfNeeded() {
    guard readsLabels else { return }
    guard let job = lock.locked({ takeJob(orLatest: false) }) else { return }
    let read = readScale
    readingQueue.async { [weak self] in
      let scale = read(job.graph, job.screen)
      guard let self else { return }
      if let changed = self.lock.locked({ self.finishRead(job, scale) }) { self.onChange?(changed, nil) }
      self.readLabelsIfNeeded()
    }
  }

  /// The state with the screen's labels read, for an answer that can't wait for more frames (`tinysa-screen peaks`,
  /// its seconds up): a read under way is waited for, however long it takes, and labels still unread are read once
  /// more, here, from the latest frame, when no read has had it, and again while the labels keep changing under the
  /// reads, until `deadline`. The first read by a program after a macOS update takes most of a minute, minutes on a
  /// busy Mac (the Mac's text recognition prepares itself for the program, once): up to 1.7 a read past the deadline
  /// was given up, and the peaks came without frequencies or levels. Also whether the labels were read but kept
  /// changing (zero span's time, say), or a read was still under way when `cancelled` said to stop.
  public func labelsRead(by deadline: Date, cancelled: () -> Bool = { false }) -> (state: State?, stillReading: Bool) {
    var tries = 0
    var movedOn = false
    // Past the deadline, the read under way then (its frame's number) is waited for, not reads begun after it: labels
    // that change every sweep keep the background reading for ever.
    var lastWaited: Int?
    while true {
      let (state, job, waiting) = lock.locked { () -> (State?, Frame?, Bool) in
        guard let current, current.scale == nil else { return (current, nil, false) }
        let past = Date() >= deadline
        let job = tries == 0 || !past ? takeJob(orLatest: true) : nil
        if past, job == nil, reading {
          if lastWaited == nil { lastWaited = tried }
          return (current, nil, tried == lastWaited)
        }
        return (current, job, reading)
      }
      if let job {
        tries += 1
        let scale = readScale(job.graph, job.screen)
        movedOn = scale != nil  // read, but for labels no longer shown
        if let changed = lock.locked({ finishRead(job, scale) }) { onChange?(changed, nil) }
        continue
      }
      guard waiting else {
        let unread = state?.scale == nil
        return (state, unread && (movedOn || lastWaited != nil))
      }
      if cancelled() { return (state, true) }
      Thread.sleep(forTimeInterval: 0.05)
    }
  }

  /// The frame whose labels to read next, taken (one read at a time): the one waiting for it, or with `orLatest` the
  /// latest frame when no read has had it. Under the lock.
  private func takeJob(orLatest: Bool) -> Frame? {
    guard !reading, !timeAxis, let job = unread ?? (orLatest && (latest?.number ?? 0) > tried ? latest : nil) else {
      return nil
    }
    reading = true
    unread = nil
    tried = max(tried, job.number)
    return job
  }

  /// A read done: its span and levels kept for its labels, and given to what's held when they're still the labels
  /// shown (the new state, to tell). Under the lock.
  private func finishRead(_ job: Frame, _ scale: GraphScale?) -> State? {
    reading = false
    guard let scale else {
      note("The labels couldn't be read (a menu over them, say): read again later")
      return nil  // unreadable: no readouts until they're back
    }
    if scales.count > 32 { scales.removeAll() }
    scales[job.print] = scale
    eager = false
    retry = (Date.distantPast, 2)  // labels read: the next change is read at once
    if LabelCache.enabled { LabelCache.shared.store(scale, for: job.print) }  // for later processes too
    // Labels that changed again meanwhile are read next.
    guard var state = current, state.graph == job.graph, job.print == labels else { return nil }
    settle(scale, at: Date(), graph: job.graph)
    let held = Self.highest(buckets, count: state.rows.count)
    (state.rows, state.times, state.lastReached) = (held.rows, held.times, lastReached(held.last))
    state.since = heldSince ?? state.since
    state.scale = scale
    let rule = picked(in: state)
    state.peaks = number(byHand(rule, in: state), rule: rule, width: job.graph.right - job.graph.left, at: Date())
    current = state
    return state
  }

  /// The place in the graph, at its left or right side (clear of the level labels), where a box of `size` covers
  /// the least the analyzer has drawn (grid aside), and none of the peaks' `tops` with the number over each, if it can;
  /// the highest of equals. The box stays where it was (`staying`) unless the new place is clearly emptier, so it
  /// doesn't jump about from sweep to sweep.
  static func quietSpot(
    _ screen: Snapshot, graph: Graph, size: (width: Int, height: Int), tops: [(x: Int, y: Int)] = [],
    staying: (x: Int, y: Int)? = nil
  ) -> (x: Int, y: Int) {
    func ink(_ x: Int, _ y: Int, under limit: Int = .max) -> Int {
      // A top covered counts as more than all a box covers of the traces.
      var ink = 2000 * tops.filter {
        $0.x + 8 > x && $0.x - 8 < x + size.width && $0.y + 4 > y && $0.y - 20 < y + size.height
      }.count
      for row in y..<min(y + size.height, screen.height) {
        for column in x..<min(x + size.width, screen.width) {
          let pixel = screen.pixels[row * screen.width + column]
          let (r, g, b) = Snapshot.rgb(pixel)
          if r | g | b > 0x20, !Graph.isGrid(pixel) { ink += 1 }
        }
        if ink >= limit { break }
      }
      return ink
    }
    let xs = [graph.left + 4, graph.right - 36 - size.width]
    var best = (x: xs[1], y: graph.top + 2)
    var least = Int.max
    for y in stride(from: graph.top + 2, through: max(graph.top + 2, graph.bottom - size.height - 2), by: 4) {
      for x in xs where x >= 0 && x + size.width <= screen.width {
        let covered = ink(x, y, under: least)
        if covered < least {
          least = covered
          best = (x, y)
        }
      }
    }
    guard least != .max else {
      return (max(0, min(xs[0], screen.width - 1)), max(0, min(graph.top + 2, screen.height - 1)))  // no room
    }
    if let staying {
      let x = staying.x > graph.left + 4 ? xs[1] : xs[0]  // at the same side, whatever its size was
      if x >= 0, x + size.width <= screen.width, ink(x, staying.y) <= least * 3 / 2 + 20 { return (x, staying.y) }
    }
    return best
  }

  /// `state` with its peaks picked again by `rule`, at most `count`: those still picked keep their numbers (as a hold
  /// numbers them), a new one takes the lowest number free.
  public static func picked(_ state: State, count: Int, rule: PeakRule) -> State {
    var state = state
    state.threshold = thresholdRow(in: state, rule: rule)
    let hand = state.peaks.filter(\.byHand).map { Top(column: $0.column, row: $0.row) }
    let found = adding(hand, to: peaks(in: state, count: count, rule: rule), in: state)
    let numbers = numbers(
      for: found.map(\.column), keeping: state.peaks.map { ($0.number, $0.column) },
      width: state.graph.right - state.graph.left)
    state.peaks = found.indices.map { k in
      var peak = found[k]
      peak.number = numbers[k]
      return peak
    }
    return state
  }

  /// The held trace's other peaks, those without labels (a few columns clear of those with): tops that a label beside its
  /// own peak mustn't seem to belong to. Every top 6 dB over the floor and its valleys, the ones the rising bar left
  /// unlabelled among them (`PeakRule.allTops`). It stays at 6 dB whatever Settings' minimum height: a higher minimum
  /// labels fewer tops, but those it leaves unlabelled still look like peaks, and a label beside them still mustn't
  /// seem to be theirs.
  public static func unlabelled(in state: State) -> [Peak] {
    let labelled = state.peaks.map(\.column)
    return peaks(in: state, count: state.rows.count, rule: .allTops).filter { peak in
      !labelled.contains { abs($0 - peak.column) <= 3 }
    }
  }

  /// A sweep's tops, as `peaks(in:)` finds them on the held trace, of the sweep's own rows: every top standing the
  /// rule's Minimum height, however it compares with the strong ones, by column.
  static func liveTops(_ rows: [Int?], graph: Graph, scale: GraphScale?, rule: PeakRule) -> [Int] {
    let live = State(graph: graph, rows: rows, scale: scale, peaks: [], since: .distantPast, window: nil)
    return peaks(in: live, count: rows.count, rule: PeakRule(minimumHeight: rule.minimumHeight, relativeHeight: 0))
      .map(\.column)
  }

  /// The highest peaks of the held trace: each the highest point between the higher ground on either side, standing at
  /// least the rule's minimum height (6 dB) above the lower of the two valleys around it and above the held noise (the
  /// trace's median, the floor), and the rule's relative height of the way up to the strong peaks (`PeakRule`), highest
  /// first. Before the labels are read, 10 dB is taken as a grid division (the usual).
  /// The held line's floor: the middle of its rows (most of a span is the floor, whatever stands in it). Nil with
  /// nothing held.
  public static func floorRow(in state: State) -> Int? {
    let seen = state.rows.compactMap { $0 }.sorted()
    return seen.isEmpty ? nil : seen[seen.count / 2]
  }

  /// The row of the level a top must reach to be a peak by `rule`: its Minimum height over the held line's floor
  /// (`floorRow`), no higher than the graph's top. The same floor and height `peaks(in:)` judges by. One level across
  /// the span, as the rule's floor is.
  public static func thresholdRow(in state: State, rule: PeakRule) -> Int? {
    guard flatLine else { return nil }
    let minimum = minimumRows(rule, in: state)
    return noiseRow(in: state, minimum: minimum).map { max($0 - minimum, state.graph.top) }
  }

  /// The floor a peak must stand its Minimum height over: the held line's (`floorRow`), its held noise. Where the hold
  /// has filled most of the span, as an RFID reader's inventory does hopping over every channel of its band, the held
  /// line's middle was the signals' own level, no top stood over it, and every peak went while the held line still
  /// showed them (1.8.0 build 893: 0 of 20 peaks from 108 s into an inventory, at a 300 s hold). So once the floor has
  /// risen, its middle `floorRisen` dB or more over the live trace's (the floor the hold started from), it goes no
  /// higher than halfway, in dB, from the graph's bottom line to the held line's highest level: a band filled at any
  /// level keeps its peaks, and a quiet band's held noise, a few dB over the live, keeps its floor, so noise gets no
  /// labels. A state with no live trace (one made elsewhere) goes no higher than the graph's middle, as up to 1.8.0
  /// build 896. `minimum`: the rule's Minimum height in rows, for `whyLeft`.
  static func noiseRow(in state: State, minimum: Int = 0) -> Int? {
    guard let held = floorRow(in: state) else { return nil }
    let live = state.liveRows.compactMap { $0 }.sorted()
    guard !live.isEmpty else { return max(held, (state.graph.top + state.graph.bottom) / 2) }
    // Decibels a row: the labels' scale, else 10 a division of the graph's 10.
    let perRow = state.scale.map { abs($0.perRow) } ?? 100 / Double(max(1, state.graph.bottom - state.graph.top))
    guard Double(live[live.count / 2] - held) * perRow >= floorRisen,
      let highest = state.rows.compactMap({ $0 }).min()
    else { return held }
    return max(held, (highest + state.graph.bottom) / 2)
  }

  /// How far, in dB, the held line's middle stands over the live trace's once the floor has risen (`noiseRow`). Held
  /// noise stands 4 to 6 dB over the live, and a band an RFID reader's inventory fills 70 dB and more, on a tinySA
  /// Ultra+ at 300 kHz RBW.
  static let floorRisen: Double = 15

  /// Why each of the peaks `before` isn't among those `now` (one within a few columns of it), in words: no top there
  /// any more, under the floor, valleys too shallow, under the bar the strong ones set, past the Number of peaks, or
  /// shown as one with another. By number.
  static func whyLeft(_ before: [Peak], now: [Peak], in state: State, rule: PeakRule, count: Int) -> [Int: String] {
    let near = max(3, (state.graph.right - state.graph.left) / 50)
    let gone = before.filter { old in !now.contains { abs($0.column - old.column) <= near } && !old.byHand }
    guard !gone.isEmpty else { return [:] }
    let minimum = minimumRows(rule, in: state)
    guard let noise = noiseRow(in: state, minimum: minimum) else { return [:] }
    let perRow = state.scale.map { abs($0.perRow) } ?? 10 / Double(max(1, minimum))
    func dB(_ rows: Int) -> String { String(format: "%.0f dB", Double(rows) * perRow) }
    let all = peaks(in: state, count: state.rows.count, rule: PeakRule(minimumHeight: rule.minimumHeight, relativeHeight: 0))
    var why: [Int: String] = [:]
    for old in gone {
      let i = old.column - state.graph.left
      guard i >= 0, i < state.rows.count else {
        why[old.number] = "its column is off the graph"
        continue
      }
      // The held line's top within a few columns, and how it stands.
      let lo = max(0, i - near)
      let hi = min(state.rows.count - 1, i + near)
      guard let top = (lo...hi).compactMap({ k in state.rows[k].map { (k, $0) } }).min(by: { $0.1 < $1.1 }) else {
        why[old.number] = "nothing held there"
        continue
      }
      if noise - top.1 < minimum {
        why[old.number] = "under the floor: \(dB(noise - top.1)) over it, \(dB(minimum)) needed"
      } else if let found = all.first(where: { abs($0.column - (state.graph.left + top.0)) <= near }) {
        let height = noise - found.row
        let bar = rule.bar(over: all.map { Double(noise - $0.row) }.sorted(by: >))
        let higher = all.filter { $0.row < found.row }.count
        if Double(height) < bar {
          why[old.number] = "under the bar the strong peaks set: \(dB(height)) over the floor"
        } else if higher >= count {
          why[old.number] = "past the \(count) peaks: \(higher) higher ones"
        } else {
          why[old.number] = "shown as one with a peak beside it"
        }
      } else {
        why[old.number] = "its valleys under \(dB(minimum)) deep"
      }
    }
    return why
  }

  /// Settings › Peaks › Line at peak minimum: the held line drawn flat 1 dB below the threshold where nothing reaches
  /// a peak's height (`flatRow`), and custom labels only on a top at the threshold or over it. Off (the default), the line follows the held
  /// levels as an analyzer's max hold does, and a custom label goes on any top that stands as a peak, as up to 1.7.
  /// Read as each line is drawn, so the window, GIFs and programs' pictures follow it at once.
  nonisolated(unsafe) public static var flatLine = false

  /// How strong the line's flat part is drawn, with the setting on: what isn't a peak, faint, and what rises out of it
  /// at full strength, so what punches through stands out. The line's colour at 45%, which still
  /// reads on the analyzer's black and over its yellow and green traces.
  public static let flatOpacity = 0.45

  /// The rows the line rises above its flat part, as drawn (`lineRows`): each segment from one column to the next
  /// that has an end at the threshold or above, over the flat part, drawn at full strength over the faint line. Nil
  /// without the flat line. `rows`: the line as drawn, if not `state`'s own (the peaks of labels leaving kept in it:
  /// `line(_:keeping:)`).
  public static func risen(_ state: State, rows: [Int?]? = nil) -> [Bool]? {
    guard flatLine, let threshold = state.threshold else { return nil }
    let rows = rows ?? lineRows(of: state)
    let flat = flatRow(threshold, in: state)
    return rows.indices.map { i in
      let here = rows[i].map { $0 < flat } ?? false
      let before = i > 0 ? rows[i - 1].map { $0 < flat } ?? false : false
      return here || before
    }
  }

  /// The row the line's flat part is drawn on: `lineGap` under the threshold, so every peak, even one that only
  /// just reaches a peak's height, rises out of the line, and what's at the line is no peak. Drawn at the threshold
  /// itself, a peak that only just reached it was labelled with nothing to see under its label: "923 MHz −68 dBm"
  /// over a flat line (1.8.0 build 1028, a tinySA Ultra+ ZS406 on v1.4-345).
  static func flatRow(_ threshold: Int, in state: State) -> Int {
    max(threshold, min(threshold + gapRows(in: state), state.graph.bottom))
  }

  /// How far, in dB, the line's flat part is drawn under a peak's level (`flatRow`).
  static let lineGap = 1.0

  /// `lineGap` in the graph's rows, rounded up so it's never less, and a row at least: 3 rows at 10 dB a division of
  /// 24 rows (1.25 dB), 2 at 20 dB (1.67 dB). At the labels' scale, or a grid division as 10 dB before they're read,
  /// as `minimumRows` reckons the rule's height.
  static func gapRows(in state: State) -> Int {
    let perRow: Double
    if let scale = state.scale, scale.perRow != 0 {
      perRow = abs(scale.perRow)
    } else {
      let division = state.graph.gridRows.count > 1 ? state.graph.gridRows[1] - state.graph.gridRows[0] : 10
      perRow = 10 / Double(max(1, division))
    }
    // A hair under a whole row counts as that row: 1 dB at 0.5 dB a row is 2 rows, not 3.
    return max(1, Int((lineGap / perRow - 1e-9).rounded(.up)))
  }

  /// `state`'s held line as it's drawn (`State.lineRows`).
  static func lineRows(of state: State) -> [Int?] {
    guard flatLine, let threshold = state.threshold else { return state.rows }
    // Flat 1 dB under the threshold (`flatRow`), what rises above it as it is. Nothing cuts into it: a labelled peak
    // that barely reaches it shows at full strength over the faint flat part (`risen`), and one under it has let go of
    // its label (`handTops`). Drawn from valley to valley around such a peak, the line dived into the noise, a V 18
    // rows deep on a tinySA Ultra+ (1.8.0, custom labels at -66 dBm).
    let flat = flatRow(threshold, in: state)
    return state.rows.map { row in row.map { min($0, flat) } }
  }

  /// A labelled peak this many rows over the threshold or fewer has the held line drawn around it (`lineRows`):
  /// about a decibel, under which a top is no more than a ripple on the flat line.
  static let barelyOver = 3

  /// Whether `top` is at or above the threshold line, so a peak a custom label may go on. Any top before a rule
  /// has judged the state.
  static func standsOverTheLine(_ top: Top, in state: State) -> Bool {
    guard flatLine else { return true }
    return state.threshold.map { top.row <= $0 } ?? true
  }

  /// Whether a column is at the tinySA's own signal at 0 Hz, its local oscillator showing through on a span from 0 Hz:
  /// within three columns of 0 Hz, about an RBW at a span's usual resolution, or on its skirt (`zeroSkirt`). Every
  /// analyzer shows it, and it isn't a signal: it stood as "0 kHz, +30 dBm", clipped at the graph's top, on a span from
  /// 0 Hz (1.8.0).
  public static func atZeroSpur(_ column: Int, scale: GraphScale, graph: Graph, skirt: Int = -1) -> Bool {
    let perColumn = Double(scale.stop - scale.start) / GraphScale.columns(graph)
    return Double(scale.frequency(column: column, of: graph)) <= 3 * perColumn || column - graph.left <= skirt
  }

  /// The last column (from the graph's left) of the 0 Hz signal's skirt, on a span from 0 Hz: the stretch from 0 Hz
  /// where the trace stays above its floor, up to where it first comes down to it. The skirt widens with the RBW and
  /// narrows with the span, so no count of columns fits: a shoulder on it stood as a peak, "338 kHz −34 dBm", in
  /// CHANNEL POWER on 0–15 MHz (tinySA Ultra+ ZS406, v1.4-345: 1.8.0, modes frame E8). A signal that near 0 Hz can't be
  /// told from it on a tinySA anyway. −1 for a span that doesn't start within three columns of 0 Hz.
  public static func zeroSkirt(_ rows: [Int?], floor: Int, scale: GraphScale, graph: Graph) -> Int {
    let perColumn = Double(scale.stop - scale.start) / GraphScale.columns(graph)
    guard Double(scale.start) <= 3 * perColumn else { return -1 }
    var last = -1
    for i in rows.indices {
      guard let row = rows[i] else { continue }
      if row >= floor { break }
      last = i
    }
    return last
  }

  /// `keeping`: the peaks held before, which stay at the count unless another is clearly stronger (`keptBy`).
  public static func peaks(in state: State, count: Int, rule: PeakRule = .standard, keeping: [Peak] = []) -> [Peak] {
    let rows = state.rows
    guard count > 0, !rows.isEmpty else { return [] }
    let minimum = minimumRows(rule, in: state)
    guard let noise = noiseRow(in: state, minimum: minimum) else { return [] }
    let skirt = state.scale.map { zeroSkirt(rows, floor: noise, scale: $0, graph: state.graph) } ?? -1
    var found: [Peak] = []
    for i in rows.indices {
      guard let row = rows[i] else { continue }
      // The first of a flat top only, and only a top: no higher (smaller) row next to it.
      if i > 0, let left = rows[i - 1], left <= row { continue }
      if i + 1 < rows.count, let right = rows[i + 1], right < row { continue }
      // The valleys: the lowest point on each side before higher ground. A side that reaches the graph's edge without
      // higher ground doesn't hold the peak down (a peak at the edge has nothing on that side).
      var leftValley = row
      var leftOpen = true
      var j = i - 1
      while j >= 0 {
        if let r = rows[j] {
          if r < row {
            leftOpen = false
            break
          }
          leftValley = max(leftValley, r)
        }
        j -= 1
      }
      var rightValley = row
      var rightOpen = true
      j = i + 1
      while j < rows.count {
        if let r = rows[j] {
          if r < row {
            rightOpen = false
            break
          }
          rightValley = max(rightValley, r)
        }
        j += 1
      }
      let base =
        leftOpen && rightOpen
        ? max(leftValley, rightValley) : leftOpen ? rightValley : rightOpen ? leftValley : min(leftValley, rightValley)
      guard base - row >= minimum, noise - row >= minimum else { continue }
      let column = state.graph.left + i
      if let scale = state.scale, Self.atZeroSpur(column, scale: scale, graph: state.graph, skirt: skirt) { continue }
      var peak = Peak(column: column, row: row, time: i < state.times.count ? state.times[i] : nil)
      if let scale = state.scale {
        peak.frequency = scale.frequency(column: column, of: state.graph)
        peak.level = scale.level(atRow: Double(row))
      }
      found.append(peak)
    }
    // The bar rises with the strong peaks: their heights over the floor in rows (the levels' scale is the same for
    // all, so a share of rows is a share of decibels). It's worked out over the tops as found, before those a label
    // would show alike are joined, as `LevelHold.peaks` works it out over the levels' tops: the same bar from the
    // pixels as from the levels, and the same before the labels are read (when nothing is joined) as after.
    let bar = rule.bar(over: found.map { Double(noise - $0.row) }.sorted(by: >))
    let merged = together(found, in: state).sorted { $0.row < $1.row }
    let eligible = merged.filter { Double(noise - $0.row) >= bar }
    guard !keeping.isEmpty, eligible.count > count else { return Array(eligible.prefix(count)) }
    // At the count, one held before stays unless another is stronger by `keptBy`: the same level, or a decibel more on
    // a busy band, traded labels at every sweep (1.8.0 build 944: 23 swaps a minute on an RFID inventory).
    let near = max(3, (state.graph.right - state.graph.left) / 50)
    func held(_ peak: Peak) -> Bool { keeping.contains { abs($0.column - peak.column) <= near } }
    func level(_ peak: Peak) -> Double {
      peak.level ?? state.scale.map { $0.level(atRow: Double(peak.row)) } ?? -Double(peak.row)
    }
    var chosen = Array(eligible.prefix(count))
    for kept in eligible.dropFirst(count) where held(kept) {
      guard
        let k = chosen.indices.filter({ !held(chosen[$0]) }).min(by: { level(chosen[$0]) < level(chosen[$1]) }),
        level(chosen[k]) - level(kept) < keptBy
      else { continue }
      chosen[k] = kept
    }
    return chosen.sorted { $0.row < $1.row }
  }

  /// Whether peaks held stay at the count (`keptBy`): off only for a replay's comparison (LABELS_NO_KEEP).
  nonisolated(unsafe) static var keepsAtCount = ProcessInfo.processInfo.environment["LABELS_NO_KEEP"] == nil
  /// How much stronger, in decibels, a peak must be to take the place of one held at the peak count (`peaks`).
  static let keptBy = 1.0

  /// Peaks a label would show alike, at the same megahertz and decibels, as one: a signal's two tips, or a signal that
  /// went on, spiking or drifting a column or two. It's at their middle, at the highest one's level, and from when the
  /// signal first showed there: the earliest time of the columns at that megahertz that reach that level. Peaks are
  /// left as they are until the labels are read.
  static func together(_ peaks: [Peak], in state: State) -> [Peak] {
    guard let scale = state.scale, scale.perRow != 0 else { return peaks }
    let graph = state.graph
    // As a label writes them (`Peak.label`): its frequency to three figures and its level to the decibel, rounded as
    // the words are. Rounded otherwise, 2.50 dBm grouped as 3 while both labels read "2 dBm", and one signal showed
    // two labels "915 MHz 2 dBm" (1.8.0, an RFID inventory).
    func megahertz(_ column: Int) -> String { labelFrequency(scale.frequency(column: column, of: graph)) }
    func decibels(_ row: Int) -> String { levelNumber(scale.level(atRow: Double(row)), resolution: 1) }
    var groups: [(megahertz: String, decibels: String, peaks: [Peak])] = []
    for peak in peaks {
      let mhz = peak.frequency.map(labelFrequency) ?? megahertz(peak.column)
      let db = peak.level.map { levelNumber($0, resolution: 1) } ?? decibels(peak.row)
      if let i = groups.firstIndex(where: { $0.megahertz == mhz && $0.decibels == db }) {
        groups[i].peaks.append(peak)
      } else {
        groups.append((mhz, db, [peak]))
      }
    }
    return groups.map { group in
      guard var peak = group.peaks.min(by: { $0.row < $1.row }) else { return group.peaks[0] }
      // A label added by hand stays one, joined with the rule's.
      if group.peaks.contains(where: \.byHand) { peak.byHand = true }
      let columns = group.peaks.map(\.column)
      let (low, high) = (columns.min() ?? peak.column, columns.max() ?? peak.column)
      if group.peaks.count > 1 {
        peak.column = (low + high) / 2
        peak.frequency = scale.frequency(column: peak.column, of: graph)
        // The highest tip nearest the middle: an arrow points at it, never at the valley between the tips (1.8.0: arrows
        // ended on empty space between a signal's humps).
        let tip = group.peaks.min { ($0.row, abs($0.column - peak.column)) < ($1.row, abs($1.column - peak.column)) }
        if let tip, tip.column != peak.column { peak.tip = tip.column }
      }
      // The columns at this megahertz, around the tips: those whose held level reads as this one's came in when.
      var first = low
      while first - 1 >= graph.left, megahertz(first - 1) == group.megahertz { first -= 1 }
      var last = high
      while last + 1 < graph.right, megahertz(last + 1) == group.megahertz { last += 1 }
      var earliest = group.peaks.compactMap(\.time).min()
      for column in first...last {
        let i = column - graph.left
        guard i >= 0, i < state.rows.count, i < state.times.count, let row = state.rows[i],
          decibels(row) == group.decibels, let time = state.times[i]
        else { continue }
        earliest = min(earliest ?? time, time)
      }
      peak.time = earliest
      return peak
    }
  }
}

/// How a hold that lets each level go after `window` seconds keeps its levels: in a bucket for each second, or for a
/// long period in a bucket for each stretch of seconds, so that it has 600 at most. A day's hold has buckets of 144
/// seconds, a few megabytes, where a bucket a second took more than a gigabyte for the screen's hold and each sweep
/// went through all 86,400. A level is let go up to a bucket's seconds before its period is over: 2.4 minutes of a
/// day's.
enum HoldBuckets {
  static let most = 600

  /// The seconds a bucket covers: one up to 10 minutes; longer for a longer period (a non-number as one second, any
  /// period beyond 10^9 seconds as that).
  static func seconds(window: TimeInterval) -> Int {
    guard !window.isNaN else { return 1 }
    return max(1, Int((min(window, 1e9) / Double(most)).rounded(.up)))
  }

  /// The bucket of a level that came in at `time`: the first second of its bucket's stretch.
  static func key(_ time: Date, window: TimeInterval) -> Int {
    let second = Int(time.timeIntervalSinceReferenceDate.rounded(.down))
    let width = seconds(window: window)
    return second - ((second % width) + width) % width
  }
}
