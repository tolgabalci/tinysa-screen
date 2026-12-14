import AppKit
import SwiftUI
import TinySAKit
import XCTest

@testable import TinySAScreen

/// The shortcuts as the menus show them, first in the buttons' tooltips, and each once in the menu bar.
@MainActor
final class ShortcutTests: XCTestCase {
  /// Record's name for VoiceOver follows what it does now: "Stop Recording" while recording (it said "Record" in the
  /// app's own look), the length so far as its value.
  func testRecordsNameFollowsTheRecording() {
    XCTAssertEqual(AppDelegate.recordAccessibility(recording: false, optionDown: false, length: 0).label, "Record")
    XCTAssertNil(AppDelegate.recordAccessibility(recording: false, optionDown: false, length: 0).value)
    let stop = AppDelegate.recordAccessibility(recording: true, optionDown: false, length: 12)
    XCTAssertEqual(stop.label, "Stop Recording")
    XCTAssertEqual(stop.value, TimeText.spoken(12))
    XCTAssertEqual(AppDelegate.recordAccessibility(recording: true, optionDown: true, length: 65).label, "Stop and Save")
  }

  func testTheTextIsAsMenusShowIt() {
    XCTAssertEqual(Shortcut.record.text, "⌘R")
    XCTAssertEqual(Shortcut.stopAndSave.text, "⌥⌘R")
    XCTAssertEqual(Shortcut.stopAndCopy.text, "⌥⌘C")
    XCTAssertEqual(Shortcut.reset.text, "⌃⌘R")
    XCTAssertEqual(Shortcut.waterfall.text, "⌥W")
    XCTAssertEqual(Shortcut.openLastRecording.text, "⌘O")
    XCTAssertEqual(Shortcut.clearPeaks.text, "⌘⌫")
    XCTAssertEqual(Shortcut.peakHold.text, "⌘P")
    XCTAssertEqual(Shortcut.maxDecay.text, "⌘D")
    XCTAssertEqual(Shortcut.pen.text, "⌘I")
    XCTAssertEqual(Shortcut.skipBack.text, "⇧←")
    XCTAssertEqual(Shortcut.toEnd.text, "⌥→")
    XCTAssertEqual(Shortcut(Shortcut.home, []).text, "↖")
    XCTAssertEqual(Shortcut.replay.text, "⌫")
    XCTAssertEqual(Shortcut.escape.text, "⎋")
    XCTAssertEqual(Shortcut.returnKey.text, "↩")
    XCTAssertEqual(Shortcut.space.text, "Space")
    XCTAssertEqual(Shortcut("z", [.command, .shift, .option, .control]).text, "⌃⌥⇧⌘Z")
  }

  func testTheShortcutsComeFirstInATooltip() {
    XCTAssertEqual(Shortcut.tip(.pen, "Draws on the picture."), "⌘I\nDraws on the picture.")
    XCTAssertEqual(
      Shortcut.tip(either: [.returnKey, .saveGIF], "Saves the GIF in ~/Desktop"), "↩ or ⌘S\nSaves the GIF in ~/Desktop")
    XCTAssertEqual(
      Shortcut.tip(
        [(.record, "Stops and opens the editor"), (.stopAndSave, "Stops and saves the GIF"),
         (.stopAndCopy, "Stops and copies the GIF")],
        "Stops recording."),
      "⌘R  Stops and opens the editor\n⌥⌘R  Stops and saves the GIF\n⌥⌘C  Stops and copies the GIF\nStops recording.")
  }

