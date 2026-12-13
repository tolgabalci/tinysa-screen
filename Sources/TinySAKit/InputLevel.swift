import Foundation

/// What the tinySA's input can take, and how close a signal comes to it.
///
/// The figures are the tinySA Ultra's and Ultra+'s specification (tinysa.org, TinySA4 › Specification): an absolute
/// maximum input of +6 dBm with 0 dB internal attenuation, a 1 dB compression point (P1dB) of −1 dBm at 0 dB, a
/// short-term peak of +20 dBm at 30 dB, and 0 to 31 dB of attenuation without the LNA. The level that compresses is the
/// one at the tinySA's mixer, after its attenuator, as the firmware itself works it out for AUTO attenuation
/// (sa_core.c: the measured level less the attenuation plus the external gain).
public enum InputLimits {
  /// The 1 dB compression point at the mixer (0 dB attenuation), dBm.
  public static let compression = -1.0
  /// The absolute maximum input with 0 dB attenuation, dBm.
  public static let absoluteMaximum = 6.0
  /// The short-term peak the input takes at 30 dB attenuation, dBm: the most it takes at any attenuation.
  public static let shortTermMaximum = 20.0
  /// A level at the input no real signal could have, dBm: the short-term peak the input takes plus the margin. The
  /// tinySA wouldn't survive it, so a reading over it is a misread (a level unit not followed, labels read wrong), and
  /// no warning, message or attenuation goes by it.
  public static let implausible = shortTermMaximum + margin
  /// The most attenuation without the LNA, in whole decibels as `attenuate` sets it.
  public static let mostAttenuation = 31.0
  /// The usual working margin under P1dB: with the third-order intercept about 10 dB over P1dB, the tinySA's own
  /// intermodulation products then stay about 40 dB under the signal.
  public static let margin = 10.0
  /// How far under the level that started a state the level must fall to leave it, so a signal near one doesn't
  /// flicker.
  public static let hysteresis = 3.0
  /// The firmware's own target for AUTO attenuation with the LNA on, at the mixer (sa_core.c LNA_AUTO_TARGET_LEVEL).
  /// The specification gives no limit with the LNA, so the warnings estimate one from it.
  public static let lnaTarget = -45.0

  /// Where near compression starts, at the mixer: `margin` under P1dB, or with the LNA on `margin` over its AUTO
  /// target (an estimate).
  public static func nearCompression(lna: Bool) -> Double { lna ? lnaTarget + margin : compression - margin }

  /// Where compression starts, at the mixer: P1dB, or with the LNA on `margin` over near compression (an estimate).
  public static func compressing(lna: Bool) -> Double { lna ? lnaTarget + 2 * margin : compression }

  /// The most the input takes at `attenuation` dB: the absolute maximum at 0 dB, the attenuator taking the rest, up to
  /// the short-term peak.
  public static func inputLimit(attenuation: Double) -> Double {
    min(absoluteMaximum + max(attenuation, 0), shortTermMaximum)
  }

  /// Levels in dBm added as powers: two signals at −14 dBm make −11 dBm.
  public static func powerSum(_ levels: [Double]) -> Double? {
    guard !levels.isEmpty else { return nil }
    let milliwatts = levels.reduce(0) { $0 + pow(10, $1 / 10) }
    return 10 * log10(milliwatts)
  }

  /// The least attenuation, in whole decibels, that keeps `input` dBm at the tinySA's input under near compression, by
  /// `under` more (the hysteresis, so a signal that needed it doesn't come straight back into it); 0 at least.
  public static func attenuation(for input: Double, under: Double = hysteresis) -> Double {
    max((input - (nearCompression(lna: false) - under)).rounded(.up), 0)
  }

  /// The same, `mostAttenuation` at most.
  public static func settable(for input: Double, under: Double = hysteresis) -> Double {
    let needed = attenuation(for: input, under: under)
    return min(max(needed, 0), mostAttenuation)
  }
}

