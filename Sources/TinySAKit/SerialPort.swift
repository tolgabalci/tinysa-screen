import Darwin
import Foundation
import IOKit
import IOKit.serial
import os

/// The instruments the app shows: the tinySA, and (experimental) the NanoVNA-H and -H4, whose firmware has the same
/// console and live screen.
public enum Instrument: String, Equatable, Sendable {
  case tinySA
  case nanoVNA

  /// The instrument a USB product name is: "tinySA4" or "tinySA"; "NanoVNA-H4", "NanoVNA-H" or "NanoVNA" (the
  /// firmwares of DiSlord, hugen79 and edy555). Other NanoVNAs (the V2, which speaks binary; the -F) are nil.
  public init?(product: String) {
    let name = product.lowercased()
    if name.contains("tinysa") {
      self = .tinySA
    } else if ["nanovna", "nanovna-h", "nanovna-h4"].contains(name) {
      self = .nanoVNA
    } else {
      return nil
    }
  }
}

/// An instrument on USB: its serial port, and the product name it gives ("tinySA4" for the tinySA Ultra models).
public struct Device: Equatable, Sendable {
  public let path: String
  public let product: String
  public let serialNumber: String?

  public var instrument: Instrument { Instrument(product: product) ?? .tinySA }
}

public enum DeviceFinder {
  /// The tinySAs on USB, then the NanoVNAs, by the product name of the USB device behind each serial port, so other USB
  /// serial devices are never opened (a NanoVNA has the tinySA's vendor and product IDs).
  public static func instruments() -> [Device] {
    #if DEBUG
      // A stand-in analyzer on a pseudo-terminal (scripts/standin-analyzer.py), for checks of the live screen with no
      // tinySA: no other port is looked at then.
      if let path = ProcessInfo.processInfo.environment["TINYSA_SCREEN_STANDIN_PORT"], !path.isEmpty {
        return [Device(path: path, product: "tinySA4", serialNumber: "stand-in")]
      }
      // Tests never open an analyzer on the Mac they run on: one on its USB is in someone else's use. A session in a
      // test whose fed pictures stop (its feeder gone) finds none, rather than taking the real one.
      if inTests { return [] }
    #endif
    let found = serialPorts().filter { Instrument(product: $0.product) != nil }
    return found.filter { $0.instrument == .tinySA } + found.filter { $0.instrument == .nanoVNA }
  }

  /// The tinySAs on USB.
  public static func tinySAs() -> [Device] { instruments().filter { $0.instrument == .tinySA } }

  #if DEBUG
    /// Whether this process runs tests (XCTest loaded): it then opens no analyzer but a stand-in.
    static let inTests = NSClassFromString("XCTestCase") != nil
  #endif

  private static func serialPorts() -> [Device] {
    let matching = IOServiceMatching(kIOSerialBSDServiceValue) as NSMutableDictionary
    matching[kIOSerialBSDTypeKey] = kIOSerialBSDAllTypes
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
    defer { IOObjectRelease(iterator) }
    var devices: [Device] = []
    while case let service = IOIteratorNext(iterator), service != 0 {
      defer { IOObjectRelease(service) }
      guard let path = property(service, kIOCalloutDeviceKey, searchParents: false) as? String,
        let product = (property(service, "USB Product Name") ?? property(service, "kUSBProductString")) as? String
      else { continue }
      let serial = (property(service, "USB Serial Number") ?? property(service, "kUSBSerialNumberString")) as? String
      devices.append(Device(path: path, product: product, serialNumber: serial))
    }
    return devices.sorted { $0.path < $1.path }
  }

