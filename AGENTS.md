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

- Test what you changed: the unit tests of the files you touched, and the scenario areas they select
  (`scripts/scenarios.sh --changed`). Before a release, run the areas every change since the last release touches,
  and any it could affect. The whole suite is never a step of its own. `scripts/check.sh` still runs every step from a
  clean checkout when you want all of it.
- CI only builds the app, on every push and pull request and for a release's tag: it catches code that a newer Swift
  accepts and the runner's older one doesn't. The tests run here, by the cadence above.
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

## Which tests to run

- The default suite (`swift test`) stays lean: the regressions worth running on every commit.
- The deeper checks are picked by the area a change touches, not run for every change: the live checks with the
  stand-ins, replays of real recordings for label placement, the toolbar's width sweep in both looks, the showcase's
  pictures.
- Before a release, walk the whole change as a review: read each change against the design rules below, and try what
  it changed, beyond what its tests say.
- A feature or a bug is checked on the screen, with the app, where the person at the Mac can watch. The code's tests
  (`swift test`, check.sh, CI) never show a window.

## The tests never take a real analyzer or show a window

`swift test`, `scripts/check.sh` and GitHub's CI run while the Mac and its tinySA are in use, so the code's tests never
put a window on the screen and never open a USB port. A feature or a bug is checked on the screen, with the app.

- In a debug build with XCTest loaded, `DeviceFinder.instruments()` finds nothing unless
  `TINYSA_SCREEN_STANDIN_PORT` is set, a guard since 1.6.1, when a test opened a real tinySA.
  `InstrumentTests.testNoAnalyzerOnUSBInTests` checks it.
- A test run has settings of its own. Under XCTest `Preferences.defaults` is a file in a temporary folder that goes
  as the run ends (`TestSettings`), since every `swift test` on a Mac shares the test runner's standard settings and
  a run stopped midway, or two runs at once, left settings there that failed later runs. Tests set the app's
  settings through `Preferences`, never `UserDefaults.standard`, and every `@AppStorage` names
  `store: Preferences.defaults` (`TestSettingsTests`).
- `tinysa-screen` with no arguments starts the app, and the app opens the first tinySA it finds on USB. Use `--help`
  to see the commands.
- To check the live screen without an analyzer, run `python3 -I scripts/live-check.py` on a debug build. It runs the
  command line's own session (`TINYSA_SCREEN_LIVE_CLI=1`, with no app, window or Dock icon) against
  `scripts/standin-analyzer.py`, which behaves as firmware v1.4-333 does.
- `scripts/standin-feeder.py` stands in for a program that feeds the window its pictures. Give each check its own
  `TINYSA_SCREEN_HOME` (debug builds) so it never meets the installed app's files. A socket's path can't be longer
  than 104 bytes, so keep that folder's path short.
- After a check, make sure nothing is left running: `pgrep -fl '.build/debug/tinysa-screen'`.
- Stop only the processes you started, by their PIDs (`kill <pid>`). On macOS, `pkill` and `pgrep` take the words after
  the pattern as more patterns, not options: `pkill -f NAME -U 501` stops every process whose command line holds `-U`
  or `501`, the Mac's own apps' helpers and other programs' shells among them.
- A bare debug build keeps its settings in the defaults domain `tinysa-screen`, apart from the app's. Remove them with
  `defaults delete tinysa-screen`.

## Scenarios and the real-analyzer corpus

- `ScenarioRig` (Tests/TinySAKitTests) drives the peak hold, the side list's log and a recording through what a
  person does: sweeps, the tinySA's menu, a keypad, another span, Pause, Clear, Number of peaks, Peak hold time, the
  Peaks choice, a recording. After every step it checks the rules: held peaks go only by Clear, a span or Peaks
  change, their time, a lower count or stronger peaks; labels keep their megahertz; every held peak has a held row;
  rows never vanish and their times never move; nothing outlives Peak hold time; nothing is drawn over the menu; a
  recording ends holding the window's peaks. The random runs take `SCENARIO_SEEDS`, `SCENARIO_STEPS` and
  `SCENARIO_PICTURES`, and a failure prints the last 12 steps that led to it (`SCENARIO_TRAIL` for more).
