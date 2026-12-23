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
