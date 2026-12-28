import AppKit
import Combine
import SwiftUI
import TinySAKit

/// The span picker (Band › Custom Span…, or a click on the start frequency under the analyzer's graph): the analyzer's
/// whole range as a chart of the bands in it, coloured by what they're for, the span framed in yellow between two
/// handles as the GIF editor frames a GIF. A handle dragged near a band's edge snaps to it (and lets go when dragged on
/// well past it; ⌘, ⌥ or Control held, it doesn't snap); a band clicked is chosen whole; a width chosen keeps the
/// centre; the span typed or dragged in its boxes, its start and stop or its centre and width, moves the handles.
/// Above the chart the whole range, the part the chart shows outlined; buttons, a pinch or the scroll wheel zoom the
/// chart, and the bands for another region or kind of use can be shown or hidden. Set Span on tinySA sweeps the span
/// (borrowing the analyzer from the program that feeds its pictures, if one does); Save as Band adds it to the Band
/// menu and leaves the picker open for another.
@MainActor
final class SpanModel: ObservableObject {
  enum Action {
    case set(SweepRange)
    case cancel
  }

  /// Which bands to show where they differ by region.
  enum Region: String, CaseIterable, Identifiable {
    case americas, europe, everywhere
    var id: String { rawValue }
    var name: String {
      switch self {
      case .americas: return "Americas"
      case .europe: return "Europe"
      case .everywhere: return "All"
      }
    }

    /// The Mac's own region's, the Americas' unless it's in Europe.
    static var here: Region {
      let europe: Set<String> = [
        "AT", "BE", "BG", "CH", "CY", "CZ", "DE", "DK", "EE", "ES", "FI", "FR", "GB", "GR", "HR", "HU", "IE", "IS", "IT",
        "LI", "LT", "LU", "LV", "MT", "NL", "NO", "PL", "PT", "RO", "SE", "SI", "SK", "UA",
      ]
      let code = Locale.current.region?.identifier ?? "US"
      return europe.contains(code) ? .europe : .americas
    }

    /// Whether a band of `region` (as the chart's table writes it) is shown.
    func shows(_ region: String) -> Bool {
      let text = region.lowercased()
      if self == .everywhere || text.isEmpty || text.contains("world") || text.contains("global") { return true }
      switch self {
      case .americas:
        return text.contains("america") || text.contains("us") || text.contains("canada") || text.contains("itu region 2")
      case .europe:
        return text.contains("europe") || text.contains("eu") || text.contains("uk") || text.contains("itu region 1")
      case .everywhere: return true
      }
    }
  }

  /// What the picker is for: the span to sweep (Set), or a band's frequencies in the band list (Use, its name given).
  enum Purpose: Equatable {
    case sweep
    case choose(String)
  }

  let device: AnalyzerRange
  let purpose: Purpose
  /// Why Set can't set the analyzer now (no tinySA Ultra here, say), or nil.
  let cantSet: String?
  /// What Set does when it borrows the analyzer from the program that feeds its pictures, said by the buttons; nil over
  /// USB.
  let setNote: String?
  /// A band saved here: Cancel becomes Close, as the picker has done something.
  @Published private(set) var saved = false
  /// The sheet naming a band to save (Save as Band…) is up: false again once it's gone, however it went (a quit ends it
  /// from outside SwiftUI: `SpanPickerWindow.windowDidEndSheet`).
  @Published var naming = false
  /// Sent after each change of the span, for the boxes to follow. SwiftUI's `onChange` drops a change that comes with
  /// another in one frame: the boxes stayed on a value from the middle of a drag (up to 1.9.0).
  let spanChanged = PassthroughSubject<Void, Never>()
  /// Sent after each change the pointer made (a drag on the chart, a band clicked, a width chosen, a box dragged): the
  /// box being typed in follows too, its typing set aside.
  let pointerEdited = PassthroughSubject<Void, Never>()
  /// Where the chart is in the window (from its top left), for the scroll wheel.
  var chartFrame = CGRect.zero
  @Published private(set) var start: Int64 { didSet { spanChanged.send() } }
  @Published private(set) var stop: Int64 { didSet { spanChanged.send() } }
  /// What the chart shows, in hertz.
  @Published private(set) var low: Double
  @Published private(set) var high: Double
  @Published var region = Region.here
  /// A line on the chart that ← and → move, for I and O to set the span's start and stop at, as the GIF editor's
  /// playhead and its I and O: none until an arrow is pressed, when it starts at the span's start.
  @Published private(set) var cursor: Int64?
  @Published var hidden: Set<BandUse> = []
  @Published var hovered: ChartBand?
  /// Said under the chart for a moment: a band saved.
  @Published var note: String?
  var startSnap = EdgeSnap()
  var stopSnap = EdgeSnap()
  weak var window: NSWindow?

  init(device: AnalyzerRange, span: SweepRange?, cantSet: String?, setNote: String? = nil, purpose: Purpose = .sweep) {
    self.device = device
    self.purpose = purpose
    self.cantSet = purpose == .sweep ? cantSet : nil
    self.setNote = purpose == .sweep ? setNote : nil
    let first = span ?? SweepRange(start: 902_000_000, stop: 928_000_000)
    let fitted = device.fitting(start: first.start, stop: first.stop)
    start = fitted.start
    stop = fitted.stop
    low = Double(device.low)
    high = Double(device.high)
    zoomToSpan()
  }

  var span: SweepRange { SweepRange(start: start, stop: stop) }

  /// The bands shown: of the region chosen, of the uses not hidden, within the analyzer's range.
  var bands: [ChartBand] {
    ChartBand.all.filter {
      region.shows($0.region) && !hidden.contains($0.use) && $0.stop > device.low && $0.start < device.high
    }
  }

  /// The chart's scale over `width` points.
  func scale(width: Double) -> FrequencyScale { FrequencyScale(low: low, high: high, width: width) }

  /// The whole range's scale over `width` points, for the strip above the chart.
  func overall(width: Double) -> FrequencyScale {
    FrequencyScale(low: Double(device.low), high: Double(device.high), width: width)
  }

  // MARK: The span

  func setStart(_ hertz: Int64) {
    start = min(max(hertz, device.low), stop - 1)
  }

  /// A key for the chart: ← and → move its line a step (a two-hundredth of the chart, on its scale; ⇧ ten of them,
  /// ⌥ a tenth), the chart moving along to keep it in view; I and O set the span's start and stop at it, as far as
  /// the other end lets them. Whether it was one.
  func chartKey(_ event: NSEvent) -> Bool {
    let keys = event.modifierFlags.intersection([.command, .control, .option, .shift])
    guard !keys.contains(.command), !keys.contains(.control) else { return false }
    switch (event.keyCode, event.charactersIgnoringModifiers?.lowercased()) {
    case (123, _), (124, _):
      moveCursor(right: event.keyCode == 124, faster: keys.contains(.shift), finer: keys.contains(.option))
    case (_, "i"), (_, "o"):
      guard let cursor else {
        NSSound.beep()  // no line yet: ← or → first
        return true
      }
      if event.charactersIgnoringModifiers?.lowercased() == "i" {
        setStart(cursor)
        startSnap.release()
      } else {
        setStop(cursor)
        stopSnap.release()
      }
      pointerMoved()
    default:
      return false
    }
    return true
  }

