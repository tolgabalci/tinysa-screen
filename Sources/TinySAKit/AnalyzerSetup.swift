import Foundation

/// The analyzer's set-up as tinySA Screen recommends it. Trace 1 is tinySA Screen's own: always live, its peaks
/// follow it (and programs' `data 2` reads it). The rest is recommended, each item chosen in Settings: Trace 2 in Max
/// Decay (hidden while peaks are kept for under a minute, and on Trace 3 while tinySA Markers hold their peaks on Trace
/// 2), Traces 3 and 4 off, the small waterfall, no MEASURE, no markers (but the analyzer's own markers as the Peaks
/// menu's choice), sweeping (not paused, TRIGGER on AUTO), the spectrum analyzer (not the signal generator), levels in
/// dBm, the attenuation on AUTO where it was 0 dB by hand (kept calm by the app's attenuation hold; more attenuation set
/// by hand is the person's protection, and left). Read from the analyzer's console and its screen's left panel; put
/// right with console commands, the waterfall with presses of DISPLAY › WATERFALL.
public enum AnalyzerSetup {
  /// What the recommended set-up covers.
  public enum Item: String, CaseIterable, Codable, Sendable {
    case trace1, trace2, trace3, trace4, waterfall, measure, markers, sweeping, analyzer, dBm, span, reference
    case attenuation
    case multiBand
    case points

    /// In Settings: what it sets, as the analyzer names it.
    public var title: String {
      switch self {
      case .trace1: return "Trace 1: Live"
      case .trace2: return "Trace 2: Max Decay"
      case .trace3: return "Trace 3: Off"
      case .trace4: return "Trace 4: Off"
      case .waterfall: return "Waterfall: Small"
      case .measure: return "MEASURE: Off"
      case .markers: return "Markers: Off"
      case .sweeping: return "Sweeping: On"
      case .analyzer: return "Mode: Spectrum Analyzer"
      case .dBm: return "Levels: dBm"
      case .span: return "Zero Span: Off"
      case .reference: return "Ref Level: Auto"
      case .attenuation: return "Attenuation: Auto"
      case .multiBand: return "Multi Band: Off"
      case .points: return "Sweep Points: \(AnalyzerSetup.fullPoints)"
      }
    }

    /// Why, and the analyzer's own way to it: a tooltip.
    public var help: String {
      switch self {
      case .trace1:
        return "Peak hold reads Trace 1, so it's always set to Live when the tinySA is found (TRACE › TRACE 1 › ENABLE, "
          + "CALC › OFF)"
      case .trace2:
        return "Shows recent peaks in green, fading over time (TRACE › TRACE 2 › CALC › MAX DECAY). Hidden while peaks "
          + "are held for under a minute, as its own hold and fade would be out of step with them. While tinySA "
          + "Markers is chosen in the Peaks menu, it holds their peaks in Max Hold instead, and Trace 3 shows Max "
          + "Decay."
      case .trace3:
        return "Turns Trace 3 off (TRACE › TRACE 3). While tinySA Markers is chosen in the Peaks menu, it shows Max "
          + "Decay in place of Trace 2, which holds their peaks."
      case .trace4: return "Turns Trace 4 off (TRACE › TRACE 4)"
      case .waterfall:
        return "Shows the waterfall at its small size under the graph (DISPLAY › WATERFALL)."
      case .measure:
        return "Turns measurements off (MEASURE › OFF). They add markers and draw over the graph."
      case .markers:
        return "Turns the tinySA's markers off (MARKER), unless they're chosen in the Peaks menu. Peak hold pauses "
          + "while markers show."
      case .sweeping:
        return "Makes sure the tinySA isn't paused (PAUSE) and its trigger is Auto. A waiting trigger stops the sweep."
      case .analyzer: return "Spectrum analyzer mode, not the signal generator (MODE › LOW INPUT)"
      case .dBm: return "Shows levels in dBm (LEVEL › UNIT). Peak hold reads levels as dBm."
      case .span:
        return "Sweeps a span instead of zero span (FREQUENCY). Reset returns to the last span \(Edition.name) saw, or "
          + "0–800 MHz."
      case .reference:
        return "Sets the reference level to Auto, the tinySA's default (LEVEL › REF LEVEL › AUTO). A manual level can "
          + "push the trace off the graph."
      case .attenuation:
        return "Sets the attenuation to AUTO (LEVEL › ATTENUATE › AUTO) where it's 0 dB by hand, so a strong signal gets "
          + "the attenuation it needs. Attenuation hold keeps it from jumping with every burst. Attenuation set by hand "
          + "above 0 dB is left as it is."
      case .multiBand:
        return "Sweeps one span, not a list of bands (FREQUENCY › MULTI BAND). MEASURE › HARMONIC turns MULTI BAND on "
          + "and MEASURE › OFF leaves it on, so the tinySA kept sweeping the harmonics and a band chosen had no effect."
      case .points:
        return "Sweeps \(AnalyzerSetup.fullPoints) points, the tinySA's most (DISPLAY › SWEEP POINTS). With fewer, a "
          + "peak's frequency is known only to the nearest point and narrow signals fall between points."
      }
    }

    /// Trace 1: always set up, whatever Settings has.
    public static let required: Set<Item> = [.trace1]

    /// What it set, as a set-up says it: Max Decay's trace (`AnalyzerTraces.decayTrace`, Trace 3 while the analyzer's
    /// own markers hold their peaks on Trace 2, `kept`) in Max Decay, hidden while peaks are kept for under a minute
    /// (`AnalyzerTraces.hidesDecay`); the others by their `title`.
    public func title(hidingDecay hidden: Bool, keeping kept: Int? = nil) -> String {
      let decay = AnalyzerTraces.decayTrace(keeping: kept)
      guard let n = Self.traces.firstIndex(of: self).map({ $0 + 1 }), n == decay else { return title }
      return "Trace \(n): Max Decay" + (hidden ? ", Hidden" : "")
    }

    /// The traces' items, Trace 1 first.
    public static let traces: [Item] = [.trace1, .trace2, .trace3, .trace4]
  }

