import Foundation
import TinySAKit

/// The command line's help: a short overview (`--help`), a page for each command with its options and examples
/// (`help record`, `record --help`), and the session protocol for programs (`help json`).
enum Help {
  struct Command {
    let name: String
    let synopsis: String
    let summary: String
    let about: String
    let options: [String]
    let examples: [String]
  }

  /// Each option's line, by the option (its value as the synopsis shows it).
  static let options: [String: String] = [
    "--seconds": "-s, --seconds N     how long; for capture, how many of the kept seconds (all of them without it)",
    "--until-stopped": "--until-stopped     record until Control-C (or the input's end): the same as no --seconds",
    "--output": "-o, --output FILE   where to save it (an existing file is replaced; - for the standard output; the Save-to\n                    folder, named for the moment, without it)",
    "--dry-run": "--dry-run           check the request and show it, sending nothing",
    "--read-only": "--read-only         no tool that changes the analyzer: no set_span, escape, send or hold",
    "--allow-send": "--allow-send        send: the analyzer's console commands, from a list of safe ones (docs/MCP.md)",
    "--allow-hold": "--allow-hold        hold: the agent may hold the analyzer (let go after 10 minutes without a tool\n                    call, or once the person asks for it back)",
    "--save-to": "--save-to DIR       where its files go (~/Pictures/tinySA Screen MCP), each with a new name",
    "--print-config": "--print-config      the JSON to register it with, for a client set up with a file",
    "--above": "--above L           only the peaks at or above L dBm (with --start F --stop F: only those frequencies)",
    "--until-above": "--until-above L     follow the peaks until one is at or above L dBm (from --start to --stop): that one;\n                    none within --timeout S (60), exit 3",
    "--timeout": "--timeout S         how long to wait at most",
    "--picture": "--picture           wait until there's a picture of the analyzer's screen (exit 3 at --timeout, 30 s)",
    "--start": "--start F --stop F  the span, in hertz or with a unit: 902M, 2.4G, 433.92MHz, 915000000",
    "--keep-span": "--keep-span         record: leave the tinySA on the span afterwards (it's put back otherwise)",
    "--scale": "--scale 1|2         a GIF or screenshot at the screen's own size (1) or twice it (2); a GIF's default is 2,\n                    a screenshot's 1 (--actual is --scale 1, --large is --scale 2)",
    "--speed": "--speed N           play N times faster than it happened (\(ControlRequest.Ranges.said(ControlRequest.Ranges.speed)))",
    "--fps": "--fps N|full        a faster GIF's frames a second at most (\(ControlRequest.Ranges.said(ControlRequest.Ranges.fps))); full, or without it, every frame",
    "--min-playing": "--min-playing S     play at least S seconds (slower than --speed if need be, never under 1×)",
    "--no-peaks": "--no-peaks          no peaks over the screen (they're held and labelled as the window holds them,\n                    Settings › Peak hold, and listed in the reply)",
    "--peak-hold": "--peak-hold S       hold each level S seconds, so peaks fade (until cleared without it)",
    "--no-reset": "--no-reset          leave the tinySA's settings as they are (it's set up first as Settings ›\n                    Recommended Setup has it, only what differs); Trace 1 is still made live for peaks",
    "--caption": "--caption TEXT      a line under the screen with these words",
    "--caption-purpose": "--caption-purpose   a line under the screen saying the session's purpose as it changes",
    "--no-strip": "--no-strip          nothing under the screen (or each part off: --no-date, --no-time, --no-elapsed\n                    (0:10 / 2:30), --no-progress (the bar), --no-speed-label (20×))",
    "--id": "--id ID             which recording (record-start makes one up without it)",
    "--count": "--count N           how many peaks (5; at most \(ControlRequest.Ranges.count.upperBound))",
    "--follow": "--follow            the peaks as they change, until Control-C (or --seconds)",
    "--events": "--events            with --follow: a line each time a peak appears, rises or leaves",
    "--sweeps": "--sweeps N          how many sweeps (until Control-C without it, or --seconds)",
    "--trace": "--trace 0|1|2       which of the analyzer's arrays (data 2, the live trace, by default)",
    "--peaks": "--peaks             with each sweep, the peaks held from the levels themselves",
    "--csv": "--csv               a line of numbers a sweep: n, t0, t1, then its levels",
    "--keep-going": "--keep-going        send every command, each refusal on its own reply, rather than stop at one",
    "--stdin": "--stdin             a session: requests from the standard input, a line each (help json)",
    "--hold": "--hold              no other program changes the analyzer while the session lasts",
    "--purpose": "--purpose TEXT      what it's for, shown in the window with the name",
    "--wait": "--wait S            while the analyzer is held, wait up to S seconds rather than fail (busy, held)",
    "--show": "--show              open the app's window (without taking the focus) if it's closed, and go through it",
    "--close-after": "--close-after       with --show: close the window as the session ends, if this one opened it",
    "--name": "--name NAME         who's asking, shown in the window (the program that ran this, without it)",
    "--json": "--json              the result as a line of JSON, for programs (a failure too, with its code)",
    "--live": "--live, --quiet     the live screen on, or off for the session's hold (a picture by the rate instead)",
    "--picture-sweeps": "--sweeps N          with --quiet: a picture every N sweeps the session runs",
    "--every": "--every S           with --quiet: a picture every S seconds too",
    "--release": "--release           let go of the hold (hold alone takes it back, waiting as --wait says)",
    "--session-close-after": "--close-after       close the window as the session ends, if it opened it",
  ]

