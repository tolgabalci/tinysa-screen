import Foundation

// The control socket, programs' way to the open app. Only the download has it (`Edition`): the store edition's build
// leaves this file out (Package.swift).

/// The open app's end of the control socket: a Unix-domain socket in the feed folder that only this user can open.
/// Each connection carries one request and gets one reply; the connection stays open while a recording runs, and
/// closing it cancels the recording.
public final class ControlServer: @unchecked Sendable {
  public enum Failure: Error, Equatable {
    case pathTooLong
    /// Another copy of the app answers there.
    case taken
    case system(String)
  }

  /// Answers a request; `isOpen` says whether the asking program still waits; `send` writes a line to it before the
  /// reply (a session's first line, and its events), false once it has gone.
  public typealias Handler = (
    _ request: ControlRequest, _ isOpen: @escaping () -> Bool, _ send: @escaping (ControlReply) -> Bool
  ) -> ControlReply
  /// Answers a request that came on `connection`: a session's further requests are read from it (`lines`).
  public typealias Serve = (_ request: ControlRequest, _ connection: ControlConnection) -> ControlReply

  private let path: URL
  private let serve: Serve
  private var listener: Int32 = -1
  /// Seconds between the spaces written while a request is worked on (`ConnectionWriter.keepingAlive`).
  private let keepAlive: TimeInterval

  public init(path: URL = Integration.controlSocket, keepAlive: TimeInterval = 10, serve: @escaping Serve) {
    self.path = path
    self.keepAlive = keepAlive
    self.serve = serve
  }

  public convenience init(path: URL = Integration.controlSocket, keepAlive: TimeInterval = 10, handler: @escaping Handler) {
    self.init(path: path, keepAlive: keepAlive) { request, connection in
      handler(request, connection.isOpen, connection.send)
    }
  }

  /// Starts answering. Writing to an asker that has gone would stop the process with SIGPIPE: the process ignores that
  /// signal from now on (the write fails instead), as servers do.
  public func start() throws {
    signal(SIGPIPE, SIG_IGN)
    try FileManager.default.createDirectory(
      at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
    if (try? ControlClient.connect(path)).map({ fd -> Bool in
      close(fd)
      return true
    }) == true {
      throw Failure.taken
    }
    unlink(path.path)
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw Failure.system(String(cString: strerror(errno))) }
    var address = try ControlClient.address(path)
    let previous = umask(0o077)  // the socket file: this user only
    let bound = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    umask(previous)
    guard bound == 0, listen(fd, 8) == 0 else {
      let message = String(cString: strerror(errno))
      close(fd)
      throw Failure.system(message)
    }
    listener = fd
    let thread = Thread { [weak self] in self?.accepting(fd) }
    thread.name = "tinySA Screen control"
    thread.start()
  }

  /// Stops answering and removes the socket.
  public func stop() {
    guard listener >= 0 else { return }
    let fd = listener
    listener = -1
    shutdown(fd, SHUT_RDWR)
    close(fd)
    unlink(path.path)
  }

  private func accepting(_ fd: Int32) {
    while true {
      let client = accept(fd, nil, nil)
      if client < 0 {
        if errno == EINTR { continue }
        return  // stopped
      }
      var uid: uid_t = 0
      var gid: gid_t = 0
      var on: Int32 = 1
      guard getpeereid(client, &uid, &gid) == 0, uid == getuid(),
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)) == 0
      else {
        close(client)  // another user's program, or one that has gone already
        continue
      }
      let thread = Thread { [serve, keepAlive] in
        defer { close(client) }
        let out = ConnectionWriter(fd: client)
        let reader = ControlClient.LineReader(fd: client)
        let reply: ControlReply
        var connection: ControlConnection?
        let read = reader.next(timeout: 5).map(ControlRequest.parse)
        if case .success(let request) = read {
          let open = ControlConnection(fd: client, writer: out, buffered: reader.takeBuffered())
          connection = open
          reply = out.keepingAlive(every: keepAlive) { serve(request, open) }
        } else if case .failure(let problem) = read {
          reply = problem
        } else {
          reply = .failure("Not a request. Send one line of JSON, such as {\"command\": \"status\"}.", code: .usage)
        }
        out.writeLast(reply.line() + "\n")  // nothing after it (a session's request answered late)
        connection?.finish()
      }
      thread.name = "tinySA Screen request"
      thread.start()
    }
  }
}