  private func moveCursor(right: Bool, faster: Bool, finer: Bool) {
    let width = 1000.0
    let scale = scale(width: width)
    let step = width / 200 * (faster ? 10 : 1) / (finer ? 10 : 1)
    let x = scale.x(Double(cursor ?? start)) + (right ? step : -step)
    let hertz = min(max(scale.hertz(x), Double(device.low)), Double(device.high))
    if finer {
      // To a power of ten of hertz under a twenty-thousandth of the chart there: a step a tenth as far still moves it,
      // where the chart's round values (a thousandth of it at least) would put it back.
      let across = hertz * (pow(high / low, 1.0 / 20_000) - 1)
      let unit = pow(10, floor(log10(max(across, 1))))
      cursor = Int64((hertz / unit).rounded() * unit)
    } else {
      cursor = scale.rounded(hertz)
    }
    // Off the chart: the chart moved along, the line a tenth in from the edge it went past.
    if hertz < low || hertz > high {
      let shift = scale.x(hertz) - (hertz < low ? width / 10 : width * 9 / 10)
      show(scale.hertz(shift), scale.hertz(width + shift))
    }
  }

  func setStop(_ hertz: Int64) {
    stop = max(min(hertz, device.high), start + 1)
  }

  /// A span's end, for a press on its handle.
  enum End { case start, stop }
  /// What was pressed on the chart last, a handle or (nil) anything else, for a double click on a handle.
  private var presses = HandlePresses<End?>()

  /// A press on the chart at `time`, on a handle's `end` or (nil) elsewhere. The second of a double click on a handle
  /// takes that end to the chart's edge, as far as the analyzer reaches, the other end left where it is, as the
  /// recording editor's handles go to the very start or end of the recording. Whether it was one.
  func pressed(_ end: End?, at time: Date) -> Bool {
    guard presses.double(end, at: time), let end else { return false }
    switch end {
    case .start:
      startSnap.release()
      setStart(Int64(low.rounded(.up)))
    case .stop:
      stopSnap.release()
      setStop(Int64(high.rounded(.down)))
    }
    return true
  }

  /// Both ends, kept in the analyzer's range and in order; the chart zoomed out as far as needed to show them.
  func setSpan(_ start: Int64, _ stop: Int64) {
    let fitted = device.fitting(start: start, stop: stop)
    self.start = fitted.start
    self.stop = fitted.stop
    startSnap.release()
    stopSnap.release()
    if Double(self.start) < low || Double(self.stop) > high { zoomToSpan() }
  }

  /// The pointer changed the span: the boxes follow, and a note about a band saved goes.
  func pointerMoved() {
    pointerEdited.send()
    note = nil
  }

  /// The widths offered in one click, those the analyzer's range holds.
  var widths: [Int64] {
    [1, 5, 10, 20, 50, 100, 200, 500, 1000, 2000].map { Int64($0) * 1_000_000 }.filter { $0 < device.high - device.low }
  }

  /// The span `width` wide around its centre (moved along to stay in the analyzer's range), the chart showing it.
  /// `pointer`: chosen with the pointer (a width button), which sets typing in a box aside; typed, it doesn't.
  func setWidth(_ width: Int64, pointer: Bool = true) {
    let wide = min(max(width, 1), device.high - device.low)
    let from = min(max((start + stop) / 2 - wide / 2, device.low), device.high - wide)
    setSpan(from, from + wide)
    zoomToSpan()
    if pointer { pointerMoved() }
  }

  /// A box dragged `dx` points from where its drag began (`origin`, the span then): Start or Stop moves its end, Center
  /// the span whole, at half the pace a handle moves on the chart (⌥ a tenth of that, ⇧ four times); Width grows or
  /// shrinks the span around its centre, to two figures (three with ⌥).
  func scrub(
    _ field: SpanPicker.Field, dx: Double, keys: NSEvent.ModifierFlags, from origin: SweepRange,
    view: (low: Double, high: Double)
  ) {
    let pace = keys.contains(.option) ? 0.05 : keys.contains(.shift) ? 2 : 0.5
    // The chart as it was when the drag began: it may zoom out under the drag, which mustn't speed the values up.
    let scale = FrequencyScale(low: view.low, high: view.high, width: 900)
    func moved(_ hertz: Int64) -> Int64 {
      let to = scale.hertz(scale.x(Double(hertz)) + dx * pace)
      let finite = to.isFinite ? to : dx > 0 ? Double(device.high) : Double(device.low)
      return scale.rounded(min(max(finite, Double(device.low)), Double(device.high)))
    }
    switch field {
    case .start:
      setSpan(min(moved(origin.start), origin.stop - 1), origin.stop)
    case .stop:
      setSpan(origin.start, max(moved(origin.stop), origin.start + 1))
    case .centre:
      let centre = (origin.start + origin.stop) / 2
      let wide = origin.stop - origin.start
      let from = min(max(moved(centre) - wide / 2, device.low), device.high - wide)
      setSpan(from, from + wide)
    case .width:
      let factor = pow(10, dx * pace * 0.008)
      // Within the analyzer's range before it's a whole number of hertz (a long drag would overflow one).
      let raw = Double(origin.stop - origin.start) * factor
      let wide = Self.figures(raw.isFinite ? min(raw, Double(device.high - device.low)) : 1000, keys.contains(.option) ? 3 : 2)
      let bounded = min(max(wide, 1000), device.high - device.low)
      let from = min(max((origin.start + origin.stop) / 2 - bounded / 2, device.low), device.high - bounded)
      setSpan(from, from + bounded)
    }
    pointerMoved()
  }

  /// `hertz` to `digits` significant figures.
  static func figures(_ hertz: Double, _ digits: Int) -> Int64 {
    guard hertz.isFinite, hertz >= 1 else { return 1 }
    let hertz = min(hertz, 1e15)
    let power = pow(10, floor(log10(hertz)) - Double(digits - 1))
    return Int64((hertz / power).rounded() * power)
  }

  /// The scroll wheel over the chart, `x` points across it (`width` wide): pushed away it zooms in around the
  /// frequency there, pulled back out; sideways it moves the chart along. `lines` for a mouse's wheel, which counts in
  /// notches, not points.
  func scrolled(dx: Double, dy: Double, lines: Bool, at x: Double, width: Double) {
    let scale = scale(width: width)
    if abs(dy) >= abs(dx), dy != 0 {
      zoom(by: pow(lines ? 1.25 : 1.006, dy), around: scale.hertz(min(max(x, 0), width)))
    } else if dx != 0 {
      pan(by: -dx * (lines ? 10 : 1) / width * log10(high / low))
    }
  }

  /// The span moved whole by `factor` (on the chart's log scale), its width kept, within the analyzer's range.
  func move(by factor: Double, from origin: SweepRange) {
    var a = Double(origin.start) * factor
    var b = Double(origin.stop) * factor
    if a < Double(device.low) {
      b *= Double(device.low) / a
      a = Double(device.low)
    }
    if b > Double(device.high) {
      a *= Double(device.high) / b
      b = Double(device.high)
    }
    start = Int64(a.rounded())
    stop = max(Int64(b.rounded()), start + 1)
  }

  // MARK: What the chart shows

  /// The chart over `low` to `high`, kept in the analyzer's range, at least a hundredth of a decade wide.
  func show(_ low: Double, _ high: Double) {
    let floor = Double(device.low)
    let ceiling = Double(device.high)
    var a = max(low, floor)
    var b = min(high, ceiling)
    if b / a < 1.023 {
      let middle = sqrt(a * b)
      a = max(middle / 1.0115, floor)
      b = min(middle * 1.0115, ceiling)
    }
    self.low = a
    self.high = b
  }

  /// The whole range.
  func showAll() { show(Double(device.low), Double(device.high)) }

