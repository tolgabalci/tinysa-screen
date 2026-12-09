import Foundation

/// The arithmetic of the span picker's frequency bar: where a frequency is across it (on a logarithmic scale, as radio
/// charts draw the spectrum, a decade the same width wherever it is), the bands drawn in lanes so overlapping ones stack,
/// a dragged end's frequency rounded to steps that suit what's shown, and an end that snaps to the edge of a band it
/// comes near and lets go once it's dragged well away.
public struct FrequencyScale: Equatable, Sendable {
  /// What the bar shows, in hertz, and its width in points.
  public var low: Double
  public var high: Double
  public var width: Double

  public init(low: Double, high: Double, width: Double) {
    self.low = max(low, 1)
    self.high = max(high, self.low * 1.000_001)
    self.width = max(width, 1)
  }

  /// Where `hertz` is across the bar, from its left (outside 0...width when it's beyond what's shown).
  public func x(_ hertz: Double) -> Double {
    (log10(max(hertz, 1)) - log10(low)) / (log10(high) - log10(low)) * width
  }

  /// The frequency at `x` across the bar.
  public func hertz(_ x: Double) -> Double {
    pow(10, log10(low) + x / width * (log10(high) - log10(low)))
  }

  /// A dragged end's frequency rounded to a step that suits what's shown: about a thousandth of the way across, to a
  /// 1, 2 or 5 of a power of ten (100 kHz across a few hundred megahertz, 10 kHz across a band).
  public func rounded(_ hertz: Double) -> Int64 {
    // A pointer dragged far off the chart can ask for any frequency: kept within what an Int64 of hertz holds.
    let hertz = hertz.isFinite ? min(max(hertz, 0), 1e15) : 0
    let across = hertz * (pow(10, (log10(high) - log10(low)) / 1000) - 1)
    let power = pow(10, floor(log10(max(across, 1))))
    let step = [1.0, 2, 5, 10].first { $0 * power >= across }.map { $0 * power } ?? power
    return Int64((hertz / step).rounded() * step)
  }

  /// The ticks along the bar: each power of ten shown, and its 2 and 5 where there's room, with the frequencies as
  /// people write them ("100 kHz", "2 MHz", "5 GHz"). Zoomed into a band, its round steps instead.
  public func ticks(minimumGap: Double = 56) -> [(hertz: Double, x: Double)] {
    var ticks: [(hertz: Double, x: Double)] = []
    let decades = log10(high) - log10(low)
    if decades > 0.6 {
      var power = pow(10, floor(log10(low)))
      while power <= high {
        for multiple in [1.0, 2, 5] {
          let hertz = multiple * power
          guard hertz >= low, hertz <= high else { continue }
          let x = self.x(hertz)
          if let last = ticks.last, x - last.x < minimumGap { continue }
          ticks.append((hertz, x))
        }
        power *= 10
      }
    } else {
      let span = high - low
      let rough = span / max(width / minimumGap, 1)
      let power = pow(10, floor(log10(rough)))
      let step = [1.0, 2, 5, 10].first { $0 * power >= rough }.map { $0 * power } ?? power
      var hertz = (low / step).rounded(.up) * step
      while hertz <= high {
        let x = self.x(hertz)
        if ticks.last.map({ x - $0.x >= minimumGap * 0.8 }) ?? true { ticks.append((hertz, x)) }
        hertz += step
      }
    }
    return ticks
  }
}

/// A dragged end that snaps to a band's edge it comes near (within `catchDistance` points) and stays there until it's
/// dragged further than `letGo` from it, so an edge is easy to hit and as easy to leave.
public struct EdgeSnap: Equatable, Sendable {
  /// The edge it's snapped to, if any.
  public private(set) var edge: Int64?
  public var catchDistance: Double
  public var letGo: Double

  public init(catchDistance: Double = 10, letGo: Double = 24) {
    self.catchDistance = catchDistance
    self.letGo = letGo
  }