/// The asking end: sends a request to the open app and waits for its reply.
public enum ControlClient {
  /// The app's reply, or nil when the app isn't open (nothing answers at the socket). It waits `timeout` seconds, and
  /// longer while the app is still at it: the app writes a space every 10 s while it works on a request, and each
  /// byte gives it `quiet` seconds more (an app from before 1.6.0 writes none: `timeout` it is; nil: `timeout` at
  /// most, for a quick look). Ignores SIGPIPE from now on, like the server: an app that quits mid-request makes the
  /// write fail instead of stopping this process.
  public static func send(
    _ request: ControlRequest, path: URL = Integration.controlSocket, timeout: TimeInterval, quiet: TimeInterval? = 60,
    cancelled: @escaping () -> Bool = { false }, stopper: Stopper? = nil
  ) throws -> ControlReply? {
    signal(SIGPIPE, SIG_IGN)
    let timeout = min(max(timeout.isFinite ? timeout : 0, 1), 7 * 24 * 3600)
    let fd: Int32
    do {
      fd = try connect(path)
    } catch {
      return nil
    }
    defer {
      stopper?.detach()  // nothing written to it once it's closed (its number could be another's then)
      close(fd)
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let body = String(decoding: try encoder.encode(request), as: UTF8.self)
    write(body + "\n", to: fd)
    stopper?.attach(fd)
    let reader = LineReader(fd: fd)
    guard let line = reader.next(timeout: timeout, quiet: quiet, cancelled: cancelled) else {
      if cancelled() { return .failure("Cancelled", code: .cancelled) }  // the connection closed: the app gives it up
      if reader.closed { return .failure("\(Edition.name) closed before answering.", code: .unanswered) }
      return .failure(
        "\(Edition.name) didn't answer for \(Int(min(timeout, quiet ?? timeout))) seconds.",
        code: .unanswered)
    }
    return try JSONDecoder().decode(ControlReply.self, from: Data(line.trimmingCharacters(in: .whitespaces).utf8))
  }

  /// A way to say "stop" on a request's connection while its reply is waited for (`send`): a `record` stops early
  /// then, its GIF saved and its span put back, the reply saying where it stopped. Said from any thread (a signal's
  /// handler), at once while the request is under way, or as soon as it's sent.
  public final class Stopper: @unchecked Sendable {
    private let lock = NSLock()
    private var fd: Int32 = -1
    private var asked = false

    public init() {}

    public func stop() {
      lock.locked {
        guard !asked else { return }
        asked = true
        if fd >= 0 { ControlClient.write("stop\n", to: fd) }
      }
    }

    /// Whether it was asked to stop.
    public var stopped: Bool { lock.locked { asked } }

    func attach(_ fd: Int32) {
      lock.locked {
        self.fd = fd
        if asked { ControlClient.write("stop\n", to: fd) }
      }
    }

    func detach() { lock.locked { fd = -1 } }
  }

  static func address(_ path: URL) throws -> sockaddr_un {
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.path.utf8)
    let capacity = MemoryLayout.size(ofValue: address.sun_path)
    guard bytes.count < capacity else { throw ControlServer.Failure.pathTooLong }
    withUnsafeMutableBytes(of: &address.sun_path) { buffer in
      buffer.copyBytes(from: bytes)
      buffer[bytes.count] = 0
    }
    return address
  }

