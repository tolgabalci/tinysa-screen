import Foundation
import TinySAKit

/// The command line's smaller commands for scripts and people at a terminal: waiting for a picture or
/// a peak, the interactive console, and zsh completions.
extension CommandLineTool {
  /// `wait --picture [--timeout S]`: until a picture of the analyzer's screen is there (the window's, or the command
  /// line's own with the window closed), or the time is out: 0, or 3 (timeout).
  static func waitForPicture(timeout: TimeInterval) -> Int32 {
    let deadline = Date().addingTimeInterval(timeout)
    waitForAnOpeningApp(until: deadline)
    let asked = ControlRequest(command: "status")
    var last: ControlReply?
    if (try? ControlClient.send(asked, timeout: 3, quiet: nil)) != nil {
      while Date() < deadline {
        if let status = try? ControlClient.send(asked, timeout: 3, quiet: nil) {
          last = status
          warnIfOtherCopy(status)
          if status.picture == true { return said(status, "A picture of the screen is ready.") }
        }
        Thread.sleep(forTimeInterval: 0.25)
      }
    } else if Date() < deadline {
      let session = Session()
      let automation = Automation(session: session, isApp: false, version: version, build: build)
      session.start()
      defer { session.stop() }
      while Date() < deadline {
        let status = automation.handle(asked)
        last = status
        if status.picture == true { return said(status, "A picture of the screen is ready.") }
        Thread.sleep(forTimeInterval: 0.25)
      }
    }
    var failure = ControlReply.failure(
      "No picture of the screen within \(Int(timeout)) s." + (last?.note.map { " \($0)" } ?? ""), code: .timeout)
    failure.retry = true
    json ? print(failure.line()) : complain(failure)
    return exitStatus(failure)
  }

  /// A reply that only says it's done: the JSON, or the words.
  static func said(_ reply: ControlReply, _ words: String) -> Int32 {
    print(json ? reply.line() : words)
    return exitStatus(reply)
  }

  /// `peaks --until-above L [--start F --stop F] [--timeout S]`: the peaks followed until one held is at or above L dBm
  /// (from F to F, when given): that one (those) and 0; none in the time, 3 (timeout).
  static func peaksUntilAbove(
    _ request: ControlRequest, level: Double, range: ClosedRange<Int64>?, timeout: TimeInterval
  ) -> Int32 {
    var follow = request
    follow.follow = true
    follow.seconds = timeout
    let found = ClosedBox()
    @Sendable func check(_ line: ControlReply) {
      let hits = (line.peaks ?? []).filter { $0.level >= level && (range?.contains($0.frequency) ?? true) }
      guard !hits.isEmpty, found.get() == nil else { return }
      var reply = ControlReply(ok: true)
      reply.peaks = hits
      reply.sweep = line.sweep
      found.set(reply)
    }
    let deadline = Date().addingTimeInterval(timeout)
    do {
      if let (first, link) = try ControlClient.openSession(follow, timeout: 30, event: { check($0) }) {
        warnIfOtherCopy(first)
        guard first.ok else {
          json ? print(first.line()) : complain(first)
          return exitStatus(first)
        }
        check(first)
        while found.get() == nil, Date() < deadline, !link.hasEnded { Thread.sleep(forTimeInterval: 0.05) }
        link.end()
      } else {
        let session = Session()
        let automation = Automation(session: session, isApp: false, version: version, build: build)
        Preferences.configure(automation)
        session.start()
        defer { session.stop() }
        let last = automation.handle(follow, cancelled: { found.get() != nil || Date() >= deadline }) { line in
          check(line)
          return found.get() == nil
        }
        check(last)
        if !last.ok, found.get() == nil {
          json ? print(last.line()) : complain(last)
          return exitStatus(last)
        }
      }
    } catch {
      return failed("Couldn't read \(Edition.name)'s answer. \(error.localizedDescription)", code: .unanswered)
    }
    let span = range.map { String(format: " from %.3f to %.3f MHz", Double($0.lowerBound) / 1e6, Double($0.upperBound) / 1e6) }
    guard let reply = found.get() else {
      var failure = ControlReply.failure(
        "No peak at or above \(level) dBm\(span ?? "") within \(Int(timeout)) s.", code: .timeout)
      failure.retry = true
      json ? print(failure.line()) : complain(failure)
      return exitStatus(failure)
    }
    if json {
      print(reply.line())
    } else {
      for peak in reply.peaks ?? [] {
        print(String(format: "%.3f MHz  %.1f dBm", Double(peak.frequency) / 1e6, PeakHold.unsignedZero(peak.level, decimals: 1)))
      }
    }
    return 0
  }

