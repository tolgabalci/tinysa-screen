import AppKit
import SwiftUI
import TinySAKit

/// The peaks beside the screen: every peak the hold has had since the app started, a row each, by time (newest at the
/// bottom), by frequency (lowest at the top) or by level (strongest at the top).
@MainActor
final class PeakList: ObservableObject {
  /// Where the rows come from: the app's peak hold, or the tinySA's markers the app places.
  enum Source { case peaks, markers }

  @Published private(set) var log = PeakLog()
  /// The tinySA's markers as the app placed them, a row a marker on a signal.
  @Published private(set) var markerLog = PeakLog()
  @Published var source = Source.peaks
  /// Its first column numbers the rows, as the box's and the markers' numbers: with Labels, which have none, it's left
  /// out, and a custom label's time is filled in the labels' colour instead.
  @Published var numbered = true
  /// How the rows are ordered, kept in the settings.
  @Published var order = Preferences.peakListOrder {
    didSet { Preferences.peakListOrder = order }
  }
  /// The peaks' times on a 24-hour clock (Settings).
  @Published var hours24 = Preferences.peakTimes24
  /// The text's size (View › Larger Text and Smaller Text, Settings): every part of the list scales with it.
  @Published var textSize = Preferences.sideListTextSize
  /// The row the pointer is over, for its peak to be ringed on the screen; nil when it's over none.
  var onHover: (PeakLog.Entry?) -> Void = { _ in }
  /// Save: the list as a CSV file.
  var onSave: () -> Void = {}
  /// Save Rows as CSV: some of the rows as a CSV file, as Save writes the list.
  var onSaveRows: ([PeakLog.Entry]) -> Void = { _ in }
  /// The peak hold paused (its Pause and Play, Peaks › Pause Peaks), and whether it can be: with the app's peaks.
  @Published var paused = false
  @Published var canPause = true
  var onPause: () -> Void = {}

  /// The rows shown: the peaks', or the markers'.
  var shown: PeakLog { source == .markers ? markerLog : log }

  func update(_ state: PeakHold.State?) {
    var log = self.log
    if log.update(with: state) { self.log = log }
  }

  /// The tinySA's markers as the app has them now (nil: none placed), the span's hertz between points.
  func updateMarkers(_ readings: [PeakLog.MarkerReading]?, step: Double) {
    var log = markerLog
    if log.update(markers: readings, step: step, near: Int64(max(step, 1) * 3)) { markerLog = log }
  }

  /// Clear Peaks: every row of both lists out, the list starting again from scratch.
  func clear() {
    log.clear()
    markerLog.clear()
    highlighted = []
  }

  // MARK: Copying

  /// The rows highlighted by a drag, by id, a run of them in the shown order: none unless dragged over. While there
  /// are some, the list doesn't follow new rows.
  @Published var highlighted: [Int] = []
  /// The rows just copied, flashing a moment.
  @Published var flashing: Set<Int> = []
  /// The AppKit scroll view under the rows (`BottomPin`), for a drag past the list's edge to scroll it.
  weak var scrollView: NSScrollView?

  /// The rows a copy from `entry`'s menu takes: every highlighted row, in the shown order, when it's one of them; else
  /// `entry` alone.
  func rowsToCopy(from entry: PeakLog.Entry) -> [PeakLog.Entry] {
    guard highlighted.contains(entry.id) else { return [entry] }
    let order = shown.entries(in: self.order)
    return order.filter { highlighted.contains($0.id) }
  }

  /// The columns shown, as the header names them: the number's only when it's shown, the level's in its unit.
  var columnNames: [String] { (numbered ? ["#"] : []) + ["Time", "MHz", shown.unit] }