  private static func property(_ service: io_object_t, _ key: String, searchParents: Bool = true) -> Any? {
    if !searchParents {
      return IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
    let options = IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
    return IORegistryEntrySearchCFProperty(service, kIOServicePlane, key as CFString, kCFAllocatorDefault, options)
  }
}

/// A serial port opened for this program alone (TIOCEXCL), raw, without blocking.
public final class SerialPort {
  public enum Failure: Error, Equatable {
    /// Another program has the port.
    case busy
    /// The port is gone: the tinySA was unplugged or switched off.
    case gone
    case system(Int32)
  }

  public let path: String
  private var fd: Int32 = -1

  public init(path: String) throws {
    self.path = path
    fd = Darwin.open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
    guard fd >= 0 else { throw Self.failure(errno) }
    guard ioctl(fd, TIOCEXCL) == 0 else {
      let error = errno
      Darwin.close(fd)
      fd = -1
      throw Self.failure(error)
    }
    var settings = termios()
    tcgetattr(fd, &settings)
    cfmakeraw(&settings)
    settings.c_cflag |= tcflag_t(CLOCAL | CREAD)
    tcsetattr(fd, TCSANOW, &settings)
    tcflush(fd, TCIOFLUSH)
  }

  deinit { close() }

  public var isOpen: Bool { fd >= 0 }

  public func close() {
    #if DEBUG
      ByteLog.shared?.save()
    #endif
    if fd >= 0 {
      Darwin.close(fd)
      fd = -1
    }
  }

  /// Writes all of `text`: a device that takes nothing for 2 s counts as gone.
  public func write(_ text: String) throws {
    #if DEBUG
      ByteLog.shared?.add(Array(text.utf8), out: true)
    #endif
    var bytes = Array(text.utf8)[...]
    let deadline = Date() + 2
    while !bytes.isEmpty {
      let n = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
      if n < 0 {
        if (errno == EAGAIN || errno == EINTR) && Date() < deadline {
          usleep(1000)
          continue
        }
        throw errno == EAGAIN ? Failure.gone : Self.failure(errno)
      }
      bytes = bytes.dropFirst(n)
    }
  }

  /// The bytes that came within `timeout` seconds: empty when none did.
  public func read(timeout: TimeInterval) throws -> [UInt8] {
    var readable = fd_set()
    fdZero(&readable)
    fdSet(fd, &readable)
    var wait = timeval(tv_sec: Int(timeout), tv_usec: Int32((timeout - floor(timeout)) * 1_000_000))
    let ready = select(fd + 1, &readable, nil, nil, &wait)
    if ready < 0 {
      if errno == EINTR { return [] }
      throw Self.failure(errno)
    }
    guard ready > 0 else { return [] }
    let n = scratch.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
    if n == 0 { throw Failure.gone }  // readable with nothing to read: the device left
    if n < 0 {
      if errno == EAGAIN || errno == EINTR { return [] }
      throw Self.failure(errno)
    }
    #if DEBUG
      ByteLog.shared?.add(Array(scratch[0..<n]), out: false)
    #endif
    return Array(scratch[0..<n])
  }

  /// What's come, waited for `timeout` at most, and then all else already waiting, read at once up to `limit` bytes:
  /// the Mac's USB driver keeps far more for a reader held up than the port's own queue (a kilobyte) shows, so only
  /// what was read tells how far behind the stream the reader is. Read on while each read comes back full (the queue
  /// refilled as fast as it's read, more waiting), 1 ms each at most; a short one means caught up.
  public func readAll(timeout: TimeInterval, limit: Int = 1 << 20) throws -> [UInt8] {
    var got = try read(timeout: timeout)
    var last = got.count
    while last >= Self.fullRead, got.count < limit {
      let more = try read(timeout: 0.001)
      last = more.count
      got += more
    }
    return got
  }

  /// A read this long or longer: the port's queue was full (it holds about a kilobyte), more likely waiting.
  static let fullRead = 900

  /// Where reads land before they are copied out (the stream comes at about 150 KB a second).
  private var scratch = [UInt8](repeating: 0, count: 1 << 16)

