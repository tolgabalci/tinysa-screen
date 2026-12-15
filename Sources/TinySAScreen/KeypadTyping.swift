import AppKit
import TinySAKit

/// Typing a value on the Mac's keyboard while the picture shows the tinySA's number keypad (`KeypadInput` decides what
/// each key and click does): the window holds what's typed, shows it on the keypad's value line in the keypad's own
/// glyphs (`NumberKeypad.overlay`), and Return or a click on a unit key sends it (`Session.enter`, the console's
/// `text`), which sets it and closes the keypad. Clicks on the keypad's other keys edit it. ⌫ erases what was typed,
/// and with nothing typed taps the keypad's erase key, as on the tinySA. Escape drops what was typed and cancels the
/// keypad as before. Until a key is typed, clicks are the tinySA's as before. Keys typed while the picture shows
/// anything else are left to the window.
@MainActor
final class KeypadTyping {
  typealias Key = KeypadInput.Key

  /// What a key typed means on a number keypad, or nil: a digit, a period or comma, a minus, a letter (whether the
  /// keypad has a key for it is judged later), µ (⌥M), ⌫ or ⌦, Return or the number pad's Enter. Keys with ⌘ or ⌃, and
  /// other keys with ⌥, are the menus'. Escape is the window's own (View › Back to the tinySA's Main Screen), which
  /// drops what's typed.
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
  /// keypad's first key; nil when it can. Clicks then go to the tinySA as touches, as before.
  var refusal: () -> String? = { nil }
  /// Sends a value (`text`); `sent` is told whether it went.
  var send: (String) -> Void = { _ in }
  /// Takes back a value sent and not yet typed on the tinySA's console: `sent` is told it didn't go.
  var withdraw: () -> Void = {}
  /// Taps the keypad's erase key once.
  var tapErase: () -> Void = {}
  /// Cancels the keypad with its erase key, tapped until it closes; `cancelEnded` is told when that's over.
  var cancel: () -> Void = {}
  var beep: () -> Void = { NSSound.beep() }
  var flash: (String) -> Void = { _ in }
  /// Shows the value line drawn with what's typed over the picture, or nothing.
  var show: (CGImage?) -> Void = { _ in }

  private(set) var input = KeypadInput()
  var keypad: NumberKeypad? { input.keypad }
  /// When the value went: the line stays until the keypad closes.
  var sentAt: Date? { input.sentAt }
  /// The value typed so far, for VoiceOver; nil while nothing is.
  var typedText: String? { input.typedText }
  /// The refusal was said on this keypad.
  private var refusalSaid = false
  /// A value sent, its answer (`sent`) not come yet.
  private var queued = false
  /// When the session said it typed the value on the tinySA's console: the keypad closes soon after.
  private(set) var writtenAt: Date?
  /// The value was sent after a click that closes the keypad was passed on: if it doesn't go, that click closed the
  /// keypad, and what it set shows, so the window says nothing.
  private var sentAfterClosing = false
  /// The value, not yet typed on the console `writeWithin` after Return, was taken back.
  private var late = false
  /// What's drawn over the line (`KeypadInput.shown`): drawn again only when it changes.
  private var drawn: String?

  /// How long the keypad may stay open after the value was typed on the tinySA's console before the window says it
  /// didn't close. Counted from then, not from Return: the session may still be busy with taps clicked before it, the
  /// wait after a tap's release, or another program's command.
  static let closeWithin: TimeInterval = 3
  /// How long the session may hold a value back before the window takes it back: longer than the taps clicked before
  /// it, the wait after a tap's release and a picture take to go.
  static let writeWithin: TimeInterval = 5
  static let keptOpen = "The tinySA kept its keypad open. Type the value again, or click its keys."
  static let notSent = "The value wasn't sent because the keypad closed. Open it again and type the value."
  static let changedThere = "The value was changed on the tinySA. Type to go on from its value."
  static let notInTime = "The value wasn't sent in time. Type it again, or click the keypad's keys."
  static var eraseAgain: TimeInterval { KeypadInput.eraseAgain }
  /// Keys typed while clicks were on their way (the window's `heldKeys`) are typed this long after the last click
  /// went, its picture shown; and dropped, said, this long after it when no keypad came.
  static let clicksShown: TimeInterval = 0.6
  static let noKeypadAfter: TimeInterval = 3