  /// The menu bar has each shortcut once (none taken twice, the new ones among them), and the window's menus and
  /// tooltips show the menu bar's.
  func testTheMenuBarHasEachShortcutOnce() throws {
    _ = NSApplication.shared
    let bar = makeMenuBar()
    var seen: [String: String] = [:]
    var shortcuts: [String: Shortcut] = [:]
    func walk(_ menu: NSMenu) {
      for item in menu.items {
        if let submenu = item.submenu { walk(submenu) }
        guard !item.keyEquivalent.isEmpty else { continue }
        let shortcut = Shortcut(item.keyEquivalent, item.keyEquivalentModifierMask)
        if let other = seen[shortcut.text] {
          XCTFail("\(shortcut.text) is both \(other) and \(item.title)")
        }
        seen[shortcut.text] = item.title
        shortcuts[item.title] = shortcut
      }
    }
    walk(bar)
    XCTAssertEqual(shortcuts["Record GIF"], .record)
    XCTAssertEqual(shortcuts["Stop & Save Recording"], .stopAndSave)
    XCTAssertEqual(shortcuts["Copy Recording"], .stopAndCopy)
    XCTAssertEqual(shortcuts["Open Last Recording"], .openLastRecording)
    XCTAssertEqual(shortcuts["Copy Screenshot or Rows"], .copyScreenshot)
    XCTAssertEqual(shortcuts["Back to the tinySA's Main Screen"], .escape)
    XCTAssertEqual(shortcuts["Pointer"], .pointer)
    XCTAssertEqual(shortcuts["Pen"], .pen)
    XCTAssertEqual(shortcuts["Max Decay"], .maxDecay)
    XCTAssertEqual(shortcuts["Replay"], .replay)
    XCTAssertEqual(shortcuts["Peak Hold"], .peakHold)
    XCTAssertEqual(shortcuts["Clear Peaks"], .clearPeaks)
    XCTAssertEqual(shortcuts["Waterfall"], .waterfall)
    XCTAssertEqual(shortcuts["Reset tinySA Setup"], .reset)
  }

  /// Every shortcut in the menu bar, each by its menu item's name.
  private func menuBarShortcuts() -> [(name: String, shortcut: Shortcut)] {
    _ = NSApplication.shared
    var found: [(String, Shortcut)] = []
    func walk(_ menu: NSMenu) {
      for item in menu.items {
        if let submenu = item.submenu { walk(submenu) }
        guard !item.keyEquivalent.isEmpty else { continue }
        found.append((item.title, Shortcut(item.keyEquivalent, item.keyEquivalentModifierMask)))
      }
    }
    walk(makeMenuBar())
    return found
  }

  /// Help › Keyboard Shortcuts lists every shortcut of the menu bar, by the name its menu gives it, and nothing the menu
  /// bar doesn't have: both come from the same definitions. An item with two keys (Larger Text's ⌘+ and ⌘=, the
  /// second an item of its own, unlisted in the menu) is one entry with both.
  func testTheShortcutsWindowListsTheMenuBarAsItIs() {
    let listed = Shortcut.menuGroups.flatMap(\.entries)
    let menuBar = menuBarShortcuts()
    for (name, shortcut) in menuBar {
      XCTAssertTrue(
        listed.contains { $0.name == name && $0.keys.contains([shortcut]) }, "\(name) \(shortcut.text) isn't listed")
    }
    for entry in listed {
      for keys in entry.keys {
        XCTAssertTrue(
          menuBar.contains { $0.name == entry.name && [$0.shortcut] == keys },
          "\(entry.name) \(entry.text) isn't in the menu bar")
      }
    }
    XCTAssertEqual(Set(listed.map(\.name)).count, listed.count, "each once")
  }

  /// The decided keys (2026-12-08): one modifier where it makes sense, ⌘ alone, ⌥ alone for Waterfall (⌘W closes),
  /// and the three kept with two (Record's and Copy's ⌥ forms, Reset).
  func testTheKeysAsDecided() {
    let menuBar = Dictionary(menuBarShortcuts().map { ($0.name, $0.shortcut) }, uniquingKeysWith: { a, _ in a })
    XCTAssertEqual(menuBar["Max Decay"]?.text, "⌘D")
    XCTAssertEqual(menuBar["Pen"]?.text, "⌘I")
    XCTAssertEqual(menuBar["Peak Hold"]?.text, "⌘P")
    XCTAssertEqual(menuBar["Clear Peaks"]?.text, "⌘⌫")
    XCTAssertEqual(menuBar["Waterfall"]?.text, "⌥W")
    XCTAssertEqual(menuBar["Stop & Save Recording"]?.text, "⌥⌘R")
    XCTAssertEqual(menuBar["Copy Recording"]?.text, "⌥⌘C")
    XCTAssertEqual(menuBar["Copy Screenshot or Rows"]?.text, "⌘C")
    XCTAssertEqual(menuBar["Reset tinySA Setup"]?.text, "⌃⌘R")
    // The Peaks menu's (2026-12-09): ⌥ and a letter, None ⌥0 as ⌥N starts an accent, Side List ⌘B.
    XCTAssertEqual(menuBar["None"]?.text, "⌥0")
    XCTAssertEqual(menuBar["Labels"]?.text, "⌥L")
    XCTAssertEqual(menuBar["Box"]?.text, "⌥B")
    XCTAssertEqual(menuBar["Custom Labels…"]?.text, "⌥C")
    XCTAssertEqual(menuBar["tinySA Markers"]?.text, "⌥M")
    XCTAssertEqual(menuBar["Side List"]?.text, "⌘B")
    XCTAssertEqual(menuBar["Pause Peaks"]?.text, "⌥P")
    XCTAssertEqual(menuBar["Peak Sounds"]?.text, "⌥S")
    XCTAssertEqual(menuBar["Larger Text"]?.text, "⌘+")
    XCTAssertEqual(menuBar["Smaller Text"]?.text, "⌘-")
  }

