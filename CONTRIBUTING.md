# Contributing

Thanks for helping. tinySA Screen is small on purpose: a window with the analyzer's screen, and a simple way for
other programs to share the analyzer. Changes that keep it that way are the easiest to take.

## Reporting a problem

[Open an issue](https://github.com/tolgabalci/tinysa-screen/issues/new/choose) with:

- your tinySA model and firmware (the window's title shows both, or `version` on the console),
- your macOS version and Mac (Apple silicon or Intel),
- what you did, what you expected, and what happened; a screenshot (⌘S) helps.

Reports that it works, or doesn't, with a tinySA model or firmware version we haven't tried are very welcome.

## Building and testing

You need Xcode, or its command line tools (`xcode-select --install`), on macOS 13 or later.

```bash
swift build                 # a debug build
swift test                  # the tests: the screen formats, the live stream, the files other programs use
swift run tinysa-screen     # run it from the terminal (without its icon)
scripts/build-app.sh        # build/tinySA Screen.app, universal, signed ad hoc
scripts/install.sh          # the same, put in ~/Applications
```

`Package.swift` opens in Xcode too.

The tests run on recordings from a tinySA Ultra+ (`Tests/TinySAKitTests/Fixtures`), so they need no analyzer. Changes
to how the app talks to the analyzer should also be tried on one; say in the pull request which model and firmware.

**Tests never put a window on the screen.** Whoever runs them may be using the Mac, or an analyzer the tests mustn't
touch. The checks of the live screen run window-less. A debug build's command line keeps the session itself, with no
app, no window and no Dock icon (`TINYSA_SCREEN_LIVE_CLI=1`). It opens a stand-in analyzer on a pseudo-terminal in
place of USB (`TINYSA_SCREEN_STANDIN_PORT`), and looks at no other port then. The stand-in
(`scripts/standin-analyzer.py`) behaves as a tinySA Ultra's firmware v1.4-333 does: a sweep thread and a shell thread,
reads that cut a sweep while it measures, and its live screen. Both switches exist in debug builds only.

```bash
swift build
python3 -I scripts/live-check.py   # reads over the live screen: whole sweeps, none cut, their times, a pause handed over
```

It runs a program's work in the orders a real one does (a set-up, a hold with the live screen off, recordings, then the
reads), and stops at once if its session doesn't connect to the stand-in, leaving nothing running. The stand-in drops
the echo of a command sent while it draws, as firmware v1.4-333 does (`--echo whole` or `--echo pieces` put it in the
drawing instead), and draws a sweep as a tinySA Ultra does with its waterfall on (`--drawing`, `--rate`); `--binary`
checks another debug build (an optimized one: `swift build -c release -Xswiftc -DDEBUG`), and `--byte-log FILE` has it
keep every byte to and from the stand-in (`TINYSA_SCREEN_BYTE_LOG`, debug builds only), written when its session ends.
With `--window-work` the session also does the window's own work on each frame (the last minute kept, what covers the
graph, the markers, a peak hold: `TINYSA_SCREEN_WINDOW_WORK`), and with `--sync-frames` it does that on the thread
reading the stand-in, as before the frames queue (`TINYSA_SCREEN_SYNC_FRAMES`). A run says how far behind the stream the
session was, and how much the drawings stretched: the stand-in sends at its rate while the session keeps up. With
`--usb-buffer N` the stand-in keeps up to N bytes for a session that doesn't read, drawing on meanwhile, as the Mac's
USB driver does, and `--session-stalls 0.15,0.25,0.35` stops the session's process now and then (SIGSTOP), as a Mac that
doesn't run its reading thread: each GIF's `unread` is then checked against the stand-in's own count of the sweeps no
read returned. At its end come the eight cases reviews and live checks of 1.6.0 found, each on a stand-in of its own and
each GIF's `unread` checked against the stand-in's count: the measuring halved mid-run (`--measure-change`); the reading
held up 0.3 s just after a parse mid-drawing inside a job (`TINYSA_SCREEN_HOLD_UP`, debug builds); a reply lost and one
that isn't numbers with a recording ending meanwhile (`--lose-replies`, `--junk-replies`); a keypad over the graph as
the live screen starts (`--keypad`, SIGUSR2) with the session stopped long enough for two drawings to come back to back;
a recording begun while a sweep is drawn, by one program while another reads every sweep through a debug build's own
session (`debug-host`), with a peak only that sweep has (`--peak-in-sweep`), and again with that drawing held up half
way (`--stall-every`); the session stopped while the stand-in's USB driver hands on what it kept slowly
(`--hide-backlog`); and the reading thread held up between deciding to send a read and writing it
(`TINYSA_SCREEN_LATE_SEND`, debug builds). Each GIF's unread sweeps are also matched one by one, by when each ended,
against the session's own notice in the Mac's log. `--only-review-cases` runs them alone, `--review-case N` one of them,
`--no-review-cases` leaves them out.

## Layout

- `Sources/TinySAKit`: everything about the tinySA. `DeviceFinder`, `SerialPort`: finding and opening it (and a
  NanoVNA). `Capture`: whole-screen captures. `ScreenStream`: the live screen. `Framebuffer`, `Snapshot`: the copy of
  the screen. `Integration`: borrowing and feeding. `Session`: the thread that ties these together. `FrameRecorder`
  and `GIF/`: recordings and the GIF encoder. `Band`: spans. `Graph`, `PeakHold`: the peak hold, read from the screen.
  `Control`, `Automation`: the control socket and what other programs can ask.
- `Sources/TinySAScreen`: the Mac app: the window, the view (`ScreenView`), the menus, the toolbar's controllers
  (`GIFController`, `BandController`, `PeakOverlay`), Settings, and the command line (`CommandLineTool`).
- `integrations/python`: helpers for other programs.
- `packaging/homebrew`: the Homebrew cask, as the tap starts from.
- `docs`: how it works, how to work with it, the command line, and the README's pictures.

## Pull requests

- One change per pull request, with a line in `CHANGELOG.md` under a heading for the next version.
- `swift test` passes, and the app builds (`scripts/build-app.sh`).
- Match the code around you: Swift's standard style, two spaces, lines up to 120 characters, a doc comment on what
  isn't obvious.
- New behavior in the app goes in the README; new formats or commands in `docs/HOW-IT-WORKS.md`; changes to the files
  other programs use in `docs/INTEGRATION.md`, kept compatible (other programs rely on them).

## Releasing (maintainers)

1. Set `VERSION`, date the version's heading in `CHANGELOG.md`, commit, push, and see the CI pass.
2. Push a tag `v<VERSION>`: the Release workflow tests, builds the app (signed ad hoc) and publishes the release with
   the changelog's section as its notes.
3. On a Mac with a "Developer ID Application" certificate and an App Store Connect API key
   (`~/.config/tinysa-screen/notary.env`: `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID`, `NOTARY_KEY`), run
   `scripts/release.sh`: it builds the same version signed with the Developer ID and the hardened runtime, has Apple
   notarize it, staples the ticket, replaces the release's zip with it, and updates the Homebrew cask in
   [tolgabalci/homebrew-tap](https://github.com/tolgabalci/homebrew-tap) (creating the tap the first time). Apple
   usually answers in minutes, sometimes in over an hour; if the wait is cut off, `NOTARY_SUBMISSION=<id>
   scripts/release.sh` carries on with the submission it printed.

By contributing you agree that your work is released under the [MIT License](LICENSE), and to follow the
[code of conduct](CODE_OF_CONDUCT.md).