  /// Rows as the list shows them, a line each, the columns tab-separated so they paste into a spreadsheet as columns:
  /// the number when it's shown, the time, the megahertz and the level as shown, but with a plain minus (−52 shows,
  /// -52 pastes as a number). `header`: the columns' names first.
  func text(_ entries: [PeakLog.Entry], header: Bool) -> String {
    let lines = entries.map { entry in
      ((numbered ? ["\(entry.number)"] : []) + [
        Self.plainSpaces(PeakHold.clock(entry.time, hours24: hours24)), entry.megahertz,
        entry.dBm.replacingOccurrences(of: "\u{2212}", with: "-"),
      ]).joined(separator: "\t")
    }
    return ((header ? [columnNames.joined(separator: "\t")] : []) + lines).joined(separator: "\n")
  }

  /// `text` with plain spaces for the narrow no-break space the Mac's time format puts before AM and PM (and any other
  /// no-break space), which a spreadsheet may not read as part of a time. The list shows it as it is.
  nonisolated static func plainSpaces(_ text: String) -> String {
    text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
  }

  /// The header's Save: the highlighted rows alone while there are some (read before the highlight goes, which it does
  /// after), else the whole list.
  func save() {
    guard !highlighted.isEmpty else { return onSave() }
    let rows = shown.entries(in: order).filter { highlighted.contains($0.id) }
    highlighted = []
    onSaveRows(rows)
  }

  /// Save's words: "Save", or "Save 3 Rows" while rows are highlighted, so a part isn't saved by surprise.
  nonisolated static func saveTitle(highlighted count: Int) -> String {
    count == 0 ? "Save" : count == 1 ? "Save 1 Row" : "Save \(count) Rows"
  }

  /// A file name's hint of how many rows it has: "1 row", "3 rows".
  nonisolated static func rowsLabel(_ count: Int) -> String { count == 1 ? "1 row" : "\(count) rows" }

  /// The rows' frequencies alone, as shown, a line each: plain numbers (915.20), the megahertz understood.
  func frequencies(_ entries: [PeakLog.Entry]) -> String { entries.map(\.megahertz).joined(separator: "\n") }

  /// `text` on the pasteboard, its rows flashing a moment, and the highlight gone.
  func copy(_ text: String, rows: [PeakLog.Entry]) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    highlighted = []
    flashing = Set(rows.map(\.id))
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.flashing = [] }
  }

  /// A label added by hand taken away (a ⌘-click on it): its row goes at the next update (`PeakLog.dismiss`).
  func dismiss(near column: Int) { log.dismiss(near: column) }
}

/// The list as the window shows it, at the screen's right: its title and Save at its top, then Peak hold time, Number
/// of peaks and the order (by time, the oldest at the top and the newest at the bottom; by frequency, the lowest at the
/// top; or by level, the strongest at the top), then a row a peak, its number (on the screen too, left out with
/// Labels), when its level came in, its frequency to as many decimals as the graph resolves, and its level; a peak no
/// longer held greyed. By time it follows the newest row as they come, unless the pointer is over it (so a row being
/// read doesn't move away); by frequency and by level it stays where it is. Choosing time or level scrolls to where it
/// starts: the newest row at the bottom, or the strongest at the top. Choosing frequency leaves the scroll where it is
/// (`scroll`). A list at its bottom stays there as the window or the text changes size. The pointer over a held peak's
/// row rings the peak on the screen. Every part scales with the text size (`SideListTextSize`).
struct PeakListView: View {
  @ObservedObject var list: PeakList
  @State private var pointerOver = false
  @State private var hovered: Int?
  @AppStorage(Preferences.Key.peakWindow, store: Preferences.defaults) private var peakWindow = 60
  @AppStorage(Preferences.Key.peakCount, store: Preferences.defaults) private var peakCount = 5

  /// Small's width, as up to 1.7.
  static let width: CGFloat = 300
  private static let columns: [CGFloat] = [24, 96, 82, 48]

  /// The list's width at a text size: Small's, scaled.
  static func width(_ size: SideListTextSize) -> CGFloat { (width * size.scale).rounded() }

