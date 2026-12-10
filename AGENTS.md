# Notes for agents

These notes are for AI coding agents, and for anyone, working on tinySA Screen. Read
[CONTRIBUTING.md](CONTRIBUTING.md) first. It has the layout of the code, the build and test commands, and the release
steps. This file adds what the code doesn't make obvious.

## Pending work

Keep notes on work in progress, decisions and hand-offs in a `.pending/` folder at the repository's root. Git ignores
it, so it's never committed, and it stays the same whatever branch you're on. When it exists, read its `README.md`
before you start, and add to it as you go:

- one file per topic, saying at the top what it is, its status and the date;
- when something is done, say so in its file (with the commit or release), or delete the file.

From a git worktree, the folder is in the main working tree:
`"$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")/.pending"`. Issues and pull requests on GitHub
stay the place for what's public.

## Before you push

- Run what CI runs (`.github/workflows/ci.yml`) on the commit you'll push. `scripts/check.sh` runs every step from
  a clean checkout of a commit (HEAD, or the one you name), so nothing uncommitted is counted, and says what failed:

  ```bash
  scripts/check.sh
  ```

  The steps it runs are these:

  ```bash
  swift test
  python3 -m unittest discover -s integrations/python -v
  scripts/build-app.sh --zip
  ```

- CI runs on GitHub's macos-15 runner, whose Swift (6.1 with Xcode 16) is older than a current Xcode's. Code a newer
  Swift accepts can fail there. Math that mixes `CGFloat` and literals in a comparison was ambiguous on 6.1, for
  example, so convert through `Double` explicitly. Push a branch early when it has a lot of new code.
- Vision reads the analyzer's labels a little differently on each macOS version, so a test that reads labels can pass
  on your Mac and fail on CI.
- Add a line to `CHANGELOG.md` under the next version's heading. The release notes are that section, and GitHub points
  its relative links at the release's tag.
- Merge a pull request by fast-forward (`git push origin <tested commit>:main`). GitHub's Rebase and merge rewrites
  every commit, so the commits on main wouldn't be the ones that were tested.
- `VERSION` holds the version. `scripts/build-app.sh` uses the commit count (`git rev-list --count HEAD`) as the build
  number.

## Never take a real analyzer, never show a window

Whoever runs the tests may be using the Mac and its tinySA at the same time.

- Tests never put a window on the screen and never open a USB port. In a debug build with XCTest loaded,
  `DeviceFinder.instruments()` finds nothing unless `TINYSA_SCREEN_STANDIN_PORT` is set.
  `InstrumentTests.testNoAnalyzerOnUSBInTests` checks it.
- `tinysa-screen` with no arguments starts the app, and the app opens the first tinySA it finds on USB. Use `--help`
  to see the commands.
- To check the live screen without an analyzer, run `python3 -I scripts/live-check.py` on a debug build. It runs the
  command line's own session (`TINYSA_SCREEN_LIVE_CLI=1`, with no app, window or Dock icon) against
  `scripts/standin-analyzer.py`, which behaves as firmware v1.4-333 does.
- `scripts/standin-feeder.py` stands in for a program that feeds the window its pictures. Give each check its own
  `TINYSA_SCREEN_HOME` (debug builds) so it never meets the installed app's files. A socket's path can't be longer
  than 104 bytes, so keep that folder's path short.
- After a check, make sure nothing is left running: `pgrep -fl '.build/debug/tinysa-screen'`.
- A bare debug build keeps its settings in the defaults domain `tinysa-screen`, apart from the app's. Remove them with
  `defaults delete tinysa-screen`.

## Pictures of the window without a window

- Debug builds have a showcase that replays real frames through the real window (`TINYSA_SCREEN_SHOWCASE=<frames>`)
  or editor (`TINYSA_SCREEN_SHOWCASE_EDITOR=<frames>`) and saves a picture of each step to
  `TINYSA_SCREEN_EDITOR_SNAPSHOTS`. It never shows a window. A window that is never put on screen still draws whole when
  drawn through its frame view, which `Showcase.picture(of:)` does, and `ShowcasePictureTests` checks it.
  `TINYSA_SCREEN_SHOWCASE_TYPING=2433.5m` types those keys on the last frame (a number keypad's picture, such as
  `Tests/TinySAKitTests/Fixtures/screen-keypad-center.png`) as the window gets them, a picture after each.
