import AppKit
import SwiftUI
import TinySAKit

/// The band list as the Band menu shows it, to change (Band › Edit Band List): each band's name, start and stop typed
/// in place or chosen on the span picker's chart; lines between groups; bands and lines added, removed, and dragged or
/// moved up and down into order; the built-in bands back. Every change is in the Band menu at once.
@MainActor
final class BandListStore: ObservableObject {
  @Published var list: BandList {
    didSet { if list != oldValue { Preferences.bandList = list } }
  }
  @Published var selection = Set<UUID>()
  /// The band just added, whose name is ready to type over.
  @Published var naming: UUID?

  init() { list = Preferences.bandList }

  /// A new band after the selection (at the end without one), selected, its name ready to type over.
  func addBand(_ band: BandPreset) {
    let entry = BandList.Entry(band: band)
    list.entries.insert(entry, at: insertionIndex)
    selection = [entry.id]
    naming = entry.id
  }

  func addSeparator() {
    let entry = BandList.Entry.separator()
    list.entries.insert(entry, at: insertionIndex)
    selection = [entry.id]
  }

  private var insertionIndex: Int {
    let selected = list.entries.indices.filter { selection.contains(list.entries[$0].id) }
    return (selected.max() ?? list.entries.count - 1) + 1
  }

  func removeSelected() {
    list.entries.removeAll { selection.contains($0.id) }
    selection.removeAll()
  }

  /// The selected entries up or down one place.
  func moveSelected(up: Bool) {
    var entries = list.entries
    let indices = entries.indices.filter { selection.contains(entries[$0].id) }
    guard !indices.isEmpty else { return }
    if up {
      guard let first = indices.first, first > 0 else { return }
      for i in indices { entries.swapAt(i, i - 1) }
    } else {
      guard let last = indices.last, last < entries.count - 1 else { return }
      for i in indices.reversed() { entries.swapAt(i, i + 1) }
    }
    list.entries = entries
  }

  func move(from source: IndexSet, to destination: Int) {
    list.entries.move(fromOffsets: source, toOffset: destination)
  }

  /// The built-in bands, as a new user starts with them.
  func reset() {
    list = .starting(saved: [])
    selection.removeAll()
  }

  func update(_ id: UUID, _ change: (inout BandPreset) -> Void) {
    guard let index = list.entries.firstIndex(where: { $0.id == id }), var band = list.entries[index].band else { return }
    change(&band)
    list.entries[index].band = band
  }
}

