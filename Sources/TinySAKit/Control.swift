import Foundation

/// A request to tinySA Screen: a JSON object on one line, sent to the open app's control socket
/// (`Integration.controlSocket`) or carried out by the command line itself when the app isn't open.
public struct ControlRequest: Codable, Equatable, Sendable {
  /// "record", "capture", "screenshot", "sweep", "peaks", "send", "status" or "version".
  public var command: String
  /// How long to record; for capture, how many of the kept seconds (all of them when nil).
  public var seconds: Double?
  /// Where to write the GIF or PNG: an absolute path. For peaks, a picture of the screen labelled with its own peaks.
  public var output: String?
  /// GIF pixels to each pixel of the screen: 1 or 2 (the default).
  public var scale: Int?
  /// The date and the time under the screen (both by default).
  public var date: Bool?
  public var time: Bool?
  /// Who asks, shown in the window while it records ("Recording 30 s for my-script").
  public var name: String?
  /// The span to sweep, in hertz: for sweep, to set it; for record, while recording. For peaks, only those from start
  /// to stop, in the reply and in its picture (the span stays as it is).
  public var start: Int64?
  public var stop: Int64?
  /// For record with a span: put the analyzer's own span back afterwards (the default).
  public var restore: Bool?
  /// For peaks: how many of the highest (5 by default, at most 20).
  public var count: Int?
  /// For peaks: only those at or above this level, in dBm, in the reply and in its picture.
  public var above: Double?
  /// Which tops get labels (`PeakRule`), for this request only, Settings' otherwise: the decibels a top needs over the
  /// floor and its valleys, and the percent of the way up to the strong peaks.
  public var minHeight: Double?
  public var relativeHeight: Double?
  /// For send: the analyzer's console commands, one a line, sent in order (`AnalyzerConsole`).
  public var lines: [String]?
  /// For picture: a picture every so many sweeps a program runs, or every so many seconds (0 and 0: never), while
  /// there's no live screen (a program has paused the analyzer, or the command line sends commands alone).
  public var sweeps: Int?
  public var every: Double?
  /// The session a request belongs to (`session`'s reply): what a hold lets through, the window names.
  public var session: String?
  /// For session: hold the analyzer (no other program changes it meanwhile); for purpose, the words; for session and
  /// purpose, what it's for, shown in the window with the name; the asking program's process.
  public var hold: Bool?
  public var purpose: String?
  public var pid: Int32?
  /// For mark: the words noted in the session's recordings now.
  public var text: String?
  /// Seconds to wait while the analyzer is held (by another program, or kept by the person at the window): a request
  /// that would change it fails with busy or held when it's still held then; without it, it fails at once when another
  /// program holds it, and waits as long as the person keeps it.
  public var wait: Double?
  /// For recordings: the playing (speed 1 to 20, frames a second, at least so many seconds), the peaks drawn, an id
  /// for record-start and record-stop.
  public var speed: Double?
  public var fps: Int?
  public var minPlaying: Double?
  public var peaks: Bool?
  public var id: String?
  /// For recordings: the strip's other parts (as date and time), and the speed ("20×"): each shown unless false.
  public var elapsed: Bool?
  public var progress: Bool?
  public var speedIndicator: Bool?
  /// For recordings: a line in the strip: "purpose", the session's purpose as it changes; any other words, those.
  public var caption: String?
  /// For recordings, screenshots and a `peaks` picture: labels above the screen, the GIF or picture taller for them
  /// (`GIFOptions.labelsAbove`): as Settings › GIFs has it unless given.
  public var labelOverflow: Bool?
  /// For recordings, screenshots and a `peaks` picture: the GIF's or picture's theme, never the window's (`ThemeChoice`).
  /// Dark, in the analyzer's own colours, unless given: a program may read the picture by them.
  public var theme: String?
  /// For peaks: followed, a line each time they change (`follow`), or one a peak appearing, rising or leaving the hold
  /// (`events` too); in a session, as its events until it asks to stop (follow false) or ends.
  public var follow: Bool?
  public var events: Bool?
  /// How long a program's peaks hold each level, in seconds: until cleared (`clear-peaks`) unless given (0 too).
  public var peakHold: Double?
  /// For a session: the window closed as it ends, when its --show opened it.
  public var closeAtEnd: Bool?
  /// For a session: the program's working folder, which a relative `output` in its requests is taken from (the home
  /// folder without it).
  public var cwd: String?
  /// The program's own name for the request, given back in its reply: to pair them by, never by their order.
  public var ref: String?
  /// For send: every command sent, a refusal noted on its own reply, rather than stopping at the first (read batches).
  public var keepGoing: Bool?
  /// For trace: which of the analyzer's arrays to read each sweep (`data N`: 2, the live trace, by default).
  public var trace: Int?
  /// For picture, from the session holding the analyzer: false turns the live screen off for the hold (a picture by
  /// `sweeps` or `every` instead: no pausing of it around each command), true back on.
  public var live: Bool?
  /// For a screenshot, a recording, peaks and trace: false leaves the analyzer's settings as they are, not set up as
  /// recommended first (Trace 1 is still made live for peaks and levels).
  public var reset: Bool?
  /// For record and record-start: start clean. The analyzer's held traces start over (Trace 2's Max Decay, and Traces 3
  /// and 4 with it: the tinySA has no clear of one trace) and the recording's first frame comes after a fresh sweep,
  /// its peaks held from then on only.
  public var cleanStart: Bool?
  /// For a clean start: first wait for a quiet spell on the live trace, `quietFor` seconds with no signal in it
  /// (`QuietSpell`: 2 by default, 0 not to wait), at most `quietWait` seconds (60 by default), then start anyway. A
  /// signal is a point at or above `quietBelow` dBm when given, else one well above the sweep's noise floor.
  public var quietFor: Double?
  public var quietBelow: Double?
  public var quietWait: Double?

  public init(
    command: String, seconds: Double? = nil, output: String? = nil, scale: Int? = nil, date: Bool? = nil,
    time: Bool? = nil, name: String? = nil, start: Int64? = nil, stop: Int64? = nil, restore: Bool? = nil,
    count: Int? = nil, lines: [String]? = nil, sweeps: Int? = nil, every: Double? = nil
  ) {
    self.command = command
    self.seconds = seconds
    self.output = output
    self.scale = scale
    self.date = date
    self.time = time
    self.name = name
    self.start = start
    self.stop = stop
    self.restore = restore
    self.count = count
    self.lines = lines
    self.sweeps = sweeps
    self.every = every
  }
}

extension ControlRequest {
  /// The fields a request can have: its properties' names, as its JSON spells them.
  public static let fields: Set<String> = Set(Mirror(reflecting: ControlRequest(command: "")).children.compactMap(\.label))

  /// The fields every request may carry (who asks, in which session, its ref, how long it may wait), and those each
  /// command takes besides: any other is a mistake named in the reply, never quietly left out.
  static let common: Set<String> = ["command", "name", "session", "ref", "wait", "pid"]
  static let strip: Set<String> = [
    "output", "scale", "date", "time", "speed", "fps", "minPlaying", "peaks", "elapsed", "progress", "speedIndicator",
    "caption", "peakHold", "minHeight", "relativeHeight", "labelOverflow", "theme",
  ]
  static let clean: Set<String> = ["cleanStart", "quietFor", "quietBelow", "quietWait"]
  static let takes: [String: Set<String>] = [
    "record": strip.union(["seconds", "start", "stop", "restore", "reset"]).union(clean),
    "record-start": strip.union(["id", "reset"]).union(clean),
    "record-stop": ["id"],
    "clear-peaks": ["id"],
    "capture": strip.union(["seconds"]),
    "screenshot": ["output", "scale", "peaks", "reset", "minHeight", "relativeHeight", "labelOverflow", "theme"],
    "sweep": ["start", "stop"],
    "peaks": [
      "seconds", "count", "above", "start", "stop", "output", "scale", "follow", "events", "peakHold", "reset",
      "minHeight", "relativeHeight", "labelOverflow", "theme",
    ],
    "send": ["lines", "keepGoing"],
    "escape": [],
    "picture": ["sweeps", "every", "live"],
    "trace": [
      "sweeps", "seconds", "follow", "trace", "peaks", "count", "peakHold", "reset", "minHeight", "relativeHeight",
    ],
    "session": ["hold", "purpose", "closeAtEnd", "cwd"],
    "hold": ["hold"],
    "purpose": ["purpose"],
    "mark": ["text"],
    "on-end": ["lines"],
    "close": [],
    "status": [],
    "version": [],
    "end": [],
  ]

