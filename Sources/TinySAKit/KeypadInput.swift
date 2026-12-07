import Foundation

/// The window's side of the tinySA's open number keypad: keys typed on the Mac, clicks on its picture, and what its
/// own value line shows in each picture (`NumberKeypad.typed`).
///
/// Until a key is typed, clicks are the tinySA's, touches as before, and the window follows the tinySA's line: read
/// from the pictures, with each click passed on applied as the firmware applies it (`NumberKeypad.after`), so a key
/// typed right after a click goes on from it before the picture shows it. From the first key typed, the window holds
/// the value (`entry`), started from that line, and draws it over the line (`shown`): a click on a digit, the period,
/// the minus or the erase key edits it, a unit key (×1, ENT) sets it with that unit, a blank key or the line itself
/// does nothing (as on the tinySA), and none of those clicks reaches the tinySA. Return sets it as ×1 does. `text`
/// replaces the tinySA's own line, so what's drawn is what's set. The value stays the window's until it's set, the
/// keypad closes, Escape, or the tinySA's own line changes in a way the window's clicks don't explain (a touch on the
/// tinySA's own screen): the line is the tinySA's again then.
public struct KeypadInput: Sendable {
  /// A key that means something on a number keypad.
  public enum Key: Equatable, Sendable {
    case character(Character)
    case erase
    case enter
  }

  /// What a key or a click comes to.
  public enum Action: Equatable, Sendable {
    /// The window's, with nothing for the tinySA (what's drawn over the line may have changed: `shown`).
    case kept
    /// Refused: the system beep.
    case beep
    /// `text VALUE`, which sets the value as a unit key does and closes the keypad.
    case send(String)
    /// The click is the tinySA's: its touch and release, as before.
    case pass
    /// One tap on the keypad's erase key: the tinySA's own last character erased, or its keypad cancelled.
    case tapErase
    /// The keypad cancelled with its erase key, tapped until it closes (Escape's way), the tinySA's own characters
    /// first.
    case cancel
  }

  /// What a picture showed.
  public enum Seen: Equatable, Sendable {
    /// A number keypad still.
    case keypad
    /// No number keypad: everything dropped.
    case gone
    /// The tinySA's own line changed in a way the window's clicks don't explain, under a value typed here: the value
    /// dropped, the line the tinySA's again.
    case changed
  }

  /// The keypad, read from the first picture of it drawn whole.
  public private(set) var keypad: NumberKeypad?
  /// The value the window holds, from the first key typed until the keypad closes: nil until then.
  public private(set) var entry: KeypadEntry?
  /// What the tinySA's own line holds once the clicks passed on to it are taken: nil when it couldn't be read.
  public private(set) var line: String?
  /// The line as the last picture read showed it.
  private var seen: String?
  /// The line after each click passed on, not yet seen in a picture.
  private var pending: [String] = []
  /// When a click was passed on with the keypad not read: what it changes on the line isn't known.
  private var untrackedAt: Date?
  /// When the value went (Return, a unit key), until the keypad closes.
  public private(set) var sentAt: Date?
  /// When a click that closes the keypad (a unit key, the erase key on an empty line), or ⌫'s tap on that erase key,
  /// was passed on.
  private var closingAt: Date?
  /// The keypad being cancelled with its erase key.
  public private(set) var cancelling = false
  /// Glyphs of every keypad read, for a keypad with no key for a digit (SCALE's 1-2-5 keys).
  private var known: [Character: [Bool]] = [:]
  /// When the erase key was last tapped for ⌫, and whether a picture has come since that shows what it did.
  private var erasedAt: Date?
  private var erasedShown = true

  /// The erase key is tapped for ⌫ once at a time: again only once a picture after its release (the touch is held
  /// 0.4 s) shows what it did, or after `eraseAgain` with none. ⌫ held down repeats nothing on the tinySA: with the
  /// keypad closed by one tap, the next would land on the graph and open a menu.
  public static let eraseShown: TimeInterval = 0.45
  public static let eraseAgain: TimeInterval = 1.5
  /// How long after a click that closes the keypad (or ⌫'s tap) more clicks are the window's (the second of a double
  /// click), so they don't land on the graph behind it. Long enough for the keypad to close, short enough to click
  /// again if the tinySA missed the tap.
  public static let closing: TimeInterval = 1
  /// How long after such a click keys are refused, so Return pressed after a unit key doesn't send the value again
  /// into a keypad that's closing: longer, as the click's tap may wait behind taps clicked before it (half a second
  /// each) to reach the tinySA. The keypad leaving the picture ends it sooner.
  public static let closingKeys: TimeInterval = 3
  /// How long a click passed on with the keypad not read may take to show on the line.
  public static let untracked: TimeInterval = 2

