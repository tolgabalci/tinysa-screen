import Foundation
import os

/// Keeps the tinySA's attenuation automatic but calm: Settings › Recommended Setup › Attenuation hold.
///
/// On AUTO (LEVEL › ATTENUATE › AUTO) firmware v1.4-333 aims the strongest level at its mixer at −35 dBm, and moves the
/// attenuation once a second whenever it's more than 5 dB off (sa_core.c, after each sweep). A burst raises it, and its
/// end lowers it again a second later, so the noise floor and the whole trace jump with every burst. Turned back on,
/// AUTO starts at 30 dB (set_auto_attenuation) and comes down a second later.
///
/// While the tinySA is on AUTO, the hold does AUTO's job by hand: it sets the attenuation the signals need, raises it
/// at once when a signal's level at the mixer reaches near compression (`InputLimits.nearCompression`), to keep it the
/// hysteresis under, and lowers it only once the signals have needed less, by the hysteresis or more, for the hold's
/// time and no recording runs. AUTO itself never goes back on while the app has the tinySA, as its 30 dB start would
/// lift the floor for a second each time. The attenuation the signals need comes from the specification's compression
/// point and the level at the input (`InputLimits.attenuation(for:)`), not from a level chosen for one set-up.
///
/// It never touches an attenuation someone else set by hand (until AUTO is on again), stands aside while a program set
/// it, and puts AUTO back on as the app lets go of the tinySA, or when it's turned off in Settings.
public final class AttenuationHold: @unchecked Sendable {
  /// A command for the analyzer.
  public enum Action: Equatable, Sendable {
    /// Set by hand at `level`; `fromAuto` the level AUTO was at, when it was on (`attenuate` acts only on a value other
    /// than the one in use, so on AUTO at the same level another goes first).
    case hold(Double, fromAuto: Double?)
    /// AUTO back on.
    case auto

    public var commands: [String] {
      switch self {
      case .hold(let level, let from):
        let a = Int(level.rounded())
        if let from, Int(from.rounded()) == a {
          return ["attenuate \(a < Int(InputLimits.mostAttenuation) ? a + 1 : a - 1)", "attenuate \(a)"]
        }
        return ["attenuate \(a)"]
      case .auto: return ["attenuate auto"]
      }
    }
  }

  /// What a sweep led to: a command to send, and what to say in the log.
  public struct Outcome: Equatable, Sendable {
    public var action: Action?
    public var note: String?
    /// A setting that differs from the level held was read once: the tinySA is asked for its attenuation to settle it.
    public var askBack = false

    public init(action: Action? = nil, note: String? = nil, askBack: Bool = false) {
      self.action = action
      self.note = note
      self.askBack = askBack
    }
  }

  /// The decisions, from what the sweeps show and when: no analyzer and no clock of its own, so tests drive it.
  public struct Rules: Equatable, Sendable {
    /// The attenuation held (set by hand by the hold); nil when none is.
    public private(set) var held: Double?
    /// A level sent and not on the panel yet, when it went, and the sweeps since.
    private var pending: Double?
    private var pendingAt: Date?
    private var pendingSweeps = 0
    /// When the tinySA was asked for its attenuation after the level on its way had had its time, and the setting reads
    /// then: a read after it is its answer.
    private var askedAt: Asked?
    private struct Asked: Equatable, Sendable {
      var time: Date
      var reads: Int
    }
    /// Since when the signals have needed less than the level held, and the most they needed since.
    public private(set) var quietSince: Date?
    private var spellMost = 0.0
    /// A level someone else set by hand: left alone until AUTO is on again.
    public private(set) var leftAlone = false
    /// Waiting for a recording to end before lowering (said once).
    private var waitingForRecording = false
    /// A setting read that differs from the level held, and how many reads there had been then: the level stays the
    /// hold's until a later read agrees (a stale frame or a misread of the panel ends nothing).
    private var doubt: Doubt?