  /// A request read from its line of JSON, strictly: a field no request has (a typo, or one only a newer tinySA
  /// Screen knows) or a value of the wrong kind is a usage failure naming the field, with the request's ref. Two
  /// spellings programs used are taken too: "text" for purpose's words (in a purpose request), and "fps": "full"
  /// (every frame).
  public static func parse(_ line: String) -> Result<ControlRequest, ControlReply> {
    let data = Data(line.trimmingCharacters(in: .whitespaces).utf8)
    guard var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
      return .failure(
        .failure("Not a request. Send one line of JSON, such as {\"command\": \"status\"}.", code: .usage))
    }
    let ref = object["ref"] as? String
    func problem(_ field: String, _ message: String) -> Result<ControlRequest, ControlReply> {
      var reply = ControlReply.failure("\(field): \(message)", code: .usage)
      reply.field = field
      reply.ref = ref
      return .failure(reply)
    }
    if object["command"] as? String == "purpose", object["purpose"] == nil, let text = object.removeValue(forKey: "text") {
      object["purpose"] = text  // mark's words are its own text
    }
    if object["fps"] as? String == "full" { object["fps"] = nil }
    for key in object.keys.sorted() where !fields.contains(key) {
      let near = fields.first { $0.lowercased() == key.lowercased() } ?? fields.sorted().first { distance($0, key) <= 2 }
      return problem(
        key, "no request has this field" + (near.map { " (\($0)?)" } ?? "")
          + ". Check the spelling, or update \(Edition.name).")
    }
    guard object["command"] is String else { return problem("command", "the request's name, as text, such as \"status\"") }
    do {
      let clean = try JSONSerialization.data(withJSONObject: object)
      return .success(try JSONDecoder().decode(ControlRequest.self, from: clean))
    } catch let DecodingError.typeMismatch(type, context) {
      let field = context.codingPath.first?.stringValue ?? "?"
      return problem(field, "should be " + (hints[field] ?? kind(type)))
    } catch let DecodingError.valueNotFound(type, context) {
      let field = context.codingPath.first?.stringValue ?? "?"
      return problem(field, "should be " + (hints[field] ?? kind(type)))
    } catch {
      return problem("?", "couldn't be read. \(error.localizedDescription)")
    }
  }

  /// What a field wants, said better than its type does.
  private static let hints = [
    "fps": "a whole number from 1 to 10, or \"full\" (every frame)", "scale": "1 or 2",
    "lines": "a list of console commands, as text", "theme": ThemeChoice.said, "count": "a whole number from 1 to 20",
  ]

  private static func kind(_ type: Any.Type) -> String {
    switch type {
    case is Bool.Type: return "true or false"
    case is Int.Type, is Int32.Type, is Int64.Type: return "a whole number"
    case is Double.Type: return "a number"
    case is String.Type: return "text"
    case is [String].Type: return "a list of text"
    default: return "something else"
    }
  }

  /// How many letters one would change to make the other (for "did you mean").
  static func distance(_ a: String, _ b: String) -> Int {
    let a = Array(a.lowercased()), b = Array(b.lowercased())
    guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
    var row = Array(0...b.count)
    for i in 1...a.count {
      var previous = row[0]
      row[0] = i
      for j in 1...b.count {
        let next = row[j]
        row[j] = min(row[j] + 1, row[j - 1] + 1, previous + (a[i - 1] == b[j - 1] ? 0 : 1))
        previous = next
      }
    }
    return row[b.count]
  }

  /// What's wrong with the request as asked, before anything is done: a field the command doesn't take, a value out of
  /// range, a span half given. The same checks for the command line, the socket and every other way in: the field
  /// named (`problem.field`) and why.
  public func problem() -> (field: String, message: String)? {
    let given = Set(
      Mirror(reflecting: self).children.compactMap { child -> String? in
        guard let label = child.label, label != "command" else { return nil }
        let mirror = Mirror(reflecting: child.value)
        return mirror.displayStyle == .optional && mirror.children.isEmpty ? nil : label  // nil: not given
      })
    if let takes = Self.takes[command] {
      for field in given.sorted() where !Self.common.contains(field) && !takes.contains(field) {
        return (field, "doesn't go with \(command)")
      }
    }
    if let speed, !Ranges.speed.contains(speed) { return ("speed", Ranges.said(Ranges.speed)) }
    if let fps, !Ranges.fps.contains(fps) {
      return ("fps", Ranges.said(Ranges.fps) + ", or \"full\" for every frame, the default")
    }
    if let minPlaying, minPlaying < 0 { return ("minPlaying", "0 or more seconds") }
    if let caption, caption.trimmingCharacters(in: .whitespaces).isEmpty {
      return ("caption", "words for the caption, or \"purpose\" to show the session's purpose as it changes")
    }
    if let peakHold, peakHold < 0 { return ("peakHold", "seconds, 0 for until cleared") }
    if let count, !Ranges.count.contains(count) { return ("count", Ranges.said(Ranges.count)) }
    if let minHeight, !Ranges.minHeight.contains(minHeight) {
      return ("minHeight", Ranges.said(Ranges.minHeight) + " dB")
    }
    if let relativeHeight, !Ranges.relativeHeight.contains(relativeHeight) {
      return ("relativeHeight", Ranges.said(Ranges.relativeHeight) + " percent")
    }
    if let scale, !Ranges.scale.contains(scale) { return ("scale", "1 or 2") }
    if let theme, ThemeChoice(rawValue: theme) == nil { return ("theme", ThemeChoice.said) }
    if let sweeps, sweeps < 0 { return ("sweeps", "0 or more") }
    if let every, every < 0 { return ("every", "0 or more seconds") }
    if let wait, wait < 0 { return ("wait", "0 or more seconds") }
    // Finite too: a wait without end (inf) or none at all (nan) is no number of seconds.
    if let quietFor, !(quietFor >= 0 && quietFor.isFinite) {
      return ("quietFor", "0 or more seconds, 0 not to wait for a quiet spell")
    }
    if let quietBelow, !quietBelow.isFinite { return ("quietBelow", "a level in dBm") }
    if let quietWait, !(quietWait >= 0 && quietWait.isFinite) {
      return ("quietWait", "0 or more seconds, 0 not to wait for a quiet spell")
    }
    for (field, given) in [("quietFor", quietFor), ("quietBelow", quietBelow), ("quietWait", quietWait)]
    where given != nil && cleanStart != true {
      return (field, "goes with cleanStart")
    }
    if let seconds {
      switch command {
      case "record" where seconds < 1: return ("seconds", "at least 1")
      case "capture" where !Ranges.captureSeconds.contains(seconds):
        return ("seconds", Ranges.said(Ranges.captureSeconds))
      case "peaks" where follow == nil && !Ranges.peaksSeconds.contains(seconds):
        return ("seconds", Ranges.said(Ranges.peaksSeconds) + ", or any length with follow")
      case "peaks" where seconds < 1: return ("seconds", "at least 1")
      case "trace" where seconds <= 0: return ("seconds", "more than 0")
      default: break
      }
    }
    if command == "trace" {
      if let sweeps, sweeps < 1 { return ("sweeps", "1 or more") }
      if let trace, !(0...2).contains(trace) { return ("trace", "0, 1 or 2, where 2 is the live trace") }
    }
    // For peaks, start and stop are the frequencies wanted, not a span to set.
    let wanted = command == "peaks"
    if (start == nil) != (stop == nil) {
      return (
        start == nil ? "start" : "stop",
        wanted ? "the frequencies need both a start and a stop" : "a span needs both a start and a stop"
      )
    }
    if let start, let stop, !(start >= 0 && start < stop) {
      return ("start", wanted ? "the start must be below the stop" : "the span's start must be below its stop")
    }
    if events == true, follow == nil { return ("events", "goes with follow") }
    if wanted, follow != nil, start != nil {
      return ("start", "frequencies go with peaks over seconds, not followed")
    }
    if command == "peaks", follow != nil, output != nil { return ("output", "a picture goes with peaks over seconds, not followed") }
    if command == "peaks", scale != nil, output == nil { return ("scale", "goes with output, the peaks' picture") }
    if command == "peaks", labelOverflow != nil, output == nil {
      return ("labelOverflow", "goes with output, the peaks' picture")
    }
    if command == "peaks", theme != nil, output == nil { return ("theme", "goes with output, the peaks' picture") }
    return nil
  }

  /// The themes a program can ask for its GIF or picture in, for every way in. The picture's alone: the window's never
  /// changes with it.
  public enum ThemeChoice: String, CaseIterable, Sendable {
    /// Dark words and traces on light grey.
    case light
    /// The analyzer's own colours on black.
    case dark
    /// As the app's own GIFs are made now: Settings › GIFs › Theme, the window's unless another is chosen there.
    case window

    public static let said = "light, dark or window"
  }

  /// Whether the request makes a GIF or a picture, which has a theme.
  public var makesPicture: Bool {
    Self.takes[command]?.contains("theme") == true && (command != "peaks" || output != nil)
  }

  /// The theme of the GIF or picture it makes: as it asks, `window` being the app's own now, and dark without.
  public func theme(window: PictureTheme) -> PictureTheme {
    switch theme.flatMap(ThemeChoice.init) {
    case .light: return .light
    case .window: return window
    case .dark, nil: return .dark
    }
  }

  /// The numbers requests take, for every way in (the command line's options and help, sessions, the MCP server's
  /// tools): checked here, offered there, so they can't drift apart.
  public enum Ranges {
    public static let speed: ClosedRange<Double> = 1...20
    public static let fps: ClosedRange<Int> = 1...10
    public static let count: ClosedRange<Int> = 1...PeakHold.mostPeaks
    public static let minHeight = PeakRule.minimumHeights
    public static let relativeHeight = PeakRule.relativeHeights
    public static let scale: ClosedRange<Int> = 1...2
    public static let peaksSeconds: ClosedRange<Double> = 1...600
    public static let captureSeconds: ClosedRange<Double> = 1...FrameRecorder.longestAllowed

    /// "1 to 20".
    public static func said<T: BinaryInteger>(_ range: ClosedRange<T>) -> String { "\(range.lowerBound) to \(range.upperBound)" }
    public static func said(_ range: ClosedRange<Double>) -> String {
      "\(Int(range.lowerBound)) to \(Int(range.upperBound))"
    }
  }

  /// Which tops get labels for this request: `settings`, with the request's own minimum or relative height.
  public func rule(over settings: PeakRule) -> PeakRule {
    PeakRule(
      minimumHeight: minHeight ?? settings.minimumHeight, relativeHeight: relativeHeight ?? settings.relativeHeight)
  }

  /// `problem()` as a reply, with the request's ref.
  public func validate() -> ControlReply? {
    guard let (field, message) = problem() else { return nil }
    var reply = ControlReply.failure("\(field): \(message)", code: .usage)
    reply.field = field
    reply.ref = ref
    return reply
  }
}

