import AppKit
import Combine
import SwiftUI
import TinySAKit

/// A theme to choose, shown as a picture of what it gives, as System Settings › Appearance shows its own.
struct ThemeTile<Value: Hashable> {
  var value: Value
  var name: String
  var tip: String
  var picture: ThemeArt
  /// Words after the name in parentheses, lighter and never bold: where the Mac's own setting is, for Auto.
  var note: String? = nil
}

/// A theme's picture: one, or two cut on a slant (light at the left, dark at the right) for a theme that's either.
enum ThemeArt {
  case one(NSImage?)
  case split(NSImage?, NSImage?)
}

/// Themes as pictures in rows of `columns`: the one chosen ringed in the theme colour, its name in bold under it. One
/// stop for the keyboard: the arrows move a focus ring from picture to picture, and Space or Return chooses the one
/// it's on, so moving past Liquid Glass never chooses it. A click chooses at once.
struct ThemePicker<Value: Hashable>: View {
  var title: String
  var tiles: [ThemeTile<Value>]
  @Binding var chosen: Value
  /// The pictures' widths, the widest first: the widest whose row fits.
  var widths: [CGFloat]
  var columns: Int
  /// Width over height, for the pictures' room before they're drawn: then theirs.
  var aspect: CGFloat

  private var shape: CGFloat {
    for tile in tiles {
      let image: NSImage? =
        switch tile.picture {
        case .one(let one): one
        case .split(let light, _): light
        }
      if let size = image?.size, size.height > 0 { return size.width / size.height }
    }
    return aspect
  }
  @StateObject private var keys = ThemeKeys()
  @AppStorage(Preferences.Key.themeColor, store: Preferences.defaults)
    private var themeColor = ThemeColor.macOS.rawValue

  var body: some View {
    // The widest pictures that fit. Only the pictures change with the width: the picker's keyboard (`keys`, and the
    // view that has it, behind them all) stays, so a resize keeps the keyboard and its ring.
    ViewThatFits(in: .horizontal) {
      ForEach(widths, id: \.self) { width in grid(width) }
    }
    .background(ThemeKeysHost(keys: keys))
    .onAppear { keys.reset(to: tiles.firstIndex { $0.value == chosen }, count: tiles.count, columns: columns) }
    .onChange(of: tiles.count) { _ in
      keys.reset(to: tiles.firstIndex { $0.value == chosen }, count: tiles.count, columns: columns)
    }
    .onReceive(keys.chose) { index in
      if tiles.indices.contains(index) { chosen = tiles[index].value }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(title)
  }

  /// The pictures `width` wide, in rows of `columns`.
  private func grid(_ width: CGFloat) -> some View {
    let rows = stride(from: 0, to: tiles.count, by: columns).map {
      Array(tiles.indices[$0..<min($0 + columns, tiles.count)])
    }
    return VStack(alignment: .leading, spacing: 12) {
      ForEach(rows.indices, id: \.self) { row in
        HStack(alignment: .top, spacing: 10) {
          ForEach(rows[row], id: \.self) { index in
            let tile = tiles[index]
            ThemeTileButton(
              tile: tile, on: tile.value == chosen, focused: keys.hasKeyboard && keys.focused == index, width: width,
              height: (width / shape).rounded(), themeColor: themeColor
            ) {
              chosen = tile.value
              keys.focused = index
              keys.take()
            }
          }
        }
      }
    }
  }
}

/// A picker's keyboard: which picture the focus ring is on, and whether the picker has the keyboard.
@MainActor
final class ThemeKeys: ObservableObject {
  @Published var focused = 0
  @Published var hasKeyboard = false
  private(set) var count = 0
  private(set) var columns = 1
  /// Space or Return on the picture with the ring.
  let chose = PassthroughSubject<Int, Never>()
  weak var view: ThemeKeysView?

  func reset(to index: Int?, count: Int, columns: Int) {
    self.count = count
    self.columns = columns
    focused = index ?? 0
  }

  /// The keyboard to the picker, as a click on one of its pictures gives it.
  func take() {
    guard let view, let window = view.window, window.firstResponder !== view else { return }
    window.makeFirstResponder(view)
  }

  /// An arrow's move: along a row, or a row up or down. False for any other key.
  func move(_ key: NSEvent.SpecialKey) -> Bool {
    let step: Int
    switch key {
    case .leftArrow: step = -1
    case .rightArrow: step = 1
    case .upArrow: step = -columns
    case .downArrow: step = columns
    default: return false
    }
    let next = focused + step
    if (0..<count).contains(next) { focused = next }
    return true
  }
}

/// The picker's one stop for the keyboard: arrows move the ring, Space and Return choose, every other key goes on, so
/// Tab leaves. VoiceOver reads the pictures themselves, so this view isn't one of its elements.
final class ThemeKeysView: NSView {
  var keys: ThemeKeys?