  public init() {}

  /// The value typed so far, for VoiceOver: nil while none is.
  public var typedText: String? { entry.flatMap { $0.isEmpty ? nil : $0.text } }

  /// Whether the pictures have shown every click passed on to the tinySA.
  public var caughtUp: Bool { pending.isEmpty && untrackedAt == nil }

  /// Whether a click that closes the keypad was passed on (or ⌫'s tap on its erase key): a value sent after it that
  /// doesn't go found the keypad closed by it, with what it set.
  public var closingPassed: Bool { closingAt != nil }

  /// What the window draws over the keypad's line: the value it holds, "" for a blank line over characters of the
  /// tinySA's own it doesn't hold, nil for the tinySA's own line.
  public var shown: String? {
    guard let entry else { return nil }
    if !entry.isEmpty { return entry.text }
    return line == "" ? nil : ""
  }

  // MARK: Pictures

  /// A new picture, `cover` read from it.
  public mutating func picture(_ screen: Snapshot?, cover: ScreenState, now: Date = Date()) -> Seen {
    if let erasedAt, now.timeIntervalSince(erasedAt) >= Self.eraseShown { erasedShown = true }
    if let untrackedAt, now.timeIntervalSince(untrackedAt) >= Self.untracked { self.untrackedAt = nil }
    guard cover == .numberKeypad else {
      drop()
      return .gone
    }
    guard let screen, let keypad = read(screen), let shows = keypad.typed(on: screen) else { return .keypad }
    defer { settle() }
    guard let seen else {
      follow(shows)
      return .keypad
    }
    // Its own taps (the cancel's), or the value on its way: the keypad is closing.
    if cancelling || sentAt != nil {
      self.seen = shows
      return .keypad
    }
    if let taken = pending.firstIndex(of: shows) {  // clicks passed on, seen up to this one
      pending.removeFirst(taken + 1)
      self.seen = shows
      return .keypad
    }
    if shows == seen { return .keypad }  // clicks still on their way, or one the tinySA missed
    if untrackedAt != nil {  // a click passed on with the keypad not read yet
      follow(shows)
      return .keypad
    }
    // A touch on the tinySA's own screen, or its lever.
    follow(shows)
    guard entry != nil else { return .keypad }
    entry = nil
    return .changed
  }

  /// The tinySA's line as a picture shows it, all clicks passed on taken.
  private mutating func follow(_ shows: String) {
    seen = shows
    line = shows
    pending = []
  }

  /// The keypad read from the picture once, its line with it.
  private mutating func read(_ screen: Snapshot?) -> NumberKeypad? {
    if let keypad { return keypad }
    guard let screen, let keypad = NumberKeypad.of(screen, known: known) else { return nil }
    known = keypad.glyphs
    self.keypad = keypad
    if let shows = keypad.typed(on: screen) { follow(shows) }
    return keypad
  }

  /// A value emptied over an empty line of the tinySA's is no value: the tinySA's own line shows, clicks are its own.
  private mutating func settle() {
    if let entry, entry.isEmpty, line == "", !cancelling, sentAt == nil { self.entry = nil }
  }

  /// The value the window starts with: the tinySA's own line, or nothing when it can't be read (drawn over the line,
  /// so what shows is what's set).
  private func start(_ keypad: NumberKeypad) -> KeypadEntry {
    line.flatMap { KeypadEntry(layout: keypad.layout, typed: $0) } ?? KeypadEntry(layout: keypad.layout)
  }

  // MARK: Keys

