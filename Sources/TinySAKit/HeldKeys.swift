import Foundation

/// Keys typed for a number keypad while the clicks that open it are still on their way to the tinySA (held up behind
/// other work, or not drawn yet), kept in order and typed on the keypad once it shows with every click before them
/// taken. Late is fine, lost never: on the bench (2026-12-15) M and Return typed while the clicks that opened CENTER
/// waited were dropped without a word. When the clicks went a while ago and no keypad came, they're dropped and said.
public struct HeldKeys: Equatable, Sendable {
  public private(set) var keys: [KeypadInput.Key] = []

  public init() {}

  /// What to do with the keys held, at a picture.
  public enum Next: Equatable, Sendable {
    case wait
    /// Typed on the keypad now, in order.
    case type([KeypadInput.Key])
    /// No keypad came: this many dropped, to be said.
    case drop(Int)
  }

  /// A key typed: true when it's held, as clicks are on their way and the picture shows no keypad, or keys are held
  /// already (it goes after them). A key held down, repeating, isn't held again.
  public mutating func typed(_ key: KeypadInput.Key, keypadShown: Bool, clicksOnTheirWay: Bool, repeated: Bool = false)
    -> Bool
  {
    guard !keys.isEmpty || (!keypadShown && clicksOnTheirWay) else { return false }
    if !repeated { keys.append(key) }
    return true
  }

  /// A picture: `clicksShown`, no click left to send and the last one long enough ago for its picture to show;
  /// `clicksLongGone`, so long ago that a keypad they opened would show.
  public mutating func picture(keypadShown: Bool, clicksShown: Bool, clicksLongGone: Bool) -> Next {
    guard !keys.isEmpty, clicksShown else { return .wait }
    if keypadShown {
      defer { keys = [] }
      return .type(keys)
    }
    guard clicksLongGone else { return .wait }
    defer { keys = [] }
    return .drop(keys.count)
  }

  /// Dropped quietly: a replay, the analyzer gone.
  public mutating func clear() { keys = [] }
}