  /// Bytes that came in and wait to be read.
  public func waiting() -> Int {
    var count: Int32 = 0
    let fionread: UInt = 0x4004_667F  // FIONREAD, _IOR('f', 127, int): a macro Swift doesn't see
    return withUnsafeMutablePointer(to: &count) { ioctl(fd, fionread, $0) } == 0 ? Int(count) : 0
  }

  /// Drops what came in and wasn't read.
  public func discardInput() {
    tcflush(fd, TCIFLUSH)
  }

  private static func failure(_ code: Int32) -> Failure {
    switch code {
    case EBUSY: return .busy
    case ENOENT, ENXIO, ENODEV, EIO: return .gone
    default: return .system(code)
    }
  }
}

// fd_set helpers (the C macros don't come through to Swift).
private func fdZero(_ set: inout fd_set) {
  set = fd_set()
}

private func fdSet(_ fd: Int32, _ set: inout fd_set) {
  let word = Int(fd) / 32
  let bit = Int32(fd) % 32
  withUnsafeMutableBytes(of: &set.fds_bits) { raw in
    let words = raw.bindMemory(to: Int32.self)
    words[word] |= 1 << bit
  }
}

public enum PortUsers {
  /// How long `lsof` runs before it counts as hung, is stopped, and who has the port isn't known. It looks through
  /// every process's open files, which takes long on a busy Mac: of 232 runs, 7 took 2 s or more and one 5.7 s, and
  /// one as a session started took over 10. A slow answer is waited for, as the port isn't opened without it.
  public static let limit: TimeInterval = 60
  /// How long a session waits for lsof's answer before the window says it's checking (and goes on waiting).
  public static let slow: TimeInterval = 5

  private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "live console")

  /// The other programs that have a file open, by name (lsof), so the window can say who has the tinySA. tinySA
  /// Screen's own command line, using the analyzer with the window closed for a program (a script's session, say), is
  /// named for that program, as its session is (`commandLine`).
  /// Nil when lsof doesn't answer within `limit` seconds (hung): who has it isn't known then, and the port stays
  /// closed until it is. A program that opened the port without exclusive access (TIOCEXCL) doesn't refuse another open, so only
  /// lsof's answer says the port is free.
  public static func of(_ path: String, limit: TimeInterval = Self.limit) -> [String]? {
    // While another program holds the port, a session asks every 2 s, and each lsof took 0.17 s of CPU, about 8% of a
    // core all the while (1.8.0). After lsof names them, the programs it named are asked themselves whether they still
    // have the port open, which takes next to nothing: lsof runs again once they all let go, or after `recheck`
    // seconds to name a program that came since.
    if let last = known.locked({ known.value[path] }), Date().timeIntervalSince(last.at) < recheck,
      last.pids.contains(where: { holds($0, path) })
    {
      return last.names
    }
    guard let (names, pids) = lsof(path, limit: limit) else { return nil }
    known.locked { known.value[path] = pids.isEmpty ? nil : (pids, names, Date()) }
    return names
  }

  /// How long lsof's answer stands while the programs it named still hold the port.
  static let recheck: TimeInterval = 30
  /// lsof's last answer for each port held: the programs' ids, their names, and when.
  private static let known = LockedValue<[String: (pids: [Int32], names: [String], at: Date)]>([:])