  /// A key typed while the picture `screen` shows the keypad: nil when it isn't the keypad's (the window's to do with
  /// as it would). `repeated`: held down, the Mac repeating it.
  public mutating func key(_ key: Key, on screen: Snapshot?, repeated: Bool = false, now: Date = Date()) -> Action? {
    if sentAt != nil || cancelling { return .beep }  // the keypad closing
    // A click that closes the keypad just passed on: the keypad is closing, a key typed now would be lost, and Return
    // would send the value its unit key set again, to a keypad that's gone by the time it's written.
    if let closingAt, now.timeIntervalSince(closingAt) < Self.closingKeys { return repeated ? .kept : .beep }
    defer { settle() }
    let keypad = read(screen)
    switch key {
    case .character(let character):
      guard let keypad else { return nil }
      var typed = entry ?? start(keypad)
      guard typed.type(character), keypad.draws(typed.text) else { return .beep }
      entry = typed
      return .kept
    case .erase:
      if var typed = entry, typed.erase() {
        entry = typed
        return .kept
      }
      if entry == nil, let line, !line.isEmpty, let keypad,
        var typed = KeypadEntry(layout: keypad.layout, typed: line), typed.erase()
      {
        entry = typed  // the tinySA's own characters, the window's from now on
        return .kept
      }
      if entry != nil {
        // A blank line drawn over characters of the tinySA's: they go, and the keypad with them.
        cancelling = true
        return .cancel
      }
      // Nothing typed anywhere (or the line not read): the keypad's own erase key, as on the tinySA.
      let waiting = erasedAt.map { !erasedShown && now.timeIntervalSince($0) < Self.eraseAgain } ?? false
      if repeated || waiting { return .kept }
      erasedAt = now
      erasedShown = false
      passed(.erase, now: now)
      return .tapErase
    case .enter:
      if let entry {
        guard entry.command != nil else { return .beep }
        sentAt = now
        return .send(entry.text)
      }
      // The tinySA's own characters, set as its ×1 key would.
      guard let line, let keypad, let typed = KeypadEntry(layout: keypad.layout, typed: line),
        typed.command != nil
      else { return .beep }  // the tinySA's ×1 on an empty line would set 0
      entry = typed
      sentAt = now
      return .send(typed.text)
    }
  }

  // MARK: Clicks

  /// A press on the picture at a pixel of the tinySA's screen (`x`, `y`) while it shows the keypad. `.pass` sends it
  /// on as a touch; anything else is the window's, its release too.
  public mutating func click(x: Int, y: Int, on screen: Snapshot?, now: Date = Date()) -> Action {
    // The value on its way, the keypad being cancelled, or a click that closes it just passed on: the keypad is
    // closing, and the click (a double click's second) would land on the graph behind it.
    if sentAt != nil || cancelling { return .kept }
    if let closingAt, now.timeIntervalSince(closingAt) < Self.closing { return .kept }
    defer { settle() }
    guard let keypad = read(screen) else {
      untrackedAt = now
      return .pass
    }
    let key = keypad.layout.key(atX: x, y: y)
    guard var typed = entry else {
      passed(key, now: now)
      return .pass
    }
    switch key {
    case .characters(let characters):
      guard typed.click(characters), keypad.draws(typed.text) else { return .beep }
      entry = typed
      return .kept
    case .erase:
      return self.key(.erase, on: screen, now: now) ?? .kept
    case .unit(let unit):
      guard typed.finish(unit: unit) else { return .beep }
      entry = typed  // drawn and read out as it's set
      sentAt = now
      return .send(typed.text)
    case .none:
      return .kept  // as on the tinySA: nothing
    }
  }

  /// A click or tap passed on to the tinySA: its line followed.
  private mutating func passed(_ key: NumberKeypad.Key, now: Date) {
    if case .unit = key {
      closingAt = now
      return
    }
    guard let line else {
      if key != .none { untrackedAt = now }
      return
    }
    guard let after = NumberKeypad.after(key, on: line) else {
      closingAt = now
      return
    }
    if after != line {
      pending.append(after)
      self.line = after
    }
  }

  // MARK: The end

  /// The keypad's cancel is over: it closed, or it didn't and the tinySA's own line shows again.
  public mutating func cancelEnded() {
    guard cancelling else { return }
    cancelling = false
    entry = nil
  }

  /// Everything dropped, the keypad's reading with it: Escape, the keypad gone, the value not sent. Glyphs are kept.
  public mutating func drop() {
    let glyphs = known
    self = KeypadInput()
    known = glyphs
  }
}