- A window that is never shown has nothing behind it, so the frosted material is drawn as a plain grey in these
  pictures. `TINYSA_SCREEN_SHOWCASE_ON_SCREEN=red,<image file>` puts the showcase's window on the screen once its
  pictures are drawn, in front, over a backdrop of its own that covers the screen (`Showcase.onScreen`). It waits for a
  file named `show` in the pictures' folder, changes the backdrop at each file named `next` and quits after the last.
  A backdrop can be a color such as `#D02020`, `TINYSA_SCREEN_SHOWCASE_THEN=light` shows them all again in the light
  look, and `TINYSA_SCREEN_SHOWCASE_SIZE=1280x750` sizes the whole window.
  It takes the focus and covers a screen, so run it only when the person at the Mac agrees.
  `TINYSA_SCREEN_SHOWCASE_FROST=whole` is a trial of the whole window frosted, the picture's black see-through
  (`Frost.whole`), and `=one` has the side list on the picture's own sheet as well (`Frost.one`). Both are off in the
  app.
- Don't use `cacheDisplay`, which blurs the analyzer's pixels. On macOS 27, `CGWindowListCreateImage` returns blank
  pictures of the app's own windows.
- The other demos (`TINYSA_SCREEN_EDITOR_DEMO`, `TINYSA_SCREEN_RECORD_DEMO`, `TINYSA_SCREEN_WINDOW_DEMO`,
  `TINYSA_SCREEN_SPAN_DEMO`) open real windows. Run them only when the person at the Mac agrees.

## The tinySA's firmware

What follows was read from the firmware's source and checked on a tinySA Ultra+ (ZS406) with v1.4-333 and v1.4-345.
For v1.4 facts, read [erikkaashoek/tinySA](https://github.com/erikkaashoek/tinySA) at the commit in the firmware's
version string (after `-g`). The repository's default branch is far older than the firmware.

- Commands run in one of two threads. The sweep thread's (`data`, `scan`, `sweep`, `trace`, `calc`, `menu`,
  `capture`, `attenuate`, `pause`, `resume` and others) break off the sweep under way. The shell thread's (`status`,
  `marker`, `version`, `info`, `touch`, `release`, `refresh`, `wait`, `waitscan` and others) answer at once and cut
  nothing.
- A `data` that cuts a sweep returns the new sweep's first points and the previous sweep's rest. The live mode sends
  its reads as a drawing begins, so they cut nothing.
- A command written while the analyzer is drawing its live screen over USB gets no echo. Its reply still comes, after
  the drawing, so don't wait for the echo.
- `data 2` reads Trace 1, the live levels. `data 1` reads Trace 2, and `data 0` reads Trace 4. Trace 3 can only be
  listed, with `trace 3 value`.
- Never send `resume`, which starts the max holds, min holds and averages over. To restart a paused analyzer, send
  `status`, then `menu 1` (PAUSE is a toggle) only if it says Paused.
- While a keypad is open, the analyzer doesn't sweep and refuses `menu 1` ("keypad active").
- On a number keypad every touch above the value line lands on a key, four columns of 120 pixels and four rows of 72,
  and acts as it's let go. The line and blank keys do nothing. A unit key, ×1 or ENT sets the value and closes the
  keypad, and so does the erase key with nothing typed, which cancels it.
- `text VALUE` sets an open number keypad's value and closes it, as its unit or ×1 key does. It runs in the shell
  thread from v1.4-107 and is the same from v1.4-109 to v1.4-345 (v1.4-231 bounds its copy). Sent with no keypad open,
  it sets the last keypad's value anyway and leaves `remote_text` set, so the next keypad anyone opens closes at once.
  A keypad opened by `menu` returns at once under `in_menu_command`, so `menu` and then `text` leaves it set too. The
  window sends `text` only while the picture shows a number keypad. A keypad a form opened goes back to its form. In
  v1.4-345 every such keypad is in the generator's forms or the level correction tables, which a receive-only test
  shouldn't open, so the stand-in's `--keypad-in-form` tests that path.
- With attenuation on AUTO at 0 dB, `attenuate 0` does nothing. `attenuate 1` and then `attenuate 0` sets 0 dB by hand.
  A reset or a change of mode turns AUTO on again. The panel's Atten value is green when set by hand, white on AUTO at
  0 dB and red on AUTO above it.
- On AUTO, the reference level goes up a division when a peak comes within half a division of the top and back down when
  the peaks are a division and a half under it (5 and 15 dB at 10 dB a division), with no hold. The app's Ref level hold
  (Settings › Recommended Setup) keeps the raised level.

## Reading the screen's text

The app reads the analyzer's labels with Vision. A program's first read compiles Vision's models for the Neural
Engine, which takes about 40 seconds, and minutes on a busy Mac. The result is cached per bundle ID, so the app bundle
keeps it across rebuilds, while a bare `.build/.../tinysa-screen` compiles again after each rebuild. Run the app
bundle's binary for live checks of the peak hold or `peaks`, and read labels off the main thread.

## Design rules to keep

