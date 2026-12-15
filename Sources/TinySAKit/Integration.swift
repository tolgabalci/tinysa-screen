import CoreGraphics
import Foundation
import ImageIO

/// How other programs work alongside tinySA Screen (docs/INTEGRATION.md). A tinySA's USB console takes one program at
/// a time, so there are two ways:
///
/// - **Borrowing**: a program that needs the analyzer for a while writes its process ID and name to `~/.tinysa-busy`.
///   tinySA Screen lets go of the analyzer within half a second and says who has it; when the file is gone (or that
///   process has ended), it takes the analyzer back.
/// - **Feeding**: a program that keeps the analyzer itself (a monitor running all day, say) feeds tinySA Screen its
///   pictures: while `watching` in the feed folder is less than three seconds old (the app touches it every second
///   while open), it puts the screen in `screen.png` there, and what it is doing in `state.json`. A feeder whose process
///   runs comes first: the app shows its pictures and leaves the analyzer to it. One that says it passes taps on
///   (`"taps": true`) gets the window's clicks in `taps` there (`FeedTaps`) and types them on the analyzer. To set a
///   span or the analyzer's markers meanwhile, the app borrows the analyzer from it for a moment, as any program does
///   (`OwnBorrow`); and a feeder that follows the window's choice of the analyzer's own markers (`"markers"`) reads it
///   from `markers` there (`FeedMarkers`).
public enum Integration {
  /// The home folder the files are in (another one in tests).
  public internal(set) static var home = FileManager.default.homeDirectoryForCurrentUser
  #if DEBUG
    /// Another home folder for the files, for a debug build's checks with a stand-in feeder (TINYSA_SCREEN_HOME), which
    /// leave the real feeder and its analyzer alone.
    public static func useHome(_ folder: URL) { home = folder }
  #endif
  /// Borrowing: "PID name" of the program that asked for the analyzer.
  public static var borrowFile: URL { home.appendingPathComponent(".tinysa-busy") }
  /// Feeding: the folder with `watching`, `screen.png` and `state.json`.
  public static var feedFolder: URL { home.appendingPathComponent("Library/Caches/tinySA Screen", isDirectory: true) }
  public static var watchingFile: URL { feedFolder.appendingPathComponent("watching") }
  public static var pictureFile: URL { feedFolder.appendingPathComponent("screen.png") }
  public static var stateFile: URL { feedFolder.appendingPathComponent("state.json") }
  public static var tapsFile: URL { feedFolder.appendingPathComponent("taps") }
  /// Feeding: the window's choice of the analyzer's own markers, `on` or `off` (`FeedMarkers`).
  public static var markersFile: URL { feedFolder.appendingPathComponent("markers") }
  /// The name tinySA Screen borrows the analyzer under (`OwnBorrow`), which a feeder says it lent it to.
  public static let ownName = "tinySA Screen"
  /// Asking: the open app's control socket, for recordings, captures, screenshots and its status (docs/INTEGRATION.md).
  public static var controlSocket: URL { feedFolder.appendingPathComponent("control.sock") }
}

/// A program that asked to borrow the analyzer.
public struct BorrowRequest: Equatable, Sendable {
  public let pid: Int32
  public let name: String

  /// The current request: nil when there is none, it is this process's own, or the process that asked has ended.
  public static func current() -> BorrowRequest? {
    guard let text = try? String(contentsOf: Integration.borrowFile, encoding: .utf8) else { return nil }
    let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ", maxSplits: 1)
    guard let first = parts.first, let pid = Int32(first), pid != getpid(),
      isRunning(pid, wrote: Integration.borrowFile)
    else { return nil }
    let name = parts.count > 1 ? String(parts[1]) : "process \(pid)"
    return BorrowRequest(pid: pid, name: name)
  }
}

