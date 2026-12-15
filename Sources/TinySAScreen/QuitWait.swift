import AppKit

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
      "tinySA Screen quits as soon as \(what). Quit Now loses what isn't saved yet."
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
      alert.window.center()
      alert.window.makeKeyAndOrderFront(nil)
    }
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
