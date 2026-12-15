import Foundation
import os

/// Keeps the tinySA's reference level where its AUTO raised it, for a while after a strong signal.
///
/// On AUTO (LEVEL › REF LEVEL › AUTO) firmware v1.4-333 raises the reference level a division as soon as any trace comes
/// within half a division of the graph's top, and lowers it again as soon as the traces are a division and a half under
/// the top (sa_core.c, after each sweep). Both happen at about the same level and with no wait, so a signal that comes
/// and goes (a reader's bursts, a key fob) moves the whole graph up and down, the waterfall's colours with it. AUTO is
/// only on or off, so the hold sets the level AUTO chose by hand (`trace reflevel 20`, the panel's label turning green)
/// and does AUTO's job meanwhile: a division up for a signal near the top, and AUTO back on (`trace reflevel auto`) once
/// nothing has come within a division and a half of the top for the hold's time, and no recording is running.
///
/// It never touches a level someone else set by hand, holds only a rise (AUTO lowering the level on its own is left
/// alone), and ends when the level changes another way: AUTO back on, another level set, another span.
///
/// With Peaks › tinySA Markers, the tinySA writes each marker's readout at the top of its graph, two to a row, with
/// nothing behind them, and firmware v1.4-345 has no way to hide them. A strong peak's marker runs into them and neither
/// can be read. So while they're chosen the hold also keeps the markers' points, as the tinySA lists them (`marker`),
/// under the rows their readouts take (`Readouts`): it raises the level by whole divisions, just enough, and keeps it
/// while a marker is within a division of the rows. AUTO goes back on as before, once neither has come for the hold's
/// time.
///
/// With Peaks › Labels, a label near the top goes whole above its peak, else farther with an arrow, else with a corner
/// clipped, and only else smaller. Where one near the top would be drawn smaller for want of room up there (`LabelRoom`),
/// the hold raises the level a division, from AUTO or from a level it holds, never more, so the label stays whole. It
/// keeps the division while that label's peak would be within a division of needing it, and goes back down (to AUTO, or
/// the level it held) once the whole labels have fit under the level before for the hold's time.
public final class ReferenceHold: @unchecked Sendable {
  /// What a picture of the graph shows.
  public struct Look: Equatable, Sendable {
    /// The level at the graph's top line (the reference level), and the levels a division spans (positive).
    public var top: Double
    public var division: Double
    /// The reference level on AUTO (its label white) or set by hand (green).
    public var auto: Bool
    /// The live trace's highest level; nil when it isn't drawn.
    public var highest: Double?
    /// The span the graph shows, in hertz.
    public var start: Int64
    public var stop: Int64
    /// The screen's pixel rows a division takes (31 with no waterfall, 24 with the small one, 18 with the big one), nil
    /// when not known: the markers' readouts are drawn in pixels.
    public var divisionRows: Double?

    public init(
      top: Double, division: Double, auto: Bool, highest: Double?, start: Int64, stop: Int64,
      divisionRows: Double? = nil
    ) {
      self.top = top
      self.division = division
      self.auto = auto
      self.highest = highest
      self.start = start
      self.stop = stop
      self.divisionRows = divisionRows
    }
  }

  /// The tinySA's markers while Peaks › tinySA Markers is chosen, as the tinySA lists them (`marker`). The firmware
  /// writes each one's readout ("1T 911.583MHz -11.0dBm") at the top of the graph, two to a row: row j's text starts
  /// 1 + 16 j pixels down and is 11 high (plot.c, `cell_draw_marker_info`). Measured on a tinySA Ultra+ ZS406 with
  /// v1.4-345: eight markers' readouts in rows 2–10, 18–26, 34–42 and 50–58. Only the marker's point is kept under the
  /// text: its symbol, 14 pixels high above the point on a tinySA Ultra's screen, may touch or cover the last row.
  public struct Readouts: Equatable, Sendable {
    /// Each marker's level and frequency (hertz), as listed.
    public var levels: [Double]
    public var frequencies: [Int64]

    /// The most room kept, in divisions: half the graph, so the peaks always keep the other half. Only the biggest
    /// waterfall's graph (9 pixels a division) needs more, for three or four rows.
    public static let mostDivisions = 5.0

    public init(levels: [Double], frequencies: [Int64] = []) {
      self.levels = levels
      self.frequencies = frequencies
    }

    /// The rows the readouts take.
    public var rows: Int { Self.rows(markers: levels.count) }

    /// Two readouts to a row: one or two markers take one row, seven or eight (the most) four.
    public static func rows(markers: Int) -> Int { (min(max(markers, 0), AnalyzerMarkers.count) + 1) / 2 }

    /// How far under the graph's top line, in pixels, a marker's point must be to be under `rows` rows of readouts:
    /// their text ends 16 × rows − 5 down, so the point is 12 pixels down for one row, 28 for two, 44 for three and 60
    /// for four (5, 11.7, 18.3 and 25 dB at 10 dB a division with the small waterfall's 24 pixels a division).
    public static func clearance(rows: Int) -> Int { rows > 0 ? 16 * rows - 4 : 0 }

    /// The levels under `look`'s reference level that the readouts take, as the picture's pixels make them (half the
    /// graph at most); nil when they take none or the pixels aren't known.
    public func room(_ look: Look) -> Double? {
      guard rows > 0, let pixels = look.divisionRows, pixels > 0, look.division > 0 else { return nil }
      let divisions = min(Double(Self.clearance(rows: rows)) / pixels, Self.mostDivisions)
      return (divisions * look.division).rounded(toPlaces: 2)
    }

    /// Whether every marker is in the span `look` shows: a list read under another span isn't this graph's.
    public func fits(_ look: Look) -> Bool {
      let slack = max((look.stop - look.start) / 100, 1)
      return frequencies.allSatisfy { $0 >= look.start - slack && $0 <= look.stop + slack }
    }

    /// The list in a `marker` reply, a line each: number, point, hertz and level ("1 233 919149000 -5.39e+01"). An
    /// empty reply lists none; one with any other line (a refusal, a usage) isn't the tinySA's list, and gives nil.
    public static func listed(_ reply: String) -> Readouts? {
      var list = Readouts(levels: [])
      for line in reply.split(whereSeparator: \.isNewline) {
        let words = line.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { continue }
        guard words.count >= 4, let n = Int(words[0]), (1...AnalyzerMarkers.count).contains(n),
          let hertz = Int64(words[2]), let level = Double(words[3]), level.isFinite
        else { return nil }
        list.levels.append(level)
        list.frequencies.append(hertz)
      }
      return list
    }
  }

  /// The room the peaks' labels near the graph's top need above their peaks, from their layout (`PeakLabels`): for each,
  /// its peak's level (the screen's unit, as its label says it), the pixel rows a whole label and its gap take above
  /// the peak's top, and whether it would be drawn smaller for want of room at the top: no whole spot for it anywhere,
  /// farther away or with a corner clipped.
  public struct LabelRoom: Equatable, Sendable {
    public struct Need: Equatable, Sendable {
      public var level: Double
      public var pixels: Int
      public var pressed: Bool

      public init(level: Double, pixels: Int, pressed: Bool) {
        self.level = level
        self.pixels = pixels
        self.pressed = pressed
      }
    }

    public var needs: [Need]

    public init(_ needs: [Need]) { self.needs = needs }

    /// The top that leaves room for each whole label above its peak, in `look`'s levels; nil without the division's
    /// pixels, or with no label near the top.
    public func top(_ look: Look) -> Double? { needs.compactMap { Self.top($0, look) }.max() }

    /// The top that leaves room for `need`'s whole label above its peak.
    static func top(_ need: Need, _ look: Look) -> Double? {
      guard let pixels = look.divisionRows, pixels > 0, look.division > 0 else { return nil }
      return (need.level + Double(need.pixels) / pixels * look.division).rounded(toPlaces: 2)
    }