  /// A file wanted on the standard output (`-o -`): its bytes there, the reply on the standard error, the file gone.
  static func deliverFile(_ reply: ControlReply, command: String) -> Int32 {
    var reply = reply
    guard reply.ok, let file = reply.file else {
      json ? FileHandle.standardError.write(Data((reply.line() + "\n").utf8)) : complain(reply)
      return exitStatus(reply)
    }
    let data = FileManager.default.contents(atPath: file)
    try? FileManager.default.removeItem(atPath: file)
    guard let data else {
      let failure = ControlReply.failure("Couldn't read the file back from \(file).")
      json ? FileHandle.standardError.write(Data((failure.line() + "\n").utf8)) : complain(failure)
      return exitStatus(failure)
    }
    FileHandle.standardOutput.write(data)
    reply.file = "-"
    let words = json ? reply.line() : describe(reply, command: command)
    FileHandle.standardError.write(Data((words + "\n").utf8))
    return exitStatus(reply)
  }

  /// A failure said as the command line says them, and its exit status.
  static func failed(_ message: String, code: ControlReply.Code) -> Int32 {
    let failure = ControlReply.failure(message, code: code)
    json ? print(failure.line()) : complain(failure)
    return exitStatus(failure)
  }

  /// `console [--hold] [--name NAME] [--purpose TEXT] [--show]`: the analyzer's console in a terminal, through the app
  /// (or the command line's own session with the window closed), in a session: type a command, read its reply. A line
  /// of JSON is a request (help json). The input's end (Control-D), or Control-C, ends it.
  static func console(_ options: ControlRequest, opened: Bool) -> Int32 {
    let name = options.name ?? "console"
    var opening = ControlRequest(command: "session", name: name)
    opening.hold = options.hold
    opening.purpose = options.purpose
    opening.wait = options.wait
    opening.pid = getpid()
    opening.cwd = FileManager.default.currentDirectoryPath
    opening.closeAtEnd = options.closeAtEnd == true && opened
    let answers = AnswerBox()
    let terminal = isatty(0) != 0
    @Sendable func show(_ line: ControlReply) {
      if line.type == "event" {
        guard line.event != "session.closed" || line.reason != "ended" else { return }
        let detail = [line.reason, line.by, line.note].compactMap { $0 }.joined(separator: ", ")
        FileHandle.standardError.write(Data("· \(line.event ?? "event")\(detail.isEmpty ? "" : ": \(detail)")\n".utf8))
      } else if !answers.give(line) {
        print(line.line())  // a reply nobody waits for (a JSON line's): as it is
      }
    }
    var link: ControlClient.SessionConnection?
    var own: (session: Session, automation: Automation, id: String)?
    var alone: String?  // an older app's session: each request on a connection of its own
    do {
      if let (first, connection) = try ControlClient.openSession(opening, timeout: 60, event: { show($0) }) {
        warnIfOtherCopy(first)  // first: an older app refuses the session, and the warning says why
        guard first.ok else {
          complain(first)
          return exitStatus(first)
        }
        link = connection
        if !takesRequests(first) { alone = first.session }
      } else {
        let session = Session()
        session.live = false
        session.keepsAnalyzer = options.hold == true
        let automation = Automation(session: session, isApp: false, version: version, build: build)
        Preferences.configure(automation)
        session.start()
        let id = automation.openLocalSession(name: name, pid: getpid(), purpose: options.purpose, hold: options.hold == true)
        own = (session, automation, id)
      }
    } catch {
      return failed("Couldn't read \(Edition.name)'s answer. \(error.localizedDescription)", code: .unanswered)
    }
    signal(SIGINT, SIG_IGN)
    let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
    // The first Control-C saves the session's recordings, labels and all, however long that takes, and puts the
    // analyzer back; a second quits at once, what wasn't saved left out and its files removed.
    let signalsCame = SignalCount()
    interrupt.setEventHandler {
      guard signalsCame.next() == 1 else {
        GIFLeftovers.removeAll()
        print("")
        exit(130)
      }
      link?.end()
      guard let own else {
        print("")
        exit(130)
      }
      FileHandle.standardError.write(
        Data("\ntinysa-screen: saving the recordings, waiting for the screen's labels, and putting the analyzer back. Press Control-C again to quit now.\n".utf8))
      Thread {
        own.automation.closeLocalSession(own.id)
        exit(130)
      }.start()
    }
    interrupt.resume()
    if terminal {
      let place = own == nil ? "through \(Edition.name)'s window" : "over USB with \(Edition.name)'s window closed"
      FileHandle.standardError.write(
        Data("The tinySA's console, \(place). Type a command, or help to list them. Press Control-D to end.\n".utf8))
    }
    var number = 0
    while true {
      if terminal {
        print("tinySA> ", terminator: "")
        fflush(stdout)
      }
      guard let typed = readLine(strippingNewline: true) else { break }
      number += 1  // every line counts, as the session numbers them
      let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
      if text.isEmpty {
        if alone == nil { _ = link?.write("\n") }  // counted there too: the next line's number the same on both sides
        continue
      }
      if own != nil || alone != nil {
        let request: ControlRequest
        if text.hasPrefix("{") {
          switch ControlRequest.parse(text) {
          case .success(let parsed): request = parsed
          case .failure(let problem):
            complain(problem)
            continue
          }
        } else {
          request = ControlRequest(command: "send", lines: [text])
        }
        var asked = request
        asked.session = own?.id ?? alone
        asked.name = name
        printAnswer(own.map { $0.automation.handle(asked) } ?? askAlone(asked), plain: !text.hasPrefix("{"))
        continue
      }
      guard let link else { break }
      if text.hasPrefix("{") {
        guard link.write(text + "\n") else { break }
        continue
      }
      let ref = String(number)
      answers.expect(ref)
      guard link.write(text + "\n") else { break }
      guard let reply = answers.wait(ref, while: { !link.hasEnded }) else { break }
      printAnswer(reply, plain: true)
    }
    // The end: the session's recordings saved, its end commands sent.
    if let link {
      if let alone {
        var end = ControlRequest(command: "end")
        end.session = alone
        _ = askAlone(end)
      } else {
        link.write("{\"command\":\"end\"}\n")
      }
      while !link.hasEnded { Thread.sleep(forTimeInterval: 0.05) }
      link.end()
    }
    if let own {
      own.automation.closeLocalSession(own.id)
      own.session.stop()
    }
    return 0
  }