  /// The span with room either side: a fifth of its width on the chart's log scale, more for a narrow one.
  func zoomToSpan() {
    let ratio = max(Double(stop) / Double(start), 1.0001)
    let margin = pow(ratio, 0.35) * 1.004
    show(Double(start) / margin, Double(stop) * margin)
  }

  /// In or out by `factor` (above 1 zooms in) around `hertz`, kept where it is on the chart.
  func zoom(by factor: Double, around hertz: Double) {
    let lowSide = log10(hertz / low) / factor
    let highSide = log10(high / hertz) / factor
    show(hertz / pow(10, lowSide), hertz * pow(10, highSide))
  }

  /// The chart moved along by `decades` (a log ratio), its width kept.
  func pan(by decades: Double) {
    let width = log10(high / low)
    var a = log10(low) + decades
    a = min(max(a, log10(Double(device.low))), log10(Double(device.high)) - width)
    show(pow(10, a), pow(10, a + width))
  }

  /// A stretch of the range a zoom button shows.
  struct Stretch: Identifiable {
    var name: String
    var low: Double
    var high: Double
    var id: String { name }
  }

  /// The stretches the zoom buttons show, those the analyzer reaches.
  var stretches: [Stretch] {
    let all = [
      Stretch(name: "Below 30 MHz", low: 0, high: 30e6), Stretch(name: "30–300 MHz", low: 30e6, high: 300e6),
      Stretch(name: "300 MHz–1 GHz", low: 300e6, high: 1e9), Stretch(name: "1–3 GHz", low: 1e9, high: 3e9),
      Stretch(name: "3–8 GHz", low: 3e9, high: 8e9),
    ]
    return all.compactMap { stretch in
      let from = max(stretch.low, Double(device.low))
      let to = min(stretch.high, Double(device.high))
      guard to / from > 1.5 else { return nil }
      // Named for what it shows: "3–6 GHz" on an analyzer that stops at 6 GHz, not "3–8 GHz".
      let name = to < stretch.high ? Self.stretchName(from, to) : stretch.name
      return Stretch(name: name, low: from, high: to)
    }
  }

  /// "3–6 GHz", "300–960 MHz", "300 MHz–1 GHz": one unit when both ends have it.
  static func stretchName(_ low: Double, _ high: Double) -> String {
    let a = Frequency.short(Int64(low.rounded()))
    let b = Frequency.short(Int64(high.rounded()))
    let (aValue, aUnit) = (a.split(separator: " ").first ?? "", a.split(separator: " ").last ?? "")
    return aUnit == b.split(separator: " ").last ? "\(aValue)–\(b)" : "\(a)–\(b)"
  }

  // MARK: Saving

  /// Adds the span to the top of the Band menu as `name`, and says so.
  func save(as name: String) {
    let trimmed = name.trimmingCharacters(in: .whitespaces)
    let band = BandPreset(name: trimmed.isEmpty ? span.label : trimmed, start: start, stop: stop)
    var list = Preferences.bandList
    list.addAtTop(band)
    Preferences.bandList = list
    note = "Saved “\(band.name)” to the Band menu"
    saved = true
  }

  #if DEBUG
    /// Set Span on tinySA as if clicked (the demo): the view's own action.
    var pressSet: (() -> Void)?

    /// As if a band had been saved, without touching the band list (the demo).
    func pretendSaved(_ name: String) {
      note = "Saved “\(name)” to the Band menu"
      saved = true
    }
  #endif

  /// A name for the span: the band it is exactly, or its frequencies.
  var suggestedName: String {
    bands.first { abs($0.start - start) <= 1 && abs($0.stop - stop) <= 1 }?.name ?? span.label
  }
}

struct SpanPicker: View {
  @ObservedObject var model: SpanModel
  let done: (SpanModel.Action) -> Void
  @State private var name = ""
  @State private var startText = ""
  @State private var stopText = ""
  @State private var centreText = ""
  @State private var widthText = ""
  @State private var fieldProblem: String?
  /// The box being typed in, if any.
  @State private var editing: Field?
  /// The typing in a box set aside, not used, as it ends (the pointer moved the span meanwhile).
  @State private var discarding = false
  /// The span, and what the chart showed, as a box's drag began.
  @State private var scrubOrigin: SweepRange?
  @State private var scrubView: (low: Double, high: Double)?

