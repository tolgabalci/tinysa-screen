import Darwin
import Foundation
import os

/// Who has the tinySA's port. The sandbox keeps the store edition from knowing (`Edition`): its build leaves this file
/// out (Package.swift).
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
