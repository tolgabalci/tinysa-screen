import AppKit
import XCTest

@testable import TinySAScreen

/// The questions that a quit settles (`QuitQuestions`). AppKit doesn't quit while a window shows a sheet with a choice
/// in it ("App termination blocked by modal sheet"): with the check at launch's question open, ⌘Q, a quit from another
/// app or the system, and SIGTERM did nothing, from 1.6.0 to 1.6.4, and so with any of the window's other questions
/// open, or a SwiftUI alert or sheet on another window. A window never shown takes no sheet, so the questions go on a
/// stand-in that does as a window does with them; the quit itself was measured with the app on the stand-in analyzer.
@MainActor
final class QuitQuestionsTests: XCTestCase {
  /// A window as its sheets go: one at a time, its question's answer given as it ends.
  private final class Window: SheetHost {
    var attachedSheet: NSWindow?
    private var answer: ((NSApplication.ModalResponse) -> Void)?

    func beginSheet(_ sheet: NSWindow, answer: @escaping (NSApplication.ModalResponse) -> Void) {
      attachedSheet = sheet
      self.answer = answer
    }

    func endSheet(_ sheetWindow: NSWindow, returnCode: NSApplication.ModalResponse) {
      guard sheetWindow === attachedSheet else { return }
      attachedSheet = nil
      answer?(returnCode)
    }
  }

  private func window() -> Window { Window() }

  /// A question as the window asks it, its answer kept.
  private func ask(_ first: String, _ second: String, on window: Window, _ kind: QuitQuestions.Kind?,
    of questions: QuitQuestions, answer: @escaping (NSApplication.ModalResponse) -> Void) -> NSAlert {
    let alert = NSAlert()
    alert.addButton(withTitle: first)
    alert.addButton(withTitle: second)
    if let kind { questions.showing(alert, kind, on: window) }
    window.beginSheet(alert.window) { response in
      questions.answered(alert)
      answer(response)
    }
    return alert
  }

  /// The check at launch's question is answered Not Now as a quit is asked, and no sheet is left to hold the quit.
  func testAQuitAnswersTheLaunchQuestionNotNow() {
    let questions = QuitQuestions()
    let window = window()
    var answer: NSApplication.ModalResponse?
    let alert = ask("Set Up", "Not Now", on: window, .launchCheck, of: questions) { answer = $0 }
    XCTAssertTrue(window.attachedSheet === alert.window, "the question is the window's sheet")
    XCTAssertFalse(questions.noProgramLeft(), "not the quit question")
    XCTAssertNil(answer)
    XCTAssertEqual(questions.answerBeforeQuitting(), ["the check at launch's question: Not Now"])
    XCTAssertEqual(answer, .alertSecondButtonReturn, "Not Now")
    XCTAssertTrue(questions.answeredForQuit(alert), "a quit's Not Now: the markers wait while it quits")
    XCTAssertFalse(questions.answeredForQuit(alert), "once")
    XCTAssertNil(window.attachedSheet, "nothing left for AppKit to stop the quit at")
    XCTAssertEqual(questions.answerBeforeQuitting(), [], "once")
    XCTAssertFalse(alert.window.isVisible, "never on the screen")
  }

  /// The quit question stays while a program uses the tinySA (a quit asked again doesn't answer it), and is answered
  /// Quit once none is left: the quit it held goes on.
  func testTheQuitQuestionIsAnsweredQuitOnceNoProgramIsLeft() {
    let questions = QuitQuestions()
    let window = window()
    var answer: NSApplication.ModalResponse?
    let alert = ask("Quit", "Cancel", on: window, .quit, of: questions) { answer = $0 }
    XCTAssertEqual(questions.answerBeforeQuitting(otherSheetsOn: [window]), [], "the person's to answer")
    XCTAssertTrue(window.attachedSheet === alert.window)
    XCTAssertNil(answer)
    XCTAssertTrue(questions.noProgramLeft())
    XCTAssertEqual(answer, .alertFirstButtonReturn, "Quit")
    XCTAssertNil(window.attachedSheet)
  }

