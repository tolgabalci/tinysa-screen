import AppKit
import TinySAKit

/// A keyboard shortcut, kept in one place for the menu bar (where it works from the keyboard), the window's own menus
/// (which show it at the right, as the menu bar does) and the tooltips of the buttons it stands for, which start with it.
struct Shortcut: Equatable {
  /// The key as `NSMenuItem.keyEquivalent` takes it: a lowercase letter, a digit or a sign, or ⌫ "\u{8}", ⎋ "\u{1b}",
  /// ↩ "\r", Space " ", or an arrow key, Home or End (AppKit's function keys, `NSEvent.SpecialKey`).
  let key: String
  let modifiers: NSEvent.ModifierFlags

  init(_ key: String, _ modifiers: NSEvent.ModifierFlags = .command) {
    self.key = key
    self.modifiers = modifiers
  }

  /// As a menu shows it: ⌃, ⌥, ⇧ and ⌘ in that order, then the key (⌥⌘R, ⌘⌫, ⌥W, ⎋).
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
    case Self.left: text += "←"
    case Self.right: text += "→"
    case Self.up: text += "↑"
    case Self.down: text += "↓"
    case Self.home: text += "↖"
    case Self.end: text += "↘"
    default: text += key.uppercased()
    }
    return text
  }

  /// The arrow keys, Home and End, as `keyEquivalent` takes them.
  static let left = String(Character(UnicodeScalar(NSEvent.SpecialKey.leftArrow.rawValue)!))
  static let right = String(Character(UnicodeScalar(NSEvent.SpecialKey.rightArrow.rawValue)!))
  static let up = String(Character(UnicodeScalar(NSEvent.SpecialKey.upArrow.rawValue)!))
  static let down = String(Character(UnicodeScalar(NSEvent.SpecialKey.downArrow.rawValue)!))
  static let home = String(Character(UnicodeScalar(NSEvent.SpecialKey.home.rawValue)!))
  static let end = String(Character(UnicodeScalar(NSEvent.SpecialKey.end.rawValue)!))

  /// A key pressed is this shortcut: its key (⌫ by its key code, as the menus take it) with these modifiers alone.
  func matches(_ event: NSEvent) -> Bool {
    guard event.type == .keyDown,
      event.modifierFlags.intersection([.command, .option, .control, .shift]) == modifiers
    else { return false }
    if key == "\u{8}" { return event.keyCode == 51 }
    return event.charactersIgnoringModifiers?.lowercased() == key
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
  // The menu bar's, and the title bar's buttons'. One modifier where it can be: ⌘ alone, or ⌥ alone where ⌘ is taken
  // (⌘W closes the window). Stop & Save and Stop & Copy are Record's and Copy's ⌥ forms, and Reset keeps two, as it
  // changes the tinySA's setup.
  static let saveScreenshot = Shortcut("s")
  static let copyScreenshot = Shortcut("c")
  static let record = Shortcut("r")
  static let stopAndSave = Shortcut("r", [.command, .option])
  static let stopAndCopy = Shortcut("c", [.command, .option])
  static let openLastRecording = Shortcut("o")
  static let escape = Shortcut("\u{1b}", [])
  static let pointer = Shortcut("l")
  /// I for ink.
  static let pen = Shortcut("i")
  static let replay = Shortcut("\u{8}", [])
  static let peakHold = Shortcut("p")
  static let clearPeaks = Shortcut("\u{8}")
  // The Peaks menu's choices: ⌥ and the choice's first letter (⌘L, ⌘B, ⌘C and ⌘M are taken or the Mac's), None ⌥0
  // (⌥N starts an accent), and the Side List ⌘B, B for beside.
  static let noPeaks = Shortcut("0", [.option])
  static let labelsPeaks = Shortcut("l", [.option])
  static let boxPeaks = Shortcut("b", [.option])
  static let customLabels = Shortcut("c", [.option])
  static let tinySAMarkers = Shortcut("m", [.option])
  static let sideList = Shortcut("b")
  /// P for pause, as ⌘P is Peak Hold.
  static let pausePeaks = Shortcut("p", [.option])
  static let peakSounds = Shortcut("s", [.option])
  /// The side list's text, as text is made larger and smaller in every Mac app (⌘= larger too).
  static let largerText = Shortcut("+")
  static let largerTextEquals = Shortcut("=")
  static let smallerText = Shortcut("-")
  static let maxDecay = Shortcut("d")
  static let waterfall = Shortcut("w", [.option])
  static let reset = Shortcut("r", [.command, .control])
  static let sendClicks = Shortcut("k")
  static let actualSize = Shortcut("1")
  static let doubleSize = Shortcut("2")
  static let tripleSize = Shortcut("3")

  // The app's menu, Edit and Window, as every Mac app has them.
  static let settings = Shortcut(",")
  static let hide = Shortcut("h")
  static let hideOthers = Shortcut("h", [.command, .option])
  static let quit = Shortcut("q")
  static let close = Shortcut("w")
  static let minimize = Shortcut("m")
  static let fullScreen = Shortcut("f", [.command, .control])
  static let undo = Shortcut("z")
  static let redo = Shortcut("z", [.command, .shift])
  static let cut = Shortcut("x")
  static let paste = Shortcut("v")
  static let selectAll = Shortcut("a")

  // The editor's, the band list's and the span picker's: Space plays, Return and Esc are their default and cancel
  // buttons', Delete removes.
  static let space = Shortcut(" ", [])
  static let returnKey = Shortcut("\r", [])
  static let delete = Shortcut("\u{8}", [])
  /// The editor's two copies, as the window's are: ⌘C the picture (the frame at the playhead), ⌥⌘C the recording
  /// (its GIF, as edited).
  static let copyFrame = Shortcut("c")
  static let copyGIF = Shortcut("c", [.command, .option])
  static let saveGIF = Shortcut("s")

  // The editor's playhead (`RecordingEditor`'s keys), its In and Out points; Custom Span's line the same way.
  static let stepBack = Shortcut(left, [])
  static let stepForward = Shortcut(right, [])
  static let skipBack = Shortcut(left, [.shift])
  static let skipForward = Shortcut(right, [.shift])
  static let toStart = Shortcut(left, [.option])
  static let toEnd = Shortcut(right, [.option])
  /// I and O: the In and Out points at the playhead (Custom Span's start and stop at its line).
  static let setIn = Shortcut("i", [])
  static let setOut = Shortcut("o", [])
}

