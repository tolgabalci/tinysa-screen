import Foundation
import TinySAKit

/// Escape's way back to the analyzer's graph, by its own touches: where `ScreenState` says (the number keypad's erase
/// key, a character a press, until the keypad has gone; the name keyboard's ←, held to clear the name, then pressed;
/// the file browser's X; the middle of a file it couldn't show; the graph beside a menu), each once the screen shows
/// what the touch before did, until the graph shows. A picture counts once the part touched has changed (the keypad,
/// which stays still while open; a menu's column, while the graph behind it sweeps on): through a feeder the next
/// picture may still be a sweep's from before the touch was typed. After `patience` without a change, it looks again.
/// At most `touches` touches in `limit` seconds, so a screen it doesn't know is never tapped on and on; a form or a
/// screen it doesn't know isn't touched at all. The Version screen, which any touch closes, is touched once. With
/// `keypadOnly` it ends quietly once the number keypad has gone (⌫ cancelling a keypad: what's behind it stays).
@MainActor
final class EscapeRun {
  nonisolated static let touches = 24
  nonisolated static let limit: TimeInterval = 15
  /// How long a touch's picture may take: through a feeder it comes with the next one, up to a second or so.
  nonisolated static let patience: TimeInterval = 2.5

  private let session: Session
  private let done: (String?) -> Void
  private let latest = LatestFrame()
  private var frames: UUID?
  private var timer: Timer?
  /// The touch before: what the screen showed, the part of it the touch should change, and when.
  private var touched: (state: ScreenState, part: [UInt32], at: Date)?
  private var count = 0
  private let started = Date()
  /// A long press still down, let go `ScreenState.longPress` after it began.
  private var held: (x: Int, y: Int)?
  /// The name keyboard's name was cleared (its ← held): the next ← closes it.
  private var nameCleared = false
  /// The Version screen was touched: never again.
  private var versionTouched = false
  /// The number keypad alone.
  private let keypadOnly: Bool

  /// Starts from `current`, the picture in the window; `done` is told how it ended: nil back on the graph, else why
  /// not, for a moment's note.
  init(session: Session, current: Snapshot?, keypadOnly: Bool = false, done: @escaping (String?) -> Void) {
    self.session = session
    self.keypadOnly = keypadOnly
    self.done = done
    if let current { latest.set(current, at: Date.distantPast) }
    let box = latest
    frames = session.onFrame { snapshot, time in box.set(snapshot, at: time) }
    let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.step() }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
    step()
  }

  /// Stops where it is: a click, or the pointer or the pen, takes the mouse back.
  func stop() {
    timer?.invalidate()
    timer = nil
    if let frames { session.removeFrameHandler(frames) }
    frames = nil
    if let held { session.release(x: held.x, y: held.y) }  // never left down
    held = nil
  }

  private func step() {
    guard timer != nil else { return }
    guard held == nil else { return }
    if count >= Self.touches || Date().timeIntervalSince(started) > Self.limit {
      finish("The tinySA is still showing another screen. Close it on the tinySA.")
      return
    }
    guard session.status.controllable, let (screen, _) = latest.get() else { return }
    let state = ScreenState.of(screen, tinySA: session.status.instrument != .nanoVNA)
    // Not shown yet; or between two screens, or on the Version screen whose clock changes the picture: looked at again.
    if let touched, Date().timeIntervalSince(touched.at) < Self.patience,
      state == .other || touched.state.touchedPart(of: screen) == touched.part
    {
      return
    }
    if keypadOnly, state != .numberKeypad {
      finish(nil)
      return
    }
    guard let touch = state.escapeTouch(on: screen, cleared: nameCleared), !(state == .other && versionTouched) else {
      if state == .graph {
        finish(count == 0 ? "Nothing to close on the tinySA." : nil)
      } else if versionTouched {
        finish("The tinySA is still showing another screen. Close it on the tinySA.")
      } else {
        finish("Escape can't close this screen. Close it on the tinySA.")
      }
      return
    }
    if state == .other { versionTouched = true }  // the Version screen: touched once
    session.touch(x: touch.x, y: touch.y)
    if touch.long {
      held = (touch.x, touch.y)
      DispatchQueue.main.asyncAfter(deadline: .now() + ScreenState.longPress) { [weak self] in
        guard let self, let held = self.held else { return }
        self.session.release(x: held.x, y: held.y)
        self.held = nil
        if state == .nameKeyboard { self.nameCleared = true }
        self.touched = (state, state.touchedPart(of: screen), Date())
      }
    } else {
      session.release(x: touch.x, y: touch.y)
      if state != .nameKeyboard { nameCleared = false }
    }
    touched = (state, state.touchedPart(of: screen), Date())
    count += 1
  }

  private func finish(_ message: String?) {
    stop()
    done(message)
  }
}

/// The latest picture and when it was drawn, from the session's thread to the main one.
private final class LatestFrame: @unchecked Sendable {
  private let lock = NSLock()
  private var frame: (Snapshot, Date)?

  func set(_ snapshot: Snapshot, at time: Date) {
    lock.lock()
    frame = (snapshot, time)
    lock.unlock()
  }

  func get() -> (Snapshot, Date)? {
    lock.lock()
    defer { lock.unlock() }
    return frame
  }
}
