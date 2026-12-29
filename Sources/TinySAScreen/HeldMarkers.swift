import Foundation
import TinySAKit
import os

/// Peaks › tinySA Markers while the markers hold their peaks on the tinySA's Trace 2 (Max Hold) and the window has the
/// tinySA over USB: the app puts them on the peaks Trace 2 holds, by the Labels' rule, and lets Trace 2's levels go
/// point by point as the Labels' would, so each peak stays its whole Peak hold time and only the markers' trace changes.
///
/// - A hold of its own runs on every picture in the background (the Labels' `PeakHold`), for the graph's labels, and a
///   model of Trace 2 beside it (`RollingHold`). The markers go on Trace 2's own peaks (`HeldPeaks`), by the Labels'
///   rule.
/// - On a queue of its own: Trace 2 read exactly (`sweep`, `calc 2`, `data 1`) when a point is due to go, after a write,
///   and now and then; the points due written (`trace 2 value`), each read and each batch of writes sent together with
///   a sweep's drawing (`Session.between`), so no sweep is cut. Then the markers set where they changed (`marker N
///   <Hz>`, the shell's own commands, between drawings: `MarkerPlacement`).
/// - Nothing is read or written while a program has a session open or holds the tinySA (it would cost a program reading
///   every sweep that sweep), nor while the app can't set the tinySA: the model goes on with the pictures, and what's
///   due is caught up after. As a program's session starts, and as the app lets go of the tinySA, the markers it has
///   on follow the peaks themselves again (`MarkerPlacement.letGo`).
///
/// What it does is logged in the category "markers" (subsystem io.github.tolgabalci.tinysa-screen).
final class HeldMarkers: @unchecked Sendable {
  /// What Settings says.
  struct Settings: Equatable {
    var window: TimeInterval?
    var count: Int
    var rule: PeakRule
    var order: PeakLog.Order
    /// The side list's order the other way round (its head clicked again): the markers after marker 1 follow it.
    var reversed = false
  }