  private var s: CGFloat { list.textSize.scale }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
      Divider()
      columnHeads
      Divider()
      rows
    }
    .frame(width: Self.width(list.textSize))
    .background(Color(nsColor: .windowBackgroundColor))
  }

  /// The title and Save, then the settings and the order. (Drawn in a window never shown for pictures, as the popups
  /// are AppKit's.)
  var header: some View {
    VStack(alignment: .leading, spacing: 6 * s) {
      titleLine
      orderLine
    }
    .padding(10 * s)
  }

  private var titleLine: some View {
    HStack(alignment: .center, spacing: 8 * s) {
      Text(list.source == .markers ? "tinySA Markers" : "Peaks").font(.system(size: 13 * s, weight: .bold))
        .lineLimit(1)
      if list.paused {
        Text("Paused")
          .font(.system(size: 11 * s, weight: .semibold))
          .foregroundStyle(.black)
          .padding(.horizontal, 5 * s)
          .padding(.vertical, 1 * s)
          .background(Color.orange, in: RoundedRectangle(cornerRadius: 4 * s))
      }
      Spacer()
      Button {
        list.save()
      } label: {
        Label(PeakList.saveTitle(highlighted: list.highlighted.count), systemImage: "square.and.arrow.down")
          .font(.system(size: 12 * s))
          .lineLimit(1)
      }
      .controlSize(list.textSize == .large ? .large : .regular)
      .fixedSize()
      .disabled(list.shown.entries.isEmpty)
      .help(
        (list.highlighted.isEmpty
          ? "Saves the list as a CSV file, in the order shown, "
          : "Saves the \(list.highlighted.count) highlighted rows alone as a CSV file, in the order shown, ")
          + "to the folder where GIFs are saved. Columns: number, date and time, MHz, \(list.shown.unit).")
    }
  }

  /// Peak hold time and Number of peaks, and the order, on one line where they fit, else the order on a line of its
  /// own. (Drawn by SwiftUI alone, like the column heads and the rows, so a test can picture the order without a
  /// window.)
  var orderLine: some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .center, spacing: 6 * s) {
        settings
        Spacer(minLength: 4 * s)
        orderButtons
      }
      VStack(alignment: .leading, spacing: 6 * s) {
        settings
        HStack {
          Spacer()
          orderButtons
        }
      }
    }
  }

  /// Peak hold time and Number of peaks, the same settings as Settings' and the View menu's. With tinySA Markers, the
  /// markers' number, 8 at most.
  private var settings: some View {
    let most = list.source == .markers ? AnalyzerMarkers.count : PeakHold.mostPeaks
    let count = min(peakCount, most)
    return HStack(spacing: 4 * s) {
      if list.canPause { pauseButton }
      HeaderPopup(
        title: SettingsView.holding(peakWindow), scale: s,
        help: "Peak hold time: how long a peak stays after its level was last reached",
        choices: Self.holdChoices,
        chosen: peakWindow
      ) { peakWindow = $0 }
      HeaderPopup(
        title: list.source == .markers ? "\(count) markers" : "\(count) peaks", scale: s,
        help: list.source == .markers
          ? "Number of peaks: how many of the tinySA's markers mark the highest peaks, up to 8"
          : "Number of peaks: how many of the highest peaks get labels",
        choices: Self.countChoices(markers: list.source == .markers),
        chosen: count
      ) { peakCount = $0 }
    }
  }

  /// Pause, then Play: the peak hold as it is, or going on.
  private var pauseButton: some View {
    HeaderButton(
      symbol: list.paused ? "play.fill" : "pause.fill", scale: s,
      help: (list.paused ? "Resume Peaks" : "Pause Peaks") + " (\(Shortcut.pausePeaks.text))\n" + AppDelegate.pauseTip,
      action: list.onPause
    )
    .accessibilityLabel(list.paused ? "Resume Peaks" : "Pause Peaks")
  }

  /// Peak hold time's choices, as Settings and View › Hold Peaks For have them.
  static var holdChoices: [(Int, String)] { Preferences.peakWindows.map { ($0, SettingsView.holding($0)) } }

  /// Number of peaks' choices, as Settings has them; with tinySA Markers, 1 to 8.
  static func countChoices(markers: Bool) -> [(Int, String)] {
    Array((markers ? 1 : 0)...(markers ? AnalyzerMarkers.count : PeakHold.mostPeaks)).map { ($0, "\($0)") }
  }

  var columnHeads: some View {
    row(["#", "Time", "MHz", list.shown.unit])
      .font(.system(size: 12 * s, weight: .semibold))
      .foregroundStyle(.secondary)
      .padding(.vertical, 5 * s)
  }

  /// The three orders as small buttons side by side, the chosen one lit, in the columns' order: a clock (by time), MHz
  /// (by frequency) and dBm (by level).
  private var orderButtons: some View {
    HStack(spacing: 2 * s) {
      orderButton(.time, help: "Sorts by time, oldest at the top.") {
        Image(systemName: "clock")
      }
      orderButton(.frequency, help: "Sorts by frequency, lowest at the top.") {
        Text("MHz")
      }
      orderButton(.level, help: "Sorts by level, strongest at the top.") {
        Text(list.shown.unit)
      }
    }
    .padding(2 * s)
    .background(RoundedRectangle(cornerRadius: 6 * s).fill(Color.primary.opacity(0.06)))
    .fixedSize()
  }

  private func orderButton<Face: View>(
    _ order: PeakLog.Order, help: String, @ViewBuilder face: () -> Face
  ) -> some View {
    let chosen = list.order == order
    return Button {
      list.order = order
    } label: {
      face()
        .font(.system(size: 11 * s, weight: .semibold))
        .frame(minWidth: 26 * s, minHeight: 18 * s)
        .padding(.horizontal, 3 * s)
        .foregroundStyle(chosen ? Color.primary : Color.secondary)
        .background(RoundedRectangle(cornerRadius: 4 * s).fill(chosen ? Color.accentColor.opacity(0.3) : Color.clear))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(help)
    .accessibilityLabel(Self.sortName(order))
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }

  /// A row a peak, in the list's order.
  var rowsInOrder: some View {
    LazyVStack(alignment: .leading, spacing: 0) {
      ForEach(list.shown.entries(in: list.order)) { entry in
        peakRow(entry).id(entry.id)
      }
    }
    .padding(.vertical, Self.rowsPadding * s)
    .coordinateSpace(name: Self.rowsSpace)
    // Pressed on a row and dragged up or down: the rows from there highlighted, the list scrolled past its edges.
    .gesture(
      DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.rowsSpace))
        .onChanged { drag in highlight(from: drag.startLocation.y, to: drag.location.y) }
        .onEnded { _ in stopEdgeScroll() })
    // A click: the highlight gone (a row does nothing else on a click).
    .simultaneousGesture(TapGesture().onEnded { list.highlighted = [] })
  }

  private static let rowsSpace = "side list rows content"
  private static let rowsPadding: CGFloat = 2

  /// A row's height: every row is one line of the same font.
  private var rowHeight: CGFloat { (14 * s * 1.2).rounded() + 6 * s }

  /// The row at `y` in the rows' own space, kept to the first and the last.
  private func rowIndex(at y: CGFloat, count: Int) -> Int {
    min(max(Int(((y - Self.rowsPadding * s) / rowHeight).rounded(.down)), 0), max(count - 1, 0))
  }

  /// The rows from the one at `from` to the one at `to` highlighted; past the list's top or bottom, it scrolls.
  private func highlight(from: CGFloat, to: CGFloat) {
    let rows = list.shown.entries(in: list.order)
    guard !rows.isEmpty else { return }
    let (a, b) = (rowIndex(at: from, count: rows.count), rowIndex(at: to, count: rows.count))
    let run = rows[min(a, b)...max(a, b)].map(\.id)
    if list.highlighted != run { list.highlighted = run }
    edgeScroll(at: to, from: from)
  }

  @State private var edgeTimer: Timer?

  /// Dragged past what shows: scrolled a row at a time while it stays there, the highlight following.
  private func edgeScroll(at y: CGFloat, from start: CGFloat) {
    guard let scroll = list.scrollView, let document = scroll.documentView else { return }
    let shown = scroll.documentVisibleRect
    let (top, bottom) = document.isFlipped ? (shown.minY, shown.maxY) : (document.frame.height - shown.maxY, document.frame.height - shown.minY)
    let step: CGFloat = y < top ? -rowHeight : y > bottom ? rowHeight : 0
    edgeTimer?.invalidate()
    edgeTimer = nil
    guard step != 0 else { return }
    let list = list
    let height = rowHeight
    let pad = Self.rowsPadding * s
    var reach = y
    edgeTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
      MainActor.assumeIsolated {
        let clip = scroll.contentView
        let most = max(0, document.frame.height - clip.bounds.height)
        let moved = document.isFlipped ? clip.bounds.origin.y + step : clip.bounds.origin.y - step
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: min(max(moved, 0), most)))
        scroll.reflectScrolledClipView(clip)
        reach += step
        let rows = list.shown.entries(in: list.order)
        guard !rows.isEmpty else { return }
        let index = { (y: CGFloat) in min(max(Int(((y - pad) / height).rounded(.down)), 0), rows.count - 1) }
        let (a, b) = (index(start), index(reach))
        list.highlighted = rows[min(a, b)...max(a, b)].map(\.id)
      }
    }
  }

  private func stopEdgeScroll() {
    edgeTimer?.invalidate()
    edgeTimer = nil
  }

  @ViewBuilder private var rows: some View {
    if list.shown.entries.isEmpty {
      Text(list.source == .markers ? "No markers" : "No peaks")
        .font(.system(size: 13 * s))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    } else {
      scrolledRows
    }
  }

  private var scrolledRows: some View {
    ScrollViewReader { scroller in
      ScrollView {
        rowsInOrder
          // A list at its bottom stays there as the window or the text changes size.
          .background(BottomPin(textSize: list.textSize, list: list))
      }
      .onHover { pointerOver = $0 }
      .onAppear { scroll(scroller, .shown) }
      .onChange(of: list.order) { _ in
        // Once the rows are in their new order.
        DispatchQueue.main.async { scroll(scroller, .chosen) }
      }
      .onChange(of: list.shown.entries.count) { _ in
        withAnimation(.easeOut(duration: 0.2)) { scroll(scroller, .rowsCame) }
      }
    }
  }

  /// Whether what shows, ending `gap` points short of the rows' end, is at their bottom: within `row` of it.
  static func atBottom(gap: CGFloat, row: CGFloat) -> Bool { gap <= row }

  /// What moves the list's scroll: the list shown, an order chosen, rows added or taken out.
  enum ScrollCause { case shown, chosen, rowsCame }

  private func scroll(_ scroller: ScrollViewProxy, _ cause: ScrollCause) {
    guard
      let to = Self.scroll(
        list.order, list.shown, cause, pointerOver: pointerOver, highlighted: !list.highlighted.isEmpty)
    else { return }
    scroller.scrollTo(to.row, anchor: to.anchor)
  }

  /// Where the list scrolls to, if anywhere. By time, to the newest row at the bottom, as rows come too unless the
  /// pointer is over the list; by level, to the strongest at the top when shown or chosen; by frequency, nowhere.
  static func scroll(
    _ order: PeakLog.Order, _ log: PeakLog, _ cause: ScrollCause, pointerOver: Bool, highlighted: Bool = false
  ) -> (row: Int, anchor: UnitPoint)? {
    // Rows highlighted: new rows don't move the list from under them.
    if highlighted, cause == .rowsCame { return nil }
    switch order {
    case .time:
      guard cause != .rowsCame || !pointerOver, let last = log.entries.last else { return nil }
      return (last.id, .bottom)
    case .level:
      guard cause != .rowsCame, let first = log.entries(in: .level).first else { return nil }
      return (first.id, .top)
    case .frequency:
      return nil
    }
  }

  /// The order's name for VoiceOver.
  static func sortName(_ order: PeakLog.Order) -> String {
    switch order {
    case .time: "Sort by time"
    case .frequency: "Sort by frequency"
    case .level: "Sort by level"
    }
  }

  /// A row of the list's columns, the number's left out unless the list is `numbered`; `byHand`: its number filled in
  /// the labels' colour, black, as a label added by hand is on the screen (its time, with no number).
  private func row(_ texts: [String], byHand: Bool = false) -> some View {
    let first = list.numbered ? 0 : 1
    let mark = first  // the cell a custom label fills
    return HStack(spacing: 8 * s) {
      ForEach(Array(texts.enumerated()).dropFirst(first), id: \.offset) { i, text in
        let width = (Self.columns[i] + (i == 1 && !list.numbered ? Self.columns[0] + 8 : 0)) * s
        if i == mark, byHand {
          Text(text)
            .foregroundStyle(.black)
            .padding(.horizontal, 3 * s)
            .background(Color(nsColor: Preferences.peakLabelColor.color), in: RoundedRectangle(cornerRadius: 3 * s))
            .frame(width: width, alignment: i == 1 ? .leading : .trailing)
        } else {
          Text(text).frame(width: width, alignment: i == 1 ? .leading : .trailing)
        }
      }
    }
    .padding(.horizontal, 10 * s)
  }

  /// A row's tooltip: the marker or the peak, on the screen or not.
  private func rowTip(_ entry: PeakLog.Entry) -> String {
    if list.source == .markers {
      return entry.held ? "Marker \(entry.number), on the tinySA's screen" : "Marker \(entry.number), moved or off"
    }
    let name = list.numbered ? "Peak \(entry.number)" : "This peak"
    return (entry.held ? "\(name), circled on the screen" : "\(name), no longer held") + (entry.byHand ? ". Custom label." : "")
  }

  private func peakRow(_ entry: PeakLog.Entry) -> some View {
    row(
      ["\(entry.number)", PeakHold.clock(entry.time, hours24: list.hours24), entry.megahertz, entry.dBm],
      byHand: entry.byHand)
      .font(.system(size: 14 * s).monospacedDigit())
      .foregroundStyle(lit(entry) ? Color.white : entry.held ? Color.primary : Color.secondary)
      .padding(.vertical, 3 * s)
      .frame(maxWidth: .infinity, minHeight: rowHeight, maxHeight: rowHeight, alignment: .leading)
      .background(rowBackground(entry))
      .contentShape(Rectangle())
      .contextMenu { rowMenu(entry) }
      .onHover { inside in
        // Left for another row: that row's, whichever is told first.
        if inside {
          hovered = entry.id
          list.onHover(entry)
        } else if hovered == entry.id {
          hovered = nil
          list.onHover(nil)
        }
      }
      .help(rowTip(entry))
      .accessibilityElement(children: .combine)
      .accessibilityAction(named: "Copy") { copy(from: entry) }
      .accessibilityAction(named: "Copy Frequency") { copyFrequency(from: entry) }
      .accessibilityAction(named: "Copy as CSV") { copyCSV(from: entry) }
      .accessibilityAction(named: "Save Rows as CSV") { saveRows(from: entry) }
  }

  /// Highlighted by a drag, or just copied: the system's selection colour, the words white.
  private func lit(_ entry: PeakLog.Entry) -> Bool {
    list.highlighted.contains(entry.id) || list.flashing.contains(entry.id)
  }

  private func rowBackground(_ entry: PeakLog.Entry) -> Color {
    if list.flashing.contains(entry.id) { return Color(nsColor: .selectedContentBackgroundColor).opacity(0.55) }
    if list.highlighted.contains(entry.id) { return Color(nsColor: .selectedContentBackgroundColor) }
    return hovered == entry.id ? Color.accentColor.opacity(0.25) : Color.clear
  }

  /// A row's right-click menu: Copy and Copy Frequency (every highlighted row when it's one of them), and Copy Rows
  /// with the columns' names on a highlighted row.
  @ViewBuilder private func rowMenu(_ entry: PeakLog.Entry) -> some View {
    Button("Copy") { copy(from: entry) }
    Button("Copy Frequency") { copyFrequency(from: entry) }
    if list.highlighted.contains(entry.id) {
      Button("Copy Rows") {
        let rows = list.rowsToCopy(from: entry)
        list.copy(list.text(rows, header: true), rows: rows)
      }
    }
    Button("Copy as CSV") { copyCSV(from: entry) }
    Divider()
    Button("Save Rows as CSV") { saveRows(from: entry) }
  }

  /// The rows as Save's CSV file has them, its header first.
  private func copyCSV(from entry: PeakLog.Entry) {
    let rows = list.rowsToCopy(from: entry)
    list.copy(list.shown.csv(rows), rows: rows)
  }

  /// The rows saved as a CSV file, as Save saves the list, the highlight gone.
  private func saveRows(from entry: PeakLog.Entry) {
    let rows = list.rowsToCopy(from: entry)
    list.highlighted = []
    list.onSaveRows(rows)
  }

  private func copy(from entry: PeakLog.Entry) {
    let rows = list.rowsToCopy(from: entry)
    list.copy(list.text(rows, header: false), rows: rows)
  }

  private func copyFrequency(from entry: PeakLog.Entry) {
    let rows = list.rowsToCopy(from: entry)
    list.copy(list.frequencies(rows), rows: rows)
  }
}