/// tinySA Screen borrowing the analyzer from the program that feeds its pictures, for a moment (a span to set, markers to
/// turn on or off), the way any program borrows it: its line in `~/.tinysa-busy` ("PID tinySA Screen"), the feeder
/// lets go and says it lent the analyzer to tinySA Screen, and the line goes once the work is done.
public enum OwnBorrow {
  /// Asks for the analyzer: false when another program's request stands (it goes first: wait for it to go) or the file
  /// can't be made. The file is made only where none stands (created exclusively, never renamed over another's), and a
  /// request left by a program that has ended is cleared first.
  public static func ask() -> Bool {
    if BorrowRequest.current() != nil { return false }
    let path = Integration.borrowFile.path
    // Written whole in a file of its own, then linked into place: the note appears with its words in it, and only
    // where none stands (a link, like an exclusive create, fails if one does).
    let part = path + ".\(getpid()).part"
    guard (try? "\(getpid()) \(Integration.ownName)\n".write(toFile: part, atomically: false, encoding: .utf8)) != nil
    else { return false }
    defer { unlink(part) }
    for _ in 0..<2 {
      if link(part, path) == 0 { return true }
      guard errno == EEXIST else { return false }
      if asked { return true }
      guard stale(path) else { return false }
      try? FileManager.default.removeItem(atPath: path)  // left by a program that has ended
    }
    return false
  }

  /// Whether the note at `path` was left by a program that has ended; one without a process ID in it yet (being
  /// written) counts only once it's a few seconds old.
  static func stale(_ path: String) -> Bool {
    let url = URL(fileURLWithPath: path)
    if let text = try? String(contentsOf: url, encoding: .utf8),
      let pid = text.split(whereSeparator: \.isWhitespace).first.flatMap({ Int32($0) })
    {
      return !isRunning(pid, wrote: url)
    }
    let written = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    return Date().timeIntervalSince(written ?? .distantPast) > 3
  }

  /// Whether the request in the file is this process's.
  public static var asked: Bool {
    guard let text = try? String(contentsOf: Integration.borrowFile, encoding: .utf8) else { return false }
    return text.split(whereSeparator: \.isWhitespace).first.flatMap { Int32($0) } == getpid()
  }

  /// Done: the request removed, if it is still this process's.
  public static func end() {
    if asked { try? FileManager.default.removeItem(at: Integration.borrowFile) }
  }
}

/// The window's choice of the analyzer's own markers, for a feeder that follows it (`markers` in the feed folder): `on`
/// when Peaks › tinySA Markers is chosen, `off` while the window shows its own peaks or none, so the two
/// never show together. A feeder that follows it says what it has done in its state.json (`"markers": "on"` or
/// `"off"`); one that doesn't leaves the analyzer's markers as they are. No file is `on`: a feeder's markers as they
/// were before the window said anything.
public enum FeedMarkers {
  /// Says it, replacing the file in one step (a feeder never reads half of it), when it changed.
  public static func want(_ on: Bool) {
    let word = on ? "on" : "off"
    if wanted == on, FileManager.default.fileExists(atPath: Integration.markersFile.path) { return }
    try? FileManager.default.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    try? (word + "\n").write(to: Integration.markersFile, atomically: true, encoding: .utf8)
  }

  /// What the window last said: true for `on`, and with no file.
  public static var wanted: Bool {
    guard let text = try? String(contentsOf: Integration.markersFile, encoding: .utf8) else { return true }
    return text.trimmingCharacters(in: .whitespacesAndNewlines) != "off"
  }
}

/// Whether the process that wrote `file` still runs: a process with that ID runs (one of another user counts too), and
/// it started before the file was written, so the ID wasn't handed to another process after the writer ended.
func isRunning(_ pid: Int32, wrote file: URL) -> Bool {
  guard pid > 0, kill(pid, 0) == 0 || errno == EPERM else { return false }
  guard let started = processStart(pid),
    let written = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
  else { return true }
  return started <= written.addingTimeInterval(1)
}