  /// A question answered by the person is forgotten: a quit later finds nothing of it to answer.
  func testAQuestionAnsweredByThePersonIsForgotten() {
    let questions = QuitQuestions()
    let window = window()
    var answer: NSApplication.ModalResponse?
    let launch = ask("Set Up", "Not Now", on: window, .launchCheck, of: questions) { answer = $0 }
    window.endSheet(launch.window, returnCode: .alertFirstButtonReturn)  // Set Up, by the person
    XCTAssertEqual(answer, .alertFirstButtonReturn)
    XCTAssertFalse(questions.answeredForQuit(launch), "the person's answer")
    XCTAssertEqual(questions.answerBeforeQuitting(otherSheetsOn: [window]), [])
    XCTAssertFalse(questions.noProgramLeft())
    XCTAssertEqual(answer, .alertFirstButtonReturn, "as the person answered it")
  }

  /// A question before a change (Take the tinySA Back's, saving a band, Trace 1's) is answered Cancel by a quit:
  /// nothing sent to the tinySA, nothing saved, and the quit goes on.
  func testAQuitAnswersAChangeQuestionCancel() {
    let questions = QuitQuestions()
    for (first, name) in [("Ask to Release", "Take the tinySA Back's question"), ("Save", "saving a band")] {
      let window = window()
      var answer: NSApplication.ModalResponse?
      _ = ask(first, "Cancel", on: window, .change(name), of: questions) { answer = $0 }
      XCTAssertFalse(questions.noProgramLeft(), "not the quit question")
      XCTAssertNil(answer)
      XCTAssertEqual(questions.answerBeforeQuitting(otherSheetsOn: [window]), ["\(name): Cancel"])
      XCTAssertEqual(answer, .alertSecondButtonReturn, "Cancel")
      XCTAssertNil(window.attachedSheet)
    }
  }

  /// The quit question asked as the window closed is answered Cancel by a quit, which then asks it again as a quit
  /// (`AppDelegate.applicationShouldTerminate`). The one a quit asked is left for the person, and both are answered Quit
  /// once no program is left.
  func testTheQuitQuestionAskedAsTheWindowClosedIsAskedAgainByAQuit() {
    let questions = QuitQuestions()
    let window = window()
    var closing: NSApplication.ModalResponse?
    _ = ask("Quit", "Cancel", on: window, .closing, of: questions) { closing = $0 }
    XCTAssertEqual(
      questions.answerBeforeQuitting(otherSheetsOn: [window]), ["the quit question, as the window closed: asked again"])
    XCTAssertEqual(closing, .alertSecondButtonReturn, "Cancel: the window stays, the quit goes on")
    var quitting: NSApplication.ModalResponse?
    let asked = ask("Quit", "Cancel", on: window, .quit, of: questions) { quitting = $0 }
    XCTAssertEqual(questions.answerBeforeQuitting(otherSheetsOn: [window]), [], "a quit asked again leaves it")
    XCTAssertTrue(window.attachedSheet === asked.window)
    XCTAssertTrue(questions.noProgramLeft())
    XCTAssertEqual(quitting, .alertFirstButtonReturn)

    let other = self.window()
    var closed: NSApplication.ModalResponse?
    _ = ask("Quit", "Cancel", on: other, .closing, of: questions) { closed = $0 }
    XCTAssertTrue(questions.noProgramLeft(), "asked as the window closed: Quit too")
    XCTAssertEqual(closed, .alertFirstButtonReturn)
  }

  /// Another sheet on any window (SwiftUI's: the editor's Delete, Band List's Reset, Custom Span's band name) is ended
  /// as cancelled by a quit, after the questions; the quit question a quit asked is not.
  func testAQuitEndsOtherSheetsAsCancelled() {
    let questions = QuitQuestions()
    let main = window()
    var quitting: NSApplication.ModalResponse?
    let asked = ask("Quit", "Cancel", on: main, .quit, of: questions) { quitting = $0 }
    let editor = window()
    let sheet = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
    sheet.title = "Delete the recording?"
    var ended: NSApplication.ModalResponse?
    editor.beginSheet(sheet) { ended = $0 }
    let empty = window()
    XCTAssertEqual(
      questions.answerBeforeQuitting(otherSheetsOn: [main, editor, empty]),
      ["a sheet (Delete the recording?): cancelled"])
    XCTAssertEqual(ended, .cancel)
    XCTAssertNil(editor.attachedSheet)
    XCTAssertTrue(main.attachedSheet === asked.window, "the quit question left for the person")
    XCTAssertNil(quitting)
    XCTAssertTrue(questions.noProgramLeft())
  }
}