  enum Field: Hashable { case start, stop, centre, width }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      header
      overview
      controls
      chart
      about
      widths
      fields
      buttons
    }
    .padding(20)
    .frame(minWidth: 880, alignment: .topLeading)  // the kinds of use in one row, 818 points, and the margins
    // A click on the window's background ends the typing in a box (and uses it).
    .background(Color.clear.contentShape(Rectangle()).onTapGesture { model.window?.makeFirstResponder(nil) })
    .onAppear {
      fill()
      #if DEBUG
        model.pressSet = { setSpan() }
      #endif
    }
    // After each change, the last one of a frame's too (`$start` would tell before it, the model still at the old span).
    .onReceive(model.spanChanged) { fill(except: editing) }
    .onReceive(model.pointerEdited) { stopTyping() }
    .sheet(isPresented: $model.naming) { nameSheet }
  }

  // MARK: Parts

  private var header: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("\(model.device.model): \(Frequency.short(model.device.low)) to \(Frequency.short(model.device.high))")
        .font(.headline)
      Text(
        "Drag the yellow handles to set the span, drag between them to move it, or click a band to choose it. The "
          + "handles snap to band edges. Hold ⌘ or ⌥ while dragging to place one anywhere.")
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  /// The whole range, with what it is and what the white box on it means.
  private var overview: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack {
        Text("Full range").fontWeight(.medium)
        Spacer(minLength: 12)
        Text("The white box marks the part shown in the chart below. Drag it, or click elsewhere on the bar.")
      }
      .font(.caption)
      .foregroundStyle(.secondary)
      SpanOverview(model: model)
    }
  }

  private var controls: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 10) {
        Text("Show").font(.callout).foregroundStyle(.secondary)
        Button("All") { model.showAll() }
          .help("Shows the full range in the chart")
        ForEach(model.stretches) { stretch in
          Button(stretch.name) { model.show(stretch.low, stretch.high) }
            .help(
              stretch.name.hasPrefix("Below")
                ? "Shows everything below \(Frequency.short(Int64(stretch.high))) in the chart"
                : "Shows \(stretch.name) in the chart")
        }
        Button("Zoom to Span") { model.zoomToSpan() }
          .help("Zooms the chart to the span, with some room on each side")
        Spacer(minLength: 8)
        ChoiceSegments(
          name: "Region", choices: SpanModel.Region.allCases.map { ($0, $0.name) }, selection: $model.region,
          tinted: true)  // the region chosen in the theme colour
        .frame(width: 210)
        .help("Shows the bands for the Americas, Europe or both, where the two differ")
      }
      .controlSize(.small)
      uses
    }
  }

  /// The chart, with what it shows and how to zoom it.
  private var chart: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack {
        Text("Chart: \(Frequency.short(SpanModel.figures(model.low, 3))) to \(Frequency.short(SpanModel.figures(model.high, 3)))")
          .fontWeight(.medium)
          .monospacedDigit()
        Spacer(minLength: 12)
        Text(
          "Pinch or scroll to zoom. Drag outside the span to pan. ← and → move a line, and I and O set the start and "
            + "stop at it.")
      }
      .font(.caption)
      .foregroundStyle(.secondary)
      SpanChart(model: model)
    }
  }

  /// The kinds of use, each in its colour: a click hides or shows its bands.
  private var uses: some View {
    HStack(spacing: 6) {
      ForEach(BandUse.allCases.filter { $0 != .other }, id: \.self) { use in
        let shown = !model.hidden.contains(use)
        Button {
          if shown { model.hidden.insert(use) } else { model.hidden.remove(use) }
        } label: {
          HStack(spacing: 4) {
            Image(SpanColors.icon(use), or: SpanColors.symbol(use), size: 13, weight: 1.25)
              .foregroundStyle(SpanColors.color(use))
              .frame(width: 14)
            Text(use.shortName).lineLimit(1)
          }
          .fixedSize()
          .padding(.horizontal, 7)
          .padding(.vertical, 2)
          .background(Capsule().fill(Color(nsColor: .controlBackgroundColor).opacity(shown ? 1 : 0.3)))
          .opacity(shown ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .font(.caption)
        .help(shown ? "Hides the \(use.name) bands" : "Shows the \(use.name) bands")
        .accessibilityLabel(use.name)
        .accessibilityValue(shown ? "Shown" : "Hidden")
      }
      Spacer(minLength: 0)
    }
  }

  /// The span chosen, the bands it covers, and the band under the pointer, with what uses it.
  private var about: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 6) {
        Text(model.span.label).font(.title3.weight(.semibold)).monospacedDigit()
        Text("· \(Frequency.format(model.stop - model.start)) wide").foregroundStyle(.secondary).monospacedDigit()
        if let note = model.note {
          Spacer(minLength: 12)
          Label { Text(note) } icon: { Image(.check, or: "checkmark.circle.fill", size: 14) }
            .foregroundStyle(Color(nsColor: .systemGreen))
        }
      }
      Text(covering)
        .foregroundStyle(.secondary)
        .lineLimit(2)
      Group {
        if let band = model.hovered {
          Text("\(band.name)").fontWeight(.semibold) + Text("  \(band.label)") + Text(regionText(band))
            + Text(band.uses.isEmpty ? "" : "\n\(band.uses)")
        } else {
          Text("Point at a band to see what it's for.").foregroundStyle(.secondary)
        }
      }
      .lineLimit(3)
      .fixedSize(horizontal: false, vertical: true)
      .frame(minHeight: 46, alignment: .topLeading)  // three lines, so the window keeps its height
    }
    .font(.callout)
  }

  private func regionText(_ band: ChartBand) -> String { band.region.isEmpty ? "" : "  ·  \(band.region)" }

  /// "In it: 915 MHz ISM, 33 cm amateur…", or none.
  private var covering: String {
    let inside = model.bands.filter { $0.start < model.stop && $0.stop > model.start }
      .sorted { ($0.stop - $0.start) > ($1.stop - $1.start) }
    guard !inside.isEmpty else { return "No bands in this span" }
    let names = inside.prefix(5).map(\.name)
    let more = inside.count > 5 ? ", and \(inside.count - 5) more" : ""
    return "In this span: " + names.joined(separator: ", ") + more
  }

  /// Widths to choose in one click, around the span's centre.
  private var widths: some View {
    HStack(spacing: 6) {
      Text("Width").font(.callout).foregroundStyle(.secondary)
      ForEach(model.widths, id: \.self) { width in
        let now = model.stop - model.start == width
        Button(Frequency.short(width)) { model.setWidth(width) }
          .buttonStyle(.bordered)
          // The span's width now, outlined in the span's yellow (a tint doesn't show on these buttons).
          .overlay(RoundedRectangle(cornerRadius: 5).stroke(TrimStrip.yellow, lineWidth: now ? 2 : 0))
          .help("Sets the span to \(Frequency.short(width)), keeping its center")
          .accessibilityValue(now ? "Current width" : "")
      }
      Text("around its center").font(.caption).foregroundStyle(.secondary)
      Spacer(minLength: 0)
    }
    .controlSize(.small)
  }

  private var fields: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text("Start")
        frequencyField($startText, .start)
        Text("Stop")
        frequencyField($stopText, .stop)
        Text("Center").padding(.leading, 10)
        frequencyField($centreText, .centre)
        Text("Width")
        frequencyField($widthText, .width)
      }
      // What's wrong with a box's text in the hint's place, so nothing moves as it comes and goes.
      Text(
        fieldProblem
          ?? "Drag a box left or right to change it (⇧ faster, ⌥ finer), or click it to type. A number alone is GHz under "
          + "10 (2.4) and MHz from 10 (915). Add kHz for kilohertz (100 kHz).")
        .font(.caption)
        .foregroundStyle(fieldProblem == nil ? Color.secondary : Color(nsColor: .systemRed))
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func frequencyField(_ text: Binding<String>, _ which: Field) -> some View {
    ScrubField(
      text: text,
      name: [Field.start: "Start", .stop: "Stop", .centre: "Center", .width: "Width"][which] ?? "",
      prompt: "915 MHz",
      help: "Drag left or right to change it, or click to type, for example 915 (MHz), 2.4 (GHz), 433.92 MHz or 100 kHz. "
        + "Press Return to apply.",
      editing: { on in
        if on {
          editing = which
        } else if editing == which {
          editing = nil
        }
      },
      commit: { returnPressed in
        if discarding {
          discarding = false
          fill()
          return true
        }
        return commit(which, quietly: !returnPressed)
      },
      submit: { setSpan() },
      revert: {
        fieldProblem = nil
        fill()
      },
      scrub: { dx, keys in
        guard let dx else {
          scrubOrigin = nil
          scrubView = nil
          return
        }
        if scrubOrigin == nil {
          scrubOrigin = model.span
          scrubView = (model.low, model.high)
        }
        if let origin = scrubOrigin, let view = scrubView {
          model.scrub(which, dx: dx, keys: keys, from: origin, view: view)
        }
      }
    )
    .frame(width: 142, height: 22)  // "3452.561728 MHz" whole; four of them and their names fit the narrowest window
  }

  private var buttons: some View {
    HStack(spacing: 10) {
      if model.purpose == .sweep {
        Button("Save as Band…") {
          guard typedIsUsable() else { return }
          model.window?.makeFirstResponder(nil)  // a box typed in and not used yet: used first, as Set does
          name = model.suggestedName
          model.naming = true
        }
        .help("Adds this span to the Band menu under a name you choose. The window stays open.")
      }
      if let cantSet = model.cantSet {
        Label { Text(cantSet) } icon: { Image(.warning, or: "exclamationmark.triangle.fill", size: 14) }
          .font(.callout)
          .foregroundStyle(Color(nsColor: .systemOrange))
          .lineLimit(2)
      } else if let setNote = model.setNote {
        Text(setNote)
          .font(.callout)
          .foregroundStyle(.secondary)
          .lineLimit(2)
      }
      Spacer(minLength: 12)
      // Once a band is saved the picker has done something: Close, not Cancel.
      Button(model.saved ? "Close" : "Cancel") { done(.cancel) }
        .keyboardShortcut(.cancelAction)
        .help(
          Shortcut.tip(
            .escape,
            model.saved
              ? "Closes the picker" : model.purpose == .sweep ? "Closes the picker without setting the span"
              : "Closes the picker without using the span"))
      Button(model.purpose == .sweep ? "Set Span on tinySA" : "Use Span") { setSpan() }
        .keyboardShortcut(.defaultAction)
        .modifier(ThemeTint())  // the default button in the theme colour, and no other: a tint on the window put
        // every bordered button's words in it, Cancel among them
        .modifier(DemoDefaultButton())
        .disabled(model.cantSet != nil)
        .help(
          Shortcut.tip(
            .returnKey,
            model.purpose == .sweep ? "Sets the tinySA to sweep \(model.span.label)" : "Uses this span for the band"))
    }
  }

  /// Set Span on tinySA (Use Span for a band's frequencies), once a box typed in and not used yet is used; not while
  /// it holds what isn't a frequency (said under the boxes, the box left as typed to put right).
  private func setSpan() {
    guard model.cantSet == nil, typedIsUsable() else { return }
    model.window?.makeFirstResponder(nil)
    done(.set(model.span))
  }

  /// Whether the box being typed in, if any, holds a frequency; if not, says so.
  private func typedIsUsable() -> Bool {
    let texts: [Field: String] = [.start: startText, .stop: stopText, .centre: centreText, .width: widthText]
    guard let field = editing, let text = texts[field], Frequency.parseTyped(text) == nil else { return true }
    fieldProblem = "“\(text)” isn't a frequency"
    return false
  }

  private var nameSheet: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Save \(model.span.label) as a band").font(.headline)
      Text("It's added at the top of the Band menu. To move or remove it, choose Band › Edit Band List.")
        .font(.callout)
        .foregroundStyle(.secondary)
      TextField("Name", text: $name)
        .textFieldStyle(.roundedBorder)
        .frame(width: 320)
        .onSubmit { saveNamed() }
      HStack {
        Spacer()
        Button("Cancel") { model.naming = false }
          .keyboardShortcut(.cancelAction)
        Button("Save") { saveNamed() }
          .keyboardShortcut(.defaultAction)
          .modifier(ThemeTint())
      }
    }
    .padding(20)
  }

  private func saveNamed() {
    model.save(as: name)
    model.naming = false
  }

  // MARK: Typing

  private func fill(except editing: Field? = nil) {
    let start = model.start
    let stop = model.stop
    if editing != .start { startText = Frequency.format(start) }
    if editing != .stop { stopText = Frequency.format(stop) }
    if editing != .centre { centreText = Frequency.format((start + stop) / 2) }
    if editing != .width { widthText = Frequency.format(stop - start) }
  }

  /// The pointer moved the span (a drag on the chart, a band, a width, a box dragged): the typing in a box, if any, is
  /// set aside, and every box shows the span as it is.
  private func stopTyping() {
    // A box with the keys (typed in or not: its text is the field editor's until it lets go).
    if let window = model.window, window.firstResponder is NSText {
      discarding = true
      window.makeFirstResponder(nil)
      discarding = false
    }
    editing = nil
    fieldProblem = nil
    fill()
  }

  /// The box typed in, used: its frequency (a width for Width), the other end or the width kept where that makes
  /// sense; a note when it isn't a frequency (false).
  @discardableResult
  private func commit(_ which: Field, quietly: Bool = false) -> Bool {
    let texts: [Field: String] = [.start: startText, .stop: stopText, .centre: centreText, .width: widthText]
    guard let text = texts[which] else { return true }
    guard let hertz = Frequency.parseTyped(text) else {
      fieldProblem = "“\(text)” isn't a frequency"
      if quietly { fill() }
      return false
    }
    fieldProblem = nil
    // As it was: nothing to do (and no rounding to move the other end).
    let shown: [Field: Int64] = [
      .start: model.start, .stop: model.stop, .centre: (model.start + model.stop) / 2, .width: model.stop - model.start,
    ]
    if let now = shown[which], text == Frequency.format(now) { return true }
    switch which {
    case .start: model.setSpan(hertz, max(model.stop, hertz + 1))
    case .stop: model.setSpan(min(model.start, hertz - 1), hertz)
    case .centre:
      // The width kept: moved along to stay in the analyzer's range, as a width button does.
      let wide = model.stop - model.start
      let from = min(max(hertz - wide / 2, model.device.low), model.device.high - wide)
      model.setSpan(from, from + wide)
    case .width:
      model.setWidth(hertz, pointer: false)
    }
    fill()
    return true
  }
}

