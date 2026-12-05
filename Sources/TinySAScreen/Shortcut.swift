import AppKit

/// A keyboard shortcut, kept in one place for the menu bar (where it works from the keyboard), the window's own menus
/// (which show it at the right, as the menu bar does) and the tooltips of the buttons it stands for, which start with it.
struct Shortcut: Equatable {
  /// The key as `NSMenuItem.keyEquivalent` takes it: a lowercase letter or a digit, or ⌫ "\u{8}", ⎋ "\u{1b}", ↩ "\r",
  /// Space " ".
  let key: String
  let modifiers: NSEvent.ModifierFlags

  init(_ key: String, _ modifiers: NSEvent.ModifierFlags = .command) {
    self.key = key
    self.modifiers = modifiers
  }

  /// As a menu shows it: ⌃, ⌥, ⇧ and ⌘ in that order, then the key (⌥⌘R, ⌥⌘⌫, ⎋).
  var text: String {
    var text = ""
    if modifiers.contains(.control) { text += "⌃" }
    if modifiers.contains(.option) { text += "⌥" }
    if modifiers.contains(.shift) { text += "⇧" }
    if modifiers.contains(.command) { text += "⌘" }
    switch key {
    case "\u{8}", "\u{7f}": text += "⌫"
    case "\u{1b}": text += "⎋"
    case "\r": text += "↩"
    case " ": text += "Space"
    default: text += key.uppercased()
    }
    return text
  }

  /// The item takes the shortcut: in the menu bar it works from the keyboard, and every menu shows it at the right.
  func apply(to item: NSMenuItem) {
    item.keyEquivalent = key
    item.keyEquivalentModifierMask = modifiers
  }

  /// A button's tooltip: the shortcut alone on the first line, then what the button does.
  static func tip(_ shortcut: Shortcut, _ description: String) -> String {
    shortcut.text + "\n" + description
  }

  /// A button with keys that do the same: all of them on the first line (↩ or ⌘S), then what the button does.
  static func tip(either shortcuts: [Shortcut], _ description: String) -> String {
    shortcuts.map(\.text).joined(separator: " or ") + "\n" + description
  }

  /// A button whose keys do different things: a line for each key with what it does, then what the button does.
  static func tip(_ shortcuts: [(Shortcut, String)], _ description: String) -> String {
    (shortcuts.map { "\($0.0.text)  \($0.1)" } + [description]).joined(separator: "\n")
  }
}

extension Shortcut {
  // The menu bar's, and the title bar's buttons'.
  static let saveScreenshot = Shortcut("s")
  static let copyScreenshot = Shortcut("c")
  static let record = Shortcut("r")
  static let stopAndSave = Shortcut("r", [.command, .option])
  static let stopAndCopy = Shortcut("c", [.command, .option])
  static let openLastRecording = Shortcut("o")
  static let escape = Shortcut("\u{1b}", [])
  static let pointer = Shortcut("l")
  static let pen = Shortcut("d")
  static let replay = Shortcut("\u{8}", [])
  static let peakHold = Shortcut("p", [.command, .option])
  static let clearPeaks = Shortcut("\u{8}", [.command, .option])
  static let waterfall = Shortcut("w", [.command, .option])
  static let reset = Shortcut("r", [.command, .control])
  static let sendClicks = Shortcut("k")

  // The editor's, the band list's and the span picker's: Space plays, Return and Esc are their default and cancel
  // buttons', Delete removes.
  static let space = Shortcut(" ", [])
  static let returnKey = Shortcut("\r", [])
  static let delete = Shortcut("\u{8}", [])
  static let copyGIF = Shortcut("c")
  static let saveGIF = Shortcut("s")
}