  /// The left panel's flags, read from a picture: what shows between the scale ("10/") and "Atten:".
  public struct Panel: Equatable, Sendable {
    public var paused = false
    /// TRIGGER on NORMAL or SINGLE.
    public var armed = false
    /// Several bands at once (FREQUENCY › MULTI BAND, "MULTI" in the panel): MEASURE › HARMONIC turns it on, and
    /// MEASURE › OFF leaves it on.
    public var multiBand = false
    /// The measurement running, by its name ("OIP3"), or nil for none.
    public var measurement: String?
    /// Trace 1 shows another trace taken from it (TRACE › SUBTRACT): "Norm." in the panel.
    public var subtract = false
    /// The reference level set by hand (green in the panel; white when it's AUTO); nil when its colour can't be told.
    public var manualReference: Bool?
    /// The attenuation set by hand (green in the panel; white on AUTO at 0 dB, red on AUTO above it); nil when its
    /// colour can't be told.
    public var manualAttenuation: Bool?

    public init(
      paused: Bool = false, armed: Bool = false, multiBand: Bool = false, measurement: String? = nil,
      subtract: Bool = false, manualReference: Bool? = nil, manualAttenuation: Bool? = nil
    ) {
      self.paused = paused
      self.armed = armed
      self.multiBand = multiBand
      self.measurement = measurement
      self.subtract = subtract
      self.manualReference = manualReference
      self.manualAttenuation = manualAttenuation
    }
  }

  /// The set-up as read (and followed since): each part nil while it isn't known.
  public struct State: Equatable, Sendable {
    public var traces: AnalyzerTraces.State?
    /// The markers on, by number.
    public var markers: [Int]?
    public var paused: Bool?
    public var panel: Panel?
    public var waterfall: Waterfall?
    /// The signal generator (MODE › OUTPUT), not the spectrum analyzer.
    public var output: Bool?
    /// The levels' unit, as `trace` lists it ("dBm").
    public var unit: String?
    /// The span swept (`sweep`): start equal to stop in zero span.
    public var span: SweepRange?
    /// The resolution bandwidth in use, in hertz (`rbw`'s reply: AUTO's value too), nil while it isn't known: after a
    /// span change until it's read again, as AUTO follows the span.
    public var rbw: Double?
    /// How long a sweep takes, in seconds (`sweeptime`'s reply), nil while it isn't known, as `rbw`.
    public var sweepTime: TimeInterval?
    /// External gain (LEVEL › EXT GAIN, `ext_gain`), in dB: −20 for a 20 dB pad on the input, the levels then at the
    /// antenna. Nil while it isn't known.
    public var externalGain: Double?
    /// The attenuation in use, in dB (`attenuate`'s reply: its usage, then the value; AUTO's too), nil while it isn't
    /// known. With the panel's colour (`Panel.manualAttenuation`), it tells 0 dB by hand, which Attenuation: Auto puts
    /// on AUTO, from more set by hand, which is left.
    public var attenuation: Double?
    /// Trace 1 frozen (TRACE › FREEZE): the console can't read it, so it's told from the window's pictures
    /// (`FreezeWatch`) or from `trace 1 freeze on|off` sent; nil when neither has told.
    public var traceOneFrozen: Bool?
    /// FREQUENCY › SHIFT FREQ: how far the screen's frequencies are moved from the span swept, in hertz (+10 MHz shows
    /// 902–928 MHz as 912–938 MHz). The console gives the span unshifted, so it's told from the screen's labels against
    /// `sweep` (`frequencyShift(shown:swept:)`). Nil when not moved, or not known.
    public var frequencyShift: Int64?
    /// The reference level set by hand by the app's hold (`ReferenceHold`), where the tinySA's AUTO raised it: AUTO all
    /// the same for Ref Level: Auto, so a set-up doesn't undo it.
    public var referenceHeld = false
    /// The app manages the reference level (Peaks › tinySA Markers with the Ref level hold on, which raises it for the
    /// markers' readouts and puts AUTO back on): one set by hand is the app's to keep or end, not a difference.
    public var referenceManaged = false
    /// The attenuation set by hand by the app's attenuation hold (`AttenuationHold`), which does AUTO's job: AUTO all the
    /// same for Attenuation: Auto, so a set-up doesn't undo it.
    public var attenuationHeld = false

    public init(
      traces: AnalyzerTraces.State? = nil, markers: [Int]? = nil, paused: Bool? = nil, panel: Panel? = nil,
      waterfall: Waterfall? = nil, output: Bool? = nil, unit: String? = nil, span: SweepRange? = nil,
      traceOneFrozen: Bool? = nil
    ) {
      self.traces = traces
      self.markers = markers
      self.paused = paused
      self.panel = panel
      self.waterfall = waterfall
      self.output = output
      self.unit = unit
      self.span = span
      self.traceOneFrozen = traceOneFrozen
    }

    /// Zero span (CW): start and stop the same.
    public var zeroSpan: Bool? { span.map { $0.start == $0.stop } }

    /// The span as the screen shows it: the span swept moved by SHIFT FREQ's offset.
    public var shownSpan: SweepRange? {
      guard let span, let shift = frequencyShift else { return nil }
      return SweepRange(start: span.start + shift, stop: span.stop + shift, points: span.points)
    }

    /// Trace 1 as the tinySA names it when it isn't live: "off", its CALC button ("MIN HOLD", "AVER 4"), "SUBTRACT" or
    /// "FREEZE". Nil while it's live or not known. Peak hold reads Trace 1, so the window's peaks are off meanwhile.
    public var traceOneNotLive: String? {
      guard let trace = traces?[1] else { return nil }
      if !trace.on { return "off" }
      if let mode = trace.mode, mode != .live { return mode.analyzerName }
      if panel?.subtract == true { return "SUBTRACT" }
      if traceOneFrozen == true { return "FREEZE" }
      return nil
    }

    /// What a program's reply says when Trace 1 isn't live (`traceOneNotLive`), and where to set it live on the tinySA.
    public static func traceOneNote(_ notLive: String) -> String {
      let needs = "and peaks need it live."
      switch notLive {
      case "off": return "Trace 1 is off on the tinySA, \(needs) Turn on TRACE › TRACE 1 › ENABLE."
      case "SUBTRACT": return "Trace 1 shows SUBTRACT on the tinySA, \(needs) Turn off TRACE › SUBTRACT."
      case "FREEZE": return "Trace 1 is frozen on the tinySA, \(needs) Turn off TRACE › FREEZE."
      default: return "Trace 1 is in \(notLive) on the tinySA, \(needs) Set TRACE › CALC › OFF."
      }
    }
  }