  /// A connection to the socket, or an error when nothing answers there.
  static func connect(_ path: URL) throws -> Int32 {
    var address = try address(path)
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw ControlServer.Failure.system(String(cString: strerror(errno))) }
    var on: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    let connected = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    guard connected == 0 else {
      let message = String(cString: strerror(errno))
      close(fd)
      throw ControlServer.Failure.system(message)
    }
    return fd
  }

  @discardableResult
  static func write(_ text: String, to fd: Int32) -> Bool {
    var bytes = Array(text.utf8)[...]
    while !bytes.isEmpty {
      let n = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
      if n < 0, errno == EINTR { continue }
      guard n > 0 else { return false }
      bytes = bytes.dropFirst(n)
    }
    return true
  }

  /// A session with the open app (`session` request): its first line (the session made, or why not), then its events
  /// read on a thread of their own and handed to `event` until it ends; nil when the app isn't open.
  public static func openSession(
    _ request: ControlRequest, path: URL = Integration.controlSocket, timeout: TimeInterval,
    event: @escaping @Sendable (ControlReply) -> Void
  ) throws -> (first: ControlReply, connection: SessionConnection)? {
    signal(SIGPIPE, SIG_IGN)
    let fd: Int32
    do {
      fd = try connect(path)
    } catch {
      return nil
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    write(String(decoding: try encoder.encode(request), as: UTF8.self) + "\n", to: fd)
    let reader = LineReader(fd: fd)
    guard let line = reader.next(timeout: timeout, quiet: 60),
      let first = try? JSONDecoder().decode(ControlReply.self, from: Data(line.trimmingCharacters(in: .whitespaces).utf8))
    else {
      close(fd)
      return (.failure("\(Edition.name) didn't answer the session request.", code: .unanswered), SessionConnection(fd: -1))
    }
    let connection = SessionConnection(fd: fd)
    if first.ok {
      let thread = Thread {
        // As long as the app writes (its spaces every 10 s count): a session's connection may carry no line for days.
        while let line = reader.next(timeout: 3600 * 24, quiet: 3600 * 24) {
          guard let reply = ControlReply.decode(line) else { continue }
          event(reply)
        }
        connection.ended()
      }
      thread.name = "tinySA Screen session events"
      thread.start()
    } else {
      connection.end()
      connection.ended()
    }
    return (first, connection)
  }

  /// Lines from a connection, one after another: what came after a line in the same read is kept for the next (two
  /// events written together are two lines, neither lost).
  final class LineReader: @unchecked Sendable {
    private let fd: Int32
    private var bytes: [UInt8] = []
    /// The longest line taken: a reply with a long recording's peaks, or a sweep's levels, fits well within it.
    static let longest = 64 << 20
    /// The other end closed (rather than the time running out).
    private(set) var closed = false

    init(fd: Int32, bytes: [UInt8] = []) {
      self.fd = fd
      self.bytes = bytes
    }

    /// What came after the lines taken (read with the last of them), taken from it: for another reader to go on with.
    func takeBuffered() -> [UInt8] {
      defer { bytes.removeAll() }
      return bytes
    }

    /// The next line of a program's input, waited for as long as it takes, without its newline (or "\r"): nil at the
    /// input's end (a last line without its newline counts) or once `cancelled`.
    func nextLine(cancelled: () -> Bool) -> String? {
      while true {
        if let line = takeLine() { return line }
        if closed {
          guard !bytes.isEmpty else { return nil }
          defer { bytes.removeAll() }
          return String(decoding: bytes, as: UTF8.self)
        }
        if cancelled() { return nil }
        fill(waiting: 0.2)
      }
    }

    /// The next line if it's here already (read, or waiting in the connection), without taking it or waiting.
    func peek() -> String? {
      if bytes.firstIndex(of: UInt8(ascii: "\n")) == nil, !closed { fill(waiting: 0) }
      guard let newline = bytes.firstIndex(of: UInt8(ascii: "\n")) else { return nil }
      return String(decoding: bytes[..<newline], as: UTF8.self)
    }

    private func takeLine() -> String? {
      guard let newline = bytes.firstIndex(of: UInt8(ascii: "\n")) else { return nil }
      let line = String(decoding: bytes[..<newline], as: UTF8.self)
      bytes.removeFirst(newline + 1)
      return line.hasSuffix("\r") ? String(line.dropLast()) : line
    }

    /// What's in the connection, waited for up to `seconds`.
    private func fill(waiting seconds: TimeInterval) {
      var poller = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
      let ready = poll(&poller, 1, Int32(seconds * 1000))
      guard ready > 0 else { return }
      var buffer = [UInt8](repeating: 0, count: 1 << 16)
      let n = read(fd, &buffer, buffer.count)
      if n < 0, errno == EINTR { return }
      guard n > 0 else {
        closed = true
        return
      }
      bytes += buffer[0..<n]
    }

    /// The next line, without its newline; nil when none comes within `timeout` seconds (longer with `quiet`: each byte
    /// that comes gives it `quiet` seconds more) or the other end closes first.
    func next(timeout: TimeInterval, quiet: TimeInterval? = nil, cancelled: () -> Bool = { false }) -> String? {
      var buffer = [UInt8](repeating: 0, count: 1 << 16)
      var deadline = Date().addingTimeInterval(timeout)
      while true {
        if let newline = bytes.firstIndex(of: UInt8(ascii: "\n")) {
          let line = String(decoding: bytes[..<newline], as: UTF8.self)
          bytes.removeFirst(newline + 1)
          return line
        }
        let left = deadline.timeIntervalSinceNow
        guard left > 0, bytes.count < Self.longest, !cancelled() else { return nil }
        var poller = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let ready = poll(&poller, 1, Int32(min(left, 1) * 1000))
        if ready < 0, errno != EINTR { return nil }
        guard ready > 0 else { continue }
        let n = read(fd, &buffer, buffer.count)
        if n < 0, errno == EINTR { continue }
        guard n > 0 else {
          closed = true
          return nil
        }
        bytes += buffer[0..<n]
        if let quiet { deadline = max(deadline, Date().addingTimeInterval(quiet)) }
      }
    }
  }

  /// A line, up to its newline, or nil when none comes within `timeout` seconds or the other end closes first. One
  /// line a connection (a request, or a reply): a session's lines go through a `LineReader`.
  static func readLine(_ fd: Int32, timeout: TimeInterval) -> String? {
    LineReader(fd: fd).next(timeout: timeout)
  }

  enum Peer { case open, halfClosed, gone }

  /// The open connection of a session: ended (closed) when the program's session ends, which ends it in the app.
  public final class SessionConnection: @unchecked Sendable {
    private let lock = NSLock()
    /// Held for a whole write (which may block while the app reads nothing): `end` doesn't wait for it, its shutdown
    /// ending the write; the connection is closed only once no write is under way.
    private let writing = NSLock()
    private var fd: Int32
    private let over = DispatchSemaphore(value: 0)
    private var appEnded = false
    private var endedHere = false
    private var linesOver = false

    init(fd: Int32) { self.fd = fd }

    /// The app ended it (quit, say), not this end.
    public var endedByApp: Bool {
      lock.lock()
      defer { lock.unlock() }
      return appEnded
    }

    /// Ends it from this end: the connection shut, which ends the session in the app. Its reader closes it once it's
    /// done with it (closed here, the reader could go on reading a number used again for another connection).
    public func end() {
      lock.lock()
      defer { lock.unlock() }
      guard fd >= 0, !endedHere else { return }
      endedHere = true
      shutdown(fd, SHUT_RDWR)
    }

    /// Lines to the app on the session's connection (its requests); false once it has ended.
    @discardableResult
    public func write(_ text: String) -> Bool {
      writing.lock()
      defer { writing.unlock() }
      lock.lock()
      let open = fd >= 0 && !endedHere ? fd : -1
      lock.unlock()
      return open >= 0 && ControlClient.write(text, to: open)
    }

    /// Whether the app's lines have ended (the session closed, the app gone).
    public var hasEnded: Bool {
      lock.lock()
      defer { lock.unlock() }
      return linesOver
    }

    /// The app ended it (its last line read): for one that streams until it's done (peaks followed for some seconds).
    func ended() {
      writing.lock()  // no write under way on it as it closes
      lock.lock()
      if fd >= 0, !endedHere { appEnded = true }  // not ended here: the app's doing
      linesOver = true
      if fd >= 0 {
        close(fd)  // its reader done with it
        fd = -1
      }
      lock.unlock()
      writing.unlock()
      over.signal()
    }

    /// Waits until the app ends it.
    public func waitUntilEnded() {
      over.wait()
      over.signal()
    }
  }

  /// Whether the other end is still there. An end of file or a hang-up may be the asker having closed only its sending
  /// side (as some clients do after a request): a space written to it (harmless before the reply's JSON) tells that from
  /// one that has gone.
  static func peer(_ fd: Int32) -> Peer {
    var poller = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    guard poll(&poller, 1, 0) > 0 else { return .open }
    if poller.revents & Int16(POLLHUP | POLLERR) == 0 {
      var byte: UInt8 = 0
      if recv(fd, &byte, 1, MSG_PEEK | MSG_DONTWAIT) != 0 { return .open }
    }
    var space = UInt8(ascii: " ")
    return Darwin.write(fd, &space, 1) == 1 ? .halfClosed : .gone
  }

  /// Whether the other end is still there (see `peer`).
  static func isOpen(_ fd: Int32) -> Bool { peer(fd) != .gone }
}

