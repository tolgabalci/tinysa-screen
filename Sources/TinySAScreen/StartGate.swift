import Foundation

/// The set-up made as the analyzer is found goes first: its read, then the check at launch and its question. Until
/// they're done, the reference level hold sends nothing, the markers the app places wait and the unit isn't listed.
/// Each would crowd the set-up's read (a busy tinySA answers seconds late), and a level the hold set before the check
/// would read as one set by hand. Set on the main thread, read from the frames' threads.
final class StartGate: @unchecked Sendable {
  struct State: Equatable {
    /// A tinySA the app can set up: its traces can be read and set.
    var analyzerReady = false
    /// From the analyzer found to the check at launch settled (asked and answered, or nothing to ask).
    var foundOpen = false
    /// A set-up under way (the found one, Reset, the check's Set Up).
    var settingUp = false
    /// The check at launch's question open, or its answer waiting on a quit.
    var launchCheckOpen = false
    /// The analyzer found while a program held it or a set-up was under way: its set-up made later.
    var foundWaiting = false

    var waiting: Bool { !analyzerReady || foundOpen || settingUp || launchCheckOpen || foundWaiting }
  }

  private let lock = NSLock()
  private var state = State()

  /// Whether the found set-up and its check are still under way.
  var waiting: Bool {
    lock.lock()
    defer { lock.unlock() }
    return state.waiting
  }

  /// Changes the state; true when that opened the gate.
  @discardableResult
  func update(_ change: (inout State) -> Void) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    let was = state.waiting
    change(&state)
    return was && !state.waiting
  }
}