/// The reply: one JSON object on one line. `ok` says whether it worked, `error` why not.
public struct ControlReply: Codable, Equatable, Sendable {
  public var ok: Bool
  public var error: String?
  /// Why it failed, for programs: a word that stays the same from version to version (`ControlReply.Code`); the
  /// request's field that was wrong (usage); whether asking again later can work (busy, held, keypad, timeout).
  public var code: String?
  public var field: String?
  public var retry: Bool?
  /// The file written, its size, what it holds.
  public var file: String?
  public var bytes: Int?
  public var width: Int?
  public var height: Int?
  /// The GIF's or picture's theme, "light" or "dark".
  public var theme: String?
  public var seconds: Double?
  /// Frames of the screen in a GIF (one a sweep), and images in it (frames, and the time ticking on).
  public var frames: Int?
  public var images: Int?
  /// When the GIF starts and ends, or when the screenshot's picture came (ISO 8601).
  public var start: String?
  public var end: String?
  /// Where the picture comes from: the analyzer and its firmware, or the program feeding pictures.
  public var source: String?
  /// What happened meanwhile that a viewer should know: the picture stopping, say.
  public var notes: [String]?
  /// What the analyzer was set up as first (recommended, as Settings › Recommended Setup has it), each item as it is
  /// now ("Trace 2: Max Decay"): given when something was.
  public var setUp: [String]?
  /// For a recording that started clean (cleanStart): the traces shown whose holds started over as it began, by
  /// number; empty when none held anything. Not given when they couldn't be cleared (the notes say why).
  public var tracesCleared: [Int]?
  /// For a clean start that waited for a quiet spell: whether one came (false: it started anyway, the wait over), and
  /// how long it waited, in seconds.
  public var quiet: Bool?
  public var quietWaited: Double?
  /// The span the analyzer sweeps (after a change), and the one before a change.
  public var sweep: SweepRange?
  public var previousSweep: SweepRange?
  /// FREQUENCY › SHIFT FREQ on: hertz the screen's frequencies are moved from `sweep` (its labels and peaks show
  /// `sweep` moved by it). Nil when they aren't.
  public var shift: Int64?
  /// For peaks: the highest, highest first, and how finely the screen resolves them. For a recording with peaks,
  /// every peak its hold had, the hold's period (seconds, 0 for until cleared), and what the peaks were read from
  /// ("screen": the screen's pixels and labels).
  public var peaks: [PeakReading]?
  public var resolution: Resolution?
  public var holdSeconds: Double?
  public var from: String?
  /// Of the sweeps a recording shows (its frames), or `peaks` saw over its seconds, those no program's `data 2` read:
  /// its peaks come from the reads only when that's none. Given when some were read.
  public var unread: Int?
  /// Frames a recording or a capture let go over its seconds (the Mac far behind, 40 waiting to be stored): its GIF
  /// skips those pictures. 0 when none.
  public var framesLetGo: Int?
  /// When a recording's peaks were cleared (clear-peaks), each the start of a new segment.
  public var clears: [Double]?
  /// A recording's marks (mark), in order: when (seconds since 1970) and what.
  public var marks: [Mark]?
  /// A sweep read (trace's sweep event): its number in the stream, its levels (dBm, one a point), and how many sweeps
  /// went by unread before it (and in all, at the end).
  public var n: Int?
  public var levels: [Double]?
  public var missed: Int?
  /// Sweeps read but dropped, unsent, from a backlog a session's program didn't take in time (sweeps.dropped).
  public var dropped: Int?
  /// A program's recording (record-start, record-stop).
  public var id: String?
  /// What the line is: "hello" (a session's first), "reply" (to a request: its ref given back) or "event" (sent of the
  /// app's own accord, numbered by `seq` within the session, never with "ok"). Each says when, `t`: seconds since 1970,
  /// to the ms.
  public var type: String?
  public var `protocol`: Int?
  public var seq: Int?
  public var t: Double?
  /// The request's ref, given back (an event a request started carries its ref too); who asked for the analyzer
  /// (hold.wanted): "window" or "program"; why an event came (analyzer.gone, session.closed).
  public var ref: String?
  public var by: String?
  public var reason: String?
  /// What a request waits for (request.waiting): "person" (keeping the analyzer), "recording" (the person's), "holder"
  /// (another program's hold, named in `holder`).
  public var `for`: String?