/// A connection's writing end in the app: lines, the spaces that say it's still at a request, and the space that tells
/// a half-closed asker from one that has gone, one at a time, so a space never lands inside a line.
final class ConnectionWriter: @unchecked Sendable {
  private let fd: Int32
  private let lock = NSLock()
  private var closed = false
  /// A write to it failed and the other end was found gone.
  private var gone = false

  init(fd: Int32) { self.fd = fd }

  /// Writes `text`; false once the reply is written, or when the other end has gone. A write that fails tells that it
  /// has, where asking can't any more (`ControlConnection.isOpen`, once it has closed its sending side).
  @discardableResult
  func write(_ text: String) -> Bool {
    lock.locked { () -> Bool in
      guard !closed else { return false }
      let written = ControlClient.write(text, to: fd)
      if !written, ControlClient.peer(fd) == .gone { gone = true }
      return written
    }
  }

  func peer() -> ControlClient.Peer { lock.locked { closed || gone ? .gone : ControlClient.peer(fd) } }

  /// Whether a write found the other end gone.
  var foundGone: Bool { lock.locked { gone } }

  /// The last line written: nothing more (the connection is about to close, its number to be used again).
  func close() { lock.locked { closed = true } }

  /// The last line, and nothing after it, in one step: a late reply can't come after it.
  func writeLast(_ text: String) {
    lock.locked {
      if !closed { _ = ControlClient.write(text, to: fd) }
      closed = true
    }
  }

