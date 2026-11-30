import Foundation

/// A session's input as the session protocol has it (docs/SESSIONS.md), however it comes: a program's standard input
/// (`send --stdin` with the window closed) or its connection to the app. A line at a time, each a request as JSON or a
/// console command as typed, each answered by its ref (a plain line's: its line number, every line counted).
/// - Plain lines already waiting together go to the analyzer as one job, each still answered on its own.
/// - A request with a ref that doesn't use the analyzer's console runs beside the rest, answered when it's done; one
///   that uses it only to begin (a screenshot's picture) begins in order and finishes beside.
/// - `end`, or the input's end, ends it, once what runs beside is answered.
public enum SessionInput {
  /// How the input ended: `end` asked (with its ref), or the input's end.
  public struct Ending: Equatable, Sendable {
    public var asked: Bool
    public var ref: String?
  }

  /// The most plain lines in one job.
  public static let batchMost = 50

  /// Reads lines (`next` waits for one, nil at the input's end; `peek` gives the next only if it's here already) until
  /// the end: each request filled in by `prepare` (its session, its name), carried out by `carry`, its reply to `out`.
  /// `start` begins a request with a ref in order when it can finish beside (`Automation.start`), nil for the rest.
  /// What runs beside joins `beside`, which is waited for before this returns.
  public static func run(
    next: () -> String?, peek: () -> String?, prepare: (inout ControlRequest) -> Void,
    carry: @escaping @Sendable (ControlRequest) -> ControlReply, out: @escaping @Sendable (ControlReply) -> Void,
    beside: DispatchGroup = DispatchGroup(), start: (ControlRequest) -> Automation.Begun? = { _ in nil }
  ) -> Ending {
    defer { beside.wait() }
    var number = 0
    while let raw = next() {
      let text = raw.trimmingCharacters(in: .whitespaces)
      number += 1
      if text.isEmpty { continue }
      if !text.hasPrefix("{") {
        // Console commands already waiting with this one (sent together) go to the analyzer as one job, each still
        // answered on its own, by its line's number: one pause of the live screen for them all.
        var batch = [(text: text, number: number)]
        while batch.count < batchMost, let more = peek()?.trimmingCharacters(in: .whitespacesAndNewlines),
          !more.isEmpty, !more.hasPrefix("{")
        {
          _ = next()
          number += 1
          batch.append((more, number))
        }
        if batch.count > 1 {
          var request = ControlRequest(command: "send", lines: batch.map(\.text))
          request.keepGoing = true
          prepare(&request)
          let reply = carry(request)
          for (i, line) in batch.enumerated() { out(reply.part(i, ref: String(line.number))) }
          continue
        }
      }
      var request: ControlRequest
      if text.hasPrefix("{") {
        switch ControlRequest.parse(text) {
        case .success(let parsed): request = parsed
        case .failure(let problem):
          out(problem)  // naming the field, with the request's ref
          continue
        }
        if request.command == "end" { return Ending(asked: true, ref: request.ref) }  // what follows isn't read
        if request.command == "session" {  // one is made by its connection's first line, not inside another
          var nested = ControlReply.failure("Already in a session: a session is made by its connection's first line", code: .usage)
          nested.ref = request.ref
          out(nested)
          continue
        }
      } else {
        request = ControlRequest(command: "send", lines: [text])
        request.ref = String(number)  // a plain line's ref: its line number
      }
      prepare(&request)
      let asked = request
      // One that doesn't use the analyzer's console, asked with a ref, runs beside the console work: its reply comes
      // when it's done, by its ref, the lines after it carried on with meanwhile. The rest in order.
      if asked.ref != nil, text.hasPrefix("{"), Automation.runsBeside(asked) {
        beside.enter()
        Thread {
          out(carry(asked))
          beside.leave()
        }.start()
        continue
      }
      // One that uses the console only to begin (a screenshot's picture): begun in order, its rest (the wait for the
      // screen's labels) beside.
      if asked.ref != nil, text.hasPrefix("{"), let begun = start(asked) {
        switch begun {
        case .done(let reply): out(reply)
        case .beside(let rest):
          beside.enter()
          Thread {
            out(rest())
            beside.leave()
          }.start()
        }
        continue
      }
      out(carry(asked))
    }
    return Ending(asked: false, ref: nil)
  }

  /// A request's output as a session gives it, made absolute: from the program's working folder (`cwd`), else the home
  /// folder; `~` expanded.
  public static func absolute(_ path: String, from cwd: String?) -> String {
    let expanded = (path as NSString).expandingTildeInPath
    if expanded.hasPrefix("/") { return expanded }
    let base = cwd.map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser
    return base.appendingPathComponent(expanded).path
  }
}
