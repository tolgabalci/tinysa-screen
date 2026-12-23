# Contributing

Thanks for helping. tinySA Screen is small on purpose: a window with the analyzer's screen, and a simple way for
other programs to share the analyzer. Changes that keep it that way are the easiest to take.

## Reporting a problem

[Open an issue](https://github.com/tolgabalci/tinysa-screen/issues/new/choose) with:

- your tinySA model and firmware (`tinysa-screen status` names both while the app shows the tinySA, or `version` on the
  console), and tinySA Screen's version (the window's title),
- your macOS version and Mac (Apple silicon or Intel),
- what you did, what you expected, and what happened; a screenshot (⌘S) helps.

Reports that it works, or doesn't, with a tinySA model or firmware version we haven't tried are very welcome.

## Building and testing

You need Xcode 15.3 or later, for Swift 5.10, and so macOS 14 or later. The app has a second look, Liquid Glass, only
when it's built with Xcode 26 or later (the macOS 26 SDK): with an older Xcode `scripts/build-app.sh` makes the app
with its own look alone. CI uses GitHub's macos-15 runner, with Xcode 16. The app itself runs on macOS 13. The Command Line Tools alone don't include XCTest, which the tests use.

```bash
swift build                 # a debug build
swift test                  # the tests: the screen formats, the live stream, the files other programs use
swift run tinysa-screen     # run it from the terminal (without its icon)
scripts/build-app.sh        # build/tinySA Screen+.app, universal, signed ad hoc
scripts/install.sh          # the same, put in ~/Applications
scripts/build-store.sh      # build/store/tinySA Screen.app, the Mac App Store's edition
scripts/check.sh            # every test and the build, on a clean checkout of the last commit
```

`Package.swift` opens in Xcode too. [AGENTS.md](AGENTS.md) has notes on the analyzer's firmware, the checks to run
before a push, and the design rules to keep, for AI coding agents and people alike.

The tests run on recordings from a tinySA Ultra+ (`Tests/TinySAKitTests/Fixtures`), so they need no analyzer. Changes
to how the app talks to the analyzer should also be tried on one; say in the pull request which model and firmware.

**Tests never put a window on the screen.** Whoever runs them may be using the Mac, or an analyzer the tests mustn't
touch. In a debug build with XCTest loaded, `DeviceFinder` finds no instruments unless a stand-in's port is named.
Release builds have no such guard, so never run `swift test -c release`. The checks of the live screen run
window-less. With no app open, the command line keeps a session of its own, with no window and no Dock icon, and
`TINYSA_SCREEN_LIVE_CLI=1` has that session take the live screen as the window's would. It opens a stand-in analyzer
on a pseudo-terminal in place of USB (`TINYSA_SCREEN_STANDIN_PORT`), and looks at no other port then. The stand-in
(`scripts/standin-analyzer.py`) behaves as a tinySA Ultra's firmware v1.4-333 does: a sweep thread and a shell thread,
reads that cut a sweep while it measures, and its live screen. Both switches exist in debug builds only.

A bare debug run (`swift run tinysa-screen`, or `.build/debug/tinysa-screen` with no command) is the app, with its
window, and it opens the first tinySA it finds on USB. Point it at a stand-in with `TINYSA_SCREEN_STANDIN_PORT`, and
give it a folder of its own with `TINYSA_SCREEN_HOME`, for the files other programs use (debug builds only). It keeps
its settings apart from the app's, in the defaults domain `tinysa-screen`.

```bash
swift build
python3 -I scripts/live-check.py   # reads over the live screen: whole sweeps, none cut, their times, a pause handed over
```