    private struct Doubt: Equatable, Sendable {
      var attenuation: Double
      var auto: Bool
      var reads: Int
    }
    /// After giving up on a level it set (and putting AUTO back): not taking AUTO over again before then.
    private var retakeAfter: Date?
    /// The setting as the hold last saw it, and as it was when the level on its way was sent: a reading of that is the
    /// analyzer before the command, not someone else's level.
    private var lastSeen: Doubt?
    private var pendingBefore: Doubt?
    /// Whether a level set by hand other than the one on its way and the one before it was read while it was on its
    /// way: someone else's level may be on the analyzer, so nothing is sent over it, AUTO least of all.
    private var foreignSeen = false

    /// Whether a level set by hand that isn't the hold's was read and not yet settled: letting go sends no AUTO over it.
    public var handLevelInDoubt: Bool { foreignSeen || doubt.map { !$0.auto } ?? false }

    /// How long a level sent may take to show before the hold gives it up: this long, and this many sweeps. The panel is
    /// read with the Mac's text recognition, a read at a time, and the tinySA's own read back of it (`attenuate`) waits
    /// for a drawing, each of which takes seconds on a loaded Mac. Measured on a tinySA Ultra+ ZS406: 4 dB showed on the
    /// tinySA 4 s after it was sent, and the hold, counting 10 s alone, gave it up 10.5 s after.
    public static let patience: TimeInterval = 10
    public static let patienceSweeps = 10
    /// Levels closer than this are the same (the panel shows half decibels).
    public static let tolerance = 0.25

    public init() {}

    /// Holding `level` from before (the app quit without letting go): kept if the panel shows it set by hand.
    public mutating func resume(_ level: Double) {
      held = level
      pending = level
      pendingAt = nil
    }