struct BandListEditor: View {
  @ObservedObject var store: BandListStore
  /// The analyzer's range, for the span picker.
  let device: () -> AnalyzerRange
  @State private var confirmingReset = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Bands appear in the Band menu in this order. Type a band's name and frequencies, or pick them on the chart. Drag to reorder.")
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      ScrollViewReader { proxy in
        List(selection: $store.selection) {
          ForEach(store.list.entries) { entry in
            Group {
              if let band = entry.band {
                BandRow(
                  band: band, device: device, naming: store.naming == entry.id,
                  named: { if store.naming == entry.id { store.naming = nil } }
                ) { change in store.update(entry.id, change) }
              } else {
                HStack(spacing: 8) {
                  Rectangle().fill(Color.secondary.opacity(0.5)).frame(height: 1)
                  Text("Separator").font(.caption).foregroundStyle(.secondary)
                  Rectangle().fill(Color.secondary.opacity(0.5)).frame(height: 1)
                }
                .frame(height: 22)
              }
            }
            .tag(entry.id)
          }
          .onMove { source, destination in store.move(from: source, to: destination) }
          // Two empty rows below the last band, inviting another, as tall as a band's and in the list's stripes.
          ForEach(0..<Int(BandListFit.emptyRows), id: \.self) { _ in EmptyBandRow() }
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .frame(minHeight: 280)
        .onDeleteCommand { store.removeSelected() }
        // A band just added, at the end with nothing selected: scrolled to, for its name to be typed there.
        .onChange(of: store.naming) { id in
          guard let id else { return }
          withAnimation { proxy.scrollTo(id) }
        }
      }
      HStack(spacing: 8) {
        Button {
          store.addBand(BandPreset(name: "New band", start: 902_000_000, stop: 928_000_000))
        } label: {
          Label { Text("Add Band") } icon: { Image(.plus, or: "plus", size: 16) }
        }
        .help("Adds a band after the selection. Type its name and frequencies, or pick them on the chart.")
        Button {
          store.addSeparator()
        } label: {
          Label { Text("Add Separator") } icon: { Image(.minus, or: "minus", size: 16) }
        }
        .help("Adds a separator after the selection, between groups of bands")
        Button {
          store.removeSelected()
        } label: {
          Label { Text("Remove") } icon: { Image(.trash, or: "trash", size: 16) }
        }
        .disabled(store.selection.isEmpty)
        .help(Shortcut.tip(.delete, "Removes the selected bands and separators"))
        Button {
          store.moveSelected(up: true)
        } label: {
          Image(.arrowUp, or: "arrow.up", size: 16)
        }
        .disabled(store.selection.isEmpty)
        .help("Moves the selection up")
        .accessibilityLabel("Move up")
        Button {
          store.moveSelected(up: false)
        } label: {
          Image(.arrowDown, or: "arrow.down", size: 16)
        }
        .disabled(store.selection.isEmpty)
        .help("Moves the selection down")
        .accessibilityLabel("Move down")
        Spacer()
        Button("Reset to Built-in Bands…") { confirmingReset = true }
          .help("Replaces this list with the bands \(Edition.name) comes with")
      }
    }
    .padding(16)
    .frame(minWidth: 640, minHeight: 420)
    .alert("Reset the band list?", isPresented: $confirmingReset) {
      Button("Reset", role: .destructive) { store.reset() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("This replaces the list with the built-in bands. Bands you added or changed will be lost.")
    }
  }
}

/// A band in the list: its name and frequencies typed in place, and a button to pick them on the chart.
private struct BandRow: View {
  let band: BandPreset
  let device: () -> AnalyzerRange
  /// Just added: its name selected in its field, to type over.
  let naming: Bool
  let named: () -> Void
  let change: ((inout BandPreset) -> Void) -> Void
  @State private var name = ""
  @State private var startText = ""
  @State private var stopText = ""
  @State private var problem = false
  @FocusState private var typingName: Bool

  var body: some View {
    HStack(spacing: 8) {
      TextField("Name", text: $name)
        .textFieldStyle(.plain)
        .focused($typingName)
        .onSubmit(commitName)
        // Left by a click or Tab, the name typed is kept as Return keeps it.
        .onChange(of: typingName) { typing in if !typing { commitName() } }
        .frame(minWidth: 180)
      TextField("Start", text: $startText)
        .textFieldStyle(.roundedBorder)
        .monospacedDigit()
        .frame(width: 110)
        .onSubmit(commitSpan)
      Text("to").foregroundStyle(.secondary)
      TextField("Stop", text: $stopText)
        .textFieldStyle(.roundedBorder)
        .monospacedDigit()
        .frame(width: 110)
        .onSubmit(commitSpan)
      Button {
        SpanPickerWindow.show(
          over: NSApp.keyWindow, device: device(), span: band.range, cantSet: nil, purpose: .choose(band.name)
        ) { chosen in
          guard let chosen else { return }
          change { $0.range = SweepRange(start: chosen.start, stop: chosen.stop) }
        }
      } label: {
        Image(.chart, or: "chart.bar.xaxis", size: 16)
      }
      .buttonStyle(RowIconStyle())
      .help("Opens the chart to pick this band's frequencies")
      .accessibilityLabel("Pick on the chart")
      if problem {
        ProblemMark()
      }
    }
    .onAppear {
      fill()
      startNaming()
    }
    .onChange(of: band) { _ in fill() }
    .onChange(of: naming) { _ in startNaming() }
  }