  private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "markers")
  /// How often the queue looks at what's due.
  static let tick: TimeInterval = 0.5

  private let session: Session
  private let lock = NSLock()
  private let queue = DispatchQueue(label: "tinySA Markers' held trace", qos: .userInitiated)
  /// The Labels' hold, run in the background for the markers.
  private let hold = PeakHold()
  private var model = RollingHold()
  private var placement = MarkerPlacement()
  /// Trace 2's own peaks, numbered from one look to the next (`HeldPeaks`): what the markers go on.
  private var heldPeaks = HeldPeaks()
  /// The span the model's points are of, as the tinySA last said it.
  private var span: MarkerPlacement.Span?
  private var settings: Settings?
  private var running = false
  private var frames: UUID?
  private var timer: DispatchSourceTimer?
  /// The peaks the markers were last placed for (`signature`), and the settings then.
  private var placedFor: (signature: [Int], count: Int, order: PeakLog.Order, reversed: Bool)?
  /// Trace 2 read in another mode than Max Hold (a program or the person changed it): nothing written until it's back.
  private var otherMode: String?
  /// The app couldn't act as the queue last looked (a program's session open, say): the markers were handed back once
  /// they could be (`handedBack`), and the next placement sets every marker, whatever a program did to them.
  private var away = false
  private var handedBack = false
  /// Counts the times the session let go of the tinySA (`lettingGo`): a placement that went through after one (a
  /// feeder's borrow runs the jobs left) has its markers handed back at the next let-go.
  private var letGoes = 0
  /// The session's count of work that may have changed a setting as the latest read went (`Session.between`).
  private var readChanges: Int?
  /// When the markers were last placed: once a second at most.
  private var placedAt = Date.distantPast
  /// A placement on its way, and when the tinySA's markers were last listed (`marker`): a list asked before a
  /// placement went, or while one was on its way, doesn't tell a marker moved at the tinySA.
  private var placing = false
  private var listedAt = Date.distantPast
  /// When the list that last showed a marker turned off was asked for: one asked before it doesn't show it on again.
  private var offSeenAt = Date.distantPast
  /// While the markers may be where the tinySA put them as the app turned them on, on the highest tops there are, the
  /// noise's too, or on peaks just cleared: until the app places them (nil from then), or this time at most. And when it
  /// last placed them after that.
  private var placesBy: Date?
  private var placedAfterTracking = Date.distantPast
  /// How long the app's first placement is waited for: no longer where something keeps it from placing any.
  static let firstPlacement: TimeInterval = 10
  /// The same after Clear Peaks, whose Trace 2 is read afresh first: 8.8 s on a tinySA Ultra+ ZS406 on v1.4-345, at
  /// 0.9 s a sweep.
  static let placementAfterClear: TimeInterval = 30
  /// How often the markers are listed while the app places them: a marker moved at the tinySA (touch, its jog lever)
  /// is left where it was put within a few seconds.
  static let listEvery: TimeInterval = 3
  /// The first list since it started was said in the log.
  private var listSaid = false
  /// The tinySA the markers that may be on are on (`MarkerPlacement.mayBeOn`): handed back to it alone, never to
  /// another analyzer connected since (a NanoVNA would take `marker 1 tracking on` its own way).
  private var markersOn: Session.Analyzer?
  /// Whether the latest picture showed the graph: nothing is read or written while it doesn't (a menu, a keypad, the
  /// labels not read), as each read holds the session about a sweep and clicks through the tinySA's menus would wait.
  private var graphShown = false
  /// The tinySA's level unit as the latest read listed it (`trace`), and whether its levels can be written (decibels):
  /// in V, Vpp, W or RAW nothing is written and no marker placed, Trace 2 left to Max Hold.
  private var unit: String?
  private var unitListed = false
  private var unitWritable = false
  /// The pictures show another unit than the latest read listed (`unitIs`): measured on a tinySA Ultra+ ZS406, the
  /// model took dBµV levels for dBm and placed no marker for 41 s, until its next read. Until a read lists it, nothing
  /// is placed and the pictures' levels aren't taken.
  private var unitStale = false
  /// Counts `unitIs`: a read begun before the latest doesn't clear `unitStale`.
  private var unitChanges = 0
  /// Since when the pictures have shown the graph with labels that aren't read (a unit the window's peak hold doesn't
  /// read them in, say): a few seconds of it, and the markers follow the peaks themselves until they're read again.
  /// Counted in graph pictures one after another (menus, keypads and pictures marked as maybe stale count for
  /// neither): so many with the labels not read hand the markers back, so many with them read again place them again.
  private var labelsUnread = 0
  private var labelsRead = 0
  private var labelsHandedBack = false
  static let labelsUnreadPictures = 15
  static let labelsReadPictures = 5
  /// The session's count of work that may have changed a setting as the latest batch with a probe went: the read that
  /// judges the probe writes the point's level only while it's the same (a span set since would get the old span's
  /// level).
  private var probeSince: Int?
  /// The session's settings count each point still to put back (`model.outstanding`) was worked out at: a batch's
  /// writes and probe at the batch's, a read's put-backs at the read's. One goes back as the app lets go only while the
  /// count is still its own.
  private var returnSince: [Int: Int] = [:]
  /// The tinySA said it's paused at the latest read: it draws without measuring, so nothing is written or judged.
  private var analyzerPaused = false

  /// Trace 2 following the live trace as the latest read told (`RollingHold.following`), for the log.
  private var followingSaid = RollingHold.Following.unknown
  /// Counts the times Trace 2 started over (Clear Peaks, another span): writes worked out before one are dropped, as
  /// they'd put old levels into the trace started over.
  private var generation = 0
  /// For the log: points written, reads, and sweeps seen, since the last line about them.
  private var tally = (writes: 0, batches: 0, reads: 0, pictures: 0, since: Date())
  private var gapsSaid = 0

  /// Whether the app may work on the tinySA now (checked on the queue): over USB, no feeder, no program's session.
  var mayAct: @Sendable () -> Bool = { false }
  /// Whether the app may send the tinySA anything at all now (checked on the queue): no program holds it.
  var maySend: @Sendable () -> Bool = { false }
  /// Whether to wait (checked on the queue): nothing read, written or placed meanwhile, and nothing handed back. The
  /// set-up made as the tinySA is found, and the check at launch, go first.
  var waits: @Sendable () -> Bool = { false }
  /// The markers were set (on the main thread): the next pictures draw them as they are now.
  var placed: (@MainActor () -> Void)?
  /// The tinySA's list of its markers asked with a placement, and when (on the main thread): the side list shows them
  /// at once.
  var listedAfterPlacing: (@MainActor (_ reply: String, _ asked: Date) -> Void)?
  /// Trace 2 was read in another mode than Max Hold (a program's set-up, say), on the main thread: put back in Max Hold
  /// as Clear Peaks does, a minute apart at most.
  var notMaxHold: (@MainActor () -> Void)?
  private var putBackAt = Date.distantPast
  /// The tinySA left with a marker chosen once no marker is on (`ActiveMarker`).
  private let activeMarker: ActiveMarker

  /// Tells whether a menu may have started a measurement, whose markers are its own.
  private let measureWatch: MeasureWatch

  init(session: Session, activeMarker: ActiveMarker, measureWatch: MeasureWatch) {
    self.session = session
    self.activeMarker = activeMarker
    self.measureWatch = measureWatch
    hold.whiteHidesLive = true
  }

  private func locked<T>(_ body: () -> T) -> T {
    lock.lock()
    defer { lock.unlock() }
    return body()
  }

  /// The tinySA's level unit as the app knows it (`UnitWatch`): the background hold's levels start over and stand
  /// aside as the window's do.
  /// Another unit also makes the model's levels and the markers' places stale (`unitStale`): read again at once, which
  /// lists the unit, and nothing placed or taken from the pictures until then.
  func unitIs(_ unit: LevelUnit?) {
    hold.unit = unit
    locked {
      unitChanges += 1
      guard running else { return }
      unitStale = true
      placedFor = nil
    }
  }

  /// MEASURE on the tinySA, by its name, or off (nil), as the set-up or the screen's panel last told it: while a
  /// measurement runs its markers are its own, and the app places, moves and turns off none (`MarkerPlacement.measuring`).
  /// Back off, every marker is placed afresh. The side list goes on listing them at the tinySA's levels.
  func measurementIs(_ name: String?) {
    let changed = locked { () -> Bool in
      guard placement.measuring(name) else { return false }
      placedFor = nil
      return true
    }
    guard changed else { return }
    Self.log.notice(
      "\(name.map { "MEASURE \($0) is running: its markers are its own, none placed" } ?? "MEASURE is off: the markers are placed again", privacy: .public)")
  }

  /// Whether it runs: the markers chosen, holding their peaks on Trace 2, over USB.
  var isRunning: Bool { locked { running } }

  /// Whether pictures with no marker are expected: the app has placed the markers with none on (no peak to mark), or
  /// hasn't placed them yet (as it starts, a relaunch after it quit with none on). Not when the person turned the last
  /// one off: Peaks goes back to what it was then.
  var noneOn: Bool { locked { running && (placement.placed == nil || placement.noneOn && !placement.emptied) } }

  /// The markers the app last placed, and those the person pinned where the tinySA last listed them, by number and
  /// point, when the placement went and over what span (`KnownMarkers`, for a press on the graph): nil while it hasn't
  /// placed them, or what's on the tinySA isn't known.
  var placedMarkers: KnownMarkers.Known? {
    locked {
      guard running, let placed = placement.placed, let span else { return nil }
      var markers = placed.enumerated().compactMap { i, spot in
        spot.map { DragPickup.Listed(number: i + 1, index: $0.point) }
      }
      // The markers the person moved are on too, outside `placed`: where the tinySA's list last showed them.
      for (n, point) in placement.pinned.sorted(by: { $0.key < $1.key }) {
        if let point { markers.append(DragPickup.Listed(number: n, index: point)) }
      }
      return KnownMarkers.Known(
        markers: markers, at: placedAt, span: SweepRange(start: span.start, stop: span.stop, points: span.points))
    }
  }

  /// When each marker's level came in (by marker number): its peak's time as the app placed it on that peak.
  private var markerTimes: [Int: Date] = [:]

  /// The tinySA's markers the app has on now, and those the person pinned where the tinySA last listed them: number,
  /// frequency, level on the held trace and when it came in, for the side list. Nil while the app hasn't placed them
  /// (or what's on the tinySA isn't known), with the span's hertz between points.
  var readings: (markers: [PeakLog.MarkerReading], step: Double)? {
    locked {
      guard running, let placed = placement.placed, let span, model.held.count == span.points else { return nil }
      var markers: [PeakLog.MarkerReading] = []
      for (k, spot) in placed.enumerated() {
        guard let spot, spot.point >= 0, spot.point < model.held.count else { continue }
        markers.append(
          PeakLog.MarkerReading(
            number: k + 1, frequency: spot.frequency, level: model.held[spot.point],
            time: markerTimes[k + 1] ?? placedAt))
      }
      for (n, point) in placement.pinned.sorted(by: { $0.key < $1.key }) {
        guard let point, point >= 0, point < model.held.count else { continue }
        markers.append(
          PeakLog.MarkerReading(
            number: n, frequency: span.frequency(of: point), level: model.held[point],
            time: markerTimes[n] ?? placedAt))
      }
      let step = Double(span.stop - span.start) / Double(max(span.points - 1, 1))
      return (markers.sorted { $0.number < $1.number }, step)
    }
  }

  /// Whether the app is about to place the markers it has just turned on, or whose peaks were cleared. Until then the
  /// tinySA has them on its highest tops, noise where no signal stands: the side list got a row for each of eight, twice
  /// over (up to 1.9.0). Or on the peaks cleared, whose rows came back.
  var placesSoon: Bool {
    locked {
      running && placement.mayPlace
        && placesBy.map { Date() < $0 } ?? false
    }
  }

  /// Whether a list of the tinySA's markers asked for at `asked` is from since the app placed them.
  func listsPlaced(_ asked: Date?) -> Bool {
    locked { !running || !placement.mayPlace || (asked ?? .distantPast) >= placedAfterTracking }
  }

  /// Started (on the main thread), with Settings as they are, or its settings followed while it runs.
  @MainActor func run(_ settings: Settings) {
    let (start, changed) = locked { () -> (Bool, Settings?) in
      let start = !running
      running = true
      let before = self.settings
      self.settings = settings
      return (start, before == settings ? nil : before)
    }
    let count = min(max(settings.count, 1), AnalyzerMarkers.count)
    // Only a new hold time starts the hold over (`PeakHold.window` always does): the same settings followed again (a
    // status or another setting changing) leave it as it is.
    if start || (changed.map { $0.window != settings.window } ?? false) { hold.window = settings.window }
    hold.peakCount = count
    hold.rule = settings.rule
    if let changed, changed.window != settings.window {
      locked { model.hold(for: settings.window, at: Date()) }
      Self.log.notice(
        "Peak hold time now \(settings.window.map { "\(Int($0)) s" } ?? "until cleared", privacy: .public): Trace 2's levels each held that long from now")
    }
    guard start else { return }
    let analyzer = session.analyzer
    locked {
      model = RollingHold(window: settings.window)
      // The markers to hand back belong to the tinySA they're on, and so do those the person moved or turned off, with
      // the peaks they were on: another one connected now starts with none.
      let same = markersOn != nil && markersOn == analyzer
      let measurement = placement.measurement  // MEASURE as last told, whether it ran then or not
      placement = MarkerPlacement(
        handingBack: same ? placement.mayBeOn : [], pinned: same ? placement.pinned : [:],
        off: same ? placement.off : [:])
      if !same { heldPeaks.forget() }
      placement.measuring(measurement)
      placesBy = Date().addingTimeInterval(Self.firstPlacement)
      if !same { markersOn = nil }
      graphShown = false
      placedFor = nil
      span = nil
      otherMode = nil
      away = false
      handedBack = false
      readChanges = nil
      probeSince = nil
      returnSince = [:]
      listSaid = false
      followingSaid = .unknown
      tally = (0, 0, 0, 0, Date())
    }
    hold.reset()
    let hold = hold
    frames = session.onFrame { [weak self] snapshot, time in
      hold.add(snapshot, at: time)
      self?.seen(snapshot, at: time)
    }
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now() + Self.tick, repeating: Self.tick)
    timer.setEventHandler { [weak self] in self?.work() }
    timer.resume()
    self.timer = timer
    Self.log.notice(
      "tinySA Markers on Trace 2: placed on its own peaks by the Labels' rule (\(count) at most), Trace 2's levels let go after \(settings.window.map { "\(Int($0)) s" } ?? "Clear Peaks only", privacy: .public)")
  }

  /// Stopped (on the main thread): the markers turned off (their own commands turn every one off, tracking off), or not
  /// the app's to place for now (`keepingHandBack`: a feeder's pictures, the tinySA gone), the markers that may be on
  /// with their tracking off still handed back at the next let-go.
  @MainActor func stop(keepingHandBack: Bool = false) {
    let was = locked { () -> Bool in
      defer { running = false }
      return running
    }
    guard was else { return }
    timer?.cancel()
    timer = nil
    if let frames { session.removeFrameHandler(frames) }
    frames = nil
    hold.reset()
    // A probe out, or a frozen trace's writes not put back yet: put back, if the app still has the tinySA and no
    // setting may have changed since they were worked out.
    let changes = session.settingsChangeCount
    let outstanding = locked { returns(changes, why: "tinySA Markers stopped").commands }
    if !outstanding.isEmpty, session.status.settable, session.status.feeder == nil {
      session.between(outstanding) { result in
        let how = (try? result.get()) != nil ? "put back" : "not put back (\(result))"
        Self.log.notice("tinySA Markers stopped: \(outstanding.count) of Trace 2's points \(how, privacy: .public)")
      }
    }
    let released = locked { () -> [Int] in
      model.clear()
      if keepingHandBack { placement.unknown() } else { placement.forget() }
      placedFor = nil
      return keepingHandBack ? [] : placement.release()
    }
    if !released.isEmpty { Self.log.notice("\(Self.markers(released), privacy: .public) given back to the app (another Peaks choice)") }
    Self.log.notice("tinySA Markers no longer placed by the app")
  }

  /// Trace 2 about to start over by the app (Clear Peaks), and started over: the hold and the model start over (and
  /// again once it has, for what came between), the markers are placed on the peaks from then, and writes worked out
  /// before are dropped.
  func startedOver() {
    hold.reset()
    locked {
      generation += 1
      model.startOver()
      placement.startedOver()
      placedFor = nil
      // Its peaks and their times go too: a new one near a cleared one's place had the old one's time. And until the
      // markers are placed again the tinySA lists them on the peaks cleared.
      heldPeaks.forget()
      markerTimes = [:]
      placesBy = Date().addingTimeInterval(Self.placementAfterClear)
    }
  }

  /// The markers turned on again as the tinySA tracks them (`AnalyzerMarkers.on`): placed afresh at the next look,
  /// any pinned given back.
  func trackingAgain() {
    let released = locked { () -> [Int] in
      placesBy = Date().addingTimeInterval(Self.firstPlacement)
      placement.forget()
      placedFor = nil
      return placement.release()
    }
    if !released.isEmpty { Self.log.notice("\(Self.markers(released), privacy: .public) given back to the app: the markers track the peaks again") }
  }

  /// Marker `n` moved by the person (`why`: dragged in the window, moved at the tinySA): left where they put it, the
  /// others placed on the remaining peaks, until Clear Peaks or another Peaks choice (`release`).
  func pin(_ n: Int, why: String) {
    let new = locked { () -> Bool in
      guard running, placement.pin(n) else { return false }
      placedFor = nil
      return true
    }
    guard new else { return }
    Self.log.notice(
      "Marker \(n) \(why, privacy: .public): left where it was put, the others placed on the remaining peaks until Clear Peaks")
  }

  /// The markers pinned given back to the app (`why`: Clear Peaks, another Peaks choice): placed with the rest again.
  func release(why: String) {
    let released = locked { () -> [Int] in
      placedFor = nil
      return placement.release()
    }
    guard !released.isEmpty else { return }
    Self.log.notice("\(Self.markers(released), privacy: .public) given back to the app (\(why, privacy: .public))")
  }

  /// The markers pinned now, by number.
  var pinned: [Int] { locked { placement.pinned.keys.sorted() } }

  static func markers(_ numbers: [Int]) -> String {
    numbers.count == 1
      ? "Marker \(numbers[0])" : "Markers \(numbers.dropLast().map(String.init).joined(separator: ", ")) and \(numbers.last!)"
  }

  /// The app's "off" for the markers and their traces, from when it's asked until it's answered: a quit in between
  /// would leave them on, and the next launch would ask about Trace 3.
  var offOnItsWay: [String]? {
    get { locked { turningOff } }
    set { locked { turningOff = newValue } }
  }
  private var turningOff: [String]?

  /// As the session lets go of the tinySA (quitting, lending it): the markers the app has on follow the peaks
  /// themselves again. On the session's thread, with `send` (`Session.beforeLetGo`).
  func lettingGo(_ send: (String) -> Bool) {
    let analyzer = session.analyzer
    // A probe out, or a frozen trace's writes not put back yet: put back before the tinySA is left, unless a setting
    // may have changed since they were worked out.
    let changes = session.settingsChangeCount
    let (outstanding, all) = locked { () -> ([String], Bool) in
      guard running, analyzer != nil, markersOn == nil || markersOn == analyzer else { return ([], false) }
      return returns(changes, why: "Letting go of the tinySA")
    }
    if !outstanding.isEmpty {
      let sent = outstanding.map(send).allSatisfy { $0 }
      locked { if sent, all { model.settled() } }
      Self.log.notice(
        "Letting go of the tinySA: \(outstanding.count) of Trace 2's points put back\(sent ? "" : ", not all answered", privacy: .public)")
    }
    let commands = locked { () -> [String] in
      letGoes += 1
      // Only to the tinySA they're on: kept for it while another analyzer is connected.
      guard markersOn != nil, markersOn == analyzer else { return [] }
      return placement.letGo
    }
    guard !commands.isEmpty else { return }
    let sent = commands.map(send).allSatisfy { $0 }  // every one sent, whatever the one before did
    locked {
      placement.forget()
      placedFor = nil
    }
    Self.log.notice(
      "Letting go of the tinySA: its markers \(sent ? "follow" : "may not follow", privacy: .public) the peaks themselves again (\(commands.joined(separator: "; "), privacy: .public))")
  }

  // MARK: Pictures

  /// The labels' levels as the latest picture read them, and how many pictures after they changed are still passed
  /// over (`seen`).
  private var lastScale: GraphScale?
  private var settling = 0
  /// Pictures passed over after the labels' levels change: the window's copy of the screen can show the new labels over
  /// the trace drawn at the old levels until the next whole capture (the live screen off a moment for the reference
  /// level's change). Measured on a tinySA Ultra+ ZS406: right after a raise of 10 dB, the noise read 10 dB high, and
  /// those levels were written back into Trace 2.
  static let settlingPictures = 3

  /// A picture of a sweep (on the session's thread): the live trace at each point of Trace 2 into the model. A picture
  /// that shows nothing of the graph (a keypad, another screen, a menu), whose labels aren't read, or of another span,
  /// counts as the live trace having come back to every held level.
  private func seen(_ screen: Snapshot, at time: Date) {
    guard let (points, span) = locked({ running && model.started ? self.span.map { (model.points, $0) } : nil }) else {
      return
    }
    locked { tally.pictures += 1 }
    let state = ScreenState.of(screen)
    if state != .graph { locked { model.covered() } }
    // The copy of the screen may be stale (`Snapshot.levelsMayBeStale`): its levels aren't read.
    let graphFound = state == .graph ? Graph.find(on: screen) : nil
    let known = graphFound != nil ? hold.knownScale(for: screen) : nil
    if !screen.levelsMayBeStale, graphFound != nil {
      locked {
        if known == nil {
          labelsUnread += 1
          labelsRead = 0
          if labelsUnread >= Self.labelsUnreadPictures { labelsHandedBack = true }
        } else {
          labelsRead += 1
          labelsUnread = 0
          if labelsRead >= Self.labelsReadPictures { labelsHandedBack = false }
        }
      }
    }
    guard !screen.levelsMayBeStale, !screen.traceIsOld, let graph = graphFound, let scale = known else {
      locked {
        graphShown = false
        model.comeBack(at: time)
      }
      return
    }
    // Another span: the tinySA started every trace over. The model starts again at the next read, and writes worked
    // out for the span before are dropped.
    guard Self.sameSpan(scale, span) else {
      let released = locked { () -> [Int] in
        generation += 1
        model.startOver(mayBeAnotherSpan: true)
        self.span = nil
        placedFor = nil
        return placement.release()
      }
      Self.log.notice("Another span: Trace 2's levels are read afresh")
      if !released.isEmpty { Self.log.notice("\(Self.markers(released), privacy: .public) given back to the app (another span)") }
      return
    }
    // Just after the levels changed: nothing read from the picture yet.
    let settled = locked { () -> Bool in
      if lastScale != scale {
        lastScale = scale
        settling = Self.settlingPictures
      }
      guard settling > 0 else { return true }
      settling -= 1
      return false
    }
    guard settled else {
      locked {
        graphShown = false
        model.comeBack(at: time)
      }
      return
    }
    let runs = graph.traceRuns(on: screen, whiteHidesLive: true)
    let picture = RollingHold.live(runs: runs, graph: graph, scale: scale, points: points)
    let bottom = scale.level(atRow: Double(graph.bottom))
    locked {
      graphShown = true
      if !unitStale { model.seen(picture.live, own: picture.own, bottom: bottom, at: time) }
    }
  }

  /// Whether the labels' span is the one the tinySA said (to a few of its points: the labels are rounded).
  static func sameSpan(_ scale: GraphScale, _ span: MarkerPlacement.Span) -> Bool {
    let step = max(1, (span.stop - span.start) / Int64(max(span.points - 1, 1)))
    return abs(scale.start - span.start) <= 3 * step && abs(scale.stop - span.stop) <= 3 * step
  }

  // MARK: The queue's work

  private func work() {
    guard locked({ running }), !waits() else { return }
    guard mayAct() else {
      locked { away = true }
      handBack()
      return
    }
    // Back from a program's session (or the tinySA away): every marker set at the next placement.
    locked {
      if away {
        away = false
        handedBack = false
        placement.unknown()
        placedFor = nil
      }
    }
    let now = Date()
    // Off the graph (a menu, a keypad, labels not read): no read holds the session, but for a probe out to judge and
    // put back, and one now and then (`readOverdue`), which keeps up with the level unit (in V, Vpp, W or RAW the
    // markers are handed back). Nothing is written until the graph is read again.
    guard
      locked({
        graphShown || !model.started || model.probeRestore != nil || model.readOverdue(at: now) || unitStale
          || placement.awaitsLevels
      })
    else {
      place()
      return
    }
    let (wantsRead, generation) = locked { () -> (Bool, Int) in
      (model.wantsRead(at: now, due: dueTime(now)) || unitStale || placement.awaitsLevels, self.generation)
    }
    // Trace 2 read before a marker goes on a peak only the pictures showed. With no answer the marker goes by the
    // pictures all the same.
    let risen = !wantsRead && !measureWatch.waiting && locked { risenToRead(at: now) }
    var back: [RollingHold.Write] = []
    if wantsRead || risen {
      let read = read()
      guard read != nil || risen else { return }
      back = read ?? []
    }
    // What the read says to put back goes with the next batch, in the same drawing: one drawing less a round.
    if locked({ otherMode == nil && unitWritable && !analyzerPaused && graphShown }) {
      lowerDue(puttingBack: back, generation: generation)
    } else if !back.isEmpty, locked({ otherMode == nil && unitWritable }) {
      putBack(back, generation: generation)
    }
    place()
    checkMoved()
    logTally()
  }

  /// The tinySA's markers listed now and then (`marker`, its shell thread: no sweep cut): one the app placed that shows
  /// elsewhere was moved at the tinySA (touch, its jog lever), and is pinned there. The reference level hold's list
  /// (`listed`, every 2 s while it lists them) serves, and the markers are listed here only when none came for
  /// `listEvery`.
  private func checkMoved() {
    let now = Date()
    let due = locked { () -> Bool in
      guard running, graphShown, span != nil, placement.placed != nil || !placement.pinned.isEmpty,
        now.timeIntervalSince(listedAt) >= Self.listEvery, now.timeIntervalSince(placedAt) >= 1
      else { return false }
      listedAt = now
      return true
    }
    guard due, maySend(), mayAct(), !waits() else { return }
    let asked = Date()
    guard case .success(let run) = session.console(["marker"], timeout: 5, reads: true, borrows: false),
      run.stopped == nil, let reply = run.sent.first?.reply
    else { return }
    judge(reply, asked: asked, by: "every \(Int(Self.listEvery)) s")
  }

  /// A `marker` list another reader asked for at `asked` (the reference level hold's): judged as the markers' own, and
  /// none asked for here meanwhile.
  func listed(_ reply: String, asked: Date) {
    queue.async { [weak self] in self?.judge(reply, asked: asked, by: "with the reference level hold's") }
  }

  /// The markers `reply` lists, asked for at `asked`: one the app placed that shows elsewhere is pinned there, and one
  /// that isn't listed was turned off at the tinySA (`MarkerPlacement.turnedOff`), once a second list says so too: a
  /// reply can come empty or cut short. Only a list asked once the latest placement went, none on its way, under the
  /// span it was placed in. Nor one that may show the markers as MEASURE reset them (`MeasureWatch`).
  private func judge(_ reply: String, asked: Date, by how: String) {
    guard var list = MarkerPlacement.listed(reply), !measureWatch.mayBeMeasure else { return }
    let missing = locked { () -> [Int] in
      listedAt = max(listedAt, asked)
      guard running, !placing, asked > placedAt, let span else { return [] }
      return placement.missing(in: list, span: span)
    }
    // Not just after a program's session either: it may have changed them, and they're all set again next.
    let mayTell = maySend() && mayAct() && !waits() && !locked { away }
    let askedAgain = Date()
    var confirmed = false
    if !missing.isEmpty, mayTell, case .success(let run) = session.console(["marker"], timeout: 5, reads: true, borrows: false),
      run.stopped == nil, let again = run.sent.first.flatMap({ MarkerPlacement.listed($0.reply) })
    {
      list.merge(again) { $1 }  // on in either: on
      confirmed = true
    }
    // The app leaving marker 1 chosen has it on for a moment (`ActiveMarker`): not the person's doing.
    let mending = activeMarker.owed
    let (moved, first, off, left, back) = locked { () -> ([(n: Int, point: Int)], Bool, [Int], [Int], [Int]) in
      guard running, !placing, asked > placedAt, let span else { return ([], false, [], [], []) }
      defer { listSaid = true }
      var (off, left, back): ([Int], [Int], [Int]) = ([], [], [])
      if confirmed {
        left = placement.turnedOff(missing.filter { list[$0] == nil }, span: span, peaks: &heldPeaks)
        off = placement.unpinOff(in: list)
        offSeenAt = askedAgain
      }
      if mayTell, asked > offSeenAt {
        back = placement.turnedOn(in: mending ? list.filter { $0.key != 1 } : list, graphShown: graphShown)
      }
      if !off.isEmpty || !left.isEmpty || !back.isEmpty { placedFor = nil }
      return (
        placement.moved(in: list, span: span).compactMap { n in list[n].map { (n, $0.point) } }, !listSaid, off, left, back
      )
    }
    if !off.isEmpty {
      Self.log.notice("\(Self.markers(off), privacy: .public) given back to the app: off on the tinySA")
    }
    if !left.isEmpty {
      Self.log.notice("\(Self.markers(left), privacy: .public) turned off at the tinySA: left off while the peak is held")
    }
    if !back.isEmpty {
      Self.log.notice("\(Self.markers(back), privacy: .public) turned on again at the tinySA: placed by the app again")
    }
    if first {
      Self.log.notice(
        "The tinySA's own list of its markers, read \(how, privacy: .public) for one moved at the tinySA: \(list.count) on, \(moved.isEmpty ? "as placed" : "moved: \(moved.map(\.n))", privacy: .public)")
    }
    for (n, point) in moved {
      let new = locked { () -> Bool in
        guard placement.pin(n, at: point) else { return false }
        placedFor = nil
        return true
      }
      if new {
        Self.log.notice(
          "Marker \(n) moved at the tinySA (to point \(point)): left where it was put, the others placed on the remaining peaks until Clear Peaks")
      }
    }
  }

  /// The time points are judged due at: the latest picture's (pictures still on their way may show the live trace back
  /// at a level), never later than now.
  private func dueTime(_ now: Date) -> Date { min(now, model.lastPictureAt ?? now) }

  /// A program's session open, or the app unable to act: the markers it may have on follow the peaks themselves
  /// meanwhile, sent between drawings as the session opens, once. Not later in the session: the program may be using
  /// the markers itself by then (`marker 1 <Hz>`), and tracking would move them. Where it can't go then (a program
  /// holds the tinySA), the markers stay where they are until the session ends and the app sets them again.
  /// What's out on Trace 2 (`model.outstanding`) as commands, to put back as the app lets go (under the lock): each
  /// only while the session's settings count (`changes`) is still the one it was worked out at (`returnSince`). Those
  /// whose count moved are left out and left outstanding: a band chosen a moment before would get the old span's
  /// levels. Whether every one goes (only then is the model `settled`). `why` begins the log line.
  /// The writes of `writes` whose settings count (`since`, by point) is still `now`: one with none known isn't sure.
  static func returning(_ writes: [RollingHold.Write], since: [Int: Int], now: Int) -> [RollingHold.Write] {
    writes.filter { since[$0.point] == now }
  }

  private func returns(_ changes: Int, why: String) -> (commands: [String], all: Bool) {
    let writes = model.outstanding
    let going = Self.returning(writes, since: returnSince, now: changes)
    if going.count < writes.count {
      Self.log.notice(
        "\(why, privacy: .public): \(writes.count - going.count) of Trace 2's points not put back, as a setting may have changed since they were worked out")
    }
    return (going.map { $0.command(trace: AnalyzerMarkers.holdTrace, offset: model.offset) }, going.count == writes.count)
  }

  private func handBack() {
    let analyzer = session.analyzer
    // A probe out, or a frozen trace's writes not put back yet: put back before the program reads Trace 2, unless a
    // setting may have changed since they were worked out (and refused if one changes before they go).
    let changes = session.settingsChangeCount
    let (outstanding, all) = locked { () -> ([String], Bool) in
      guard !handedBack, markersOn == nil || markersOn == analyzer else { return ([], false) }
      return returns(changes, why: "A program is at work")
    }
    if !outstanding.isEmpty, maySend(), session.status.settable, session.status.feeder == nil,
      case .success = session.between(outstanding, timeout: 3, unchangedSince: changes).result
    {
      locked { if all { model.settled() } }
      Self.log.notice("A program is at work: \(outstanding.count) of Trace 2's points put back first")
    }
    let commands = locked { () -> [String] in
      guard !handedBack else { return [] }
      handedBack = true  // tried once
      guard markersOn != nil, markersOn == analyzer else { return [] }
      return placement.letGo
    }
    guard !commands.isEmpty else { return }
    guard maySend(), session.status.settable, session.status.feeder == nil else { return }
    if case .success(let run) = session.console(commands, timeout: 5, reads: true, borrows: false), run.stopped == nil
    {
      locked {
        placement.forget()
        placedFor = nil
      }
      Self.log.notice("A program is at work: the tinySA's markers follow the peaks themselves meanwhile")
    }
  }

  /// Trace 2 read exactly, with its span and mode: the model takes it. What it says to put back, or nil when it
  /// couldn't be read.
  private func read() -> [RollingHold.Write]? {
    // A probe still to be judged: its point put back by the read's last line, after its level is read, so the next
    // sweep's level there shows one drawing at most.
    let (restore, readGeneration, probeSince, readUnitChanges, readMeasureChanges) = locked {
      (model.probeRestore, generation, self.probeSince, unitChanges, placement.measureChanges)
    }
    // With the span, Trace 2's mode and levels: the level unit (`trace`'s list: the levels are in it, writes take
    // dBm) and whether the tinySA is paused (`status`: it draws then without measuring).
    let offset = locked { model.offset }
    let lines =
      ["sweep", "calc \(AnalyzerMarkers.holdTrace)", "data \(AnalyzerMarkers.holdTrace - 1)", "trace", "status"]
      + (restore.map { [$0.command(trace: AnalyzerMarkers.holdTrace, offset: offset)] } ?? [])
    // With a probe out, refused, nothing sent, if a setting may have changed since its batch (a span set: its point's
    // level would go into the new span's trace). The trace may have started over: the model starts again, what was out
    // put back at the next read only if the trace kept its levels (frozen).
    let (result, changes, drawing) = session.between(
      lines, timeout: 10, unchangedSince: restore != nil ? probeSince : nil)
    if restore != nil, case .failure(.unavailable(let why)) = result, why.contains("settings changed") {
      locked {
        generation += 1
        model.startOver(mayBeAnotherSpan: true)  // the setting may have been the span
        self.probeSince = nil
        placedFor = nil
      }
      Self.log.notice("A setting may have changed since the probe went: Trace 2's levels are read afresh")
      return nil
    }
    if restore != nil, case .failure(.failed) = result {
      // Its last line may have put the probe's point back: not judged from a read after it.
      locked { model.probeLost() }
      return nil
    }
    guard case .success(let replies) = result, replies.count == lines.count else { return nil }
    let restored =
      restore != nil && AnalyzerConsole.refusal(replies[5], to: lines[5]) == nil && replies[5].isEmpty
    let listed = AnalyzerSetup.unit(from: replies[3])
    let paused = replies[4].localizedCaseInsensitiveContains("paused")
    // Started over while it was read: what it read is from before, so it's read again.
    guard locked({ generation == readGeneration }) else { return nil }
    let now = Date()
    guard let span = MarkerPlacement.Span(reply: replies[0]) else { return nil }
    let mode = replies[1].split(whereSeparator: \.isNewline).last.map(String.init)
      .flatMap(AnalyzerTraces.Mode.init(answer:))
    guard let levels = LevelHold.levels(replies[2]), levels.count == span.points else { return nil }
    let (back, note, flush) = locked { () -> ([RollingHold.Write], String?, [String]) in
      var flush: [String] = []
      tally.reads += 1
      var note: String?
      if self.span != span {
        // Another span than the one read before (none known yet as it starts: the set-up's own span, `setupChanged`,
        // tells one changed meanwhile): the peaks start over, and a marker pinned at a frequency out of it means nothing.
        if self.span != nil {
          model.startOver(mayBeAnotherSpan: true)
          let released = placement.release()
          if !released.isEmpty {
            Self.log.notice("\(Self.markers(released), privacy: .public) given back to the app (another span)")
          }
        }
        self.span = span
        placedFor = nil
      }
      // Another unit, or none listed (`trace` lists the traces that are on): every level read is in it now, so the
      // model starts again, what it had out (a probe, points to put back) sent first in the old unit.
      if !unitListed || listed != unit {
        if unitListed {
          flush = model.outstanding.map { $0.command(trace: AnalyzerMarkers.holdTrace, offset: model.offset) }
          model.clear()
        }
        let offset = listed.flatMap(RollingHold.offset(unit:))
        model.offset = offset ?? 0
        unitWritable = offset != nil
        if offset == nil || unitListed {
          note =
            listed == nil
            ? "The level unit isn't listed (no trace on): nothing written to Trace 2 and no marker placed"
            : offset == nil
              ? "Levels are in \(listed ?? ""): Trace 2 is left to Max Hold, nothing written and no marker placed"
              : "Levels are in \(listed ?? ""): written to Trace 2 as dBm"
        }
        unit = listed
        unitListed = true
      }
      if unitStale, unitChanges == readUnitChanges {
        unitStale = false
        placedFor = nil
      }
      if paused != analyzerPaused {
        analyzerPaused = paused
        note = paused ? "The tinySA is paused: nothing written meanwhile" : "The tinySA sweeps again"
      }

      if mode != .maxHold {
        let word = mode?.analyzerName ?? "another mode"
        if otherMode != word { note = "Trace 2 is in \(word), not Max Hold: its levels are left as they are" }
        otherMode = word
      } else if otherMode != nil {
        otherMode = nil
        note = "Trace 2 is in Max Hold again"
      }
      readChanges = changes
      let back = model.exact(levels, at: now, drawing: drawing, restored: restored, paused: paused)
      // Read afresh after a measurement ended: the markers may be placed on these levels.
      if placement.awaitsLevels {
        placement.levelsRead(since: readMeasureChanges)
        if !placement.awaitsLevels {
          note = (note.map { $0 + ". " } ?? "") + "Trace 2 read afresh after MEASURE: the markers are placed on it"
        }
      }
      for write in back { returnSince[write.point] = changes }
      // Its probe judged: the judging read needs no count any more.
      if model.probeRestore == nil { self.probeSince = nil }
      if model.following != followingSaid {
        followingSaid = model.following
        switch model.following {
        case .no:
          note = (note.map { $0 + ". " } ?? "")
            + "Trace 2 doesn't follow the live trace (frozen): its probe point still had the probe's level. What was written since the last probe goes back, and only a probe goes, every \(Int(RollingHold.probeEvery)) s"
        case .yes: note = (note.map { $0 + ". " } ?? "") + "Trace 2 follows the live trace (its probe point measured again)"
        case .unknown: break
        }
      }
      return (back, note, flush)
    }
    if let note { Self.log.notice("\(note, privacy: .public)") }
    if !flush.isEmpty {
      let result = session.between(flush, timeout: 3, unchangedSince: nil).result
      let how = (try? result.get()) != nil ? "put back" : "not put back"
      Self.log.notice("Another level unit: \(flush.count) of Trace 2's points \(how, privacy: .public) as they were")
    }
    if locked({ otherMode != nil && running && now.timeIntervalSince(putBackAt) >= 60 }), let notMaxHold {
      locked { putBackAt = now }
      DispatchQueue.main.async { MainActor.assumeIsolated { notMaxHold() } }
    }
    return back
  }

  /// The points due lowered, with a probe, or a probe alone (`RollingHold.batch`), after the points to put back
  /// (`back`, worked out at `generation`), in one drawing; or those alone.
  private func lowerDue(puttingBack back: [RollingHold.Write], generation: Int) {
    let batch = locked { model.batch(at: dueTime(Date())) }
    guard let batch else {
      if !back.isEmpty { putBack(back, generation: generation) }
      return
    }
    write(batch, puttingBack: back, generation: generation)
  }

  /// `batch` worked out at `generation`: not sent once Trace 2 has started over since, nor when a setting may have
  /// changed since the read the levels came from (a span set meanwhile started every trace over: old levels would be
  /// fake peaks in it). Only the lines the tinySA took count as written; sent and their reply lost, all of them, the
  /// probe judged by the drawing they went with.
  private func write(_ batch: RollingHold.Batch, puttingBack back: [RollingHold.Write], generation: Int) {
    guard locked({ running && self.generation == generation }), mayAct(), !waits() else { return }
    let trace = AnalyzerMarkers.holdTrace
    let offset = locked { model.offset }
    let lines = back.map { $0.command(trace: trace, offset: offset) } + batch.commands(trace: trace, offset: offset)
    guard !lines.isEmpty else { return }
    let (summary, backSummary, since) = locked {
      (
        span.map { Self.summary(batch.writes, model: model, span: $0, at: Date()) } ?? "",
        span.map { Self.summary(back, model: model, span: $0, at: Date()) } ?? "", readChanges
      )
    }
    // A write refused since the last read (a setting may have changed): nothing written until the next read.
    guard let since else { return }
    let (result, _, drawing) = session.between(lines, timeout: 10, unchangedSince: since)
    if case .failure(.unavailable(let why)) = result, why.contains("settings changed") {
      locked { readChanges = nil }
      Self.log.notice("Trace 2's levels: \(lines.count) writes dropped, a setting may have changed since they were read")
      return
    }
    var taken = batch
    var backTaken = back
    switch result {
    case .failure(.failed):
      // Maybe written: the batch counts, its probe judged by the drawing it went with; the put-backs are worked out
      // again at the next read.
      backTaken = []
      Self.log.notice("Trace 2's levels: the reply to \(lines.count) writes was lost")
    case .success(let replies):
      // A line the tinySA refused didn't write.
      let refused = Set(
        lines.indices.filter { i in
          i >= replies.count || AnalyzerConsole.refusal(replies[i], to: lines[i]) != nil || !replies[i].isEmpty
        })
      if let first = refused.min() {
        Self.log.notice("Trace 2's levels: \(lines[first], privacy: .public) answered \(replies[first], privacy: .public)")
      }
      backTaken = back.indices.filter { !refused.contains($0) }.map { back[$0] }
      taken.writes = batch.writes.indices.filter { !refused.contains(back.count + $0) }.map { batch.writes[$0] }
      if let line = batch.probeLine, refused.contains(back.count + line) { taken.probe = nil }
    default:
      return
    }
    let probeOnly = locked { () -> Bool in
      guard self.generation == generation else { return false }
      let probeOnly = backTaken.count == 1 && model.following == .yes && backTaken[0].point == model.probePointLast
      model.putBack(backTaken, at: Date())
      model.wrote(taken, at: Date(), drawing: drawing)
      for write in taken.writes { returnSince[write.point] = since }
      if taken.probe != nil { probeSince = since }
      tally.writes += taken.writes.count
      tally.batches += 1
      return probeOnly
    }
    if !backTaken.isEmpty, !probeOnly {
      Self.log.notice("Put back \(backTaken.count) of Trace 2's points: \(backSummary, privacy: .public)")
    }
    if !taken.writes.isEmpty {
      Self.log.notice("Lowered \(taken.writes.count) of Trace 2's points: \(summary, privacy: .public)")
    }
  }

  /// The points the read says to put back (a probe's point, a frozen trace's writes, points the live trace reached in
  /// the sweep their lowering went with), worked out at `generation`.
  private func putBack(_ writes: [RollingHold.Write], generation: Int) {
    guard locked({ running && self.generation == generation && otherMode == nil }), mayAct() else { return }
    let offset = locked { model.offset }
    let lines = writes.map { $0.command(trace: AnalyzerMarkers.holdTrace, offset: offset) }
    let (summary, since) = locked {
      (span.map { Self.summary(writes, model: model, span: $0, at: Date()) } ?? "", readChanges)
    }
    guard let since else { return }
    let (result, _, _) = session.between(lines, timeout: 10, unchangedSince: since)
    guard case .success(let replies) = result else {
      if case .failure(.unavailable(let why)) = result, why.contains("settings changed") { locked { readChanges = nil } }
      return  // put back at a later read
    }
    let taken = writes.indices.filter { i in
      i < replies.count && AnalyzerConsole.refusal(replies[i], to: lines[i]) == nil && replies[i].isEmpty
    }.map { writes[$0] }
    locked { if self.generation == generation { model.putBack(taken, at: Date()) } }
    // A probe's point alone, at a level the live trace was at a moment ago: not worth a line.
    let probeOnly = locked { () -> Bool in
      taken.count == 1 && model.following == .yes && taken[0].point == model.probePointLast
    }
    if !taken.isEmpty, !probeOnly {
      Self.log.notice("Put back \(taken.count) of Trace 2's points: \(summary, privacy: .public)")
    }
  }

  /// For the log: the points written, a run of neighbours at a time (four at most): their frequencies, their highest
  /// level before and after, and how long the highest one's level had been held.
  static func summary(_ writes: [RollingHold.Write], model: RollingHold, span: MarkerPlacement.Span, at time: Date)
    -> String
  {
    let sorted = writes.sorted { $0.point < $1.point }
    var runs: [[RollingHold.Write]] = []
    for write in sorted {
      if let last = runs.last?.last, write.point == last.point + 1 {
        runs[runs.count - 1].append(write)
      } else {
        runs.append([write])
      }
    }
    let texts = runs.prefix(4).map { run -> String in
      let first = run[0].point
      let last = run[run.count - 1].point
      let from = run.map { $0.point < model.held.count ? model.held[$0.point] : -.infinity }.max() ?? 0
      let to = run.map(\.level).max() ?? 0
      // The run's highest point: how long its level was held (a run's edges may be noise seen a moment ago).
      let top = run.max { a, b in
        (a.point < model.held.count ? model.held[a.point] : -.infinity)
          < (b.point < model.held.count ? model.held[b.point] : -.infinity)
      }
      let held = top.flatMap { model.heldFor($0.point, at: time) } ?? 0
      return String(
        format: "%.3f–%.3f MHz (points %d–%d) %.1f → %.1f, held %.0f s", Double(span.frequency(of: first)) / 1e6,
        Double(span.frequency(of: last)) / 1e6, first, last, from, to, held)
    }
    return texts.joined(separator: "; ") + (runs.count > 4 ? "; and \(runs.count - 4) runs more" : "")
  }

  /// The markers set on the hold's peaks where they changed, once a second at most, each kept on its signal while it's
  /// held (`MarkerPlacement.assign`).
  private func place() {
    // Levels in V, Vpp, W or RAW, or the graph's labels not read for a few seconds: the markers follow the peaks
    // themselves, as the app writes and reads nothing there, until they can be placed again.
    let unread = locked { labelsHandedBack }
    guard locked({ unitWritable || !unitListed }), !unread else {
      let commands = locked { placement.letGo }
      if !commands.isEmpty, maySend(), mayAct(),
        case .success(let run) = session.console(commands, timeout: 5, reads: true, borrows: false), run.stopped == nil
      {
        locked {
          placement.forget()
          placedFor = nil
        }
        Self.log.notice(
          "The tinySA's markers follow the peaks themselves: \(unread ? "the graph's labels aren't read" : "levels in a unit the app doesn't write", privacy: .public)")
      }
      return
    }
    guard Date().timeIntervalSince(locked { placedAt }) >= 1, locked({ placement.mayPlace }) else { return }
    // A menu may have started a measurement, whose markers are its own.
    guard !measureWatch.waiting, locked({ peaksToPlace() != nil }) else { return }
    // A marker moved at the tinySA since the last list is the person's from now on, before this placement can take it
    // back: with peaks coming and going the markers are placed every second or two, sooner than a list comes
    // (`checkMoved`).
    listBeforePlacing()
    guard !measureWatch.waiting else { return }
    let plan = locked { () -> (commands: [String], spots: Int, turnedOn: Set<Int>)? in
      guard let (peaks, signature, count, span, settings) = peaksToPlace() else { return nil }
      // Markers the person pinned count in the Number of peaks: the others take the peaks theirs aren't on.
      let others = count - placement.pinned.count
      let targets =
        others > 0
        ? MarkerPlacement.targets(
          for: peaks, count: others, order: settings.order, reversed: settings.reversed, levels: model.held,
          span: span, avoiding: placement.pinnedPoints,
          leaving: placement.off.values.compactMap(heldPeaks.point(of:))) : []
      placedFor = (signature, count, settings.order, settings.reversed)
      let slots = placement.assign(targets)
      let turnedOn = Set(slots.indices.filter { slots[$0] != nil }.map { $0 + 1 })
      // When each marker's peak came in, for the side list.
      for (k, slot) in slots.enumerated() {
        guard let slot, let target = targets.first(where: { $0.spot == slot }) else { continue }
        markerTimes[k + 1] = peaks.first { $0.number == target.peak }?.time ?? markerTimes[k + 1] ?? Date()
      }
      return (placement.commands(slots: slots, span: span), targets.count, turnedOn)
    }
    // Turned off meanwhile (the markers' own commands turn them off), or a program's session opened: nothing sent.
    guard let plan, !plan.commands.isEmpty else { return }
    guard locked({ running }), mayAct(), !waits() else {
      locked {
        placement.unknown()
        placedFor = nil
      }
      return
    }
    let analyzer = session.analyzer
    let letGoesBefore = locked { () -> Int in
      placedAt = Date()
      placing = true
      markersOn = analyzer
      return letGoes
    }
    if !plan.turnedOn.isEmpty { activeMarker.markerOn() }
    // Only to the tinySA the app has itself: never through a borrow from a program feeding the pictures, whose markers
    // would stay fixed under it.
    let sent = Date()
    let result = session.console(MarkerPlacement.listing(plan.commands), timeout: 5, reads: true, borrows: false)
    // A second from when they went: the console may have waited a drawing or more to send them.
    locked {
      placedAt = Date()
      placing = false
    }
    guard case .success(let run) = result, run.stopped == nil else {
      // Maybe sent, maybe not: every marker set next time, and the markers that may be on handed back as the app lets go.
      locked {
        placement.unknown()
        placedFor = nil
      }
      Self.log.notice("Couldn't set the tinySA's markers: \(String(describing: result), privacy: .public)")
      return
    }
    locked {
      // The session let go meanwhile and the placement went through after (a feeder's borrow): what it turned on is
      // handed back at the next let-go.
      if letGoes != letGoesBefore {
        placement.rearm(plan.turnedOn)
      } else {
        placement.confirmed()
      }
      if placesBy != nil { (placesBy, placedAfterTracking) = (nil, sent) }
    }
    if locked({ placement.noneOn }) { activeMarker.lastOff(quietFor: ActiveMarker.quiet) }
    Self.log.notice("\(plan.spots) markers placed: \(plan.commands.joined(separator: "; "), privacy: .public)")
    if let placed { DispatchQueue.main.async { MainActor.assumeIsolated { placed() } } }
    // The tinySA's list right after: the side list at once, and a press on the graph.
    listAfterPlacing(MarkerPlacement.list(in: run.sent.map(\.reply), placing: plan.commands))
  }

  /// The picture whose rise was last read for (`risenToRead`).
  private var riseReadAt: Date?

  /// Whether the markers are about to go on a peak the pictures raised since Trace 2 was last read (under the lock): it's
  /// read first, once a picture at most. A picture misses the columns of a burst under a marker's own symbol: its top
  /// hidden there, its two sides had a marker each until the next read, up to a minute (a tinySA Ultra+ ZS406,
  /// v1.4-345).
  private func risenToRead(at now: Date) -> Bool {
    guard running, graphShown, unitWritable, otherMode == nil, let span, let settings, model.started,
      model.held.count == span.points, let picture = model.lastPictureAt, riseReadAt != picture,
      now.timeIntervalSince(placedAt) >= 1, placement.mayPlace
    else { return false }
    var look = heldPeaks
    let peaks = look.peaks(
      in: model.held, live: model.live, bottomLevel: model.bottomLevel, span: span,
      count: min(max(settings.count, 1), AnalyzerMarkers.count), rule: settings.rule, keeping: placement.watched, at: now)
    let marked = Set((placement.placed ?? []).compactMap { $0?.point })
    let new = peaks.map { span.point(nearest: $0.frequency) }.filter { !marked.contains($0) }
    guard model.rose(near: new, within: span.near) else { return false }
    riseReadAt = picture
    return true
  }

  /// The peaks to place the markers on, and what they were worked out from (under the lock); nil when the markers are
  /// on them already, or nothing is known to place them on.
  private func peaksToPlace()
    -> (peaks: [MarkerPlacement.Peak], signature: [Int], count: Int, span: MarkerPlacement.Span, settings: Settings)?
  {
    guard running, !unitStale, let span, let settings, model.started, model.held.count == span.points else {
      return nil
    }
    let count = min(max(settings.count, 1), AnalyzerMarkers.count)
    // Trace 2's own peaks, from its levels as read (and raised by the pictures since): a marker always on a peak the
    // green trace shows, never on a flank, and nothing it holds unmarked while a marker is free.
    let held = heldPeaks.peaks(
      in: model.held, live: model.live, bottomLevel: model.bottomLevel, span: span, count: count, rule: settings.rule,
      keeping: placement.watched, at: Date())
    // A marker turned off at the tinySA is free once its peak is gone. Until then no marker goes on that peak.
    let free = placement.free(peaks: heldPeaks)
    if !free.isEmpty {
      placedFor = nil
      Self.log.notice("\(Self.markers(free), privacy: .public) free again: the peak it was turned off on isn't held any more")
    }
    let peaks = held.filter { !placement.off.values.contains($0.number) }
    // The last marker isn't turned off under the tinySA's menu: with none chosen, its MODIFY MARKERS locks it up.
    if peaks.isEmpty, placement.pinned.isEmpty, !graphShown { return nil }
    let signature = peaks.map { span.point(nearest: $0.frequency) } + peaks.map(\.number)
    if let placedFor, placement.placed != nil, placedFor.signature == signature, placedFor.count == count,
      placedFor.order == settings.order, placedFor.reversed == settings.reversed
    {
      return nil
    }
    return (peaks, signature, count, span, settings)
  }

  /// The tinySA's markers listed just before they're placed again, for one the person moved (`judge`). With no answer
  /// they're placed all the same.
  private func listBeforePlacing() {
    guard locked({ placement.placed != nil }), maySend(), mayAct(), !waits() else { return }
    let asked = Date()
    guard case .success(let run) = session.console(["marker"], timeout: 5, reads: true, borrows: false),
      run.stopped == nil, let reply = run.sent.first?.reply
    else { return }
    judge(reply, asked: asked, by: "before a placement")
  }

  /// The list asked with a placement (`MarkerPlacement.listing`), handed to the side list if it shows the markers as
  /// placed. One that doesn't (empty, or another reply in its place) would leave the list as it was, or turn every row
  /// off, until the next list 2 seconds later: the list is asked for again at once, alone, and that one goes.
  private func listAfterPlacing(_ reply: String?) {
    guard let listedAfterPlacing else { return }
    var list = reply
    if !locked({ list.map(placement.shows) ?? false }) {
      var again: String?
      if maySend(), mayAct(), case .success(let run) = session.console(["marker"], timeout: 5, reads: true, borrows: false),
        run.stopped == nil
      {
        again = run.sent.first?.reply
      }
      let shows = locked { again.map(placement.shows) ?? false }
      Self.log.notice(
        "The list asked with the placement didn't show the markers as placed (\((reply ?? "no reply").debugDescription, privacy: .public)): asked again, \(shows ? "as placed" : "still not as placed", privacy: .public)")
      list = again
    }
    guard let list, DragPickup.Listed.from(list) != nil else { return }
    let asked = Date()
    locked { listedAt = max(listedAt, asked) }
    DispatchQueue.main.async { MainActor.assumeIsolated { listedAfterPlacing(list, asked) } }
  }

  /// A line now and then: how many of Trace 2's points were written, in how many batches, over how many sweeps.
  private func logTally() {
    let line = locked { () -> String? in
      let seconds = Date().timeIntervalSince(tally.since)
      guard seconds >= 60 else { return nil }
      let gaps = model.gapsCounted - gapsSaid
      defer {
        tally = (0, 0, 0, 0, Date())
        gapsSaid = model.gapsCounted
      }
      return
        "Over \(Int(seconds)) s: \(tally.writes) of Trace 2's points lowered in \(tally.batches) drawings, \(tally.reads) reads, \(tally.pictures) pictures, \(gaps) gaps taken for sweeps unseen"
    }
    if let line { Self.log.notice("\(line, privacy: .public)") }
  }
}