/// The default button as it's drawn in front, for the demo's pictures (a window that can't be key draws it grey);
/// nothing otherwise.
struct DemoDefaultButton: ViewModifier {
  func body(content: Content) -> some View {
    #if DEBUG
      if SpanPickerWindow.demoInFront {
        content.buttonStyle(.borderedProminent)
      } else {
        content
      }
    #else
      content
    #endif
  }
}

/// The colours of the kinds of use, as the chart draws them.
enum SpanColors {
  static func color(_ use: BandUse) -> Color { Color(nsColor: nsColor(use)) }

  static func nsColor(_ use: BandUse) -> NSColor {
    switch use {
    case .broadcast: return NSColor(red: 0.95, green: 0.55, blue: 0.15, alpha: 1)
    case .aviation: return NSColor(red: 0.25, green: 0.75, blue: 0.9, alpha: 1)
    case .marine: return NSColor(red: 0.2, green: 0.45, blue: 0.95, alpha: 1)
    case .amateur: return NSColor(red: 0.65, green: 0.4, blue: 0.95, alpha: 1)
    case .ism: return NSColor(red: 0.3, green: 0.8, blue: 0.35, alpha: 1)
    case .cellular: return NSColor(red: 0.95, green: 0.3, blue: 0.3, alpha: 1)
    case .navigation: return NSColor(red: 0.3, green: 0.85, blue: 0.75, alpha: 1)
    case .wifi: return NSColor(red: 0.95, green: 0.4, blue: 0.7, alpha: 1)
    case .landMobile: return NSColor(red: 0.7, green: 0.55, blue: 0.4, alpha: 1)
    case .science: return NSColor(red: 0.55, green: 0.7, blue: 1, alpha: 1)
    case .other: return NSColor(white: 0.6, alpha: 1)
    }
  }

  /// The kind of use's symbol, on its chip and in its bands.
  static func symbol(_ use: BandUse) -> String {
    switch use {
    case .broadcast: return "dot.radiowaves.left.and.right"
    case .aviation: return "airplane"
    case .marine: return "ferry"
    case .amateur: return "antenna.radiowaves.left.and.right"
    case .ism: return "tag"
    case .cellular: return "cellularbars"
    case .navigation: return "location"
    case .wifi: return "wifi"
    case .landMobile: return "radio"
    case .science: return "cloud.sun"
    case .other: return "circle"
    }
  }

  /// The kind of use's line icon, for the app's own look.
  static func icon(_ use: BandUse) -> LineIcon {
    switch use {
    case .broadcast: return .broadcast
    case .aviation: return .airplane
    case .marine: return .ship
    case .amateur: return .band
    case .ism: return .tag
    case .cellular: return .cellular
    case .navigation: return .location
    case .wifi: return .wifi
    case .landMobile: return .handheld
    case .science: return .dish
    case .other: return .circle
    }
  }

  /// The kind of use's icon among words: the system's symbol, or the line icon set on the words' middle.
  @MainActor static func inText(_ use: BandUse) -> Text {
    ToolbarLook.glass
      ? Text(Image(systemName: symbol(use)))
      : Text(Image(icon(use), size: 11, weight: 1.25)).baselineOffset(-2)
  }

  /// Black words on the light colours, white on the dark.
  static func ink(_ use: BandUse) -> Color {
    let color = nsColor(use).usingColorSpace(.sRGB) ?? .gray
    let light = 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent
    return light > 0.55 ? .black : .white
  }
}

/// The analyzer's whole range above the chart: every band a thin stroke in its colour, the span in yellow, and the
/// part the chart shows outlined. A click there shows that part on the chart, a drag moves it along.
struct SpanOverview: View {
  @ObservedObject var model: SpanModel
  @State private var dragFrom: (low: Double, high: Double, x: Double)?

