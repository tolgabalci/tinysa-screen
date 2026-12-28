import Foundation
import os

/// What each sweep shows of the tinySA's input: the live trace's tops with their levels, its floor, and how the input
/// is set (`InputSetting`, read off the screen's left panel). The compression warnings (`InputFlags`), the
/// attenuation check (`SpurCheck`) and the attenuation hold (`AttenuationHold`) work from it. Nothing is asked of the
/// analyzer: the panel is read with the Mac's text recognition only when its pixels change.
public final class InputWatch: @unchecked Sendable {
  /// A top of the live trace: its column on the screen, its frequency, its level, and whether it was drawn at the
  /// graph's top line (its level may be higher).
  public struct Top: Equatable, Sendable {
    public var column: Int
    public var frequency: Int64
    public var level: Double
    public var clipped: Bool

    public init(column: Int, frequency: Int64, level: Double, clipped: Bool = false) {
      self.column = column
      self.frequency = frequency
      self.level = level
      self.clipped = clipped
    }
  }

  /// One sweep as the screen drew it.
  public struct Sweep: Equatable, Sendable {
    public var time: Date
    /// Every top standing Minimum height over its valleys and the sweep's floor, by column.
    public var tops: [Top]
    /// The sweep's floor (the middle of its levels), and whether it was at the graph's bottom (it may be lower).
    public var floor: Double?
    public var floorClipped = false
    /// The span, in hertz, and the hertz a column of the graph takes.
    public var start: Int64
    public var stop: Int64
    public var perColumn: Double
    /// How the input is set, as last read off the panel; nil while not known.
    public var setting: InputSetting?
    /// How far a peak may move, in columns, and be the same (`PeakLog.nearby`).
    public var near = 3
    /// The decibels the tinySA's level unit stands over dBm (`LevelUnit.offset`: 0 for dBm, 106.99 for dBµV), as the
    /// levels here are in its unit; nil while the unit isn't known or isn't decibels (V, W), when nothing is judged.
    public var unitOffset: Double? = 0
    /// How many times the setting has been read, off the panel or back from the tinySA, when this sweep came: two reads
    /// that agree, not one, tell the attenuation hold someone else set the attenuation.
    public var settingReads = 0

    public init(
      time: Date, tops: [Top], floor: Double?, floorClipped: Bool = false, start: Int64, stop: Int64,
      perColumn: Double, setting: InputSetting?
    ) {
      self.time = time
      self.tops = tops
      self.floor = floor
      self.floorClipped = floorClipped
      self.start = start
      self.stop = stop
      self.perColumn = perColumn
      self.setting = setting
    }

    /// Whether a top is the tinySA's own signal at 0 Hz (its LO leaking through, about +30 dBm on a tinySA Ultra and
    /// drawn at the graph's top): its top on the span's first two columns, at 0 Hz. It isn't at the input, so it counts
    /// for none of the input's warnings, and the attenuation check takes it as the tinySA's own.
    public func zeroSpur(_ top: Top) -> Bool { top.frequency <= Int64((2 * perColumn).rounded()) }

    /// The tops at the input: all but the tinySA's own signal at 0 Hz.
    public var inputTops: [Top] { tops.filter { !zeroSpur($0) } }

    /// A level as shown, in dBm: the unit's offset taken off. Nil when the unit isn't known or isn't decibels.
    public func dBm(_ shown: Double) -> Double? { unitOffset.map { shown - $0 } }

    /// A top's level at the mixer, in dBm; nil without a setting or a known decibel unit.
    public func mixer(_ top: Top) -> Double? {
      guard let setting, let level = dBm(top.level) else { return nil }
      return setting.mixer(level)
    }

    /// The tops' levels at the mixer added as powers (`InputLimits.powerSum`), in dBm, and whether any was drawn at the
    /// top line: compression goes by the total power reaching the mixer. Nil without tops, a setting or a known decibel
    /// unit.
    public var mixer: (level: Double, clipped: Bool)? {
      let tops = inputTops
      guard let sum = InputLimits.powerSum(tops.compactMap(mixer)), sum.isFinite, unitOffset != nil else { return nil }
      return (sum, tops.contains(where: \.clipped))
    }

    /// The strongest top's level at the input connector, in dBm; nil as `mixer` is.
    public var strongestInput: Double? {
      guard let setting, let top = inputTops.map(\.level).max(), let level = dBm(top) else { return nil }
      return setting.input(level)
    }

    /// Whether the strongest level at the input is one a real signal could be: no more than
    /// `InputLimits.implausible`. A higher one is a misread (a unit not followed, labels read wrong), and nothing is
    /// done on it.
    public var plausible: Bool { strongestInput.map { $0 <= InputLimits.implausible } ?? true }