    /// From a layout of the labels: for each, its peak's level, the screen row of its peak's top, the rows its whole form
    /// and its gap take above that top, and whether it was placed whole (anywhere: right above its peak, farther with
    /// an arrow, a corner clipped). One placed smaller where its whole form has no room above its peak is pressed for
    /// room at the top. Only the labels within two divisions of needing room above the graph's top (`graphTop`, a
    /// division `divisionRows`) count; nil when there are none.
    public static func of(
      _ labels: [(level: Double, peakRow: Int, wholeRows: Int, whole: Bool)], graphTop: Int, divisionRows: Int
    ) -> LabelRoom? {
      let needs = labels.compactMap { label -> Need? in
        let above = label.peakRow - graphTop
        guard above < label.wholeRows + 2 * divisionRows else { return nil }
        return Need(level: label.level, pixels: label.wholeRows, pressed: !label.whole && above < label.wholeRows)
      }
      return needs.isEmpty ? nil : LabelRoom(needs)
    }

    /// The label that would be drawn smaller for want of room at `look`'s top (its whole one needing more than the top
    /// leaves), the highest when several would; nil when none would.
    public func pressed(_ look: Look) -> Need? {
      needs.filter { $0.pressed && (Self.top($0, look) ?? -.infinity) > look.top + Rules.tolerance }
        .max { $0.level < $1.level }
    }
  }

  /// A command for the analyzer.
  public enum Action: Equatable, Sendable {
    /// The reference level set by hand.
    case hold(Double)
    /// AUTO back on.
    case auto

    public var command: String {
      switch self {
      case .hold(let level): return "trace reflevel \(ReferenceHold.text(level))"
      case .auto: return "trace reflevel auto"
      }
    }
  }

  /// What a picture led to: a command to send, and what to say in the log.
  public struct Outcome: Equatable, Sendable {
    public var action: Action?
    public var note: String?

    public init(action: Action? = nil, note: String? = nil) {
      self.action = action
      self.note = note
    }
  }

  /// The decisions, from what the pictures show and when: no analyzer and no clock of its own, so tests drive it.
  public struct Rules: Equatable, Sendable {
    /// The level held (set by hand by the hold); nil when none is.
    public private(set) var held: Double?
    /// When a level within a division and a half of the top, or a marker within a division of its readouts, last
    /// showed while holding.
    public private(set) var strongAt: Date?
    /// The span the hold began under; nil after `resume` until a picture shows it.
    private var heldSpan: ClosedRange<Int64>?
    /// A command sent, not on the screen yet, and when it went.
    private var pending: Action? {
      didSet {
        pendingSent = false
        pendingAnswered = false
        pendingAnsweredAt = nil
        pendingLooks = 0
      }
    }
    private var pendingAt: Date?
    /// The command on its way was answered, and the time of the next picture is the time it ran (`sent`).
    private var pendingAnswered = false
    /// When the tinySA answered it, if known (`sent`): its patience never counts from a picture taken before then. On a
    /// busy Mac the pictures lag behind the tinySA, and up to 1.7 a backlog of pictures from before the command used up
    /// its patience, the hold given up, AUTO back on and the graph jumping again.
    private var pendingAnsweredAt: Date?
    /// Pictures taken since its patience began that didn't show it: it's given up on only after two, whatever the time.
    private var pendingLooks = 0
    static let looksBeforeGivingUp = 2
    /// Whether the command on its way has been answered (`sent`): its patience counts from then. A busy tinySA (a
    /// set-up read, a placement of the markers) may run it seconds after it was asked.
    private var pendingSent = false
    /// A hold given up because its level didn't show in time, and the span then: taken back if a later picture shows
    /// that level after all (the command ran late), so no level the hold set is left by hand with nothing holding it.
    private var gaveUp: GaveUp?
    /// The level held before the command on its way (nil from AUTO): still held if that command doesn't show.
    private var heldBefore: Double?
    /// The hold AUTO ended (`release`), while AUTO is on its way: held again if AUTO doesn't show (refused, its reply
    /// lost) and the level still does, so it isn't left set by hand with nothing holding it.
    private var released: Released?
    /// Held again because the app's own AUTO didn't show (`released`): AUTO showing later is that one, late.
    private var heldForLateAuto = false

    private struct Released: Equatable, Sendable {
      var level: Double
      var span: ClosedRange<Int64>
      var strongAt: Date?
      var forMarkers: Bool
      var autoLevel: Double?
      var labels: Labels?
    }

    /// A raise for the labels: the level before it, and whether that was AUTO's.
    private struct Labels: Equatable, Sendable {
      var base: Double
      var fromAuto: Bool
    }

    private var labels: Labels? { labelsBase.map { Labels(base: $0, fromAuto: labelsFromAuto) } }

    /// A raise for the labels sent, not shown yet.
    public var raisingForLabels: Bool {
      guard let labelsBase, case .hold(let level)? = pending else { return false }
      return level > labelsBase
    }

    private mutating func setLabels(_ labels: Labels?) {
      labelsBase = labels?.base
      labelsFromAuto = labels?.fromAuto ?? false
      labelsFitSince = nil
    }

    private struct GaveUp: Equatable, Sendable {
      var level: Double
      var span: ClosedRange<Int64>
      var forMarkers: Bool
      var autoLevel: Double?
      var labels: Labels?
      /// When it was given up on, and when the tinySA answered its command (nil: not yet; `answeredNow`: just now,
      /// the next picture's time).
      var at: Date
      var answered: Date?
      var answeredNow = false
    }
    /// How long a command may wait for its turn before it's given up on: the work queued before it and a sweep.
    public static let patienceQueued: TimeInterval = 30
    /// How long a level given up on is waited for while its command hasn't been answered.
    public static let lateLimit: TimeInterval = 120

    /// A level set by hand to take on at the next picture (`adopt`).
    private var adopting = false

    /// The level the hold set: held, given up on and still awaited (its command not run yet), or let go of with AUTO
    /// not shown yet (refused, a keypad open: still the hold's, and saved for the next launch). Nil: none.
    public var own: Double? { held ?? gaveUp?.level ?? released?.level }

    /// AUTO sent and not answered yet: a let-go sends it again, as it may not have gone (measured on a tinySA Ultra+
    /// ZS406: AUTO sent a second before a quit never reached the tinySA, and +20 dBm was left set by hand).
    public var autoOnItsWay: Bool { pending == .auto && !pendingSent && !pendingAnswered }
    /// The top shown last on AUTO, and the span then: a higher top under the same span is AUTO's rise.
    private var autoTop: Double?
    private var lastSpan: ClosedRange<Int64>?
    /// Waiting for a recording to end before AUTO goes back on (said once).
    private var waitingForRecording = false
    /// No raise for the markers before then: a hold that didn't show, or AUTO turned back on another way.
    private var markersWaitUntil: Date?
    /// The tinySA's level unit, for what's said (a decibel unit: the hold acts in no other).
    public var unitName = LevelUnit.dBm.name
    /// The level held was raised for the markers' readouts alone (no signal near the top since): it comes down as soon
    /// as they need less, a division or more, for `markersSettle` (to the level they need, or AUTO back on at the level
    /// AUTO had, `autoLevel`, or with no marker needing room), not after the hold time.
    public private(set) var heldForMarkers = false
    private var autoLevel: Double?
    private var lessSince: Date?
    /// The level held was raised a division for the peaks' labels from this one (the top before): back to it, or AUTO
    /// when it was AUTO's (`labelsFromAuto`), once the whole labels have fit under it for the hold's time
    /// (`labelsFitSince`).
    public private(set) var labelsBase: Double?
    private var labelsFromAuto = false
    private var labelsFitSince: Date?
    /// How long the markers' need stays a division or more under the level held before it comes down: a marker
    /// turning off and on again in one placement doesn't move the scale.
    public static let markersSettle: TimeInterval = 3