  /// A key typed while the picture shows `screen` (`cover` read from it): true when it was the keypad's, so the
  /// window does nothing else with it. `repeated`: the key held down, the Mac repeating it.
  func key(_ key: Key, on screen: Snapshot?, cover: ScreenState, repeated: Bool = false, now: Date = Date()) -> Bool {
    guard cover == .numberKeypad else { return false }
    if input.sentAt == nil, let why = refusal() {
      guard case .character = key else { return false }  // ⌫ and Return do what they do elsewhere
      if !refusalSaid {
        refusalSaid = true
        flash(why)
      }
      return true
    }
    guard let action = input.key(key, on: screen, repeated: repeated, now: now) else { return false }
    perform(action)
    return true
  }

  /// A press on the picture at a pixel of the tinySA's screen while it shows `screen` (`cover` read from it): true
  /// when it's the window's, so nothing of it goes to the tinySA, its release neither.
  func click(x: Int, y: Int, on screen: Snapshot?, cover: ScreenState, now: Date = Date()) -> Bool {
    guard cover == .numberKeypad, refusal() == nil else { return false }
    let action = input.click(x: x, y: y, on: screen, now: now)
    guard action != .pass else { return false }
    perform(action)
    return true
  }

  private func perform(_ action: KeypadInput.Action) {
    switch action {
    case .kept, .pass:
      break
    case .beep:
      beep()
    case .send(let value):
      queued = true
      writtenAt = nil
      late = false
      sentAfterClosing = input.closingPassed
      send(value)
    case .tapErase:
      tapErase()
    case .cancel:
      cancel()
    }
    redraw()
  }

  private func redraw() {
    let text = input.keypad == nil ? nil : input.shown
    guard text != drawn else { return }
    drawn = text
    show(text.flatMap { input.keypad?.overlay($0) })
  }

  /// A new picture, `cover` read from it: the tinySA's own line followed, and anything but a number keypad ends the
  /// typing (a value sent and not yet typed taken back: `sent` says it didn't go).
  func picture(_ screen: Snapshot?, cover: ScreenState, now: Date = Date()) {
    switch input.picture(screen, cover: cover, now: now) {
    case .keypad:
      break
    case .gone:
      refusalSaid = false
      writtenAt = nil
      if queued { withdraw() }
    case .changed:
      flash(Self.changedThere)
    }
    redraw()
  }

  /// What's typed dropped, quietly: Escape, a replay, the picture stopping, clicks turned off, a program taking hold. A
  /// value sent and not yet typed is taken back.
  func drop() {
    if queued {
      queued = false
      withdraw()
    }
    writtenAt = nil
    late = false
    sentAfterClosing = false
    input.drop()
    refusalSaid = false
    redraw()
  }

  /// Whether the value went: if it didn't (the keypad closed first, the analyzer gone, taken back as late), the window
  /// says so, unless a click passed on before it closed the keypad. If it did, `check` looks again `closeWithin` after
  /// `now`.
  func sent(_ went: Bool, now: Date = Date()) {
    guard queued else { return }
    queued = false
    guard !went else {
      writtenAt = now
      return
    }
    input.drop()
    redraw()
    if !sentAfterClosing { flash(late ? Self.notInTime : Self.notSent) }
  }

  /// A look after the value was sent: not typed on the tinySA's console `writeWithin` after Return, it's taken back
  /// (the session's answer, `sent`, says what came of it). Typed, and the keypad still open `closeWithin` after that,
  /// the window says so and drops it.
  func check(now: Date = Date()) {
    guard let sentAt = input.sentAt else { return }
    if queued {
      guard !late, now.timeIntervalSince(sentAt) >= Self.writeWithin else { return }
      late = true
      withdraw()
      return
    }
    guard let writtenAt, now.timeIntervalSince(writtenAt) >= Self.closeWithin else { return }
    drop()
    flash(Self.keptOpen)
  }

  /// Whether the window holds a value for the keypad: typed, on its way, or the keypad being cancelled.
  var holdsValue: Bool { input.entry != nil || queued }

  /// The keypad's cancel is over (it closed, or Escape's limits stopped it): the tinySA's own line shows again.
  func cancelEnded() {
    input.cancelEnded()
    redraw()
  }
}