    /// A sweep at `time`: the input as the panel shows it (nil: not known), the strongest level at the tinySA's input
    /// (nil: no signal), `clipped` when it was drawn at the graph's top line (it may be higher). `seconds`: the hold's
    /// time (nil or 0: off); `recording`: a recording runs (nothing lowered until it ends); `mayAct`: commands can go to
    /// the analyzer now; `taken`: a program set the attenuation itself; `waiting`: the attenuation check runs, which
    /// puts the attenuation back as it found it, so the hold keeps its level and waits; `reads`: how many times the
    /// setting has been read (`InputWatch.Sweep.settingReads`).
    public mutating func step(
      _ setting: InputSetting?, strongest: Double?, clipped: Bool = false, at time: Date, holdFor seconds: TimeInterval?,
      recording: Bool, mayAct: Bool, taken: Bool = false, waiting: Bool = false, reads: Int = 0
    ) -> Outcome {
      guard let setting, !setting.lna, !waiting else { return Outcome() }
      lastSeen = Doubt(attenuation: setting.attenuation, auto: setting.auto, reads: reads)
      // A level on its way: the panel is believed once it shows it, or once it has had time to.
      if let level = pending {
        let shows = !setting.auto && abs(setting.attenuation - level) < Self.tolerance
        if pendingAt != nil { pendingSweeps += 1 }
        // A level set by hand that is neither the one on its way nor the one before it was sent: someone else's (the
        // person set it at the analyzer meanwhile). Once a second, later reading agrees (the read back asked for is the
        // analyzer's own word), it's theirs, left as it is, and nothing is sent over it, AUTO least of all.
        let before = pendingBefore.map { !$0.auto && abs($0.attenuation - setting.attenuation) < Self.tolerance } ?? false
        var ask = false
        if !shows, !setting.auto, !before, pendingAt != nil {
          foreignSeen = true
          let seen = Doubt(attenuation: setting.attenuation, auto: false, reads: reads)
          if let first = doubt, !first.auto, abs(first.attenuation - seen.attenuation) < Self.tolerance {
            if reads > first.reads {
              end()
              leftAlone = true
              return Outcome(
                note: "\(Self.text(setting.attenuation)) dB was set by hand while \(Self.text(level)) dB was on its way: left as it is, no longer held")
            }
          } else {
            doubt = seen
            ask = true
          }
        } else if !shows {
          // Anything else (unreadable, AUTO, the level from before): what's on the analyzer is the hold's or AUTO's.
          doubt = nil
        }
        if shows {
          pending = nil
          pendingAt = nil
          foreignSeen = false
        } else if let at = pendingAt, time.timeIntervalSince(at) < Self.patience || pendingSweeps < Self.patienceSweeps {
          return Outcome(askBack: ask)
        } else if pendingAt != nil, askedAt.map({ reads <= $0.reads }) ?? true {
          // Its time and sweeps over: the tinySA's own word asked for, and waited for (each read takes seconds on a busy
          // Mac), asked again when none came for another `patience`. Given up only once a read after the ask still
          // doesn't show it. Up to 1.7 it was given up on the clock, and AUTO's jumping came back on a busy Mac.
          if let asked = askedAt, time.timeIntervalSince(asked.time) < Self.patience { return Outcome(askBack: ask) }
          askedAt = Asked(time: time, reads: reads)
          return Outcome(askBack: true)
        } else if pendingAt == nil {
          // Resumed: the panel didn't show the level from before.
          pending = nil
          held = nil
        } else if foreignSeen {
          // Given up, and a level set by hand that isn't the hold's was read meanwhile, if never twice alike (a misread
          // between): it may be someone's, so it's left as it is and nothing is sent.
          end()
          leftAlone = true
          return Outcome(
            note: "\(Self.text(level)) dB didn't show on the tinySA, and another level set by hand was read meanwhile: left as it is, no longer held")
        } else if before, let old = pendingBefore {
          // Given up, the analyzer still showing the level by hand from before it was sent: the hold's own, or the same
          // level set again by hand, which can't be told apart. It's on the analyzer either way, so it's held, and
          // nothing is sent.
          end()
          held = old.attenuation
          return Outcome(
            note: "\(Self.text(level)) dB didn't show on the tinySA, which still shows \(Self.text(old.attenuation)) dB set by hand: \(Self.text(old.attenuation)) dB held, nothing sent")
        } else {
          // Given up, every reading unreadable, AUTO or AUTO's from before: the level it sent may be on the tinySA all
          // the same, set by hand with nothing holding it, so AUTO goes back on, and AUTO isn't taken over again for a
          // while.
          end()
          leftAlone = false
          retakeAfter = time.addingTimeInterval(Self.patience)
          return set(.auto, at: time, note: "\(Self.text(level)) dB didn't show on the tinySA: hold given up, AUTO back on")
        }
      }
      let need = strongest.map { InputLimits.settable(for: $0) } ?? 0
      if let level = held {
        // Changed another way (the tinySA's menu, a program, a reset): left as it is now, once two reads agree. One read
        // alone may be a stale frame or a misread: the level stays the hold's, and the tinySA is asked.
        if setting.auto || abs(setting.attenuation - level) >= Self.tolerance {
          let seen = Doubt(attenuation: setting.attenuation, auto: setting.auto, reads: reads)
          if let first = doubt, first.auto == seen.auto, abs(first.attenuation - seen.attenuation) < Self.tolerance {
            guard reads > first.reads else { return Outcome() }
          } else {
            doubt = seen
            return Outcome(askBack: true)
          }
          end()
          leftAlone = !setting.auto
          return Outcome(
            note: setting.auto
              ? "AUTO is back on: \(Self.text(level)) dB no longer held"
              : "Another attenuation was set by hand: \(Self.text(level)) dB no longer held, \(Self.text(setting.attenuation)) dB left as it is")
        }
        doubt = nil
        if taken {
          end()
          leftAlone = true
          return Outcome(note: "A program set the attenuation itself: \(Self.text(level)) dB left to it")
        }
        guard mayAct else { return Outcome() }
        guard let seconds, seconds > 0 else {
          end()
          return set(.auto, at: time, note: "The hold is off in Settings: AUTO back on (\(Self.text(level)) dB was held)")
        }
        // Near compression at the level held: raised at once, to keep it the hysteresis under.
        if let strongest, strongest - setting.attenuation >= InputLimits.nearCompression(lna: false),
          need > level + Self.tolerance
        {
          quietSince = nil
          return hold(
            need, fromAuto: nil, at: time,
            note: "A signal at \(Self.text(strongest)) dBm at the input nears compression: attenuation raised to \(Self.text(need)) dB and held")
        }
        // Lowered once the signals have needed less, by the hysteresis or more, for the hold's time.
        guard need <= level - InputLimits.hysteresis, !clipped else {
          quietSince = nil
          waitingForRecording = false
          return Outcome()
        }
        guard let since = quietSince else {
          quietSince = time
          spellMost = need
          return Outcome()
        }
        spellMost = max(spellMost, need)
        guard time.timeIntervalSince(since) >= seconds else { return Outcome() }
        guard !recording else {
          defer { waitingForRecording = true }
          return waitingForRecording
            ? Outcome() : Outcome(note: "Quiet for \(Self.text(seconds)) s: the attenuation comes down once the recording ends")
        }
        let lowered = spellMost
        quietSince = nil
        waitingForRecording = false
        return hold(
          lowered, fromAuto: nil, at: time,
          note: "Quiet for \(Self.text(seconds)) s: attenuation lowered to \(Self.text(lowered)) dB (\(Self.text(level)) dB was held)")
      }
      // Not holding: AUTO taken over, by hand at the level the signals need. A level someone set by hand is theirs.
      guard setting.auto else {
        leftAlone = true
        return Outcome()
      }
      leftAlone = false
      guard let seconds, seconds > 0, mayAct, !taken, retakeAfter.map({ time >= $0 }) ?? true else { return Outcome() }
      retakeAfter = nil
      return hold(
        need, fromAuto: setting.attenuation, at: time,
        note: "AUTO attenuation at \(Self.text(setting.attenuation)) dB: set by hand at \(Self.text(need)) dB and held, as the signals need")
    }

