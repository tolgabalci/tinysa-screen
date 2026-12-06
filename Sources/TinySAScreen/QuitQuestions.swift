import AppKit

/// The questions that a quit settles. AppKit doesn't quit while a window shows a sheet with a choice in it: `terminate`
/// logs "App termination blocked by modal sheet" and goes no further, without asking the app's delegate. So a question
/// nobody is there to answer holds every quit: ⌘Q, another app's or the system's (logging out, a Homebrew upgrade) and
/// SIGTERM. A quit is no answer to any of them, so each is answered the way that changes nothing, and the quit goes on
/// (`TinySAApplication`):
/// - the check at launch's question ("Set up the tinySA as recommended?"): Not Now;
/// - a question before a change (Take the tinySA Back's two, saving a band, making Trace 1 live): Cancel;
/// - the quit question asked as the window closes: Cancel, and the quit asks it again as a quit, so logging out or
///   `kill` waits for its answer as any quit does while a program uses the tinySA;
/// - any other sheet, as SwiftUI shows them (the editor's Delete, Band List's Reset, Custom Span's band name): ended
///   as cancelled. A file panel holds no quit (measured: AppKit quits past one) and is left alone.
/// The quit question asked by a quit is the person's to answer while a program uses the tinySA, and is answered Quit
/// once no program is left to ask about.
@MainActor
final class QuitQuestions {
  enum Kind: Equatable {
    /// The check at launch's question: Not Now.
    case launchCheck
    /// A question before a change, named for the log: Cancel.
    case change(String)
    /// The quit question asked as the window closes: Cancel, and the quit asks it again.
    case closing
    /// The quit question asked by a quit.
    case quit
  }

  private var shown: [(kind: Kind, alert: NSAlert, window: SheetHost)] = []
  /// The questions a quit answered, until their own handlers ask (`answeredForQuit`).
  private var forQuit: Set<ObjectIdentifier> = []

  /// `alert` about to be shown as a sheet on `window`.
  func showing(_ alert: NSAlert, _ kind: Kind, on window: SheetHost) {
    shown.append((kind, alert, window))
  }

  /// `alert` answered, by the person or here.
  func answered(_ alert: NSAlert) {
    shown.removeAll { $0.alert === alert }
  }

  /// A quit asked: each question it settles answered and its sheet gone, then any other sheet on `windows` ended as
  /// cancelled, so the quit goes on. What was answered, for the log.
  @discardableResult
  func answerBeforeQuitting(otherSheetsOn windows: [SheetHost] = []) -> [String] {
    var said: [String] = []
    for open in shown where open.kind != .quit {
      if open.window.attachedSheet === open.alert.window { forQuit.insert(ObjectIdentifier(open.alert)) }
      switch open.kind {
      case .launchCheck:
        if end(open, with: .alertSecondButtonReturn) { said.append("the check at launch's question: Not Now") }
      case let .change(name):
        if end(open, with: .alertSecondButtonReturn) { said.append("\(name): Cancel") }
      case .closing:
        if end(open, with: .alertSecondButtonReturn) {
          said.append("the quit question, as the window closed: asked again")
        }
      case .quit: break
      }
    }
    let kept = Set(shown.map { ObjectIdentifier($0.alert.window) })
    for window in windows {
      guard let sheet = window.attachedSheet, !kept.contains(ObjectIdentifier(sheet)), !(sheet is NSSavePanel) else {
        continue
      }
      window.endSheet(sheet, returnCode: .cancel)
      said.append("a sheet (\(sheet.title.isEmpty ? String(describing: type(of: sheet)) : sheet.title)): cancelled")
    }
    return said
  }

  /// Whether a quit answered `alert`, not the person (once: its handler asks). A quit that's then cancelled leaves
  /// the answer as given, but what it means may wait for the quit: the check at launch's Not Now, given by a quit,
  /// doesn't count the tinySA's markers as the person's choice unless the quit is cancelled.
  func answeredForQuit(_ alert: NSAlert) -> Bool {
    forQuit.remove(ObjectIdentifier(alert)) != nil
  }

  /// No program uses the tinySA any more: the quit question answered Quit, as nothing's left that it asks about.
  /// Whether there was one.
  @discardableResult
  func noProgramLeft() -> Bool {
    let ended = shown.filter { $0.kind == .quit || $0.kind == .closing }.map { end($0, with: .alertFirstButtonReturn) }
    return ended.contains(true)
  }

  private func end(_ open: (kind: Kind, alert: NSAlert, window: SheetHost), with response: NSApplication.ModalResponse)
    -> Bool
  {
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

/// The app, whose quit first settles the questions (`QuitQuestions`): AppKit doesn't quit past a sheet.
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