  /// No ⌥-only shortcut is on a key that starts an accent (⌥E, ⌥U, ⌥N, ⌥I, ⌥`), where it would take the accent from
  /// whoever types one; none takes one of macOS's own (⌘Space, ⌘Tab, ⌘`, ⌥⌘D, ⌃⌘Q, ⌥⌘⎋, ⇧⌘3 to 5, ⌃⌘Space).
  func testNoShortcutTakesAnAccentOrOneOfTheMacs() {
    let all = menuBarShortcuts().map(\.shortcut) + Shortcut.groups.flatMap(\.entries).flatMap(\.keys).flatMap { $0 }
    for shortcut in all where shortcut.modifiers == .option {
      XCTAssertFalse(["e", "u", "n", "i", "`"].contains(shortcut.key), "\(shortcut.text) starts an accent")
    }
    let macs = [
      Shortcut(" "), Shortcut("\t"), Shortcut("`"), Shortcut("d", [.command, .option]), Shortcut("q", [.command, .control]),
      Shortcut("\u{1b}", [.command, .option]), Shortcut("3", [.command, .shift]), Shortcut("4", [.command, .shift]),
      Shortcut("5", [.command, .shift]), Shortcut(" ", [.command, .control]),
    ]
    for shortcut in all { XCTAssertFalse(macs.contains(shortcut), "\(shortcut.text) is macOS's") }
  }

  /// The menu bar's keys that also work while another window is in front share no key with that window's own, but for
  /// those meant to go to it there first (⌘C, ⌥⌘C, ⌘S, Esc and Delete, which the window's own buttons and lists
  /// take: the editor's Copy Frame and Copy GIF are the window's two copies again) and ⌘Z, which undoes in each.
  func testNoMenuKeyTakesAnotherWindowsOwn() {
    let menuBar = Set(menuBarShortcuts().map(\.shortcut.text))
    let meant: Set<String> = ["⌘C", "⌥⌘C", "⌘S", "⎋", "⌫", "⌘Z", "⌘⌫"]
    for group in Shortcut.windowGroups {
      for key in group.entries.flatMap(\.keys).flatMap({ $0 }) where menuBar.contains(key.text) {
        XCTAssertTrue(meant.contains(key.text), "\(group.title): \(key.text) is also the menu bar's")
      }
    }
  }