  // Status
  /// Whether the open app answered (or the command line alone).
  public var app: Bool?
  public var version: String?
  /// Whether a picture is coming, and from the analyzer itself over USB (clicks reach it).
  public var picture: Bool?
  public var usb: Bool?
  /// Why no picture comes, as the window says it.
  public var note: String?
  /// Seconds the app keeps for capture, and how many it has.
  public var keptSeconds: Double?
  public var availableSeconds: Double?
  /// Recordings running, the window's Record among them.
  public var recordings: Int?
  /// The reference level the app holds up for a strong signal (Settings › Recommended Setup › Ref level hold), in dBm,
  /// and when AUTO goes back on (seconds since 1970) if no strong signal comes and no recording runs meanwhile; nil when
  /// none is held.
  public var referenceHeld: Double?
  public var referenceAutoAt: Double?
  /// What the open app knows of the tinySA's measuring, from its set-up (never asked anew for this): the resolution
  /// bandwidth in use in hertz (AUTO's choice too), a sweep's time in seconds and the External gain in dB (−20 for a
  /// 20 dB pad on the input); each nil while it isn't known.
  public var rbw: Double?
  public var sweepTime: Double?
  public var externalGain: Double?
  /// How close the tinySA's input is to its limits, as the window judges it from the sweeps: "near" (near
  /// compression), "compressing", or "overLimit" (over the input's limit); nil when none. For `status` and `peaks`.
  public var inputWarning: String?
  /// The attenuation the app's attenuation hold keeps on the tinySA, in dB (Settings › Recommended Setup › Attenuation
  /// hold); nil when it holds none.
  public var attenuationHeld: Double?
  /// The tinySA's level unit for the levels in `peaks` and `levels` ("dBµV"), when it's known and isn't dBm.
  public var unit: String?
  /// Recordings stopped and open in the editor, not saved yet: quitting the app saves them as the editor shows them.
  public var editing: Int?
  /// The tinySAs on USB, a program that feeds pictures, and one that borrowed the analyzer.
  public var devices: [String]?
  public var feeder: String?
  public var borrower: String?
  /// Who has the analyzer, for status: the one connected here (model, firmware, port, whether a program left it
  /// paused), the span as last known (never asked anew), the programs' sessions (the holder in `holder`) and those
  /// waiting, the person keeping it or recording, whether the screen's labels are read, the instruments on USB.
  public var analyzer: AnalyzerStatus?
  public var span: SpanStatus?
  public var sessions: [Holder]?
  public var waiting: [WaitingStatus]?
  public var personKeeps: Bool?
  public var personRecording: Bool?
  public var labels: String?
  /// The window's peak hold is paused: `status`, `screenshot`, `peaks` and `trace` say so. It picks up no new peaks,
  /// so screenshots show only the ones it had. `peaks` and `trace` read the tinySA's sweeps over their own seconds,
  /// as always.
  public var peaksPaused: Bool?
  public var analyzers: [AnalyzerOnUSB]?

  // Send
  /// Each console command sent and the analyzer's reply, in order: up to the one refused, when one was.
  public var replies: [CommandReply]?
  /// The command the analyzer refused, or tinySA Screen doesn't pass on.
  public var command: String?
  /// When the work went to the analyzer, and when it was done: the Mac's time, seconds since 1970 (to the ms).
  public var t0: Double?
  public var t1: Double?

  // Picture
  /// The picture rate now (for picture), whether the live screen is on for the holder, and how long the last picture
  /// took when there's no live screen, in seconds.
  public var live: Bool?
  public var sweeps: Int?
  public var every: Double?
  public var pictureSeconds: Double?

  // Sessions
  /// The session made (its hello), and an event (`ControlReply.events`): hold.wanted, hold.ended, analyzer.gone,
  /// analyzer.back, peak.appeared, peak.rose, peak.left, peaks.changed, session.closed.
  public var session: String?
  public var event: String?
  /// Who holds the analyzer (busy, status, hold, request.waiting, a session's hello): the program's name, process and
  /// purpose.
  public var holder: Holder?
  /// Whether this request opened the window (`show`), for the program to close it after; whether `close` closed it
  /// (not a window the person opened, or is using).
  public var opened: Bool?
  public var closed: Bool?
  /// Whether the session holds the analyzer now (`hold`).
  public var holding: Bool?
  /// As a session ended (session.closed): the recordings it saved, and its end commands sent.
  public var files: [String]?
  public var onEnd: [String]?
  /// For a recording: the seconds it plays and at what speed.
  public var playing: Double?
  public var speed: Double?

  // Version
  /// The app's build, and what this copy can do: stable names a program can look for (`Automation.features`), the
  /// requests it takes and the events it sends; the command line's own version, beside the app's it asked (in a
  /// version reply, and in the hello of a session `send --stdin` runs).
  public var build: String?
  public var features: [String]?
  public var commands: [String]?
  public var events: [String]?
  public var cli: VersionInfo?
  /// The folder holding the Python module that came with the app (tinysa_screen.py), for a program's sys.path.
  public var python: String?

  public init(ok: Bool, error: String? = nil, code: String? = nil) {
    self.ok = ok
    self.error = error
    self.code = code
  }

  public static func failure(_ message: String, code: Code = .failed) -> ControlReply {
    ControlReply(ok: false, error: message, code: code.rawValue)
  }

  /// Why a request failed, for programs.
  public enum Code: String, Sendable, CaseIterable {
    /// The request itself is wrong: an unknown command, a missing value (exit status 2 on the command line).
    case usage
    /// No analyzer to ask: none on USB, switched off, lent to another program, or a feeding program has it and
    /// doesn't lend it.
    case unavailable
    /// Another program holds the analyzer (its name in the error).
    case busy
    /// The person at the window keeps the analyzer to themselves, or records with it: waited for as long as asked.
    case held
    /// A keypad is open on the analyzer: it refuses what was asked until the keypad closes.
    case keypad
    /// The analyzer refused the command ("usb disk mode active", an unknown command), or tinySA Screen doesn't pass it on.
    case refused
    /// No answer in time.
    case timeout
    /// The open app didn't answer (its control socket there, no reply): tinySA Screen itself, not the analyzer.
    case unanswered
    /// Anything else: the analyzer stopped answering, a file couldn't be written.
    case failed
    /// What this analyzer can't do (a span on an original tinySA, a NanoVNA's markers).
    case unsupported
    /// Given up because the asking program went away or was stopped (Control-C), or the session ended meanwhile.
    case cancelled

    /// Whether the same request can work if asked again later, as is: what a program waits and retries on.
    public var retryable: Bool { [.busy, .held, .keypad, .timeout].contains(self) }
  }

  /// One command's reply out of a batch's (`send` keeping going: a reply for every command), as its own send would
  /// have had it, with `ref`. A batch that failed as a whole fails each command alike.
  public func part(_ i: Int, ref: String) -> ControlReply {
    guard let replies, i < replies.count else {
      var failed = ok ? ControlReply.failure("No reply for this command.", code: .failed) : self
      failed.replies = nil
      failed.ref = ref
      return failed
    }
    let mine = replies[i]
    var reply = ControlReply(ok: mine.code == nil)
    reply.ref = ref
    reply.replies = [mine]
    reply.t0 = mine.t0
    reply.t1 = mine.t1
    if let code = mine.code {
      reply.code = code
      reply.error = mine.error
      reply.command = mine.command
    }
    return reply
  }

  /// The session protocol's version, in each hello: a program can tell what it talks to.
  public static let protocolVersion = 1

