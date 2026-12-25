import TinySAKit
import XCTest

@testable import TinySAScreen

/// The command line's parsing, which needs neither the app nor an analyzer: which word is the command, the options that
/// take a value, and misplaced options and unquoted commands refused before anything is sent. Each run here has
/// --dry-run, so a request a check let through is only shown, never sent.
final class CommandLineTests: XCTestCase {
  private let output = FileManager.default.temporaryDirectory.appendingPathComponent("tinysa-screen-cli-test").path

  override func tearDown() {
    LabelCache.enabled = false  // `run` turns it on, as the command line does: tests leave the user's cache alone
    super.tearDown()
  }

  /// The command is the first word that isn't an option or an option's value, whichever option it follows.
  /// status's words for the tinySA's measuring: each part where it's known.
  func testStatusWordsForTheReadings() {
    var reply = ControlReply(ok: true)
    XCTAssertNil(CommandLineTool.readingsText(reply))
    reply.rbw = 300_000
    reply.sweepTime = 0.535
    reply.externalGain = -20
    XCTAssertEqual(
      CommandLineTool.readingsText(reply), "RBW \(Frequency.format(300_000)), sweep time 0.535 s, External gain \u{2212}20.0 dB.")
    reply.externalGain = 0
    reply.sweepTime = nil
    XCTAssertEqual(CommandLineTool.readingsText(reply), "RBW \(Frequency.format(300_000)), External gain 0 dB.")
  }

  func testTheCommandIsTheFirstWordThatIsntAnOptionsValue() {
    XCTAssertEqual(CommandLineTool.commandIndex(["--timeout", "30", "wait", "--picture"]), 2)
    XCTAssertEqual(CommandLineTool.commandIndex(["--above", "-70", "peaks", "-s", "10"]), 2)
    XCTAssertEqual(CommandLineTool.commandIndex(["--until-above", "-50", "--timeout", "60", "peaks"]), 4)
    XCTAssertEqual(CommandLineTool.commandIndex(["--every", "5", "picture", "--quiet"]), 2)
    XCTAssertEqual(CommandLineTool.commandIndex(["--save-to", "gifs", "mcp"]), 2)
    XCTAssertEqual(CommandLineTool.commandIndex(["--name", "status", "record"]), 2, "a program called status")
    XCTAssertEqual(CommandLineTool.commandIndex(["--json", "status"]), 1)
  }

  /// Each option the help shows with a value takes the word after it as its value, never as the command.
  func testEachOptionShownWithAValueTakesOne() {
    for line in Help.options.values {
      let first = line.split(separator: "\n").first.map(String.init) ?? line
      guard let gap = first.range(of: "  ") else { continue }
      let words = first[..<gap.lowerBound].split(separator: " ").map {
        $0.trimmingCharacters(in: CharacterSet(charactersIn: ","))
      }
      for (i, word) in words.enumerated() where word.hasPrefix("-") && i + 1 < words.count {
        guard !words[i + 1].hasPrefix("-") else { continue }
        XCTAssertTrue(CommandLineTool.valued.contains(word), "\(word) takes a value")
      }
    }
  }

  /// --large is --scale 2 (as the editor names it; --sharp too): a GIF's or a screenshot's size, a usage failure
  /// where there's no picture to size.
  func testSharpGoesOnlyWithPictures() {
    func run(_ words: String...) -> Int32 { CommandLineTool.run(["tinysa-screen"] + words + ["--dry-run"]) }
    XCTAssertEqual(run("screenshot", "--sharp", "-o", output + ".png"), 0)
    XCTAssertEqual(run("record", "-s", "5", "--sharp", "-o", output + ".gif"), 0, "a GIF twice the screen's size")
    XCTAssertEqual(run("peaks", "--sharp"), 2)
    XCTAssertEqual(run("send", "vbat", "--sharp"), 2)
    XCTAssertEqual(run("peaks", "--small"), 2)
    XCTAssertEqual(run("screenshot", "--large", "-o", output + ".png"), 0)
    XCTAssertEqual(run("record", "-s", "5", "--actual", "-o", output + ".gif"), 0, "a GIF at the screen's own size")
    XCTAssertEqual(run("peaks", "--large"), 2)
    XCTAssertEqual(run("peaks", "--actual"), 2)
  }

