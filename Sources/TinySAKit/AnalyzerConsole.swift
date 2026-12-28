import Foundation

/// The analyzer's console, for other programs: which commands tinySA Screen passes on (all but those that would take
/// the console from it), how long each may take, and how the analyzer says it refused one.
public enum AnalyzerConsole {
  /// Commands not passed on: they'd stop or take over the console tinySA Screen keeps (its live screen, binary
  /// replies it reads its own way), or put the analyzer out of reach (a reset, the bootloader), or erase its
  /// calibration. `screenshot` and `escape` stand in for `capture` and for taps on a keypad.
  public static let withheld: Set<String> = [
    "refresh", "capture", "scanraw", "reset", "dfu", "clearconfig", "touchcal", "touchtest",
  ]

  /// Why tinySA Screen won't pass a command on, or nil when it will: one command a line, as typed at the console.
  public static func problem(with line: String) -> String? {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    if trimmed.isEmpty { return "The command is empty." }
    if trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
      return "Send one command per line, without control characters."
    }
    if trimmed.count > 200 { return "The command is longer than 200 characters." }
    let word = trimmed.split(separator: " ").first.map { $0.lowercased() } ?? ""
    if withheld.contains(word) {
      switch word {
      case "capture", "scanraw": return "\"\(word)\" isn't sent because its reply is binary. Use screenshot for the screen."
      case "refresh": return "\"refresh\" isn't sent because \(Edition.name) manages the live screen itself."
      default: return "\"\(word)\" isn't sent because it could make the tinySA unreachable or erase its settings."
      }
    }
    return nil
  }

  /// How long a command may take: `waitscan N` waits for N sweeps (long ones, a slow RBW), `data` and `frequencies`
  /// send hundreds of lines (and wait for a sweep's end), the rest answer at once.
  public static func timeout(for line: String) -> TimeInterval {
    let words = line.split(separator: " ")
    switch words.first?.lowercased() {
    case "waitscan":
      let sweeps = words.count > 1 ? max(1, Int(words[1]) ?? 1) : 1
      return 30 * Double(sweeps)
    case "wait" where words.count == 1: return 30  // a sweep, as waitscan 1
    case "wait": return (Double(words[1]) ?? 0) + 10  // that many seconds, the shell answering after them
    case "data", "frequencies", "scan": return 30
    default: return 10
    }
  }

  /// Whether a command only reads (the analyzer's levels, frequencies, version): sent again, it does no harm.
  public static func onlyReads(_ line: String) -> Bool {
    let words = line.split(separator: " ")
    switch words.first?.lowercased() {
    case "data", "frequencies", "version", "info", "vbat", "status": return true
    case "sweep", "marker", "trace", "leveloffset", "correction", "rbw", "attenuate", "ext_gain", "sweeptime":
      return words.count == 1
    default: return false
    }
  }

  /// Whether a command sets something that starts no trace's hold over: the reference level (`trace reflevel`, AUTO or
  /// a level), which only moves the graph's scale. The Ref level hold sends it often (its room under the markers'
  /// readouts comes down 3 s after they need less), and counted as a setting changed, each one made the markers' probe
  /// read refused and their model start over, every level due postponed a Peak hold time.
  public static func keepsTraces(_ line: String) -> Bool {
    if ActiveMarker.commands.contains(line) { return true }  // a marker alone
    let words = line.lowercased().split(separator: " ")
    return words.count == 3 && words[0] == "trace" && words[1] == "reflevel"
  }

  /// Whether a command sets the attenuation (`attenuate` with a level or `auto`), which the noise floor moves with: the
  /// tinySA takes its attenuation off what it shows, its own noise too. AUTO starts at 30 dB (firmware v1.4-345's
  /// `set_auto_attenuation`) and comes down after a sweep.
  public static func setsAttenuation(_ line: String) -> Bool {
    let words = line.lowercased().split(separator: " ")
    return words.count > 1 && words[0] == "attenuate"
  }

  /// Whether a command sets the span (`sweep` with frequencies, `span`, `center`, `start`, `stop`, `points`, `scan`):
  /// after it the span is what the analyzer made of it, read back with `sweep`.
  public static func setsSpan(_ line: String) -> Bool {
    let words = line.split(separator: " ")
    switch words.first?.lowercased() {
    case "sweep": return words.count > 1
    case "scan", "span", "center", "start", "stop", "points": return words.count > 1
    default: return false
    }
  }

  /// Whether a command may change the span or its points another way: a menu's buttons pressed (ZERO SPAN, MARKER ›
  /// SPAN, SWEEP POINTS), another mode (leaving the signal generator sets the analyzer's defaults), a keypad's value
  /// set, a preset loaded. The span said before isn't known to hold after one.
  public static func mayChangeSpan(_ line: String) -> Bool {
    if ActiveMarker.pressesDelete(line) { return false }  // MARKER › MODIFY MARKERS › DELETE: a marker alone
    let words = line.split(separator: " ")
    switch words.first?.lowercased() {
    case "menu", "mode", "text", "load", "recall": return words.count > 1
    default: return false
    }
  }

  /// Whether a command presses PAUSE, a toggle: the top menu's first button, or DISPLAY › PAUSE SWEEP (firmware
  /// v1.4-109 to v1.4-345).
  public static func pressesPause(_ line: String) -> Bool {
    let words = line.split(separator: " ").map { $0.lowercased() }
    return words == ["menu", "1"] || words == ["menu", "6", "1"]
  }

  /// Whether a command leaves a sweep's measuring and drawing as they were: one that only reads, or sets what's shown (a
  /// trace's calc, a marker, a level offset), pauses or resumes. Others (a span, RBW, a sweep time, another menu) may
  /// change them.
  public static func keepsSweepTiming(_ line: String) -> Bool {
    if onlyReads(line) || waitsForSweeps(line) { return true }
    let words = line.split(separator: " ").map { $0.lowercased() }
    switch words.first {
    case "calc", "marker", "trace", "pause", "resume", "refresh", "capture", "leveloffset", "ext_gain", "wait": return true
    // `menu` alone closes a menu, the top menu's PAUSE, and MARKER › MODIFY MARKERS › DELETE.
    case "menu": return words.count == 1 || words == ["menu", "1"] || ActiveMarker.pressesDelete(line)
    default: return false
    }
  }

  /// Whether a reply is a `data` read's numbers and nothing else, at least two lines of them. A tinySA lists a level
  /// a line. A NanoVNA lists a point a line, its real and imaginary parts with a space between them (NanoVNA-D prints
  /// "%f %f"), so from one each line is two numbers, never one.
  public static func isNumberList(_ reply: String, from instrument: Instrument = .tinySA) -> Bool {
    let lines = reply.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
    guard lines.count >= 2 else { return false }
    switch instrument {
    case .tinySA:
      return lines.allSatisfy { Double($0) != nil }
    case .nanoVNA:
      return lines.allSatisfy { line in
        let numbers = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
        return numbers.count == 2 && numbers.allSatisfy { Double($0) != nil }
      }
    }
  }

  /// Whether a command makes the analyzer sweep before it answers: `waitscan`, and `wait` alone (one sweep; `wait N`
  /// waits N seconds). The firmware runs both in its shell's own thread, with no keypad check, until the sweep pauses
  /// again (v1.4-345, main.c cmd_waitscan and cmd_wait). With a keypad open no sweep runs, so the shell reads nothing
  /// more, its console deaf until a touch on the tinySA closes the keypad: refused then.
  public static func waitsForSweeps(_ line: String) -> Bool {
    let words = line.split(separator: " ")
    switch words.first?.lowercased() {
    case "waitscan": return true
    case "wait": return words.count == 1
    default: return false
    }
  }

  /// A press of the analyzer's touch screen a program typed: `touch x y` puts it down (and moves it), `release` lets it
  /// go. While it's down the analyzer stops sweeping and waits for the release (ui.c touch_wait_release).
  public enum RemoteTouch: Equatable {
    case down(x: Int, y: Int)
    case up
  }

  /// `touch x y` or `release` (with its pixel or none); nil for any other line, `touchcal` and `touchtest` among them,
  /// and for a `touch` without just its pixel, which the firmware ignores (v1.4-345, main.c cmd_touch).
  public static func remoteTouch(_ line: String) -> RemoteTouch? {
    let words = line.split(separator: " ")
    switch words.first?.lowercased() {
    case "touch":
      guard words.count == 3, let x = Int(words[1]), let y = Int(words[2]) else { return nil }
      return .down(x: x, y: y)
    case "release": return .up
    default: return nil
    }
  }

  /// Whether the firmware runs a command in its sweep thread (v1.4-333's CMD_WAIT_MUTEX), not its shell's. Such a
  /// command waits for the sweep running to break off after its current point, and runs once the sweep returns: sent
  /// while a sweep is measured, it cuts that sweep short, its first points already in the levels (written in place).
  /// Sent while a sweep is being drawn, it runs before the next measures anything (that one breaks off at its first
  /// point, the point thrown away, and starts again). The shell's own (status, marker, frequencies, version, info…)
  /// answer at once and cut nothing.
  public static func runsInTheSweepThread(_ line: String) -> Bool {
    let word = line.split(separator: " ").first?.lowercased() ?? ""
    return sweepThread.contains(word) || (word.count == 1 && "yivabtkespwodfuqgnzrchx".contains(word))
  }

  static let sweepThread: Set<String> = [
    "data", "scan", "hop", "channel", "usart", "ui", "vbat", "sd_list", "sd_delete", "fwupdate", "freq", "zero",
    "sweep", "pause", "restart", "resume", "recall", "trace", "measure", "usart_cfg", "actual_freq", "freq_corr",
    "attenuate", "level", "sweeptime", "rbw", "mode", "spur", "avoid", "lna", "direct", "ultra", "calc", "scanraw",
    "sd_read", "touchcal", "touchtest", "selftest", "capture", "menu",
  ]

  /// How the analyzer refused a command, from its reply: nil when it didn't. "keypad active" while a keypad is open
  /// (firmware v1.4-260 on), "usb disk mode active", "firmware update active", the command echoed back with "?" when
  /// it doesn't know it (or its arguments), or its usage when it can't take what it was given.
  public static func refusal(_ reply: String, to line: String) -> (code: ControlReply.Code, reason: String)? {
    let lower = reply.lowercased()
    if lower.contains("keypad active") { return (.keypad, "A keypad is open on the tinySA, so it refused \"\(line)\".") }
    for phrase in ["usb disk mode active", "firmware update active"] where lower.contains(phrase) {
      return (.refused, "The tinySA refused \"\(line)\". It said \"\(phrase)\".")
    }
    let word = line.split(separator: " ").first.map(String.init) ?? line
    let lastLine = reply.split(whereSeparator: \.isNewline).last.map(String.init) ?? reply
    if lastLine.trimmingCharacters(in: .whitespaces) == "\(word)?" {
      return (.refused, "The tinySA doesn't recognize \"\(word)\" or its arguments.")
    }
    // Its usage: a refusal when the command had arguments (firmware v1.4-333 answers a value it can't take, `rbw 9999`
    // or `calc 9 maxh`, with its usage and then what it's set to), or when nothing but the usage came back (`data`
    // alone). A setting read back (the command alone: `rbw`, `sweeptime`; `calc` with a trace's number, `calc 2`)
    // says its usage, then its value: a reply. So does a lone "?", which asks for the usage.
    let lines = reply.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
    if let usage = lines.first, usage.lowercased().hasPrefix("usage:") {
      let arguments = line.split(separator: " ").dropFirst()
      let asksUsage = arguments.count == 1 && arguments.first == "?"
      let readsTrace = word.lowercased() == "calc" && arguments.count == 1 && (1...4).contains(Int(arguments.first!) ?? 0)
      if !asksUsage, !readsTrace, !arguments.isEmpty || lines.count == 1 {
        return (.refused, "The tinySA wants other arguments: \(usage)")
      }
    }
    return nil
  }
}

