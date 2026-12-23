import XCTest

@testable import TinySAKit

final class SaveFolderTests: XCTestCase {
  private var root: URL!
  /// Stands in for the usual folder (the Desktop, the store's Downloads), so no test writes in the real one.
  private var desktop: URL!
  private let start = Date(timeIntervalSince1970: 1_792_000_000)

  override func setUpWithError() throws {
    root = FileManager.default.temporaryDirectory.appendingPathComponent("tinysa-screen-save-\(UUID().uuidString)")
    desktop = root.appendingPathComponent("Desktop", isDirectory: true)
    try FileManager.default.createDirectory(at: desktop, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: root)
  }

  private func folder(_ name: String) throws -> URL {
    let url = root.appendingPathComponent(name, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  private func same(_ a: URL, _ b: URL, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.resolvingSymlinksInPath().path, b.resolvingSymlinksInPath().path, file: file, line: line)
  }

  /// The Desktop, and in the store edition Downloads, the one folder its sandbox lets it write in unasked: where it
  /// is, and as the app says it.
  func testTheUsualFolder() {
    XCTAssertEqual(SaveFolder.usualURL(of: .download).lastPathComponent, "Desktop")
    XCTAssertEqual(SaveFolder.usualURL(of: .store).lastPathComponent, "Downloads")
    XCTAssertEqual(SaveFolder.usualName(of: .download), "Desktop")
    XCTAssertEqual(SaveFolder.usualName(of: .store), "Downloads")
    XCTAssertEqual(SaveFolder.usualURL, SaveFolder.usualURL(of: .current))
    XCTAssertEqual(SaveFolder.usualInWords, Edition.current == .store ? "Downloads" : "the Desktop")
    XCTAssertEqual(SaveFolder.scoped, Edition.current == .store)
    XCTAssertEqual(SaveFolder.home.path, NSHomeDirectory())
  }

  /// In the store edition's sandbox the bookmark carries leave to use the folder (made and found with the security
  /// scope), is followed when the folder is moved, and means the usual folder when it's gone, as in the download.
  /// These tests aren't in a sandbox, so they show that it's found and followed, not that the leave is needed.
  func testAFolderIsKeptWithLeaveToUseIt() throws {
    let chosen = try SaveFolder.chosen(try folder("Recordings"), usual: desktop, scoped: true)
    let place = chosen.place(usual: desktop, scoped: true)
    same(place.url, root.appendingPathComponent("Recordings"))
    XCTAssertNil(place.moved)
    let access = FolderAccess(place.url, scoped: true)
    try Data("gif".utf8).write(to: place.url.appendingPathComponent("a.gif"))
    access.close()
    access.close()  // closed once, however often it's asked

    let renamed = root.appendingPathComponent("Band recordings", isDirectory: true)
    try FileManager.default.moveItem(at: root.appendingPathComponent("Recordings"), to: renamed)
    let after = chosen.place(usual: desktop, scoped: true)
    same(after.url, renamed)
    XCTAssertNotNil(after.moved?.bookmark)
    try FileManager.default.removeItem(at: renamed)
    let gone = chosen.place(usual: desktop, scoped: true)
    same(gone.url, desktop)
    XCTAssertEqual(gone.missing, "Recordings")
  }

  func testTheUsualFolderIsTheDefault() {
    let place = SaveFolder.usual.place(usual: desktop)
    same(place.url, desktop)
    XCTAssertNil(place.missing)
    XCTAssertNil(place.moved)
  }

  func testChoosingTheUsualFolderIsTheDefault() throws {
    XCTAssertEqual(try SaveFolder.chosen(desktop, usual: desktop), .usual)
  }

  func testFilesGoToTheChosenFolder() throws {
    let recordings = try folder("Recordings")
    let chosen = try SaveFolder.chosen(recordings, usual: desktop)
    XCTAssertFalse(chosen.isUsual)
    let saved = try chosen.save(for: start, extension: "gif", usual: desktop) { try Data("gif".utf8).write(to: $0) }
    same(saved.url.deletingLastPathComponent(), recordings)
    XCTAssertEqual(saved.url.lastPathComponent, SaveFolder.fileName(for: start))
    XCTAssertEqual(saved.folder, "Recordings")
    XCTAssertNil(saved.instead)
  }

  func testAFolderMovedOrRenamedIsFollowed() throws {
    let chosen = try SaveFolder.chosen(try folder("Recordings"), usual: desktop)
    let renamed = root.appendingPathComponent("Band recordings", isDirectory: true)
    try FileManager.default.moveItem(at: root.appendingPathComponent("Recordings"), to: renamed)
    let place = chosen.place(usual: desktop)
    same(place.url, renamed)
    XCTAssertNil(place.missing)
    let moved = try XCTUnwrap(place.moved, "the bookmark to keep from now on")
    same(URL(fileURLWithPath: try XCTUnwrap(moved.path)), renamed)
    XCTAssertNil(moved.place(usual: desktop).moved)
  }

  func testAFolderThatIsGoneMeansTheUsualFolderAndSaysSo() throws {
    let recordings = try folder("Recordings")
    let chosen = try SaveFolder.chosen(recordings, usual: desktop)
    try FileManager.default.removeItem(at: recordings)
    let place = chosen.place(usual: desktop)
    same(place.url, desktop)
    XCTAssertEqual(place.missing, "Recordings")
    let saved = try chosen.save(for: start, extension: "png", usual: desktop) { try Data("png".utf8).write(to: $0) }
    same(saved.url.deletingLastPathComponent(), desktop)
    XCTAssertEqual(saved.instead, "Couldn't find the folder Recordings")
  }

  func testAFolderThrownAwayIsGoneThoughItsBookmarkFindsIt() throws {
    let chosen = try SaveFolder.chosen(try folder("Recordings"), usual: desktop)
    let trash = try folder(".Trash")
    try FileManager.default.moveItem(
      at: root.appendingPathComponent("Recordings"), to: trash.appendingPathComponent("Recordings"))
    let place = chosen.place(usual: desktop)
    same(place.url, desktop)
    XCTAssertEqual(place.missing, "Recordings")
  }

  func testAFolderThatCantBeWrittenToMeansTheUsualFolder() throws {
    let recordings = try folder("Recordings")
    let chosen = try SaveFolder.chosen(recordings, usual: desktop)
    let saved = try chosen.save(for: start, extension: "gif", usual: desktop) { url in
      if url.deletingLastPathComponent().lastPathComponent == "Recordings" { throw CocoaError(.fileWriteNoPermission) }
      try Data("gif".utf8).write(to: url)
    }
    same(saved.url.deletingLastPathComponent(), desktop)
    XCTAssertEqual(saved.instead, "Couldn't save to Recordings")
    XCTAssertTrue(FileManager.default.fileExists(atPath: saved.url.path))
  }

  func testWritingInTheUsualFolderFailingIsAnError() {
    XCTAssertThrowsError(
      try SaveFolder.usual.save(for: start, extension: "gif", usual: desktop) { _ in
        throw CocoaError(.fileWriteOutOfSpace)
      })
  }

  func testANewFileNeverReplacesOne() throws {
    let recordings = try folder("Recordings")
    let first = SaveFolder.newFile(in: recordings, for: start)
    try Data().write(to: first)
    let second = SaveFolder.newFile(in: recordings, for: start)
    XCTAssertNotEqual(first, second)
    XCTAssertTrue(second.lastPathComponent.hasSuffix(" (2).gif"), second.lastPathComponent)
  }

  /// A folder typed in the editor: from the home folder unless it starts with "/", made when it's new, and refused
  /// when it's a file or can't be written in.
  func testTypedFolders() throws {
    let home = try folder("home")
    let desktop = try folder("home/Desktop")
    let file = home.appendingPathComponent("notes.txt")
    try Data("x".utf8).write(to: file)
    let locked = try folder("home/Locked")
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
    func check(_ text: String, _ status: SaveFolder.Typed.Status, _ url: URL?, line: UInt = #line) {
      let typed = SaveFolder.typed(text, home: home)
      XCTAssertEqual(typed.status, status, text, line: line)
      XCTAssertEqual(typed.url?.path, url?.standardizedFileURL.path, text, line: line)
    }
    check("~", .ready, home)
    check("~/Desktop", .ready, desktop)
    check("  ~/Desktop/ ", .ready, desktop)
    check("Desktop", .ready, desktop)
    check(desktop.path, .ready, desktop)
    check("~/Band GIFs/915 MHz", .new, home.appendingPathComponent("Band GIFs/915 MHz"))
    check("~/notes.txt", .file, file)
    check("~/notes.txt/inside", .file, file.appendingPathComponent("inside"))
    check("~/Locked", .locked, locked)
    check("~/Locked/new", .locked, locked.appendingPathComponent("new"))
    check("/", .locked, URL(fileURLWithPath: "/"))
    check("   ", .empty, nil)
    XCTAssertTrue(SaveFolder.typed("~/Desktop", home: home).canSave)
    XCTAssertTrue(SaveFolder.typed("~/New", home: home).canSave)
    XCTAssertFalse(SaveFolder.typed("~/Locked", home: home).canSave)
  }

  /// Paths shown with the home folder as "~", as Finder's Go to Folder takes them.
  func testShortPaths() {
    let home = URL(fileURLWithPath: "/Users/someone")
    XCTAssertEqual(SaveFolder.shortPath(URL(fileURLWithPath: "/Users/someone/Desktop"), home: home), "~/Desktop")
    XCTAssertEqual(SaveFolder.shortPath(home, home: home), "~")
    XCTAssertEqual(SaveFolder.shortPath(URL(fileURLWithPath: "/Users/someone2/x"), home: home), "/Users/someone2/x")
    XCTAssertEqual(SaveFolder.shortPath(URL(fileURLWithPath: "/Volumes/Drive/GIFs"), home: home), "/Volumes/Drive/GIFs")
  }

  func testFileNamesAreTheMacsScreenRecordingStyleWhateverItsCalendar() {
    let name = SaveFolder.fileName(for: start, extension: "png")
    XCTAssertTrue(name.hasPrefix("tinySA 20"), name)
    let pattern = #"^tinySA \d{4}-\d{2}-\d{2} at \d{2}\.\d{2}\.\d{2}\.png$"#
    XCTAssertNotNil(name.range(of: pattern, options: .regularExpression), name)
  }

  /// The folder as chosen before it has its bookmark: used by its path, and the usual one is still the usual one.
  func testAFolderNotKeptYet() throws {
    let recordings = try folder("Recordings")
    let unkept = SaveFolder.unkept(recordings, usual: desktop)
    XCTAssertNil(unkept.bookmark)
    same(unkept.place(usual: desktop).url, recordings)
    XCTAssertTrue(unkept.isAt(recordings, usual: desktop))
    XCTAssertFalse(unkept.isAt(desktop, usual: desktop))
    XCTAssertEqual(SaveFolder.unkept(desktop, usual: desktop), .usual)
    XCTAssertTrue(SaveFolder.usual.isAt(desktop, usual: desktop))
  }
}