/// The tinySA's External gain (LEVEL › EXTERNAL GAIN): a pad or an amplifier on its input, which the tinySA takes off
/// what it shows so levels read as at the antenna. Nil while it isn't known.
public protocol ExternalGainSource: AnyObject, Sendable {
  var externalGain: Double? { get }
}

/// How the tinySA's input is set: its attenuation, on AUTO or by hand, its External gain and its LNA.
public struct InputSetting: Equatable, Sendable {
  /// The attenuation in use, dB.
  public var attenuation: Double
  /// AUTO attenuation (LEVEL › ATTENUATE › AUTO).
  public var auto: Bool
  /// The External gain, dB (−20 for a 20 dB pad); nil when not known, which counts as 0 dB.
  public var externalGain: Double?
  /// The LNA on (LEVEL › LNA): there's no attenuator then.
  public var lna: Bool

  public init(attenuation: Double, auto: Bool, externalGain: Double? = 0, lna: Bool = false) {
    self.attenuation = attenuation
    self.auto = auto
    self.externalGain = externalGain
    self.lna = lna
  }

  /// The External gain the sums use: 0 dB when it isn't known.
  public var gain: Double { externalGain ?? 0 }

  /// The level at the tinySA's input connector for a level shown: the External gain added back.
  public func input(_ shown: Double) -> Double { shown + gain }

  /// The level at the tinySA's mixer for a level shown: at its input, less the attenuation.
  public func mixer(_ shown: Double) -> Double { input(shown) - attenuation }

  // MARK: Read from the screen's left panel

  /// The setting from the panel's lines as read (each line's top and words), with `manual` the colour of "Atten:"
  /// (green when set by hand). Firmware v1.4-333 draws "Atten:" with the value under it ("0dB", "6dB"), and "LNA:ON"
  /// while the LNA is on (ui.c draw_cal_status). The External gain is left unknown: the set-up reads it (`SetupKeeper`,
  /// `ext_gain` or the panel's "Gain:"), one source for the whole app. Nil without an attenuation to read.
  public static func panel(from lines: [(top: Int, text: String)], manual: Bool?) -> InputSetting? {
    let sorted = lines.sorted { $0.top < $1.top }.map { (top: $0.top, text: AnalyzerSetup.word($0.text)) }
    guard let atten = sorted.firstIndex(where: { $0.text.hasPrefix("ATT") }),
      let attenuation = value(after: atten, in: sorted), attenuation >= 0, attenuation <= 40, let manual
    else { return nil }
    let lna = sorted.contains { $0.text.hasPrefix("LNA") && $0.text.contains("ON") }
    return InputSetting(attenuation: attenuation, auto: !manual, externalGain: nil, lna: lna)
  }

  /// A value in decibels on the label's own line ("ATTEN: 6DB", as one line) or the next one down, within two text
  /// lines.
  static func value(after index: Int, in lines: [(top: Int, text: String)]) -> Double? {
    let label = lines[index]
    if let colon = label.text.firstIndex(of: ":"), let number = decibels(String(label.text[label.text.index(after: colon)...])) {
      return number
    }
    guard index + 1 < lines.count, lines[index + 1].top - label.top <= 20 else { return nil }
    return decibels(lines[index + 1].text)
  }

  /// "0DB", "-20.0DB", "6.5 DB": the number, with a D (or a look-alike: "6₫B") after it; nil otherwise. The reading
  /// takes the font's 0 for an O ("ODB"), and the B cut off at the panel's edge for an E ("-20.0DE").
  static func decibels(_ text: String) -> Double? {
    let plain = Array(text.replacingOccurrences(of: " ", with: ""))
    var number = ""
    var i = 0
    if i < plain.count, plain[i] == "-" || plain[i] == "+" {
      number.append(plain[i])
      i += 1
    }
    while i < plain.count, plain[i].isASCII, plain[i].isNumber || plain[i] == "." || plain[i] == "O" {
      number.append(plain[i] == "O" ? "0" : plain[i])
      i += 1
    }
    guard i < plain.count, "D₫Đ".contains(plain[i]) else { return nil }
    return Double(number)
  }