  var body: some View {
    GeometryReader { geometry in
      let width = geometry.size.width - 2 * TrimStrip.handle
      let scale = model.overall(width: width)
      Canvas { context, size in
        let inset = TrimStrip.handle
        context.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 4), with: .color(Color(white: 0.1)))
        for band in model.bands {
          let a = inset + scale.x(Double(band.start))
          let b = max(inset + scale.x(Double(band.stop)), a + 1.5)
          context.fill(Path(CGRect(x: a, y: 4, width: b - a, height: size.height - 8)), with: .color(SpanColors.color(band.use).opacity(0.8)))
        }
        let s = inset + scale.x(Double(model.start))
        let e = max(inset + scale.x(Double(model.stop)), s + 2)
        context.fill(Path(CGRect(x: s, y: size.height - 4, width: e - s, height: 4)), with: .color(TrimStrip.yellow))
        let v0 = inset + scale.x(model.low)
        let v1 = inset + scale.x(model.high)
        context.stroke(
          Path(roundedRect: CGRect(x: v0, y: 1, width: max(v1 - v0, 3), height: size.height - 2), cornerRadius: 3),
          with: .color(.white), lineWidth: 2)
      }
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { value in
            let x = Double(value.location.x - TrimStrip.handle)
            if dragFrom == nil {
              let v0 = scale.x(model.low)
              let v1 = scale.x(model.high)
              let inside = x >= v0 - 4 && x <= v1 + 4
              if !inside {
                // Elsewhere: the chart's width of range centred there.
                let ratio = model.high / model.low
                let middle = scale.hertz(x)
                model.show(middle / sqrt(ratio), middle * sqrt(ratio))
              }
              dragFrom = (model.low, model.high, x)
              return
            }
            guard let from = dragFrom else { return }
            let decades = (x - from.x) / width * log10(Double(model.device.high) / Double(model.device.low))
            let span = log10(from.high / from.low)
            var a = log10(from.low) + decades
            a = min(max(a, log10(Double(model.device.low))), log10(Double(model.device.high)) - span)
            model.show(pow(10, a), pow(10, a + span))
          }
          .onEnded { _ in dragFrom = nil }
      )
      .help("The tinySA's full range. Click to show that part in the chart below, or drag the white box.")
    }
    .frame(height: 26)
    .accessibilityLabel("Full range")
  }
}

/// The chart: the bands the chart shows, in lanes so overlapping ones stack, coloured by use and named where there's
/// room; the frequencies along the bottom; the span framed in yellow between two handles, the rest dimmed.
struct SpanChart: View {
  @ObservedObject var model: SpanModel
  @State private var drag: Drag?
  @State private var pinch: (low: Double, high: Double)?

  /// What a press moves; `done`, nothing more (a double click on a handle moved it to the chart's edge).
  private enum Part { case start, stop, span, pan, band, done }
  private struct Drag {
    var part: Part
    var origin: SweepRange
    var view: (low: Double, high: Double)
    var x: Double
    /// How far from its end a handle was grabbed: the end keeps that distance from the pointer, so it doesn't jump.
    var grab: Double = 0
    var moved = false
  }

  #if DEBUG
    /// Keys held, for the demo's drags (its events don't reach NSApp.currentEvent).
    static var demoKeys: NSEvent.ModifierFlags = []
  #endif

  static let lanes = 6
  static let laneHeight: CGFloat = 30
  static let ruler: CGFloat = 24
  static var bandsHeight: CGFloat { CGFloat(lanes) * laneHeight + 6 }
  static var height: CGFloat { bandsHeight + ruler }