  /// A console reply as a person reads it: the analyzer's words, or the failure with its code.
  static func printAnswer(_ reply: ControlReply, plain: Bool) {
    guard plain else {
      print(reply.line())
      return
    }
    if reply.ok {
      let words = (reply.replies ?? []).map(\.reply).joined(separator: "\n")
      if !words.isEmpty { print(words) }
    } else {
      complain(reply)
    }
  }

  /// `completions zsh`: a completion script for zsh, from the commands and options as `help` has them. In ~/.zshrc:
  /// `eval "$(tinysa-screen completions zsh)"`.
  static func completions(_ shell: String?) -> Int32 {
    guard shell == "zsh" else {
      return fail(
        "Use completions zsh, then add eval \"$(tinysa-screen completions zsh)\" to ~/.zshrc, after compinit.")
    }
    func clean(_ text: String) -> String {
      text.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "[", with: "(")
        .replacingOccurrences(of: "]", with: ")").replacingOccurrences(of: ":", with: " -")
    }
    var script = """
      #compdef tinysa-screen
      # \(Edition.name)'s command line. In ~/.zshrc, after compinit: eval "$(tinysa-screen completions zsh)"
      _tinysa_screen() {
        local -a commands
        commands=(

      """
    for command in Help.commands { script += "    '\(command.name):\(clean(command.summary))'\n" }
    script += "    'help:the options and examples of a command'\n"
    script += """
        )
        if (( CURRENT == 2 )); then
          _describe 'command' commands
          return
        fi
        case $words[2] in

      """
    for command in Help.commands {
      var specs: [String] = []
      for key in command.options + (command.name == "mcp" ? ["--help"] : ["--json", "--help"]) {  // mcp: no --json
        guard let line = Help.options[key] ?? (key == "--help" ? "--help             this page" : nil) else { continue }
        let parts = line.split(separator: "\n").first.map(String.init) ?? line
        guard let gap = parts.range(of: "  ") else { continue }
        let head = parts[..<gap.lowerBound].split(separator: " ").map(String.init)
        let about = clean(parts[gap.upperBound...].trimmingCharacters(in: .whitespaces))
        var i = 0
        while i < head.count {
          let flag = head[i].trimmingCharacters(in: CharacterSet(charactersIn: ","))
          guard flag.hasPrefix("-") else {
            i += 1
            continue
          }
          let next = i + 1 < head.count ? head[i + 1] : ""
          let takes = !next.isEmpty && !next.hasPrefix("-")
          let value = flag == "--output" || flag == "-o" ? ":file:_files" : (takes ? ":value:" : "")
          specs.append("'\(flag)[\(about)]\(value)'")
          i += takes ? 2 : 1
        }
      }
      if command.name == "help" { continue }
      script += "    \(command.name)) _arguments \(Array(Set(specs)).sorted().joined(separator: " ")) ;;\n"
    }
    script += """
          help) _describe 'command' commands ;;
        esac
      }
      compdef _tinysa_screen tinysa-screen

      """
    print(script, terminator: "")
    return 0
  }
}

/// Replies a console waits for, by ref.
final class AnswerBox: @unchecked Sendable {
  private let lock = NSLock()
  private var expected: Set<String> = []
  private var answers: [String: ControlReply] = [:]

  func expect(_ ref: String) { lock.lock(); expected.insert(ref); lock.unlock() }

  /// A reply someone waits for, given them (false: nobody waits for it).
  func give(_ reply: ControlReply) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard let ref = reply.ref, expected.contains(ref) else { return false }
    answers[ref] = reply
    return true
  }

  func wait(_ ref: String, while going: () -> Bool) -> ControlReply? {
    while going() {
      lock.lock()
      if let reply = answers.removeValue(forKey: ref) {
        expected.remove(ref)
        lock.unlock()
        return reply
      }
      lock.unlock()
      Thread.sleep(forTimeInterval: 0.02)
    }
    lock.lock()
    defer { lock.unlock() }
    expected.remove(ref)
    return answers.removeValue(forKey: ref)
  }
}