  static let gif = [
    "--scale", "--speed", "--fps", "--min-playing", "--no-peaks", "--peak-hold", "--caption", "--caption-purpose",
    "--no-strip",
  ]

  static let commands: [Command] = [
    Command(
      name: "record", synopsis: "record [--seconds N | --until-stopped] [--output FILE.gif | -o -] [options]",
      summary: "record the screen as an animated GIF",
      about:
        "Records the analyzer's screen for N seconds, or until Control-C: a first Control-C stops it and saves the GIF "
        + "(the reply says where it stopped). Through the open app a second quits at once, the app still saving the "
        + "GIF; with the window closed a second saves it at once, without waiting for the screen's labels, and a "
        + "third quits. Its peaks are held over it as the window holds them, and the reply lists every one. With a "
        + "span of its own (--start, --stop) it needs its seconds, and puts the analyzer's span back afterwards, after "
        + "a first Control-C too.",
      options: ["--seconds", "--until-stopped", "--output", "--start", "--keep-span"] + gif
        + ["--no-reset", "--name", "--wait", "--show", "--dry-run", "--json"],
      examples: [
        "tinysa-screen record -s 30 -o ~/Desktop/band.gif",
        "tinysa-screen record --until-stopped -o test.gif --speed 20",
        "tinysa-screen record -s 20 --start 2.4G --stop 2.4835G -o wifi.gif",
      ]),
    Command(
      name: "record-start", synopsis: "record-start --output FILE.gif [--id ID] [options]",
      summary: "start recording, until record-stop",
      about: "Starts a recording that runs until record-stop with its id: through the open app, or in a session.",
      options: ["--output", "--id"] + gif + ["--no-reset", "--name", "--show", "--dry-run", "--json"],
      examples: ["tinysa-screen record-start -o run.gif --id run1 --show"]),
    Command(
      name: "record-stop", synopsis: "record-stop --id ID [--json]",
      summary: "stop a recording and save its GIF",
      about: "Stops it: the GIF saved, and what's in it, every peak it held among it.",
      options: ["--id", "--dry-run", "--json"], examples: ["tinysa-screen record-stop --id run1 --json"]),
    Command(
      name: "clear-peaks", synopsis: "clear-peaks --id ID [--json]",
      summary: "clear a recording's peaks: held afresh from now",
      about: "Clears a recording's held peaks now (in a session, all the session's without --id).",
      options: ["--id", "--dry-run", "--json"], examples: ["tinysa-screen clear-peaks --id run1"]),
    Command(
      name: "capture", synopsis: "capture [--seconds N] --output FILE.gif [options]",
      summary: "save the last seconds the open app kept",
      about: "Saves the seconds the app's window keeps (Settings › Recording) as a GIF: all of them, or the last N.",
      options: ["--seconds", "--output"] + gif + ["--dry-run", "--json"],
      examples: ["tinysa-screen capture -s 15 -o last15.gif --json"]),
    Command(
      name: "screenshot", synopsis: "screenshot --output FILE.png [--scale 1|2] [--no-peaks] [--json]",
      summary: "save the screen as it is now",
      about: "Saves the analyzer's screen as it is now, as the commands before it left it, its peaks held over it.",
      options: ["--output", "--scale", "--no-peaks", "--no-reset", "--show", "--dry-run", "--json"],
      examples: ["tinysa-screen screenshot -o screen.png"]),
    Command(
      name: "sweep", synopsis: "sweep [--start F --stop F] [--json]",
      summary: "the span the tinySA sweeps, or set it",
      about: "Says the span (start, stop, points), or sets it (a tinySA Ultra).",
      options: ["--start", "--wait", "--show", "--dry-run", "--json"],
      examples: ["tinysa-screen sweep --json", "tinysa-screen sweep --start 902M --stop 928M"]),
    Command(
      name: "peaks",
      synopsis: "peaks [--seconds N] [--count N] [--above L | --until-above L [--timeout S]] [--start F --stop F] [--follow [--events]] [--json]",
      summary: "the highest peaks of the live trace",
      about:
        "The highest peaks held over N seconds (10), read from the screen: their frequencies and levels, and how "
        + "finely the screen resolves them. With the window closed the analyzer is asked its span and scale once. "
        + "With --follow, the peaks as they change. --above keeps those at or above a level (is the band quiet?), "
        + "--until-above waits for one, --start and --stop keep those frequencies (the span stays as it is).",
      options: [
        "--seconds", "--count", "--above", "--until-above", "--timeout", "--follow", "--events", "--peak-hold",
        "--no-reset", "--show", "--dry-run", "--json",
      ],
      examples: [
        "tinysa-screen peaks -s 30 --json", "tinysa-screen peaks -s 10 --above -70 --json",
        "tinysa-screen peaks --until-above -50 --start 902M --stop 928M --timeout 60", "tinysa-screen peaks --follow --events",
      ]),
    Command(
      name: "trace", synopsis: "trace [--sweeps N | --seconds S] [--trace 2] [--peaks] [--json | --csv]",
      summary: "each sweep's levels as it's drawn",
      about:
        "Each sweep's levels (dBm, one a point) with when it began and ended, until Control-C, N sweeps or S "
        + "seconds. With the window open the analyzer sweeps on, every sweep in the window; \"missed\" counts any gone "
        + "by unread.",
      options: [
        "--sweeps", "--seconds", "--trace", "--peaks", "--count", "--peak-hold", "--no-reset", "--show", "--dry-run",
        "--json", "--csv",
      ],
      examples: ["tinysa-screen trace --sweeps 10 --csv > sweeps.csv", "tinysa-screen trace --peaks"]),
    Command(
      name: "send", synopsis: "send COMMAND... [--keep-going] [--json]   |   send --stdin [session options]",
      summary: "the analyzer's console commands; or a session (--stdin)",
      about:
        "Sends console commands as typed at the analyzer's console, in order: each one's reply and times. Quote each "
        + "command with its arguments. With --stdin, a session for programs: requests from the standard input, a line "
        + "each, replies and events as lines of JSON (tinysa-screen help json).",
      options: [
        "--keep-going", "--wait", "--stdin", "--hold", "--purpose", "--name", "--show", "--close-after", "--dry-run",
        "--json",
      ],
      examples: [
        "tinysa-screen send 'sweep' 'marker 1 on' --json",
        "tinysa-screen send rbw sweeptime --keep-going --json",
        "printf 'waitscan 1\\ndata 2\\n' | tinysa-screen send --stdin --hold",
      ]),
    Command(
      name: "session", synopsis: "session [--name NAME] [--purpose TEXT] [--hold] [--wait S] [--close-after] -- COMMAND...",
      summary: "a session for a script and everything it runs",
      about:
        "Opens a session through the app (its window opened without the focus if it's closed), runs COMMAND with "
        + "TINYSA_SCREEN_SESSION set, and ends the session when it ends: its recordings saved, its end commands sent. "
        + "The command's own tinysa-screen calls are the session's: its hold lets them in, and purpose, on-end, "
        + "picture and hold change it. SIGTERM and SIGHUP are passed on; Control-C reaches the command itself. The "
        + "exit status is the command's.",
      options: ["--name", "--purpose", "--hold", "--wait", "--session-close-after"],
      examples: [
        "tinysa-screen session --hold --name bench --purpose 'survey' -- ./survey.sh",
        "tinysa-screen session --hold -- python3 record.py --sleds 2",
      ]),
    Command(
      name: "purpose", synopsis: "purpose TEXT...",
      summary: "say what the session is doing now (in one)",
      about: "In a session (session -- COMMAND): the window shows it with the session's name, and a GIF's strip can too.",
      options: [], examples: ["tinysa-screen purpose 'step 2 of 9: sled 2 sending'"]),
    Command(
      name: "on-end", synopsis: "on-end [COMMAND...]",
      summary: "console commands sent as the session ends (in one)",
      about:
        "In a session: the commands are sent as it ends, while it still holds the analyzer, however it ends (none: "
        + "none sent). Quote each command with its arguments.",
      options: [], examples: ["tinysa-screen on-end 'marker 1 off' 'menu'"]),
    Command(
      name: "picture", synopsis: "picture [--live | --quiet [--sweeps N] [--every S]]",
      summary: "the live screen on or off for the session's hold (in one)",
      about:
        "In a session holding the analyzer: --quiet turns the live screen off for the hold, a picture after every N "
        + "sweeps it runs (or S seconds) instead, and no pause around each command; --live turns it on again. The "
        + "window says so, and it ends with the hold.",
      options: ["--live", "--picture-sweeps", "--every"],
      examples: ["tinysa-screen picture --quiet --sweeps 1", "tinysa-screen picture --live"]),
    Command(
      name: "hold", synopsis: "hold [--release] [--wait S]",
      summary: "take the analyzer for the session, or let go (in one)",
      about:
        "In a session: hold takes the analyzer (no other program changes it meanwhile), waiting for it up to "
        + "--wait S; --release lets go, the session going on.",
      options: ["--release", "--wait"], examples: ["tinysa-screen hold --wait 600", "tinysa-screen hold --release"]),
    Command(
      name: "mark", synopsis: "mark TEXT...",
      summary: "note a moment in the session's recordings (in one)",
      about:
        "In a session: each of its recordings running now notes the words and the moment: record-stop's reply lists "
        + "them (marks), and the GIF's comment has them.",
      options: [], examples: ["tinysa-screen mark 'sled 2 sending at 30 dBm'"]),
    Command(
      name: "wait", synopsis: "wait --picture [--timeout S]",
      summary: "wait until there's a picture of the screen",
      about:
        "Waits until the window (or, closed, the command line itself) has a picture of the analyzer's screen: 0 then, "
        + "3 (timeout) if none came in time.",
      options: ["--picture", "--timeout", "--json"], examples: ["tinysa-screen wait --picture --timeout 30 && ./survey.sh"]),
    Command(
      name: "console", synopsis: "console [--hold] [--name NAME] [--purpose TEXT] [--show]",
      summary: "the analyzer's console in a terminal",
      about:
        "Type a console command, read its reply, in a session of its own: through the window when it's open (the person "
        + "first), over USB when it's closed. A line of JSON is a request (help json). Control-D, or Control-C, ends it.",
      options: ["--hold", "--name", "--purpose", "--show"], examples: ["tinysa-screen console --hold"]),
    Command(
      name: "completions", synopsis: "completions zsh",
      summary: "completions for zsh",
      about: "Prints a completion script for zsh. In ~/.zshrc: eval \"$(tinysa-screen completions zsh)\"",
      options: [], examples: ["eval \"$(tinysa-screen completions zsh)\""]),
    Command(
      name: "status", synopsis: "status [--json]",
      summary: "what tinySA Screen sees, and who has the analyzer",
      about: "The analyzer, the span as last known, the programs using it and waiting, the person, the kept seconds.",
      options: ["--json"], examples: ["tinysa-screen status --json"]),
    Command(
      name: "escape", synopsis: "escape [--json]",
      summary: "back to the analyzer's main screen",
      about: "Closes a number keypad (its value left as it was) or a menu on the analyzer.",
      options: ["--wait", "--dry-run", "--json"], examples: ["tinysa-screen escape"]),
    Command(
      name: "close", synopsis: "close [--json]",
      summary: "close the app's window",
      about: "Closes the window a program's --show opened: never one the person opened or is using.",
      options: ["--json"], examples: ["tinysa-screen close"]),
    Command(
      name: "version", synopsis: "version [--json]",
      summary: "the version, and what this copy can do",
      about: "The version and build, the protocol, the requests and events, the features, and the Python module's folder.",
      options: ["--json"], examples: ["tinysa-screen version --json"]),
    Command(
      name: "mcp", synopsis: "mcp [--read-only] [--allow-send] [--allow-hold] [--save-to DIR] [--print-config]",
      summary: "an MCP server for AI agents",
      about:
        "Serves the Model Context Protocol on the standard input and output: tools for an AI agent, each through the "
        + "app (opened without the focus when needed), the person first. Add it to an agent with `claude mcp add "
        + "tinysa-screen -- tinysa-screen mcp`, or the config --print-config prints. A change the person's Keep the "
        + "tinySA to Myself holds up waits 30 s, then fails (held); the app isn't opened again once the person quit it. "
        + "Its tools and rules: docs/MCP.md.",
      options: ["--read-only", "--allow-send", "--allow-hold", "--save-to", "--print-config"], examples: ["tinysa-screen mcp --print-config", "claude mcp add tinysa-screen -- tinysa-screen mcp --allow-hold"]),
  ]