  /// The console commands that read the set-up: the traces (`AnalyzerTraces.read`), `marker` (a line for each marker
  /// on), `status` (Paused or Resumed), `level` (its usage only on the signal generator), `sweep` (start, stop,
  /// points), and `rbw`, `sweeptime`, `ext_gain` and `attenuate`, each its usage and then the value in use (firmware
  /// v1.4's sa_cmd.c). They change nothing.
  public static let read =
    AnalyzerTraces.read + ["marker", "status", "level", "sweep", "rbw", "sweeptime", "ext_gain", "attenuate"]
  /// `read` without `rbw`, `sweeptime`, `ext_gain` and `attenuate`.
  public static let readWithoutReadings = Array(read.dropLast(4))

  /// The set-up from the replies to `read`, in its order (the screen's parts not in it); nil when they aren't the
  /// analyzer's.
  public static func state(from replies: [String]) -> State? {
    let traceCount = AnalyzerTraces.read.count
    // `rbw`, `sweeptime`, `ext_gain` and `attenuate` last, and optional: a reply without them is read as far as it goes.
    guard replies.count >= traceCount + 4, replies.count <= read.count,
      let traces = AnalyzerTraces.state(from: Array(replies[0..<traceCount]))
    else { return nil }
    var state = State(traces: traces)
    state.markers = markersOn(replies[traceCount])
    let status = replies[traceCount + 1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    state.paused = status.hasSuffix("paused") ? true : status.hasSuffix("resumed") ? false : nil
    state.output = replies[traceCount + 2].lowercased().contains("usage")
    state.unit = unit(from: replies[0])
    state.span = span(from: replies[traceCount + 3])
    func reply(_ k: Int) -> String? { traceCount + k < replies.count ? replies[traceCount + k] : nil }
    state.rbw = reply(4).flatMap { value(in: $0, unit: "Hz") }
    state.sweepTime = reply(5).flatMap { value(in: $0, unit: "s") }
    state.externalGain = reply(6).flatMap { value(in: $0, unit: "") }
    state.attenuation = reply(7).flatMap { value(in: $0, unit: "") }
    return state
  }

  /// The value a reading command gives after its usage line, in its plain unit: "300kHz" or "300000.0Hz" for 300000
  /// (`unit` "Hz"), "535ms" or "1.120s" for 0.535 or 1.12 (`unit` "s"), "-20.0" for −20 (no unit). SI prefixes as the
  /// firmware's printf writes them (p n u m k M G). Nil for a reply without one: a refusal, another firmware's words.
  static func value(in reply: String, unit: String) -> Double? {
    let lines = reply.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
    guard let line = lines.last(where: { !$0.isEmpty && !$0.lowercased().hasPrefix("usage") }) else { return nil }
    return engineering(line, unit: unit)
  }

  /// A number with an SI prefix and `unit` after it, as the firmware and its screen write them: "300kHz", "-20.0",
  /// "1.120s". Nil when it isn't one.
  static func engineering(_ text: String, unit: String) -> Double? {
    var rest = Substring(text.trimmingCharacters(in: .whitespaces))
    if !unit.isEmpty {
      guard rest.lowercased().hasSuffix(unit.lowercased()) else { return nil }
      rest = rest.dropLast(unit.count)
    }
    let prefixes: [Character: Double] = ["p": 1e-12, "n": 1e-9, "u": 1e-6, "µ": 1e-6, "m": 1e-3, "k": 1e3, "K": 1e3,
      "M": 1e6, "G": 1e9]
    var scale = 1.0
    if let last = rest.last, let factor = prefixes[last] {
      scale = factor
      rest = rest.dropLast()
    }
    guard let number = Double(rest.trimmingCharacters(in: .whitespaces)), number.isFinite else { return nil }
    return number * scale
  }

  /// The span a `sweep` reply gives ("902000000 928000000 450"); nil for another reply.
  static func span(from reply: String) -> SweepRange? {
    let words = reply.split(whereSeparator: { $0 == " " || $0.isNewline })
    guard words.count >= 2, let start = Int64(words[0]), let stop = Int64(words[1]), stop >= start else { return nil }
    return SweepRange(start: start, stop: stop, points: words.count > 2 ? Int(words[2]) : nil)
  }

  /// The points a tinySA Ultra sweeps at most (DISPLAY › SWEEP POINTS: 25, 50, 100, 200, 290 or 450, firmware
  /// `points_setting`), as Sweep Points sets them.
  public static let fullPoints = 450

  /// The span Reset sets in place of zero span when none was seen before: the tinySA Ultra's own default, 0–800 MHz.
  public static let defaultSpan = SweepRange(start: 0, stop: 800_000_000)

  /// The span a read shows, as one to go back to after zero span or MULTI BAND: not zero span's single frequency, nor
  /// the span the analyzer reports in MULTI BAND (its bands', 10–170 Hz after a harmonic measurement of 20 Hz).
  public static func spanSeen(_ state: State) -> SweepRange? {
    guard let span = state.span, state.zeroSpan == false, state.panel?.multiBand != true else { return nil }
    return span
  }

  /// The markers a `marker` reply lists as on: "1 449 22 5.60e+01", a line each (number, point, Hz, level).
  static func markersOn(_ reply: String) -> [Int] {
    reply.split(whereSeparator: \.isNewline).compactMap { line in
      let words = line.split(separator: " ")
      guard words.count >= 4, let n = Int(words[0]), (1...AnalyzerMarkers.count).contains(n) else { return nil }
      return n
    }
  }

  /// The unit a `trace` reply gives its traces ("1: dBm 10.0 10.0"); nil with none on. The analyzer's font has its µ
  /// at character 0x1D ("dB\u{1D}V" for dBµV).
  public static func unit(from reply: String) -> String? {
    for line in reply.split(whereSeparator: \.isNewline) {
      let words = line.split(separator: " ")
      if words.count >= 2, words[0].hasSuffix(":") { return words[1].replacingOccurrences(of: "\u{1D}", with: "µ") }
    }
    return nil
  }

  // MARK: The screen's left panel

  /// The left panel's flags on a tinySA Ultra's screen (480 × 320), read with the Mac's text recognition; nil where
  /// they can't be told (another screen, the signal generator's, an unreadable panel). Not on the main thread.
  public static func panel(on screen: Snapshot) -> Panel? {
    guard screen.width == 480, screen.height == 320, let image = screen.image() else { return nil }
    for zoom in [6, 8] {
      let lines = LabelReader.lines(in: image, region: (0, 0, 31, 282), zoom: zoom)
      if var panel = panel(from: lines.map { ($0.top, $0.text) }) {
        panel.manualReference = manualReference(on: screen)
        if let atten = lines.first(where: { word($0.text).hasPrefix("ATT") }) {
          panel.manualAttenuation = manualAttenuation(on: screen, top: atten.top)
        }
        return panel
      }
    }
    return nil
  }

  /// What the left panel says of the resolution bandwidth ("RBW:", in hertz), the sweep's time ("Scan:", in seconds)
  /// and EXTERNAL GAIN ("Gain:", in dB), each nil where it can't be read. The console says them exactly (`state(from:)`):
  /// this is for pictures alone, a program's or a feeder's.
  public struct Readings: Equatable, Sendable {
    public var rbw: Double?
    public var sweepTime: TimeInterval?
    public var externalGain: Double?

    public init(rbw: Double? = nil, sweepTime: TimeInterval? = nil, externalGain: Double? = nil) {
      self.rbw = rbw
      self.sweepTime = sweepTime
      self.externalGain = externalGain
    }
  }

  /// The panel's readings on a tinySA Ultra's screen (480 × 320), read with the Mac's text recognition left of the
  /// graph, where no trace draws: each label, then its value on the line under it. Read at five sizes, each value the
  /// one most of them read: the panel's small font misreads a digit at some sizes and not at others ("1.332s" read as
  /// "1.832=" at two of them). Nil where none can be read (another screen). Not on the main thread.
  public static func readings(on screen: Snapshot) -> Readings? {
    guard screen.width == 480, screen.height == 320, let image = screen.image() else { return nil }
    let reads = [9, 4, 10, 8, 6].map { zoom in
      readings(from: LabelReader.lines(in: image, region: (0, 0, 30, 282), zoom: zoom).map { ($0.top, $0.text) })
    }
    /// The value most reads give, the first of them on a tie.
    func most(_ values: [Double?]) -> Double? {
      let read = values.compactMap { $0 }
      var best: (value: Double, count: Int)?
      for value in read {
        let count = read.filter { $0 == value }.count
        if count > best?.count ?? 0 { best = (value, count) }
      }
      return best?.value
    }
    let voted = Readings(
      rbw: most(reads.map(\.rbw)), sweepTime: most(reads.map(\.sweepTime)), externalGain: most(reads.map(\.externalGain)))
    return voted == Readings() ? nil : voted
  }

  /// The readings from the panel's lines as read (each line's top and words): a label's value is the next line, within
  /// 16 rows under it.
  static func readings(from lines: [(top: Int, text: String)]) -> Readings {
    let sorted = lines.sorted { $0.top < $1.top }
    func value(after label: (String) -> Bool) -> String? {
      guard let i = sorted.firstIndex(where: { label(word($0.text)) }), i + 1 < sorted.count,
        sorted[i + 1].top - sorted[i].top <= 16
      else { return nil }
      return sorted[i + 1].text
    }
    // The panel's font as the reading takes it: "RBW:" as REWE or RBUE, "Scan:" as 5can, "Gain:" as Ggin. A bandwidth
    // that isn't one of the tinySA Ultra's filters is a misread.
    var read = Readings()
    read.rbw = value { $0.hasPrefix("R") && $0.count >= 3 }.flatMap(panelHertz).flatMap(filter)
    read.sweepTime = value { w in ["SC", "5C"].contains { w.hasPrefix($0) } && w.contains("A") }.flatMap(panelSeconds)
    let gainLabel = { (w: String) in (w.hasPrefix("G") || w.hasPrefix("6")) && w.contains("N") }
    read.externalGain = value(after: gainLabel).flatMap(panelDecibels)
    // The panel has its Gain line only while the external gain isn't 0 (v1.4-345's draw_cal_status): a panel read
    // whole without one has 0.
    if read.externalGain == nil, read.rbw != nil, read.sweepTime != nil, !sorted.contains(where: { gainLabel(word($0.text)) }) {
      read.externalGain = 0
    }
    return read
  }

  /// The panel's figures with the font's look-alikes as digits (O and o as 0, I and l as 1, Z as 2, S as 5, B as 8),
  /// its words in capitals: "3OOkHz" as "300KHZ".
  private static func panelText(_ text: String) -> String {
    String(word(text).filter { !$0.isWhitespace })
  }

  /// The tinySA Ultra's resolution bandwidths (v1.4-345): its panel shows one of these, whatever was asked.
  static let filters: [Double] = [200, 1_000, 3_000, 10_000, 30_000, 100_000, 300_000, 600_000, 850_000]

  /// `hertz` as one of the filters, or nil when it's none of them (a misread digit).
  static func filter(_ hertz: Double) -> Double? { filters.first { abs($0 - hertz) <= $0 * 0.01 } }

  /// A bandwidth as the panel writes one, "300kHz", "3MHz", "850kHz", "200Hz", in hertz.
  static func panelHertz(_ text: String) -> Double? {
    var t = panelText(text)
    // Its end: HZ, read as H2, HZ or 112 at worst; the prefix before it K or M (k read in capitals).
    for end in ["HZ", "H2", "HE"] where t.hasSuffix(end) {
      t.removeLast(end.count)
      break
    }
    if t.hasSuffix("H") { t.removeLast() }
    var scale = 1.0
    if let last = t.last, let factor = ["K": 1e3, "M": 1e6, "G": 1e9][last] {
      scale = factor
      t.removeLast()
    }
    guard let number = digits(t), number > 0 else { return nil }
    return number * scale
  }

  /// A sweep's time as the panel writes one, "530ms", "1.332s", "60.0s", in seconds.
  static func panelSeconds(_ text: String) -> TimeInterval? {
    var t = panelText(text)
    // Its s read as 5, $, = or a colon.
    guard let last = t.last, "S5$=:".contains(last) else { return nil }
    t.removeLast()
    var scale = 1.0
    if t.hasSuffix("M") || t.hasSuffix("RN") {
      t.removeLast(t.hasSuffix("M") ? 1 : 2)
      scale = 1e-3
    }
    guard let number = digits(t), number > 0 else { return nil }
    return number * scale
  }

  /// EXTERNAL GAIN as the panel writes it, "-20.0dB", in dB: the number before its unit (cut short where the graph
  /// begins).
  static func panelDecibels(_ text: String) -> Double? {
    let t = panelText(text).replacingOccurrences(of: "\u{2212}", with: "-").replacingOccurrences(of: "—", with: "-")
    var number = ""
    for c in t {
      if number.isEmpty, c == "-" || c == "+" {
        number.append(c)
      } else if c.isNumber || c == "." || "OIZ".contains(c) {
        number.append(c)
      } else if !number.isEmpty {
        break
      }
    }
    return digits(number)
  }

  /// A number from the panel's figures, look-alikes as digits; nil when it isn't one.
  private static func digits(_ text: String) -> Double? {
    let map: [Character: Character] = ["O": "0", "D": "0", "I": "1", "L": "1", "Z": "2", "S": "5", "B": "8"]
    let figures = String(text.map { map[$0] ?? $0 })
    guard !figures.isEmpty, let number = Double(figures), number.isFinite else { return nil }
    return number
  }

  /// Whether "Atten:" and the value under it are drawn green, set by hand, or as AUTO draws them: white at 0 dB, red
  /// above it (firmware v1.4-333's draw_cal_status). `top`: the row of "Atten:"'s top as read. Nil when the colour
  /// can't be told.
  static func manualAttenuation(on screen: Snapshot, top: Int) -> Bool? {
    var green = 0
    var auto = 0
    // The label and its value, 8 rows apart: clear of the line above and of the one below ("Spur:", 24 rows down).
    for y in max(0, top - 2)..<min(screen.height, top + 17) {
      for x in 0..<30 {
        let (r, g, b) = screen.rgb(x: x, y: y)
        if g > 180, r < 120, b < 120 {
          green += 1
        } else if r > 180, g > 180, b > 180 {
          auto += 1  // white
        } else if r > 200, g < 170, b < 170, r - g > 60 {
          auto += 1  // red, #FF8183 on a tinySA Ultra+
        }
      }
    }
    guard green + auto >= 8 else { return nil }
    return green > auto
  }

  /// Whether the reference level at the panel's top (and its unit under it) is drawn green, set by hand, or white, as
  /// AUTO keeps it (firmware v1.4-333: red while the levels aren't calibrated); nil when it can't be told.
  static func manualReference(on screen: Snapshot) -> Bool? {
    var green = 0
    var white = 0
    for y in 0..<16 {
      for x in 0..<30 {
        let (r, g, b) = screen.rgb(x: x, y: y)
        if g > 180, r < 120, b < 120 {
          green += 1
        } else if r > 180, g > 180, b > 180 {
          white += 1
        }
      }
    }
    guard green + white >= 8 else { return nil }
    return green > white
  }

  /// The flags from the panel's lines as read (each line's top and words): those between the scale and "Atten:".
  /// Nil when either of those isn't found.
  static func panel(from lines: [(top: Int, text: String)]) -> Panel? {
    let sorted = lines.sorted { $0.top < $1.top }.map { (top: $0.top, text: word($0.text)) }
    guard let scale = sorted.firstIndex(where: { $0.text.hasSuffix("/") && $0.text.contains(where: \.isNumber) }),
      let atten = sorted.firstIndex(where: { $0.text.hasPrefix("ATT") }), atten > scale
    else { return nil }
    var panel = Panel()
    // "Norm.", further down: Trace 1 SUBTRACT. The reading takes the font's N for an H ("Horm.", as "Hov" for Nov).
    panel.subtract = sorted.contains { $0.text.hasPrefix("NORM") || $0.text.hasPrefix("HORM") }
    for line in sorted[(scale + 1)..<atten] where !line.text.isEmpty {
      if line.text.hasPrefix("PAUS") {
        panel.paused = true
      } else if line.text.hasPrefix("ARM") {
        panel.armed = true
      } else if line.text.hasPrefix("MULT") {
        panel.multiBand = true
      } else {
        panel.measurement = measurementName(line.text) ?? line.text
      }
    }
    return panel
  }

  /// A line as the panel's font has it: capitals, look-alikes as what they look like (a Cyrillic "З" for a 3).
  static func word(_ text: String) -> String {
    // The panel's small font read as letters that look like its digits: a Cyrillic "З" for a 3, "Ч" for a 4 ("4dB" read
    // as "ЧdB" at both sizes, as a tinySA Ultra+ draws it).
    let plain = LabelReader.plain(text).uppercased().map { $0 == "З" ? "3" : $0 == "Ч" ? "4" : $0 }
    return String(plain).trimmingCharacters(in: .whitespaces)
  }

  /// The measurements by the panel's word for each (firmware v1.4-333's MEASUREMENT_TEXT), and their MEASURE names.
  static let measurements: [(word: String, name: String)] = [
    ("HARM", "Harmonic"), ("OIP3", "OIP3"), ("PN", "Phase Noise"), ("SNR", "SNR"), ("PASS", "−3 dB Width"),
    ("WIDTH", "Occupied Width"), ("AM", "AM"), ("FM", "FM"), ("THD", "THD"), ("CP", "Channel Power"),
    ("NF T", "Noise Figure"), ("NF S", "Noise Figure"), ("NF V", "Noise Figure"), ("NF A", "Noise Figure"),
    ("LIN", "Linearity"), ("DECONF", "Deconvolution"),
  ]

  /// A measurement's name from the panel's word as read: exactly, or (four letters or more) one letter misread
  /// ("SHR" for SNR, "0IP3").
  static func measurementName(_ word: String) -> String? {
    let read = word.replacingOccurrences(of: "0", with: "O")
    if let exact = measurements.first(where: { $0.word == read || $0.word == word }) { return exact.name }
    return measurements.first { entry in
      entry.word.count >= 3 && entry.word.count == read.count
        && zip(entry.word, read).filter { $0 != $1 }.count <= 1
    }?.name
  }

  // MARK: What differs, and putting it right

  /// An item not as recommended: which, and how it is now ("Trace 2 is off").
  public struct Difference: Equatable, Sendable {
    public var item: Item
    public var now: String

    public init(item: Item, now: String) {
      self.item = item
      self.now = now
    }
  }

  /// Where `state` isn't as recommended, for `items` (Trace 1 always), in the items' order: only what's known.
  /// `kept`: the trace the analyzer's own markers hold their peaks on, left as it is; `ownMarkers`: the Peaks menu's
  /// choice is the analyzer's own markers, so markers on are as they should be; `hidingDecay`: peaks are kept for
  /// under a minute, so Max Decay's trace (Trace 2, or Trace 3 while `kept` is Trace 2) is recommended hidden in Max
  /// Decay (`AnalyzerTraces.hidesDecay`).
  public static func differences(
    _ state: State, items: Set<Item>, keeping kept: Int? = nil, ownMarkers: Bool = false,
    hidingDecay hidden: Bool = false
  ) -> [Difference] {
    let items = items.union(Item.required)
    var found: [Difference] = []
    for item in Item.allCases where items.contains(item) {
      switch item {
      case .trace1, .trace2, .trace3, .trace4:
        let n = Item.allCases.firstIndex(of: item)! + 1
        guard n != kept, let trace = state.traces?[n] else { continue }
        if !AnalyzerTraces.isSuggested(trace, n, hidingDecay: hidden, keeping: kept) {
          found.append(
            Difference(item: item, now: AnalyzerTraces.differs(trace, n, hidingDecay: hidden, keeping: kept)))
        } else if n == 1, state.panel?.subtract == true {
          found.append(Difference(item: item, now: "Trace 1 is showing SUBTRACT (TRACE › SUBTRACT)"))
        } else if n == 1, state.traceOneFrozen == true {
          found.append(Difference(item: item, now: "Trace 1 is frozen (TRACE › FREEZE)"))
        }
      case .waterfall:
        guard let waterfall = state.waterfall, waterfall != .small else { continue }
        let now =
          waterfall == .off ? "The waterfall is off" : waterfall == .big ? "The waterfall is big" : "The waterfall is at its biggest"
        found.append(Difference(item: item, now: now))
      case .measure:
        if let name = state.panel?.measurement {
          found.append(Difference(item: item, now: "MEASURE \(name) is on"))
        }
      case .markers:
        guard !ownMarkers, let markers = state.markers, !markers.isEmpty else { continue }
        let numbers = markers.map(String.init)
        let list =
          numbers.count == 1 ? "Marker \(numbers[0]) is" : "Markers \(numbers.dropLast().joined(separator: ", ")) and \(numbers.last!) are"
        found.append(Difference(item: item, now: "\(list) on"))
      case .sweeping:
        if state.paused == true || state.panel?.paused == true {
          found.append(Difference(item: item, now: "The tinySA is paused"))
        } else if state.panel?.armed == true {
          found.append(Difference(item: item, now: "A trigger is armed (TRIGGER isn't AUTO)"))
        }
      case .analyzer:
        if state.output == true {
          found.append(Difference(item: item, now: "The tinySA is in signal generator mode (MODE › Signal Generator)"))
        }
      case .dBm:
        if let unit = state.unit, unit != "dBm" { found.append(Difference(item: item, now: "Levels are in \(unit)")) }
      case .span:
        if state.zeroSpan == true, let span = state.span {
          found.append(Difference(item: item, now: "The tinySA is in zero span (CW \(Frequency.format(span.start)))"))
        }
        if let shift = state.frequencyShift { found.append(shiftDifference(shift)) }
      case .reference:
        if state.panel?.manualReference == true, !state.referenceHeld, !state.referenceManaged {
          found.append(Difference(item: item, now: "The reference level is set manually (REF LEVEL isn't AUTO)"))
        }
      case .attenuation:
        // Only 0 dB by hand, as earlier versions of the app set it: more attenuation set by hand is the person's own
        // protection, and one not read can't be told from it, so both are left. The attenuation hold's level is AUTO.
        if state.panel?.manualAttenuation == true, !state.attenuationHeld, let a = state.attenuation, a < 0.25 {
          found.append(
            Difference(item: item, now: "The attenuation is set by hand to 0 dB (LEVEL › ATTENUATE isn't AUTO)"))
        }
      case .multiBand:
        if state.panel?.multiBand == true {
          found.append(Difference(item: item, now: "MULTI BAND is on (FREQUENCY › MULTI BAND)"))
        }
      case .points:
        if let points = state.span?.points, points != fullPoints, state.zeroSpan == false {
          found.append(Difference(item: item, now: "The tinySA sweeps \(points) points (DISPLAY › SWEEP POINTS)"))
        }
      }
    }
    return found
  }

  /// The console commands that put `differences` right, from `state`; the waterfall isn't among them (it's pressed).
  /// The signal generator's alone: leaving it sets the analyzer to its defaults (a span of 0–800 MHz, and the rest),
  /// so the set-up is read again after it. MEASURE off sets marker 1 on and Trace 2 frozen (firmware v1.4-333's
  /// `markers_reset` and `set_measurement`): both put back as they were wanted.
  /// SUBTRACT is undone by `trace 1 subtract 2`, a toggle (any second trace's): sent only with `toggles` (a panel
  /// just read), since on a SUBTRACT already off it would turn it on.
  /// AUTO attenuation is turned on with `attenuate auto` where it was 0 dB by hand (the app's attenuation hold then
  /// takes it over).
  /// MULTI BAND's button is pressed only on a `firmware` where its place in the menu is known (`pressesMultiBand`):
  /// on another, or with none given, MULTI BAND is left as it is. `hidingDecay` and `kept`: Max Decay's trace put
  /// hidden or shown, on the trace `differences` found it with the same.
  public static func commands(
    for differences: [Difference], state: State, ownMarkers: Bool = false, span lastSpan: SweepRange? = nil,
    toggles: Bool = true, firmware: String? = nil, hidingDecay hidden: Bool = false, keeping kept: Int? = nil
  ) -> [String] {
    // SHIFT FREQ is left as it is: its button is a toggle that opens a keypad when the shift is off, which `menu` would
    // close at once with no value (a shift of minus the start frequency), and the shift is told only from the labels.
    let differences = differences.filter { !($0.item == .span && $0.now.hasPrefix(shiftedWords)) }
    let items = Set(differences.map(\.item))
    if items.contains(.analyzer) { return ["mode input"] }
    var commands: [String] = []
    // MULTI BAND off first: while it's on, the analyzer sweeps its bands and a span set has no effect. The firmware has
    // no command for it, so its button is pressed by its place in the menu (FREQUENCY › MULTI BAND, `menu 3 6`), then
    // the menu closed. It's a toggle, pressed only on what was just read. It leaves the first band's span (a harmonic
    // measurement's few hertz), so the span goes back after it.
    let multiBandOff =
      items.contains(.multiBand) && state.panel?.multiBand == true && toggles && pressesMultiBand(firmware: firmware)
    if multiBandOff { commands += multiBandPress }
    let points = items.contains(.points) ? " \(fullPoints)" : ""
    if items.contains(.span) || multiBandOff {
      let span = lastSpan ?? defaultSpan
      commands.append("sweep \(span.start) \(span.stop)\(points)")
    } else if items.contains(.points), let span = state.span, span.start != span.stop {
      commands.append("sweep \(span.start) \(span.stop)\(points)")  // the span kept, its points made whole
    }
    var markersOff = items.contains(.markers)
    if items.contains(.measure) {
      commands += ["measure off", "trace 2 freeze off"]
      // Its marker 1 off, unless the analyzer's own markers are the Peaks menu's choice (they're placed again).
      if !ownMarkers { markersOff = true }
    }
    if items.contains(.sweeping) { commands.append("trigger auto") }  // un-pauses too, its holds kept
    if items.contains(.dBm) { commands.append("trace dBm") }
    if items.contains(.reference) { commands.append("trace reflevel auto") }
    if items.contains(.attenuation) { commands.append("attenuate auto") }
    if items.contains(.trace1), state.panel?.subtract == true, toggles { commands.append("trace 1 subtract 2") }
    let traces = Set((1...AnalyzerTraces.count).filter { items.contains(Item.allCases[$0 - 1]) })
    commands += AnalyzerTraces.setUp(from: state.traces, only: traces, hidingDecay: hidden, keeping: kept)
    if items.contains(.trace1), state.traceOneFrozen == true, !commands.contains("trace 1 freeze off") {
      commands.append("trace 1 freeze off")
    }
    if markersOff { commands += AnalyzerMarkers.off }
    return commands
  }

  // MARK: SHIFT FREQ

  /// How far the span the screen's labels show (`shown`, START and STOP as read) is moved from the span swept (`sweep`):
  /// the same width moved by one offset, SHIFT FREQ's. Nil when they agree, differ otherwise (labels not read again yet
  /// after another span), or in zero span, whose labels are times.
  public static func frequencyShift(shown: (start: Int64, stop: Int64), swept: SweepRange) -> Int64? {
    guard swept.start != swept.stop, shown.start != shown.stop else { return nil }
    let low = shown.start - swept.start
    let high = shown.stop - swept.stop
    let tolerance = max(1_000, (swept.stop - swept.start) / 1_000)
    guard abs(low - high) <= tolerance, abs(low) > tolerance else { return nil }
    return low
  }

  static let shiftedWords = "The frequencies are shifted"

  /// SHIFT FREQ on, as the setup check lists it: left for the person to turn off on the tinySA (`commands(for:)`).
  public static func shiftDifference(_ shift: Int64) -> Difference {
    Difference(
      item: .span,
      now: "\(shiftedWords) by \(shiftText(shift)). Turn off FREQUENCY › SHIFT FREQ on the tinySA")
  }

  /// What a reply with the span says when SHIFT FREQ is on (`status`, `sweep`, MCP's get_span).
  public static func shiftNote(_ shift: Int64, swept: SweepRange) -> String {
    let shown = SweepRange(start: swept.start + shift, stop: swept.stop + shift)
    return "The tinySA's frequencies are shifted by \(shiftText(shift)) with FREQUENCY › SHIFT FREQ, so its screen, "
      + "labels and peaks show \(shown.label)."
  }

  /// A shift with its sign: "+10 MHz", "−1.5 MHz".
  public static func shiftText(_ shift: Int64) -> String {
    (shift < 0 ? "\u{2212}" : "+") + Frequency.format(abs(shift))
  }

  // MARK: MULTI BAND's button

  /// FREQUENCY › MULTI BAND pressed, then the menu closed: the top menu's third button, and the sixth of its menu.
  static let multiBandPress = ["menu 3 6", "menu"]

  /// The tinySA Ultra's firmware versions, by the number after "v1.4-", on which `multiBandPress` presses MULTI BAND
  /// and closes the menu, as the firmware's source has it. The `menu` command came in v1.4-105 numbering a menu's
  /// buttons from 0, so `menu 3 6` pressed a button of LEVEL's menu there. It numbers them from 1 since v1.4-106, and
  /// since v1.4-109 it starts from the main screen, so `menu` alone closes a menu. From v1.4-109 to v1.4-345 FREQUENCY
  /// is the top menu's third button and MULTI BAND its menu's sixth in every version, and so they are in v1.4-354's
  /// source and v1.4-366's own file, the newest when this was written. Tried on a tinySA Ultra+ ZS406 with v1.4-333
  /// and v1.4-345. A newer version joins once its menus have been read: with a button added above it, the sixth would
  /// be ZERO SPAN, which opens a keypad.
  public static let multiBandPressVersions = 109...366

  /// The number after "v1.4-" in a firmware's version: 333 in "v1.4-333", or as the analyzer says it,
  /// "tinySA4_v1.4-333-g347a1df". Nil for another, or none.
  static func number(ofFirmware version: String?) -> Int? {
    guard let version, let marker = version.range(of: "v1.4-") else { return nil }
    return Int(version[marker.upperBound...].prefix(while: { $0.isASCII && $0.isNumber }))
  }

  /// Whether MULTI BAND's button is known to be where `multiBandPress` presses it on firmware `version`: "v1.4-333",
  /// or as the analyzer says it, "tinySA4_v1.4-333-g347a1df". Not on a version outside `multiBandPressVersions`, nor
  /// when the version isn't known.
  public static func pressesMultiBand(firmware version: String?) -> Bool {
    number(ofFirmware: version).map(multiBandPressVersions.contains) ?? false
  }

  // MARK: UNLOCK DISPLAY

  /// DISPLAY › LOCK DISPLAY › UNLOCK DISPLAY pressed, then the menu closed. A locked display ignores every touch (firmware
  /// `touch_check`), the window's and Escape's alike, and shows nothing of it, nor does the console say: so Reset presses
  /// it each time, which changes nothing on a display that isn't locked.
  public static let unlockPress = ["menu 6 9 2", "menu"]

  /// The firmware versions whose DISPLAY menu has LOCK DISPLAY as its ninth button under the top menu's sixth, as read
  /// from the source at v1.4-333, v1.4-345 and v1.4-354 and from v1.4-366's own file (LOCK DISPLAY came in v1.4-52).
  public static let unlockPressVersions = 333...366

  /// Whether `unlockPress` presses UNLOCK DISPLAY on firmware `version`; not when the version isn't known.
  public static func pressesUnlock(firmware version: String?) -> Bool {
    number(ofFirmware: version).map(unlockPressVersions.contains) ?? false
  }

  /// Whether `menu` alone closes a menu on firmware `version` ("v1.4-345", or "tinySA4_v1.4-345-gf38c7d7"): from
  /// v1.4-109 the `menu` command starts from the main screen (firmware `cmd_menu`: `ui_mode_normal` first), so with no
  /// buttons it only closes what's open. Not when the version isn't known.
  public static func closesMenuByCommand(firmware version: String?) -> Bool {
    number(ofFirmware: version).map { $0 >= multiBandPressVersions.lowerBound } ?? false
  }

  /// What a set-up says of a MULTI BAND it left on because its button isn't pressed on firmware `version` (nil: not
  /// known): what happened, then what to do.
  public static func multiBandLeftOn(firmware version: String?) -> String {
    let firmware = version.map { "on firmware \($0)" } ?? "on this tinySA's firmware"
    return "MULTI BAND was left on, because the place of its button isn't known \(firmware). Turn it off on the "
      + "tinySA with FREQUENCY › MULTI BAND"
  }

  /// What a set-up left as it was (`left`), a MULTI BAND whose button wasn't pressed on firmware `version` said so.
  static func explaining(_ left: [Difference], notPressedOn version: String?) -> [Difference] {
    left.map { difference in
      guard difference.item == .multiBand, !pressesMultiBand(firmware: version) else { return difference }
      return Difference(item: .multiBand, now: multiBandLeftOn(firmware: version))
    }
  }

  /// The set-up as `commands` leave it, from `state`: each command's known effect (the traces shown and their
  /// calculations, MEASURE off and the marker 1 it turns on, markers on and off, TRIGGER on AUTO un-pausing, dBm, AUTO
  /// reference level, SUBTRACT undone, a span set). What they do is followed rather than read again, so a set-up isn't
  /// repeated from what was known before it.
  public static func assuming(_ state: State, after commands: [String]) -> State {
    var state = state
    for line in commands {
      let words = line.split(separator: " ").map { $0.lowercased() }
      guard let first = words.first else { continue }
      switch first {
      case "trace" where words.count == 4 && Int(words[1]) != nil && ["view", "freeze"].contains(words[2]),
        "calc" where words.count == 3 && Int(words[1]) != nil:
        if let traces = state.traces, let after = AnalyzerTraces.applying([line], to: traces) { state.traces = after }
        if words[0] == "trace", words[1] == "1", words[2] == "freeze", ["on", "off"].contains(words[3]) {
          state.traceOneFrozen = words[3] == "on"
        }
      case "trace" where words.count == 4 && words[1] == "1" && words[2] == "subtract":
        state.panel?.subtract.toggle()
      case "trace" where words == ["trace", "dbm"]:
        state.unit = "dBm"
      case "trace" where words.count == 3 && words[1] == "reflevel":
        state.panel?.manualReference = words[2] != "auto"
      case "ext_gain" where words.count == 2:
        if let gain = Double(words[1]) { state.externalGain = gain }
      case "attenuate" where words.count == 2:
        // AUTO, its level its own; or by hand at the level set.
        state.panel?.manualAttenuation = words[1] != "auto"
        state.attenuation = words[1] == "auto" ? nil : Double(words[1])
      case "measure" where words == ["measure", "off"]:
        state.panel?.measurement = nil
        state.markers = [1]  // MEASURE off sets marker 1 on (v1.4-333's markers_reset)
      case "marker" where words.count == 3 && ["on", "off"].contains(words[2]):
        guard let n = Int(words[1]) else { continue }
        var on = state.markers ?? []
        on.removeAll { $0 == n }
        if words[2] == "on" { on = (on + [n]).sorted() }
        if state.markers != nil || words[2] == "on" { state.markers = on }
      case "trigger" where words == ["trigger", "auto"]:
        state.paused = false
        state.panel?.paused = false
        state.panel?.armed = false
      case "sweep" where words.count >= 3:
        if let start = Int64(words[1]), let stop = Int64(words[2]) {
          state.span = SweepRange(start: start, stop: stop, points: words.count > 3 ? Int(words[3]) : state.span?.points)
          // AUTO's resolution bandwidth and the sweep's time follow the span: unknown until read again.
          state.rbw = nil
          state.sweepTime = nil
        }
      default:
        continue
      }
    }
    return state
  }

  /// Whether a command may change the set-up: a program's, after which it's read again (or the traces followed).
  public static func mayChange(_ line: String) -> Bool {
    if AnalyzerTraces.mayChange(line) { return true }
    let words = line.split(separator: " ").map { $0.lowercased() }
    switch words.first {
    // Alone, each prints its usage; `marker N` alone turns marker N on; `sweep A B` sets the span. `menu` with
    // buttons presses them (MARKER, MEASURE, MODE, PAUSE: anything the menus set), and `menu` alone only closes a
    // menu; `text` sets an open keypad's value.
    case "measure", "mode", "trigger", "output", "marker", "attenuate", "menu", "text", "rbw", "sweeptime", "ext_gain":
      return words.count > 1
    case "sweep": return words.count > 2
    case "pause", "resume", "load", "recall", "restart": return true
    default: return false
    }
  }
}

/// The left panel's lines watched picture by picture, cheaply: a picture's pixels from under its scale ("10/") down to
/// above the clock, left of the graph where no trace draws, against the last ones taken as the panel's. The lines that
/// come and go above RBW (PAUSED, a measurement, Norm.) move RBW, Scan and Gain down, so the whole of it counts. Told once they change and stay so for a
/// second picture (a panel half drawn again isn't a change), and for the first panel seen, so the readings are read then
/// (from the console, else `AnalyzerSetup.readings`). Safe from any thread.
public final class PanelWatch: @unchecked Sendable {
  private let lock = NSLock()
  private var shown: Int?
  private var candidate: Int?

  public init() {}

  /// Whether `screen`'s panel lines changed for good with it.
  public func changed(_ screen: Snapshot) -> Bool {
    guard let print = Self.print(of: screen) else { return false }
    return lock.locked {
      if print == shown {
        candidate = nil
        return false
      }
      guard print == candidate else {
        candidate = print
        return false
      }
      shown = print
      candidate = nil
      return true
    }
  }

  /// The panel's pixels in `screen` as one number, alike for the same panel; nil for another analyzer's screen.
  static func print(of screen: Snapshot) -> Int? {
    guard screen.width == 480, screen.height == 320 else { return nil }
    var hasher = Hasher()
    for y in 40..<222 {
      for x in 0..<30 { hasher.combine(screen.pixels[y * 480 + x]) }
    }
    return hasher.finalize()
  }

  /// Another analyzer, or none: its panel told afresh.
  public func reset() {
    lock.locked {
      shown = nil
      candidate = nil
    }
  }
}