  /// `body`, with a space written every `seconds` meanwhile: a program waiting for the reply hears the app is still at
  /// it however long the work takes (a recording of hours, a wait for the person), and gives up only on silence.
  /// Spaces are allowed before a line's JSON.
  func keepingAlive<T>(every seconds: TimeInterval, _ body: () -> T) -> T {
    let stop = DispatchSemaphore(value: 0)
    let stopped = DispatchSemaphore(value: 0)
    Thread { [self] in
      while stop.wait(timeout: .now() + seconds) == .timedOut { write(" ") }
      stopped.signal()
    }.start()
    defer {
      stop.signal()
      stopped.wait()
    }
    return body()
  }
}

/// A program's connection to the app, as its request is answered (`ControlServer`): whether it still waits, lines to
/// it before the reply (a session's first line, its events, its replies), and, for a session, the lines it writes
/// after its request: its requests (`lines`).
public final class ControlConnection: @unchecked Sendable {
  private let fd: Int32
  private let writer: ConnectionWriter
  private let lock = NSLock()
  private var buffered: [UInt8]
  private var reading: ConnectionLines?
  private var finished = false
  private let halfClosed = Latch()

  init(fd: Int32, writer: ConnectionWriter, buffered: [UInt8]) {
    self.fd = fd
    self.writer = writer
    self.buffered = buffered
  }

  /// Whether the program still waits. One that closed only its sending side still waits for the reply. Once that's
  /// known, asking again would write it a space each time, so it's taken to wait until a write to it fails: the space
  /// every few seconds while its request is worked on (`ConnectionWriter.keepingAlive`), or a line of its session.
  /// Without that, one that closed its sending side and went away a moment later (as the command line does when its
  /// session ends: it shuts the connection, then closes it) was taken to wait for good, and what it had asked for ran
  /// to its end for nobody.
  public func isOpen() -> Bool {
    if halfClosed.isSet { return !writer.foundGone }
    switch writer.peer() {
    case .open: return true
    case .halfClosed:
      halfClosed.set()
      return true
    case .gone: return false
    }
  }

  /// A line to the program; false once it has gone (or the reply is written).
  @discardableResult
  public func send(_ line: ControlReply) -> Bool { writer.write(line.line() + "\n") }

  /// The lines the program writes after its request, read in turn, from a copy of the connection of their own: safe to
  /// go on reading after the reply is written and the connection closed (they end then). Made once.
  func lines() -> ConnectionLines? {
    lock.locked {
      if let reading { return reading }
      guard !finished else { return nil }
      let copy = dup(fd)
      guard copy >= 0 else { return nil }
      reading = ConnectionLines(fd: copy, bytes: buffered)
      buffered.removeAll()
      return reading
    }
  }

  /// The reply written: lines being read end (the connection shut, which wakes their reader).
  func finish() {
    lock.locked {
      finished = true
      if reading != nil { shutdown(fd, SHUT_RDWR) }
    }
  }
}

/// A session's lines from its connection (`ControlConnection.lines`): its own copy of the connection, closed when done.
final class ConnectionLines: @unchecked Sendable {
  private let fd: Int32
  private let reader: ControlClient.LineReader
  private let lock = NSLock()
  private var closed = false

  init(fd: Int32, bytes: [UInt8]) {
    self.fd = fd
    reader = ControlClient.LineReader(fd: fd, bytes: bytes)
  }

  /// The next line, waited for: nil at the connection's end, or once `cancelled`.
  func next(cancelled: () -> Bool) -> String? { reader.nextLine(cancelled: cancelled) }

  /// The next line if it's here already, without taking it.
  func peek() -> String? { reader.peek() }

  func close() {
    lock.locked {
      guard !closed else { return }
      closed = true
      Darwin.close(fd)
    }
  }
}

/// A switch set once, read from any thread.
final class Latch: @unchecked Sendable {
  private let lock = NSLock()
  private var on = false
  var isSet: Bool { lock.locked { on } }
  func set() { lock.locked { on = true } }
}