- **The look.** The app draws its own (`Look`, `LineIcon`, `ToolbarLook`, `MenuLook`): neutral greys, buttons with no
  outline that fill while the pointer is over them and while pressed, and thin line icons on a grid of 20 points. Color
  is kept for what it says: the Mac's accent (`Look.accentFill`) for a button that's on and a row that's chosen, in the
  window in front, the app's blue for checkmarks and switches, red for recording, orange for paused, a trace's own
  color. A new icon is drawn in `LineIcon`, and a new menu of the window's takes `MenuLook.adopt`. The
  menu bar's menus stay the Mac's.
- **The frost.** The toolbar and the side list sit on the Mac's sidebar material (`Frost`, in `ScreenAndList`), which
  shows what's behind the window while the window is in front. The window's content runs under its title bar
  (`.fullSizeContentView`), so the window's sizes count the bar: use `NSWindow.barHeight` and `setSizeBelowBar`, and
  pin a view below the bar with the content view's `safeAreaLayoutGuide`. The analyzer's picture stays opaque, with no
  material over it or under it. Showing or hiding the side list leaves the window's frame alone.
- **The macOS 13 stamp.** `scripts/build-app.sh` stamps the binary as built with the macOS 13 SDK, so macOS 26 and
  later draw plain title bars, menus and switches under the app's look instead of Liquid Glass. Keep the stamp and stay
  away from glass styles.
- **No overflow menu in the toolbar.** As room runs out, `ToolbarFit` shortens Clear Peaks to Clear, then Max Decay to
  Decay, then the trace buttons to T1 to T4, then joins them into one Traces button, then hides the window's title,
  then shows icons only. A new toolbar item needs a shorter form for these steps.
- **Feedback.** Every button shows hover and press. An action with no visible result gives feedback, as a screenshot
  plays the system's screen capture sound and flashes the picture.
- **UI text.** Labels name things instead of describing them. Menus and buttons use Title Case, and Settings rows,
  tooltips and messages sentence case. Explanations go in tooltips or the README, never in a note under a control.
  Messages say what happened, then what to do. Avoid colons joining two clauses, semicolons, em dashes,
  personification and asides in parentheses.
- **Peaks.** Peaks that read the same MHz and dBm, as the screen shows them, get one label, timed from when the signal
  began (`PeakHold.together`). A label goes right above its peak, or else higher with an arrow, shifted, beside or
  below. Arrows start at the middle of a side and never cross or run behind a label, and labels stay put unless they
  must move (`PeakLabels`). Test a placement change by replaying real recordings, and require zero faults.
- **Traces.** Trace 1 belongs to tinySA Screen, whose peak hold reads it. Trace 2 is recommended in Max Decay, and
  Traces 3 and 4 are the user's. Reset and Settings › Recommended Setup set these, and the check at launch offers to.
- **Adaptive over fixed.** When one of the analyzer's AUTO features misbehaves, keep it automatic and calm it with a
  hold, instead of fixing a value that suits one set-up.
- **The window shows the analyzer.** While a program uses the analyzer through tinySA Screen, the window keeps showing
  the analyzer's screen.
- **App Nap.** The session holds an activity with `.latencyCritical` while the port is open. Without it, macOS slows
  every thread 30 seconds after launch while the window can't be seen, as with the display asleep. Test throughput
  that way.
- **Nothing hidden covers the picture.** Up to 1.6.3 the hidden peak list took the clicks along the window's right edge.
  The picture's cursor area stops 4 points short of the window's left, right and bottom edges, out of the resize band.

## Diagnosing

- The app logs to the subsystem `io.github.tolgabalci.tinysa-screen`, in the categories "live console", "clicks",
  "peak hold", "reference hold", "markers", "setup", "window", "replay" and "mcp". In zsh, `log` is a builtin, so use
  `/usr/bin/log`:

  ```bash
  /usr/bin/log show --style compact --info --last 10m \
    --predicate 'subsystem == "io.github.tolgabalci.tinysa-screen" AND category == "clicks"'
  ```

- Debug builds keep every byte to and from the analyzer when `TINYSA_SCREEN_BYTE_LOG=<file>` is set. The file is
  written when the port closes.
- Reproduce a reported bug before fixing it: the reporter's firmware and app version, their exact steps, and the cause
  measured, with the fix shown to change it. A fix built only on the stand-in's model of the firmware can miss the
  real cause.

## Public text

The repository is public. Commit messages, pull requests, the CHANGELOG and the docs read as the maintainer's own
words: no third person about the maintainer, no internal process, and no personal details, private set-ups or local
paths. Describe test hardware plainly, as in "a tinySA Ultra+ ZS406 on v1.4-345".

A commit's subject starts with the version it belongs to and says what changed, in plain words: "1.6.4: the picture's
pointer area stops short of the window's resize band". Its body says why, and what was measured.

MCP set-up text gives each AI app its own steps: Claude Code, Claude Desktop, Codex and the ChatGPT desktop app.