  /// Where an end dragged to `x` goes: the edge it's snapped to while within `letGo` of it, else the nearest edge
  /// within `catchDistance`, else the frequency at `x`, rounded.
  public mutating func place(_ x: Double, edges: [Int64], on scale: FrequencyScale) -> Int64 {
    if let held = edge, abs(scale.x(Double(held)) - x) <= letGo { return held }
    edge = nil
    let nearest = edges.min { abs(scale.x(Double($0)) - x) < abs(scale.x(Double($1)) - x) }
    if let nearest, abs(scale.x(Double(nearest)) - x) <= catchDistance {
      edge = nearest
      return nearest
    }
    return scale.rounded(scale.hertz(x))
  }

  /// No edge held: the drag ended, or the end was typed.
  public mutating func release() { edge = nil }
}

/// What a band on the chart is used for, which gives it its colour.
public enum BandUse: String, CaseIterable, Codable, Sendable {
  case broadcast, aviation, marine, amateur, ism, cellular, navigation, wifi, landMobile, science, other

  /// Short, for a chip: "Broadcast", "LoRa, RFID, ISM"… (LoRa and RFID first, as the Band menu names them).
  public var shortName: String {
    switch self {
    case .broadcast: return "Broadcast"
    case .aviation: return "Aviation"
    case .marine: return "Marine"
    case .amateur: return "Amateur"
    case .ism: return "LoRa, RFID, ISM"
    case .cellular: return "Cellular"
    case .navigation: return "Navigation"
    case .wifi: return "Wi-Fi"
    case .landMobile: return "Two-way radio"
    case .science: return "Science"
    case .other: return "Other"
    }
  }

  /// "Broadcast", "LoRa, RFID, ISM and IoT"…
  public var name: String {
    switch self {
    case .broadcast: return "Broadcast"
    case .aviation: return "Aviation"
    case .marine: return "Marine"
    case .amateur: return "Amateur radio"
    case .ism: return "LoRa, RFID, ISM and IoT"
    case .cellular: return "Cellular"
    case .navigation: return "Satellite and navigation"
    case .wifi: return "Wi-Fi and Bluetooth"
    case .landMobile: return "Two-way radio"
    case .science: return "Weather and science"
    case .other: return "Other"
    }
  }
}

/// A band on the chart: its name, edges, what it's for and where (Americas, Europe, worldwide), and a sentence on
/// what uses it.
public struct ChartBand: Equatable, Codable, Sendable, Identifiable {
  public var name: String
  public var start: Int64
  public var stop: Int64
  public var use: BandUse
  public var region: String
  public var uses: String
  public var id: String { "\(name) \(start) \(stop)" }

  public init(_ name: String, _ start: Int64, _ stop: Int64, _ use: BandUse, region: String = "", uses: String = "") {
    self.name = name
    self.start = start
    self.stop = stop
    self.use = use
    self.region = region
    self.uses = uses
  }

  /// "902–928 MHz".
  public var label: String { Frequency.range(start, stop) }

  /// Its name without what's in brackets ("915 MHz ISM" for "915 MHz ISM (LoRa, RFID)"), for a box too narrow for all of
  /// it; the name itself when that's all there is.
  public var shortName: String {
    let short = name.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
      .trimmingCharacters(in: .whitespaces)
    return short.isEmpty ? name : short
  }

  /// Its names for a box, longest first: the whole name, without its brackets, and without the word its symbol says
  /// too ("850 MHz uplink" for "Cellular 850 MHz uplink (Band 5)", in a box with the cellular symbol).
  public var names: [String] {
    var names = [name]
    for next in [shortName, Self.dropping(use.shortName, from: shortName)] where !names.contains(next) {
      names.append(next)
    }
    return names
  }

  private static func dropping(_ word: String, from name: String) -> String {
    guard name.hasPrefix(word + " "), name.count > word.count + 1 else { return name }
    return String(name.dropFirst(word.count + 1))
  }