  /// Whether program `pid` has `path` open, from its own list of open files. A program gone has nothing open.
  static func holds(_ pid: Int32, _ path: String) -> Bool {
    let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
    guard size > 0 else { return false }
    let count = Int(size) / MemoryLayout<proc_fdinfo>.stride
    var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: count + 16)
    let got = fds.withUnsafeMutableBytes {
      proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count))
    }
    guard got > 0 else { return false }
    for fd in fds.prefix(Int(got) / MemoryLayout<proc_fdinfo>.stride)
    where fd.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
      var info = vnode_fdinfowithpath()
      let read = proc_pidfdinfo(
        pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, Int32(MemoryLayout<vnode_fdinfowithpath>.size))
      guard read == Int32(MemoryLayout<vnode_fdinfowithpath>.size) else { continue }
      let open = withUnsafeBytes(of: info.pvip.vip_path) { raw in
        String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
      }
      if open == path { return true }
    }
    return false
  }

  /// lsof's answer: who has `path` open, by name, and their ids. Nil when it didn't answer within `limit` seconds.
  private static func lsof(_ path: String, limit: TimeInterval) -> (names: [String], pids: [Int32])? {
    let lsof = Process()
    lsof.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
    lsof.arguments = ["-F", "pc", "--", path]
    let output = Pipe()
    lsof.standardOutput = output
    lsof.standardError = FileHandle.nullDevice
    do { try lsof.run() } catch { return ([], []) }
    let read = LockedValue(Data())
    let done = DispatchSemaphore(value: 0)
    DispatchQueue.global(qos: .userInitiated).async {
      let data = output.fileHandleForReading.readDataToEndOfFile()
      read.locked { read.value = data }
      done.signal()
    }
    guard done.wait(timeout: .now() + limit) == .success else {
      lsof.terminate()
      log.notice(
        "who has \(path, privacy: .public) not known: lsof ran over \(limit, privacy: .public) s and was stopped, so the port stays closed")
      return nil
    }
    lsof.waitUntilExit()
    let data = read.locked { read.value }
    var names: [String] = []
    var pids: [Int32] = []
    var pid: Int32 = 0
    for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
      if line.hasPrefix("p") { pid = Int32(line.dropFirst()) ?? 0 }
      guard line.hasPrefix("c"), pid != getpid() else { continue }
      let command = String(line.dropFirst())
      let arguments = command == "tinysa-screen" ? Programs.arguments(of: pid) : nil
      let parent = { Programs.parent(of: pid).flatMap { Programs.name($0) } }
      names.append(arguments.flatMap { commandLine(arguments: $0, parent: parent()) } ?? command)
      pids.append(pid)
    }
    return (names, pids)
  }

  /// tinySA Screen's command line as a port's user, by its arguments: the program it works for, as its session names
  /// it (its --name, "console" for the console, else the program that ran it, `parent`), "through tinySA Screen's
  /// command line". Nil for the app itself (no command), or with no name to give.
  public static func commandLine(arguments: [String], parent: String?) -> String? {
    guard Programs.asksCommandLine(arguments) else { return nil }
    let words = Array(arguments.dropFirst())
    let given = words.firstIndex(of: "--name").flatMap { $0 + 1 < words.count ? words[$0 + 1] : nil }
    guard let name = given ?? (words.contains("console") ? "console" : parent) else { return nil }
    return "\(name) via \(Edition.name)'s command line"
  }
}

/// Programs running on the Mac, as the window and the command line name them.
public enum Programs {
  /// Whether a run of tinySA Screen's program asks for its command line, by its arguments: anything but those macOS
  /// (or Xcode) gives an app it opens, "-psn_…", and "-NS…" or "-Apple…" with a value.
  public static func asksCommandLine(_ arguments: [String]) -> Bool {
    var words = arguments.dropFirst()[...]
    while let word = words.first {
      words = words.dropFirst()
      if word.hasPrefix("-psn_") { continue }
      if word.hasPrefix("-NS") || word.hasPrefix("-Apple") {
        words = words.dropFirst()  // its value
        continue
      }
      return true
    }
    return false
  }

  /// A process's arguments as it was started (its name as run first), or nil when they can't be read.
  public static func arguments(of pid: Int32) -> [String]? {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
    var buffer = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > 4 else { return nil }
    let count = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
    // After the count: the executable's path, padding, then the arguments, each ending in a 0.
    var words: [String] = []
    var i = 4
    while i < size, buffer[i] != 0 { i += 1 }  // the executable's path
    while i < size, buffer[i] == 0 { i += 1 }
    while i < size, words.count < Int(count) {
      let start = i
      while i < size, buffer[i] != 0 { i += 1 }
      words.append(String(decoding: buffer[start..<i], as: UTF8.self))
      i += 1
    }
    return words.isEmpty ? nil : words
  }