  /// The setting on a tinySA Ultra's screen (480 × 320), read with the Mac's text recognition; nil where it can't be
  /// told. Not on the main thread.
  public static func read(on screen: Snapshot) -> InputSetting? {
    guard screen.width == 480, screen.height == 320, let image = screen.image() else { return nil }
    for zoom in [6, 8] {
      let lines = LabelReader.lines(in: image, region: (0, 0, 31, 282), zoom: zoom).map { (top: $0.top, text: $0.text) }
      guard let atten = lines.first(where: { AnalyzerSetup.word($0.text).hasPrefix("ATT") }) else { continue }
      let manual = AnalyzerSetup.manualAttenuation(on: screen, top: atten.top)
      if let setting = panel(from: lines, manual: manual) { return setting }
    }
    return nil
  }

  /// A print of the panel's pixels, the same while nothing in it changes: read again only when it does. Its 30
  /// columns alone: the 31st is the graph's first (OFFSETX), where the trace is drawn every sweep.
  public static func panelPrint(_ screen: Snapshot) -> UInt64 {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    guard screen.width == 480, screen.height == 320 else { return hash }
    for y in 0..<282 {
      let row = y * screen.width
      for x in 0..<30 { hash = (hash ^ UInt64(screen.pixels[row + x])) &* 0x100_0000_01b3 }
    }
    return hash
  }
}

/// How close the input is to compression, for the side list's level column, the window's message and programs.
public enum InputWarning: Int, Comparable, Sendable, CaseIterable {
  /// Within the working margin of the compression point.
  case near = 1
  /// At or over the compression point: levels read low, and the tinySA may show signals that aren't on air.
  case compressing
  /// Over the input's limit.
  case overLimit

  public static func < (a: InputWarning, b: InputWarning) -> Bool { a.rawValue < b.rawValue }

  /// The name programs get (`inputWarning`) and the CSV's column has.
  public var name: String {
    switch self {
    case .near: return "near"
    case .compressing: return "compressing"
    case .overLimit: return "overLimit"
    }
  }

  /// A tooltip: what happened, then what to do. `estimated`: the LNA is on, and the limit an estimate; `gainUnknown`:
  /// the External gain wasn't known, and taken as 0 dB.
  public func tip(estimated: Bool = false, gainUnknown: Bool = false) -> String {
    var text: String
    switch self {
    case .near:
      text = "Near the tinySA's compression level. Levels may read low and the tinySA may show signals that aren't on "
        + "air. Add attenuation (LEVEL › ATTENUATE)."
    case .compressing, .overLimit:
      text = "The tinySA is compressing. Levels read low and the tinySA may show signals that aren't on air. Add "
        + "attenuation (LEVEL › ATTENUATE)."
    }
    if estimated { text += " The LNA is on, so the limit is estimated." }
    if gainUnknown { text += " The External gain isn't known, so it's taken as 0 dB." }
    return text
  }
}

/// Near compression and compressing, from the level at the mixer: each entered at once, and left once the level is
/// `InputLimits.hysteresis` under the level that started it. A level drawn at the graph's top line may be higher
/// still, so it never ends a state.
public struct InputFlag: Equatable, Sendable {
  public private(set) var state: InputWarning?

  public init() {}

  /// A sweep's level at the mixer (nil: nothing to judge), `clipped` when part of it was drawn at the graph's top, with
  /// the LNA on or off; `measured` a compression the attenuation check measured. The state after it.
  @discardableResult
  public mutating func step(mixer: Double?, clipped: Bool = false, lna: Bool, measured: Bool = false) -> InputWarning? {
    let near = InputLimits.nearCompression(lna: lna)
    let compressing = InputLimits.compressing(lna: lna)
    var now: InputWarning?
    if let mixer {
      if mixer >= compressing || measured {
        now = .compressing
      } else if mixer >= near {
        now = .near
      }
      // Kept while within the hysteresis of where it started.
      if state == .compressing, now != .compressing, mixer >= compressing - InputLimits.hysteresis { now = .compressing }
      if state != nil, now == nil, mixer >= near - InputLimits.hysteresis { now = .near }
    } else if measured {
      now = .compressing
    }
    if clipped, let held = state, now.map({ $0 < held }) ?? true { now = held }
    state = now
    return now
  }