  /// The command-line docs for this version (main when built from source).
  static var docs: String {
    let version = CommandLineTool.version
    let tag = version.first?.isNumber == true ? "v\(version)" : "main"
    return "https://github.com/tolgabalci/tinysa-screen/blob/\(tag)/docs/COMMAND-LINE.md"
  }

  static var overview: String {
    let width = commands.map(\.name.count).max() ?? 12
    let lines = commands.map { "  \($0.name.padding(toLength: width + 2, withPad: " ", startingAt: 0))\($0.summary)" }
    return """
      tinySA Screen: the screen of a tinySA spectrum analyzer, live on the Mac.

      Usage: tinysa-screen COMMAND [options]      (tinysa-screen alone opens the app)

      \(lines.joined(separator: "\n"))

        tinysa-screen help COMMAND    a command's options and examples (or COMMAND --help)
        tinysa-screen help json       sessions for programs: requests, replies and events as JSON lines

      With the app open, requests go through it (its window says so); without it, the command line uses the analyzer
      itself, or a feeding program's pictures, and lets go when done. --show opens the window first.

      Exit status: 0 done, 1 failed, 2 asked wrongly, 3 try again later (busy, held, keypad, timeout).
      Errors start with their code: "tinysa-screen: [busy] …".

      More: \(docs)
      """
  }