  /// The bands in lanes, top first, so that none overlaps another in its lane on `scale` (a few points apart, its
  /// label's room counted): the widest first, each in the first lane it fits; nil for one that fits in none of
  /// `lanes`.
  public static func lanes(_ bands: [ChartBand], on scale: FrequencyScale, lanes: Int, gap: Double = 2) -> [Int?] {
    var ends = [Double](repeating: -.infinity, count: max(lanes, 0))
    var lane = [Int?](repeating: nil, count: bands.count)
    let order = bands.indices.sorted { (bands[$0].start, -bands[$0].stop) < (bands[$1].start, -bands[$1].stop) }
    for i in order {
      let left = scale.x(Double(bands[i].start))
      let right = max(scale.x(Double(bands[i].stop)), left + 3)
      guard let free = ends.indices.first(where: { ends[$0] + gap <= left }) else { continue }
      ends[free] = right
      lane[i] = free
    }
    return lane
  }
}

/// The Band menu's bands as the user arranges them: bands, and lines between groups of them.
public struct BandList: Codable, Equatable, Sendable {
  public struct Entry: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    /// The band; nil for a line between groups.
    public var band: BandPreset?

    public init(id: UUID = UUID(), band: BandPreset?) {
      self.id = id
      self.band = band
    }

    public static func separator() -> Entry { Entry(band: nil) }
  }

  public var entries: [Entry]

  public init(entries: [Entry]) { self.entries = entries }

  /// The list a user starts with: the bands they saved before (from older versions, at the top), then the built-in
  /// groups, a line between each.
  public static func starting(saved: [BandPreset]) -> BandList {
    var entries: [Entry] = []
    for group in (saved.isEmpty ? [] : [saved]) + BandPreset.builtIn {
      if !entries.isEmpty { entries.append(.separator()) }
      entries += group.map { Entry(band: $0) }
    }
    return BandList(entries: entries)
  }

  /// The bands in groups, as the menu shows them: split at the lines, empty groups left out.
  public var groups: [[BandPreset]] {
    var groups: [[BandPreset]] = [[]]
    for entry in entries {
      if let band = entry.band { groups[groups.count - 1].append(band) } else { groups.append([]) }
    }
    return groups.filter { !$0.isEmpty }
  }

  /// A band added at the top of the list.
  public mutating func addAtTop(_ band: BandPreset) {
    entries.insert(Entry(band: band), at: 0)
  }
}

/// The frequencies an analyzer sweeps, by its model, from how it names itself (its `version` and `info`).
public struct AnalyzerRange: Equatable, Sendable {
  /// As people call it: "tinySA Ultra+ (ZS406)".
  public var model: String
  public var low: Int64
  public var high: Int64

  public init(model: String, low: Int64, high: Int64) {
    self.model = model
    self.low = low
    self.high = high
  }

  /// The range of the analyzer that calls itself `name`: its `info` line ("tinySA ULTRA+ ZS406", from firmware
  /// v1.4-190), its `version` ("tinySA4_v1.4-333…", "HW Version:V0.4.6"), or its USB product ("tinySA4", "tinySA").
  /// The maker's usable ranges, Ultra mode on: the ZS405 and ZS406 to 6 GHz (their levels calibrated that far; the
  /// maker gives 5.3 and 5.4 GHz for best performance), the ZS407 to 7.3 GHz, the original tinySA to 960 MHz (its
  /// high input from 240 MHz, its low one to 350 MHz). The firmware lets `sweep` go higher still, on harmonics. The
  /// tinySA Ultra's for one it doesn't know.
  public static func of(_ name: String) -> AnalyzerRange {
    let text = name.uppercased().replacingOccurrences(of: " ", with: "")
    if text.contains("ZS407") || text.contains("V0.5.4") {
      return AnalyzerRange(model: "tinySA Ultra+ (ZS407)", low: 100_000, high: 7_300_000_000)
    }
    if text.contains("ZS406") || text.contains("V0.4.6") {
      return AnalyzerRange(model: "tinySA Ultra+ (ZS406)", low: 100_000, high: 6_000_000_000)
    }
    if text.contains("ZS405") || text.contains("V0.4.5") {
      return AnalyzerRange(model: "tinySA Ultra (ZS405)", low: 100_000, high: 6_000_000_000)
    }
    if text.contains("ULTRA") || text.contains("TINYSA4") {
      return AnalyzerRange(model: "tinySA Ultra", low: 100_000, high: 6_000_000_000)
    }
    if text.contains("TINYSA") { return AnalyzerRange(model: "tinySA", low: 100_000, high: 960_000_000) }
    return AnalyzerRange(model: "The tinySA", low: 100_000, high: 6_000_000_000)
  }

