import AppKit
import SwiftUI
import TinySAKit

/// The peaks beside the screen: every peak the hold has had since the app started, a row each, by time (newest at the
/// bottom), by frequency (lowest at the top) or by level (strongest at the top).
@MainActor
final class PeakList: ObservableObject {
  @Published private(set) var log = PeakLog()
  /// How the rows are ordered, kept in the settings.
  @Published var order = Preferences.peakListOrder {
    didSet { Preferences.peakListOrder = order }
  }
  /// The peaks' times on a 24-hour clock (Settings).
  @Published var hours24 = Preferences.peakTimes24
  /// The row the pointer is over, for its peak to be ringed on the screen; nil when it's over none.
  var onHover: (PeakLog.Entry?) -> Void = { _ in }
  /// Save: the list as a CSV file.
  var onSave: () -> Void = {}

  func update(_ state: PeakHold.State?) {
    var log = self.log
    if log.update(with: state) { self.log = log }
  }

  /// A label added by hand taken away (a ⌘-click on it): its row goes at the next update (`PeakLog.dismiss`).
  func dismiss(near column: Int) { log.dismiss(near: column) }
}

/// The list as the window shows it, at the screen's right: Save and the hold's period at its top, with the order (by
/// time, the oldest at the top and the newest at the bottom; by frequency, the lowest at the top; or by level, the
/// strongest at the top), then a row a peak, its number (on the screen too), when its level came in, its frequency to
/// as many decimals as the graph resolves, and its level; a peak no longer held greyed. By time it follows the newest
/// row as they come, unless the pointer is over it (so a row being read doesn't move away); by frequency and by level
/// it stays where it is. Choosing time or level scrolls to where it starts: the newest row at the bottom, or the
/// strongest at the top. Choosing frequency leaves the scroll where it is (`scroll`). The pointer over a held peak's row
/// rings the peak on the screen.
struct PeakListView: View {
  @ObservedObject var list: PeakList
  @State private var pointerOver = false
  @State private var hovered: Int?