/// Keeps the side list at its bottom through a resize: SwiftUI's scroll view keeps its top where it was as it shrinks
/// or grows, so a list at its bottom (within a row of it) lost its last rows. It watches the AppKit scroll view under
/// the rows: scrolled by the person, it notes whether they're at the bottom; resized (the window, the panel, the text
/// size), it goes back to the bottom if they were. A list in the middle keeps its top row, as before.
struct BottomPin: NSViewRepresentable {
  var textSize: SideListTextSize
  /// Told the scroll view, for a highlighting drag past its edges.
  var list: PeakList?

  func makeNSView(context: Context) -> PinView { PinView() }

  func updateNSView(_ view: PinView, context: Context) {
    view.list = list
    view.attach()
    if view.textSize != textSize {
      if view.textSize != nil { view.resized() }
      view.textSize = textSize
    }
  }

  final class PinView: NSView {
    var textSize: SideListTextSize?
    weak var list: PeakList?
    private weak var scroll: NSScrollView?
    private var watching: [NSObjectProtocol] = []
    /// What showed when last scrolled, and whether that was the bottom (nil until first seen).
    private var shownSize: NSSize?
    private(set) var atBottom: Bool?
    /// Tries at finding the scroll view, before SwiftUI has made it.
    private var tries = 0
    /// Until when a change of the rows' height is a resize's (larger text), not rows coming.
    private var resizingUntil = Date.distantPast

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      attach()
    }