  /// The range of an analyzer whose pictures another program feeds. All that's known of it then is its USB product
  /// name, which is "tinySA4" for every tinySA Ultra, the ZS407 that goes to 7.3 GHz among them. So what the analyzer
  /// last called itself here over USB (`lastNamed`) is used while it's of the same kind as the product on USB now.
  public static func fed(product: String, lastNamed: String?) -> AnalyzerRange {
    let byProduct = of(product)
    guard let lastNamed, !lastNamed.isEmpty else { return byProduct }
    let remembered = of(lastNamed)
    let original = "tinySA"  // the first tinySA, to 960 MHz: never taken for an Ultra, nor an Ultra for it
    if !product.isEmpty, (byProduct.model == original) != (remembered.model == original) { return byProduct }
    return remembered
  }

  /// A span brought into the range. One that reaches into it is cut at its edges. One wholly outside it (a span set
  /// on the tinySA above what its model is known to reach, say) slides back in with its width kept, as far as the
  /// range is wide, so it never shrinks to a hertz at the edge.
  public func fitting(start: Int64, stop: Int64) -> (start: Int64, stop: Int64) {
    let (a, b) = (min(start, stop), max(start, stop))
    if a < high, b > low {
      let from = max(a, low)
      return (from, max(min(b, high), from + 1))
    }
    let width = min(max(b - a, 1), high - low)
    return a >= high ? (high - width, high) : (low, low + width)
  }
}


/// The analyzer's own markers, as the Peaks menu's last choice turns them on (each following one of the highest peaks
/// every sweep) and the app's own peaks turn them off: the two are never on together. They hold their peaks on a trace
/// of the analyzer's own held at its highest, whose levels the app lowers the Peak hold time after the live trace last
/// reached them (`HeldMarkers`): the analyzer's own period (Max Decay's, in sweeps) can be set only at the analyzer.
public enum AnalyzerMarkers {
  /// How many markers a tinySA Ultra has.
  public static let count = 8

  /// The trace the markers hold their peaks on: trace 2, held at its highest (`calc 2 maxh`). A marker and its readout
  /// take their trace's colour (firmware v1.4-345's `marker_color()`), and the green reads well where trace 3's magenta
  /// didn't. `data 1` reads it while they do.
  public static let holdTrace = 2

  /// The trace Max Decay moves to while the markers hold their peaks on `holdTrace`: trace 3. The tinySA ORs the
  /// colours of traces drawn on the same pixel (`cell_drawline`), so its magenta over the held green draws white, apart
  /// from the live yellow, where trace 4's red would draw yellow. No `data` reads it (`trace 3 value` lists it).
  public static let decayTrace = 3

  /// The trace the markers held their peaks on before 1.7.0 (`calc 3 maxh`), Max Decay staying on trace 2: a hold left
  /// there is still started over and put back off, and moved to `holdTrace` once the app is in charge.
  public static let formerHoldTrace = 3

  /// The commands that put `count` markers (1 to 8) on the highest peaks, following them every sweep: of the trace
  /// `held` holds them on (turned on, held at its highest from now; `startingOver` false, as it is, for another
  /// count), or of trace 1, the live one (nil). Held on `holdTrace`, Max Decay moves to `decayTrace`, hidden while
  /// `hidingDecay` (peaks kept for under a minute, `AnalyzerTraces.hidesDecay`).
  public static func on(
    _ count: Int, holdingOn held: Int? = nil, startingOver: Bool = true, hidingDecay: Bool = false
  ) -> [String] {
    let shown = min(max(count, 1), Self.count)
    let trace = held ?? 1
    var commands: [String] = []
    if let held, startingOver {
      commands = ["trace \(held) view on", "trace \(held) freeze off"] + Self.startOver(held)
      if held == holdTrace {
        commands += [
          "calc \(decayTrace) maxd", "trace \(decayTrace) freeze off",
          "trace \(decayTrace) view \(hidingDecay ? "off" : "on")",
        ]
      }
    }
    for n in 1...Self.count {
      if n <= shown {
        commands += [
          "marker \(n) on", "marker \(n) trace \(trace)", "marker \(n) delta off", "marker \(n) tracking on",
        ]
      } else {
        commands += stop(n)
      }
    }
    commands.append("marker 1 peak")
    return commands
  }