/// Commands sent through tinySA Screen, as they went: each one's reply and the Mac's time before and after it, up to
/// one the analyzer refused (or one held back for a keypad), when one was.
public struct ConsoleRun: Sendable, Equatable {
  public struct Sent: Sendable, Equatable {
    public var command: String
    public var reply: String
    public var t0: Date
    public var t1: Date
    /// For a `data` read over the live screen: which sweep it read, counting those the screen showed (a gap in them
    /// is sweeps gone by unread).
    public var sweep: Int?

    public init(command: String, reply: String, t0: Date, t1: Date, sweep: Int? = nil) {
      self.command = command
      self.reply = reply
      self.t0 = t0
      self.t1 = t1
      self.sweep = sweep
    }
  }
  public var sent: [Sent] = []
  /// The command that wasn't done, and why.
  public var stopped: (index: Int, code: ControlReply.Code, reason: String)?
  /// Each command refused (or not done), by its place: the one it stopped at, or every one when it kept going.
  public var refused: [Int: (code: ControlReply.Code, reason: String)] = [:]

  public static func == (a: ConsoleRun, b: ConsoleRun) -> Bool {
    a.sent == b.sent && a.stopped?.index == b.stopped?.index && a.stopped?.code == b.stopped?.code
      && a.stopped?.reason == b.stopped?.reason
  }
}