  /// The new names ask for the same sizes as the older ones.
  func testLargeAndActualAreTheSizesSharpAndSmallWere() {
    for (new, old) in [("--large", "--sharp"), ("--actual", "--small")] {
      let a = printed(["screenshot", new, "-o", output + ".png", "--dry-run"])
      let b = printed(["screenshot", old, "-o", output + ".png", "--dry-run"])
      XCTAssertEqual(a.status, 0, new)
      XCTAssertTrue(a.text.contains("\"scale\""), "\(new): \(a.text)")
      XCTAssertEqual(a.text, b.text, "\(new) asks what \(old) does")
    }
  }

  /// A GIF's labels above the screen follow Settings › GIFs unless asked: --label-overflow or --no-label-overflow, for
  /// record, capture, a screenshot and the picture of peaks, never peaks without a picture.
  func testLabelsAboveTheScreenGoWithGIFsAndPictures() {
    let off = printed(["record", "-s", "5", "--no-label-overflow", "-o", output + ".gif", "--dry-run", "--json"])
    XCTAssertEqual(off.status, 0, off.text)
    XCTAssertTrue(off.text.contains(#""labelOverflow":false"#), off.text)
    let on = printed(["capture", "-s", "5", "--label-overflow", "-o", output + ".gif", "--dry-run", "--json"])
    XCTAssertEqual(on.status, 0, on.text)
    XCTAssertTrue(on.text.contains(#""labelOverflow":true"#), on.text)
    let settings = printed(["record", "-s", "5", "-o", output + ".gif", "--dry-run", "--json"])
    XCTAssertFalse(settings.text.contains("labelOverflow"), "as Settings has it: \(settings.text)")
    for words in [["screenshot"], ["peaks", "-s", "5"]] {
      let picture = printed(words + ["--no-label-overflow", "-o", output + ".png", "--dry-run", "--json"])
      XCTAssertEqual(picture.status, 0, picture.text)
      XCTAssertTrue(picture.text.contains(#""labelOverflow":false"#), picture.text)
    }
    XCTAssertEqual(printed(["peaks", "--no-label-overflow", "--dry-run"]).status, 2)
  }

  /// --theme light, dark or window goes with every GIF and picture, dark without it, and a dry run says which it would
  /// be. Any other value is refused before anything is asked of the app, and so is a theme with no picture to have it.
  func testTheThemeGoesWithGIFsAndPictures() {
    let commands: [(words: [String], file: String)] = [
      (["record", "-s", "5"], ".gif"), (["record-start"], ".gif"), (["capture"], ".gif"), (["screenshot"], ".png"),
      (["peaks", "-s", "5"], ".png"),
    ]
    for (words, file) in commands {
      let plain = printed(words + ["-o", output + file, "--dry-run", "--json"])
      XCTAssertTrue(plain.text.contains(#"},"theme":"dark"}"#), plain.text)
      for theme in ["light", "dark", "window"] {
        let asked = printed(words + ["--theme", theme, "-o", output + file, "--dry-run", "--json"])
        XCTAssertEqual(asked.status, 0, asked.text)
        XCTAssertTrue(asked.text.contains("\"theme\":\"\(theme)\""), asked.text)
        let used = theme == "window" ? Preferences.programTheme().rawValue : theme
        XCTAssertTrue(asked.text.contains("},\"theme\":\"\(used)\"}"), asked.text)
      }
      XCTAssertEqual(printed(words + ["--theme", "white", "-o", output + file, "--dry-run"]).status, 2)
      XCTAssertEqual(printed(words + ["-o", output + file, "--theme"]).status, 2)
    }
    XCTAssertTrue(printed(["screenshot", "--theme", "light", "-o", output + ".png", "--dry-run"]).text.contains("\nTheme: light"))
    XCTAssertEqual(printed(["peaks", "--theme", "light", "--dry-run"]).status, 2, "no picture")
    XCTAssertFalse(printed(["peaks", "--dry-run", "--json"]).text.contains("theme"))
    // Each one's help has it, with an example.
    for command in ["record", "record-start", "capture", "screenshot", "peaks"] {
      let page = Help.page(command) ?? ""
      XCTAssertTrue(page.contains("--theme light|dark|window"), command)
      XCTAssertTrue(page.contains("tinysa-screen \(command) ") && page.components(separatedBy: "Examples:").last?.contains("--theme ") == true, command)
    }
  }

  /// What a run prints on the standard output (a dry run's request), and its exit status.
  private func printed(_ words: [String]) -> (status: Int32, text: String) {
    let pipe = Pipe()
    fflush(stdout)
    let saved = dup(STDOUT_FILENO)
    dup2(pipe.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
    let status = CommandLineTool.run(["tinysa-screen"] + words)
    fflush(stdout)
    dup2(saved, STDOUT_FILENO)
    close(saved)
    try? pipe.fileHandleForWriting.close()
    return (status, String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
  }

  /// A script's calls in a session (`session -- COMMAND`) are the session's, a recording with a span of its own too: its
  /// hold lets them in.
  func testARecordWithASpanJoinsTheSessionItsRunIn() {
    setenv("TINYSA_SCREEN_SESSION", "8F2C-test", 1)
    defer { unsetenv("TINYSA_SCREEN_SESSION") }
    let shown = printed([
      "record", "-s", "5", "--start", "902M", "--stop", "928M", "-o", output + ".gif", "--dry-run", "--json",
    ])
    XCTAssertEqual(shown.status, 0)
    XCTAssertTrue(shown.text.contains(#""session":"8F2C-test""#), shown.text)
  }

  /// In a session (`session -- COMMAND`), clear-peaks without --id clears all the session's peaks, as the session's
  /// own request without an id does. Outside one it needs the recording's id, and record-stop always does.
  func testClearPeaksWithoutAnIdClearsTheSessionsPeaks() {
    let before = ProcessInfo.processInfo.environment["TINYSA_SCREEN_SESSION"]
    unsetenv("TINYSA_SCREEN_SESSION")
    defer {
      if let before { setenv("TINYSA_SCREEN_SESSION", before, 1) } else { unsetenv("TINYSA_SCREEN_SESSION") }
    }
    XCTAssertEqual(printed(["clear-peaks", "--dry-run", "--json"]).status, 2, "outside a session, which recording?")
    XCTAssertEqual(printed(["clear-peaks", "--id", "run1", "--dry-run", "--json"]).status, 0)
    setenv("TINYSA_SCREEN_SESSION", "8F2C-test", 1)
    let all = printed(["clear-peaks", "--dry-run", "--json"])
    XCTAssertEqual(all.status, 0, all.text)
    XCTAssertTrue(all.text.contains(#""session":"8F2C-test""#), all.text)
    XCTAssertFalse(all.text.contains(#""id""#), all.text)
    let one = printed(["clear-peaks", "--id", "run1", "--dry-run", "--json"])
    XCTAssertEqual(one.status, 0, one.text)
    XCTAssertTrue(one.text.contains(#""id":"run1""#) && one.text.contains(#""session":"8F2C-test""#), one.text)
    XCTAssertEqual(printed(["record-stop", "--dry-run", "--json"]).status, 2, "a recording is stopped by its id")
  }

  /// clear-peaks in words says the peaks were cleared, and when.
  func testClearPeaksSaysWhenThePeaksWereCleared() {
    var reply = ControlReply(ok: true)
    reply.t = 1_795_000_000
    let words = CommandLineTool.describe(reply, command: "clear-peaks")
    XCTAssertTrue(words.hasPrefix("Peaks cleared at "), words)
    XCTAssertFalse(words.contains("Saved"), words)
  }

  /// A record on the span as it is goes as record-start and record-stop. What the tinySA was set up as first is in the
  /// start's reply only, so the record's own reply takes it from there.
  func testARecordSaysWhatWasSetUpFirst() {
    var begun = ControlReply(ok: true)
    begun.id = "record"
    begun.setUp = ["Trace 2: Max Decay", "Waterfall: Small"]
    var stopped = ControlReply(ok: true)
    stopped.file = "/tmp/band.gif"
    stopped.seconds = 30
    let reply = CommandLineTool.recorded(begun: begun, stopped: stopped)
    XCTAssertEqual(reply.setUp, ["Trace 2: Max Decay", "Waterfall: Small"])
    XCTAssertEqual(reply.file, "/tmp/band.gif", "the rest is the stop's")
    let words = CommandLineTool.describe(reply, command: "record")
    XCTAssertTrue(words.contains("Set up first as recommended: Trace 2: Max Decay, Waterfall: Small."), words)
    begun.setUp = nil
    XCTAssertNil(CommandLineTool.recorded(begun: begun, stopped: stopped).setUp, "nothing was set up")
    XCTAssertFalse(
      CommandLineTool.describe(CommandLineTool.recorded(begun: begun, stopped: stopped), command: "record")
        .contains("Set up first"))
  }

  /// A clean start is said in the record-start's reply, so a record on the span as it is takes it from there, its
  /// notes before the stop's, and says it in words.
  func testARecordSaysItStartedClean() {
    var begun = ControlReply(ok: true)
    begun.id = "record"
    begun.tracesCleared = [2]
    begun.quiet = true
    begun.quietWaited = 3.4
    var stopped = ControlReply(ok: true)
    stopped.file = "/tmp/band.gif"
    stopped.notes = ["The picture stopped."]
    var reply = CommandLineTool.recorded(begun: begun, stopped: stopped)
    XCTAssertEqual(reply.tracesCleared, [2])
    XCTAssertEqual(reply.quiet, true)
    XCTAssertEqual(reply.quietWaited, 3.4)
    var words = CommandLineTool.describe(reply, command: "record")
    XCTAssertTrue(words.contains("Started clean once the tinySA was quiet, after 3.4 s. Trace 2 was cleared first."), words)
    begun.quiet = false
    begun.quietWaited = 60
    begun.tracesCleared = [2, 3, 4]
    begun.notes = ["The tinySA is paused, so its traces clear with its next sweep."]
    reply = CommandLineTool.recorded(begun: begun, stopped: stopped)
    XCTAssertEqual(reply.notes, ["The tinySA is paused, so its traces clear with its next sweep.", "The picture stopped."])
    words = CommandLineTool.describe(reply, command: "record")
    XCTAssertTrue(
      words.contains(
        "Started clean without a quiet spell, after waiting 60 s for one. Traces 2, 3 and 4 were cleared first."),
      words)
    // No sweep read for one (--quiet-wait 0, a paused tinySA): no wait is said, not "0 s".
    begun.quietWaited = nil
    words = CommandLineTool.describe(CommandLineTool.recorded(begun: begun, stopped: stopped), command: "record")
    XCTAssertTrue(words.contains("Started clean. Traces 2, 3 and 4 were cleared first."), words)
    XCTAssertFalse(words.contains("for 0 s") || words.contains("after 0 s"), words)
    begun.quiet = nil
    begun.quietWaited = nil
    begun.tracesCleared = []
    XCTAssertTrue(
      CommandLineTool.describe(CommandLineTool.recorded(begun: begun, stopped: stopped), command: "record")
        .contains("Started clean. No trace on the tinySA held anything to clear."))
    begun.tracesCleared = nil
    XCTAssertFalse(
      CommandLineTool.describe(CommandLineTool.recorded(begun: begun, stopped: stopped), command: "record")
        .contains("Started clean"), "not cleared: the notes say why")
    func run(_ words: String...) -> Int32 { CommandLineTool.run(["tinysa-screen"] + words + ["--dry-run"]) }
    XCTAssertEqual(run("record", "-s", "5", "--clean-start", "--quiet-for", "0", "-o", output + ".gif"), 0)
    XCTAssertEqual(run("record-start", "--clean-start", "--quiet-below", "-70", "--quiet-wait", "20"), 0)
    XCTAssertEqual(run("record", "-s", "5", "--quiet-for", "3", "-o", output + ".gif"), 2, "a quiet spell goes with --clean-start")
    XCTAssertEqual(run("peaks", "--clean-start"), 2)
    XCTAssertEqual(run("record-start", "--clean-start", "--quiet-for", "-1"), 2)
    // No number of seconds or level: a wait without end, or none at all.
    let endless = [("--quiet-for", "inf"), ("--quiet-wait", "inf"), ("--quiet-wait", "nan"), ("--quiet-below", "-inf")]
    for (option, value) in endless {
      XCTAssertEqual(run("record-start", "--clean-start", option, value), 2, "\(option) \(value)")
    }
    XCTAssertEqual(run("record-start", "--clean-start", "--quiet-wait", "0"), 0, "0: no wait")
  }

  /// A trace that fails before its first sweep ends with a failure in place of sweeps.ended. Its exit status follows
  /// the failure's code, as any failed request's does, through the open app as with the window closed.
  func testATraceThatFailsBeforeItsFirstSweepDoesntExitZero() {
    typealias Tool = CommandLineTool
    let keypad = ControlReply.failure("keypad active", code: .keypad)
    XCTAssertEqual(Tool.traceStatus(failure: keypad, ended: nil), 3, "try again later")
    let unsupported = ControlReply.failure("Sweeps can be read only from a tinySA.", code: .unsupported)
    XCTAssertEqual(Tool.traceStatus(failure: unsupported, ended: nil), 1)
    let failed = ControlReply.failure("Couldn't read the tinySA's sweep.", code: .failed)
    XCTAssertEqual(Tool.traceStatus(failure: failed, ended: nil), 1)
    var ended = ControlReply(ok: true)
    ended.event = "sweeps.ended"
    ended.n = 10
    XCTAssertEqual(Tool.traceStatus(failure: nil, ended: ended), 0, "its sweeps came")
    ended.code = ControlReply.Code.keypad.rawValue
    ended.note = "keypad active"
    XCTAssertEqual(Tool.traceStatus(failure: nil, ended: ended), 1, "stopped on a problem after some sweeps")
  }

  /// peaks --follow shows every peak as it changes. A level or a range of frequencies given with it was left out
  /// without a word, and is now a usage failure that names the option.
  func testFollowedPeaksRefuseALevelAndARange() {
    func run(_ words: String...) -> Int32 { CommandLineTool.run(["tinysa-screen"] + words + ["--dry-run"]) }
    XCTAssertEqual(run("peaks", "--follow", "--above", "-60"), 2)
    XCTAssertEqual(run("peaks", "--follow", "--events", "--above", "-60"), 2)
    XCTAssertEqual(run("peaks", "--follow", "--start", "902M", "--stop", "915M"), 2)
    XCTAssertEqual(run("peaks", "--follow"), 0)
    XCTAssertEqual(run("peaks", "--follow", "--events", "--seconds", "30"), 0)
    XCTAssertEqual(run("peaks", "--above", "-60"), 0, "over seconds, a level is taken")
    XCTAssertEqual(run("peaks", "--above", "-60", "--start", "902M", "--stop", "915M"), 0)
    XCTAssertEqual(run("peaks", "--until-above", "-50", "--start", "902M", "--stop", "915M"), 0)
    XCTAssertEqual(run("peaks", "--min-height", "8", "--relative-height", "50%"), 0)
    XCTAssertEqual(run("peaks", "--min-height", "nan"), 2, "not a number")
    XCTAssertEqual(run("peaks", "--relative-height", "nan%"), 2, "not a number")
    XCTAssertEqual(run("peaks", "--min-height", "inf"), 2)
    let refused = printed(["peaks", "--follow", "--above", "-60", "--dry-run", "--json"])
    XCTAssertTrue(refused.text.contains("--above") && refused.text.contains(#""code":"usage""#), refused.text)
  }

  /// peaks over seconds sends its level and its frequencies with the request, as the MCP server sends its level, so
  /// the peaks are left out where they're held and a picture labels the ones the reply lists. Followed peaks
  /// (--until-above) are looked through by the command line, and send neither.
  func testPeaksSendTheirLevelAndFrequenciesWithTheRequest() {
    let shown = printed([
      "peaks", "-s", "5", "--above", "-60", "--start", "902M", "--stop", "915M", "-o", output + ".png", "--dry-run",
      "--json",
    ])
    XCTAssertEqual(shown.status, 0, shown.text)
    XCTAssertTrue(shown.text.contains(#""above":-60"#), shown.text)
    XCTAssertTrue(shown.text.contains(#""start":902000000"#) && shown.text.contains(#""stop":915000000"#), shown.text)
    let until = printed(["peaks", "--until-above", "-50", "--start", "902M", "--stop", "915M", "--dry-run", "--json"])
    XCTAssertEqual(until.status, 0, until.text)
    XCTAssertFalse(until.text.contains(#""start""#) || until.text.contains(#""above""#), until.text)
    let half = printed(["peaks", "--start", "902M", "--dry-run", "--json"])
    XCTAssertEqual(half.status, 2, half.text)
  }

  /// An open app from before it took a level or frequencies for peaks (an update installed while it ran) refuses
  /// them by name. It's asked again without what it refused, and no other refusal is asked again.
  func testAnOlderAppIsAskedForItsPeaksWithoutWhatItRefuses() throws {
    var request = ControlRequest(
      command: "peaks", seconds: 5, output: "/tmp/peaks.png", start: 902_000_000, stop: 915_000_000)
    request.above = -60
    var refusal = ControlReply.failure("start: doesn't go with peaks", code: .usage)
    refusal.field = "start"
    let again = try XCTUnwrap(CommandLineTool.withoutRefusedFilter(request, refused: refusal))
    XCTAssertNil(again.start)
    XCTAssertNil(again.stop)
    XCTAssertEqual(again.above, -60, "it took the level")
    XCTAssertEqual(again.output, "/tmp/peaks.png")
    refusal = ControlReply.failure("above: doesn't go with peaks", code: .usage)
    refusal.field = "above"
    let older = try XCTUnwrap(CommandLineTool.withoutRefusedFilter(request, refused: refusal))
    XCTAssertNil(older.above)
    XCTAssertNil(older.start)
    var other = ControlReply.failure("seconds: 1 to 600, or any length with follow", code: .usage)
    other.field = "seconds"
    XCTAssertNil(CommandLineTool.withoutRefusedFilter(request, refused: other))
    XCTAssertNil(CommandLineTool.withoutRefusedFilter(request, refused: ControlReply(ok: true)))
    XCTAssertNil(
      CommandLineTool.withoutRefusedFilter(ControlRequest(command: "sweep", start: 1, stop: 2), refused: refusal))
  }

  /// A record on the span as it is names its recording itself, to stop it by ("record"). That id is the command
  /// line's own, so the record's reply leaves it out, as a `record` request's reply has none.
  func testARecordsReplyLeavesOutTheIdTheCommandLineMadeUp() {
    var begun = ControlReply(ok: true)
    begun.id = "record"
    var stopped = ControlReply(ok: true)
    stopped.id = "record"
    stopped.file = "/tmp/band.gif"
    let reply = CommandLineTool.recorded(begun: begun, stopped: stopped)
    XCTAssertNil(reply.id)
    XCTAssertFalse(reply.line().contains(#""id""#), reply.line())
    XCTAssertEqual(reply.file, "/tmp/band.gif")
  }

  /// peaks with a picture says in words where the PNG went, as a screenshot does, with its size when the app gives it.
  func testThePeaksTextSaysWhereThePictureWent() {
    var reply = ControlReply(ok: true)
    reply.seconds = 10
    reply.peaks = [PeakReading(frequency: 903_795_100, level: -7.6)]
    reply.from = "screen"
    reply.resolution = Resolution(hertz: 57_906, decibels: 0.42)
    XCTAssertFalse(CommandLineTool.describe(reply, command: "peaks").contains("Saved"), "no picture asked for")
    reply.file = "/tmp/peaks.png"
    reply.width = 480
    reply.height = 320
    let words = CommandLineTool.describe(reply, command: "peaks")
    XCTAssertTrue(words.contains("Saved /tmp/peaks.png: 480 × 320"), words)
    reply.width = nil
    reply.height = nil
    let older = CommandLineTool.describe(reply, command: "peaks")
    XCTAssertTrue(older.contains("Saved /tmp/peaks.png") && !older.contains("×"), older)
  }

  /// A session's first line is its hello, or a reply saying why there's none. A signal that comes before it (while
  /// the set-up is read, or the hold waited for) gets such a reply as the session's only line, never session.closed.
  func testASignalBeforeTheHelloIsntASessionClosing() {
    final class Lines: @unchecked Sendable {
      private let lock = NSLock()
      private var all: [ControlReply] = []
      func add(_ line: ControlReply) { lock.lock(); all.append(line); lock.unlock() }
      var said: [ControlReply] { lock.lock(); defer { lock.unlock() }; return all }
    }
    var hello = ControlReply(ok: true)
    hello.type = "hello"
    var closed = ControlReply(ok: true)
    closed.event = "session.closed"
    closed.reason = "interrupted"
    let stopped = ControlReply.failure("Stopped by a signal before the session began.", code: .cancelled)

    // The signal first: the reply saying so is the only line, the hello and what follows unsaid.
    var lines = Lines()
    var out = Printer { [lines] in lines.add($0) }
    XCTAssertFalse(out.interrupt(saying: stopped), "no session began, so none is closed")
    XCTAssertFalse(out.first(hello), "the hello comes too late")
    out.line(closed)
    XCTAssertEqual(lines.said, [stopped])
    XCTAssertFalse(out.interrupt(saying: stopped), "a second signal says nothing more")
    XCTAssertEqual(lines.said.count, 1)

    // The hello first: a signal after it ends the session with its session.closed, as it always did.
    lines = Lines()
    out = Printer { [lines] in lines.add($0) }
    XCTAssertTrue(out.first(hello))
    XCTAssertTrue(out.interrupt(saying: stopped))
    out.line(closed)
    XCTAssertEqual(lines.said, [hello, closed])

    // An event the app sent right behind its hello, read on another thread before the hello is printed: after it.
    lines = Lines()
    out = Printer { [lines] in lines.add($0) }
    var event = ControlReply(ok: true)
    event.event = "hold.granted"
    out.line(event)
    XCTAssertEqual(lines.said, [], "nothing before the first line")
    XCTAssertTrue(out.first(hello))
    XCTAssertEqual(lines.said, [hello, event])
  }

  /// `peaks --follow` exits by its failure's code, the first line's or a later one's, as any failed request does: 2
  /// for a usage error the app finds (seconds under 1), 3 to try again later. Through the open app it exited 1 for any
  /// first line that failed and 0 after a later one, and with the window closed 1 whatever the code.
  func testAFollowExitsByItsFailuresCode() {
    typealias Tool = CommandLineTool
    XCTAssertEqual(Tool.followStatus(failure: .failure("Follow for at least 1 second.", code: .usage)), 2)
    XCTAssertEqual(Tool.followStatus(failure: .failure("keypad active", code: .keypad)), 3, "try again later")
    XCTAssertEqual(Tool.followStatus(failure: .failure("held", code: .held)), 3)
    XCTAssertEqual(Tool.followStatus(failure: .failure("Peaks work only with a tinySA.", code: .unsupported)), 1)
    XCTAssertEqual(Tool.followStatus(failure: nil), 0, "Control-C, or its seconds over")
  }

  /// The open app's version for the other-copy warning: from the reply when it says it (a hello, status), else asked:
  /// `version`, then `status` for an app before 1.6.0 (which has no `version` request, and says no build).
  func testTheOpenAppsVersionIsFoundOlderAppsToo() {
    var asked: [String] = []
    func app(_ version: String, build: String? = nil) -> ControlReply {
      var reply = ControlReply(ok: true)
      reply.app = true
      reply.version = version
      reply.build = build
      return reply
    }
    let refused = ControlReply.failure("Unknown command \"session\"", code: .usage)
    let older = CommandLineTool.appVersion(from: refused) { command in
      asked.append(command)
      return command == "status" ? app("1.5.0") : .failure("Unknown command \"\(command)\"", code: .usage)
    }
    XCTAssertEqual(older, VersionInfo(version: "1.5.0", build: nil))
    XCTAssertEqual(asked, ["version", "status"])
    asked.removeAll()
    var hello = app("1.6.0", build: "182")
    hello.type = "hello"
    let known = CommandLineTool.appVersion(from: hello) { command in
      asked.append(command)
      return nil
    }
    XCTAssertEqual(known, VersionInfo(version: "1.6.0", build: "182"))
    XCTAssertEqual(asked, [], "the hello says it")
    XCTAssertNil(CommandLineTool.appVersion(from: refused) { _ in nil }, "no app answers")
  }

  /// A recording's Control-C, one after another: the first stops it and saves it where the stop is read; through the
  /// app a second quits (the app still saves it), with the window closed a second saves it without waiting for the
  /// labels and a third quits; where the stop isn't read (an app before 1.6.0), the first quits, as it always did.
  func testARecordingsControlCs() {
    typealias Signals = RecordingSignals
    XCTAssertEqual((1...3).map { Signals.step($0, read: true, here: false) }, [.stop, .quit, .quit], "the app's")
    XCTAssertEqual((1...3).map { Signals.step($0, read: true, here: true) }, [.stop, .saveNow, .quit], "here")
    XCTAssertEqual(Signals.step(1, read: false, here: false), .quit, "an app that doesn't read the stop")
    XCTAssertEqual(
      Signals.words(for: .stop, here: false, unsure: false),
      "stopping and saving. Press Control-C again to quit at once.")
    // A clean start's wait: the recording may not have begun, so nothing is promised either way.
    XCTAssertEqual(
      Signals.words(for: .stop, here: false, unsure: true),
      "stopping. If the recording has begun, it's saved. Press Control-C again to quit at once.")
    XCTAssertEqual(
      Signals.words(for: .stop, here: true, unsure: true),
      "stopping. If the recording has begun, it's saved. Press Control-C again to save without waiting for the "
        + "screen's labels.")
    XCTAssertNil(Signals.words(for: .quit, here: true, unsure: false))
  }

  /// A word that can't be a command alone ("1", "off") is a command's arguments given unquoted: refused for on-end as
  /// for send.
  func testEndCommandsAreQuotedAsSendsAre() {
    func run(_ words: String...) -> Int32 { CommandLineTool.run(["tinysa-screen"] + words + ["--dry-run"]) }
    XCTAssertEqual(run("send", "marker", "1", "on"), 2)
    XCTAssertEqual(run("send", "marker 1 on", "sweep"), 0)
    setenv("TINYSA_SCREEN_SESSION", UUID().uuidString, 1)  // on-end works in a session
    defer { unsetenv("TINYSA_SCREEN_SESSION") }
    XCTAssertEqual(run("on-end", "marker", "1", "off"), 2)
    XCTAssertEqual(run("on-end", "marker 1 off", "menu"), 0)
  }

  /// The peaks in words say where their numbers came from: a point of the sweep for the measured levels, a pixel only
  /// for the screen.
  func testThePeaksTextSaysWhereTheNumbersCameFrom() {
    var reply = ControlReply(ok: true)
    reply.seconds = 12
    reply.peaks = [PeakReading(frequency: 903_795_100, level: -7.59)]
    reply.from = "data"
    reply.resolution = Resolution(hertz: 57_906, decibels: 0.01)
    let data = CommandLineTool.describe(reply, command: "peaks")
    XCTAssertTrue(data.contains("a point and 0.01 dB, from the measured levels"), data)
    XCTAssertFalse(data.contains("read from the screen"), data)
    reply.from = "screen"
    reply.resolution = Resolution(hertz: 57_906, decibels: 0.42)
    let screen = CommandLineTool.describe(reply, command: "peaks")
    XCTAssertTrue(screen.contains("per pixel, read from the screen"), screen)
  }

  /// No peaks at or above a level isn't a quiet trace: with a filter, the empty list says only that none passed it.
  func testNoPeaksAboveALevelIsntAQuietTrace() {
    var reply = ControlReply(ok: true)
    reply.seconds = 8
    reply.peaks = []
    reply.from = "screen"
    reply.resolution = Resolution(hertz: 57_906, decibels: 0.42)
    let filtered = CommandLineTool.describe(reply, command: "peaks", only: "at or above -60.0 dBm")
    XCTAssertTrue(filtered.contains("None at or above -60.0 dBm."), filtered)
    XCTAssertFalse(filtered.contains("within 6 dB"), filtered)
    XCTAssertTrue(CommandLineTool.describe(reply, command: "peaks").contains("stayed within 6 dB of its noise"))
  }

  /// A command waits for an app on its way open until it answers, or is gone, and doesn't ask one that's been open a
  /// while. Up to 1.9.0 it took the tinySA from the app that was opening (2026-12-25).
  func testACommandWaitsForAnAppOnItsWayOpen() {
    var asked = 0
    CommandLineTool.waitForAnOpeningApp(opening: { true }, answers: { asked += 1; return asked == 3 }, pause: 0)
    XCTAssertEqual(asked, 3, "until it answers")
    var looks = 0
    CommandLineTool.waitForAnOpeningApp(opening: { looks += 1; return looks < 3 }, answers: { false }, pause: 0)
    XCTAssertEqual(looks, 3, "until it's gone")
    CommandLineTool.waitForAnOpeningApp(opening: { false }, answers: { XCTFail("asked"); return false }, pause: 0)
  }
}