  /// The commands that start the held trace (`held`) over: its highest from now on, the markers following the peaks
  /// since. `calc` sets `dirty`, so every other trace's calculation starts over with it, Max Decay's too.
  public static func startOver(_ held: Int = holdTrace) -> [String] { ["calc \(held) off", "calc \(held) maxh"] }

  /// The commands that turn every marker off, none of them left tracking: turning a marker off keeps its tracking,
  /// and a marker turned on again later (at the analyzer, or by another program) would jump to a peak.
  public static let off: [String] = (1...count).flatMap(stop)

  /// The same, and the trace the markers held their peaks on (`held`) put back as it was before them, each marker put
  /// back on the live trace once it's off. The firmware keeps a marker's trace when it's turned off, and when the
  /// tinySA's MARKER menu turns it on again: one turned on there later would sit on the held trace, drawn as no marker
  /// of the person's would be. Held on `holdTrace`, it goes back to Max Decay (shown or hidden after, as the set-up has
  /// it), and `decayTrace` off; on `formerHoldTrace`, that trace off. Without a held trace (nil), the markers' traces
  /// are left as they are (the person's own, turned on at the tinySA).
  public static func off(holding held: Int?) -> [String] {
    guard let held else { return off }
    return off + backOnLive + giveBack(held)
  }

  /// Every marker put on the live trace (`marker N trace 1`), as it's off or followed live from now.
  public static let backOnLive = (1...count).map { "marker \($0) trace 1" }

  /// The traces the markers held their peaks on (`held`) put back as they were before them, but those in `inUse` (the
  /// person's own now, changed while the markers were on): held on `holdTrace`, it goes back to Max Decay (shown or
  /// hidden after, as the set-up has it) and `decayTrace` off; on `formerHoldTrace`, that trace off.
  public static func giveBack(_ held: Int, keeping inUse: [Int] = []) -> [String] {
    var commands: [String] = []
    if held == holdTrace {
      if !inUse.contains(held) { commands.append("calc \(held) maxd") }
      if !inUse.contains(decayTrace) {
        commands += ["calc \(decayTrace) off", "trace \(decayTrace) freeze off", "trace \(decayTrace) view off"]
      }
    } else if !inUse.contains(held) {
      commands += ["calc \(held) off", "trace \(held) view off"]
    }
    return commands
  }

  /// Whether trace `n` can be taken for the markers' hold or Max Decay: off, in Max Decay as the set-up recommends it,
  /// or the markers' own Max Hold on the trace they hold their peaks on now (`held`), from the replies to `trace` and
  /// `calc n`. One on in another mode is the person's own.
  public static func free(_ n: Int, trace: String, calc: String, held: Int? = nil) -> Bool {
    guard traceOn(n, in: trace) else { return true }
    let lines = calc.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
    let mode = lines.last.flatMap(AnalyzerTraces.Mode.init(answer:))
    return mode == .maxDecay || (n == held && mode == .maxHold)
  }

  /// The traces in use for the markers' hold and Max Decay (Traces 2 and 3), from the replies to `trace`, `calc 2` and
  /// `calc 3` (`holdRead`), the markers holding their peaks on `held` now; none when the replies aren't all there (not
  /// read: taken for free, as the commands after would fail anyway).
  public static func inUse(_ replies: [String], held: Int?) -> [Int] {
    guard replies.count == holdRead.count else { return [] }
    return [holdTrace, decayTrace].filter { n in
      !free(n, trace: replies[0], calc: replies[holdRead.firstIndex(of: "calc \(n)")!], held: held)
    }
  }

