import AppKit
import TinySAKit

/// Typing a value on the Mac's keyboard while the picture shows the tinySA's number keypad: the window keeps what's
/// typed (`KeypadEntry`), shows it on the keypad's value line in the keypad's own glyphs (`NumberKeypad.overlay`), and
/// Return sends it (`Session.enter`, the console's `text`), which sets it and closes the keypad. ⌫ erases what was
/// typed, and with nothing typed taps the keypad's erase key, as on the tinySA. Escape drops what was typed and
/// cancels the keypad as before; a click on the picture drops it too, the tinySA's own entry showing again. Keys typed
/// while the picture shows anything else are left to the window.
@MainActor
final class KeypadTyping {
  /// A key that means something on a number keypad.
  enum Key: Equatable {
    case character(Character)
    case erase
    case enter
  }

  /// What a key typed means on a number keypad, or nil: a digit, a period or comma, a minus, a letter (whether the
  /// keypad has a key for it is judged later), µ (⌥M), ⌫ or ⌦, Return or Enter. Keys with ⌘ or ⌃, and other keys with
  /// ⌥, are the menus'. Escape is the window's own (View › Back to the tinySA's Main Screen), which drops what's typed.
  static func key(characters: String?, keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Key? {
    let held = modifiers.intersection([.command, .control, .option])
    switch keyCode {
    case 36, 76: return held.isEmpty ? .enter : nil  // Return, the number pad's Enter
    case 51, 117: return held.isEmpty ? .erase : nil  // ⌫, ⌦
    default: break
    }
    guard let characters, characters.count == 1, let character = characters.first else { return nil }
    if held == .option { return character == "µ" ? .character(character) : nil }
    guard held.isEmpty else { return nil }
    if character.isASCII, character.isNumber || character.isLetter || ".,-".contains(character) {
      return .character(character)
    }
    return character == "µ" || character == "μ" ? .character(character) : nil
  }

  /// Why typing can't reach the tinySA now (clicks off, a program holding it, no USB, old firmware), said once on a
  /// keypad's first key; nil when it can.
  var refusal: () -> String? = { nil }
  /// Sends a value (`text`); `sent` is told whether it went.
  var send: (String) -> Void = { _ in }
  /// Taps the keypad's erase key once.
  var tapErase: () -> Void = {}
  var beep: () -> Void = { NSSound.beep() }
  var flash: (String) -> Void = { _ in }
  /// Shows the value line drawn with what's typed over the picture, or nothing.
  var show: (CGImage?) -> Void = { _ in }

  private(set) var keypad: NumberKeypad?
  private(set) var entry: KeypadEntry?
  /// When Return sent the value: the line stays until the keypad closes.
  private(set) var sentAt: Date?
  /// The refusal was said on this keypad.
  private var refusalSaid = false
  /// Glyphs of every keypad read in this run, for a keypad with no key for a digit (SCALE's 1-2-5 keys).
  private var knownGlyphs: [Character: [Bool]] = [:]
  /// When ⌫ last tapped the keypad's erase key, and whether a picture has come since that shows what it did.
  private var erasedAt: Date?
  private var erasedShown = true

  /// The erase key is tapped once at a time: again only once a picture after its release (the touch is held 0.4 s)
  /// shows what it did, or after `eraseAgain` with none. ⌫ held down repeats nothing on the tinySA: with the keypad
  /// closed by one tap, the next would land on the graph and open a menu.
  static let eraseShown: TimeInterval = 0.45
  static let eraseAgain: TimeInterval = 1.5

  /// How long the keypad may stay open after Return before the window says it didn't close.
  static let closeWithin: TimeInterval = 3
  static let keptOpen = "The tinySA kept its keypad open. Type the value again, or click its keys."
  static let notSent = "The value wasn't sent because the keypad closed. Open it again and type the value."

  /// The value typed so far, for VoiceOver; nil while nothing is.
  var typedText: String? { entry.flatMap { $0.isEmpty ? nil : $0.text } }

  /// A key typed while the picture shows `screen` (`cover` read from it): true when it was the keypad's, so the
  /// window does nothing else with it. `repeated`: the key held down, the Mac repeating it.
  func key(_ key: Key, on screen: Snapshot?, cover: ScreenState, repeated: Bool = false, now: Date = Date()) -> Bool {
    guard cover == .numberKeypad else { return false }
    if sentAt != nil {
      beep()  // the value is on its way, the keypad closing
      return true
    }
    if let why = refusal() {
      guard case .character = key else { return false }  // ⌫ and Return do what they do elsewhere
      if !refusalSaid {
        refusalSaid = true
        flash(why)
      }
      return true
    }
    switch key {
    case .character(let character):
      guard let keypad = read(screen) else { return false }
      var entry = self.entry ?? KeypadEntry(layout: keypad.layout)
      guard entry.type(character), keypad.draws(entry.text) else {
        beep()
        return true
      }
      self.entry = entry
      redraw()
    case .erase:
      guard var entry, !entry.isEmpty else {
        // The keypad's own erase key: its own digits, or the keypad closed.
        let waiting = erasedAt.map { !erasedShown && now.timeIntervalSince($0) < Self.eraseAgain } ?? false
        if repeated || waiting { return true }
        tapErase()
        erasedAt = now
        erasedShown = false
        return true
      }
      _ = entry.erase()
      self.entry = entry
      redraw()
    case .enter:
      guard let entry, entry.command != nil else {
        beep()  // the tinySA's ×1 on an empty line would set 0
        return true
      }
      sentAt = Date()
      send(entry.text)
    }
    return true
  }

  /// The keypad read from the picture once, when typing starts on it.
  private func read(_ screen: Snapshot?) -> NumberKeypad? {
    if let keypad { return keypad }
    guard let screen, let keypad = NumberKeypad.of(screen, known: knownGlyphs) else { return nil }
    knownGlyphs = keypad.glyphs
    self.keypad = keypad
    return keypad
  }

  private func redraw() {
    guard let keypad, let entry, !entry.isEmpty else {
      show(nil)  // nothing typed: the tinySA's own line shows
      return
    }
    show(keypad.overlay(entry.text))
  }

  /// A new picture, `cover` read from it: anything but a number keypad ends the typing.
  func picture(cover: ScreenState, now: Date = Date()) {
    if let erasedAt, now.timeIntervalSince(erasedAt) >= Self.eraseShown { erasedShown = true }
    if cover != .numberKeypad { drop() }
  }

  /// What's typed dropped, and the keypad's reading with it: a click on the picture, Escape, the keypad gone.
  func drop() {
    let shown = entry != nil
    entry = nil
    keypad = nil
    sentAt = nil
    refusalSaid = false
    if shown { show(nil) }
  }

  /// Whether the value went: if it didn't (the keypad closed first, the analyzer gone), the window says so.
  func sent(_ went: Bool) {
    guard sentAt != nil, !went else { return }
    drop()
    flash(Self.notSent)
  }

  /// A look after Return: the keypad still open `closeWithin` after it, the window says so and drops the value.
  func check(now: Date = Date()) {
    guard let sentAt, now.timeIntervalSince(sentAt) >= Self.closeWithin else { return }
    drop()
    flash(Self.keptOpen)
  }
}