    /// A sweep from levels a point each (`data 2`), its tops standing `minimumHeight` over their valleys and the
    /// floor, as the screen's tops are found: for programs and checks that read levels rather than pictures.
    public static func levels(
      _ levels: [Double], start: Int64, stop: Int64, setting: InputSetting?, minimumHeight: Double = 6,
      unitOffset: Double? = 0, at time: Date = Date()
    ) -> Sweep {
      let points = max(levels.count - 1, 1)
      let step = Double(stop - start) / Double(points)
      let sorted = levels.sorted()
      let floor = sorted.isEmpty ? nil : sorted[sorted.count / 2]
      var tops: [Top] = []
      if let floor {
        var i = 0
        while i < levels.count {
          // A run of points over the floor by Minimum height: its highest is a top.
          guard levels[i] >= floor + minimumHeight else {
            i += 1
            continue
          }
          var best = i
          var j = i
          while j < levels.count, levels[j] >= floor + minimumHeight {
            if levels[j] > levels[best] { best = j }
            j += 1
          }
          tops.append(Top(column: best, frequency: start + Int64((Double(best) * step).rounded()), level: levels[best]))
          i = j
        }
      }
      var sweep = Sweep(time: time, tops: tops, floor: floor, start: start, stop: stop, perColumn: step, setting: setting)
      sweep.unitOffset = unitOffset
      return sweep
    }
  }

  /// The External gain: the tinySA's own setting, read or set by the app (`SetupKeeper`). Nil, or not known: 0 dB, and
  /// the warnings say so.
  public var externalGain: ExternalGainSource?
  /// Minimum height, as the peaks' rule has it: what counts as a top. Asked at each sweep.
  public var minimumHeight: @Sendable () -> Double = { PeakRule.standard.minimumHeight }
  /// The tinySA's level unit (LEVEL › UNIT), as the app knows it (`UnitWatch`); nil while it isn't known. Levels are
  /// taken to dBm by its offset, and in a unit that isn't decibels, or none known, nothing is judged. Asked at each
  /// sweep.
  public var unit: @Sendable () -> LevelUnit? = { .dBm }

  private let lock = NSLock()
  private var handlers: [UUID: (Sweep) -> Void] = [:]
  /// The panel as last read, and the print of its pixels then; whether a read is under way.
  private var panel: (print: UInt64, setting: InputSetting?)?
  private var readingPanel = false
  /// After a panel that couldn't be read: not read again before then.
  private var retryAfter: Date?
  static let retry: TimeInterval = 1
  private var panelReads = 0
  /// Every setting read: each panel read that read, and each read back (`confirmed`).
  private var settingReads = 0
  /// How many times the panel has been read: a trace that moves under a still panel doesn't read it again.
  public var panelReadCount: Int { lock.locked { panelReads } }
  /// Whether a read of the panel is under way.
  public var reading: Bool { lock.locked { readingPanel } }
  private var latestSetting: InputSetting?
  private var latestSweep: Sweep?
  /// The labels read for each fingerprint (`Graph.labelPrint`), and whether a read is under way.
  private var scales: [Int: GraphScale] = [:]
  private var readingLabels = false
  private let panelQueue = DispatchQueue(label: "tinySA Screen input panel", qos: .utility)
  private let labelQueue = DispatchQueue(label: "tinySA Screen input labels", qos: .utility)