  var body: some View {
    GeometryReader { geometry in
      let inset = TrimStrip.handle
      let width = geometry.size.width - 2 * inset
      let scale = model.scale(width: width)
      let bands = model.bands
      let lanes = ChartBand.lanes(bands, on: scale, lanes: Self.lanes)
      ZStack(alignment: .topLeading) {
        Canvas { context, size in
          draw(context, size: size, scale: scale, bands: bands, lanes: lanes)
        }
        frame(scale: scale)
      }
      .onAppear { model.chartFrame = geometry.frame(in: .global) }
      .onChange(of: geometry.frame(in: .global)) { model.chartFrame = $0 }
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { value in dragged(value, scale: scale, bands: bands, lanes: lanes) }
          .onEnded { value in ended(value, scale: scale, bands: bands, lanes: lanes) }
      )
      .simultaneousGesture(
        MagnificationGesture()
          .onChanged { factor in
            if pinch == nil { pinch = (model.low, model.high) }
            guard let pinch else { return }
            let middle = sqrt(pinch.low * pinch.high)
            let half = log10(pinch.high / pinch.low) / 2 / Double(max(factor, 0.05))
            model.show(middle / pow(10, half), middle * pow(10, half))
          }
          .onEnded { _ in pinch = nil }
      )
      .onContinuousHover { phase in
        switch phase {
        case .active(let point):
          model.hovered = band(at: point, scale: scale, bands: bands, lanes: lanes)
        case .ended:
          model.hovered = nil
        }
      }
    }
    .frame(height: Self.height)
    .help(
      "Drag a handle to move that end, or double-click it to move it to the chart's edge. Drag between the handles to "
        + "move the span, or click a band to choose it.")
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Span")
    .accessibilityValue(model.span.label)
  }

  // MARK: Drawing

  private func draw(
    _ context: GraphicsContext, size: CGSize, scale: FrequencyScale, bands: [ChartBand], lanes: [Int?]
  ) {
    let inset = TrimStrip.handle
    let area = CGRect(x: inset, y: 0, width: size.width - 2 * inset, height: Self.bandsHeight)
    context.fill(Path(roundedRect: area, cornerRadius: 4), with: .color(Color(white: 0.09)))
    // The grid: a line at each tick.
    let ticks = scale.ticks()
    for tick in ticks {
      let x = inset + tick.x
      context.stroke(
        Path { path in
          path.move(to: CGPoint(x: x, y: 2))
          path.addLine(to: CGPoint(x: x, y: Self.bandsHeight + 4))
        }, with: .color(.white.opacity(0.12)), lineWidth: 1)
      let label = context.resolve(
        Text(Frequency.short(Int64(tick.hertz.rounded()))).font(.caption2).foregroundColor(.secondary))
      let half = label.measure(in: CGSize(width: 200, height: 20)).width / 2
      let at = min(max(x, half + 2), size.width - half - 2)  // the edges' labels kept whole
      context.draw(label, at: CGPoint(x: at, y: Self.bandsHeight + 14), anchor: .center)
    }
    // The bands, in their lanes.
    for (i, band) in bands.enumerated() {
      guard let lane = lanes[i] else { continue }
      let a = inset + scale.x(Double(band.start))
      let b = max(inset + scale.x(Double(band.stop)), a + 3)
      let left = max(a, inset)
      let right = min(b, inset + area.width)
      guard right > left else { continue }
      let rect = CGRect(x: left, y: 4 + CGFloat(lane) * Self.laneHeight, width: right - left, height: Self.laneHeight - 4)
      let hovered = model.hovered == band
      context.fill(
        Path(roundedRect: rect, cornerRadius: 4), with: .color(SpanColors.color(band.use).opacity(hovered ? 1 : 0.82)))
      if hovered {
        context.stroke(Path(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: 4), with: .color(.white), lineWidth: 2)
      }
      // Its symbol and the longest of its names that fits, else its symbol alone.
      let ink = SpanColors.ink(band.use)
      let fitting = band.names.lazy.map { name in
        context.resolve(
          (SpanColors.inText(band.use) + Text(" " + name))
            .font(.caption.weight(.medium)).foregroundColor(ink))
      }.first { $0.measure(in: CGSize(width: 1000, height: 30)).width + 8 <= rect.width }
      let symbol = context.resolve(
        SpanColors.inText(band.use).font(.caption).foregroundColor(ink))
      if let fitting {
        context.draw(fitting, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
      } else if symbol.measure(in: CGSize(width: 100, height: 30)).width + 6 <= rect.width {
        context.draw(symbol, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
      }
    }
    // Beyond what the analyzer sweeps.
    let floor = inset + scale.x(Double(model.device.low))
    let ceiling = inset + scale.x(Double(model.device.high))
    if floor > inset {
      context.fill(Path(CGRect(x: inset, y: 0, width: floor - inset, height: Self.bandsHeight)), with: .color(.gray.opacity(0.35)))
    }
    if ceiling < inset + area.width {
      context.fill(
        Path(CGRect(x: ceiling, y: 0, width: inset + area.width - ceiling, height: Self.bandsHeight)),
        with: .color(.gray.opacity(0.35)))
    }
  }

  /// The span: the rest dimmed, the span framed in yellow, a handle at each end, as the GIF editor's.
  private func frame(scale: FrequencyScale) -> some View {
    let inset = TrimStrip.handle
    let full = scale.width
    let start = inset + min(max(scale.x(Double(model.start)), -inset), full + inset)
    let stop = inset + min(max(scale.x(Double(model.stop)), -inset), full + inset)
    let height = Self.bandsHeight
    let shade = Color.black.opacity(0.55)
    return ZStack(alignment: .topLeading) {
      shade
        .frame(width: max(start - inset, 0), height: height)
        .offset(x: inset)
      shade
        .frame(width: max(full + inset - stop, 0), height: height)
        .offset(x: stop)
      TrimStrip.yellow
        .frame(width: max(stop - start, 0), height: TrimStrip.border)
        .offset(x: start)
      TrimStrip.yellow
        .frame(width: max(stop - start, 0), height: TrimStrip.border)
        .offset(x: start, y: height - TrimStrip.border)
      handle(leading: true)
        .offset(x: start - inset)
      handle(leading: false)
        .offset(x: stop)
      snapped(model.startSnap.edge, at: start, leading: true)
      snapped(model.stopSnap.edge, at: stop, leading: false)
      if let cursor = model.cursor {
        let x = inset + scale.x(Double(cursor))
        if x >= inset - 1, x <= full + inset + 1 {
          Color.white
            .frame(width: 2, height: height)
            .offset(x: x - 1)
          Text(Frequency.format(cursor))
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.black)
            .padding(.horizontal, 3)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 2))
            .fixedSize()
            .offset(x: x > full / 2 ? x - 4 - 80 : x + 4, y: 2)
        }
      }
    }
    .allowsHitTesting(false)
  }

  private func handle(leading: Bool) -> some View {
    HandleShape(leading: leading)
      .fill(TrimStrip.yellow)
      .overlay {
        Image(leading ? .chevronLeft : .chevronRight, or: leading ? "chevron.compact.left" : "chevron.compact.right",
          size: 22, weight: 2.25)
          .font(.system(size: 15, weight: .bold))
          .foregroundStyle(.black.opacity(0.75))
      }
      .frame(width: TrimStrip.handle, height: Self.bandsHeight)
  }

  /// Over a handle snapped to a band's edge: that edge's frequency, in yellow, so the snap is seen.
  @ViewBuilder private func snapped(_ edge: Int64?, at x: CGFloat, leading: Bool) -> some View {
    if let edge {
      Text(Frequency.format(edge))
        .font(.caption2.weight(.semibold))
        .monospacedDigit()
        .padding(.horizontal, 4)
        .padding(.vertical, 1)
        .background(RoundedRectangle(cornerRadius: 3).fill(TrimStrip.yellow))
        .foregroundStyle(.black)
        .fixedSize()
        .offset(x: leading ? x - 4 : x - 60, y: -18)
    }
  }

  // MARK: Pointing and dragging

  /// The band under `point`, in its lane.
  private func band(at point: CGPoint, scale: FrequencyScale, bands: [ChartBand], lanes: [Int?]) -> ChartBand? {
    let inset = TrimStrip.handle
    let lane = Int((point.y - 4) / Self.laneHeight)
    guard point.y >= 4, lane >= 0, lane < Self.lanes else { return nil }
    let x = Double(point.x - inset)
    for (i, band) in bands.enumerated() where lanes[i] == lane {
      let a = scale.x(Double(band.start))
      let b = max(scale.x(Double(band.stop)), a + 3)
      if x >= a - 1, x <= b + 1 { return band }
    }
    return nil
  }

  /// Every edge of a band shown: where a dragged end snaps.
  private func edges(_ bands: [ChartBand]) -> [Int64] {
    Array(Set(bands.flatMap { [$0.start, $0.stop] }))
  }

  private func dragged(_ value: DragGesture.Value, scale: FrequencyScale, bands: [ChartBand], lanes: [Int?]) {
    let inset = TrimStrip.handle
    let x = Double(value.location.x - inset)
    if drag == nil {
      let down = Double(value.startLocation.x - inset)
      let start = scale.x(Double(model.start))
      let stop = scale.x(Double(model.stop))
      let part: Part
      if down >= start - Double(inset) - 4, down <= start + 4 {
        part = .start
      } else if down >= stop - 4, down <= stop + Double(inset) + 4 {
        part = .stop
      } else if down > start, down < stop {
        part = .span
      } else if band(at: value.startLocation, scale: scale, bands: bands, lanes: lanes) != nil {
        part = .band
      } else {
        part = .pan
      }
      let grab = part == .start ? down - start : part == .stop ? down - stop : 0
      drag = Drag(part: part, origin: model.span, view: (model.low, model.high), x: down, grab: grab)
      model.note = nil
      if part != .pan { model.pointerMoved() }  // typing in a box set aside: the pointer has the span now
      if model.pressed(part == .start ? .start : part == .stop ? .stop : nil, at: value.time) {
        drag?.part = .done
        return
      }
    }
    guard var current = drag else { return }
    if abs(x - current.x) > 2 { current.moved = true }
    drag = current
    // ⌘ (as in Keynote and Pages), ⌥ or Control (as in Adobe's apps) held: no snapping, the end goes where it's dragged.
    var keys = NSEvent.modifierFlags.union(NSApp.currentEvent?.modifierFlags ?? [])
    #if DEBUG
      keys.formUnion(Self.demoKeys)
    #endif
    let free = !keys.intersection([.command, .option, .control]).isEmpty
    let end = x - current.grab
    switch current.part {
    case .start:
      if free { model.startSnap.release() }
      let hertz = free ? scale.rounded(scale.hertz(end)) : model.startSnap.place(end, edges: edges(bands), on: scale)
      model.setStart(hertz)
    case .stop:
      if free { model.stopSnap.release() }
      let hertz = free ? scale.rounded(scale.hertz(end)) : model.stopSnap.place(end, edges: edges(bands), on: scale)
      model.setStop(hertz)
    case .span:
      guard current.moved else { return }
      let factor = scale.hertz(x) / scale.hertz(current.x)
      model.move(by: factor, from: current.origin)
    case .done:
      break
    case .pan, .band:
      guard current.moved else { return }
      let decades = -(x - current.x) / scale.width * log10(current.view.high / current.view.low)
      let width = log10(current.view.high / current.view.low)
      var a = log10(current.view.low) + decades
      a = min(max(a, log10(Double(model.device.low))), log10(Double(model.device.high)) - width)
      model.show(pow(10, a), pow(10, a + width))
    }
  }

  private func ended(_ value: DragGesture.Value, scale: FrequencyScale, bands: [ChartBand], lanes: [Int?]) {
    defer {
      drag = nil
      model.startSnap.release()
      model.stopSnap.release()
    }
    // A click on a band (not dragged): that band, whole.
    guard let current = drag, !current.moved, current.part == .band || current.part == .span else { return }
    if let band = band(at: value.startLocation, scale: scale, bands: bands, lanes: lanes) {
      model.setSpan(band.start, band.stop)
      model.pointerMoved()
    }
  }
}

