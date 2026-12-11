import AppKit
import os

/// The window's drag asked of macOS (`NSWindow.performDrag(with:)`) from a press a view held: the empty space around
/// the picture, a drag on the graph, a press the window claimed (`ScreenView`), and the side list's empty space
/// (`ListSpace`). All of them ask through here, so that a refusal is seen and logged. Nothing else differs: the
/// drag is macOS's own, and there's no other way of moving the window behind it.
///
/// A working drag returns at the mouse-up, usually with the window moved. On 2026-12-11 macOS refused every one, for
/// any app: `performDrag` returned within about 20 ms with the mouse still down and the window where it was, and
/// AppKit's only trace was "Window move completed without beginning". Restarting the Mac cleared it.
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

    var message: String {
      "the window's drag was refused by macOS: it returned at once with the mouse still down and the window didn't "
        + "move. Restarting the Mac fixed this before. The press was in \(place.rawValue), the window at "
        + "\(Int(frame.minX)), \(Int(frame.minY)), \(Int(frame.width)) × \(Int(frame.height)) on \(screen), and "
        + "performDrag took \(Int((seconds * 1000).rounded())) ms. Refusal \(count) since the app started."
    }
  }

  private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "window")

  /// macOS's own move, the mouse buttons down now (the left one is bit 0) and the time: tests give their own.
  static var perform: (NSWindow, NSEvent) -> Void = { $0.performDrag(with: $1) }
  static var buttonsDown: () -> Int = { NSEvent.pressedMouseButtons }
  static var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
  /// Told each refusal that's logged: for tests.
  static var logged: ((Refusal) -> Void)?

  /// How many drags macOS has refused since the app started.
  private(set) static var refusals = 0

  /// The window's drag from a press's mouse-down, in `place`. Refused when it comes back with the left button still
  /// down and the window's frame as it was. A click let go, or a drag that ends where it began, comes back with the
  /// button up, and isn't one. The first refusal is logged as a fault, and then every tenth, so a Mac stuck that way
  /// doesn't fill the log.
  static func begin(_ window: NSWindow?, from down: NSEvent, in place: Place) {
    guard let window else { return }
    let before = window.frame
    let started = uptime()
    perform(window, down)
    guard buttonsDown() & 1 != 0, window.frame == before else { return }
    refusals += 1
    guard shouldLog(refusals) else { return }
    let screen = window.screen.map { "\($0.localizedName) (\(Int($0.frame.width)) × \(Int($0.frame.height)))" }
    let refusal = Refusal(
      place: place, frame: before, screen: screen ?? "no screen", seconds: uptime() - started, count: refusals)
    log.fault("\(refusal.message, privacy: .public)")
    logged?(refusal)
  }

  /// Whether the `count`th refusal is logged: the first, and every tenth.
  nonisolated static func shouldLog(_ count: Int) -> Bool { count == 1 || count % 10 == 0 }

  /// The count from nothing, for tests.
  static func startOver() { refusals = 0 }
}