  /// A band just added: its name field typed in, the name selected, so typing replaces it.
  private func startNaming() {
    guard naming else { return }
    DispatchQueue.main.async {
      typingName = true
      DispatchQueue.main.async { NSApp.sendAction(#selector(NSResponder.selectAll(_:)), to: nil, from: nil) }
      named()
    }
  }

  private func fill() {
    name = band.name
    startText = Frequency.format(band.range.start)
    stopText = Frequency.format(band.range.stop)
    problem = false
  }

  private func commitName() {
    let trimmed = name.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else {
      name = band.name
      return
    }
    change { $0.name = trimmed }
  }

  private func commitSpan() {
    guard let start = Frequency.parseTyped(startText), let stop = Frequency.parseTyped(stopText), start < stop else {
      problem = true
      return
    }
    problem = false
    change { $0.range = SweepRange(start: start, stop: stop) }
  }
}

/// An empty row at the end of the list: a band row's height with nothing in it, never chosen or moved.
private struct EmptyBandRow: View {
  var body: some View {
    TextField("", text: .constant(""))
      .textFieldStyle(.roundedBorder)
      .frame(width: 110)
      .hidden()
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityHidden(true)
      .moveDisabled(true)
      .unselectable()
  }
}

extension View {
  /// Never chosen in a list, where macOS has the switch (14 and later). Earlier a row without a tag isn't either.
  @ViewBuilder fileprivate func unselectable() -> some View {
    if #available(macOS 14, *) { selectionDisabled() } else { self }
  }
}

/// The band list's window: one, opened from the Band menu or Settings.
@MainActor
final class BandListWindow: NSObject, NSWindowDelegate {
  static let shared = BandListWindow()
  private(set) var window: NSWindow?
  private(set) var store: BandListStore?
  /// The analyzer's range, for the span picker opened from the list.
  private var device = AnalyzerRange.of("")

  func show(device: AnalyzerRange? = nil) {
    if let device { self.device = device }
    if let window {
      store?.list = Preferences.bandList
      window.makeKeyAndOrderFront(nil)
      return
    }
    let store = BandListStore()
    self.store = store
    let host = NSHostingController(rootView: BandListEditor(store: store) { [weak self] in self?.device ?? .of("") })
    let window = ThemedWindow(contentViewController: host)
    window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
    window.title = "Band List"
    window.isReleasedWhenClosed = false
    window.tabbingMode = .disallowed
    window.setContentSize(NSSize(width: 720, height: 520))
    window.center()
    fit(window)
    window.delegate = self
    self.window = window
    #if DEBUG
      if Showcase.bandsAsked { return }  // the README's picture: drawn, never shown
    #endif
    window.makeKeyAndOrderFront(nil)
  }

  /// The window as tall as every row and two empty rows below them, as many as the screen it's on has room for, and
  /// inside that room: it opens taller as bands are added, and past the room the list scrolls.
  func fit(_ window: NSWindow) {
    guard let content = window.contentView, let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
    content.layoutSubtreeIfNeeded()
    guard let wanted = BandListFit.contentHeight(of: content) else { return }
    let bar = window.frame.height - content.frame.height
    window.setFrame(
      BandListFit.frame(window.frame, bar: bar, wanted: wanted, minimum: window.contentMinSize.height, in: visible),
      display: false)
  }

  func windowWillClose(_ notification: Notification) {
    window = nil
    store = nil
  }
}

/// The band list's window as it opens: as tall as its rows and the two empty ones below them, an invitation to add a
/// band, up to the screen's visible frame less a margin at the top and bottom, and moved inside those margins.
enum BandListFit {
  /// The room kept free above and below the window.
  static let margin: CGFloat = 40
  /// The empty rows below the last band.
  static let emptyRows: CGFloat = 2

  /// The window's frame for content `wanted` points high under a title bar `bar` high, centred where `placed` is: no
  /// lower than `minimum`, no taller than `visible` less the margins, and moved inside them.
  static func frame(_ placed: NSRect, bar: CGFloat, wanted: CGFloat, minimum: CGFloat, in visible: NSRect) -> NSRect {
    let room = visible.height - 2 * margin
    let height = min(max(wanted, minimum) + bar, room)
    var frame = NSRect(x: placed.minX, y: placed.midY - height / 2, width: placed.width, height: height)
    frame.origin.y = min(frame.minY, visible.maxY - margin - height)
    frame.origin.y = max(frame.minY, visible.minY + margin)
    return frame
  }

  /// The content's height for every row of the list in `content`, the empty ones with them: the content as it is,
  /// less the list's room, plus what its rows take with the room above the first, again below the last. A band's
  /// row, a separator's and an empty one are equally tall, and only the rows in view are measured: the table guesses
  /// at the rest until they're drawn. Nil without a list.
  @MainActor
  static func contentHeight(of content: NSView) -> CGFloat? {
    guard let table = table(in: content), let clip = table.enclosingScrollView?.contentView else { return nil }
    let rows = table.numberOfRows
    let inView = table.rows(in: table.visibleRect)
    let row = (inView.lowerBound..<inView.upperBound).map { table.rect(ofRow: $0).height }.max() ?? table.rowHeight
    let top = rows > 0 ? table.rect(ofRow: 0).minY : 0
    let bottom = top + CGFloat(rows) * row
    let insets = clip.contentInsets
    let room = clip.bounds.height - insets.top - insets.bottom
    return content.frame.height - room + bottom + top
  }

  @MainActor
  static func table(in view: NSView) -> NSTableView? {
    if let table = view as? NSTableView { return table }
    for subview in view.subviews { if let table = table(in: subview) { return table } }
    return nil
  }
}

/// A button of a band's row that's an icon alone: filled under the pointer and darker while pressed, as the app's own
/// buttons are. The pointer is followed by AppKit's tracking (`PointerTracking`): in a list's rows SwiftUI's
/// `onHover` never fires.
private struct RowIconStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View { Styled(configuration: configuration) }

  private struct Styled: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
      configuration.label
        .frame(width: 24, height: 22)
        .contentShape(Rectangle())
        .background(
          RoundedRectangle(cornerRadius: 6)
            .fill(
              Color(nsColor: configuration.isPressed ? Look.pressed : hovering && enabled ? Look.hover : .clear)))
        .background(PointerTracking(over: $hovering))
    }
  }
}