  /// One line of JSON: its type set (an event's, a hello's, else a reply's), its time when it has none.
  public func line() -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    var reply = self
    let isEvent = event.map(Self.events.contains) == true
    if reply.type == nil { reply.type = isEvent ? "event" : "reply" }
    if reply.retry == nil, !reply.ok, reply.code.flatMap(Code.init(rawValue:))?.retryable == true { reply.retry = true }
    if reply.t == nil { reply.t = (Date().timeIntervalSince1970 * 1000).rounded() / 1000 }
    if let event, isEvent {
      // An event isn't a reply: no "ok", so a program pairing replies with its requests never takes one for one.
      reply.ok = true
      guard let data = try? encoder.encode(reply),
        var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
      else { return #"{"event":"\#(event)"}"# }
      object["ok"] = nil
      let options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes]
      return (try? JSONSerialization.data(withJSONObject: object, options: options)).map {
        String(decoding: $0, as: UTF8.self)
      } ?? #"{"event":"\#(event)"}"#
    }
    return String(decoding: (try? encoder.encode(reply)) ?? Data(#"{"ok":false}"#.utf8), as: UTF8.self)
  }

  /// A line read back: a reply, or an event (which has no "ok").
  public static func decode(_ line: String) -> ControlReply? {
    let data = Data(line.trimmingCharacters(in: .whitespaces).utf8)
    if let reply = try? JSONDecoder().decode(ControlReply.self, from: data) { return reply }
    guard var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
      object["event"] != nil || object["type"] as? String == "event", object["ok"] == nil
    else { return nil }
    object["ok"] = true
    return (try? JSONSerialization.data(withJSONObject: object)).flatMap {
      try? JSONDecoder().decode(ControlReply.self, from: $0)
    }
  }

  /// The events a session or a stream sends of its own accord, not in reply to a request.
  public static let events: Set<String> = [
    "hold.wanted", "hold.ended", "analyzer.gone", "analyzer.back", "peak.appeared", "peak.rose", "peak.left",
    "peaks.changed", "peaks.ended", "request.waiting", "hold.granted", "person.keeps", "person.released",
    "person.recording", "person.recording-ended", "sweep", "sweeps.dropped", "sweeps.ended", "session.closed",
  ]
}

/// A program's note in a recording (`mark`): when, and its words.
public struct Mark: Codable, Equatable, Sendable {
  public var t: Double
  public var text: String

  public init(t: Double, text: String) {
    self.t = t
    self.text = text
  }
}

/// A version of tinySA Screen and its build (the command line's, in a version reply through the app).
public struct VersionInfo: Codable, Equatable, Sendable {
  public var version: String
  public var build: String?

  public init(version: String, build: String?) {
    self.version = version
    self.build = build
  }

  /// What to say when the open app and the command line asking it are different copies (an update installed while
  /// the app ran): nil when they're the same, or either is a build from source. An app that doesn't say its build
  /// (one before 1.6.0) is told apart by its version.
  public static func mismatch(app: VersionInfo, cli: VersionInfo) -> String? {
    guard let cliBuild = cli.build, app.version.first?.isNumber == true else { return nil }
    guard let appBuild = app.build else {
      guard app.version != cli.version else { return nil }
      return "\(Edition.name) \(app.version) is open, but this command line is \(cli.version) (build \(cliBuild)). Quit "
        + "and reopen \(Edition.name) to use the same version."
    }
    guard appBuild != cliBuild || app.version != cli.version else { return nil }
    return "\(Edition.name) \(app.version) (build \(appBuild)) is open, but this command line is \(cli.version) (build "
      + "\(cliBuild)). Quit and reopen \(Edition.name) to use the same version."
  }
}

/// The analyzer connected here (status).
public struct AnalyzerStatus: Codable, Equatable, Sendable {
  public var model: String
  public var firmware: String
  public var port: String
  /// A program left it paused (`pause`, or `status` said so): it sweeps only when asked.
  public var paused: Bool
  /// Its trigger on NORMAL or SINGLE (LEVEL › TRIGGER, "ARMED" in its panel), as its screen was last read: it sweeps
  /// only when a signal crosses the trigger level. Nil while not known.
  public var armed: Bool? = nil
  /// Trace 1 when it isn't live, as the tinySA names it: "off", its TRACE › CALC button ("MIN HOLD", "AVER 4"),
  /// "SUBTRACT" or "FREEZE". Peaks read Trace 1, so the window holds none meanwhile. Nil while it's live or not known.
  public var traceOne: String? = nil
}

/// The span as last known (status): where it came from ("sweep": the analyzer said so; "labels": read off its
/// screen), and when.
public struct SpanStatus: Codable, Equatable, Sendable {
  public var start: Int64
  public var stop: Int64
  public var points: Int?
  public var from: String
  public var t: Double?
  /// FREQUENCY › SHIFT FREQ on: hertz the screen's frequencies (its labels, peaks) are moved from this span, the one
  /// swept. Nil when they aren't.
  public var shift: Int64? = nil
}

/// A program's request waiting its turn (status): who, and for what ("person", "recording", "holder").
public struct WaitingStatus: Codable, Equatable, Sendable {
  public var name: String
  public var `for`: String
}

/// An instrument on USB here (status).
public struct AnalyzerOnUSB: Codable, Equatable, Sendable {
  public var product: String
  public var path: String
}

/// A program holding the analyzer, as busy names it.
public struct Holder: Codable, Equatable, Sendable {
  public var name: String
  public var pid: Int32?
  public var purpose: String?

  public init(name: String, pid: Int32? = nil, purpose: String? = nil) {
    self.name = name
    self.pid = pid
    self.purpose = purpose
  }
}

/// A console command sent through tinySA Screen, and the analyzer's reply: its text as the console gives it, the echo
/// and the prompt left out (`data 2`'s 450 levels, one a line).
public struct CommandReply: Codable, Equatable, Sendable {
  public var command: String
  public var reply: String
  /// When it went to the analyzer, and when its prompt came back: the Mac's time, seconds since 1970 (to the ms).
  public var t0: Double?
  public var t1: Double?
  /// A setting read back (the command alone): what it's set to, the usage line before it left out ("300kHz" for rbw).
  public var value: String?
  /// The numbers a `data`, `frequencies` or `scan` reply lists, in order; with `columns` when a line holds several
  /// (`scan`'s, a line a point).
  public var values: [Double]?
  public var columns: Int?
  /// Why the analyzer refused it (keepGoing: each refusal on its own reply).
  public var code: String?
  public var error: String?

  public init(command: String, reply: String, t0: Double? = nil, t1: Double? = nil) {
    self.command = command
    self.reply = reply
    self.t0 = t0
    self.t1 = t1
  }
}

/// The open app's end of the control socket: a Unix-domain socket in the feed folder that only this user can open.
/// Each connection carries one request and gets one reply; the connection stays open while a recording runs, and
/// closing it cancels the recording.
public final class ControlServer: @unchecked Sendable {
  public enum Failure: Error, Equatable {
    case pathTooLong
    /// Another copy of the app answers there.
    case taken
    case system(String)
  }

  /// Answers a request; `isOpen` says whether the asking program still waits; `send` writes a line to it before the
  /// reply (a session's first line, and its events), false once it has gone.
  public typealias Handler = (
    _ request: ControlRequest, _ isOpen: @escaping () -> Bool, _ send: @escaping (ControlReply) -> Bool
  ) -> ControlReply
  /// Answers a request that came on `connection`: a session's further requests are read from it (`lines`).
  public typealias Serve = (_ request: ControlRequest, _ connection: ControlConnection) -> ControlReply

  private let path: URL
  private let serve: Serve
  private var listener: Int32 = -1
  /// Seconds between the spaces written while a request is worked on (`ConnectionWriter.keepingAlive`).
  private let keepAlive: TimeInterval

  public init(path: URL = Integration.controlSocket, keepAlive: TimeInterval = 10, serve: @escaping Serve) {
    self.path = path
    self.keepAlive = keepAlive
    self.serve = serve
  }

