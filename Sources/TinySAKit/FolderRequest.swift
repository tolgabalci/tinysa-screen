import Foundation

/// What the store edition's program in Liquid Glass asks the app's main program for (`FolderHelper`): macOS lets only a
/// program signed for it show the folder panel, and make a bookmark that lasts to a folder the person picked. The second
/// copy (`LookChoice`) can't be signed for either, and may only use the folders.
public struct FolderRequest: Codable, Equatable, Sendable {
  public enum Kind: String, Codable, Sendable {
    /// The folder panel, for the person to pick a folder in.
    case pick
    /// A folder the asking program may use now, dropped on it or typed: a bookmark to it that lasts.
    case keep
    /// Withdrawn before it was taken: whoever takes it has nothing to do, and quits.
    case nothing
  }

  public let id: String
  public let kind: Kind
  /// For `pick`, the folder the panel starts at.
  public let start: String?
  /// For `pick`, the window the panel goes over.
  public let over: CGRect?
  /// For `keep`, a bookmark that passes on the asking program's leave to use the folder.
  public let folder: Data?

  public init(
    _ kind: Kind, id: String = UUID().uuidString, start: String? = nil, over: CGRect? = nil, folder: Data? = nil
  ) {
    self.id = id
    self.kind = kind
    self.start = start
    self.over = over
    self.folder = folder
  }
}

/// The main program's answer: the folder, or none when the panel was cancelled or the folder couldn't be kept.
public struct FolderAnswer: Codable, Equatable, Sendable {
  public struct Folder: Codable, Equatable, Sendable {
    public let bookmark: Data?
    public let path: String?
  }

  public let id: String
  public let chosen: Folder?

  public init(id: String, folder: SaveFolder?) {
    self.id = id
    chosen = folder.map { Folder(bookmark: $0.bookmark, path: $0.path) }
  }

  public var folder: SaveFolder? { chosen.map { SaveFolder(bookmark: $0.bookmark, path: $0.path) } }
}

/// Where a request is left and answered: a folder in the app's container, which both programs share.
///
/// A request counts only while the program that left it runs: it holds a lock on the file, which macOS lets go however
/// the program ends. So one left behind never keeps the app from opening as usual, with no clock and no process number
/// to go by. The one that takes a request holds a lock too, so the asking program knows when it has gone.
public struct FolderDesk: Sendable {
  let place: URL

  public init(_ place: URL) { self.place = place }

  private var requestFile: URL { place.appendingPathComponent("request") }
  private var answerFile: URL { place.appendingPathComponent("answer") }
  private var helperFile: URL { place.appendingPathComponent("helper") }

  /// A file open and locked for as long as this is held.
  public final class Hold: @unchecked Sendable {
    fileprivate let file: Int32
    fileprivate init(_ file: Int32) { self.file = file }
    deinit { close(file) }
  }

  /// The file open, not passed on to a program this one starts or hands over to: a lock would go with it.
  private static func opened(_ url: URL, _ flags: Int32) -> Hold? {
    let file = open(url.path, flags | O_CLOEXEC | O_NOFOLLOW, 0o600)
    return file < 0 ? nil : Hold(file)
  }

  /// Whether the lock on the file was free, and is this one's now.
  private static func locks(_ hold: Hold) -> Bool { flock(hold.file, LOCK_EX | LOCK_NB) == 0 }

  // MARK: The asking program

  /// Leaves a request, in place of one there. It stands while what this returns is held.
  public func post(_ request: FolderRequest) throws -> Hold {
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    try? FileManager.default.removeItem(at: answerFile)
    // Whole and locked before it has its name: never seen half written.
    let draft = place.appendingPathComponent("draft \(UUID().uuidString)")
    try JSONEncoder().encode(request).write(to: draft)
    guard let hold = Self.opened(draft, O_RDWR), Self.locks(hold), rename(draft.path, requestFile.path) == 0 else {
      try? FileManager.default.removeItem(at: draft)
      throw CocoaError(.fileWriteUnknown)
    }
    return hold
  }

  /// Nobody has taken the request yet.
  public var isWaiting: Bool { FileManager.default.fileExists(atPath: requestFile.path) }

  /// The program that took the request still runs.
  public var helperIsThere: Bool {
    guard let hold = Self.opened(helperFile, O_RDWR) else { return false }
    return !Self.locks(hold)
  }

  /// The answer to that request, once it's there.
  public func answer(to id: String) -> FolderAnswer? {
    guard let data = try? Data(contentsOf: answerFile),
      let answer = try? JSONDecoder().decode(FolderAnswer.self, from: data), answer.id == id
    else { return nil }
    return answer
  }

  // MARK: The main program

  /// A request taken: this program's to answer.
  public struct Taken: Sendable {
    public let request: FolderRequest
    let asking: Hold
    let helper: Hold

    /// The program that asked still runs and wants the answer.
    public var isWanted: Bool {
      guard flock(asking.file, LOCK_EX | LOCK_NB) == 0 else { return true }
      return false
    }
  }

  /// The request there, if a program that runs left it: once, for one taker. Anything else there is cleared away.
  /// One that finds another still answering waits for it to go, `patience` seconds at most.
  public func take(patience: TimeInterval = 2) -> Taken? {
    guard let first = Self.opened(requestFile, O_RDWR) else { return nil }
    if Self.locks(first) {  // whoever left it has gone
      try? FileManager.default.removeItem(at: requestFile)
      return nil
    }
    guard let helper = Self.opened(helperFile, O_RDWR | O_CREAT) else { return nil }
    let until = Date().addingTimeInterval(patience)
    while !Self.locks(helper) {
      guard Date() < until else { return nil }
      usleep(50_000)
    }
    let mine = place.appendingPathComponent("taken \(UUID().uuidString)")
    guard rename(requestFile.path, mine.path) == 0 else { return nil }  // another was first
    defer { try? FileManager.default.removeItem(at: mine) }
    guard let asking = Self.opened(mine, O_RDWR), !Self.locks(asking), let data = try? Data(contentsOf: mine),
      let request = try? JSONDecoder().decode(FolderRequest.self, from: data)
    else { return nil }
    return Taken(request: request, asking: asking, helper: helper)
  }

  public func answer(_ taken: Taken, with folder: SaveFolder?) throws {
    try JSONEncoder().encode(FolderAnswer(id: taken.request.id, folder: folder)).write(to: answerFile, options: .atomic)
  }
}