  /// The markers turned on, `count` of them: held on `holdTrace` (Max Decay on `decayTrace`, hidden while
  /// `hidingDecay`) when `holding` (Traces 2 and 3 free, `inUse`), else following the live trace, and what they held
  /// before (`before`: Trace 2, or Trace 3 from before 1.7.0) put back, but the traces `inUse`. Moving a hold from
  /// Trace 3 is the same with `before` Trace 3. The trace they hold their peaks on now, and the commands.
  public static func turnOn(_ count: Int, holding: Bool, inUse: [Int] = [], before: Int?, hidingDecay: Bool)
    -> (held: Int?, commands: [String])
  {
    let held = holding ? holdTrace : nil
    var commands = on(count, holdingOn: held, hidingDecay: hidingDecay)
    if held == nil, let before { commands += backOnLive + giveBack(before, keeping: inUse) }
    return (held, commands)
  }

  /// What tells whether Traces 2 and 3 can be taken (`inUse`).
  public static let holdRead = ["trace", "calc \(holdTrace)", "calc \(decayTrace)"]

  /// Whether the analyzer's `trace` reply lists trace `n` as on: a line "3: dBm 10.0 10.0" for each one that is.
  public static func traceOn(_ n: Int, in reply: String) -> Bool {
    reply.split(whereSeparator: \.isNewline).contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("\(n):") }
  }

  private static func stop(_ n: Int) -> [String] { ["marker \(n) tracking off", "marker \(n) off"] }

  /// Whether the analyzer draws markers on its graph: their symbols, plates in a bright colour with a number on them.
  /// With its menu open, those left of the menu's buttons (`PeakHold.menuLeft`): the graph shows beside the menu.
  public static func shown(on screen: Snapshot, menuOpen: Bool = false) -> Bool {
    guard let graph = Graph.find(on: screen) else { return false }
    return shown(on: screen, graph: graph, menuOpen: menuOpen)
  }

  /// The same on `graph`, found already.
  static func shown(on screen: Snapshot, graph: Graph, menuOpen: Bool) -> Bool {
    let symbols = graph.markerSymbols(on: screen, colour: isMarkerColour)
    guard menuOpen else { return !symbols.isEmpty }
    let menu = PeakHold.menuLeft(screen)
    return symbols.contains { $0.x < menu }
  }

  /// A trace's colour, which a marker's plate takes: bright and strong (yellow, green, magenta, cyan, red…).
  static func isMarkerColour(_ pixel: UInt32) -> Bool {
    let (r, g, b) = Snapshot.rgb(pixel)
    let high = max(r, g, b)
    let low = min(r, g, b)
    return high >= 0xC0 && Int(high) - Int(low) >= 0x60
  }
}

/// The analyzer's waterfall under its graph (DISPLAY › WATERFALL on a tinySA Ultra): each sweep a line of colour,
/// scrolling down, the strongest signals brightest. A picture tells its size by the graph's: down to the frequencies
/// with none (31 rows a division), 24 rows a division with the small one, 18 with the big one, fewer with the biggest.
public enum Waterfall: Equatable, Sendable {
  case off, small, big, biggest

  /// The waterfall on `screen`, its graph shown whole (no menu or keypad over it): nil where the graph isn't found,
  /// or the screen isn't a tinySA Ultra's.
  public static func on(_ screen: Snapshot) -> Waterfall? {
    guard screen.width == 480, screen.height == 320, ScreenState.of(screen) == .graph,
      let graph = Graph.find(on: screen)
    else { return nil }
    switch graph.bottom {
    case 290...: return .off
    case 220..<290: return .small
    case 160..<220: return .big
    default: return .biggest
    }
  }

  /// The analyzer's own menu, pressed as a finger would: DISPLAY (the top menu's sixth item) › WATERFALL (its second),
  /// each press the next size and off after the biggest; then `menu` alone, which closes any menu it left open.
  public static let press = ["menu 6 2", "menu"]
}