  public convenience init(path: URL = Integration.controlSocket, keepAlive: TimeInterval = 10, handler: @escaping Handler) {
    self.init(path: path, keepAlive: keepAlive) { request, connection in
      handler(request, connection.isOpen, connection.send)
    }
  }

  /// Starts answering. Writing to an asker that has gone would stop the process with SIGPIPE: the process ignores that
  /// signal from now on (the write fails instead), as servers do.
  public func start() throws {
    signal(SIGPIPE, SIG_IGN)
    try FileManager.default.createDirectory(
      at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
    if (try? ControlClient.connect(path)).map({ fd -> Bool in
      close(fd)
      return true
    }) == true {
      throw Failure.taken
    }
    unlink(path.path)
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw Failure.system(String(cString: strerror(errno))) }
    var address = try ControlClient.address(path)
    let previous = umask(0o077)  // the socket file: this user only
    let bound = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    umask(previous)
    guard bound == 0, listen(fd, 8) == 0 else {
      let message = String(cString: strerror(errno))
      close(fd)
      throw Failure.system(message)
    }
    listener = fd
    let thread = Thread { [weak self] in self?.accepting(fd) }
    thread.name = "tinySA Screen control"
    thread.start()
  }

  /// Stops answering and removes the socket.
  public func stop() {
    guard listener >= 0 else { return }
    let fd = listener
    listener = -1
    shutdown(fd, SHUT_RDWR)
    close(fd)
    unlink(path.path)
  }

  private func accepting(_ fd: Int32) {
    while true {
      let client = accept(fd, nil, nil)
      if client < 0 {
        if errno == EINTR { continue }
        return  // stopped
      }
      var uid: uid_t = 0
      var gid: gid_t = 0
      var on: Int32 = 1
      guard getpeereid(client, &uid, &gid) == 0, uid == getuid(),
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)) == 0
      else {
        close(client)  // another user's program, or one that has gone already
        continue
      }
      let thread = Thread { [serve, keepAlive] in
        defer { close(client) }
        let out = ConnectionWriter(fd: client)
        let reader = ControlClient.LineReader(fd: client)
        let reply: ControlReply
        var connection: ControlConnection?
        let read = reader.next(timeout: 5).map(ControlRequest.parse)
        if case .success(let request) = read {
          let open = ControlConnection(fd: client, writer: out, buffered: reader.takeBuffered())
          connection = open
          reply = out.keepingAlive(every: keepAlive) { serve(request, open) }
        } else if case .failure(let problem) = read {
          reply = problem
        } else {
          reply = .failure("Not a request. Send one line of JSON, such as {\"command\": \"status\"}.", code: .usage)
        }
        out.writeLast(reply.line() + "\n")  // nothing after it (a session's request answered late)
        connection?.finish()
      }
      thread.name = "tinySA Screen request"
      thread.start()
    }
  }
}

/// The asking end: sends a request to the open app and waits for its reply.
public enum ControlClient {
  /// The app's reply, or nil when the app isn't open (nothing answers at the socket). It waits `timeout` seconds, and
  /// longer while the app is still at it: the app writes a space every 10 s while it works on a request, and each
  /// byte gives it `quiet` seconds more (an app from before 1.6.0 writes none: `timeout` it is; nil: `timeout` at
  /// most, for a quick look). Ignores SIGPIPE from now on, like the server: an app that quits mid-request makes the
  /// write fail instead of stopping this process.
  public static func send(
    _ request: ControlRequest, path: URL = Integration.controlSocket, timeout: TimeInterval, quiet: TimeInterval? = 60,
    cancelled: @escaping () -> Bool = { false }, stopper: Stopper? = nil
  ) throws -> ControlReply? {
    signal(SIGPIPE, SIG_IGN)
    let timeout = min(max(timeout.isFinite ? timeout : 0, 1), 7 * 24 * 3600)
    let fd: Int32
    do {
      fd = try connect(path)
    } catch {
      return nil
    }
    defer {
      stopper?.detach()  // nothing written to it once it's closed (its number could be another's then)
      close(fd)
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let body = String(decoding: try encoder.encode(request), as: UTF8.self)
    write(body + "\n", to: fd)
    stopper?.attach(fd)
    let reader = LineReader(fd: fd)
    guard let line = reader.next(timeout: timeout, quiet: quiet, cancelled: cancelled) else {
      if cancelled() { return .failure("Cancelled", code: .cancelled) }  // the connection closed: the app gives it up
      if reader.closed { return .failure("\(Edition.name) closed before answering.", code: .unanswered) }
      return .failure(
        "\(Edition.name) didn't answer for \(Int(min(timeout, quiet ?? timeout))) seconds.",
        code: .unanswered)
    }
    return try JSONDecoder().decode(ControlReply.self, from: Data(line.trimmingCharacters(in: .whitespaces).utf8))
  }

  /// A way to say "stop" on a request's connection while its reply is waited for (`send`): a `record` stops early
  /// then, its GIF saved and its span put back, the reply saying where it stopped. Said from any thread (a signal's
  /// handler), at once while the request is under way, or as soon as it's sent.
  public final class Stopper: @unchecked Sendable {
    private let lock = NSLock()
    private var fd: Int32 = -1
    private var asked = false

    public init() {}

    public func stop() {
      lock.locked {
        guard !asked else { return }
        asked = true
        if fd >= 0 { ControlClient.write("stop\n", to: fd) }
      }
    }

    /// Whether it was asked to stop.
    public var stopped: Bool { lock.locked { asked } }

    func attach(_ fd: Int32) {
      lock.locked {
        self.fd = fd
        if asked { ControlClient.write("stop\n", to: fd) }
      }
    }

    func detach() { lock.locked { fd = -1 } }
  }

  static func address(_ path: URL) throws -> sockaddr_un {
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.path.utf8)
    let capacity = MemoryLayout.size(ofValue: address.sun_path)
    guard bytes.count < capacity else { throw ControlServer.Failure.pathTooLong }
    withUnsafeMutableBytes(of: &address.sun_path) { buffer in
      buffer.copyBytes(from: bytes)
      buffer[bytes.count] = 0
    }
    return address
  }