    private mutating func hold(_ level: Double, fromAuto: Double?, at time: Date, note: String) -> Outcome {
      held = level
      return set(.hold(level, fromAuto: fromAuto), at: time, note: note)
    }

    private mutating func set(_ action: Action, at time: Date, note: String) -> Outcome {
      if case .hold(let level, _) = action {
        pending = level
        pendingAt = time
        pendingSweeps = 0
        askedAt = nil
        pendingBefore = lastSeen
        doubt = nil
        foreignSeen = false
      }
      return Outcome(action: action, note: note)
    }

    private mutating func end() {
      held = nil
      doubt = nil
      foreignSeen = false
      pending = nil
      pendingAt = nil
      quietSince = nil
      waitingForRecording = false
    }

    /// Let go of without a command (AUTO sent as the app let go, or the analyzer gone).
    public mutating func forget() { self = Rules() }

    static func text(_ value: Double) -> String { InputLimits.text(value, signed: false) }
  }

  /// How long the hold waits after the signals need less; nil or 0 for off. Asked at each sweep.
  public var holdSeconds: @Sendable () -> TimeInterval? = { nil }
  /// Whether a recording is running: the attenuation isn't lowered until none is.
  public var recording: @Sendable () -> Bool = { false }
  /// Whether commands can go to the analyzer now: a tinySA on USB, its picture coming.
  public var mayAct: @Sendable () -> Bool = { false }
  /// Whether a program's session set the attenuation itself.
  public var taken: @Sendable () -> Bool = { false }
  /// Whether the attenuation check runs: the hold waits meanwhile.
  public var waiting: @Sendable () -> Bool = { false }
  /// Asks the tinySA for its attenuation (`attenuate`, between drawings), its reply going to the setting
  /// (`InputWatch.confirmed`): to settle a read that differs from the level held.
  public var askBack: (@Sendable () -> Void)?
  /// Sends commands to the analyzer.
  public var send: (@Sendable (_ commands: [String]) -> Void)?
  /// The attenuation held now (nil: none), each time it changes.
  public var onChange: (@Sendable (Double?) -> Void)?

  private let lock = NSLock()
  /// Under `lock` (internal so tests can set a state up).
  var rules = Rules()

