import XCTest

@testable import TinySAKit

/// The folder panel's request and answer between the store edition's two programs (`FolderDesk`).
final class FolderRequestTests: XCTestCase {
  private var place: URL!
  private var desk: FolderDesk { FolderDesk(place) }
  private var request: URL { place.appendingPathComponent("request") }

  override func setUpWithError() throws {
    place = FileManager.default.temporaryDirectory.appendingPathComponent("tinysa-screen-desk-\(UUID().uuidString)")
  }

  override func tearDownWithError() throws { try? FileManager.default.removeItem(at: place) }

  /// A request is taken once, whole, and the folder comes back with its bookmark.
  func testAFolderPicked() throws {
    let asked = FolderRequest(.pick, start: "/Users", over: CGRect(x: 1, y: 2, width: 3, height: 4))
    let hold = try desk.post(asked)
    XCTAssertTrue(desk.isWaiting)
    var taken = desk.take()
    XCTAssertEqual(taken?.request, asked)
    XCTAssertFalse(desk.isWaiting)
    XCTAssertTrue(desk.helperIsThere)
    XCTAssertNil(desk.take(), "taken once: the app opened meanwhile opens as usual")
    XCTAssertNil(desk.answer(to: asked.id))
    XCTAssertEqual(taken?.isWanted, true)
    let folder = SaveFolder(bookmark: Data([1, 2]), path: "/Users/Shared")
    try desk.answer(XCTUnwrap(taken), with: folder)
    XCTAssertEqual(desk.answer(to: asked.id)?.folder, folder)
    XCTAssertNil(desk.answer(to: "another"))
    taken = nil
    XCTAssertFalse(desk.helperIsThere, "gone, however it ended")
    withExtendedLifetime(hold) {}
  }

  func testCancelled() throws {
    let asked = FolderRequest(.pick)
    let hold = try desk.post(asked)
    try desk.answer(XCTUnwrap(desk.take()), with: nil)
    let answer = try XCTUnwrap(desk.answer(to: asked.id))
    XCTAssertNil(answer.folder)
    withExtendedLifetime(hold) {}
  }

  /// The one asked goes with no answer, as when it's killed.
  func testNoAnswer() throws {
    let asked = FolderRequest(.keep, folder: Data([1]))
    let hold = try desk.post(asked)
    XCTAssertNotNil(desk.take())
    XCTAssertFalse(desk.isWaiting)
    XCTAssertFalse(desk.helperIsThere)
    XCTAssertNil(desk.answer(to: asked.id))
    withExtendedLifetime(hold) {}
  }

  /// A request whose program has gone never keeps the app from opening, and is cleared away.
  func testAStaleRequestIsIgnored() throws {
    XCTAssertNil(desk.take(), "nothing there")
    _ = try desk.post(FolderRequest(.pick))
    XCTAssertTrue(desk.isWaiting)
    XCTAssertNil(desk.take())
    XCTAssertFalse(desk.isWaiting)
  }

  func testTheAskingProgramGoesWhileThePanelIsOpen() throws {
    var hold: FolderDesk.Hold? = try desk.post(FolderRequest(.pick))
    let taken = try XCTUnwrap(desk.take())
    XCTAssertTrue(taken.isWanted)
    withExtendedLifetime(hold) {}
    hold = nil
    XCTAssertFalse(taken.isWanted)
  }

  /// Garbage and half a request are ignored, held by a running program or not.
  func testGarbageIsIgnored() throws {
    let whole = try JSONEncoder().encode(FolderRequest(.pick))
    for data in [Data(), Data("nonsense".utf8), whole.prefix(whole.count / 2)] {
      for held in [false, true] {
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try data.write(to: request)
        let file = open(request.path, O_RDWR)
        defer { close(file) }
        if held { XCTAssertEqual(flock(file, LOCK_EX | LOCK_NB), 0) }
        XCTAssertNil(desk.take(patience: 0))
        XCTAssertFalse(desk.isWaiting)
      }
    }
    try Data("nonsense".utf8).write(to: place.appendingPathComponent("answer"))
    XCTAssertNil(desk.answer(to: "any"))
  }

  /// One withdrawn is in the place of the one before, and an old answer goes as a new request is left.
  func testANewRequestReplacesTheOld() throws {
    let first = try desk.post(FolderRequest(.pick, id: "one"))
    try desk.answer(XCTUnwrap(desk.take()), with: nil)
    let second = try desk.post(FolderRequest(.pick, id: "two"))
    XCTAssertNil(desk.answer(to: "one"))
    let third = try desk.post(FolderRequest(.nothing))
    XCTAssertEqual(desk.take()?.request.kind, .nothing)
    withExtendedLifetime((first, second, third)) {}
  }

  /// A folder panel, or a bookmark that lasts, asked for in any other place would fail in the store edition's copy in
  /// Liquid Glass, with nothing to see: panels are made in `FolderPanel` alone.
  func testPanelsAreMadeInOnePlace() throws {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Sources")
    let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
    let calls = [
      "NSOpenPanel(": "FolderHelper.swift", "NSSavePanel(": "", ".fileImporter(": "", ".fileExporter(": "",
      ".fileMover(": "", "NSOpenPanel.init": "", "NSPrintOperation(": "", "NSPrintPanel(": "",
      "FolderPanel.make(": "FolderHelper.swift RecordingEditor.swift",
      "SaveFolder.chosen(": "FolderHelper.swift GIFController.swift EditorDemo.swift",
    ]
    var seen = 0
    for case let file as URL in files where file.pathExtension == "swift" {
      let text = try String(contentsOf: file, encoding: .utf8)
      seen += 1
      for (call, allowed) in calls where text.contains(call) {
        XCTAssertTrue(
          allowed.split(separator: " ").contains(Substring(file.lastPathComponent)),
          "\(file.lastPathComponent) has \(call)…): in the store edition's Liquid Glass it goes through FolderHelper")
      }
    }
    XCTAssertGreaterThan(seen, 50)
  }
}