    /// How long a command may take to show on the screen before the screen is believed instead.
    public static let patience: TimeInterval = 5
    /// AUTO's, answered: longer, as the tinySA picks its level from the sweep after it, and a level held again for an
    /// AUTO that was only late would be let go of at the next picture.
    public static let patienceAuto: TimeInterval = 10
    /// Up a division when the live trace comes within half a division of the top, and held while within one and a
    /// half: AUTO's own margins.
    public static let raiseWithin = 0.5
    public static let keepWithin = 1.5
    /// Levels closer than this are the same (the labels read to a tenth of a decibel or better).
    public static let tolerance = 0.1
    /// Held while a marker is within a division of its readouts' rows: the same division between raising and keeping
    /// as AUTO's own margins have.
    public static let markersKeepWithin = 1.0
    /// How long the markers wait to raise the level again after a hold that didn't show, or AUTO turned back on at the
    /// tinySA or by a program: not a raise every few pictures.
    public static let markersWait: TimeInterval = 60

    public init() {}

    /// Holding `level` from before (the app quit without letting go, a crash say): kept on if a picture shows it still
    /// set by hand, its time counted from `time`.
    public mutating func resume(_ level: Double, at time: Date) {
      held = level
      strongAt = time
      heldSpan = nil
      pending = nil
      pendingAt = nil
    }

    /// A picture's look at `time`. `seconds`: how long the hold lasts after the last strong signal (nil or 0: off);
    /// `recording`: a recording running (AUTO isn't put back on until it ends); `mayAct`: commands can go to the
    /// analyzer now (a tinySA on USB, its picture coming), else a hold waits; `taken`: a program's session set the
    /// reference level itself, and has it until it ends; `readouts`: the tinySA's markers, chosen in the Peaks menu and
    /// listed under this span (nil otherwise), whose points are kept under their readouts; `markersMayRaise` false: not
    /// raised for them now (a program holds the analyzer or works with it: a raise cuts a sweep and changes its scale,
    /// which AUTO alone wouldn't have), the next picture after doing it.
    /// `raiseCap` (when set) bounds what's believed: a highest level or a marker above it is a misread, and no level is
    /// set or held by hand more than two divisions above it (a division over a signal at the cap, and one for the
    /// markers' readouts).
    public mutating func step(
      _ look: Look, at time: Date, holdFor seconds: TimeInterval?, recording: Bool, mayAct: Bool, taken: Bool = false,
      readouts: Readouts? = nil, markersMayRaise: Bool = true, labels: LabelRoom? = nil
    ) -> Outcome {
      var look = look
      var readouts = readouts
      var labels = labels
      var misread: String?
      if let cap = raiseCap {
        if let highest = look.highest, highest > cap {
          look.highest = nil
          misread = "\(ReferenceHold.text(highest)) \(unitName)"
        }
        if let listed = readouts, let top = listed.levels.max(), top > cap {
          readouts = nil
          misread = misread ?? "a marker at \(ReferenceHold.text(top)) \(unitName)"
        }
        if let room = labels, let top = room.needs.map(\.level).max(), top > cap {
          labels = nil
          misread = misread ?? "a peak at \(ReferenceHold.text(top)) \(unitName)"
        }
      }
      var outcome = decide(
        look, at: time, holdFor: seconds, recording: recording, mayAct: mayAct, taken: taken, readouts: readouts,
        markersMayRaise: markersMayRaise, labels: labels)
      // A level to set by hand past the cap's room: not sent, and not held (AUTO's own, as NORMALIZE's relative levels
      // raise it tens of dB, or a raise from what was read).
      if let cap = raiseCap, case .hold(let level) = outcome.action, level > cap + 2 * look.division {
        undoHold(look, at: time)
        outcome = Outcome(note: capNote(level: level, most: cap + 2 * look.division))
      }
      if let misread, misreadSaid == nil {
        misreadSaid = misread
        let said = "\(misread) read, more than the tinySA's input could show (\(ReferenceHold.text(raiseCap ?? 0)) \(unitName) at most): taken for a misread"
        outcome.note = outcome.note.map { "\($0). \(said)" } ?? said
      } else if misread == nil {
        misreadSaid = nil
      }
      return outcome
    }

    /// The highest level a real input could show (the tinySA's input limit less its External gain), above which what
    /// the hold reads is a misread and no level is set by hand: nil for no bound. Set before each `step`.
    public var raiseCap: Double?
    /// The misread last said (said once while it lasts).
    private var misreadSaid: String?

    private func capNote(level: Double, most: Double) -> String {
      "\(ReferenceHold.text(level)) \(unitName) is higher than the tinySA's input calls for (\(ReferenceHold.text(most)) "
        + "\(unitName) at most): not set by hand"
    }

    /// A hold `decide` just began or raised, above the cap: taken back, the level before kept (or none).
    private mutating func undoHold(_ look: Look, at time: Date) {
      pending = nil
      pendingAt = nil
      if let before = heldBefore, before <= (raiseCap ?? .infinity) + 2 * look.division {
        held = before
      } else {
        endHold(look, look.start...look.stop)
      }
    }