    override func layout() {
      super.layout()
      attach()
    }

    /// Watching the scroll view the rows are in, once there is one (SwiftUI may make it after this view moves to the
    /// window), and again if it's another.
    func attach() {
      guard window != nil, let scroll = enclosingScrollView, let document = scroll.documentView else {
        if window == nil {
          detach()
        } else if tries < 20 {
          // Not made yet: again in a moment.
          tries += 1
          DispatchQueue.main.async { [weak self] in self?.attach() }
        }
        return
      }
      tries = 0
      guard scroll !== self.scroll || watching.isEmpty else { return }
      detach()
      self.scroll = scroll
      list?.scrollView = scroll
      let clip = scroll.contentView
      clip.postsBoundsChangedNotifications = true
      clip.postsFrameChangedNotifications = true
      document.postsFrameChangedNotifications = true
      // Where it is now: at its bottom or not.
      shownSize = clip.bounds.size
      atBottom = document.frame.height > 0 ? PeakListView.atBottom(gap: gap, row: row) : nil
      let center = NotificationCenter.default
      watching.append(
        center.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated { self?.clipChanged() }
        })
      watching.append(
        center.addObserver(forName: NSView.frameDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated { self?.clipChanged() }
        })
      watching.append(
        center.addObserver(forName: NSView.frameDidChangeNotification, object: document, queue: .main) {
          [weak self] _ in
          MainActor.assumeIsolated { self?.rowsChanged() }
        })
    }

    private func detach() {
      watching.forEach(NotificationCenter.default.removeObserver)
      watching = []
      scroll = nil
    }

    /// How far short of the rows' end what shows ends.
    private var gap: CGFloat {
      guard let scroll, let document = scroll.documentView else { return 0 }
      let shown = scroll.documentVisibleRect
      return document.isFlipped ? document.frame.height - shown.maxY : shown.minY
    }

    private var row: CGFloat { 22 * (textSize ?? .small).scale }

    private func clipChanged() {
      guard let scroll else { return }
      let size = scroll.contentView.bounds.size
      guard let shown = shownSize, atBottom != nil else {
        // First seen: where it is.
        shownSize = size
        atBottom = PeakListView.atBottom(gap: gap, row: row)
        return
      }
      if size != shown {
        shownSize = size
        resized()
      } else if Date() < resizingUntil, atBottom == true {
        toBottom()  // the rows laid out again after a resize (larger text): still at the bottom
      } else {
        atBottom = PeakListView.atBottom(gap: gap, row: row)  // scrolled
      }
    }

    private func rowsChanged() {
      guard atBottom != nil else { return }
      if Date() < resizingUntil, atBottom == true { toBottom() }
    }

    /// The window, the panel or the text changed size: back to the bottom if the rows were there.
    func resized() {
      resizingUntil = Date().addingTimeInterval(0.5)
      if atBottom == true { toBottom() }
    }

    private func toBottom() {
      guard let scroll, let document = scroll.documentView else { return }
      let clip = scroll.contentView
      let y = document.isFlipped ? max(0, document.frame.height - clip.bounds.height) : 0
      guard abs(clip.bounds.origin.y - y) > 0.5 else { return }
      clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
      scroll.reflectScrolledClipView(clip)
      shownSize = clip.bounds.size
      atBottom = true
    }
  }
}

