import AppKit
import XCTest

@testable import TinySAScreen

/// The window's questions that a quit settles (`QuitQuestions`). AppKit doesn't quit while a window shows a sheet
/// ("App termination blocked by modal sheet"): with the check at launch's question open, ⌘Q, a quit from another app or
/// the system, and SIGTERM did nothing, from 1.6.0 to 1.6.4. A window never shown takes no sheet, so the questions go
/// on a stand-in that does as a window does with them; the quit itself was measured with the app on the stand-in
/// analyzer (in 1.6.4 and before this, "App termination blocked by modal sheet").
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
    XCTAssertTrue(questions.answerBeforeQuitting())
    XCTAssertEqual(answer, .alertSecondButtonReturn, "Not Now")
    XCTAssertNil(window.attachedSheet, "nothing left for AppKit to stop the quit at")
    XCTAssertFalse(questions.answerBeforeQuitting(), "once")
    XCTAssertFalse(alert.window.isVisible, "never on the screen")
  }

  /// The quit question stays while a program uses the tinySA (a quit asked again doesn't answer it), and is answered
  /// Quit once none is left: the quit it held goes on.
  func testTheQuitQuestionIsAnsweredQuitOnceNoProgramIsLeft() {
    let questions = QuitQuestions()
    let window = window()
    var answer: NSApplication.ModalResponse?
    let alert = ask("Quit", "Cancel", on: window, .quit, of: questions) { answer = $0 }
    XCTAssertFalse(questions.answerBeforeQuitting(), "the person's to answer while a program is there")
    XCTAssertTrue(window.attachedSheet === alert.window)
    XCTAssertNil(answer)
    XCTAssertTrue(questions.noProgramLeft())
    XCTAssertEqual(answer, .alertFirstButtonReturn, "Quit")
    XCTAssertNil(window.attachedSheet)
  }

  /// A question answered by the person is forgotten, and a sheet that isn't one of these (a program's hold to end, the
  /// person's own) is left alone.
  func testOnlyItsOwnOpenQuestionsAreAnswered() {
    let questions = QuitQuestions()
    let window = window()
    var answer: NSApplication.ModalResponse?
    let launch = ask("Set Up", "Not Now", on: window, .launchCheck, of: questions) { answer = $0 }
    window.endSheet(launch.window, returnCode: .alertFirstButtonReturn)  // Set Up, by the person
    XCTAssertEqual(answer, .alertFirstButtonReturn)
    var other: NSApplication.ModalResponse?
    let hold = ask("End Hold", "Cancel", on: window, nil, of: questions) { other = $0 }
    XCTAssertFalse(questions.answerBeforeQuitting())
    XCTAssertFalse(questions.noProgramLeft())
    XCTAssertTrue(window.attachedSheet === hold.window, "left as it was")
    XCTAssertNil(other)
    window.endSheet(hold.window, returnCode: .alertSecondButtonReturn)
  }
}