  static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "input")

  public init() {}

  /// Calls `handler` with each sweep, on the thread the frames come on. Returns a token for `remove`.
  @discardableResult
  public func onSweep(_ handler: @escaping (Sweep) -> Void) -> UUID {
    let id = UUID()
    lock.locked { handlers[id] = handler }
    return id
  }

  public func remove(_ id: UUID) { _ = lock.locked { handlers.removeValue(forKey: id) } }

  /// How the input is set, as last read (the External gain from `externalGain` when it knows one); nil while not known.
  public var setting: InputSetting? {
    let read = lock.locked { latestSetting }
    return read.map(withGain)
  }

  /// The tinySA's own word on its attenuation (`attenuate`'s reply, read between drawings after the app set it or to
  /// settle a doubt): the setting until the panel's next read says otherwise, which is read again now. `auto`: AUTO on
  /// (after `attenuate auto`) or off (after a level), nil to keep what was known: the reply has the value alone. Its LNA
  /// stays as last known.
  public func confirmed(attenuation: Double, auto: Bool?) {
    let said = lock.locked { () -> InputSetting? in
      var setting = latestSetting ?? InputSetting(attenuation: attenuation, auto: auto ?? false, externalGain: nil)
      let before = setting
      setting.attenuation = attenuation
      if let auto { setting.auto = auto }
      latestSetting = setting
      settingReads += 1
      panel = nil
      retryAfter = nil
      return setting != before ? setting : nil
    }
    if let said {
      Self.log.info(
        "The tinySA's input: \(InputLimits.text(attenuation, signed: false), privacy: .public) dB attenuation \(said.auto ? "on AUTO" : "set by hand", privacy: .public), as the tinySA read it back")
    }
  }

  /// The latest sweep seen.
  public var sweep: Sweep? { lock.locked { latestSweep } }

  private func withGain(_ setting: InputSetting) -> InputSetting {
    var setting = setting
    setting.externalGain = externalGain?.externalGain
    return setting
  }

  /// A frame: the panel read again when its pixels changed, and the sweep it shows handed on. Frames with something
  /// over the graph, or labels not read yet, are passed over.
  public func seen(_ screen: Snapshot, at time: Date) {
    guard !screen.levelsMayBeStale, !screen.traceIsOld, ScreenState.of(screen) == .graph, let graph = Graph.find(on: screen),
      graph.gridRows.count > 1
    else { return }
    readPanelIfChanged(screen)
    guard let scale = scale(for: graph.labelPrint(on: screen), graph: graph, screen: screen) else { return }
    let rows = graph.traceRows(on: screen)
    let rule = PeakRule(minimumHeight: minimumHeight(), relativeHeight: 0)
    let columns = PeakHold.liveTops(rows, graph: graph, scale: scale, rule: rule)
    let tops = columns.compactMap { column -> Top? in
      let i = column - graph.left
      guard rows.indices.contains(i), let row = rows[i] else { return nil }
      return Top(
        column: column, frequency: scale.frequency(column: column, of: graph),
        level: (scale.level(atRow: Double(row)) * 10).rounded() / 10, clipped: row <= graph.top)
    }
    let live = rows.compactMap { $0 }.sorted()
    let middle = live.isEmpty ? nil : live[live.count / 2]
    // A trace under the graph is drawn on its last row, the one above the grid's bottom line.
    let sweep = Sweep(
      time: time, tops: tops, floor: middle.map { scale.level(atRow: Double($0)) },
      floorClipped: middle.map { $0 >= graph.bottom - 1 } ?? false,
      start: scale.start, stop: scale.stop, perColumn: Double(scale.stop - scale.start) / GraphScale.columns(graph),
      setting: setting)
    var seenSweep = sweep
    seenSweep.near = PeakLog.nearby(graph)
    seenSweep.unitOffset = unit()?.offset
    seenSweep.settingReads = lock.locked { settingReads }
    let handlers = lock.locked { () -> [(Sweep) -> Void] in
      latestSweep = seenSweep
      return Array(self.handlers.values)
    }
    for handler in handlers { handler(seenSweep) }
  }

  /// The panel read on a queue of its own when its pixels changed since the last read (the attenuation, AUTO's
  /// colour, the External gain or the LNA changed, or only its clock).
  private func readPanelIfChanged(_ screen: Snapshot) {
    let print = InputSetting.panelPrint(screen)
    let start = lock.locked { () -> Bool in
      guard panel?.print != print, !readingPanel, retryAfter.map({ Date() >= $0 }) ?? true else { return false }
      readingPanel = true
      panelReads += 1
      return true
    }
    guard start else { return }
    panelQueue.async { [weak self] in
      let read = InputSetting.read(on: screen)
      guard let self else { return }
      let changed = self.lock.locked { () -> Bool in
        self.readingPanel = false
        // A panel that couldn't be read (a misread) leaves the last setting known, and is read again a second later:
        // kept as read, its print would wait for the panel to change (its clock, a minute on), however long that is.
        self.panel = read == nil ? nil : (print, read)
        self.retryAfter = read == nil ? Date().addingTimeInterval(Self.retry) : nil
        if read != nil { self.settingReads += 1 }
        guard let read, read != self.latestSetting else { return false }
        self.latestSetting = read
        return true
      }
      if changed, let read {
        Self.log.info(
          "The tinySA's input: \(InputLimits.text(read.attenuation, signed: false), privacy: .public) dB attenuation \(read.auto ? "on AUTO" : "set by hand", privacy: .public)\(read.lna ? ", LNA on" : "", privacy: .public)")
      }
    }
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
      guard !readingLabels else { return false }
      readingLabels = true
      return true
    }
    guard start else { return nil }
    labelQueue.async { [weak self] in
      let scale = GraphScale.read(graph, on: screen)
      guard let self else { return }
      self.lock.locked {
        self.readingLabels = false
        guard let scale else { return }
        if self.scales.count > 32 { self.scales.removeAll() }
        self.scales[print] = scale
      }
      if let scale, LabelCache.enabled { LabelCache.shared.store(scale, for: print) }
    }
    return nil
  }
}