  /// A connection to the socket, or an error when nothing answers there.
  static func connect(_ path: URL) throws -> Int32 {
    var address = try address(path)
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw ControlServer.Failure.system(String(cString: strerror(errno))) }
    var on: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    let connected = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    guard connected == 0 else {
      let message = String(cString: strerror(errno))
      close(fd)
      throw ControlServer.Failure.system(message)
    }
    return fd
  }

  @discardableResult
  static func write(_ text: String, to fd: Int32) -> Bool {
    var bytes = Array(text.utf8)[...]
    while !bytes.isEmpty {
      let n = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
      if n < 0, errno == EINTR { continue }
      guard n > 0 else { return false }
      bytes = bytes.dropFirst(n)
    }
    return true
  }

  /// A session with the open app (`session` request): its first line (the session made, or why not), then its events
  /// read on a thread of their own and handed to `event` until it ends; nil when the app isn't open.
  public static func openSession(
    _ request: ControlRequest, path: URL = Integration.controlSocket, timeout: TimeInterval,
    event: @escaping @Sendable (ControlReply) -> Void
  ) throws -> (first: ControlReply, connection: SessionConnection)? {
    signal(SIGPIPE, SIG_IGN)
    let fd: Int32
    do {
      fd = try connect(path)
    } catch {
      return nil
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    write(String(decoding: try encoder.encode(request), as: UTF8.self) + "\n", to: fd)
    let reader = LineReader(fd: fd)
    guard let line = reader.next(timeout: timeout, quiet: 60),
      let first = try? JSONDecoder().decode(ControlReply.self, from: Data(line.trimmingCharacters(in: .whitespaces).utf8))
    else {
      close(fd)
      return (.failure("\(Edition.name) didn't answer the session request.", code: .unanswered), SessionConnection(fd: -1))
    }
    let connection = SessionConnection(fd: fd)
    if first.ok {
      let thread = Thread {
        // As long as the app writes (its spaces every 10 s count): a session's connection may carry no line for days.
        while let line = reader.next(timeout: 3600 * 24, quiet: 3600 * 24) {
          guard let reply = ControlReply.decode(line) else { continue }
          event(reply)
        }
        connection.ended()
      }
      thread.name = "tinySA Screen session events"
      thread.start()
    } else {
      connection.end()
      connection.ended()
    }
    return (first, connection)
  }

  /// Lines from a connection, one after another: what came after a line in the same read is kept for the next (two
  /// events written together are two lines, neither lost).
  final class LineReader: @unchecked Sendable {
    private let fd: Int32
    private var bytes: [UInt8] = []
    /// The longest line taken: a reply with a long recording's peaks, or a sweep's levels, fits well within it.
    static let longest = 64 << 20
    /// The other end closed (rather than the time running out).
    private(set) var closed = false

    init(fd: Int32, bytes: [UInt8] = []) {
      self.fd = fd
      self.bytes = bytes
    }

    /// What came after the lines taken (read with the last of them), taken from it: for another reader to go on with.
    func takeBuffered() -> [UInt8] {
      defer { bytes.removeAll() }
      return bytes
    }

    /// The next line of a program's input, waited for as long as it takes, without its newline (or "\r"): nil at the
    /// input's end (a last line without its newline counts) or once `cancelled`.
    func nextLine(cancelled: () -> Bool) -> String? {
      while true {
        if let line = takeLine() { return line }
        if closed {
          guard !bytes.isEmpty else { return nil }
          defer { bytes.removeAll() }
          return String(decoding: bytes, as: UTF8.self)
        }
        if cancelled() { return nil }
        fill(waiting: 0.2)
      }
    }

    /// The next line if it's here already (read, or waiting in the connection), without taking it or waiting.
    func peek() -> String? {
      if bytes.firstIndex(of: UInt8(ascii: "\n")) == nil, !closed { fill(waiting: 0) }
      guard let newline = bytes.firstIndex(of: UInt8(ascii: "\n")) else { return nil }
      return String(decoding: bytes[..<newline], as: UTF8.self)
    }

    private func takeLine() -> String? {
      guard let newline = bytes.firstIndex(of: UInt8(ascii: "\n")) else { return nil }
      let line = String(decoding: bytes[..<newline], as: UTF8.self)
      bytes.removeFirst(newline + 1)
      return line.hasSuffix("\r") ? String(line.dropLast()) : line
    }

    /// What's in the connection, waited for up to `seconds`.
    private func fill(waiting seconds: TimeInterval) {
      var poller = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
      let ready = poll(&poller, 1, Int32(seconds * 1000))
      guard ready > 0 else { return }
      var buffer = [UInt8](repeating: 0, count: 1 << 16)
      let n = read(fd, &buffer, buffer.count)
      if n < 0, errno == EINTR { return }
      guard n > 0 else {
        closed = true
        return
      }
      bytes += buffer[0..<n]
    }

    /// The next line, without its newline; nil when none comes within `timeout` seconds (longer with `quiet`: each byte
    /// that comes gives it `quiet` seconds more) or the other end closes first.
    func next(timeout: TimeInterval, quiet: TimeInterval? = nil, cancelled: () -> Bool = { false }) -> String? {
      var buffer = [UInt8](repeating: 0, count: 1 << 16)
      var deadline = Date().addingTimeInterval(timeout)
      while true {
        if let newline = bytes.firstIndex(of: UInt8(ascii: "\n")) {
          let line = String(decoding: bytes[..<newline], as: UTF8.self)
          bytes.removeFirst(newline + 1)
          return line
        }
        let left = deadline.timeIntervalSinceNow
        guard left > 0, bytes.count < Self.longest, !cancelled() else { return nil }
        var poller = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let ready = poll(&poller, 1, Int32(min(left, 1) * 1000))
        if ready < 0, errno != EINTR { return nil }
        guard ready > 0 else { continue }
        let n = read(fd, &buffer, buffer.count)
        if n < 0, errno == EINTR { continue }
        guard n > 0 else {
          closed = true
          return nil
        }
        bytes += buffer[0..<n]
        if let quiet { deadline = max(deadline, Date().addingTimeInterval(quiet)) }
      }
    }
  }

  /// A line, up to its newline, or nil when none comes within `timeout` seconds or the other end closes first. One
  /// line a connection (a request, or a reply): a session's lines go through a `LineReader`.
  static func readLine(_ fd: Int32, timeout: TimeInterval) -> String? {
    LineReader(fd: fd).next(timeout: timeout)
  }

  enum Peer { case open, halfClosed, gone }

  /// The open connection of a session: ended (closed) when the program's session ends, which ends it in the app.
  public final class SessionConnection: @unchecked Sendable {
    private let lock = NSLock()
    /// Held for a whole write (which may block while the app reads nothing): `end` doesn't wait for it, its shutdown
    /// ending the write; the connection is closed only once no write is under way.
    private let writing = NSLock()
    private var fd: Int32
    private let over = DispatchSemaphore(value: 0)
    private var appEnded = false
    private var endedHere = false
    private var linesOver = false

    init(fd: Int32) { self.fd = fd }

    /// The app ended it (quit, say), not this end.
    public var endedByApp: Bool {
      lock.lock()
      defer { lock.unlock() }
      return appEnded
    }

    /// Ends it from this end: the connection shut, which ends the session in the app. Its reader closes it once it's
    /// done with it (closed here, the reader could go on reading a number used again for another connection).
    public func end() {
      lock.lock()
      defer { lock.unlock() }
      guard fd >= 0, !endedHere else { return }
      endedHere = true
      shutdown(fd, SHUT_RDWR)
    }

    /// Lines to the app on the session's connection (its requests); false once it has ended.
    @discardableResult
    public func write(_ text: String) -> Bool {
      writing.lock()
      defer { writing.unlock() }
      lock.lock()
      let open = fd >= 0 && !endedHere ? fd : -1
      lock.unlock()
      return open >= 0 && ControlClient.write(text, to: open)
    }

    /// Whether the app's lines have ended (the session closed, the app gone).
    public var hasEnded: Bool {
      lock.lock()
      defer { lock.unlock() }
      return linesOver
    }

    /// The app ended it (its last line read): for one that streams until it's done (peaks followed for some seconds).
    func ended() {
      writing.lock()  // no write under way on it as it closes
      lock.lock()
      if fd >= 0, !endedHere { appEnded = true }  // not ended here: the app's doing
      linesOver = true
      if fd >= 0 {
        close(fd)  // its reader done with it
        fd = -1
      }
      lock.unlock()
      writing.unlock()
      over.signal()
    }

    /// Waits until the app ends it.
    public func waitUntilEnded() {
      over.wait()
      over.signal()
    }
  }

  /// Whether the other end is still there. An end of file or a hang-up may be the asker having closed only its sending
  /// side (as some clients do after a request): a space written to it (harmless before the reply's JSON) tells that from
  /// one that has gone.
  static func peer(_ fd: Int32) -> Peer {
    var poller = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    guard poll(&poller, 1, 0) > 0 else { return .open }
    if poller.revents & Int16(POLLHUP | POLLERR) == 0 {
      var byte: UInt8 = 0
      if recv(fd, &byte, 1, MSG_PEEK | MSG_DONTWAIT) != 0 { return .open }
    }
    var space = UInt8(ascii: " ")
    return Darwin.write(fd, &space, 1) == 1 ? .halfClosed : .gone
  }

  /// Whether the other end is still there (see `peer`).
  static func isOpen(_ fd: Int32) -> Bool { peer(fd) != .gone }
}