  override var acceptsFirstResponder: Bool { true }
  override var canBecomeKeyView: Bool { true }
  override func isAccessibilityElement() -> Bool { false }

  override func becomeFirstResponder() -> Bool {
    defer { DispatchQueue.main.async { [weak self] in self?.say() } }
    return super.becomeFirstResponder()
  }

  override func resignFirstResponder() -> Bool {
    defer { DispatchQueue.main.async { [weak self] in self?.say() } }
    return super.resignFirstResponder()
  }

  private var watching: [NSObjectProtocol] = []

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    watching.forEach(NotificationCenter.default.removeObserver)
    watching = []
    guard let window else { return }
    for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
      watching.append(
        NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated { self?.say() }
        })
    }
  }

  /// Tells the picker whether it has the keyboard now, for its ring.
  private func say() {
    let has = window.map { $0.isKeyWindow && $0.firstResponder === self } ?? false
    if keys?.hasKeyboard != has { keys?.hasKeyboard = has }
  }

  override func keyDown(with event: NSEvent) {
    guard let keys, event.modifierFlags.intersection([.command, .option, .control]).isEmpty else {
      return super.keyDown(with: event)
    }
    if let special = event.specialKey, keys.move(special) { return }
    if event.charactersIgnoringModifiers == " " || event.specialKey == .carriageReturn || event.specialKey == .enter {
      keys.chose.send(keys.focused)
      return
    }
    super.keyDown(with: event)
  }
}

private struct ThemeKeysHost: NSViewRepresentable {
  var keys: ThemeKeys

  func makeNSView(context: Context) -> ThemeKeysView {
    let view = ThemeKeysView()
    view.keys = keys
    keys.view = view
    return view
  }

  func updateNSView(_ view: ThemeKeysView, context: Context) {
    view.keys = keys
    keys.view = view
  }
}

/// One theme's picture and name, a button with its hover and press.
private struct ThemeTileButton<Value: Hashable>: View {
  var tile: ThemeTile<Value>
  var on: Bool
  /// The keyboard's ring is on it.
  var focused: Bool
  var width: CGFloat
  var height: CGFloat
  /// The theme colour's choice: only so a change of it draws the ring again.
  var themeColor: String
  var action: () -> Void
  @State private var hovered = false

  var body: some View {
    Button(action: action) {
      VStack(spacing: 5) {
        art
          .frame(width: width, height: height)
          .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
          .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
              .strokeBorder(Color(nsColor: Look.hairline), lineWidth: 1))
          .padding(3)
          .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
              .strokeBorder(ring, lineWidth: 3))
          .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3)
              .padding(-3)
              .opacity(focused ? 1 : 0))
        label
          .multilineTextAlignment(.center)
          .frame(width: width + 6)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(Pressed())
    // Not a stop of its own with the Mac's keyboard navigation on: the picker is one stop, its arrows move the ring.
    .focusable(false)
    .onHover { hovered = $0 }
    .help(tile.tip)
    .accessibilityLabel(tile.note.map { "\(tile.name) (\($0))" } ?? tile.name)
    .accessibilityAddTraits(on ? .isSelected : [])
  }

  /// The name, bold while chosen, and its note after it in the lighter colour.
  private var label: Text {
    let name = Text(tile.name).fontWeight(on ? .bold : .regular)
    guard let note = tile.note else { return name }
    return name + Text(" (\(note))").fontWeight(.regular).foregroundColor(.secondary)
  }

  /// The theme colour while chosen, a faint ring while the pointer is over it.
  private var ring: Color {
    if on { return Color(nsColor: Look.checked) }
    return hovered ? Color(nsColor: Look.hairline) : .clear
  }

  @ViewBuilder private var art: some View {
    switch tile.picture {
    case .one(let image): picture(image)
    case .split(let light, let dark):
      ZStack {
        picture(light)
        picture(dark).clipShape(Slant())
      }
    }
  }

  @ViewBuilder private func picture(_ image: NSImage?) -> some View {
    if let image {
      Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
    } else {
      Color(nsColor: Look.hairline)
    }
  }

  private struct Pressed: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
      configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
  }

  /// The right part, cut on a slant from 60% along the top to 40% along the bottom.
  private struct Slant: Shape {
    func path(in rect: CGRect) -> Path {
      var path = Path()
      path.move(to: CGPoint(x: rect.minX + rect.width * 0.6, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
      path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.4, y: rect.maxY))
      path.closeSubpath()
      return path
    }
  }
}