/// The compression warnings, sweep by sweep: the input's state (`InputFlag`) from the power of the sweep's tops at the
/// mixer, the side list's rows that carry it, and an episode over the input's limit (`OverLimit`).
public struct InputFlags: Equatable, Sendable {
  public private(set) var flag = InputFlag()
  public private(set) var overLimit = OverLimit()
  /// The side list's rows that carry a warning, by id.
  public private(set) var rows: [Int: InputWarning] = [:]
  /// Signals the attenuation check measured compressing, and the attenuation then: compressing while the attenuation
  /// is no more than that.
  public private(set) var measured: [Measured] = []
  /// The LNA was on for the latest sweep: the limits are estimates.
  public private(set) var estimated = false
  /// The External gain wasn't known for the latest sweep: taken as 0 dB.
  public private(set) var gainUnknown = false

  public struct Measured: Equatable, Sendable {
    public var frequency: Int64
    public var near: Int64
    public var attenuation: Double

    public init(frequency: Int64, near: Int64, attenuation: Double) {
      self.frequency = frequency
      self.near = near
      self.attenuation = attenuation
    }
  }

  /// A top carries the input's state when it brings at least this share of the power reaching the mixer.
  public static let share = 0.1

  public init() {}

  /// The worst now: over the limit during an episode, else the input's state.
  public var worst: InputWarning? { overLimit.since != nil ? .overLimit : flag.state }

  /// A sweep, with the side list's rows (`entries`) and how far a row may be from a top and be its signal, in columns
  /// (`near`). The over-limit message, once an episode.
  public mutating func sweep(_ sweep: InputWatch.Sweep, rows entries: [PeakLog.Entry], near: Int) -> OverLimit.Message? {
    guard let setting = sweep.setting else { return nil }
    // Levels in a unit not known, or not decibels: nothing judged, every warning off.
    guard sweep.unitOffset != nil else {
      offLevels()
      return nil
    }
    // A level no real signal at the input could have is a misread: nothing judged on it, and no message.
    guard sweep.plausible else {
      implausible = sweep.strongestInput
      offLevels()
      return nil
    }
    implausible = nil
    estimated = setting.lna
    gainUnknown = setting.externalGain == nil
    let mixer = sweep.mixer
    let compressedHere = sweep.tops.contains { top in
      measured.contains { abs(top.frequency - $0.frequency) <= $0.near && setting.attenuation <= $0.attenuation + 0.25 }
    }
    measured.removeAll { setting.attenuation > $0.attenuation + 0.25 }
    let state = flag.step(mixer: mixer?.level, clipped: mixer?.clipped ?? false, lna: setting.lna, measured: compressedHere)
    let message = overLimit.step(
      input: sweep.strongestInput, compressing: state == .compressing, setting: setting, at: sweep.time)
    guard let state else {
      rows = [:]
      return message
    }
    // A row's warning goes no higher than the input's now; a row whose signal brings a good share of the power takes
    // the input's state.
    rows = rows.compactMapValues { min($0, state) }
    if let total = mixer?.level {
      for top in sweep.inputTops where sweep.mixer(top).map({ pow(10, ($0 - total) / 10) >= Self.share }) ?? false {
        for entry in entries where entry.held && abs(entry.column - top.column) <= near {
          rows[entry.id] = max(rows[entry.id] ?? state, state)
        }
      }
    }
    let ids = Set(entries.map(\.id))
    rows = rows.filter { ids.contains($0.key) }
    return message
  }

  /// The strongest level at the input of the latest sweep when it was one no real signal could have (a misread), in
  /// dBm; nil otherwise.
  public private(set) var implausible: Double?

  /// Every warning off: the rows' and the input's (an episode over the limit ends).
  private mutating func offLevels() {
    flag.clear()
    overLimit.clear()
    rows = [:]
  }

  /// The attenuation check measured a signal compressing at `attenuation`.
  public mutating func compressed(at frequency: Int64, near: Int64, attenuation: Double) {
    measured.append(Measured(frequency: frequency, near: near, attenuation: attenuation))
  }

  /// Clear Peaks, or another span: the rows and what was measured start over (an episode over the limit goes on).
  public mutating func clearRows() {
    rows = [:]
    measured = []
  }
}

/// The warnings as the window has them, for programs asking from other threads (`Automation.inputWarnings`).
public final class InputReport: @unchecked Sendable {
  private let lock = NSLock()
  private var worst: InputWarning?
  private var signals: [(frequency: Int64, near: Int64, warning: InputWarning)] = []

  public init() {}

  public func set(worst: InputWarning?, signals: [(frequency: Int64, near: Int64, warning: InputWarning)]) {
    lock.locked {
      self.worst = worst
      self.signals = signals
    }
  }

  public var now: (worst: InputWarning?, signals: [(frequency: Int64, near: Int64, warning: InputWarning)]) {
    lock.locked { (worst: worst, signals: signals) }
  }
}