  public mutating func clear() { state = nil }
}

/// An episode over the input's limit: it starts when a signal at the input reaches the limit at the attenuation in use
/// (`InputLimits.inputLimit`), or the tinySA compresses at 0 dB (a compressed level reads low, so the input may already
/// be over its limit), and ends once neither has happened for `quiet`. Its message is shown once an episode.
public struct OverLimit: Equatable, Sendable {
  /// How long the input must stay under its limit for an episode to end.
  public static let quiet: TimeInterval = 10

  /// The episode under way: when it last was over, the highest input seen and the attenuation then.
  public private(set) var since: Date?
  public private(set) var lastOver: Date?
  public private(set) var highest: Double?

  public init() {}

  /// What the message says: the input level, the limit at the attenuation in use, and the attenuation the button sets.
  public struct Message: Equatable, Sendable {
    public var input: Double
    public var limit: Double
    public var attenuation: Double
    public var lna: Bool
    public var gainUnknown: Bool
    /// The attenuation the button sets: 20 dB, or more for a stronger signal (enough to keep it under near
    /// compression), 31 dB at most.
    public var sets: Double

    /// The message's title: what happened.
    public var title: String {
      "A signal at \(InputLimits.text(input)) dBm is over the tinySA's \(InputLimits.text(limit)) dBm input limit at "
        + "\(InputLimits.text(attenuation, signed: false)) dB attenuation"
    }

    /// What to do.
    public var advice: String {
      var text: String
      if lna {
        text = "Turn the LNA off (LEVEL › LNA), then add attenuation or an external attenuator."
      } else if InputLimits.attenuation(for: input, under: 0) > InputLimits.mostAttenuation {
        text = "Add an external attenuator. The tinySA's own attenuation isn't enough for it."
      } else {
        text = "Add attenuation or an external attenuator."
      }
      if gainUnknown { text += " The External gain isn't known, so it's taken as 0 dB." }
      return text
    }

    /// The button's title.
    public var button: String { "Set \(InputLimits.text(sets, signed: false)) dB Attenuation" }
  }

  /// A sweep's strongest level at the input (nil: none) at `time`, with `setting`, and whether the tinySA compresses
  /// now. The message, once at the start of an episode.
  public mutating func step(input: Double?, compressing: Bool, setting: InputSetting, at time: Date) -> Message? {
    // A level no real signal could have is a misread: never a message, nor an attenuation offered for it.
    if let input, input > InputLimits.implausible { return nil }
    let limit = InputLimits.inputLimit(attenuation: setting.lna ? 0 : setting.attenuation)
    let over = (input.map { $0 >= limit } ?? false) || (compressing && setting.attenuation <= 0)
    if !over {
      if let last = lastOver, time.timeIntervalSince(last) >= Self.quiet {
        since = nil
        lastOver = nil
        highest = nil
      }
      return nil
    }
    lastOver = time
    if let input { highest = max(highest ?? input, input) }
    guard since == nil else { return nil }
    since = time
    let level = input ?? limit
    let sets = min(max(20, InputLimits.attenuation(for: level, under: 0)), InputLimits.mostAttenuation)
    return Message(
      input: level, limit: limit, attenuation: setting.attenuation, lna: setting.lna,
      gainUnknown: setting.externalGain == nil, sets: sets)
  }

  public mutating func clear() { self = OverLimit() }
}

extension InputLimits {
  /// A level for the window's text: "+8", "−1", "6.5"; `signed` false for an attenuation.
  public static func text(_ value: Double, signed: Bool = true) -> String {
    let rounded = (value * 10).rounded() / 10
    let number = rounded == rounded.rounded() ? String(Int(abs(rounded))) : String(format: "%.1f", abs(rounded))
    guard signed else { return (rounded < 0 ? "\u{2212}" : "") + number }
    return (rounded > 0 ? "+" : rounded < 0 ? "\u{2212}" : "") + number
  }
}