- The scenarios, the corpus and slow tests moved out of the ordinary run (the side list's pictures at every text
  size, long replays, the freeze watch, the feeders' real waits) are an on-demand suite, which `swift test` skips
  (`onlyOnDemand`). `scripts/scenarios.sh` runs it by area, `--changed` (the areas the files changed since main touch)
  or `--all`, and `--long` for longer random runs. `--optimized` runs them on an optimized build: use it for `gif-room`,
  `label-churn` and `labels`, which go through whole recordings. `replay-labels` judges labels in motion too, and in an optimized
  build it draws moments a debug build skips, so it can fail there on one arrow in thousands of drawings. A change runs
  `--changed`, and a release the areas its changes touch. check.sh runs `--changed` too (`CHECK_SCENARIOS=all` for all
  of it), so a moved test still runs whenever its files change. A new slow test goes there, in an area whose files would
  break it.
- `swift test` stays lean: a test there earns its place by guarding an area that changes often, in milliseconds, with
  no window and no waits. A fixed bug's test that doesn't is a scenario, a line of the review's checklist, or nothing.
- The corpus (`Tests/TinySAKitTests/Fixtures/corpus`, played by `CorpusTests`) is what a real tinySA showed and said,
  an entry for each firmware quirk the stand-in doesn't have, with what must hold when it's played. A long recording
  stays out of the repository, in the folder `TINYSA_SCREEN_CORPUS` names (`corpus:` in a manifest).
  `scripts/replay-analyzer.py` plays a byte log on a pseudo-terminal for a debug build's own session, as the stand-in
  does.
- `scripts/scenarios.sh bands` (`BandsTests`) replays a real tinySA's screens across its range, span after span, from
  the folders `TINYSA_SCREEN_BANDS` names (a colon between them, each with its `index.txt`): the labels read within
  seconds of each change, as the span and levels they
  show, one side list row a signal, a label and its row at one time, and the Band menu's checkmark. It's skipped
  without the folder, as in check.sh's and CI's runs. Record a span for it with the installed app's command line:
  `sweep --start … --stop …`, a few sweeps, then `capture --no-peaks --seconds 28 --scale 1 --fps full --no-strip`,
  and a line `name|start|stop` in the folder's `index.txt`.
- Where `.pending` exists, `scripts/check.sh` adds each run, and each test that failed, to
  `.pending/check-failures.tsv`, and `scripts/check-failures.py --never` lists the tests that never failed. It never
  makes the folder.

## Pictures of the window without a window

- Debug builds have a showcase that replays real frames through the real window (`TINYSA_SCREEN_SHOWCASE=<frames>`)
  or editor (`TINYSA_SCREEN_SHOWCASE_EDITOR=<frames>`) and saves a picture of each step to
  `TINYSA_SCREEN_EDITOR_SNAPSHOTS`. It never shows a window. A window that is never put on screen still draws whole when
  drawn through its frame view, which `Showcase.picture(of:)` does, and `ShowcasePictureTests` checks it.
  `TINYSA_SCREEN_SHOWCASE_TYPING=2433.5m` types those keys on the last frame (a number keypad's picture, such as
  `Tests/TinySAKitTests/Fixtures/screen-keypad-center.png`) as the window gets them, a picture after each.
- The editor's showcase waits for the editor's peaks and its estimated size before its first picture, at most
  `TINYSA_SCREEN_SHOWCASE_EDITOR_WAIT` seconds (120), and prints how long each took. A debug build takes seconds for
  them where an optimized one takes under one, and half a minute on a busy Mac. For the README's GIFs, build it
  optimized with the showcase (`swift build -c release -Xswiftc -DDEBUG`), so its pictures come every 0.2 s as asked,
  and play it at `TINYSA_SCREEN_SHOWCASE_EDITOR_SIZE=1030x1000`, where the whole column shows.
- A SwiftPM debug build says macOS 13's SDK, so it has the app's own look. `scripts/glass-debug.sh` builds it and
  prints the path of a copy with macOS 26's look (`.build/debug/tinysa-screen-glass`, which says the SDK it was built
  with). Run the showcase with that copy, and remove its settings after: `defaults delete tinysa-screen-glass`.