  static let width: CGFloat = 300
  private static let columns: [CGFloat] = [24, 96, 82, 48]

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        titleLine
        orderLine
      }
      .padding(10)
      Divider()
      columnHeads
      Divider()
      rows
    }
    .frame(width: Self.width)
    .background(Color(nsColor: .windowBackgroundColor))
  }

  private var titleLine: some View {
    HStack(alignment: .center, spacing: 8) {
      Text("Peaks").font(.headline)
      Spacer()
      Button {
        list.onSave()
      } label: {
        Label("Save", systemImage: "square.and.arrow.down")
      }
      .disabled(list.log.entries.isEmpty)
      .help(
        "Saves the list as a CSV file, in the order shown, to the folder where GIFs are saved. Columns: number, date "
          + "and time, MHz, \(list.log.unit).")
    }
  }

  /// The hold's period, and the order. (Drawn by SwiftUI alone, like the column heads and the rows, so a test can
  /// picture them without a window.)
  var orderLine: some View {
    HStack(alignment: .center, spacing: 8) {
      Text(list.log.title.isEmpty ? "Peak hold" : list.log.title)
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(1)
      Spacer(minLength: 8)
      orderButtons
    }
  }

  var columnHeads: some View {
    row(["#", "Time", "MHz", list.log.unit])
      .font(.callout.weight(.semibold))
      .foregroundStyle(.secondary)
      .padding(.vertical, 5)
  }

  /// The three orders as small buttons side by side, the chosen one lit, in the columns' order: a clock (by time), MHz
  /// (by frequency) and dBm (by level).
  private var orderButtons: some View {
    HStack(spacing: 2) {
      orderButton(.time, help: "Sorts by time, oldest at the top.") {
        Image(systemName: "clock")
      }
      orderButton(.frequency, help: "Sorts by frequency, lowest at the top.") {
        Text("MHz")
      }
      orderButton(.level, help: "Sorts by level, strongest at the top.") {
        Text(list.log.unit)
      }
    }
    .padding(2)
    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
  }

  private func orderButton<Face: View>(
    _ order: PeakLog.Order, help: String, @ViewBuilder face: () -> Face
  ) -> some View {
    let chosen = list.order == order
    return Button {
      list.order = order
    } label: {
      face()
        .font(.system(size: 11, weight: .semibold))
        .frame(minWidth: 26, minHeight: 18)
        .padding(.horizontal, 3)
        .foregroundStyle(chosen ? Color.primary : Color.secondary)
        .background(RoundedRectangle(cornerRadius: 4).fill(chosen ? Color.accentColor.opacity(0.3) : Color.clear))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(help)
    .accessibilityLabel(Self.sortName(order))
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }

  /// A row a peak, in the list's order.
  var rowsInOrder: some View {
    LazyVStack(spacing: 0) {
      ForEach(list.log.entries(in: list.order)) { entry in
        peakRow(entry).id(entry.id)
      }
    }
    .padding(.vertical, 2)
  }

  private var rows: some View {
    ScrollViewReader { scroller in
      ScrollView {
        rowsInOrder
      }
      .onHover { pointerOver = $0 }
      .onAppear { scroll(scroller, .shown) }
      .onChange(of: list.order) { _ in
        // Once the rows are in their new order.
        DispatchQueue.main.async { scroll(scroller, .chosen) }
      }
      .onChange(of: list.log.entries.count) { _ in
        withAnimation(.easeOut(duration: 0.2)) { scroll(scroller, .rowsCame) }
      }
    }
  }

  /// What moves the list's scroll: the list shown, an order chosen, rows added or taken out.
  enum ScrollCause { case shown, chosen, rowsCame }

  private func scroll(_ scroller: ScrollViewProxy, _ cause: ScrollCause) {
    guard let to = Self.scroll(list.order, list.log, cause, pointerOver: pointerOver) else { return }
    scroller.scrollTo(to.row, anchor: to.anchor)
  }

  /// Where the list scrolls to, if anywhere. By time, to the newest row at the bottom, as rows come too unless the
  /// pointer is over the list; by level, to the strongest at the top when shown or chosen; by frequency, nowhere.
  static func scroll(
    _ order: PeakLog.Order, _ log: PeakLog, _ cause: ScrollCause, pointerOver: Bool
  ) -> (row: Int, anchor: UnitPoint)? {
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

  /// A row of the list's columns; `byHand`: its number filled in the labels' colour, black, as a label added by hand
  /// is on the screen.
  private func row(_ texts: [String], byHand: Bool = false) -> some View {
    HStack(spacing: 8) {
      ForEach(Array(texts.enumerated()), id: \.offset) { i, text in
        if i == 0, byHand {
          Text(text)
            .foregroundStyle(.black)
            .padding(.horizontal, 3)
            .background(Color(nsColor: Preferences.peakLabelColor.color), in: RoundedRectangle(cornerRadius: 3))
            .frame(width: Self.columns[i], alignment: .trailing)
        } else {
          Text(text).frame(width: Self.columns[i], alignment: i == 1 ? .leading : .trailing)
        }
      }
    }
    .padding(.horizontal, 10)
  }

  private func peakRow(_ entry: PeakLog.Entry) -> some View {
    row(
      ["\(entry.number)", PeakHold.clock(entry.time, hours24: list.hours24), entry.megahertz, entry.dBm],
      byHand: entry.byHand)
      .font(.system(size: 14).monospacedDigit())
      .foregroundStyle(entry.held ? .primary : .secondary)
      .padding(.vertical, 3)
      .background(hovered == entry.id ? Color.accentColor.opacity(0.25) : Color.clear)
      .contentShape(Rectangle())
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
      .help(
        (entry.held ? "Peak \(entry.number), circled on the screen" : "Peak \(entry.number), no longer held")
          + (entry.byHand ? ". Labelled by hand." : ""))
      .accessibilityElement(children: .combine)
  }
}