It runs a program's work in the orders a real one does (a set-up, a hold with the live screen off, recordings, then the
reads), and stops at once if its session doesn't connect to the stand-in, leaving nothing running. The stand-in drops
the echo of a command sent while it draws, as firmware v1.4-333 does (`--echo whole` or `--echo pieces` put it in the
drawing instead), and draws a sweep as a tinySA Ultra does with its waterfall on (`--whole-sweeps`, `--rate`);
`--binary` checks another debug build (an optimized one: `swift build -c release -Xswiftc -DDEBUG`), and `--byte-log
FILE` has it keep every byte to and from the stand-in (`TINYSA_SCREEN_BYTE_LOG`, debug builds only), written when its
session ends. With `--window-work` the session also does the window's own work on each frame (the last minute kept, what
covers the graph, the markers, a peak hold: `TINYSA_SCREEN_WINDOW_WORK`), and with `--sync-frames` it does that on the
thread reading the stand-in, as before the frames queue (`TINYSA_SCREEN_SYNC_FRAMES`). A run says how far behind the
stream the session was, and how much the drawings stretched: the stand-in sends at its rate while the session keeps up.
With `--usb-buffer N` the stand-in keeps up to N bytes for a session that doesn't read, drawing on meanwhile, as the
Mac's USB driver does, and `--session-stalls 0.15,0.25,0.35` stops the session's process now and then (SIGSTOP), as a
Mac that doesn't run its reading thread: each GIF's `unread` is then checked against the stand-in's own count of the
sweeps no read returned. At its end come fourteen edge cases, each on a stand-in of its own and each GIF's `unread`
checked against the stand-in's count: the measuring halved mid-run (`--measure-change`); the reading held up 0.3 s just
after a parse mid-drawing inside a job (`TINYSA_SCREEN_HOLD_UP`, debug builds); a reply lost and one that isn't numbers
with a recording ending meanwhile (`--lose-replies`, `--junk-replies`); a keypad over the graph as the live screen
starts (`--keypad`, SIGUSR2) with the session stopped long enough for two drawings to come back to back; a recording
begun while a sweep is drawn, by one program while another reads every sweep through a debug build's own session
(`debug-host`), with a peak only that sweep has (`--peak-in-sweep`), and again with that drawing held up half way
(`--stall-every`); the session stopped while the stand-in's USB driver hands on what it kept slowly (`--hide-backlog`);
and the reading thread held up between deciding to send a read and writing it (`TINYSA_SCREEN_LATE_SEND`, debug builds).
The ninth asks for a capture while the screen draws no sweeps (the file browser's, `--keypad-screen`) with one already
on its way (`--slow-capture`), and the tenth opens a screen of the analyzer's that waits for a touch, its sweep stopped
(SIGHUP: its Version screen, closed with `escape`, and with `--wait-keeps-graph` one with the graph still on it). The
eleventh opens a keypad while a program waits for a sweep, the keypad not drawn over the live screen
(`--keypad-stops-sweeps`, SIGUSR2): the stand-in's shell, as the firmware's, reads nothing while a `waitscan` waits for
a sweep. The twelfth sends a program's `touch` with no release after it, which the stand-in, as the firmware, holds down
with its sweep stopped and every command for the sweep held. The thirteenth types a value for the number keypad the
window's way (`TINYSA_SCREEN_TYPE_ON_KEYPAD`, debug builds), on a stand-in that draws the tinySA's own keypad over its
live screen and takes `text` as the firmware does (`--number-keypad`): never sent with no keypad open, once with it,
then a program's own `text`, then Escape on the keypad, and once for a keypad a form opened, which goes back to its form
(`--keypad-in-form`). Then values finished with a click on a unit key, keys clicked and typed in one value, the tinySA's
own ×1 and erase key, and a key touched on the stand-in's own screen under a value typed (`--device-key`), and a value
typed after clicks with the session held up after each release (`TINYSA_SCREEN_LATE_RELEASE`). The fourteenth records
clean starts on a made-up band whose bursts the stand-in's Trace 2 holds in Max Decay (`--trace busy --bursts-while`),
and looks at each GIF's first frame, then starts them beside a hold, the person keeping the tinySA, a paused tinySA and
Control-C, through `debug-host`. Each GIF's unread sweeps are also matched one by one, by when each ended, against the
session's own notice in the Mac's log. `--only-review-cases` runs them alone, `--review-case N` one of them,
`--no-review-cases` leaves them out.

On a tinySA, a debug build with `TINYSA_SCREEN_HOLD_TEST_OFFSET=<dB>` in its environment adds that many decibels to
the attenuation hold's view of the input level, and to nothing else, so ordinary bursts behind a pad count as near
overload and the real attenuator steps. The log ("attenuation hold") says when it's in force. Release builds ignore it.

`scripts/mcp-check.py` checks the MCP server the same way, through a debug build's own session behind the control
socket (`debug-host`). `scripts/standin-feeder.py` stands in for a program that feeds the window its pictures. A few
tests run only when asked:

- `TINYSA_SCREEN_TAP_CHECK=1 swift test --filter TapTimingTests`: quick clicks through a session on the stand-in, in
  real time for about half a minute.
- `TINYSA_SCREEN_BETWEEN_CHECK=1 swift test --filter BetweenTests`: the app's own reads and writes of Trace 2 sent
  together with a drawing, and the probe of Trace 2, on the stand-in, in about 10 seconds.
- `TINYSA_SCREEN_LETGO_CHECK=1 swift test --filter LetGoTests`: the session's let-go as the app quits, every line
  answered before the port closes, on the stand-in, in about 10 seconds.
- `TINYSA_SCREEN_STALE_CHECK=1 swift test --filter StaleFramesTests`: a number keypad opened just as the live screen
  comes back after a pause is pictured at once, the picture marked as maybe stale, on the stand-in, in about 12 seconds.
- `GIF_BENCH_FRAMES=<folder>`: GIF sizes and times from a folder of real frames.
- `TINYSA_SCREEN_TEST_PICTURES=<folder>` and `TINYSA_SCREEN_KEEP_TEST_GIFS=<folder>` keep the pictures and GIFs the
  tests make, to look at.
- The Python helpers' `RealCommandLineTests`, with `TINYSA_SCREEN_CLI` set to a debug build and `TINYSA_SCREEN_HOME`
  to a stand-in feeder's home.

`scripts/recording-memory.py` measures the memory a long recording takes, the same way, on an optimized debug build.
The stand-in sweeps a made-up band (`--trace quiet` or `busy`: its graph and waterfall drawn as the analyzer draws
them, different every sweep), a program records for `--minutes`, and the session's memory is written down every ten
seconds, with what's in its heap at `--heap-at` minutes. A long recording's memory stops growing after its first ten
minutes.

```bash
swift build -c release -Xswiftc -DDEBUG
python3 -I scripts/recording-memory.py --band busy --minutes 30 --heap-at 5,15,29 --out /tmp/busy
```

## Layout

`Sources/TinySAKit` is everything about the tinySA, with no window. `Sources/TinySAScreen` is the Mac app, its command
line and its MCP server. The files, by part (`.swift` left out):

- **The analyzer** (TinySAKit): `SerialPort` (finding it on USB, a NanoVNA too, and opening its port), `Session` (the
  thread that keeps the connection: the live screen, taps, programs' jobs), `ScreenStream` (the live screen's regions),
  `LiveConsole` (the sweeps the live screen shows), `Capture` (whole-screen captures), `LiveCaptures` (captures sent
  with a drawing, and the one a picture waits for), `Framebuffer` and `Snapshot` (the copy of the screen), `ScreenState`
  (what covers the graph), `ScreenParts` (where the waterfall and a menu's buttons are), `DragPickup` (where a press on the graph picks up a marker or the trigger line),
  `AnalyzerConsole` (what programs may send, and how the analyzer refuses a command), `NumberKeypad` (the tinySA's
  number keypad, read from its picture) `KeypadInput` (what a key typed on the Mac does to it) and `HeldKeys` (keys
  typed for a keypad that isn't showing yet, kept in order).
- **The setup** (TinySAKit): `AnalyzerSetup`, `AnalyzerTraces`, `SetupKeeper`, `FreezeWatch` (Trace 1 frozen),
  `ReferenceHold` (Ref level hold), `LevelUnit` (the tinySA's level unit), `InputLevel` (the input's limits and the
  compression warnings), `InputWatch` (the input read off each sweep), `SpurCheck` (Peaks › Check for tinySA Spurs),
  `AttenuationHold` (Attenuation hold), `PanelRereads` (when the left panel is read again) and `OneAtATime` (work such
  as the panel's reads, done one at a time).
- **Peaks** (TinySAKit): `Graph` (the graph, its trace and its labels, read with Vision), `LabelCache` (the analyzer's
  own labels, read before), `PeakHold`, `PeakRule` (which tops get labels), `PeakLabels` (the rules labels keep),
  `LabelSolver` (where they go), `LabelRoom` (their room above the picture), `LabelGroups` (a signal's tips as one
  label), `LabelWash` (a new label's wash), `MarkersWait`, `PeakLog` (the list beside the screen), `PeakLogRows` (the
  rows a sweep can change), `Plateaus` (wideband signals on the held line), `SideListSignals` and `PeakLogSignals`
  (their rows in the side list), `PeakTally` (a recording's peaks), `LevelHold` and `LevelPeaks` (peaks from levels read
  with `data 2`), and `CustomLabelExample` (the scene Peaks › Custom Labels… pictures). The tinySA's own markers:
  `RollingHold` (the held trace they sit on, let go point by point), `MarkerPlacement` (where the app puts them),
  `KnownMarkers` (where they are, without asking) `MarkerSpots` (where they are on the picture, for the side list's
  circles) and `ListedMarkers` (the markers as the tinySA lists them, for the side list).
- **Spans** (TinySAKit): `Band` (spans and frequencies), `FrequencyChart` (the span picker's scale, the band list, the
  analyzer's range, its markers and its waterfall), `ChartBands` (the span picker's bands).
- **Recordings** (TinySAKit): `FrameRecorder` (the frames kept), `PeakMoments` (what a long recording keeps in a file),
  `PictureLog` (when the picture stopped and came back), `QuietSpell` (the quiet a recording that starts clean waits
  for), `Replay`, `Trim`, `GIF/` (the encoder, its LZW, `Caption`, the strip under the screen, `PeakPicture`, the peaks
  drawn in, `GIFComment`, what a GIF says of itself, and `GIFLeftovers`, the files a GIF leaves while it's written),
  `GIFViewer`, `SaveFolder`, and `BusiestFrame` and `ThumbnailPicture` (the frame and the part of it that stand for a
  recording in the toolbar).
- **Other programs** (TinySAKit): `Integration` (borrowing and feeding), `Control` (the control socket's requests,
  replies, server and client), `Automation` (what programs can ask), `Sessions` and `SessionInput` (programs'
  sessions).
- **The app** (TinySAScreen, and `TitleBar` in TinySAKit): `main` (the menu bar), `AppDelegate` (the window, its toolbar
  and the menus' actions), `MainWindow` and `SystemDrag` (a drag by the title bar, and one the app asks for),
  `ScreenView` (the picture, its clicks sent as taps), `WindowPicture` (the picture in the window's colours; while the window
  is light they're TinySAKit's `LightPicture` and `LabelColours`, which a light GIF has too),
  `WindowTitle` (the title, the toolbar's first item), `ClickGate` (clicks kept from the tinySA), `QuitQuestions` (the
  questions a quit settles), `QuitWait` (a quit that waits for recordings to be saved), `StartGate` (what waits for the
  set-up made as the tinySA is found), `EscapeRun`, `KeypadTyping` (a value typed on the Mac for the tinySA's keypad),
  `PeakOverlay` (the window's labels), `LabelFlight` (the labels' flight recorder, the log's "labels"), `PeakListView`,
  `CustomLabels` (Peaks › Custom Labels…), `HeldMarkers` (tinySA Markers' held trace and placement), `LastRecording` and
  `RecordingPreview` (the toolbar's picture of the last recording and its preview), `BandController`, `BandListEditor`,
  `SpanPicker`, `ScrubField`, `TraceController`, `SetupReads` (when the window reads the setup), `DecayRule` (when the
  window hides or shows Max Decay, the person's choice with the Max Decay button, and the button), `GIFController`,
  `RecordingEditor`, `GIFChoices`, `SettingsView`, `AnalyzerInput` (Settings › Device's Input pad), `AboutWindow` (About
  tinySA Screen), `SettingsSeen` (which changes of the settings are the app's own), `Preferences`, `Shortcut`,
  `ShortcutsWindow` (Help › Keyboard Shortcuts, from `Shortcut`'s list), `TitleBar`. Both looks: `ToolbarPlan` (the
  toolbar's buttons, order and groups, said once), `SideListLook` (how the side list is drawn in each) and `ThemeColor`
  (the theme, and the theme colour). The app's own look: `Look` (its colors and sizes), `LineIcon` (the icons, drawn by
  the app), `ToolbarLook` (the toolbar's buttons), `MenuLook` (the rows of the window's own menus), `Frost` and
  `ScreenAndList` (the frosted material under the whole window). Liquid Glass, on macOS 26 and later: `GlassSegments`
  (the toolbar's groups, the system's segmented controls) and `ScreenAndInspector` (the window on one sheet of the
  system's glass). `LookChoice` picks the look as the app starts.
- **The command line and MCP** (TinySAScreen): `CommandLineTool`, `CommandLineExtras` (waiting, the console, zsh
  completions), `Help`, `MCPServer`.
- **Debug builds only** (TinySAScreen): `DebugHost` (`debug-host`, for `scripts/mcp-check.py`), `Showcase` (the
  README's pictures, drawn without a window), `EditorDemo`, `SpanDemo`.
- `Tests/TinySAKitTests` (with recordings from a tinySA Ultra+ in `Fixtures`) and `Tests/TinySAScreenTests` (the app's
  own logic, with no window).
- `scripts`: building, installing and releasing the app (`build-app.sh`, `install.sh`, `release.sh`), a debug build
  with macOS 26's look (`glass-debug.sh`), every test and the build on a clean checkout of a commit (`check.sh`), the checks with
  stand-ins (`live-check.py`, `mcp-check.py`, `standin-analyzer.py`, `standin-feeder.py`), and a long recording's
  memory measured (`recording-memory.py`).
- `tools/make-icon.swift`: draws the app's icon.
- `Resources`: the app's icon and Info.plist, and in `Resources/Sounds` the peak sounds Settings › Peaks offers.
  `sounds.json` lists every one, the Mac's included, with the parts it's offered for (`enter`, `leave` or both). To add
  a sound, put a short CAF, WAV or AIFF file there named as Settings should show it, give it a line in `sounds.json`
  with its roles, its `group` (the header Settings lists it under), author, source, URL and licence (CC0 only), among
  its group's in the order Settings should list them, and a row in its `README.md`. A sound with several versions, one
  played at random each time, lists their files under `versions` (the sonar's are in `Sonar`), and a sonar sound says
  `"sonar": "ping"` or `"return"`, which spaces it as sonar is heard (`PeakSoundQueue`). A sonar type pairs a ping with
  its return (`SonarType`): a new type is a case there, its two sounds in `sounds.json`, and Settings offers it. Other's
  lists never hold a sonar sound. A ping's label lights with the ping's own loudness, measured from its file as it loads
  (`PeakSounds.curve`), so a version needs no curve of its own. `PeakSoundsTests` checks that every file is listed and
  credited.
- `integrations/python`: the Python client for other programs, with examples.
- `packaging/homebrew`: the Homebrew cask, as the tap starts from.
- `docs`: the guide to the app (`GUIDE.md`), the command line (`COMMAND-LINE.md`), sessions (`SESSIONS.md`), the MCP
  server (`MCP.md`), working with other programs (`INTEGRATION.md`), how it works (`HOW-IT-WORKS.md`), and the README's
  pictures (`images`).

## Pull requests

- One change per pull request, with a line in `CHANGELOG.md` under a heading for the next version, in its part: In the
  window, For programs and scripts, For AI agents, Documentation or For contributors.
- The tests pass on your Mac: `swift test`, `python3 -m unittest discover -s integrations/python -v`, and the on-demand
  areas your change touches (`scripts/scenarios.sh --changed`). CI only builds the app (`scripts/build-app.sh --zip`).
  `scripts/check.sh` runs all of it from a clean checkout of your commit.
- Match the code around you: Swift's standard style, two spaces, lines up to 120 characters (long strings and log lines
  may run over), a doc comment on what isn't obvious.
- New behavior goes in `docs/GUIDE.md`, and a main feature in the README too. Formats and protocols go in
  `docs/HOW-IT-WORKS.md`. The command line goes in `docs/COMMAND-LINE.md` and `Help.swift`, with a new feature's name in
  `Automation.features` and COMMAND-LINE.md's Feature names. The session protocol goes in `docs/SESSIONS.md`, MCP tools
  in `docs/MCP.md`, and the files other programs use in `docs/INTEGRATION.md`, kept compatible (other programs rely on
  them).

## Releasing (maintainers)

1. Set `VERSION`, date the version's heading in `CHANGELOG.md`, commit, run `scripts/check.sh`, push, and see CI
   build it. Run the check before you merge into main: it picks the on-demand areas by what changed since main.
2. Push a tag `v<VERSION>`: the Release workflow builds the app (signed ad hoc) and creates the release as a draft, with
   the changelog's section as its notes. It runs no tests. Only maintainers see a draft, so nobody downloads that build.
   The workflow's Xcode 16 builds the app's own look alone, so the draft's zip has no Liquid Glass.
3. On a Mac with Xcode 26 or later (the macOS 26 SDK, for the Liquid Glass copy: `scripts/release.sh` refuses a
   build without it), a "Developer ID Application" certificate, an App Store Connect API key (`NOTARY_KEY_ID`,
   `NOTARY_ISSUER_ID` and `NOTARY_KEY`, in the environment or in `~/.config/tinysa-screen/notary.env`) and `gh` logged
   in, run `scripts/release.sh` from a clean checkout of the tag. It builds whatever is checked out, and refuses only
   uncommitted changes. It signs the build with the Developer ID and the hardened runtime, has Apple notarize it,
   staples the ticket, replaces the draft's zip with it, publishes the release, and updates the Homebrew cask in
   [tolgabalci/homebrew-tap](https://github.com/tolgabalci/homebrew-tap) (creating the tap the first time). Apple
   usually answers in minutes, sometimes in over an hour; if the wait is cut off, `NOTARY_SUBMISSION=<id>
   scripts/release.sh` carries on with the submission it printed.

`scripts/release.sh` creates the tap from `packaging/homebrew` the first time only. After that it changes only the
cask's `version` and `sha256` in the tap, so any other change to the cask goes to the tap by hand as well.

By contributing you agree that your work is released under the [MIT License](LICENSE), and to follow the
[code of conduct](CODE_OF_CONDUCT.md).