- Pictures can't show what's behind a window. In the app's own look the frosted material (`Frost`) draws as a plain
  grey. In macOS 26's look a glass platter draws as a flat fill, the words of segments that aren't on draw near black
  and their symbols white whatever the appearance, and controls draw as in a window behind. Text on the window's
  glass would draw near black too, so for pictures the glass is left out and the picture keeps its black
  (`ScreenAndInspector`'s `forPictures`). A segment that's on draws in the accent with white words and symbols, where
  the screen draws them dark on a light accent such as yellow. The pictures are right for layout, grouping, sizes and
  which buttons are on. Judge the material and the words on the accent on the screen.
- `TINYSA_SCREEN_SHOWCASE_TRACES=1,2` shows the Trace buttons as with those traces on (and Max Decay with Trace 2),
  `TINYSA_SCREEN_SHOWCASE_NO_LINK` leaves out Last recording, `TINYSA_SCREEN_SHOWCASE_GLOW=20` pictures its glow
  20 times a second into `glow/` (`TINYSA_SCREEN_SHOWCASE_GLOW_HOLD=1` holds it at a level on the screen), `TINYSA_SCREEN_SHOWCASE_RECORDING=1` has the toolbar's width sweep show Record as while recording (Stop 0:19, red),
  `TINYSA_SCREEN_SHOWCASE_PAUSED` shows the
  peaks as paused, `TINYSA_SCREEN_SHOWCASE_WASH=0.8` draws every label as new that many seconds ago, its wash then, `TINYSA_SCREEN_SHOWCASE_LABEL_ROOM=2` holds the labels' room above the picture at that step (`LabelRoom`), `TINYSA_SCREEN_SHOWCASE_MARKERS=3` rings the first three of the tinySA's markers a picture shows, `TINYSA_SCREEN_SHOWCASE_HIGHLIGHT=3,4` highlights the side list's first three rows with the pointer
  over the fifth, their peaks circled, and `TINYSA_SCREEN_SHOWCASE_LOOK=light` draws the window or the editor in the
  light appearance, with `TINYSA_SCREEN_SHOWCASE_REDUCE_TRANSPARENCY=1` as with the Mac's Reduce transparency on.
- To look at the frost or the glass, `TINYSA_SCREEN_SHOWCASE_ON_SCREEN=<seconds>` puts the showcase's window on the
  screen for that long after its frames (closing it ends the run), at `TINYSA_SCREEN_SHOWCASE_ORIGIN=x,y` if given.
  A theme colour or glass level for that run alone goes in the binary's own
  settings (`AppleAccentColor`, `NSGlassTintAmount` from 0 to 1), never the Mac's.
  `TINYSA_SCREEN_SHOWCASE_BACKDROP=red,<picture file>` puts a plain window of the showcase's own behind it, each click
  on which shows the next backdrop (`_BACKDROP_FRAME=x,y,width,height` where it shouldn't cover the screen), and
  `TINYSA_SCREEN_SHOWCASE_SIZE=1280x800` sets the whole window's size.
- A debug build in an app bundle beside a copy named `tinysa-screen-glass` hands over as the app does (`LookChoice`).
  `TINYSA_SCREEN_LOOK_OFFERED` shows Liquid Glass (Dark) among Settings' themes where there's no second copy, for its
  picture, and
  `TINYSA_SCREEN_SHOWCASE_LOOK=app` leaves the showcase's window in the app's own appearance, as Settings has it.
- `TINYSA_SCREEN_SHOWCASE_SAVE=<a GIF>` saves that GIF after the window's frames as the app saves one (Saving…, then
  Last recording's picture and glow), and prints as they come Last recording's pictures, its glow and each time the
  main thread was held over 50 ms. Run it on an optimized build with the showcase compiled in
  (`swift build -c release -Xswiftc -DDEBUG`): a debug build reads a long recording too slowly.
- `TINYSA_SCREEN_SHOWCASE_CONNECT=0.3,2.9,6.2,still` pictures the scene for no tinySA in the window at those seconds of
  its turn (`connect-<seconds>.png`), `still` as with Reduce Motion on, at any `_WIDTH`, look and theme colour.
- `TINYSA_SCREEN_SHOWCASE_PREVIEW=<a GIF>` pictures what Last recording's preview holds for that GIF, dark and light,
  and says which frame it picked. `TINYSA_SCREEN_SHOWCASE_PREVIEW_PATH` sets the path it shows, such as a long one. The popover's own frame and arrow can't be pictured. A theme colour for a
  picture goes in the binary's own settings (`defaults write tinysa-screen themeColor green`).
- Don't use `cacheDisplay`, which blurs the analyzer's pixels. On macOS 27, `CGWindowListCreateImage` returns blank
  pictures of the app's own windows.
- The other demos (`TINYSA_SCREEN_EDITOR_DEMO`, `TINYSA_SCREEN_RECORD_DEMO`, `TINYSA_SCREEN_WINDOW_DEMO`,
  `TINYSA_SCREEN_SPAN_DEMO`) open real windows.

## The README's pictures

- The pictures in `docs/images` are for the README and the guide on GitHub. The app never includes them.
- Take each one from a real moment with peaks on the screen, at the window's own size (scale 1), in Liquid Glass (Dark)
  with Theme Color Orange unless the picture is of another theme or colour. Glass can only be pictured on the screen, so
  the window's pictures are screen captures. The editor's GIFs and Custom Span come from the showcase.
- The hero is a GIF of a real recording, `tinysa-screen record` at `--speed 10` with the peaks labeled, under the
  window's toolbar. It shows a few signals that come and go with empty grid between them, not a crowded band. Labels may
  take room above the analyzer's picture, so a GIF can be taller than 960 × 640. Keep a GIF's time strip true. Record
  or capture the stretch you show instead of cutting it from a longer GIF.
- Before committing a GIF, make it smaller without changing it with `gifsicle -O3 --batch <file>`
  (`brew install gifsicle`), which only packs each frame better. Check that every frame still decodes the same, for
  example by comparing `ffmpeg -i <file> -f framemd5 -` before and after. Don't drop frames or use lossy settings. The
  waterfall's noise changes in every frame, so they save little and blur it. Keep each file under GitHub's 50 MB
  warning.
- gifsicle is only for these pictures. The app, its build and its tests never use it.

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
- Never leave the tinySA with no marker chosen. The firmware keeps the marker its menus act on (`active_marker`), and
  `marker N off` for that one, or `marker off`, leaves none, even with others on. Opening MARKER › MODIFY MARKERS then
  locks the tinySA up until it's switched off and on (v1.4-345, the same code from v1.4-105). `marker N on` and
  `marker N <Hz>` choose marker N. With no marker left on, only the menu's own DELETE keeps one chosen: `marker 1 on`,
  `menu 7 1 8`, `menu` (`ActiveMarker`), with the graph showing, as `menu` closes a menu the person has open.
- While a keypad is open, the analyzer doesn't sweep and refuses `menu 1` ("keypad active").
- While a touch holds a marker or the trigger line, the analyzer doesn't sweep, draws it again and again with no pause
  (`drag_marker`), and runs no command of the sweep thread, which blocks its shell and so the `release` behind it for up
  to 20 s. Never wait for that drawing's end before a `release`, and send no `capture` while a touch is down.
- Where the trace is drawn is worked out as a sweep ends (`plot_into_index`). A scale, a reference level, a span or the
  waterfall's size set on the analyzer redraws the screen at once, so the first pictures after it have the new labels
  over the trace drawn for the old ones (`OldTraceWatch`, `Snapshot.traceIsOld`). AUTO's own reference level moves both.
- A trace under the graph is drawn on the graph's last row, one above the grid's bottom line: a level there isn't known.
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
- `attenuate auto` starts AUTO at 30 dB (`set_auto_attenuation`), and only a whole sweep brings it down, so one sweep or
  more has the noise up to 30 dB high. The app sends it as it quits.
- On AUTO, the reference level goes up a division when a peak comes within half a division of the top and back down when
  the peaks are a division and a half under it (5 and 15 dB at 10 dB a division), with no hold. The app's Ref level hold
  (Settings › Recommended Setup) keeps the raised level.

## Reading the screen's text

The app reads the analyzer's labels with Vision. A program's first read compiles Vision's models for the Neural
Engine, which takes about 40 seconds, and minutes on a busy Mac. The result is cached per bundle ID, so the app bundle
keeps it across rebuilds, while a bare `.build/.../tinysa-screen` compiles again after each rebuild. Run the app
bundle's binary for live checks of the peak hold or `peaks`, and read labels off the main thread.

## Two editions

- The code builds two apps, always of the same version (`Edition`, Sources/TinySAKit): tinySA Screen+, the download,
  and tinySA Screen, the Mac App Store's. A name, a bundle ID or an icon is said there and nowhere else, for the scripts
  too (`scripts/edition.sh`), and what the person sees says `Edition.name`. What programs match on stays "tinySA Screen"
  whatever the name: the folders, `Integration.ownName`, the settings' keys, the `tinysa-screen` command and cask.
- `scripts/build-store.sh` builds the store edition, `TINYSA_SCREEN_EDITION=store swift build --scratch-path
  .build/store` a debug build of it. What other programs work with the app through is compiled out: whole files in
  Package.swift (`leftOut`), the rest with `#if !STORE_EDITION`. `scripts/check-store.sh` refuses a build that still has
  any of it, or a call of AppKit's that isn't public. A change to those files, or a new way in for programs, is built
  and tested in both.
- The store edition runs in Apple's sandbox. A folder the person picked opens only through its bookmark
  (`SaveFolder.open`, `FolderAccess`), and its own home is its container.
- The store edition's copy in Liquid Glass is signed with `app-sandbox` and `inherit` alone (macOS ends it with more), so
  it can use a folder it has a bookmark to, and can't show a file panel or make a bookmark that lasts. The app's main
  program does both for it, started for that alone (`FolderHelper`, `FolderDesk`). A panel is made in `FolderPanel` and
  nowhere else (`FolderRequestTests`), and anything new that needs an entitlement goes the same way.
- Up to 1.8.2 the download was tinySA Screen.app. A hidden link at that path keeps set-ups that name it working
  (`OldPath`, and the cask), and is never put in the place of an app that's there.

## Design rules to keep

- **Two looks, two copies of one program.** Settings › Appearance › Theme is the one choice (`AppTheme`). Dark, Light
  and Auto are the app's own look (`Look`), the same on every macOS, its appearance set at once with no restart, and
  Auto follows the Mac as it changes. On macOS 26 and later the first choice, Liquid Glass (Dark), the theme until
  another is chosen, gives the window the system's look instead, always dark (`ToolbarLook.glass`). The Liquid Glass
  switch and the Appearance choice of before come into the theme once (`Preferences.migrateTheme`). macOS decides a program's look once, as it starts, from the SDK its file says it was built
  with: glass in every control, title bar and menu, or in none. So `scripts/build-app.sh` puts the program in the
  app twice, `tinysa-screen` saying macOS 13's SDK and `tinysa-screen-glass` saying the real one, and the copy that
  starts hands over to the other if its look is the one wanted (`LookChoice`, before anything of AppKit's). Only a
  change to or from Liquid Glass needs a restart, which it offers each time. Built with Xcode 16 (CI's zip) there's
  no second copy and no Liquid Glass choice, and `scripts/release.sh` refuses to release such a build. Keep both stamps, keep
  both looks working, and call no macOS 26 API without `#if compiler(>=6.2)` and `#available`, so CI's Xcode 16
  still builds.
- **One model, a style for each look.** What the window has is said once, and each look only draws it. The
  toolbar's buttons, their order and their groups are `ToolbarPlan`'s, what each button is `AppDelegate.toolbarEntry`'s,
  and how they give way as the window narrows `ToolbarFit`'s. The app's own look draws a button as an item with room
  between, macOS 26's a platter as one segmented control. A new button is one member of the plan, one entry, and a
  shorter form among the steps if it has words. The side list is one view (`PeakListView`) that reads its colours,
  weights, sizes and pictures from `SideListLook`, one value for each look. The window's content is a
  `PictureAndList` either way. Code that must differ asks `ToolbarLook.glass`, in as few places as it can.
  `BothLooksTests` pictures both looks at three widths from the program's own showcase and checks each against the
  plan, so add what a new part needs to `AppDelegate.toolbarReport` or that test.
- **The app's own look.** The app draws it (`Look`, `LineIcon`, `ToolbarLook`, `MenuLook`): neutral greys, buttons
  with no outline that fill while the pointer is over them and while pressed, and thin line icons on a grid of 20
  points. Color is kept for what it says: the theme colour (`Look.accentFill`, the Mac's accent unless Settings › Appearance ›
  Theme color says another: `ThemeColor`) for every option that's on: a button that's on, a row that's chosen (in the
  window in front, and in a list while it has the keyboard), a switch that's on and a checkmark (`Look.checked`). A highlighted or chosen row is on the colour's darker shade
  with white words, dark on Yellow's, where white stands only 2 to 1 (`Look.selectionFill`, `ThemeColor.selection`,
  `Look.onSelection`), and words on the full colour are dark on Yellow
  and white on the rest, as the system draws them (`ThemeColor.takesDarkWords`). A menu's checkmark is that colour taken towards the ink until
  it stands 3 to 1 against the menu (`Look.checkmark`), since yellow on a white menu can't be seen. Never a grey or a colour of the app's own
  for on. Red for recording, orange for paused, a trace's own color. A new icon is drawn in `LineIcon`, and a new menu of the window's takes `MenuLook.adopt`. AppKit
  leaves a menu item with a view to the view, so a key or an accessibility press on one of these rows chooses nothing by
  itself. AppKit gives Return, Enter and Space to the open menu's first responder, so the highlighted row (`MenuRow`), and
  only that one, accepts the keyboard and chooses for them, and `RowMenuItem` takes the press. AppKit's own switch for a view that
  only draws (`_setViewHandlesEvents:`) does both, but puts the system's selection behind the row, makes the menu 16
  points wider and adds a second chevron to a submenu's row. The menu bar's menus stay the Mac's. Stay away from glass styles there.
- **Its frost.** In the app's own look the whole window is on a material of the Mac's (`Frost`, in `ScreenAndList`: the
  sidebar's, and in the light appearance `hudWindow`, since the light sidebar material mutes what's behind it), which
  shows what's behind the window while the window is in front: one sheet behind the toolbar, and one under the picture
  and the side list with a wash over it (`Frost.wash`), the two on one surface with no line between them. The wash is
  black at 45%. In the light appearance it's a very light grey at 70%, and a thinner one of 55% behind the toolbar
  (`Frost.barWash`): teal and red behind the window are then as far apart on both as in the dark look. The sheet is 236
  of 255 over a white page, as the white labels need it darker than they are, and 204 over a nearly black one, which the
  traces' colours are made for. `LightLookTests` has what the material came out as on the screen. With Reduce
  transparency on, the light sheet is a plain 237 (`Frost.lightSheet`). In pictures off the screen the light material is
  a plain grey, darker than it looks on the screen. The picture's black, and what's nearly black, is drawn clear
  (`ScreenView.blackIsClear`), and its traces, grid, words and waterfall stay opaque. The list is dark or light as the
  window is. The window's content runs under its title bar (`.fullSizeContentView`), so the window's sizes count the
  bar: use `NSWindow.barOverContent`, `chrome` or `setSizeBelowBar`, and pin a view below the bar with the content
  view's `safeAreaLayoutGuide`. Showing or hiding the side list leaves the window's frame alone.
- **In Liquid Glass the system draws the glass.** The toolbar's buttons are segments of the system's segmented
  controls, a group to a glass platter (`GlassSegments`), with the system's hover, press, dividers and menu chevrons.
  The buttons themselves (`ToolbarButton`) stay out of the window as the segments' models. Never draw an imitation of
  glass. On is the system's selected segment with no colour set for it (`selectedSegmentBezelColor` left nil), so
  every button that's on is in the system's accent and follows the Mac's theme colour as it changes. Only a colour
  the user chose in Settings › Appearance › Theme color is set there (`ThemeColor`). Never a grey or a colour of
  the app's own for on. Stop is red while recording. The traces have a platter of their own. Last recording is a segment of Replay and Record's platter whose picture
  is the app's own image (`RecordingThumbnail`), laid out by the picture alone (its alignment rectangle), so the room
  around it for its glow takes no width. A group holds
  buttons that act or buttons that hold a state, not both. The toolbar's own room separates the groups: no gap items,
  which get a 44-point slot each there. The window's menus are the system's, and the side list keeps the system's
  colours and symbols, its controls capsules.
- **In Liquid Glass the whole window is one sheet of the system's glass.** The window's content is the system's
  inspector as wide as the window (`ScreenAndInspector`'s `windowContent`), since a glass view made by the app isn't
  set up as the system sets up an inspector's. The picture and the side list lie on it with nothing of their own
  under them, the title bar too, so there's no seam. The picture's pure black is drawn clear, and the window is dark
  whatever the Mac's appearance. No toolbar item tracks the list's edge, which would split the toolbar in two and
  take `ToolbarFit`'s room. Showing, hiding or widening the list never changes the window's frame, and the split
  view keeps no click for its divider.
- **A recording is the analyzer's own, and a GIF is light or dark.** A recording keeps the analyzer's pictures, black and
  all, whatever the look, so the same one can be saved either way. A GIF is made light or dark (`GIFOptions.theme`):
  as the window is when it's made, unless Settings › GIFs › Theme or the editor says another, and the app's
  screenshots go by that setting too. It's read when the theme colour is: as Stop & Save stops the recording, and in the
  editor as the GIF is saved or copied. The editor's choice is for the GIF at hand and is never kept. What a program
  asks for (`record`, `capture`, `screenshot`, the picture of `peaks`, MCP, Python) is dark unless it asks with `theme`
  (`ControlRequest.ThemeChoice`: light, dark, or window for what the app's own GIFs have), since programs read those
  pictures by their colours. It's the picture's theme, never the window's. A light GIF is the light window with nothing behind it: the plain
  sheet (`LightPicture.sheet`), the same colours, the same labels. Both take them from TinySAKit (`LightPicture`,
  `LabelColours`), so change a colour there and never in one of them. A dark GIF doesn't change with any of it, byte for
  byte. The editor's filmstrip is in the GIF's theme too: each tile is made in both from one frame, so a change of theme
  only shows the other (`Filmstrip.Tile`), and what's over light pictures has its own colours (`TrimStrip.Colours`).
  Anything that reads a saved GIF back by its colours reads both (`ThumbnailPicture.Pixels.readable`).
  `LightGIFTests` checks it.
- **No overflow menu in the toolbar.** As room runs out, `ToolbarFit` shortens Clear Peaks to Clear, then Max Decay to
  Decay, then the trace buttons to T1 to T4, then shortens the window's title to the app's name over its version
  (`TitleBar.compact`: what other programs do with the tinySA stays the subtitle), then joins the trace buttons into
  one Traces button, since each trace in sight matters more than the title, then narrows Last recording's picture, then shows Decay and Waterfall as icons, then Band, then Replay, then hides
  the title, then shows icons only for the rest, one button at a time (Reset, Clear, Record, Traces, Peaks). A
  button with its icon alone keeps its hover, press and tooltip. The title is the toolbar's first item, drawn by the
  app as wide as its words (`WindowTitleView`), since the title bar keeps its own title the same room however short
  its words: the window's own title stays hidden, and is kept for the Window menu, Mission Control and VoiceOver. The
  fit counts the title item's width at each step. A new toolbar item needs a shorter form for these steps. Last recording is a picture with no words: three times as wide as tall until the
  step before any button loses its words (`ToolbarFit.linkWide`), and in Liquid Glass smaller again from the step
  where its words GIF used to come (`ToolbarFit.linkShort`), since a segment is wider than those words were. Check a change
  with the width sweep (`TINYSA_SCREEN_SHOWCASE_TOOLBAR`) in both looks: it must say "All passed."
- **The same margin at the picture's left and right.** In the window, in every look, the picture has the same gap at both
  sides, 20 points at least (`PictureSides`, `ScreenView.sides`). With the side list shown, the right one goes up to the
  list's words, its own room before them counted (`PeakList.sideRoom`), and room to spare goes half to each side. What
  needs the picture's place takes it from `ScreenView.pictureRect`, and a window size worked out from the picture's adds
  `AppDelegate.besidePicture`. The window's narrowest counts the margins, so in the app's own look the picture is 440
  points wide in its 480, 450 to 453 beside the side list. Recordings, GIFs, screenshots and programs' pictures have no
  margin. `PictureSidesTests` checks it, and `BothLooksTests` in both looks.
- **Themes as pictures.** Settings › Appearance, Settings › GIFs and the editor show their themes as pictures
  (`ThemePicker`, `ThemeArtwork`), drawn off the main thread from a real frame and its hold (Resources/ThemeArt's
  `frame.png` and `hold.txt`) in the theme colour and the labels' colour. Appearance's are a strip of the window's top:
  its title bar, pictured by the showcase in each look and theme colour (`toolbar-<look>-<colour>.png`), over the
  picture as the window draws it. Change the toolbar, and make them again with `scripts/theme-art.sh` (with a folder
  of frames, the frame and hold too). The scenarios' themes area, which the toolbar's files select, makes them again
  from the build and fails where one no longer matches the shipped picture.
  The arrows move a picker's ring and Space or Return chooses, so moving past Liquid Glass never offers its restart.
- **Room for buttons.** The app's own look keeps every step to a narrower window than the look up to 1.7 did, and
  goes down to 480 points. Liquid Glass needs more room for the same step, since the system's segments are wider: its
  narrowest window is 676 points, 711 with Last recording, as thirteen of the system's 36-point segments don't fit in
  less. Compare a change's sweep with the one before it, in each look, and let no step come at a wider window but by a
  new button's own width.
- **Feedback.** Every button shows hover and press. An action with no visible result gives feedback, as a screenshot
  plays the system's screen capture sound and flashes the picture.
- **UI text.** Labels name things instead of describing them. Menus and buttons use Title Case, and Settings rows,
  tooltips and messages sentence case. Explanations go in tooltips or the README, never in a note under a control.
  Messages say what happened, then what to do. Avoid colons joining two clauses, semicolons, em dashes,
  personification and asides in parentheses. A choice may have a note naming where the Mac's own setting is, as Auto's
  theme has "(System Settings › Appearance)" after its name (`AppTheme.macSetting`).
- **Tooltips teach the tinySA.** A tooltip or preview with a shortcut gives the shortcut first, then what it does. A
  button that acts on the tinySA says in its tooltip where the same setting is in the tinySA's own menus, so using the
  app teaches the tinySA instead of hiding it.
- **Links and copying.** A link that shows is clickable, unless it's in a field being edited. Copying goes by what's in
  front: ⌘C copies what's selected, else a screenshot, and ⌥⌘C the recording.
- **Markers or peaks.** The tinySA's markers and the app's peaks never show at once.
- **Programs stay generic.** What the app does for programs that use the tinySA through it works for any program and
  names none.
- **GIFs inform by default.** What a GIF shows beside the analyzer's picture to inform is on by default, each with a
  switch of its own.
- **The README tells its story in pictures,** and every picture of the window shows peaks.
- **Peaks.** Peaks that read the same MHz and dBm, as the screen shows them, get one label, timed from when the signal
  began (`PeakHold.together`). A label's place (`LabelSolver`, by `PeakLabels`' rules) is worked out in this
  order:
  1. Whole: the time, MHz and dBm, wherever a whole label fits, even farther from its peak. A label that can grow back
     to whole only by moving moves.
  2. Near when there's room: of the spots where the whole label fits, the best in this order: right above it, or else
     higher with an arrow, shifted, beside or below, a longer arrow counting against a spot. With room above the
     picture, below comes after any spot above. A label further than two of its heights from its peak comes to the
     nearest spot within them where it fits whole, unless that spot is in another peak's near zone
     (`PeakLabels.nearZone`) while that peak's own label needs it. Far is right when nothing nearer fits.
  3. The crowd laid out again: a label with no whole spot, the others where they are, has the labels around it laid out
     again, a ring at a time, in the cheapest arrangement that keeps every label whole. A label moved for it goes back
     where it was wherever that's still clean.
  4. Arrows start at the middle of a side and never cross. They run clear of other labels, except, before the two
     steps below, a short way under a label's corner.
  5. Room above the picture: labels are the window's own drawing, so room for them is made above the analyzer's picture,
     never by changing the analyzer's settings. Empty space above the picture is used first, as spots higher with an
     arrow. When labels would otherwise be drawn smaller, far from their peaks, on the held line, or below their peaks
     where that's far, on the line or in a crowd, the window makes more room: the smallest of three fixed steps that
     spares the most, and only one whose room a label uses. The picture slides down first, then shrinks to fit as a
     window resize does, and the third step, where it shrinks the picture, is only for a label that would be drawn
     smaller. The room goes back in one move once it's gone unused for a minute. A GIF is as tall as the most room its
     own labels use in it.
  6. Only then smaller, and never less than the 3-digit frequency.

  Labels stay put while their spot stays clean, unless they can come nearer or grow whole, and a label is kept from
  going back onto a spot it left a moment ago (`PeakLabels.notBack`). No time limit ever changes a label's place or
  form: a label may come late, never go missing. No label covers the tinySA's own words on the graph (a measurement's
  readouts, the levels at its right edge: `PeakHold.words`), and labels keep a few pixels off the left panel. Replays of
  real recordings catch regressions in a placement change, with zero faults. A placement fix counts once it's seen on a
  live analyzer under heavy traffic. The labels' edges and arrows are in the theme colour (`ThemeColor`), a little
  translucent, unless Settings › Peaks › Label color says another (`PeakColor.accent`), and the circles for the side
  list's rows are always in it, around a peak's top or, with tinySA Markers, around the marker's point as the tinySA
  draws it (`MarkerSpots`). A recording keeps the colour of when it was made.
- **A light picture in the light look.** In the app's own look, while the window is light, the window shows the
  analyzer's picture in light colours: every colour, and the waterfall's own scale, is in `LightPicture`. The waterfall
  is clear at its quietest and solid from its blue on, so what's behind shows through it as through the graph.
  `ScreenParts` tells the waterfall, a menu's buttons, a keypad and a form from the graph. `WindowPicture` draws it off
  the main thread from its table, each colour worked out once. Menus, keypads and forms keep the analyzer's colours,
  their black words opaque. Words and traces stand at least 3 to 1 against the sheet, also over a nearly black page
  (`LightLookTests`). The dots on the Trace buttons and the held line take the same colours (`LightPicture.traces`,
  `LabelLook.line`). A program's picture comes out light whatever its PNG's layout. One with too many colours to be the
  analyzer's screen, such as a photo, keeps its own, and the labels on it are the dark ones (`ScreenView.staysDark`).
  Peaks, labels and recordings come from the analyzer's own picture, never from this one. Dark and Liquid Glass don't
  change with it, pixel for pixel.
- **Light labels in the light look.** In the app's own look, while the window is light, the labels and the Box are black
  words on white (`LabelLook`). Every value that differs is there, the sheet their edges are worked out against too, and
  the view gives the overlay the look before each drawing, so the next one after a change of theme has it, a wash or a
  fade going on from where it was. Only their colours differ: never a label's size, place or state. What's under a label
  shows through it a little: the white is at 60%, and edges and arrows at three quarters of the strength that gives each
  colour 3 to 1 against the light sheet. Words stand at least 4.5 to 1 on the background at every step of the wash, over
  anything and in every theme colour, and an edge or an arrow 2 to 1 against the sheet (`LabelLookTests`). Dark and
  Liquid Glass have the dark labels, and a GIF or a screenshot has those of its own appearance.
  `scripts/scenarios.sh label-states` pictures every state in three theme colours.
- **Every window is a `ThemedWindow`.** It gives the text being typed in it the theme colour's selection shade as a
  field takes the keyboard (`ThemeColor.themeSelection`). A window's field editor is never replaced: SwiftUI's text
  fields bring their own and crash on another. A text field in an alert is a `ThemedTextField`. The keyboard's
  focus ring, menus' highlights and an alert's default button have no colour a program can set, and stay the Mac's.
- **The held line.** It follows the held levels, as an analyzer's max hold does, unless Settings › Peaks › Line at peak
  minimum is on (`PeakHold.flatLine`, off by default, as up to 1.7). With it on, it's drawn no lower than 1 dB below the
  level a top must reach to be a peak, the rule's Minimum height over the held line's floor (`PeakHold.State.threshold`,
  `lineRows`, `flatRow`: whole rows rounded up, a row at least), so it's flat where nothing stands and every peak rises
  out of it. A top at the line is no peak, since a peak drawn on the line's own row would have a label with nothing
  under it. Its flat part is drawn faint (`PeakHold.flatOpacity`) and what rises above it at full strength (`risen`).
  That's the line's look alone, in the window, GIFs and screenshots: the peaks, the side list, `peaks` and MCP go by the
  held rows. A custom label goes only on a top at or above that level (`handPick`'s `underLine`), and lets go once its
  top falls under it (`handTops`), so no label points at something the line covers. Nothing cuts into the line: drawn
  from valley to valley around a labelled peak, it dived into the noise (1.8.0).
- **Under the tinySA's menu the hold carries on.** The menu covers the levels at the graph's right edge, which the
  labels' fingerprint goes by, so the hold tells whether the labels changed by what the menu leaves in sight
  (`Graph.sidePrint`). The hold is drawn up to the menu's edge (`PeakHold.menuEdge`, 80 pixels from the right on
  every model) and never over it, nothing moved. Don't hide or move labels for a menu.
- **Room for labels is the app's to make.** Labels never change the analyzer's settings. The window's empty space
  above the picture is theirs, as higher spots with an arrow. Room above is the normal place for a crowd: where more
  room would leave fewer labels smaller, below their peaks, far from them or on the held line (`LabelRoom.need`,
  `stepsWanted`: the layout laid out once more with each further step's room), the window takes the smallest step that
  spares the most, never one whose layout leaves the room it adds empty (three at most): its free room first, then a
  slide, then a shrink with a slide. It grows back in one move to the smallest step still in use once the rest has gone
  unused for a minute (`LabelRoom`). It takes only as much room as the labels need, never in anticipation. The third
  step, where it means scaling the picture down, is a last resort to a label drawn smaller (`LabelRoom.lastResort`):
  labels below their peaks, far from them or on the held line are no reason for it, and a GIF has its third row only
  where it spares a label that two rows would draw smaller (`GIF.render`). Settings ›
  Peaks › Allow label overflow (on by default) keeps labels on the picture when off, and Settings › GIFs has its own,
  which `record` and `capture` follow (`GIFOptions.labelsAbove`, `--no-label-overflow`). `LABELS_NO_ROOM` turns the
  room off for a replay or a comparison of layouts, whatever Settings say. A GIF's labels are laid out with the most room the window's
  labels took in it, two rows at most unless the third spares a label drawn smaller, and the GIF is as tall as the most
  of it they use in any picture, the same from the first to the last (`GIF.Rendered.unused`). The editor's preview and
  copied frame are laid out and cut the same way (`TrimModel.labelRoom`). `scripts/scenarios.sh gif-room` checks both on
  raw captures. A screenshot is as tall as the room the window's labels take then. A program's
  picture (`screenshot`, the picture of `peaks`) has the room its own labels want and use (`GIF.stillWithRoom`), never
  the window's, which may be hidden.
- **A replay draws the labels as they were.** The window notes how it drew each label (`LabelPlaces.drawn`: its box, its
  form, where its arrow points), and a replay draws them so again (`LabelPlaces.asDrawn`), asking for the room above the
  picture they need. A label leaving that's in the way of one goes at once. It lays them out only where they can't be
  drawn so: none noted while the window was hidden, a label of another size now, no room for them above the picture. A
  replay's labels are never noted as the window's, and the live screen's labels and room come back as they were.
  `scripts/scenarios.sh replay-labels` checks it on raw captures.
- **Settings never clear the hold.** Another Peak hold time or Number of peaks keeps what's held (`PeakHold.window`,
  `peakCount`). Only Clear Peaks, another span, another unit or the Peaks choice start it over.
- **A raised floor isn't held.** As the app connects, and just after the attenuation is set, the session marks its
  pictures (`Snapshot.floorMaySettle`, kept in recorded frames). Where a sweep's own floor comes down meanwhile, the
  hold lets go of the noise held at the floor before (`PeakHold.floorCame`) and keeps the signals, with their numbers
  and times. Without it, the app opened again right after quitting held AUTO's 30 dB sweep as its line. At any other
  time a floor that falls is a wideband signal gone, and is held. `scripts/scenarios.sh input` opens the app again on
  the stand-in.
- **A GIF lets go when the window did.** A level is let go a hold time after it was last reached. A hold begun
  from another's state, as a GIF's is from the window's (`PeakHold.seed`), goes by when the state says each level
  was last reached (`State.lastReached`, left out of `==`; the recorder's note of an unchanged state keeps the
  latest), not by when it first came in. Check a change there with `scripts/scenarios.sh --long rig`.
- **Traces.** Trace 1 belongs to tinySA Screen, whose peak hold reads it. Trace 2 is recommended in Max Decay, and
  Traces 3 and 4 are the user's. Reset and Settings › Recommended Setup set these, and the check at launch offers to.
- **Adaptive over fixed.** When one of the analyzer's AUTO features misbehaves, keep it automatic and calm it with a
  hold, instead of fixing a value that suits one set-up.
- **No tinySA connected.** The window shows a scene of how to connect one, only for "No tinySA found" and never for another
  note (`ConnectSceneRule`): not before a search found nothing, not over a replay or a program's picture, and gone with the
  first picture. Its sizes, places and times are in `ConnectSceneStory`, its colours and parts in `ConnectSceneArt`.
  Each part is drawn once into a layer and Core Animation moves it, so the app does no work while it plays, and it
  has no animation at all while the window can't be seen or with Reduce Motion on. Nothing is drawn behind it.
  Programs and commands get the session's words (`Status.notFound`).
- **The window shows the analyzer.** While a program uses the analyzer through tinySA Screen, the window keeps showing
  the analyzer's screen.
- **App Nap.** The session holds an activity with `.latencyCritical` while the port is open. Without it, macOS slows
  every thread 30 seconds after launch while the window can't be seen, as with the display asleep. Test throughput
  that way.
- **One move for a press in the title bar.** For a press in the title bar the window server moves the window by
  itself, and tells AppKit as the pointer first moves. Because the window's content runs under its title bar, AppKit
  also asks for a drag by hand at the press (`performDrag(with:)`, from its title bar's `mouseDown`) whenever the
  press lands on a view there, and on macOS 27 that second request leaves AppKit never told a move began. It then
  takes each step for the end of a move, and as the window comes to another screen puts it where it last was there:
  the window jumped away from the pointer. The main window is a `MainWindow`, which holds a drag asked for a press in
  the title bar, drops it once the window server has begun the move, and asks it at the pointer's second movement
  if it hasn't. Keep the main window that class, and never ask `performDrag` yourself for a press in the title
  bar's strip. A drag asked from the content (the picture's empty space, the side list's) goes straight on.
- **A double-click on the title bar zooms, in both looks.** A clear title bar handles a double-click only on its
  title or an item's view, and leaves its empty room to the content under it. In macOS 26's look the press comes
  through to the content, which does what the title bar would (`UnderTheBar`, `TitleBarDoubleClick`). In the app's
  own look the press stays with the toolbar's flexible space, so the title bar is told to handle it itself
  (`TitleBarDoubleClick.handledByTitleBar`, AppKit's own switch, which isn't public, so in the store edition the window
  answers it: `MainWindow.handlesTitleBarDoubleClick`). Keep both, and never both in one look: the window
  would zoom and go back. The title item (`WindowTitleView`) is the title bar's too: it lets the window move and
  passes its presses on, with no hover or press of its own.
- **Nothing hidden covers the picture.** Up to 1.6.3 the hidden peak list took the clicks along the window's right edge.
  The picture's cursor area stops 4 points short of the window's left, right and bottom edges, out of the resize band.

## Diagnosing

- The app logs to the subsystem `io.github.tolgabalci.tinysa-screen`, in the categories "live console", "clicks",
  "peak hold", "labels", "reference hold", "attenuation hold", "input", "markers", "setup", "window", "replay",
  "typing" and "mcp". "labels" says why a label moved further than its height, hid or showed again: what changed since
  the drawing before. In zsh, `log` is a builtin, so use `/usr/bin/log`:

  ```bash
  /usr/bin/log show --style compact --info --last 10m \
    --predicate 'subsystem == "io.github.tolgabalci.tinysa-screen" AND category == "clicks"'
  ```

- An error in "window" that says this macOS has no `titlebarHandlesDoubleClickWhenTransparent` means AppKit dropped
  the switch that isn't public (`TitleBarDoubleClick.handledByTitleBar`, checked before it's set). Nothing else
  breaks: in the app's own look a double-click on the title bar's free room stops zooming, and the title and the
  buttons' own double-clicks go on. The public way out is a view of the app's own in that room.
- A fault in "window" that begins "the window's drag was refused by macOS" means the pointer went on with the button
  down after `performDrag`, and half a second later the window was still where it was (`SystemDrag`). It's the Mac's state, not the app's: a
  bare AppKit window is refused too, and restarting the Mac cleared it. `performDrag` comes back at once from a drag
  that works too (macOS 27), so nothing can be judged as it returns.
- A window's move that AppKit was told of begins with `NSWindow.willMoveNotification` and reports once, at its end.
  One it wasn't told of sends every step through `-[NSWindow _setFrameAfterMove:]`, saves the window's frame at each
  (so `UserDefaults.didChangeNotification` comes ten times a second), and ends with AppKit's "Window move completed
  without beginning" in the log. AppKit says what it does to a window's frame as it changes screens, in its "Screen"
  category, once a build's own settings have `NSScreenLoggingEnabled` set to YES.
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