  /// The process that started another (its parent), or nil.
  public static func parent(of pid: Int32) -> Int32? {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_eproc.e_ppid > 0 else { return nil }
    return info.kp_eproc.e_ppid
  }

  /// The name a process goes by, as the window names a program: a script's own name when an interpreter or a shell
  /// runs it (survey.py, not python3), else the program's.
  public static func name(_ pid: Int32) -> String? { arguments(of: pid).flatMap(name(running:)) }

  /// The same from a process's arguments.
  public static func name(running words: [String]) -> String? {
    guard var first = words.first.map({ ($0 as NSString).lastPathComponent }), !first.isEmpty else { return nil }
    if first.hasPrefix("-") { first.removeFirst() }  // a login shell's "-zsh"
    let interpreters = ["python", "ruby", "node", "perl", "bash", "zsh", "sh", "osascript", "swift"]
    let lower = first.lowercased()
    guard
      interpreters.contains(where: {
        lower == $0 || lower.hasPrefix($0) && lower.dropFirst($0.count).allSatisfy { "0123456789.".contains($0) }
      })
    else { return first }
    // A script it runs: its name (`-m module`: the module's); code given with -c: the interpreter's.
    let arguments = Array(words.dropFirst())
    if arguments.contains("-c") { return first }
    if let m = arguments.firstIndex(of: "-m"), m + 1 < arguments.count { return arguments[m + 1] }
    guard let script = arguments.first(where: { !$0.hasPrefix("-") }) else { return first }
    return (script as NSString).lastPathComponent
  }
}

#if DEBUG
  /// Every byte read from the analyzer and written to it, with its time, when TINYSA_SCREEN_BYTE_LOG names a file: kept
  /// in memory and written as the port closes, so logging doesn't change the timing. How the analyzer's shell output
  /// and its live screen interleave, for the stand-in analyzer (scripts/standin-analyzer.py) to copy. A JSON line
  /// each: {"t": seconds since 1970, "in" or "out": the bytes in hex}. Debug builds only.
  final class ByteLog: @unchecked Sendable {
    static let shared: ByteLog? = ProcessInfo.processInfo.environment["TINYSA_SCREEN_BYTE_LOG"].map(ByteLog.init)

    private let path: String
    private let lock = NSLock()
    private var entries: [(t: Double, out: Bool, bytes: [UInt8])] = []

    init(path: String) {
      self.path = path
    }

    func add(_ bytes: [UInt8], out: Bool) {
      let now = Date().timeIntervalSince1970
      lock.locked { entries.append((now, out, bytes)) }
    }

    /// What's kept so far, added to the file.
    func save() {
      let taken = lock.locked { () -> [(t: Double, out: Bool, bytes: [UInt8])] in
        defer { entries.removeAll() }
        return entries
      }
      guard !taken.isEmpty else { return }
      let digits = Array("0123456789abcdef".utf8)
      var text: [UInt8] = []
      for entry in taken {
        text += Array("{\"t\":\(String(format: "%.6f", entry.t)),\"\(entry.out ? "out" : "in")\":\"".utf8)
        for byte in entry.bytes {
          text.append(digits[Int(byte >> 4)])
          text.append(digits[Int(byte & 15)])
        }
        text += Array("\"}\n".utf8)
      }
      if !FileManager.default.fileExists(atPath: path) {
        FileManager.default.createFile(atPath: path, contents: nil)
      }
      guard let file = FileHandle(forWritingAtPath: path) else { return }
      file.seekToEndOfFile()
      file.write(Data(text))
      try? file.close()
    }
  }
#endif
