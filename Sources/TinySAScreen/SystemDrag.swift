import AppKit
import os

/// The window's drag asked of macOS (`NSWindow.performDrag(with:)`) from a press a view held: the empty space around
/// the picture, a drag on the graph, a press the window claimed (`ScreenView`), and the side list's empty space
/// (`ListSpace`). All of them ask through here, so that a refusal is seen and logged. Nothing else differs: the
/// drag is macOS's own, and there's no other way of moving the window behind it.
///
/// macOS takes the drag over and `performDrag` comes back at once, the mouse still down, whether the drag began or
/// not (measured on macOS 27: within a few milliseconds of a drag that then moved the window). So a refusal shows only
/// afterwards: the pointer goes on with the button down and the window stays where it was. On 2026-12-11 macOS refused
/// every drag that way, for any app, and AppKit's only trace was "Window move completed without beginning".
/// Restarting the Mac cleared it.
@MainActor
enum SystemDrag {
  /// Where the press was.
  enum Place: String {
    case band = "the empty space around the picture"
    case graph = "the graph"
    case claimed = "a press the window claimed"
    case sideList = "the side list's empty space"
  }

  /// A drag macOS refused.
  struct Refusal: Equatable {
    var place: Place
    var frame: NSRect
    var screen: String
    /// How long `performDrag` took.
    var seconds: TimeInterval
    /// Which refusal since the app started.
    var count: Int

    /// How far the pointer went sideways with the button down, the window where it was.
    var travel: CGFloat = 0

    var message: String {
      "the window's drag was refused by macOS: the pointer went \(Int(travel.rounded())) points with the button down "
        + "and the window didn't move. Restarting the Mac fixed this before. The press was in \(place.rawValue), the "
        + "window at \(Int(frame.minX)), \(Int(frame.minY)), \(Int(frame.width)) × \(Int(frame.height)) on \(screen), "
        + "and performDrag took \(Int((seconds * 1000).rounded())) ms. Refusal \(count) since the app started."
    }
  }

  private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "window")

  /// macOS's own move, the mouse buttons down now (the left one is bit 0), the pointer on the screen, the time, and
  /// a look again later: tests give their own.
  static var perform: (NSWindow, NSEvent) -> Void = { $0.performDrag(with: $1) }
  static var buttonsDown: () -> Int = { NSEvent.pressedMouseButtons }
  static var pointer: () -> NSPoint = { NSEvent.mouseLocation }
  static var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
  static var later: (TimeInterval, @escaping @MainActor () -> Void) -> Void = { seconds, block in
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated(block) }
  }
  /// Told each refusal that's logged: for tests.
  static var logged: ((Refusal) -> Void)?

  /// How many drags macOS has refused since the app started.
  private(set) static var refusals = 0

  /// How often the window is looked at while the button is down, how far sideways the pointer goes before a window
  /// that hasn't moved may count as refused, and how long it must then stay unmoved. Sideways, since a window at the
  /// menu bar can't follow a drag up. The wait, since the window's own frame follows a drag that works a step
  /// behind: AppKit hears of the move about every 110 ms, and a look 0.1 s into a drag found the pointer 30 points
  /// on and the frame not yet changed.
  nonisolated static let looks: TimeInterval = 0.1
  nonisolated static let farEnough: CGFloat = 24
  nonisolated static let patience: TimeInterval = 0.5

  /// The window's drag from a press's mouse-down, in `place`. It's looked at again while the left button stays down.
  /// Refused: the pointer has been `farEnough` sideways for `patience` and the window's frame is as it was. A window
  /// that moved, a click let go and a press held in place aren't. The first refusal is logged as a fault, and then every tenth, so
  /// a Mac stuck that way doesn't fill the log.
  static func begin(_ window: NSWindow?, from down: NSEvent, in place: Place) {
    guard let window else { return }
    let before = window.frame
    let from = pointer()
    let started = uptime()
    perform(window, down)
    let took = uptime() - started
    look(at: window, before: before, from: from, place: place, took: took, farSince: nil)
  }

  private static func look(
    at window: NSWindow, before: NSRect, from: NSPoint, place: Place, took: TimeInterval, farSince: TimeInterval?
  ) {
    guard window.frame == before else { return }  // it moved: macOS has the drag
    let travel = abs(pointer().x - from.x)
    guard buttonsDown() & 1 != 0 else { return }  // let go where it was, or a click
    // Far enough now, since when: back near where it began starts the wait over.
    let since = travel >= farEnough ? farSince ?? uptime() : nil
    guard let since, uptime() - since >= patience else {
      return later(looks) { [weak window] in
        guard let window else { return }
        look(at: window, before: before, from: from, place: place, took: took, farSince: since)
      }
    }
    refusals += 1
    guard shouldLog(refusals) else { return }
    let screen = window.screen.map { "\($0.localizedName) (\(Int($0.frame.width)) × \(Int($0.frame.height)))" }
    let refusal = Refusal(
      place: place, frame: before, screen: screen ?? "no screen", seconds: took, count: refusals, travel: travel)
    log.fault("\(refusal.message, privacy: .public)")
    logged?(refusal)
  }

  /// Whether the `count`th refusal is logged: the first, and every tenth.
  nonisolated static func shouldLog(_ count: Int) -> Bool { count == 1 || count % 10 == 0 }

  /// The count from nothing, for tests.
  static func startOver() { refusals = 0 }
}