  static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "attenuation hold")

  /// The attenuation in use from `attenuate`'s reply (its usage, then the value): the tinySA's own word on a level the
  /// hold set, read between drawings, when the panel's picture is slow to say it. Nil for another reply.
  public static func readBack(_ reply: String) -> Double? { AnalyzerSetup.value(in: reply, unit: "") }

  // MARK: A test's offset (debug builds only)

  /// Whether this is a debug build: only then is `testOffset` taken from the environment.
  #if DEBUG
    static let debugBuild = true
  #else
    static let debugBuild = false
  #endif

  /// The decibels a test adds to the hold's view of the input level, so ordinary bursts count as near overload
  /// and the real attenuator steps: TINYSA_SCREEN_HOLD_TEST_OFFSET in a debug build's environment. 0 in a release
  /// build, whatever the environment says, and for anything that isn't a number.
  public static func testOffset(environment: [String: String], debug: Bool) -> Double {
    guard debug, let text = environment["TINYSA_SCREEN_HOLD_TEST_OFFSET"], let offset = Double(text), offset.isFinite
    else { return 0 }
    return offset
  }

  /// This process's offset, read once.
  static let testOffset = testOffset(environment: ProcessInfo.processInfo.environment, debug: debugBuild)
  /// Said once in the log while it's in force.
  private var offsetSaid = false

  public init() {}

  /// The attenuation held now; nil when none is.
  public var held: Double? { lock.locked { rules.held } }

  /// Picks up a hold from before the app last quit: `level` kept if the panel still shows it set by hand.
  public func resume(_ level: Double) {
    lock.locked { rules.resume(level) }
    Self.log.notice("Holding \(Rules.text(level), privacy: .public) dB from before, if the tinySA still shows it")
  }

  /// A sweep (`InputWatch`): judged, and a command sent when one is due.
  public func seen(_ sweep: InputWatch.Sweep) {
    // Levels in a unit not known or not decibels, or one no real signal could have (a misread): nothing done on them.
    guard sweep.unitOffset != nil, sweep.plausible else { return }
    // A test's offset (debug builds only), on the hold's view alone: the warnings and the message go by the
    // levels as they are.
    let offset = Self.testOffset
    if offset != 0, !lock.locked({ offsetSaid }) {
      lock.locked { offsetSaid = true }
      Self.log.notice(
        "TINYSA_SCREEN_HOLD_TEST_OFFSET is in force: the attenuation hold takes every input level as \(InputLimits.text(offset), privacy: .public) dB higher")
    }
    let strongest = sweep.strongestInput.map { $0 + offset }
    let clipped = sweep.inputTops.contains { $0.clipped }
    let (seconds, recording, mayAct, taken, waiting) =
      (holdSeconds(), self.recording(), self.mayAct(), self.taken(), self.waiting())
    let (outcome, held, changed) = lock.locked { () -> (Outcome, Double?, Bool) in
      let before = rules.held
      let outcome = rules.step(
        sweep.setting, strongest: strongest, clipped: clipped, at: sweep.time, holdFor: seconds, recording: recording,
        mayAct: mayAct, taken: taken, waiting: waiting, reads: sweep.settingReads)
      return (outcome, rules.held, rules.held != before)
    }
    if outcome.askBack { askBack?() }
    if let note = outcome.note { Self.log.notice("\(note, privacy: .public)") }
    if changed { onChange?(held) }
    if let action = outcome.action { send?(action.commands) }
  }

  /// The app is letting go of the analyzer (quitting, lending it to another program), with `send` to its console:
  /// AUTO back on when an attenuation is held, so the tinySA is left as it would be without the app. When AUTO doesn't
  /// go (the analyzer unplugged), the level stays held, to be picked up when it's back.
  public func lettingGo(_ send: (String) -> Bool) {
    guard let (held, inDoubt) = lock.locked({ rules.held.map { ($0, rules.handLevelInDoubt) } }) else { return }
    // A level set by hand that isn't the hold's was just read, not yet settled: it may be the person's, and AUTO
    // isn't sent over it.
    if inDoubt {
      lock.locked { rules.forget() }
      Self.log.notice("Letting go of the tinySA: AUTO attenuation not put back, as another level set by hand was just read (\(Rules.text(held), privacy: .public) dB was held)")
      onChange?(nil)
      return
    }
    guard send(Action.auto.commands[0]) else {
      Self.log.notice("Letting go of the tinySA: AUTO attenuation couldn't be put back on (\(Rules.text(held), privacy: .public) dB was held)")
      return
    }
    lock.locked { rules.forget() }
    Self.log.notice("Letting go of the tinySA: AUTO attenuation back on (\(Rules.text(held), privacy: .public) dB was held)")
    onChange?(nil)
  }
}