  /// A command's page: nil for a command there's none for.
  static func page(_ name: String) -> String? {
    if name == "json" { return json }
    guard let command = commands.first(where: { $0.name == name }) else { return nil }
    var text = "Usage: tinysa-screen \(command.synopsis)\n\n" + wrap(command.about, width: 116) + "\n"
    let lines = command.options.compactMap { options[$0] }
    if !lines.isEmpty {
      text += "\nOptions:\n" + lines.map { $0.split(separator: "\n").map { "  " + $0 }.joined(separator: "\n") }
        .joined(separator: "\n") + "\n"
    }
    if !command.examples.isEmpty {
      text += "\nExamples:\n" + command.examples.map { "  " + $0 }.joined(separator: "\n") + "\n"
    }
    return text + "\nMore: \(docs)"
  }

  static let json = """
    Sessions: a program working through tinySA Screen, the window open or closed (docs/SESSIONS.md).

      tinysa-screen send --stdin [--name NAME] [--purpose TEXT] [--hold] [--wait S] [--show [--close-after]]

    Write requests to its standard input, a line each: a console command ("waitscan 1"), or a request as JSON
    ({"command":"record-start","output":"/tmp/a.gif","ref":"r1"}). Read lines of JSON from its standard output:

      {"type":"hello","protocol":1,"session":…}        the first: the session is made (or a reply saying why not)
      {"type":"reply","ref":"r1","ok":true,"t":…}      each request's answer, with its ref (a plain line's: its number)
      {"type":"event","event":"hold.wanted","seq":3}   what happened: hold.wanted, hold.ended, hold.granted,
                                                       request.waiting, person.keeps, person.released,
                                                       person.recording, person.recording-ended, analyzer.gone,
                                                       analyzer.back, peak.appeared, peak.rose, peak.left,
                                                       peaks.changed, peaks.ended, sweep, sweeps.dropped,
                                                       sweeps.ended, session.closed

    A failure: "ok": false, "code" (usage, unavailable, busy, held, keypad, refused, timeout, unanswered,
    unsupported, cancelled, failed), "retry": true when asking again later can work, "field" when the request was
    wrong. Requests with a ref that don't use the console (record-stop, capture, peaks, status) run beside it, and
    a screenshot's wait for the screen's labels once its picture is taken.
    {"command":"end"}, or the input's end, ends it: session.closed says how ("ended", "app-quit"…), the files it saved
    and the end commands it sent.

    The same lines on the control socket (~/Library/Caches/tinySA Screen/control.sock), the app open: write
    {"command":"session",…} first, then the requests, on the one connection. From a shell script:
    tinysa-screen session [--hold] -- SCRIPT runs it in a session, its own tinysa-screen calls the session's.

    From Python: Session in the module whose folder `tinysa-screen version --json` names ("python").
    """

  static func wrap(_ text: String, width: Int) -> String {
    var lines: [String] = []
    var line = ""
    for word in text.split(separator: " ") {
      if line.count + word.count + 1 > width, !line.isEmpty {
        lines.append(line)
        line = ""
      }
      line += (line.isEmpty ? "" : " ") + word
    }
    if !line.isEmpty { lines.append(line) }
    return lines.joined(separator: "\n")
  }
}