/// A peak of the held trace: its frequency in hertz and its level in dBm, as read from the screen. For a recording's
/// peaks: its number as the window shows it, its highest level and when that came, when it came into the hold and when
/// it was last in it, and whether it still was at the end (times in seconds since 1970, as t0 and t1).
public struct PeakReading: Codable, Equatable, Sendable {
  public var frequency: Int64
  public var level: Double
  public var number: Int?
  public var at: Double?
  public var first: Double?
  public var last: Double?
  public var held: Bool?
  /// How many times the peaks were cleared before it came (clear-peaks): its number is unique within its segment,
  /// which began `since` (the recording's start, or the clear before it).
  public var segment: Int?
  public var since: Double?
  /// Its own name in the reply or the stream, the same in every event about it and in the list at the end.
  public var key: Int?
  /// Why it's no longer held: "cleared", or "no longer a peak" (the rules, as the held noise or a neighbour rose round
  /// a borderline one; with a hold period, its level faded).
  public var why: String?
  /// True for a peak labelled by hand in the window (a ⌘-click on it); left out otherwise.
  public var byHand: Bool?
  /// For `peaks` over the screen: when its signal was first and last seen in the live sweeps over the seconds asked
  /// (ISO 8601, to the millisecond), from the first sweep of its longest run to the last, a gap of up to two sweeps
  /// counting as seen; that Duration in seconds, to a tenth; and how many sweeps saw it, as the side list measures them
  /// (`PeakLog`). Left out where not measured: from the levels read (`from` "data"), followed, or recorded.
  public var firstSeen: String?
  public var lastSeen: String?
  public var durationSeconds: Double?
  public var sweeps: Int?
  /// For `peaks`: "near" or "compressing" when the window's side list warns of this signal (its level near the
  /// tinySA's compression point, or over it); left out otherwise.
  public var inputWarning: String?

  public init(
    frequency: Int64, level: Double, number: Int? = nil, at: Double? = nil, first: Double? = nil, last: Double? = nil,
    held: Bool? = nil, segment: Int? = nil, why: String? = nil
  ) {
    self.frequency = frequency
    self.level = level
    self.number = number
    self.at = at
    self.first = first
    self.last = last
    self.held = held
    self.segment = segment
    self.why = why
  }
}

/// How finely the screen resolves frequencies and levels: one column, one row of the graph.
public struct Resolution: Codable, Equatable, Sendable {
  public var hertz: Int64
  public var decibels: Double

  public init(hertz: Int64, decibels: Double) {
    self.hertz = hertz
    self.decibels = decibels
  }
}

/// A connection's writing end in the app: lines, the spaces that say it's still at a request, and the space that tells
/// a half-closed asker from one that has gone, one at a time, so a space never lands inside a line.
final class ConnectionWriter: @unchecked Sendable {
  private let fd: Int32
  private let lock = NSLock()
  private var closed = false
  /// A write to it failed and the other end was found gone.
  private var gone = false

  init(fd: Int32) { self.fd = fd }

  /// Writes `text`; false once the reply is written, or when the other end has gone. A write that fails tells that it
  /// has, where asking can't any more (`ControlConnection.isOpen`, once it has closed its sending side).
  @discardableResult
  func write(_ text: String) -> Bool {
    lock.locked { () -> Bool in
      guard !closed else { return false }
      let written = ControlClient.write(text, to: fd)
      if !written, ControlClient.peer(fd) == .gone { gone = true }
      return written
    }
  }

  func peer() -> ControlClient.Peer { lock.locked { closed || gone ? .gone : ControlClient.peer(fd) } }

  /// Whether a write found the other end gone.
  var foundGone: Bool { lock.locked { gone } }

  /// The last line written: nothing more (the connection is about to close, its number to be used again).
  func close() { lock.locked { closed = true } }

  /// The last line, and nothing after it, in one step: a late reply can't come after it.
  func writeLast(_ text: String) {
    lock.locked {
      if !closed { _ = ControlClient.write(text, to: fd) }
      closed = true
    }
  }

  /// `body`, with a space written every `seconds` meanwhile: a program waiting for the reply hears the app is still at
  /// it however long the work takes (a recording of hours, a wait for the person), and gives up only on silence.
  /// Spaces are allowed before a line's JSON.
  func keepingAlive<T>(every seconds: TimeInterval, _ body: () -> T) -> T {
    let stop = DispatchSemaphore(value: 0)
    let stopped = DispatchSemaphore(value: 0)
    Thread { [self] in
      while stop.wait(timeout: .now() + seconds) == .timedOut { write(" ") }
      stopped.signal()
    }.start()
    defer {
      stop.signal()
      stopped.wait()
    }
    return body()
  }
}

/// A program's connection to the app, as its request is answered (`ControlServer`): whether it still waits, lines to
/// it before the reply (a session's first line, its events, its replies), and, for a session, the lines it writes
/// after its request: its requests (`lines`).
public final class ControlConnection: @unchecked Sendable {
  private let fd: Int32
  private let writer: ConnectionWriter
  private let lock = NSLock()
  private var buffered: [UInt8]
  private var reading: ConnectionLines?
  private var finished = false
  private let halfClosed = Latch()

  init(fd: Int32, writer: ConnectionWriter, buffered: [UInt8]) {
    self.fd = fd
    self.writer = writer
    self.buffered = buffered
  }

  /// Whether the program still waits. One that closed only its sending side still waits for the reply. Once that's
  /// known, asking again would write it a space each time, so it's taken to wait until a write to it fails: the space
  /// every few seconds while its request is worked on (`ConnectionWriter.keepingAlive`), or a line of its session.
  /// Without that, one that closed its sending side and went away a moment later (as the command line does when its
  /// session ends: it shuts the connection, then closes it) was taken to wait for good, and what it had asked for ran
  /// to its end for nobody.
  public func isOpen() -> Bool {
    if halfClosed.isSet { return !writer.foundGone }
    switch writer.peer() {
    case .open: return true
    case .halfClosed:
      halfClosed.set()
      return true
    case .gone: return false
    }
  }

  /// A line to the program; false once it has gone (or the reply is written).
  @discardableResult
  public func send(_ line: ControlReply) -> Bool { writer.write(line.line() + "\n") }

  /// The lines the program writes after its request, read in turn, from a copy of the connection of their own: safe to
  /// go on reading after the reply is written and the connection closed (they end then). Made once.
  func lines() -> ConnectionLines? {
    lock.locked {
      if let reading { return reading }
      guard !finished else { return nil }
      let copy = dup(fd)
      guard copy >= 0 else { return nil }
      reading = ConnectionLines(fd: copy, bytes: buffered)
      buffered.removeAll()
      return reading
    }
  }

  /// The reply written: lines being read end (the connection shut, which wakes their reader).
  func finish() {
    lock.locked {
      finished = true
      if reading != nil { shutdown(fd, SHUT_RDWR) }
    }
  }
}

/// A session's lines from its connection (`ControlConnection.lines`): its own copy of the connection, closed when done.
final class ConnectionLines: @unchecked Sendable {
  private let fd: Int32
  private let reader: ControlClient.LineReader
  private let lock = NSLock()
  private var closed = false

  init(fd: Int32, bytes: [UInt8]) {
    self.fd = fd
    reader = ControlClient.LineReader(fd: fd, bytes: bytes)
  }

  /// The next line, waited for: nil at the connection's end, or once `cancelled`.
  func next(cancelled: () -> Bool) -> String? { reader.nextLine(cancelled: cancelled) }

  /// The next line if it's here already, without taking it.
  func peek() -> String? { reader.peek() }

  func close() {
    lock.locked {
      guard !closed else { return }
      closed = true
      Darwin.close(fd)
    }
  }
}

/// A switch set once, read from any thread.
final class Latch: @unchecked Sendable {
  private let lock = NSLock()
  private var on = false
  var isSet: Bool { lock.locked { on } }
  func set() { lock.locked { on = true } }
}
