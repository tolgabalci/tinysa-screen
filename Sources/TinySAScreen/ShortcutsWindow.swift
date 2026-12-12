import AppKit
import SwiftUI

/// Help › Keyboard Shortcuts: every shortcut in the app, grouped as `Shortcut.groups` has them and named as the menus
/// and buttons name them, the keys in a column of their own. The window's own first, the other windows' beside them.
struct ShortcutsList: View {
  /// The groups in the left column, the rest in the right.
  static let left = Shortcut.menuGroups.filter { $0.title != "Text Fields" }
  static let right = Shortcut.windowGroups + Shortcut.menuGroups.filter { $0.title == "Text Fields" }

  var body: some View {
    HStack(alignment: .top, spacing: 40) {
      column(Self.left)
      column(Self.right)
    }
    .padding(.horizontal, 28)
    .padding(.vertical, 22)
    .fixedSize()
  }

  private func column(_ groups: [Shortcut.Group]) -> some View {
    Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 6) {
      ForEach(groups, id: \.title) { group in
        GridRow {
          Text(group.title)
            .font(.headline)
            .padding(.top, group == groups.first ? 0 : 14)
            .padding(.bottom, 2)
            .gridCellColumns(2)
            .accessibilityAddTraits(.isHeader)
        }
        ForEach(group.entries, id: \.name) { entry in
          GridRow {
            Text(entry.name)
            Text(entry.text)
              .monospacedDigit()
              .gridColumnAlignment(.trailing)
              .accessibilityLabel(Self.spoken(entry))
          }
          .accessibilityElement(children: .combine)
        }
      }
    }
    .font(.system(size: 13))
  }

  /// The keys as VoiceOver says them: "Command P", "Option W", "Left Arrow or Right Arrow".
  static func spoken(_ entry: Shortcut.Entry) -> String {
    entry.keys.map { pair in pair.map(spoken).joined(separator: " or ") }.joined(separator: ", or ")
  }

  static func spoken(_ shortcut: Shortcut) -> String {
    var words: [String] = []
    if shortcut.modifiers.contains(.control) { words.append("Control") }
    if shortcut.modifiers.contains(.option) { words.append("Option") }
    if shortcut.modifiers.contains(.shift) { words.append("Shift") }
    if shortcut.modifiers.contains(.command) { words.append("Command") }
    switch shortcut.key {
    case "\u{8}", "\u{7f}": words.append("Delete")
    case "\u{1b}": words.append("Escape")
    case "\r": words.append("Return")
    case " ": words.append("Space")
    case ",": words.append("Comma")
    case Shortcut.left: words.append("Left Arrow")
    case Shortcut.right: words.append("Right Arrow")
    case Shortcut.up: words.append("Up Arrow")
    case Shortcut.down: words.append("Down Arrow")
    case Shortcut.home: words.append("Home")
    case Shortcut.end: words.append("End")
    default: words.append(shortcut.key.uppercased())
    }
    return words.joined(separator: " ")
  }
}

/// The Keyboard Shortcuts window: one at a time, made when first opened, sized to show every shortcut where the screen
/// has room for it (scrolling where it hasn't), and closed with ⌘W as any window is.
@MainActor
final class ShortcutsWindow: NSObject, NSWindowDelegate {
  static let shared = ShortcutsWindow()
  private(set) var window: NSWindow?

  func show() {
    if let window {
      window.makeKeyAndOrderFront(nil)
      return
    }
    let whole = NSHostingView(rootView: ShortcutsList()).fittingSize
    let host = NSHostingController(rootView: ScrollView { ShortcutsList() })
    let window = ThemedWindow(contentViewController: host)
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
    window.title = "Keyboard Shortcuts"
    window.isReleasedWhenClosed = false
    window.tabbingMode = .disallowed
    let room = (NSScreen.main?.visibleFrame.size).map { NSSize(width: $0.width - 80, height: $0.height - 80) }
    window.setContentSize(
      NSSize(width: min(whole.width, room?.width ?? whole.width), height: min(whole.height, room?.height ?? whole.height)))
    window.contentMaxSize = whole
    window.center()
    window.delegate = self
    self.window = window
    #if DEBUG
      if Showcase.shortcutsAsked { return }  // the pictures: drawn, never shown
    #endif
    window.makeKeyAndOrderFront(nil)
  }

  func windowWillClose(_ notification: Notification) {
    window = nil
  }
}