/// Help › Keyboard Shortcuts: every shortcut, grouped, named as the menus and buttons name them, from the definitions
/// above, so the window never says other keys than the menus have.
extension Shortcut {
  struct Entry: Equatable {
    var name: String
    /// Keys that do the same ("↩ or ⌘S"), each one key or a pair that go either way ("← →").
    var keys: [[Shortcut]]

    init(_ name: String, _ keys: Shortcut...) {
      self.name = name
      self.keys = keys.map { [$0] }
    }

    init(_ name: String, pairs: [[Shortcut]]) {
      self.name = name
      keys = pairs
    }

    var text: String { keys.map { $0.map(\.text).joined(separator: " ") }.joined(separator: " or ") }
  }

  struct Group: Equatable {
    var title: String
    var entries: [Entry]
  }

  /// The menu bar's, by menu: the window's own first, then the Mac's.
  static let menuGroups: [Group] = [
    Group(
      title: "Screenshots and Recordings",
      entries: [
        Entry("Save Screenshot", .saveScreenshot), Entry("Copy Screenshot or Rows", .copyScreenshot),
        Entry("Record GIF", .record), Entry("Stop & Save Recording", .stopAndSave),
        Entry("Copy Recording", .stopAndCopy),
        Entry("Open Last Recording", .openLastRecording),
      ]),
    Group(
      title: "The tinySA's Screen",
      entries: [
        Entry("Send Clicks to the tinySA", .sendClicks), Entry("Back to the tinySA's Main Screen", .escape),
        Entry("Actual Size", .actualSize), Entry("Double Size", .doubleSize), Entry("Triple Size", .tripleSize),
      ]),
    Group(
      title: "Peaks and Traces",
      entries: [
        Entry("Peak Hold", .peakHold), Entry("None", .noPeaks), Entry("Labels", .labelsPeaks), Entry("Box", .boxPeaks),
        Entry("Custom Labels…", .customLabels), Entry("tinySA Markers", .tinySAMarkers), Entry("Side List", .sideList),
        Entry("Pause Peaks", .pausePeaks), Entry("Peak Sounds", .peakSounds),
        Entry("Clear Peaks", .clearPeaks), Entry("Larger Text", .largerText, .largerTextEquals),
        Entry("Smaller Text", .smallerText),
        Entry("Max Decay", .maxDecay),
        Entry("Waterfall", .waterfall), Entry("Reset tinySA Setup", .reset),
      ]),
    Group(
      title: "Pointer, Pen and Replay",
      entries: [Entry("Pointer", .pointer), Entry("Pen", .pen), Entry("Replay", .replay)]),
    Group(
      title: "Window",
      entries: [
        Entry("Settings…", .settings), Entry("Enter Full Screen", .fullScreen), Entry("Minimize", .minimize), Entry("Close", .close),
        Entry("Hide \(Edition.name)", .hide), Entry("Hide Others", .hideOthers), Entry("Quit \(Edition.name)", .quit),
      ]),
    Group(
      title: "Text Fields",
      entries: [
        Entry("Undo", .undo), Entry("Redo", .redo), Entry("Cut", .cut), Entry("Paste", .paste),
        Entry("Select All", .selectAll),
      ]),
  ]

  /// The other windows' own keys: the recording editor's (QuickTime Player's), Custom Span's and Edit Band List's.
  static let windowGroups: [Group] = [
    Group(
      title: "Recording Editor",
      entries: [
        Entry("Play or Pause", .space),
        Entry("Back or Forward a Frame", pairs: [[.stepBack, .stepForward]]),
        Entry("Back or Forward a Second", pairs: [[.skipBack, .skipForward]]),
        Entry(
          "To the GIF's Start or End",
          pairs: [[.toStart, .toEnd], [Shortcut(up, []), Shortcut(down, [])], [Shortcut(home, []), Shortcut(end, [])]]),
        Entry("Set In Point", .setIn), Entry("Set Out Point", .setOut), Entry("Undo", .undo),
        Entry("Copy Frame", .copyFrame), Entry("Copy GIF", .copyGIF), Entry("Save", .returnKey, .saveGIF),
        Entry("Cancel", .escape),
      ]),
    Group(
      title: "Custom Span",
      entries: [
        Entry("Move the Line", pairs: [[.stepBack, .stepForward]]),
        Entry("Move the Line Faster", pairs: [[.skipBack, .skipForward]]),
        Entry("Move the Line Finer", pairs: [[.toStart, .toEnd]]),
        Entry("Start at the Line", .setIn), Entry("Stop at the Line", .setOut),
        Entry("Set Span on tinySA", .returnKey), Entry("Cancel", .escape),
      ]),
    Group(title: "Edit Band List", entries: [Entry("Remove", .delete, .clearPeaks)]),
  ]

  static var groups: [Group] { menuGroups + windowGroups }
}