    private mutating func decide(
      _ look: Look, at time: Date, holdFor seconds: TimeInterval?, recording: Bool, mayAct: Bool, taken: Bool,
      readouts: Readouts?, markersMayRaise: Bool, labels room: LabelRoom?
    ) -> Outcome {
      let span = look.start...look.stop
      let markers = Self.markers(readouts, under: look)
      // The top the labels near it need, and the label that would be drawn smaller there now, if any: a division up
      // makes room for it only when its whole label needs more than the top leaves.
      let labelsTop = room?.top(look)
      let pressed = room?.pressed(look)
      let labelsMayRaise = markersMayRaise && markersWaitUntil.map({ time >= $0 }) ?? true
      // Commands answered since the last picture: their patience counts from this one.
      if pendingAnswered, pending != nil, !pendingSent {
        pendingAt = max(time, pendingAnsweredAt ?? time)
        pendingSent = true
      }
      pendingAnswered = false
      if var lost = gaveUp, lost.answeredNow {
        lost.answeredNow = false
        lost.answered = time
        gaveUp = lost
      }
      // A command on its way: the screen is believed once it shows it, or once it has had time to.
      if let action = pending {
        let shows: Bool
        switch action {
        case .hold(let level): shows = !look.auto && abs(look.top - level) < Self.tolerance
        case .auto: shows = look.auto
        }
        if !shows, let at = pendingAt, pendingSent, time >= at { pendingLooks += 1 }
        if !shows, let at = pendingAt,
          time.timeIntervalSince(at)
            < (pendingSent ? (action == .auto ? Self.patienceAuto : Self.patience) : Self.patienceQueued)
            || (pendingSent && pendingLooks < Self.looksBeforeGivingUp)
        {
          return Outcome()
        }
        let answered = pendingSent ? pendingAt : nil
        pending = nil
        pendingAt = nil
        let back = released
        released = nil
        // AUTO that didn't show, the level it ended still there: held again, and AUTO tried again as the hold's rules
        // say (its time already over, or the markers needing less).
        if !shows, action == .auto, let back, !look.auto, abs(look.top - back.level) < Self.tolerance, back.span == span {
          held = back.level
          heldSpan = span
          strongAt = back.strongAt
          heldForMarkers = back.forMarkers
          autoLevel = back.autoLevel
          setLabels(back.labels)
          lessSince = nil
          heldForLateAuto = true
          return Outcome(note: "AUTO didn't show on the tinySA: \(ReferenceHold.text(back.level)) \(unitName) held again")
        }
        if !shows, case .hold(let level) = action, held != nil {
          gaveUp = GaveUp(
            level: level, span: span, forMarkers: heldForMarkers, autoLevel: autoLevel, labels: labels, at: time,
            answered: answered)
          markersWaitUntil = time.addingTimeInterval(Self.markersWait)
          // The level held before still shows: the hold's own, still held (not left set by hand with nothing holding).
          if let before = heldBefore, !look.auto, abs(look.top - before) < Self.tolerance, heldSpan == span {
            held = before
            strongAt = time
            lessSince = nil
            setLabels(nil)  // a raise for the labels that didn't show: none
            return Outcome(
              note: "\(ReferenceHold.text(level)) \(unitName) didn't show on the tinySA: \(ReferenceHold.text(before)) \(unitName) held still")
          }
          endHold(look, span)
          // Answered, so it ran: its level shows late (a busy Mac's pictures lag behind the tinySA). AUTO goes after
          // it, so the level isn't left set by hand with nothing holding it (a tinySA Ultra+ ZS406 on v1.4-345 kept
          // +20 dBm by hand on every span after).
          if answered != nil, mayAct, !taken {
            gaveUp = nil
            return sendAuto(at: time, note: Self.lateNote(level, unitName))
          }
          return Outcome(note: "\(ReferenceHold.text(level)) \(unitName) didn't show on the tinySA: hold given up")
        }
      }
      // A level given up on that shows after all (its command ran late): the hold's own, so held again, and let go as
      // any hold is. Waited for until its command has been answered and has had time to show, under the same span.
      if let lost = gaveUp {
        let until = lost.answered.map { $0.addingTimeInterval(Self.patience) } ?? lost.at.addingTimeInterval(Self.lateLimit)
        if time >= until || span != lost.span {
          gaveUp = nil
          // Its command answered, so it ran, though no picture showed it yet: AUTO goes after it, as above.
          if lost.answered != nil, mayAct, !taken, held == nil, pending == nil {
            return sendAuto(at: time, note: Self.lateNote(lost.level, unitName))
          }
        } else if !look.auto, abs(look.top - lost.level) < Self.tolerance {
          gaveUp = nil
          held = lost.level
          heldSpan = span
          strongAt = time
          heldForMarkers = lost.forMarkers
          autoLevel = lost.autoLevel
          setLabels(lost.labels)
          lessSince = nil
          markersWaitUntil = nil
          return Outcome(note: "\(ReferenceHold.text(lost.level)) \(unitName) showed after all: held again")
        }
      }
      // A level set by hand that a set-up found while the app manages the reference level: the markers' to keep.
      if adopting {
        adopting = false
        if held == nil, pending == nil, !look.auto {
          held = look.top
          heldSpan = span
          strongAt = time
          heldForMarkers = true
          autoLevel = nil
          lessSince = nil
          heldBefore = nil
          return Outcome(
            note: "\(ReferenceHold.text(look.top)) \(unitName) set by hand, found by the set-up: kept while the markers' readouts need the room, AUTO back on once they need less")
        }
      }
      if let level = held {
        if heldSpan == nil { heldSpan = span }  // resumed: the span it shows now
        // Changed another way (the tinySA's menu, a program, the tinySA restarted): the level stays as it is now.
        if look.auto || abs(look.top - level) >= Self.tolerance {
          // AUTO showing late, the app's own: not turned on another way, so no wait for the markers.
          let late = look.auto && heldForLateAuto
          let why = late ? "AUTO showed late" : look.auto ? "AUTO is back on" : "Another level was set by hand"
          endHold(look, span)
          if look.auto, !late { markersWaitUntil = time.addingTimeInterval(Self.markersWait) }
          return Outcome(note: "\(why): \(ReferenceHold.text(level)) \(unitName) no longer held")
        }
        if taken {
          endHold(look, span)
          return Outcome(note: "A program set the reference level itself: \(ReferenceHold.text(level)) \(unitName) left to it")
        }
        guard mayAct else { return Outcome() }  // nothing sent until commands can go again
        // Another span (a band chosen): the level held was for the last one's signals, so AUTO picks one for this.
        if span != heldSpan { return release(look, span, at: time, why: "Another span") }
        guard let seconds, seconds > 0 else {
          return release(look, span, at: time, why: "The hold is off in Settings")
        }
        // Up a division for a signal near the top, as AUTO would, or as far as the markers need, whichever is higher.
        var raise: (level: Double, note: String)?
        if let highest = look.highest, highest > look.top - Self.raiseWithin * look.division {
          let raised = (look.top + look.division).rounded(toPlaces: 2)
          raise = (
            raised,
            "A signal at \(ReferenceHold.text(highest)) \(unitName) near the top: raised to \(ReferenceHold.text(raised)) \(unitName) and held"
          )
        }
        if markersMayRaise, let markers, let cleared = markers.cleared(look), cleared > raise?.level ?? look.top {
          raise = (cleared, markers.raised(to: cleared, unitName: unitName))
        }
        // A label near the top that would be drawn smaller: a division up, once, from the level held.
        var forLabels = false
        if raise == nil, labelsBase == nil, !heldForMarkers, labelsMayRaise, let pressed, let labelsTop {
          let raised = (look.top + look.division).rounded(toPlaces: 2)
          raise = (raised, Self.labelsNote(pressed, labelsTop, to: raised, unitName))
          forLabels = true
        }
        if let raise {
          // A signal near the top: AUTO's own rise, held its hold time from now.
          if raise.note.hasPrefix("A signal") {
            heldForMarkers = false
            setLabels(nil)
          }
          if forLabels { setLabels(Labels(base: level, fromAuto: false)) }
          heldBefore = level
          held = raise.level
          strongAt = time
          pending = .hold(raise.level)
          pendingAt = time
          lessSince = nil
          return Outcome(action: .hold(raise.level), note: raise.note)
        }
        // Raised for the markers alone: down as soon as they need less.
        if heldForMarkers, let level = held { return lower(look, span, from: level, markers: markers, at: time) }
        // Raised for the labels: kept while they'd need it, down once they've fit under the level before for the
        // hold's time.
        if let raisedFor = labels, let level = held {
          return keepForLabels(
            look, span, from: level, raisedFor, labelsTop: labelsTop, seconds: seconds, recording: recording, at: time)
        }
        if let highest = look.highest, highest >= look.top - Self.keepWithin * look.division { strongAt = time }
        if let markers, markers.near(look) { strongAt = time }
        guard let strongAt, time.timeIntervalSince(strongAt) >= seconds else {
          waitingForRecording = false
          return Outcome()
        }
        guard !recording else {
          defer { waitingForRecording = true }
          return waitingForRecording
            ? Outcome() : Outcome(note: "Quiet for \(ReferenceHold.text(seconds)) s: AUTO back on once the recording ends")
        }
        return release(look, span, at: time, why: "Quiet for \(ReferenceHold.text(seconds)) s")
      }
      // Not holding: AUTO's rise (a higher top on AUTO, under the same span) is held there, and a level on AUTO that
      // leaves a marker in its readouts is raised and held, never one set by hand.
      let before = autoTop
      let sameSpan = lastSpan == span
      autoTop = look.auto ? look.top : nil
      lastSpan = span
      guard look.auto, let seconds, seconds > 0, mayAct, !taken else { return Outcome() }
      let level: Double
      let note: String
      if markersMayRaise, let markers, let cleared = markers.cleared(look),
        markersWaitUntil.map({ time >= $0 }) ?? true
      {
        level = cleared
        note = markers.raised(to: cleared, unitName: unitName)
        heldForMarkers = true
        autoLevel = look.top
      } else if sameSpan, let before, look.top >= before + Self.tolerance {
        level = look.top
        note = "AUTO raised the reference level from \(ReferenceHold.text(before)) to \(ReferenceHold.text(level)) \(unitName): held there"
        heldForMarkers = false
        setLabels(nil)
        autoLevel = nil
      } else if labelsMayRaise, let pressed, let labelsTop {
        level = (look.top + look.division).rounded(toPlaces: 2)
        note = Self.labelsNote(pressed, labelsTop, to: level, unitName)
        heldForMarkers = false
        autoLevel = look.top
        setLabels(Labels(base: look.top, fromAuto: true))
      } else {
        return Outcome()
      }
      lessSince = nil
      heldBefore = nil
      held = level
      heldSpan = span
      strongAt = time
      pending = .hold(level)
      pendingAt = time
      return Outcome(action: .hold(level), note: note)
    }