/// Says when the pointer comes over a view and leaves it, by a tracking area as AppKit's own controls and tooltips
/// have. It takes no clicks.
private struct PointerTracking: NSViewRepresentable {
  @Binding var over: Bool

  func makeNSView(context: Context) -> Tracker {
    let tracker = Tracker()
    tracker.changed = { over = $0 }
    return tracker
  }

  func updateNSView(_ tracker: Tracker, context: Context) { tracker.changed = { over = $0 } }

  final class Tracker: NSView {
    var changed: (Bool) -> Void = { _ in }

    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      trackingAreas.forEach(removeTrackingArea)
      addTrackingArea(
        NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { changed(true) }
    override func mouseExited(with event: NSEvent) { changed(false) }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
}

/// The orange triangle by frequencies that can't be read. A click shows how to type them, as its tooltip says.
private struct ProblemMark: View {
  static let advice =
    "Type frequencies like 902 MHz, 2.4 GHz or 433.92 MHz, with the start below the stop. A number alone is GHz under 10 and MHz from 10."
  /// The orange the window's other warnings take, on light and dark.
  static let orange = Color(nsColor: NSColor(srgbRed: 0.93, green: 0.53, blue: 0.16, alpha: 1))
  @State private var advising = false

  var body: some View {
    Button {
      advising.toggle()
    } label: {
      Group {
        if ToolbarLook.glass {
          Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(nsColor: .systemOrange))
        } else {
          Image(.warning, size: 16).foregroundStyle(Self.orange)
        }
      }
    }
    .buttonStyle(RowIconStyle())
    .help(Self.advice)
    .accessibilityLabel("Frequencies can't be read")
    .accessibilityHint(Self.advice)
    .popover(isPresented: $advising, arrowEdge: .bottom) {
      Text(Self.advice)
        .frame(width: 260, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
    }
  }
}