/// When a process started, from the kernel (sysctl), or nil if that can't be read.
func processStart(_ pid: Int32) -> Date? {
  var info = kinfo_proc()
  var size = MemoryLayout<kinfo_proc>.stride
  var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
  guard sysctl(&name, u_int(name.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
  let start = info.kp_proc.p_starttime
  return Date(timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000)
}

/// What a feeding program says it is doing (`state.json`).
public struct FeedState: Decodable, Equatable, Sendable {
  /// "holding" (pictures come while watched), "lent" (to `program`), "waiting" (for the analyzer) or "stopped".
  public let state: String
  public let program: String?
  /// The feeder's process: its pictures count while it runs.
  public let pid: Int32?
  /// The feeder's name, for the window's notes and the status ("Pictures from …").
  public let name: String?
  /// Whether it passes the window's clicks on to the analyzer as taps (`FeedTaps`).
  public let taps: Bool?
  /// What a feeder that follows the window's choice of the analyzer's own markers (`FeedMarkers`) has done: "on" (its
  /// markers, or the analyzer's, as it likes) or "off" (every marker off); nil from one that doesn't follow it.
  public let markers: String?
  /// How many of the window's clicks it has left out, too old to type (a click typed seconds late presses whatever the
  /// analyzer shows by then): the window says so as the count grows.
  public let tapsDropped: Int?

  /// Lent to tinySA Screen itself (`OwnBorrow`).
  public var lentToUs: Bool { state == "lent" && program == Integration.ownName }

  /// The feeder, when one runs: its state says so and its process is alive.
  public static func current() -> FeedState? {
    guard let data = try? Data(contentsOf: Integration.stateFile),
      let feed = try? JSONDecoder().decode(FeedState.self, from: data),
      feed.state != "stopped", let pid = feed.pid, isRunning(pid, wrote: Integration.stateFile)
    else { return nil }
    return feed
  }

  /// Tells a feeder someone is watching (every second while the window is open).
  public static func touchWatching() {
    let manager = FileManager.default
    let path = Integration.watchingFile.path
    if manager.fileExists(atPath: path) {
      try? manager.setAttributes([.modificationDate: Date()], ofItemAtPath: path)
    } else {
      try? manager.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
      manager.createFile(atPath: path, contents: Data())
    }
  }

  /// No one watches any more: the feeder can stop making pictures at once.
  public static func stopWatching() {
    try? FileManager.default.removeItem(at: Integration.watchingFile)
  }

  /// The latest picture and when it was made, when there is one.
  public static func picture(newerThan known: Date?) -> (CGImage, Date)? {
    let attributes = try? FileManager.default.attributesOfItem(atPath: Integration.pictureFile.path)
    guard let modified = attributes?[.modificationDate] as? Date, modified != known,
      let source = CGImageSourceCreateWithURL(
        Integration.pictureFile as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    return (image, modified)
  }
}

/// The window's clicks for a feeder that passes them on (`taps` in the feed folder): a line for each, the command for
/// the feeder to type and when it was clicked, in seconds since 1970 ("touch 240 160 1792452000.125"). The file is a
/// log that starts over: a new one when the app starts and when it grows past `limit`, so a feeder reads on from where
/// it was until the file is another one (docs/INTEGRATION.md).
public enum FeedTaps {
  static let limit = 64 * 1024

  /// An empty file in its place, in one step: a feeder reads the new one from its start.
  public static func startOver() {
    let manager = FileManager.default
    try? manager.createDirectory(at: Integration.feedFolder, withIntermediateDirectories: true)
    let part = Integration.feedFolder.appendingPathComponent(".taps.\(getpid()).part")
    guard manager.createFile(atPath: part.path, contents: Data()) else { return }
    if rename(part.path, Integration.tapsFile.path) != 0 { try? manager.removeItem(at: part) }
  }

  /// A command for the feeder to type ("touch 240 160", "release 240 160"), clicked at `date`.
  public static func add(_ command: String, at date: Date = Date()) {
    let path = Integration.tapsFile.path
    if let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int, size > limit {
      startOver()
    }
    let fd = open(path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
    guard fd >= 0 else { return }
    defer { close(fd) }
    let line = command + " " + String(format: "%.3f", date.timeIntervalSince1970) + "\n"
    _ = line.withCString { write(fd, $0, strlen($0)) }  // one write: a feeder reads whole lines
  }
}