    static func labelsNote(_ pressed: LabelRoom.Need, _ top: Double, to level: Double, _ unitName: String) -> String {
      "The label for the peak at \(ReferenceHold.text(pressed.level)) \(unitName) would be drawn smaller, as a whole one "
        + "needs \(pressed.pixels) pixels above it (the top at \(ReferenceHold.text(top)) \(unitName)): raised a division to "
        + "\(ReferenceHold.text(level)) \(unitName) and held"
    }

    /// Held a division over `raisedFor.base` for the labels: kept while a whole label near the top would need more than
    /// a division under it to stand above its peak, and the level before taken back (AUTO, when it was AUTO's) once
    /// they've all fit under it for the hold's time. The labels' need is in levels, so the trace moving down a division
    /// doesn't change it.
    private mutating func keepForLabels(
      _ look: Look, _ span: ClosedRange<Int64>, from level: Double, _ raisedFor: Labels, labelsTop: Double?,
      seconds: TimeInterval, recording: Bool, at time: Date
    ) -> Outcome {
      if let labelsTop, labelsTop > raisedFor.base - Self.markersKeepWithin * look.division + Self.tolerance {
        labelsFitSince = nil
        strongAt = time
        return Outcome()
      }
      guard let since = labelsFitSince else {
        labelsFitSince = time
        return Outcome()
      }
      // Not in the middle of a recording, whose scale would move: once it ends.
      guard time.timeIntervalSince(since) >= seconds, !recording else { return Outcome() }
      let why = labelsTop == nil
        ? "No label near the top for \(ReferenceHold.text(seconds)) s"
        : "The peaks' labels have fit under \(ReferenceHold.text(raisedFor.base)) \(unitName) for \(ReferenceHold.text(seconds)) s"
      if raisedFor.fromAuto { return release(look, span, at: time, why: why) }
      setLabels(nil)
      heldBefore = level
      held = raisedFor.base
      strongAt = time
      pending = .hold(raisedFor.base)
      pendingAt = time
      return Outcome(
        action: .hold(raisedFor.base),
        note: "\(why): lowered to \(ReferenceHold.text(raisedFor.base)) \(unitName) (\(ReferenceHold.text(level)) \(unitName) was held)")
    }

    /// The markers' highest point and the room their readouts take under `look`'s top: nil without any.
    struct Markers {
      var highest: Double
      var room: Double
      var count: Int
      var rows: Int

      /// The lowest level, whole divisions above `look`'s, that keeps the highest marker clear of the readouts; nil
      /// when it is clear already. Whole divisions, as AUTO and the hold move it: the grid's levels stay round, and
      /// each new level is one more set of labels to read.
      func cleared(_ look: Look) -> Double? {
        let short = highest + room - look.top
        guard short > Rules.tolerance / 2 else { return nil }
        let divisions = max(1, (short / look.division - 1e-6).rounded(.up))
        return (look.top + divisions * look.division).rounded(toPlaces: 2)
      }

      /// A marker within a division of the readouts: AUTO going back on could bring it into them again.
      func near(_ look: Look) -> Bool { highest >= look.top - room - Rules.markersKeepWithin * look.division }

      /// The lowest level, in whole divisions from `look`'s, that keeps the highest marker clear of the readouts.
      func needs(_ look: Look) -> Double {
        let spare = look.top - (highest + room)
        return (look.top - (spare / look.division + 1e-6).rounded(.down) * look.division).rounded(toPlaces: 2)
      }

      func raised(to level: Double, unitName: String) -> String {
        "The tinySA's \(count) markers' readouts take \(rows) \(rows == 1 ? "row" : "rows") (\(ReferenceHold.text(room)) dB): "
          + "a marker at \(ReferenceHold.text(highest)) \(unitName) reached them, raised to \(ReferenceHold.text(level)) \(unitName) and held"
      }
    }

    static func markers(_ readouts: Readouts?, under look: Look) -> Markers? {
      guard let readouts, let room = readouts.room(look), let highest = readouts.levels.max() else { return nil }
      return Markers(highest: highest, room: room, count: readouts.levels.count, rows: readouts.rows)
    }

    /// Held for the markers alone (`heldForMarkers`): the level they need now, in whole divisions under the level held
    /// (`Markers.needs`), or AUTO's when none needs room or they'd be clear at it, after `markersSettle` of needing a
    /// division or more less. Not under a level a signal near the top keeps (AUTO's own margin).
    private mutating func lower(
      _ look: Look, _ span: ClosedRange<Int64>, from level: Double, markers: Markers?, at time: Date
    ) -> Outcome {
      var need = markers.map { $0.needs(look) } ?? autoLevel ?? -.infinity
      if let highest = look.highest {
        // A signal keeps the level a division and a half over it, as AUTO would.
        let kept = look.top - ((look.top - (highest + Self.keepWithin * look.division)) / look.division).rounded(.down)
          * look.division
        need = max(need, kept)
      }
      // AUTO's level not known (a level taken on, `adopt`): AUTO back on to find it.
      let auto = markers == nil || autoLevel.map { need <= $0 + Self.tolerance } ?? true
      let target = auto ? (autoLevel ?? need) : need
      guard level - target >= look.division - Self.tolerance else {
        lessSince = nil
        return Outcome()
      }
      guard let since = lessSince else {
        lessSince = time
        return Outcome()
      }
      guard time.timeIntervalSince(since) >= Self.markersSettle else { return Outcome() }
      lessSince = nil
      let why = markers == nil ? "No marker's readout needs room" : "The markers' readouts need less room"
      if auto { return release(look, span, at: time, why: why) }
      let lowered = need.rounded(toPlaces: 2)
      heldBefore = level
      held = lowered
      pending = .hold(lowered)
      pendingAt = time
      return Outcome(
        action: .hold(lowered),
        note: "\(why): lowered to \(ReferenceHold.text(lowered)) \(unitName) (\(ReferenceHold.text(level)) \(unitName) was held)")
    }

    /// The tinySA's level unit changed (LEVEL › UNIT): the levels before aren't this unit's. A level the hold set by hand
    /// goes back to AUTO; AUTO's own levels are looked at afresh.
    public mutating func unitChanged(at time: Date) -> Outcome {
      autoTop = nil
      lastSpan = nil
      // A level given up on and still awaited: its command, when it runs, sets it in the new unit, so AUTO goes too.
      let lost = gaveUp
      gaveUp = nil
      heldBefore = nil
      released = nil
      // One resumed from before the app last quit has no span until a picture shows it: AUTO all the same.
      guard let level = own ?? lost?.level else {
        held = nil
        strongAt = nil
        heldSpan = nil
        heldForMarkers = false
        setLabels(nil)
        autoLevel = nil
        lessSince = nil
        return Outcome()
      }
      let span = heldSpan ?? lost?.span
      held = nil
      strongAt = nil
      heldSpan = nil
      waitingForRecording = false
      heldForMarkers = false
      setLabels(nil)
      autoLevel = nil
      lessSince = nil
      lastSpan = span
      pending = .auto
      pendingAt = time
      return Outcome(action: .auto, note: "The level unit changed: AUTO back on (\(ReferenceHold.text(level)) was held)")
    }