/// The picker's window: Return and Escape go to a box being typed in (Return uses what's typed and stays, Escape puts
/// the box back) before its buttons take them as Set and Cancel, whichever way AppKit offers keys first.
final class PickerWindow: ThemedWindow {
  /// The chart's keys (← →, I and O), unless a box is being typed in: whether the chart took the key.
  var chartKey: ((NSEvent) -> Bool)?

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, !(firstResponder is NSTextView), let chartKey, chartKey(event) { return }
    super.sendEvent(event)
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let keys = event.modifierFlags.intersection([.command, .control, .option, .shift])  // Caps Lock and fn aside
    let returnOrEscape = [36, 76, 53].contains(event.keyCode)  // Return, Enter, Escape
    // Not while an input method composes text: its Return confirms what's composed, its Escape drops it.
    if keys.isEmpty, returnOrEscape, let editor = firstResponder as? NSTextView, editor.isFieldEditor,
      !editor.hasMarkedText()
    {
      editor.doCommand(by: event.keyCode == 53 ? #selector(NSResponder.cancelOperation(_:)) : #selector(NSResponder.insertNewline(_:)))
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
}

/// The span picker's window: one at a time, over the app's window.
@MainActor
final class SpanPickerWindow: NSObject, NSWindowDelegate {
  private static var current: SpanPickerWindow?
  #if DEBUG
    /// The picker open, for the demo.
    static var shown: SpanPickerWindow? { current }
    /// The demo pictures the picker as in front.
    static var demoInFront = false

    /// Set, as if pressed (the live check).
    func choose() { finish(.set(model.span)) }

    /// Set Span on tinySA as if clicked, through the view's own action (the demo).
    static func pressSet() { current?.model.pressSet?() }
  #endif
  let window: NSWindow
  let model: SpanModel
  private let done: (SweepRange?) -> Void
  /// The scroll wheel watched while the picker is open: over the chart it zooms or moves along.
  private var scrollWatch: Any?

  /// Opens the picker over `parent` for `device`, at `span`; `done` gets the span chosen with Set (nil for Cancel).
  /// `setNote` says what Set does (borrowing the analyzer from the program that feeds its pictures).
  static func show(
    over parent: NSWindow?, device: AnalyzerRange, span: SweepRange?, cantSet: String?, setNote: String? = nil,
    purpose: SpanModel.Purpose = .sweep, done: @escaping (SweepRange?) -> Void
  ) {
    current?.window.close()
    let picker = SpanPickerWindow(
      device: device, span: span, cantSet: cantSet, setNote: setNote, purpose: purpose, done: done)
    current = picker
    picker.show(over: parent)
  }

  private init(
    device: AnalyzerRange, span: SweepRange?, cantSet: String?, setNote: String?, purpose: SpanModel.Purpose,
    done: @escaping (SweepRange?) -> Void
  ) {
    model = SpanModel(device: device, span: span, cantSet: cantSet, setNote: setNote, purpose: purpose)
    self.done = done
    let box = Box()
    #if DEBUG
      // The demo's pictures as in front (its window can't be, behind a locked screen or another app).
      let picker = SpanPicker(model: model) { action in box.finish?(action) }
      let host: NSViewController =
        Self.demoInFront
        ? NSHostingController(rootView: AnyView(picker.environment(\.controlActiveState, .key)))
        : NSHostingController(rootView: AnyView(picker))
    #else
      let host = NSHostingController(rootView: SpanPicker(model: model) { action in box.finish?(action) })
    #endif
    let pickerWindow = PickerWindow(contentViewController: host)
    pickerWindow.chartKey = { [weak model] event in model?.chartKey(event) ?? false }
    window = pickerWindow
    window.styleMask = [.titled, .closable, .resizable]
    if case .choose(let name) = purpose {
      window.title = "Frequencies for “\(name)”"
    } else {
      window.title = "Custom Span"
    }
    window.isReleasedWhenClosed = false
    window.tabbingMode = .disallowed
    window.collectionBehavior.insert(.fullScreenAuxiliary)
    super.init()
    window.delegate = self
    model.window = window
    box.finish = { [weak self] action in self?.finish(action) }
  }

  /// Holds the picker's way back to its window, set once the window is made.
  private final class Box {
    var finish: ((SpanModel.Action) -> Void)?
  }

  private func show(over parent: NSWindow?) {
    window.setContentSize(NSSize(width: 980, height: 640))
    if let parent {
      let frame = window.frame
      window.setFrameOrigin(NSPoint(x: parent.frame.midX - frame.width / 2, y: parent.frame.midY - frame.height / 2))
    } else {
      window.center()
    }
    #if DEBUG
      if !Showcase.spanAsked { window.makeKeyAndOrderFront(nil) }  // the README's picture: drawn, never shown
    #else
      window.makeKeyAndOrderFront(nil)
    #endif
    // No box takes the keys as it opens: the handles and the chart come first, and a click on a box types in it.
    DispatchQueue.main.async { [weak window] in window?.makeFirstResponder(nil) }
    scrollWatch = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
      guard let self, event.window === self.window, let content = self.window.contentView else { return event }
      // The chart's frame is from the window's top left; the event's point from its bottom left. Pushed away is
      // zooming in, whichever way the Mac's natural scrolling turns the numbers.
      let inside = content.convert(event.locationInWindow, from: nil)
      let point = CGPoint(x: inside.x, y: content.isFlipped ? inside.y : content.bounds.height - inside.y)
      let dy = Double(event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY)
      let used = self.scroll(
        at: point, dx: Double(event.scrollingDeltaX), dy: dy, lines: !event.hasPreciseScrollingDeltas)
      return used ? nil : event
    }
  }

  /// The scroll wheel at `point` (from the window's top left): over the chart it zooms or moves along. True when it
  /// was over the chart.
  func scroll(at point: CGPoint, dx: Double, dy: Double, lines: Bool) -> Bool {
    let chart = model.chartFrame
    guard chart.contains(point) else { return false }
    model.scrolled(
      dx: dx, dy: dy, lines: lines, at: Double(point.x - chart.minX - TrimStrip.handle),
      width: Double(chart.width - 2 * TrimStrip.handle))
    return true
  }

  private func finish(_ action: SpanModel.Action) {
    switch action {
    case .set(let span): done(span)
    case .cancel: done(nil)
    }
    window.close()
  }

  /// A sheet gone (the band's name, by its buttons or ended by a quit): SwiftUI's state as it is.
  func windowDidEndSheet(_ notification: Notification) {
    model.naming = false
  }

  func windowWillClose(_ notification: Notification) {
    if let scrollWatch { NSEvent.removeMonitor(scrollWatch) }
    scrollWatch = nil
    if Self.current === self { Self.current = nil }
  }
}
