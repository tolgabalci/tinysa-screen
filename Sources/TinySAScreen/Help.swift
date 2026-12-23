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
    "--seconds": "-s, --seconds N     how long, or for capture, how many of the kept seconds (all by default)",
    "--until-stopped": "--until-stopped     record until Control-C or the end of the input, as without --seconds",
    "--output": "-o, --output FILE   where to save it, replacing an existing file (- for the standard output)\n                    Without it, the file goes to the Save-to folder, named for the date and time",
    "--dry-run": "--dry-run           check the request and show it without sending it",
    "--read-only": "--read-only         leave out set_span, escape, send and hold\n"
      + "                    Screenshots, peaks, sweeps and recordings still apply the Recommended Setup first\n"
      + "                    unless the agent says reset false",
    "--allow-send": "--allow-send        allow send, for console commands from a list of safe ones (docs/MCP.md)",
    "--allow-hold": "--allow-hold        allow hold, so the agent can hold the analyzer\n                    It ends after 10 minutes without a tool call, or when the person asks for it back",
    "--save-to": "--save-to DIR       the folder for its files, each with a new name (default: ~/Pictures/tinySA Screen MCP)",
    "--print-config": "--print-config      print the JSON for registering it with a client that uses a config file",
    "--above": "--above L           only the peaks at or above L dBm (not with --follow)",
    "--until-above": "--until-above L     show the first peak at or above L dBm, within --start and --stop if given\n                    If none comes within --timeout S (60), exit 3",
    "--timeout": "--timeout S         how long to wait at most",
    "--peaks-range": "--start F --stop F  only the peaks from F to F, the span left as it is (not with --follow)",
    "--peaks-output":
      "-o, --output FILE   also a PNG of the screen with the peaks labelled (not with --follow or --until-above)\n"
      + "                    It labels the peaks the reply lists, none that --above, --start and --stop leave out",
    "--picture": "--picture           wait for a picture of the analyzer's screen, or exit 3 after --timeout (30 s)",
    "--start": "--start F --stop F  the span, in hertz or with a unit: 902M, 2.4G, 433.92MHz, 915000000",
    "--keep-span": "--keep-span         with record, leave the tinySA on the span afterwards instead of setting it back",
    "--scale": "--scale 1|2         a GIF or screenshot at the screen's own size (1) or twice it (2)\n                    GIFs default to 2 and screenshots to 1. --actual is --scale 1, and --large is --scale 2",
    "--speed": "--speed N           play N times faster than it happened (\(ControlRequest.Ranges.said(ControlRequest.Ranges.speed)))",
    "--fps": "--fps N|full        at most N frames a second in a faster GIF (\(ControlRequest.Ranges.said(ControlRequest.Ranges.fps))), or full for every frame, the default",
    "--min-playing": "--min-playing S     play for at least S seconds, slower than --speed if needed but never below 1×",
    "--no-peaks": "--no-peaks          leave out the peaks, otherwise held and labelled as in the window (Settings › Peaks)\n                    and listed in the reply",
    "--peak-hold":
      "--peak-hold S       hold each level for S seconds so peaks fade (0: until cleared, as GIFs hold without it)\n"
      + "                    Without it, peaks --follow and trace --peaks hold for Settings › Peaks › Peak hold time",
    "--no-reset": "--no-reset          leave the tinySA's settings as they are, though Trace 1 is still made live for peaks\n                    Without it, settings that differ from Settings › Recommended Setup are changed first",
    "--clean-start": "--clean-start       clear the tinySA's held traces first, such as Trace 2 in Max Decay, and hold no peaks\n"
      + "                    from before. The tinySA clears every held trace at once, Traces 3 and 4 too.\n"
      + "                    It waits first for \(Int(QuietSpell.seconds)) s with no signal on the tinySA, up to "
      + "\(Int(QuietSpell.longest)) s, then starts anyway",
    "--quiet-for": "--quiet-for S       with --clean-start, the quiet spell to wait for, in seconds (0 not to wait)\n"
      + "                    A signal is a point \(Int(QuietSpell.margin)) dB or more above the sweep's noise floor",
    "--quiet-below": "--quiet-below L     with --clean-start, a signal is a point at or above L dBm instead",
    "--quiet-wait":
      "--quiet-wait S      with --clean-start, how long to wait for the quiet spell before starting anyway\n"
      + "                    (0 not to wait)",
    "--caption": "--caption TEXT      a caption under the screen with this text",
    "--caption-purpose": "--caption-purpose   a caption showing the session's purpose as it changes",
    "--no-strip": "--no-strip          nothing under the screen. To turn off one part: --no-date, --no-time, --no-elapsed\n                    (0:10 / 2:30), --no-progress (the bar), --no-speed-label (20×)",
    "--label-overflow": "--label-overflow    labels can go above the screen, the GIF or picture taller for them\n"
      + "                    --no-label-overflow keeps it the screen's height. Without either,\n"
      + "                    Settings › GIFs › Allow label overflow (on by default)",
    "--theme":
      "--theme light|dark|window\n"
      + "                    the GIF's or picture's theme, never the window's: light (dark words and traces on light\n"
      + "                    grey), dark (the tinySA's own colours on black, the default) or window (as the app's own\n"
      + "                    GIFs, by Settings › GIFs › Theme). The reply's theme says light or dark",
    "--id": "--id ID             the recording's id (made up by record-start if not given)",
    "--count":
      "--count N           how many peaks, \(ControlRequest.Ranges.count.upperBound) at most. Without it, 5, and with --follow or "
      + "trace --peaks\n"
      + "                    Settings › Peaks › Number of peaks (15 by default)",
    "--min-height":
      "--min-height DB     label only peaks at least DB over the noise floor and the dips beside them\n"
      + "                    Without it, Settings › Peaks › Minimum height (6 dB by default)",
    "--relative-height":
      "--relative-height P label only peaks at least P% of the way from the noise floor up to the strong peaks\n"
      + "                    0 turns it off. Without it, Settings › Peaks › Relative height (33% by default)",
    "--follow": "--follow            follow the peaks as they change, until Control-C or --seconds",
    "--events": "--events            with --follow, a line each time a peak appears, rises or leaves",
    "--sweeps": "--sweeps N          how many sweeps (by default, until Control-C or --seconds)",
    "--trace": "--trace 0|1|2       which of the analyzer's data arrays to read (2, the live trace, by default)",
    "--peaks": "--peaks             with each sweep, the peaks held from the measured levels",
    "--csv": "--csv               a line of numbers per sweep: n, t0, t1, then its levels",
    "--keep-going": "--keep-going        send every command, with each refusal in its own reply, instead of stopping at the first",
    "--stdin": "--stdin             start a session that reads requests from the standard input, one per line (help json)",
    "--hold": "--hold              keep other programs from changing the analyzer while the session lasts",
    "--purpose": "--purpose TEXT      what it's for, shown in the window with the name",
    "--wait": "--wait S            while the analyzer is held, wait up to S seconds, then fail (busy, held)\n"
      + "                    Without it, fail at once while a program holds it, and wait while the person has it",
    "--show": "--show              open the app's window if it's closed, without taking the focus, and work through it",
    "--close-after": "--close-after       with --show, close the window when the session ends, if this session opened it",
    "--name": "--name NAME         who's asking, shown in the window (by default, the program that ran this)",
    "--json": "--json              print the result as a line of JSON for programs, failures too, with their code",
    "--live": "--live, --quiet     turn the live screen on, or off for the session's hold\n                    With --quiet, pictures come at the set rate instead",
    "--picture-sweeps": "--sweeps N          with --quiet, a picture every N sweeps the session runs",
    "--every": "--every S           with --quiet, a picture every S seconds as well",
    "--release": "--release           release the hold (hold without it takes it again, waiting as long as --wait)",
    "--session-close-after": "--close-after       close the window when the session ends, if the session opened it",
  ]

  static let clean = ["--clean-start", "--quiet-for", "--quiet-below", "--quiet-wait"]

  static let gif = [
    "--scale", "--speed", "--fps", "--min-playing", "--no-peaks", "--peak-hold", "--min-height", "--relative-height",
    "--caption", "--caption-purpose", "--no-strip", "--label-overflow", "--theme",
  ]

  static let commands: [Command] = [
    Command(
      name: "record", synopsis: "record [--seconds N | --until-stopped] [--output FILE.gif | -o -] [options]",
      summary: "record the screen as an animated GIF",
      about:
        "Records the analyzer's screen for N seconds, or until Control-C. The first Control-C stops the recording and "
        + "saves the GIF, and the reply says where it stopped. With the app open, a second Control-C quits at once while "
        + "the app still saves the GIF. With the window closed, a second Control-C saves at once without waiting for "
        + "the screen's labels, and a third quits. Peaks are held over the GIF as in the window, and the reply lists "
        + "each one. With its own span (--start, --stop), it needs --seconds, and it sets the analyzer's span back "
        + "afterwards, even after a Control-C. With --clean-start, it waits for a quiet spell on the tinySA, clears its "
        + "held traces, and begins with the fresh sweep after that, with no peaks from before.",
      options: ["--seconds", "--until-stopped", "--output", "--start", "--keep-span"] + clean + gif
        + ["--no-reset", "--name", "--wait", "--show", "--dry-run", "--json"],
      examples: [
        "tinysa-screen record -s 30 -o ~/Desktop/band.gif",
        "tinysa-screen record -s 30 --clean-start -o run.gif",
        "tinysa-screen record --until-stopped -o test.gif --speed 20",
        "tinysa-screen record -s 30 --theme light -o band-light.gif",
        "tinysa-screen record -s 20 --start 2.4G --stop 2.4835G -o wifi.gif",
      ]),
    Command(
      name: "record-start", synopsis: "record-start [--output FILE.gif] [--id ID] [options]",
      summary: "start recording until record-stop",
      about:
        "Starts a recording that runs until record-stop with its id, through the open app or in a session. With "
        + "--clean-start, it waits for a quiet spell on the tinySA, clears its held traces, and begins with the fresh "
        + "sweep after that.",
      options: ["--output", "--id"] + clean + gif + ["--no-reset", "--name", "--show", "--dry-run", "--json"],
      examples: ["tinysa-screen record-start -o run.gif --id run1 --show", "tinysa-screen record-start --clean-start --id run2",
        "tinysa-screen record-start --theme light -o run3.gif --id run3",
      ]),
    Command(
      name: "record-stop", synopsis: "record-stop --id ID [--json]",
      summary: "stop a recording and save its GIF",
      about: "Stops the recording and saves its GIF. The reply describes the GIF, including every peak it held.",
      options: ["--id", "--dry-run", "--json"], examples: ["tinysa-screen record-stop --id run1 --json"]),
    Command(
      name: "clear-peaks", synopsis: "clear-peaks [--id ID] [--json]",
      summary: "clear a recording's peaks and start holding them again",
      about:
        "Clears a recording's held peaks now. In a session (session -- COMMAND), without --id it clears all of the "
        + "session's peaks, as a session's {\"command\":\"clear-peaks\"} request without an id does (help json). "
        + "Outside a session it needs --id.",
      options: ["--id", "--dry-run", "--json"], examples: ["tinysa-screen clear-peaks --id run1"]),
    Command(
      name: "capture", synopsis: "capture [--seconds N] [--output FILE.gif] [options]",
      summary: "save the last seconds the open app kept",
      about: "Saves the seconds the app's window keeps (Settings › Recording) as a GIF, either all of them or the last N.",
      options: ["--seconds", "--output"] + gif + ["--dry-run", "--json"],
      examples: [
        "tinysa-screen capture -s 15 -o last15.gif --json", "tinysa-screen capture -s 60 --theme window -o last-minute.gif",
      ]),
    Command(
      name: "screenshot", synopsis: "screenshot [--output FILE.png] [--scale 1|2] [--no-peaks] [--theme light|dark|window] [--json]",
      summary: "save the screen as it is now",
      about: "Saves the analyzer's screen as the commands before it left it, with the held peaks drawn over it.",
      options: [
        "--output", "--scale", "--no-peaks", "--label-overflow", "--theme", "--min-height", "--relative-height", "--no-reset",
        "--show", "--dry-run", "--json",
      ],
      examples: ["tinysa-screen screenshot -o screen.png", "tinysa-screen screenshot --theme light -o screen-light.png"]),
    Command(
      name: "sweep", synopsis: "sweep [--start F --stop F] [--json]",
      summary: "show or set the span the tinySA sweeps",
      about: "Shows the span (start, stop, points), or sets it on a tinySA Ultra.",
      options: ["--start", "--wait", "--show", "--dry-run", "--json"],
      examples: ["tinysa-screen sweep --json", "tinysa-screen sweep --start 902M --stop 928M"]),
    Command(
      name: "peaks",
      synopsis: "peaks [--seconds N] [--count N] [--above L | --until-above L [--timeout S]] [--start F --stop F]"
        + " [-o FILE.png [--scale 2]] [--follow [--events]] [--json]",
      summary: "the highest peaks of the live trace",
      about:
        "Shows the highest peaks held over N seconds (10 by default), read from the screen, with their frequencies "
        + "and levels and how finely the screen resolves them. With the window closed, the analyzer is asked for its "
        + "span and scale once. --follow shows the peaks as they change. --above keeps the peaks at or above a level, "
        + "to check whether a band is quiet. --until-above waits for such a peak. --start and --stop keep the peaks "
        + "in that range without changing the span.",
      options: [
        "--seconds", "--count", "--above", "--until-above", "--timeout", "--peaks-range", "--peaks-output", "--scale",
        "--label-overflow", "--theme", "--follow", "--events", "--peak-hold", "--min-height", "--relative-height", "--no-reset", "--show", "--dry-run",
        "--json",
      ],
      examples: [
        "tinysa-screen peaks -s 30 --json", "tinysa-screen peaks -s 10 --above -70 --json",
        "tinysa-screen peaks -s 10 --theme light -o peaks.png",
        "tinysa-screen peaks --until-above -50 --start 902M --stop 928M --timeout 60", "tinysa-screen peaks --follow --events",
      ]),
    Command(
      name: "trace", synopsis: "trace [--sweeps N | --seconds S] [--trace 2] [--peaks] [--json | --csv]",
      summary: "each sweep's levels as it's drawn",
      about:
        "Prints each sweep's levels (dBm, one per point) with when the sweep began and ended, until Control-C, N "
        + "sweeps or S seconds. With the window open, the analyzer keeps sweeping and the window shows every sweep. "
        + "\"missed\" counts the sweeps that went by unread.",
      options: [
        "--sweeps", "--seconds", "--trace", "--peaks", "--count", "--peak-hold", "--min-height", "--relative-height",
        "--no-reset", "--show", "--dry-run", "--json", "--csv",
      ],
      examples: ["tinysa-screen trace --sweeps 10 --csv > sweeps.csv", "tinysa-screen trace --peaks"]),
    Command(
      name: "send", synopsis: "send COMMAND... [--keep-going] [--json]   |   send --stdin [session options]",
      summary: "send console commands to the analyzer, or start a session (--stdin)",
      about:
        "Sends commands as typed at the analyzer's console, in order, and shows each reply and its times. Quote each "
        + "command with its arguments. With --stdin, it starts a session for programs that reads requests from the "
        + "standard input, one per line, and writes replies and events as lines of JSON (tinysa-screen help json).",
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
        "Opens a session through the app, opening its window without the focus if it's closed. Runs COMMAND with "
        + "TINYSA_SCREEN_SESSION set, and ends the session when the command ends, saving its recordings and sending "
        + "its end commands. The command's own tinysa-screen calls belong to the session, so its hold lets them "
        + "through, and purpose, on-end, picture and hold change it. SIGTERM and SIGHUP are passed on, and Control-C "
        + "goes to the command itself. The exit status is the command's.",
      options: ["--name", "--purpose", "--hold", "--wait", "--session-close-after"],
      examples: [
        "tinysa-screen session --hold --name survey --purpose '915 MHz band' -- ./survey.sh",
        "tinysa-screen session --hold -- python3 survey.py --steps 3",
      ]),
    Command(
      name: "purpose", synopsis: "purpose TEXT...",
      summary: "say what the session is doing now (in a session)",
      about:
        "In a session (session -- COMMAND), shows the text in the window with the session's name. A GIF's caption can "
        + "show it too.",
      options: [], examples: ["tinysa-screen purpose 'step 2 of 9: 915 MHz'"]),
    Command(
      name: "on-end", synopsis: "on-end [COMMAND...]",
      summary: "console commands to send when the session ends (in a session)",
      about:
        "In a session, sends the commands when the session ends, however it ends, while it still holds the analyzer. "
        + "With no commands, none are sent. Quote each command with its arguments.",
      options: [], examples: ["tinysa-screen on-end 'marker 1 off' 'menu'"]),
    Command(
      name: "picture", synopsis: "picture [--live | --quiet [--sweeps N] [--every S]]",
      summary: "turn the live screen on or off for the session's hold (in a session)",
      about:
        "In a session holding the analyzer, --quiet turns the live screen off for the hold and takes a picture after "
        + "every N sweeps (or S seconds) instead, with no pause around each command. --live turns it on again. The "
        + "window shows the change, which ends with the hold.",
      options: ["--live", "--picture-sweeps", "--every"],
      examples: ["tinysa-screen picture --quiet --sweeps 1", "tinysa-screen picture --live"]),
    Command(
      name: "hold", synopsis: "hold [--release] [--wait S]",
      summary: "take or release the analyzer for the session (in a session)",
      about:
        "In a session, hold takes the analyzer so no other program can change it, waiting up to --wait S for it. "
        + "--release lets go, and the session continues.",
      options: ["--release", "--wait"], examples: ["tinysa-screen hold --wait 600", "tinysa-screen hold --release"]),
    Command(
      name: "mark", synopsis: "mark TEXT...",
      summary: "note a moment in the session's recordings (in a session)",
      about:
        "In a session, notes the text and the moment in each of the session's running recordings. The reply of "
        + "record-stop lists them as marks, and the GIF's comment includes them.",
      options: [], examples: ["tinysa-screen mark 'transmitter on at 30 dBm'"]),
    Command(
      name: "wait", synopsis: "wait --picture [--timeout S]",
      summary: "wait until there's a picture of the screen",
      about:
        "Waits until the window, or the command line itself when the window is closed, has a picture of the "
        + "analyzer's screen. Exits 0 then, or 3 (timeout) if none came in time.",
      options: ["--picture", "--timeout", "--json"], examples: ["tinysa-screen wait --picture --timeout 30 && ./survey.sh"]),
    Command(
      name: "console", synopsis: "console [--hold] [--name NAME] [--purpose TEXT] [--show]",
      summary: "the analyzer's console in a terminal",
      about:
        "Type a console command and read its reply, in a session of its own. Commands go through the window when it's "
        + "open, where the person comes first, and over USB when it's closed. A line of JSON is a request (help json). "
        + "Control-D or Control-C ends it.",
      options: ["--hold", "--name", "--purpose", "--show"], examples: ["tinysa-screen console --hold"]),
    Command(
      name: "completions", synopsis: "completions zsh",
      summary: "completions for zsh",
      about: "Prints a completion script for zsh. In ~/.zshrc, eval it after compinit, as the examples do.",
      options: [], examples: ["autoload -Uz compinit && compinit", "eval \"$(tinysa-screen completions zsh)\""]),
    Command(
      name: "status", synopsis: "status [--json]",
      summary: "what \(Edition.name) sees, and who has the analyzer",
      about:
        "Shows whether the app is open and what it shows, the kept seconds, the tinySAs on USB, and a feeding or "
        + "borrowing program. With --json, also the analyzer, its last known span, the programs using it or waiting, "
        + "and what the person is doing.",
      options: ["--json"], examples: ["tinysa-screen status --json"]),
    Command(
      name: "escape", synopsis: "escape [--json]",
      summary: "back to the analyzer's main screen",
      about:
        "Closes a number keypad (its value unchanged), a menu, the SD card's file browser, the keyboard for a name "
        + "(nothing renamed or saved) or the Version screen on the analyzer.",
      options: ["--wait", "--dry-run", "--json"], examples: ["tinysa-screen escape"]),
    Command(
      name: "close", synopsis: "close [--json]",
      summary: "close the app's window",
      about:
        "Closes the window a program's --show opened, but never one the person opened or is using. In a session, "
        + "the window closes when the session ends.",
      options: ["--json"], examples: ["tinysa-screen close"]),
    Command(
      name: "version", synopsis: "version [--json]",
      summary: "the version, and what this copy can do",
      about:
        "Shows the version and build, the app's when it's open, and the features. With --json, also the command "
        + "line's own version (cli), the protocol, the requests and events, and the Python module's folder (python).",
      options: ["--json"], examples: ["tinysa-screen version --json"]),
    Command(
      name: "mcp", synopsis: "mcp [--read-only] [--allow-send] [--allow-hold] [--save-to DIR] [--print-config]",
      summary: "an MCP server for AI agents",
      about:
        "Serves the Model Context Protocol on the standard input and output, giving an AI agent tools that work "
        + "through the app, which opens without the focus when needed. The person comes first. While Keep the tinySA "
        + "to Myself is on, a change waits 30 s, then fails with held. Once the person quits the app, the next call "
        + "opens it again. Add it to Claude Code or Codex with the first two examples, or to Claude Desktop with the JSON that "
        + "--print-config prints. Steps for each app, the tools and the rules: docs/MCP.md.",
      options: ["--read-only", "--allow-send", "--allow-hold", "--save-to", "--print-config"],
      examples: [
        "claude mcp add tinysa-screen -s user -- tinysa-screen mcp",
        "codex mcp add tinysa-screen -- \"$(command -v tinysa-screen)\" mcp", "tinysa-screen mcp --print-config",
      ]),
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
      \(Edition.name) shows a tinySA spectrum analyzer's screen live on the Mac.

      Usage: tinysa-screen COMMAND [options]      (tinysa-screen alone opens the app)

      \(lines.joined(separator: "\n"))

        tinysa-screen help COMMAND    a command's options and examples (or COMMAND --help)
        tinysa-screen help json       sessions for programs: requests, replies and events as JSON lines

      With the app open, requests go through it and its window shows them. Without it, the command line uses the
      analyzer directly, or a feeding program's pictures, and releases it when done. --show opens the window first.

      Exit status: 0 done, 1 failed, 2 usage error, 3 try again later (busy, held, keypad, timeout).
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
    Sessions let a program work through \(Edition.name), with the window open or closed (docs/SESSIONS.md).

      tinysa-screen send --stdin [--name NAME] [--purpose TEXT] [--hold] [--wait S] [--show [--close-after]]

    Write requests to its standard input, one per line: a console command ("waitscan 1") or a request as JSON
    ({"command":"record-start","output":"/tmp/a.gif","ref":"r1"}). Read lines of JSON from its standard output:

      {"type":"hello","protocol":1,"session":…}        the first line: the session is open, or a reply saying why not
      {"type":"reply","ref":"r1","ok":true,"t":…}      each request's answer and its ref (a plain line's number)
      {"type":"event","event":"hold.wanted","seq":3}   what happened: hold.wanted, hold.ended, hold.granted,
                                                       request.waiting, person.keeps, person.released,
                                                       person.recording, person.recording-ended, analyzer.gone,
                                                       analyzer.back, peak.appeared, peak.rose, peak.left,
                                                       peaks.changed, peaks.ended, sweep, sweeps.dropped,
                                                       sweeps.ended, session.closed

    A failure has "ok": false, a "code" (usage, unavailable, busy, held, keypad, refused, timeout, unanswered,
    unsupported, cancelled, failed), "retry": true when asking again later can work, and "field" when the request
    was wrong. Requests with a ref that don't use the console (record without a span or a clean start, record-stop,
    capture, peaks, status, version) run alongside it, as does a screenshot's wait for the screen's labels once its
    picture is taken.
    {"command":"end"}, or the end of the input, ends the session. session.closed says how ("ended", "app-quit"…),
    with the files it saved and the end commands it sent.

    The same lines work on the control socket (~/Library/Caches/tinySA Screen/control.sock) while the app is open.
    Write {"command":"session",…} first, then the requests, on the same connection. From a shell script,
    tinysa-screen session [--hold] -- SCRIPT runs it in a session, and its own tinysa-screen calls belong to it.

    From Python, use Session in the module whose folder `tinysa-screen version --json` names ("python").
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
