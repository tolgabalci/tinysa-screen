import AppKit
import TinySAKit

/// A quit that waits for recordings to be saved: however long that takes on a busy Mac or for a long recording, the
/// app stays until they are, and says so on its window with Quit Now, for the person who chooses to lose what isn't
/// saved yet. Up to 1.7 the quit went on after 15 seconds and lost the GIF without a word.
@MainActor
final class QuitWait: NSObject {
  private let alert = NSAlert()
  private var sheetOn: NSWindow?
  private var quitNow: (() -> Void)?

  /// What's being saved, in the message's words.
  static func message(recording: Bool, programs: Bool) -> (title: String, detail: String) {
    let what =
      switch (recording, programs) {
      case (true, true): "the recording is saved and the programs' sessions are closed"
      case (true, false): "the recording is saved"
      case (false, _): "the programs' sessions are closed, their recordings saved and their closing commands sent"
      }
    return (
      "Saving before quitting",
      "\(Edition.name) quits as soon as \(what). Quit Now loses what isn't saved yet."
    )
  }

  /// Shown on `window` (or by itself, with the window hidden or showing a sheet already); `quitNow` once the person
  /// chooses Quit Now.
  func show(on window: NSWindow?, recording: Bool, programs: Bool, quitNow: @escaping () -> Void) {
    self.quitNow = quitNow
    let said = Self.message(recording: recording, programs: programs)
    alert.messageText = said.title
    alert.informativeText = said.detail
    let button = alert.addButton(withTitle: "Quit Now")
    if let window, window.isVisible, window.attachedSheet == nil {
      sheetOn = window
      alert.beginSheetModal(for: window) { [weak self] response in
        guard response == .alertFirstButtonReturn else { return }
        self?.chooseQuitNow()
      }
    } else {
      button.target = self
      button.action = #selector(quitNowClicked)
      alert.layout()
      // Over the main window, on its screen, hidden or not: `center()` puts it on the main screen, which with a second
      // display may be another than the one the window is on.
      if let window {
        let size = alert.window.frame.size
        let screens = NSScreen.screens.map(\.visibleFrame)
        alert.window.setFrameOrigin(Self.origin(of: size, over: window.frame, screens: screens))
      } else {
        alert.window.center()
      }
      alert.window.makeKeyAndOrderFront(nil)
    }
  }

  /// Where a window of `size` goes over `frame` (the main window's): centred on it a third of the way down, as an
  /// alert sits, inside the visible part of the screen it's most on (of `screens`).
  nonisolated static func origin(of size: NSSize, over frame: NSRect, screens: [NSRect]) -> NSPoint {
    let area = { (screen: NSRect) -> Double in
      let part = screen.intersection(frame)
      return part.isNull ? 0 : Double(part.width) * Double(part.height)
    }
    let screen = screens.max { area($0) < area($1) }.flatMap { area($0) > 0 ? $0 : nil } ?? screens.first ?? frame
    var origin = NSPoint(x: frame.midX - size.width / 2, y: frame.maxY - frame.height / 3 - size.height / 2)
    origin.x = min(max(origin.x, screen.minX), max(screen.minX, screen.maxX - size.width))
    origin.y = min(max(origin.y, screen.minY), max(screen.minY, screen.maxY - size.height))
    return origin
  }

  @objc private func quitNowClicked(_ sender: Any?) { chooseQuitNow() }

  private func chooseQuitNow() {
    let quit = quitNow
    quitNow = nil
    quit?()
  }

  /// Everything saved: the message taken away.
  func close() {
    quitNow = nil
    if let sheetOn, sheetOn.attachedSheet === alert.window {
      sheetOn.endSheet(alert.window, returnCode: .alertSecondButtonReturn)
    } else {
      alert.window.orderOut(nil)
    }
  }
}
