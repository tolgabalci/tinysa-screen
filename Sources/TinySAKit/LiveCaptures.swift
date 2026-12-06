import Foundation

/// Captures sent over the live screen with a drawing (`capture rle` sent as a drawing begins runs after it, between two
/// sweeps), and whether the one armed for a picture has come. One sent with an earlier drawing can still be on its way
/// as another is armed (the live screen back on after a job arms one, and a picture asked then arms its own): its screen
/// isn't the armed one's, and once it has come the stream no longer looks for a capture, so the armed one, sent with the
/// next drawing, is looked for again (`takeLookAgain`). Taken for the armed one, the earlier one let the armed one go
/// unseen, and the picture waited its time out and captured the paused way.
struct LiveCaptures {
  /// One armed to go as a drawing after this one (its number) begins.
  private(set) var dueAfter: Int?
  /// Whether the latest one armed has come.
  private(set) var came = false
  /// One came that wasn't the armed one, still to go: the stream looks for captures again.
  private var lookAgain = false

  /// One made ready to go as a drawing after `after` begins.
  mutating func arm(after: Int) {
    dueAfter = after
    came = false
  }

  /// Whether the armed one goes with the drawing begun (`started`, its number).
  func goes(with started: Int) -> Bool {
    dueAfter.map { started > $0 } ?? false
  }

  /// The armed one sent, with a drawing.
  mutating func sent() {
    dueAfter = nil
    came = false
  }

  /// A capture's whole screen came: the armed one's once it was sent, else one sent before it was armed.
  mutating func arrived() {
    if dueAfter == nil {
      came = true
    } else {
      lookAgain = true
    }
  }

  /// The armed one taken back, not sent.
  mutating func takeBack() {
    dueAfter = nil
  }

  /// After the stream was fed: whether it must look for a capture again (once). Never set from the parsing itself,
  /// which has the stream busy.
  mutating func takeLookAgain() -> Bool {
    defer { lookAgain = false }
    return lookAgain
  }
}