    /// The held trace started over (Clear Peaks): a level held for the markers' readouts goes back to AUTO at once, as
    /// the markers it made room for are gone.
    public mutating func markersStartedOver(at time: Date) -> Outcome {
      if let raisedFor = labels, !raisedFor.fromAuto, let level = held {
        // Raised for the labels over a level the hold held: back to that one.
        setLabels(nil)
        heldBefore = level
        held = raisedFor.base
        strongAt = time
        pending = .hold(raisedFor.base)
        pendingAt = time
        return Outcome(
          action: .hold(raisedFor.base),
          note: "The peaks started over: lowered to \(ReferenceHold.text(raisedFor.base)) \(unitName) (\(ReferenceHold.text(level)) \(unitName) was held for their labels)")
      }
      guard held != nil, heldForMarkers || labels != nil, let span = lastSpan ?? heldSpan else { return Outcome() }
      let what = heldForMarkers ? "The markers' held trace" : "The peaks"
      let level = held
      held = nil
      strongAt = nil
      heldSpan = nil
      waitingForRecording = false
      heldForMarkers = false
      setLabels(nil)
      autoLevel = nil
      lessSince = nil
      autoTop = nil
      lastSpan = span
      pending = .auto
      pendingAt = time
      return Outcome(
        action: .auto, note: "\(what) started over: AUTO back on (\(level.map(ReferenceHold.text) ?? "?") \(unitName) was held)")
    }

    /// The hold ended without a command: the level stays as the screen shows it.
    private mutating func endHold(_ look: Look, _ span: ClosedRange<Int64>) {
      heldForLateAuto = false
      heldForMarkers = false
      setLabels(nil)
      autoLevel = nil
      lessSince = nil
      held = nil
      strongAt = nil
      heldSpan = nil
      waitingForRecording = false
      autoTop = look.auto ? look.top : nil
      lastSpan = span
    }

    /// AUTO back on: it picks the level from the next sweep (a fall then isn't a rise to hold).
    private mutating func release(_ look: Look, _ span: ClosedRange<Int64>, at time: Date, why: String) -> Outcome {
      let level = held
      let back = level.map {
        Released(
          level: $0, span: span, strongAt: strongAt, forMarkers: heldForMarkers, autoLevel: autoLevel, labels: labels)
      }
      endHold(look, span)
      released = back
      autoTop = nil
      pending = .auto
      pendingAt = time
      return Outcome(action: .auto, note: "\(why): AUTO back on (\(level.map(ReferenceHold.text) ?? "?") \(unitName) was held)")
    }

    /// The levels on the screen aren't the input's (MEASURE on, Trace 1 showing SUBTRACT): the hold stands aside,
    /// nothing raised, and a level it holds is let go with AUTO back on (`why` says what). Whatever AUTO shows next under
    /// the same span isn't taken for a rise to hold.
    public mutating func standAside(_ look: Look, at time: Date, mayAct: Bool, why: String) -> Outcome {
      lastSpan = nil
      autoTop = nil
      guard held != nil || gaveUp != nil, mayAct, pending != .auto else { return Outcome() }
      gaveUp = nil
      return release(look, look.start...look.stop, at: time, why: why)
    }

    /// AUTO sent after a level the hold set that ran but didn't show in time, nothing held: whatever the screen shows
    /// next, nothing of the hold's is left set by hand.
    private static func lateNote(_ level: Double, _ unit: String) -> String {
      "\(ReferenceHold.text(level)) \(unit) didn't show on the tinySA in time: AUTO back on"
    }

    private mutating func sendAuto(at time: Date, note: String) -> Outcome {
      autoTop = nil
      pending = .auto
      pendingAt = time
      return Outcome(action: .auto, note: note)
    }

    /// Let go of without a command (the analyzer gone, or AUTO sent as the app let go of it).
    public mutating func forget() { self = Rules() }

    /// A level set by hand, as the next picture shows it, taken on as the markers' (`heldForMarkers`), AUTO's level not
    /// known: kept while their readouts need the room, AUTO back on once they need a division less for
    /// `markersSettle`. Nothing when the picture shows AUTO, or a level is held or on its way.
    public mutating func adopt() { adopting = true }

    /// `action`, a command the hold sent, was answered (the tinySA ran it): the screen gets `patience` from the next
    /// picture to show it. A level given up on waits that long too.
    /// `at`: when it was answered, if known; its patience then counts from no earlier.
    public mutating func sent(_ action: Action, at answered: Date? = nil) {
      if pending == action, !pendingSent {
        pendingAnswered = true
        pendingAnsweredAt = answered
      } else if case .hold(let level) = action, var lost = gaveUp, lost.level == level, lost.answered == nil {
        lost.answeredNow = true
        gaveUp = lost
      }
    }
  }

  /// How long the hold lasts after the last strong signal; nil or 0 for off. Asked at each picture.
  public var holdSeconds: @Sendable () -> TimeInterval? = { nil }
  /// Whether a recording is running (the window's or a program's): AUTO isn't put back on until none is.
  public var recording: @Sendable () -> Bool = { false }
  /// Whether commands can go to the analyzer now: a tinySA on USB, its picture coming.
  public var mayAct: @Sendable () -> Bool = { false }
  /// Whether a program's session set the reference level itself: it has it until the session ends.
  public var taken: @Sendable () -> Bool = { false }
  /// Whether a program holds the analyzer or its session works with it now: the level isn't raised for the tinySA's
  /// markers meanwhile, as AUTO wouldn't have raised it.
  public var programsAtWork: @Sendable () -> Bool = { false }
  /// Sends commands to the analyzer; `done(true)` once it took them.
  public var send: (@Sendable (_ commands: [String], _ done: @escaping @Sendable (Bool) -> Void) -> Void)?
  /// The level held now (nil: none), each time it changes.
  public var onChange: (@Sendable (Double?) -> Void)?
  /// Whether the tinySA's own markers are chosen (Peaks › tinySA Markers): their points are then kept under their
  /// readouts. Asked at each picture.
  public var markersChosen: @Sendable () -> Bool = { false }
  /// The room the peaks' labels near the top need, as their layout last placed them (`labelsPlaced`), nil without
  /// labels near the top: a label that would be drawn smaller there for want of room has the level raised a division.
  /// Asked at each picture.
  public var labelRoom: LabelRoom? { lock.locked { placedRoom } }
  private var placedRoom: LabelRoom?

  /// The window's labels laid out (`LabelRoom.of`): the room they need near the top, nil with none there or no labels.
  public func labelsPlaced(_ room: LabelRoom?) { lock.locked { placedRoom = room } }
  /// Whether a raise for the labels is on its way, not shown yet: the layout keeps a label whole meanwhile rather than
  /// draw it smaller for a sweep.
  public var raisingForLabels: Bool { lock.locked { rules.raisingForLabels } }
  /// Why the levels on the screen aren't the input's ("MEASURE OIP3 is on", "Trace 1 shows SUBTRACT"), or nil: the hold
  /// stands aside while they aren't. Asked at each picture.
  public var levelsRelative: @Sendable () -> String? = { nil }
  /// The tinySA's External gain (LEVEL › EXT GAIN), nil while not known (taken as 0 dB): what it shows is the input
  /// less it. Asked at each picture.
  public var externalGain: @Sendable () -> Double? = { nil }
  /// The most the tinySA's input takes for a moment (dBm): its absolute maximum is +6 dBm continuous, so a level
  /// shown above this less the External gain can't have come in, and is a misread (a marker's yellow readout read
  /// as the trace raised the level to +40 dBm on a tinySA Ultra+ ZS406, v1.4-345).
  public static let inputLimit = 20.0