  /// ⌘⌫ (Clear Peaks) and ⌥W (Waterfall) leave text being typed alone: with a text field's editor taking the keys, or
  /// the tinySA's number keypad in the window, a key looked for in the menus is for it. A click in the menu, or a key
  /// with nothing being typed, isn't.
  func testKeysForTypingAreLeftToIt() throws {
    let key = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
        characters: "\u{8}", charactersIgnoringModifiers: "\u{8}", isARepeat: false, keyCode: 51))
    let click = try XCTUnwrap(
      NSEvent.mouseEvent(
        with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
        eventNumber: 0, clickCount: 1, pressure: 1))
    let field = NSTextView()
    XCTAssertTrue(AppDelegate.keyIsForTyping(key, typingIn: field, keypad: false), "a band's name, say")
    XCTAssertTrue(AppDelegate.keyIsForTyping(key, typingIn: nil, keypad: true), "the tinySA's keypad")
    XCTAssertFalse(AppDelegate.keyIsForTyping(key, typingIn: NSView(), keypad: false))
    XCTAssertFalse(AppDelegate.keyIsForTyping(click, typingIn: field, keypad: true), "chosen in the menu")
    XCTAssertFalse(AppDelegate.keyIsForTyping(nil, typingIn: field, keypad: true))
  }

  /// A menu takes the key of an item it has even while that item can't be used (nothing done, a beep): why ⌘⌫ and ⌥W
  /// are given to a text field before the menus see them (`AppDelegate.giveToText`).
  func testAMenuTakesTheKeyOfAnItemThatCantBeUsed() throws {
    _ = NSApplication.shared
    final class Target: NSObject, NSMenuItemValidation {
      var usable = true
      var chosen = 0
      @objc func act(_ sender: Any?) { chosen += 1 }
      func validateMenuItem(_ item: NSMenuItem) -> Bool { usable }
    }
    for (shortcut, characters, code) in [(Shortcut.clearPeaks, "\u{8}", UInt16(51)), (Shortcut.waterfall, "∑", 13)] {
      let target = Target()
      let menu = NSMenu()
      let item = NSMenuItem(title: "Item", action: #selector(Target.act(_:)), keyEquivalent: "")
      shortcut.apply(to: item)
      item.target = target
      menu.addItem(item)
      let event = try XCTUnwrap(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: shortcut.modifiers, timestamp: 0, windowNumber: 0,
          context: nil, characters: characters, charactersIgnoringModifiers: shortcut.key, isARepeat: false,
          keyCode: code))
      target.usable = false
      XCTAssertTrue(menu.performKeyEquivalent(with: event), "\(shortcut.text): taken all the same")
      XCTAssertEqual(target.chosen, 0, "nothing done")
      target.usable = true
      XCTAssertTrue(menu.performKeyEquivalent(with: event), "\(shortcut.text): the menu's")
      XCTAssertEqual(target.chosen, 1)
    }
  }

  private func key(_ shortcut: Shortcut, _ characters: String, code: UInt16) throws -> NSEvent {
    try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: shortcut.modifiers, timestamp: 0, windowNumber: 0,
        context: nil, characters: characters, charactersIgnoringModifiers: shortcut.key == "\u{8}" ? "\u{7f}" : shortcut.key,
        isARepeat: false, keyCode: code))
  }

  /// A key pressed is the shortcut with exactly its modifiers: ⌫ by its key code (the key sends DEL, the menus take
  /// ⌫ for it), ⌥W not ⌘W.
  func testAKeyMatchesItsShortcut() throws {
    let commandDelete = try key(.clearPeaks, "\u{7f}", code: 51)
    XCTAssertTrue(Shortcut.clearPeaks.matches(commandDelete))
    XCTAssertFalse(Shortcut.replay.matches(commandDelete))
    XCTAssertFalse(Shortcut.stopAndSave.matches(commandDelete))
    let optionW = try key(.waterfall, "∑", code: 13)
    XCTAssertTrue(Shortcut.waterfall.matches(optionW))
    XCTAssertFalse(Shortcut.close.matches(optionW))
    XCTAssertTrue(Shortcut.close.matches(try key(.close, "w", code: 13)))
    XCTAssertFalse(Shortcut.waterfall.matches(try key(.close, "w", code: 13)))
  }

  /// ⌘⌫ and ⌥W in a text field (a band's name, the editor's folder, Custom Span's boxes, Settings) go to it, as before:
  /// ⌘⌫ deletes back to the line's start and ⌥W types ∑, and the menus never see them. Elsewhere, and other keys,
  /// are left to the menus.
  func testTheKeysThatEditTextGoToATextField() throws {
    _ = NSApplication.shared
    let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 20))
    editor.string = "915 MHz RFID"
    editor.setSelectedRange(NSRange(location: editor.string.count, length: 0))
    XCTAssertTrue(AppDelegate.giveToText(try key(.clearPeaks, "\u{7f}", code: 51), in: editor))
    XCTAssertEqual(editor.string, "", "⌘⌫ deleted back to the line's start")
    XCTAssertTrue(AppDelegate.giveToText(try key(.waterfall, "∑", code: 13), in: editor))
    XCTAssertEqual(editor.string, "∑", "⌥W typed ∑")
    // The Peaks menu's ⌥ keys type their characters there too: º, ¬, ∫, ç and µ.
    for (shortcut, character, code) in [
      (Shortcut.noPeaks, "º", UInt16(29)), (.labelsPeaks, "¬", 37), (.boxPeaks, "∫", 11), (.customLabels, "ç", 8),
      (.tinySAMarkers, "µ", 46), (.pausePeaks, "π", 35), (.peakSounds, "ß", 1),
    ] {
      XCTAssertTrue(AppDelegate.giveToText(try key(shortcut, character, code: code), in: editor), shortcut.text)
    }
    XCTAssertEqual(editor.string, "∑º¬∫çµπß", "typed, not the menu's")
    editor.string = "∑"
    XCTAssertFalse(AppDelegate.giveToText(try key(.clearPeaks, "\u{7f}", code: 51), in: NSView()), "no text field")
    XCTAssertFalse(AppDelegate.giveToText(try key(.maxDecay, "d", code: 2), in: editor), "⌘D is the menu's")
    XCTAssertFalse(AppDelegate.giveToText(try key(.replay, "\u{7f}", code: 51), in: editor), "⌫ reaches it anyway")
    XCTAssertEqual(editor.string, "∑")
    let bindings = try XCTUnwrap(
      NSDictionary(contentsOfFile: "/System/Library/Frameworks/AppKit.framework/Resources/StandardKeyBinding.dict"))
    XCTAssertEqual(bindings["@\u{7f}"] as? String, "deleteToBeginningOfLine:", "⌘⌫ is the Mac's for it")
  }

  /// Clear Peaks, Max Decay and Waterfall are the main window's: pressed in another of the app's windows (Edit Band
  /// List, a sheet) they're that window's, as if the menus didn't have them, and ⌘⌫ is the Delete command there first,
  /// which removes Edit Band List's selection. In the main window, and other keys, they're left to the menus.
  func testTheMainWindowsKeysAreAnotherWindowsThere() throws {
    _ = NSApplication.shared
    final class List: NSView {
      var deleted = 0
      var keys: [String] = []
      override var acceptsFirstResponder: Bool { true }
      @objc func delete(_ sender: Any?) { deleted += 1 }
      override func keyDown(with event: NSEvent) { keys.append(event.charactersIgnoringModifiers ?? "") }
    }
    func window() -> NSWindow {
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
      window.isReleasedWhenClosed = false
      return window
    }
    let (main, bands) = (window(), window())
    let list = List(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
    bands.contentView = list
    XCTAssertTrue(bands.makeFirstResponder(list))
    let commandDelete = try key(.clearPeaks, "\u{7f}", code: 51)
    XCTAssertTrue(AppDelegate.giveToWindow(commandDelete, in: bands, main: main))
    XCTAssertEqual(list.deleted, 1, "⌘⌫: the Delete command, Remove")
    XCTAssertTrue(AppDelegate.giveToWindow(try key(.maxDecay, "d", code: 2), in: bands, main: main))
    XCTAssertTrue(AppDelegate.giveToWindow(try key(.waterfall, "∑", code: 13), in: bands, main: main))
    XCTAssertEqual(list.keys, ["d", "w"], "that window's keys")
    XCTAssertEqual(list.deleted, 1)
    XCTAssertFalse(AppDelegate.giveToWindow(commandDelete, in: main, main: main), "the main window's: the menu's")
    XCTAssertFalse(AppDelegate.giveToWindow(try key(.close, "w", code: 13), in: bands, main: main), "⌘W: the menu's")
    XCTAssertFalse(AppDelegate.giveToWindow(commandDelete, in: nil, main: main))
  }

  /// ⌘⌫ in Edit Band List, given to it as `giveToWindow` does, reaches its list's Delete command (`onDeleteCommand`)
  /// and removes the selected band. The band list is shown in a window that's never put on the screen, and the band
  /// list in the settings is put back after.
  func testCommandDeleteInEditBandListRemovesTheSelection() throws {
    _ = NSApplication.shared
    try XCTSkipIf(Bundle.main.bundleIdentifier == nil, "the settings would be the app's own")
    let setting = Preferences.Key.bandList
    let before = Preferences.defaults.object(forKey: setting)
    defer {
      if let before {
        Preferences.defaults.set(before, forKey: setting)
      } else {
        Preferences.defaults.removeObject(forKey: setting)
      }
    }
    let store = BandListStore()
    let count = store.list.entries.count
    let first = try XCTUnwrap(store.list.entries.first)
    store.selection = [first.id]
    func window() -> NSWindow {
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 640, height: 520), styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      return window
    }
    let (main, bands) = (window(), window())
    let host = NSHostingView(
      rootView: BandListEditor(
        store: store, device: { AnalyzerRange(model: "tinySA Ultra+ (ZS406)", low: 100_000, high: 6_000_000_000) }))
    bands.contentView = host
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    func tables(in view: NSView) -> [NSTableView] {
      (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap(tables)
    }
    let table = try XCTUnwrap(tables(in: host).first, "the list's table")
    XCTAssertTrue(bands.makeFirstResponder(table))
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))  // SwiftUI takes the list as focused a moment later
    XCTAssertTrue(AppDelegate.giveToWindow(try key(.clearPeaks, "\u{7f}", code: 51), in: bands, main: main))
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    XCTAssertEqual(store.list.entries.count, count - 1, "removed")
    XCTAssertFalse(store.list.entries.contains { $0.id == first.id })
  }
}