/// A small popup in the side list's header: its choice's name and a chevron, lit while the pointer is over it, pressed
/// while its menu is open, as every button in the app shows hover and press. The choices check the one chosen.
struct HeaderPopup<Value: Hashable>: View {
  var title: String
  var scale: CGFloat
  var help: String
  var choices: [(Value, String)]
  var chosen: Value
  var choose: (Value) -> Void
  @State private var hovering = false

  var body: some View {
    Menu {
      ForEach(choices, id: \.0) { value, name in
        Button {
          choose(value)
        } label: {
          if value == chosen { Label(name, systemImage: "checkmark") } else { Text(name) }
        }
      }
    } label: {
      Text(title)
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.visible)
    .font(.system(size: 11 * scale, weight: .medium))
    .fixedSize()
    .padding(.horizontal, 5 * scale)
    .padding(.vertical, 2 * scale)
    .background(
      RoundedRectangle(cornerRadius: 5 * scale)
        .fill(Color.primary.opacity(hovering ? 0.12 : 0.05)))
    .onHover { hovering = $0 }
    .help(help)
  }
}

/// A small button in the side list's header, its picture alone: lit while the pointer is over it, darker while pressed.
struct HeaderButton: View {
  var symbol: String
  var scale: CGFloat
  var help: String
  var action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 10 * scale, weight: .semibold))
        .frame(width: 22 * scale, height: 18 * scale)
        .contentShape(Rectangle())
    }
    .buttonStyle(HeaderButtonStyle(hovering: hovering, scale: scale))
    .onHover { hovering = $0 }
    .help(help)
  }
}

private struct HeaderButtonStyle: ButtonStyle {
  var hovering: Bool
  var scale: CGFloat

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(
        RoundedRectangle(cornerRadius: 5 * scale)
          .fill(Color.primary.opacity(configuration.isPressed ? 0.22 : hovering ? 0.12 : 0.05)))
  }
}