  /// The most a level read can be in `unit` before it's a misread: `inputLimit` less the External gain (nil: 0 dB), in
  /// that unit, as the labels and the markers' readouts give levels in it (+106.99 dB in dBµV, so +126.99 for no pad).
  /// Nil in a unit that isn't decibels.
  public static func raiseCap(unit: LevelUnit, externalGain: Double?) -> Double? {
    unit.offset.map { inputLimit - (externalGain ?? 0) + $0 }
  }
  /// Asks the analyzer `command` (`marker`, which runs in its shell thread and cuts no sweep) and waits for its reply,
  /// nil when none came. Called on a queue of the hold's own.
  public var ask: (@Sendable (_ command: String) -> String?)?
  /// Each list of the markers it asked for (`marker`'s reply), with when it was asked: the app's own markers read the
  /// same list (`HeldMarkers.listed`), so the tinySA is asked once.
  public var onList: (@Sendable (_ reply: String, _ asked: Date) -> Void)?

  /// How often the markers are listed while they're chosen and the hold may act. Their held peaks change only as
  /// stronger ones come and as their trace starts over, and a rise a second or two late is soon enough.
  public static let listEvery: TimeInterval = 2
  /// A list asked for this long ago with no reply yet doesn't hold up the next.
  static let listGivenUp: TimeInterval = 10

  private let lock = NSLock()
  private var rules = Rules()
  /// The markers' last list, when it was asked for, and when the next may be; the print of the graph it was asked
  /// over (`graphPrint`); the span the pictures show, and since when: a list asked for before then was another span's.
  private var listed: (readouts: Readouts, asked: Date)?
  private var listAsked: Date?
  private var nextList = Date.distantPast
  private var listedOver: UInt64?
  /// Counts the level unit's changes: a list's levels are in the unit it was asked in, so one asked before the latest
  /// change is dropped. Measured on a tinySA Ultra+ ZS406: back in dBm from V, a list taken in dBµV (a marker at 97.8) raised the
  /// level to +130 dBm.
  private var units = 0
  /// The level unit last known (`unitChanged`).
  private var knownUnit: LevelUnit?
  private var shownSpan: ClosedRange<Int64>?
  private var spanSince = Date.distantPast
  /// The room last said in the log, so it's said again only when it changes.
  private var roomSaid: String?
  /// The labels read for each fingerprint (`Graph.labelPrint`), and whether a read is under way.
  private var scales: [Int: GraphScale] = [:]
  private var reading = false
  private let readingQueue = DispatchQueue(label: "tinySA Screen reference hold labels", qos: .utility)
  private let listingQueue = DispatchQueue(label: "tinySA Screen reference hold markers", qos: .utility)

