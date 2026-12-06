import AppKit

/// The window's questions that a quit settles. AppKit doesn't quit while a window shows a sheet: `terminate` logs "App
/// termination blocked by modal sheet" and goes no further, without asking the app's delegate. So a question nobody is
/// there to answer holds every quit: ⌘Q, another app's or the system's (logging out, a Homebrew upgrade) and SIGTERM.
/// - The check at launch's question ("Set up the tinySA as recommended?") comes up by itself: a quit answers it Not
///   Now (`TinySAApplication`), and goes on.
/// - The quit question (programs using the tinySA) is answered Quit once no program is left to ask about.
@MainActor
final class QuitQuestions {
  enum Kind { case launchCheck, quit }

  private var shown: [(kind: Kind, alert: NSAlert, window: SheetHost)] = []

  /// `alert` about to be shown as a sheet on `window`.
  func showing(_ alert: NSAlert, _ kind: Kind, on window: SheetHost) {
    shown.append((kind, alert, window))
  }

  /// `alert` answered, by the person or here.
  func answered(_ alert: NSAlert) {
    shown.removeAll { $0.alert === alert }
  }

  /// A quit asked: the check at launch's question answered Not Now, its sheet gone, so the quit goes on. Whether there
  /// was one.
  @discardableResult
  func answerBeforeQuitting() -> Bool {
    end(.launchCheck, with: .alertSecondButtonReturn)
  }

  /// No program uses the tinySA any more: the quit question answered Quit, as nothing's left that it asks about.
  /// Whether there was one.
  @discardableResult
  func noProgramLeft() -> Bool {
    end(.quit, with: .alertFirstButtonReturn)
  }

  private func end(_ kind: Kind, with response: NSApplication.ModalResponse) -> Bool {
    guard let open = shown.first(where: { $0.kind == kind }) else { return false }
    answered(open.alert)
    guard open.window.attachedSheet === open.alert.window else { return false }
    open.window.endSheet(open.alert.window, returnCode: response)
    return true
  }
}

/// What a question's sheet is shown on: the window (a stand-in in the tests, as a window never shown takes no sheet).
@MainActor
protocol SheetHost: AnyObject {
  var attachedSheet: NSWindow? { get }
  func endSheet(_ sheetWindow: NSWindow, returnCode: NSApplication.ModalResponse)
}

extension NSWindow: SheetHost {}

/// The app, whose quit first settles the window's questions (`QuitQuestions`): AppKit doesn't quit past a sheet.
final class TinySAApplication: NSApplication {
  /// Called as a quit is asked, before AppKit looks for sheets.
  var beforeQuitting: (() -> Void)?

  /// ⌘Q, SIGTERM (main.swift) and the quit event all come here.
  override func terminate(_ sender: Any?) {
    beforeQuitting?()
    super.terminate(sender)
  }

  override func finishLaunching() {
    super.finishLaunching()
    // In place of AppKit's own, which looks for a sheet without going through `terminate`, and stops there.
    NSAppleEventManager.shared().setEventHandler(
      self, andSelector: #selector(quitEvent(_:withReplyEvent:)), forEventClass: AEEventClass(kCoreEventClass),
      andEventID: AEEventID(kAEQuitApplication))
  }

  /// A quit from another app or the system (logging out, a Homebrew upgrade): through `terminate`, as ⌘Q. `terminate`
  /// returns only when the quit didn't happen (the quit question answered Cancel): whoever asked is told so, as AppKit's
  /// own handler tells it, and logging out stops.
  @objc private func quitEvent(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
    terminate(nil)
    reply.setParam(NSAppleEventDescriptor(int32: Int32(userCanceledErr)), forKeyword: AEKeyword(keyErrorNumber))
  }
}
