import TinySAKit

/// When the window reads the analyzer's set-up as its screen changes, told from each picture (`ScreenState`): once the
/// analyzer's own menu closes (TRACE may have been used there), and once its graph is back after the set-up made as it
/// was found, or a read, was put off. Those are put off while the analyzer waits on its screen (a keypad, or a screen
/// with no graph on it such as CONFIG › VERSION, `SetupKeeper.waitingScreen`), where the commands a read sends get no
/// answer.
struct SetupReads: Equatable {
  enum Due: Equatable {
    /// The set-up made as the analyzer was found (Trace 1 made live, then the check at launch), put off: made now. It
    /// reads the set-up itself.
    case found
    /// A read, and what asked for it (for the log).
    case read(String)
  }

  /// What the latest picture showed.
  private(set) var cover = ScreenState.graph
  /// The menu was left for a screen that isn't known (CONFIG › VERSION: the analyzer waits there for a touch and
  /// answers no read): it's closed once the graph is back.
  private var menuLeftForOther = false
  private var foundPutOff = false
  private var readPutOff = false

  /// The set-up made as the analyzer was found was put off.
  mutating func foundWasPutOff() { foundPutOff = true }

  /// A read (or a set-up, a program's too) was put off.
  mutating func readWasPutOff() { readPutOff = true }

  /// The analyzer gone: nothing put off is made for it (finding it again sets it up).
  mutating func forget() {
    foundPutOff = false
    readPutOff = false
  }

  /// A picture showing `cover`: what's due now, if anything. Only on the graph, and each once.
  mutating func picture(_ cover: ScreenState) -> Due? {
    let menuClosed = cover == .graph && (self.cover == .menu || (self.cover == .other && menuLeftForOther))
    menuLeftForOther = cover == .other && (self.cover == .menu || menuLeftForOther)
    self.cover = cover
    guard cover == .graph else { return nil }
    defer {
      foundPutOff = false
      readPutOff = false
    }
    if foundPutOff { return .found }
    if menuClosed { return .read("its menu closed") }
    if readPutOff { return .read("the graph back") }
    return nil
  }
}