  static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "reference hold")

  public init() {}

  /// The level held now; nil when none is.
  public var held: Double? { lock.locked { rules.held } }

  /// When AUTO goes back on if nothing strong comes meanwhile (a recording running puts it later); nil when nothing is
  /// held.
  public func autoAt(holdFor seconds: TimeInterval?) -> Date? {
    lock.locked {
      guard rules.held != nil, let strongAt = rules.strongAt, let seconds, seconds > 0 else { return nil }
      return strongAt.addingTimeInterval(seconds)
    }
  }

  /// A level set by hand that a set-up found, while the app manages the reference level (tinySA Markers with the hold
  /// on): the hold's to keep for the markers' readouts or end, from the next picture (`Rules.adopt`).
  public func adopt() { lock.locked { rules.adopt() } }

  /// Picks up a hold from before the app last quit (a crash, say): `level` is kept on if the tinySA still shows it set
  /// by hand, and AUTO goes back on as usual.
  public func resume(_ level: Double) {
    lock.locked { rules.resume(level, at: Date()) }
    let unitName = lock.locked { rules.unitName }
    Self.log.notice(
      "Holding \(ReferenceHold.text(level), privacy: .public) \(unitName, privacy: .public) from before, if the tinySA still shows it")
  }

  /// A frame: what it shows of the graph is judged, and a command sent when one is due. Frames with something over the
  /// graph, or labels not read yet, are passed over.
  public func seen(_ screen: Snapshot, at time: Date) {
    // Only in a known decibel unit: the levels read off the labels are in it, and a level set by hand from numbers in
    // another (or none known) would be wrong.
    guard let unit = unit(), unit.isDecibels else { return }
    lock.locked { rules.unitName = unit.name }
    // The copy of the screen may still be stale (`Snapshot.levelsMayBeStale`): its labels over a trace at other levels.
    guard !screen.levelsMayBeStale, ScreenState.of(screen) == .graph, let graph = Graph.find(on: screen),
      graph.gridRows.count > 1,
      let manual = AnalyzerSetup.manualReference(on: screen),
      let scale = scale(for: graph.labelPrint(on: screen), graph: graph, screen: screen)
    else { return }
    // The live trace's highest point matters only while holding.
    let holding = lock.locked { rules.held != nil }
    guard let look = Self.look(on: screen, graph: graph, scale: scale, manual: manual, highest: holding) else { return }
    let (seconds, recording, mayAct, taken) = (holdSeconds(), self.recording(), self.mayAct(), self.taken())
    let markersMayRaise = !programsAtWork()
    let chosen = markersChosen()
    let readouts = markers(
      for: look, at: time, chosen: chosen, mayList: mayAct && !taken && (seconds ?? 0) > 0,
      print: Self.graphPrint(screen, graph))
    let labels = chosen ? nil : labelRoom  // the tinySA's markers or the app's labels, never both
    // In the unit the levels are read in: in dBµV, −30 dBm reads 77, so a cap in dBm took every ordinary level for a
    // misread, and the hold never raised.
    let cap = Self.raiseCap(unit: unit, externalGain: externalGain())
    let relative = levelsRelative()
    let (outcome, held, changed) = lock.locked { () -> (Outcome, Double?, Bool) in
      let before = rules.own
      rules.raiseCap = cap
      let outcome =
        relative.map { rules.standAside(look, at: time, mayAct: mayAct && !taken, why: $0) }
        ?? rules.step(
          look, at: time, holdFor: seconds, recording: recording, mayAct: mayAct, taken: taken, readouts: readouts,
          markersMayRaise: markersMayRaise, labels: labels)
      return (outcome, rules.own, rules.own != before)
    }
    sayRoom(readouts, look)
    if let note = outcome.note { Self.log.notice("\(note, privacy: .public)") }
    if changed { onChange?(held) }
    guard let action = outcome.action, let send else { return }
    send([action.command]) { [weak self] took in
      guard let self else { return }
      // Answered: the screen's patience counts from the next picture (a busy tinySA runs it late). Not confirmed
      // (refused, a keypad open, or its reply lost): it may have run all the same, or may yet, so it's left as one not
      // answered (`patienceQueued`, then `lateLimit`): a level that shows later is held again, and a level AUTO didn't
      // end is held again.
      if took {
        let answered = Date()  // the pictures' clock: when the session took each
        self.lock.locked { self.rules.sent(action, at: answered) }
      } else {
        Self.log.notice("\(action.command, privacy: .public) wasn't confirmed by the tinySA: the next pictures tell")
      }
    }
  }

  /// The markers' list for `look` while they're chosen: asked for again every `listEvery` seconds while `mayList`
  /// and the graph has changed since (`print`: a tinySA paused at its menu redraws the same graph, its markers where
  /// they were), nil until one asked for under the span the pictures show has come.
  private func markers(for look: Look, at time: Date, chosen: Bool, mayList: Bool, print: @autoclosure () -> UInt64)
    -> Readouts?
  {
    let span = look.start...look.stop
    let (readouts, due) = lock.locked { () -> (Readouts?, Bool) in
      if span != shownSpan {
        shownSpan = span
        spanSince = time
      }
      guard chosen else {
        listed = nil
        listedOver = nil
        return (nil, false)
      }
      let waiting = listAsked.map { time.timeIntervalSince($0) < Self.listGivenUp } == true
      var due = mayList && !waiting && time >= nextList
      if due {
        nextList = time.addingTimeInterval(Self.listEvery)
        let print = print()
        if print == listedOver, listed.map({ $0.asked >= spanSince }) == true {
          due = false
        } else {
          listAsked = time
          listedOver = print
        }
      }
      guard let listed, listed.asked >= spanSince, listed.readouts.fits(look) else { return (nil, due) }
      return (listed.readouts, due)
    }
    if due, let ask {
      let unitsThen = lock.locked { units }
      listingQueue.async { [weak self] in
        let asked = Date()
        let reply = ask("marker")
        let readouts = reply.flatMap(Readouts.listed)
        guard let self else { return }
        self.lock.locked {
          guard self.units == unitsThen else { return }  // asked in the unit before
          if self.listAsked == time { self.listAsked = nil }
          if let readouts { self.listed = (readouts, time) } else { self.listedOver = nil }  // asked again next time
        }
        if let reply { self.onList?(reply, asked) }
      }
    }
    return readouts
  }

  /// A print of the graph's pixels, the same while nothing on it changes.
  static func graphPrint(_ screen: Snapshot, _ graph: Graph) -> UInt64 {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for y in graph.top...min(graph.bottom, screen.height - 1) {
      let row = y * screen.width
      for x in graph.left..<min(graph.right, screen.width) {
        hash = (hash ^ UInt64(screen.pixels[row + x])) &* 0x100_0000_01b3
      }
    }
    return hash
  }

  /// The room the markers' readouts take, said in the log as it changes.
  private func sayRoom(_ readouts: Readouts?, _ look: Look) {
    let said = readouts.flatMap { readouts in
      readouts.room(look).map { room in
        "tinySA Markers: \(readouts.levels.count) on, their readouts take \(readouts.rows) "
          + "\(readouts.rows == 1 ? "row" : "rows"), so markers are kept \(ReferenceHold.text(room)) dB under the reference "
          + "level (\(Readouts.clearance(rows: readouts.rows)) pixels at "
          + "\(ReferenceHold.text(look.divisionRows ?? 0)) a division)"
      }
    }
    let changed = lock.locked { () -> Bool in
      defer { roomSaid = said }
      return said != nil && said != roomSaid
    }
    if changed, let said { Self.log.notice("\(said, privacy: .public)") }
  }

  /// What a picture shows, from its graph, its labels as read and its reference level's colour (`manual`: set by
  /// hand); with `highest`, the live trace's highest level too. Nil when the grid's divisions can't be told.
  public static func look(on screen: Snapshot, graph: Graph, scale: GraphScale, manual: Bool, highest: Bool) -> Look? {
    guard graph.gridRows.count > 1 else { return nil }
    let division = -scale.perRow * Double(graph.gridRows[1] - graph.gridRows[0])
    guard division > 0 else { return nil }
    let top = highest ? graph.traceRows(on: screen).compactMap { $0 }.min() : nil
    return Look(
      top: scale.level(atRow: Double(graph.top)).rounded(toPlaces: 2), division: division.rounded(toPlaces: 2),
      auto: !manual, highest: highest ? top.map { scale.level(atRow: Double($0)).rounded(toPlaces: 1) } : nil,
      start: scale.start, stop: scale.stop, divisionRows: Double(graph.gridRows[1] - graph.gridRows[0]))
  }

  /// The tinySA's level unit as the app knows it (`UnitWatch`), asked at each picture: the hold acts only in a decibel
  /// unit. dBm unless told.
  public var unit: @Sendable () -> LevelUnit? = { .dBm }

  /// The tinySA's level unit changed (`UnitWatch`; nil while the new one isn't known): a level the hold set by hand goes
  /// back to AUTO, as its numbers were the old unit's.
  public func unitChanged(to unit: LevelUnit?) {
    // Not known yet (a print on the screen not seen before, as it starts): nothing done, the pictures passed over
    // meanwhile (`seen`) until the tinySA's list names it. A spurious print would otherwise send AUTO and a level
    // again, cutting two sweeps, and at launch put AUTO on under a level held from before ahead of the set-up.
    guard let unit else { return }
    let changes = lock.locked { () -> (Outcome, Bool)? in
      let known = knownUnit
      knownUnit = unit
      rules.unitName = unit.name
      // The first unit known is the one the levels were in; only another one changes anything.
      guard let known, known != unit else { return nil }
      // The markers' list is in the unit before: asked again in this one.
      units += 1
      listed = nil
      listedOver = nil
      listAsked = nil
      nextList = .distantPast
      let before = rules.own
      let outcome = rules.unitChanged(at: Date())
      return (outcome, rules.own != before)
    }
    guard let (outcome, changed) = changes else { return }
    if let note = outcome.note { Self.log.notice("\(note, privacy: .public)") }
    if changed { onChange?(nil) }
    guard let action = outcome.action, let send else { return }
    send([action.command]) { _ in }
  }

  /// The markers' held trace started over (Clear Peaks): a level held for their readouts goes back to AUTO at once.
  public func markersStartedOver() {
    let (outcome, changed) = lock.locked { () -> (Outcome, Bool) in
      let before = rules.own
      let outcome = rules.markersStartedOver(at: Date())
      return (outcome, rules.own != before)
    }
    if let note = outcome.note { Self.log.notice("\(note, privacy: .public)") }
    if changed { onChange?(nil) }
    guard let action = outcome.action, let send else { return }
    send([action.command]) { _ in }
  }

  /// The app is letting go of the analyzer (quitting, lending it to another program, the analyzer gone), with `send`
  /// to its console: AUTO back on when a level is held, so the analyzer is left as it would be without the app. When
  /// AUTO doesn't go (the analyzer unplugged), the level stays held, to be picked up when the analyzer is back (the
  /// pictures then tell whether it still shows it).
  public func lettingGo(_ send: (String) -> Bool) {
    let (held, owed) = lock.locked { (rules.own, rules.autoOnItsWay) }
    guard held != nil || owed else { return }
    let was = held.map { "\(ReferenceHold.text($0)) was held" } ?? "sent before, not answered yet"
    guard send(Action.auto.command) else {
      Self.log.notice("Letting go of the tinySA: AUTO couldn't be put back on (\(was, privacy: .public))")
      return
    }
    lock.locked { rules.forget() }
    Self.log.notice("Letting go of the tinySA: AUTO back on (\(was, privacy: .public))")
    if held != nil { onChange?(nil) }
  }

  /// The labels for `print`: read before (by this process, or another, on disk), or read now on a queue of their own,
  /// nil meanwhile.
  private func scale(for print: Int, graph: Graph, screen: Snapshot) -> GraphScale? {
    let known = lock.locked { () -> GraphScale? in
      if let scale = scales[print] { return scale }
      if LabelCache.enabled, let scale = LabelCache.shared.scale(for: print) {
        scales[print] = scale
        return scale
      }
      return nil
    }
    if let known { return known }
    let start = lock.locked { () -> Bool in
      guard !reading else { return false }
      reading = true
      return true
    }
    guard start else { return nil }
    readingQueue.async { [weak self] in
      let scale = GraphScale.read(graph, on: screen)
      guard let self else { return }
      self.lock.locked {
        self.reading = false
        guard let scale else { return }
        if self.scales.count > 32 { self.scales.removeAll() }
        self.scales[print] = scale
      }
      if let scale, LabelCache.enabled { LabelCache.shared.store(scale, for: print) }
    }
    return nil
  }

  /// A level for a command and the log: "20", "-12.5".
  public static func text(_ value: Double) -> String {
    let rounded = value.rounded(toPlaces: 2)
    if rounded == rounded.rounded() { return String(Int(rounded)) }
    return String(format: "%.2f", rounded).replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
  }
}

extension Double {
  /// Rounded to `places` decimal places.
  fileprivate func rounded(toPlaces places: Int) -> Double {
    let scale = pow(10, Double(places))
    return (self * scale).rounded() / scale
  }
}
