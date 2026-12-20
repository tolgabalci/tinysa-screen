# The command line

tinySA Screen's app is also a command-line tool, for scripts, automated tests and AI agents. It records the analyzer's
screen as an animated GIF, saves the seconds the open app keeps, saves a screenshot, reads and sets the span, finds the
peaks, streams each sweep's levels, sends the analyzer's own console commands, and runs whole sessions for programs.

```bash
tinysa-screen record --seconds 30 --output ~/Desktop/band.gif
tinysa-screen record -s 20 --start 2.4G --stop 2.4835G -o wifi.gif
tinysa-screen record --until-stopped -o test.gif --speed 20
tinysa-screen capture --seconds 15 -o last15.gif
tinysa-screen screenshot -o screen.png
tinysa-screen sweep --start 902M --stop 928M
tinysa-screen peaks -s 10 --above -70 --json
tinysa-screen trace --sweeps 100 --csv > sweeps.csv
tinysa-screen send 'marker 1 off' sweeptime --keep-going
tinysa-screen session --hold --name survey -- ./survey.sh
tinysa-screen status
```

`tinysa-screen help` lists the commands, and `tinysa-screen help COMMAND` (or `COMMAND --help`) gives one's options
and examples. `tinysa-screen help json` sums up the session protocol.

## Setting it up

The tool is the app's own program, inside the app. Installed with Homebrew (`brew install --cask
tolgabalci/tap/tinysa-screen`), it's on your `PATH` already. Otherwise link it into a folder on your `PATH` once:

```bash
ln -s "/Applications/tinySA Screen.app/Contents/MacOS/tinysa-screen" /usr/local/bin/tinysa-screen
```

(Use `~/Applications/...` if the app is there, and `sudo` if `/usr/local/bin` isn't yours. A program can also run it by
its full path without the link.) For zsh's completions, add this to `~/.zshrc`, after
`autoload -Uz compinit && compinit`:

```bash
eval "$(tinysa-screen completions zsh)"
```

## Worth knowing first

- `capture` is tinySA Screen's: a GIF of the seconds the open app kept. It isn't the analyzer's own `capture` console
  command (the raw screen).
- `sweep` means the span: `tinysa-screen sweep` reads or sets the start and stop, as the analyzer's `sweep` command
  does. It doesn't run a sweep.
- `--actual` is `--scale 1`, the analyzer's own size; `--large` is `--scale 2`, twice it (as the editor and Settings
  name them; `--small` and `--sharp` still work).
- `send` takes several commands at once, and they go as one job: quicker than a `send` for each, and nothing else
  goes to the analyzer between them.
- Without a hold, another program's commands can come between two of yours (two `send`s, say). For steps that must
  follow one another, hold the analyzer: `--hold`, or a [session](SESSIONS.md) with a hold.
- `capture` needs the app. `--show`, `session` and `mcp` open it, without the focus. `record-start`, `record-stop` and
  `clear-peaks` need the app or a session (`send --stdin`), as the recording runs on after the command ends. The rest
  work with the app closed, the command line using the analyzer itself (see [Who does the work](#who-does-the-work)).
- `analyzer.gone`, and a failure saying the picture isn't coming, mean the picture stopped for any reason, not only
  USB: unplugged, lent to another program, in use, not answering, or a feeding program gone quiet (`reason` says
  which).
- Peaks read off the screen can lack their numbers while the screen's labels are read: the Mac's text recognition takes
  a while the first time in a new process (most of a minute after a macOS update).

## Commands

| Command | What it does |
| --- | --- |
| `record [--seconds N \| --until-stopped]` | Records the screen from now as an animated GIF: for N seconds, or until Control-C. A first Control-C stops and saves it, and so does the end of its input (Control-D, a pipe that closes) without `--start` and `--stop`. Through the open app a second quits at once, the app still saving the GIF and putting the span back; with the window closed a second saves it at once, without waiting for the screen's labels (its peaks may then lack their numbers), and a third quits. With `--start F --stop F` it sweeps that span while recording (it needs its seconds then), and puts the analyzer's span back after, a first Control-C too (an app before 1.6.0 doesn't read that stop: there the first quits, and the GIF is lost). `--keep-span` leaves the analyzer on the recording's span instead. With `--clean-start` it [starts clean](#starting-clean). |
| `record-start [--id ID]` | Starts a recording that runs until `record-stop` with its id: through the open app, or in a session. With `--clean-start` it [starts clean](#starting-clean). |
| `record-stop --id ID` | Stops it: the GIF saved, and every peak it held listed. |
| `clear-peaks [--id ID]` | Clears a recording's held peaks now: they're held afresh from here. In a session (`session -- COMMAND`, or the request `{"command":"clear-peaks"}`), without an id it clears all the session's. Outside a session it needs `--id`. |
| `capture [--seconds N]` | Saves the last N seconds the open app keeps (Settings › Recording › Instant replay memory), all of them without `--seconds`. N is 1 to 600. For when something has just happened. Needs the app open. |
| `screenshot` | Saves the screen as it is now, its peaks held over it (`--no-peaks`: without them), the tinySA set up as recommended first (`--no-reset`: as it is). |
| `sweep [--start F --stop F]` | Says the span the analyzer sweeps, or sets it (a tinySA Ultra). |
| `peaks [--seconds N]` | The highest peaks of the live trace held over N seconds (10), read from the screen. See [Peaks](#peaks). |
| `trace [--sweeps N \| --seconds S]` | Each sweep's levels (dBm, one a point) with when it began and ended, as a line each. See [Sweeps](#sweeps). |
| `send COMMAND...` | The analyzer's own console commands, as typed at its console: each one's reply and times. See [The analyzer's console](#the-analyzers-console). |
| `send --stdin` | A session for a program: requests on the standard input, replies and events as lines of JSON. See [docs/SESSIONS.md](SESSIONS.md). |
| `session [options] -- COMMAND` | Runs a script in a session, and everything it runs. See [Sessions](#sessions). |
| `purpose`, `on-end`, `picture`, `hold`, `mark` | Change the session they're run in. See [Sessions](#sessions). |
| `escape` | Closes a number keypad (its value left as it was), a menu, the SD card's file browser, the keyboard for a name (nothing renamed or saved) or the tinySA Ultra's Version screen on the analyzer. |
| `wait --picture [--timeout S]` | Waits until there's a picture of the analyzer's screen: 0 then, 3 when none came in time (30 s). |
| `console` | The analyzer's console in a terminal: type a command, read its reply, in a session of its own. |
| `status` | What tinySA Screen sees: whether the app is open and what it shows, the seconds kept, the tinySAs on USB, and a feeding or borrowing program. With `--json`, also the analyzer and its span, the programs using it and waiting, and the person at the window. |
| `close` | Closes the window a program's `--show` opened: never one the person opened or is using. While a recording, a GIF open in the editor or a program's session would be cut short, it fails with `busy`. Asked in a session (`session -- COMMAND`), the window closes when that session ends. |
| `version` | The version and build (the app's, when it's open) and the [features](#feature-names). With `--json`, also the command line's own as `cli`, the protocol, the requests and events, and the Python module's folder. |
| `mcp` | An MCP server for AI agents. See [For AI agents](#for-ai-agents). |
| `completions zsh` | A completion script for zsh. |
| `help [COMMAND \| json]` | The overview, a command's page, or the session protocol. |

Frequencies are written as `902M`, `2.4G`, `433.92MHz`, `100k` or `915000000` (hertz). `--seconds` is also `-s`, and
`--output` is `-o`; `record 30 -o band.gif` works too. Relative paths are relative to the current folder.
`--name NAME` is who's asking, as the window shows it. Without it, that's the program that ran the command: for a
script, its name rather than its interpreter's (`survey.py`, not `python3`).

### Where a file goes

- `--output FILE`: there. An existing file is replaced.
- No `--output`: the folder in the GIF editor's Save to (the Desktop until a GIF is saved somewhere else), named for
  the moment as the app names its own: `tinySA 2026-11-29 at 18.04.12.gif`, or `tinySA 2026-11-29 at 18.04.12 (2).gif`
  when that name is taken.
- `-o -`: the GIF or PNG goes to the standard output, and the reply to the standard error. For `record`, `capture` and
  `screenshot` (a `record-start`'s file is written at `record-stop`).

### Options for GIFs

The same choices as the app's editor. The strip under the screen shows each of its parts unless that part is turned off.

| Option | |
| --- | --- |
| `--scale 1\|2` | At the screen's own size (480 × 320 for a tinySA Ultra), or twice that, every pixel kept sharp, and taller for labels above the screen (`--label-overflow`). GIFs default to 2, screenshots to 1. `--actual` is `--scale 1`, `--large` is `--scale 2` (`--small` and `--sharp` still work). |
| `--speed N` | Plays N times faster than it happened (1 to 20). It says so on the GIF ("20×", left of the date). |
| `--fps N\|full` | A faster GIF's frames a second at most (1 to 10); `full`, or without it, every frame (every picture that came). |
| `--min-playing S` | Plays at least S seconds: slower than `--speed` if need be, never under 1×. |
| `--no-peaks` | No peaks over the screen. With them (the default), they're held and labelled as the window holds them (Settings › Peaks), and listed in the reply. Through the open app, a recording starts with the peaks the window holds (peak hold is on by default), so it can list peaks from before it began: `first` says when each came. In a session, `{"command":"clear-peaks"}` just before `record-start` starts it with none, and so does `--clean-start`. |
| `--peak-hold S` | Holds each level S seconds, so peaks fade. Without it a program's recording holds every peak until it's cleared. |
| `--min-height DB`, `--relative-height P` | Which peaks get labels in this GIF, as for [peaks](#peaks). Without them, Settings › Peaks'. |
| `--no-reset` | Leaves the tinySA's settings as they are. Without it, a recording (as screenshots, `peaks` and `trace`) first sets the tinySA up as recommended, only what differs (Settings › Recommended Setup; guide: [The tinySA's setup](GUIDE.md#the-tinysas-setup)), unless its session changed the analyzer's settings itself. Peaks and levels get Trace 1 live either way. |
| `--caption TEXT` | A line under the screen with these words. |
| `--caption-purpose` | A line under the screen saying the session's purpose, changing where it changed. |
| `--no-date`, `--no-time`, `--no-elapsed`, `--no-progress`, `--no-speed-label` | One part of the strip off: the date, the time, the elapsed time (0:10 / 2:30), the progress bar, the speed (20×). `--no-strip`: all of them, nothing under the screen. |
| `--label-overflow`, `--no-label-overflow` | Labels can go above the screen, the GIF taller for them, or the GIF stays the screen's height with its labels on it. Without either, as Settings › GIFs › Allow label overflow has it (on by default). `screenshot` and the picture of `peaks` take them too (since 1.8.1). The screen is always whole at the picture's bottom, so a program that wants its pixels where the tinySA has them asks for `--no-label-overflow`, or `--no-peaks` for the screen alone. |
| `--theme light\|dark\|window` | The GIF's theme, never the window's. `light`: dark words and traces on light grey, the labels and the strip too. `dark`, or without it: the tinySA's own colours on black, so a program can read the picture by them, whatever the window looks like. `window`: as the app's own GIFs are made now (Settings › GIFs › Theme, which matches the window unless you choose another), also while the app is closed. `screenshot` and the picture of `peaks` take it too. The reply's `theme` says `light` or `dark`. Since 1.8.1. |

### Light or dark

`--theme light` makes a GIF or a picture for a white page or a light slide. It's the picture's theme, and the window
keeps its own. A dry run says which theme you'd get without making anything:

```
tinysa-screen record -s 30 --theme light -o band.gif
tinysa-screen capture -s 60 --theme window -o last-minute.gif
tinysa-screen screenshot --theme light -o screen.png
tinysa-screen peaks -s 10 --theme light -o peaks.png
tinysa-screen screenshot --theme window -o screen.png --dry-run
```

In a request it's `theme`: `{"command":"screenshot","output":"/tmp/screen.png","theme":"light"}`, and the reply has
`"theme":"light"`. Another value is a `usage` failure, `theme: light, dark or window`. Ask for it only where `version`
lists the feature `picture-theme`.

### Starting clean

`--clean-start` starts a recording with nothing in it from before: nothing the tinySA's traces held, and none of the
peaks tinySA Screen held. It's for `record` and `record-start`, and `cleanStart` in a request. In this order:

1. It waits for a quiet spell on the live trace (Trace 1, each sweep's own levels): 2 seconds with no signal, a
   signal being a point 15 dB or more above the sweep's noise floor (its median level). `--quiet-for S` sets how long
   (0: no wait), `--quiet-below L` counts a point at or above L dBm as a signal instead, and `--quiet-wait S` how long
   it waits at most (60 s; 0: no wait) before it starts anyway. A band with a carrier that never stops, 15 dB or more
   above the floor, never goes quiet that way: give `--quiet-below` a level above the carrier, or `--quiet-for 0`. The
   spell is short on purpose, to wait out a transmitter that keeps on (a reader hopping through an inventory) rather
   than every lone burst, so a burst from a neighbour (a utility meter's, say) can still land in a recording's first
   seconds. A paused tinySA, or one waiting for its trigger, draws no sweep to wait on, so it starts at once.
2. It clears the tinySA's held traces at once, without waiting for Trace 2's decay to fade. It sends `calc 2` with
   Trace 2's own mode, which the tinySA takes as a clear, so no mode changes: Max Decay as recommended, and with
   `--no-reset` a Trace 2 in Max Hold stays in Max Hold. The tinySA has no clear for one trace, so every trace in a
   hold, a decay or an average starts over with it, Traces 3 and 4 too. A frozen trace keeps what it shows. With
   Trace 2 hidden, as recommended while peaks are kept for under a minute, and no other trace shown holding anything,
   nothing shows from before, and nothing is sent.
3. The recording begins once the first sweep the tinySA draws after that is drawn whole, and holds its peaks from there.
   That sweep is the GIF's first frame, and the reply's `t0` is the moment its drawing ended, so it isn't among the
   sweeps the recording counts ([Peaks](#peaks), below). The first sweep counted is the next one, measured as the
   recording begins. To have it read from the analyzer's levels, so `unread` can be 0, send the first `waitscan 1` and
   `data 2` together in one job at once after the reply. A read that comes more than about one sweep's measuring later
   gets a later sweep, and the first counted sweep goes unread.

```bash
tinysa-screen record -s 30 --clean-start -o run.gif
```

The reply says what it did: `tracesCleared` lists the traces shown that were cleared (`[2]`, or `[]` when none held
anything), `quiet` whether a quiet spell came, and `quietWaited` how long it waited for quiet, in seconds. Both are left
out when no sweep was read for a quiet spell. Time held back by others, below, isn't in `quietWaited`: a note says how
long it was. When the traces couldn't be cleared (a keypad open on the tinySA, another program feeding the pictures), it
records all the same, without `tracesCleared`, and a note says why. It needs a tinySA Ultra on USB. As it changes the
tinySA, it waits while another program holds the analyzer, or while the person at the window keeps it or records, as a
recording with a span of its own does. It checks again just before it clears, as the quiet spell can take a while:
another program's hold then fails it with `busy` (`--wait` waits for it instead), and the person keeping the tinySA or
recording makes it wait, then wait for a fresh quiet spell. Control-C while it waits stops it there, with nothing
cleared and nothing recorded.

## Peaks

`peaks` holds the live trace's peaks from the screen for N seconds (10 by default, at most 600) as the app's
[peak hold](GUIDE.md#peak-hold) does. Over USB it first sets the tinySA up as recommended (`--no-reset`: as it is,
Trace 1 still made live). On fed pictures it asks the analyzer nothing. Up to
`--count` peaks (5; at most 20), each at least 6 dB above its valleys and the noise floor and, next to strong signals, a
third of the way up to them (Settings › Peaks' Minimum height and Relative height; `--min-height` and
`--relative-height` for one command). Their frequencies and levels come
from the screen's labels, read by the Mac's text recognition. That's at once as a rule, but the first time after a
macOS update it prepares itself for tinySA Screen first, which takes most of a minute. `peaks` waits up to 90 s for it,
and its notes say when it took longer. With the window closed, the analyzer is asked its span and scale once instead.
On fed pictures, with the window closed, labels read before, by the app or an earlier command, are known at once.
Labels not seen before start the text recognition afresh in each command: `--show` opens the window first (without the
focus), and through it the text recognition is ready.

| Option | |
| --- | --- |
| `--above L` | Only the peaks at or above L dBm. Is the band quiet? `peaks -s 10 --above -70 --json`, and no peaks. Not with `--follow`, which refuses it. |
| `--until-above L [--timeout S]` | Follows the peaks until one is at or above L dBm: that one, and exit 0. None within S seconds (60): exit 3, `[timeout]`. |
| `--start F --stop F` | Only the peaks from F to F, alone or with `--above` or `--until-above` (the span stays as it is). Not with `--follow`, which refuses them. |
| `-o FILE.png [--scale 2]` | Also saves a PNG of the screen with the peaks labelled, held over the same seconds, at the screen's own size or twice it. Not with `--follow` or `--until-above`. It labels the peaks the reply lists: with `--above`, or `--start` and `--stop`, only those. The result says where it was saved, and its size (`file`, `width`, `height`, `bytes`). |
| `--min-height DB` | Only peaks at least DB over the noise floor (the held trace's middle level) and over the dips beside them, 1 to 40. Without it, Settings › Peaks › Minimum height (6 dB unless changed). `peaks`, `trace --peaks`, recordings, `capture` and `screenshot` take it. |
| `--relative-height P` | Only peaks at least P% of the way from the noise floor up to the strong peaks (the average of the highest three quarters of the 20 highest), 0 to 90, 0 for none. Without it, Settings › Peaks › Relative height (33% unless changed). Taken where `--min-height` is. |
| `--follow [--events]` | The peaks as they change, a line each time, until Control-C (or `--seconds`). With `--events`: a line each time a peak appears, rises or leaves. Until the screen's labels are first read, its lines say so (or that they can't be read), without peaks. It shows every peak, so `--above`, `--start` and `--stop` with it are usage errors: `--until-above` waits for a peak at a level or in a range. Without `--count`, as many peaks as Settings › Peaks › Number of peaks (15 unless changed). |

**How long a peak was seen.** A `peaks` reply from the screen gives each peak `firstSeen` and `lastSeen`, when its
signal was first and last seen in the live sweeps over the seconds asked (ISO 8601, to the millisecond),
`durationSeconds`, the time between them to a tenth of a second, and `sweeps`, how many sweeps saw it. A sweep sees it
when one of the live trace's own tops, standing the Minimum height, is within 2% of the graph's width of the peak. A gap
of up to two sweeps counts as seen, and of the signal's runs, the longest counts. One sweep gives 0, as anything
shorter than a sweep can't be told apart. The times are when the tinySA drew each sweep, about 0.75 s apart on a
902–928 MHz span. A peak never seen live has none of them, and replies from the levels (`from` `"data"`), followed
peaks and recordings don't give them.

**How a held peak is judged.** A recording's reply lists every peak it held, each with:
- `number`, as the window shows it;
- `level`, its highest, and `at`, when that came;
- `first` and `last`, when it came into the hold and was last in it;
- `held`, whether it still was at the end;
- `why`, when it wasn't: `"cleared"` (by `clear-peaks`), or `"no longer a peak"`. The second means the rules no longer
  found it one. The held noise or a neighbour rose round a borderline one, stronger peaks raised the bar past it
  (Relative height), or, with a hold period, its level faded.
- `segment`, the clears before it, and `since`, when its segment began;
- `key`, its own name, the same in every event about it and in the list at the end;
- `byHand`, `true` for a peak labelled by hand in the window (a ⌘-click on it), carried into the recording; left out
  otherwise.

`from` says where the levels came from: `"screen"` (read from the picture), or `"data"`, the analyzer's own levels. A
recording's peaks come from the levels when each sweep it shows (each sweep whose drawing ended after it began and by
its end, the one being drawn as it began among them) had its `data 2` read, by its session or another (a session reading
`waitscan 1` and `data 2` in a loop), and so do `peaks`' over its seconds: their frequencies are exact to a sweep point
and their levels to a hundredth of a dB, and the GIF's labels are still the screen's. A sweep counts as read once its
levels reached the recording: one whose read is still on its way as the recording ends (its reply lost and sent again,
say) is waited for 2 s at most, then counted unread, its levels left out if they come later. A recording of hours counts
every sweep it shows. A sweep whose drawing ended up to 0.1 s before the recording began can still show in its GIF
without being counted, read or unread, its levels left out of a `"data"` list. A clean start's first frame is always
such a sweep ([Starting clean](#starting-clean)). When sweeps were read but not each one, `unread` says how many it
shows that weren't, and its peaks are the screen's (a note says so too); with each one read, `unread` is 0.
`trace --peaks` gives them from the levels too. `clears` lists when the peaks were cleared, and `resolution` how finely
they resolve frequencies and levels (a column and a row of the graph; with `"data"`, a sweep point and 0.01 dB).

## Sweeps

`trace` reads every sweep's levels as it's drawn:

```bash
tinysa-screen trace --sweeps 10 --csv > sweeps.csv
tinysa-screen trace --peaks --json
```

The CSV has a line a sweep: its number, t0, t1, then the levels. With `--peaks`, each sweep comes with the peaks held
from its levels, judged as the screen's are (`--count`, `--min-height`, `--relative-height`).

With the window open the analyzer sweeps on, and every sweep shows in the window. When the Mac falls behind the
analyzer's drawing, a sweep's read would cut the next sweep, and the analyzer keeps only its latest sweep's levels, so
that sweep's levels come from its own picture instead: `"source": "screen"` in its JSON line, "(from the screen)" in
the words, one level a point from the graph's pixel columns, coarser than `data 2`'s. `unread` counts those so far,
and `sweeps.ended` says how many there were. `missed` counts any sweep whose picture was gone too, so it went by
unread. `--trace 0|1|2` chooses the analyzer's array: `data 2` (the default) is the live trace, `data 1` Trace 2,
the green one (Max Decay as recommended, read whether it's shown or hidden), `data 0` Trace 4. While the app's Peaks
shows tinySA Markers, Trace 2 holds their peaks in Max Hold, each level kept the Peak hold time after the live trace
last reached it, so `data 1` reads that, and Max Decay is on Trace 3, which no `data` reads. While a program has a
session open, tinySA Screen doesn't lower Trace 2's levels, so they only rise until it ends.

## The analyzer's console

`send` passes the analyzer's own commands on, in order, each one's reply with when it went (`t0`) and was done (`t1`),
the Mac's time to the millisecond. Quote each command with its arguments: `send 'marker 1 on' sweep`.
- It stops at the first command refused. `--keep-going` sends every one, each refusal on its own reply.
- A setting read back with the command alone (`rbw`, `sweeptime`) gives its `value` without the usage line.
- A value the analyzer can't take (`rbw 9999`) gets the command's usage back, and that's `refused`. So is the usage
  alone (`data` without a trace's number). `rbw ?` asks for the usage, and gets it as a reply.
- The replies to `data`, `frequencies` and `scan` list their numbers too, in order (`values`; for `scan`, `columns`
  says how many a line has).
- A few commands are never passed on: those that would break tinySA Screen's own use of the console (`refresh`,
  `capture`, `scanraw`), and those that would reset the analyzer, put it out of reach or erase its settings (`reset`,
  `dfu`, `clearconfig`, `touchcal`, `touchtest`). Nor is an empty line, one with control characters, or one over 200
  characters.
- `touch X Y` and `release X Y` tap the analyzer's screen at X, Y. Send a touch and its release in one `send`, as in
  `send 'touch 240 160' 'release 240 160'`, and a drag's touches with them. The release goes 0.4 s after its touch at
  least, as a click in the window does, since the analyzer looks for a touch only now and then. A touch that a `send`
  leaves down is released as the `send` ends, so `send 'touch 240 160'` alone is a tap too. While a touch is down the
  analyzer doesn't sweep, and a release sent on its own could wait, or be refused while another program holds the
  tinySA. The Version screen (CONFIG › VERSION) closes only on a touch it sees still down.
- `text VALUE` sets the value of the number keypad open on the analyzer and closes it, as the keypad's own unit key
  would: `send 'text 915M'` with FREQUENCY › CENTER's keypad open sets the center to 915 MHz, `text -30` on REF
  LEVEL's sets -30 dBm. Firmware v1.4-109 and later take it while a keypad is open. Send it only then: with no keypad
  open the firmware sets the last keypad's value all the same, and the next keypad anyone opens closes at once, unset.

With the window open, commands go between the live screen's sweeps:
- Reads (`data`, `frequencies`, `status`, `vbat`) go over the live screen, the analyzer sweeping on. Those the analyzer
  answers between sweeps are sent as a sweep's drawing begins, so none cuts a sweep short.
- A command that sets something goes the paused way, the live screen off around it.

[SESSIONS.md](SESSIONS.md#reading-sweeps) has the details, and how a `waitscan` can leave the analyzer paused.

## Sessions

A session is how a program uses the analyzer through tinySA Screen for as long as it needs: its name and purpose in the
window, a hold that keeps other programs out, events, and its clean-up at the end. [SESSIONS.md](SESSIONS.md) has
the whole protocol. From the command line:

- `send --stdin [--hold] [--name N] [--purpose P] [--wait S] [--show [--close-after]]`: a session on the standard input
  and output, a request a line. That's the way in for programs in any language; Python's `Session` drives it.
- `session [--hold] [--name N] [--purpose P] [--wait S] [--close-after] -- COMMAND ARGS...`: runs a script in a
  session. The window is opened first if it's closed. The script runs with `TINYSA_SCREEN_SESSION` set, so its own
  `tinysa-screen` calls are the session's: its hold lets them in. SIGTERM and SIGHUP are passed on. When the script ends
  the session ends (its recordings saved, its end commands sent), and the exit status is the script's.
- In a session (`session -- COMMAND`), these change it, and outside one they're usage errors:

| Command | |
| --- | --- |
| `purpose TEXT` | What it's doing now, in the window beside its name (and in a GIF's strip with `--caption-purpose`). |
| `on-end [COMMAND...]` | Console commands sent as the session ends, while it still holds the analyzer, however it ends. None: none sent. |
| `picture --quiet [--sweeps N] [--every S]` | Turns the live screen off for its hold: a picture after each sweep it runs (or each N), and no pause around each command. `--every S` adds one each S seconds, which breaks off the sweep under way while the analyzer sweeps. `picture --live` turns it on again. It ends with the hold. |
| `hold [--release] [--wait S]` | Takes the analyzer for the session, waiting up to S seconds for it; `--release` lets go, the session going on. |
| `mark TEXT` | Notes the moment in the session's recordings running now: `record-stop`'s reply lists the marks, and the GIF's comment has them. |

- `console [--hold]` gives a person the same at a terminal: type a console command, read its reply.

## Who does the work

- **The app is open:** the command asks it, through its [control socket](#the-control-socket). The app works from the
  picture it shows, whether that comes from the analyzer over USB or from a program feeding pictures. The window says
  who is recording or using the analyzer, so nothing it does is hidden from whoever watches the window, in a call say.
  The person at the window comes first: **Keep the tinySA to Myself** makes programs' changes wait, and **Take the
  tinySA Back…** asks a session to let go.
- **The app isn't open:** the command does it alone, without a window, sharing the analyzer as the app would. It shows
  a feeding program's pictures rather than taking the analyzer from it, lets go of the analyzer when another program
  [borrows](INTEGRATION.md#borrowing) it, and turns the analyzer's live screen off when it's done (on Control-C
  too). `capture` needs the app: only the open app keeps seconds.
- `--show` opens the window first, without taking the focus, so the request goes through it. With `--close-after` (in
  a session), the window closes again as the session ends, if this one opened it.

A recording or screenshot starts only from a live picture. When the picture isn't coming (no tinySA on USB, another
program has it, a feeding program has gone quiet), the command waits up to 15 seconds for it, then fails with the reason
the window would show. It never records an old picture as if it were live. If the picture stops while recording, the
GIF holds the last screen, and the reply's `notes` say when the picture stopped, why, and when it came back. That goes
for `record`, for a recording begun with `record-start`, and for the seconds `capture` saves. A recording running as
the screen's size changes (another analyzer) ends there, its frames kept, and its notes say so.

## Waiting, failing, and trying again

While another program holds the analyzer, a request that would change it fails at once with `busy`. While the person
at the window keeps it (Keep the tinySA to Myself) or records, the request waits until they let go or stop. With
`--wait S` it waits up to S seconds for either, then fails with `busy` or `held`. Requests that wait go on in the
order they came. Requests that only look (`status`, `peaks`, `screenshot`) never wait.

A failure says what kind it is with a code, on the standard error as `tinysa-screen: [busy] …`, or in the JSON as
`code` (with `retry: true` when trying again later can work, and `field` when the request was wrong):

| Code | Exit | What it means |
| --- | --- | --- |
| `usage` | 2 | The request itself is wrong: an unknown command or option, a missing value. |
| `unavailable` | 1 | No analyzer to ask: none on USB, switched off, lent to another program, or a feeding program has it and doesn't lend it. |
| `busy` | 3 | Another program holds the analyzer (its name in the error). |
| `held` | 3 | The person at the window keeps the analyzer, or records with it. |
| `keypad` | 3 | A keypad is open on the analyzer: it refuses until the keypad closes (`escape`). Or its screen shows no graph (its Version screen): `escape` or a touch closes that. |
| `timeout` | 3 | No answer in time. |
| `refused` | 1 | The analyzer refused the command, or tinySA Screen doesn't pass it on. |
| `unanswered` | 1 | The open app didn't answer: tinySA Screen itself, not the analyzer. |
| `unsupported` | 1 | What this analyzer can't do (a span on an original tinySA). |
| `cancelled` | 1 | Given up: the asking program went away or was stopped, or the session ended meanwhile. |
| `failed` | 1 | Anything else: the analyzer stopped answering, a file couldn't be written. |

Exit status: 0 done, 1 failed, 2 usage error, 3 try again later. A `trace` that fails before its first sweep exits by
its failure's code, with the app open or the window closed, and one that stops on a problem after some sweeps exits 1.
`peaks --follow` exits by its failure's code, whether its first line failed or a later one did, and 0 once stopped
with Control-C or its seconds are over.
`--dry-run` checks a request and shows it as it would go, sending nothing.

## Events

In a session, and with `peaks --follow` or `trace`, lines also come of the app's own accord: events, each with its
name (`event`), a number (`seq`) and a time (`t`). [SESSIONS.md](SESSIONS.md#events) says what each carries.

| Event | |
| --- | --- |
| `hold.wanted`, `hold.ended`, `hold.granted` | The window (or a program) asks for the analyzer back; the person took it back; your hold was taken. |
| `request.waiting` | A request of yours waits its turn, and what for. |
| `person.keeps`, `person.released`, `person.recording`, `person.recording-ended` | The person at the window kept the analyzer or let go, started or stopped recording. |
| `analyzer.gone`, `analyzer.back` | The picture stopped (`reason`: `usb`, `lent`, `in-use`, `not-answering`, `feeder-quiet`, `other`), or is back. |
| `peak.appeared`, `peak.rose`, `peak.left`, `peaks.changed`, `peaks.ended` | Peaks followed: each as it appears, rises or leaves, or the list as it changes, and the end. |
| `sweep`, `sweeps.ended` | A `trace`'s sweeps, and its end (with `code` and `note` when it failed). Outside a session, a `trace` that fails before its first sweep ends with a failure instead. |
| `sweeps.dropped` | Sweeps a session's program didn't take in time (ten minutes' worth waiting): the oldest dropped, how many in `dropped`. |
| `session.closed` | A session's last line: how it ended (`reason`), the files it saved, the end commands it sent. |

## The result

Without `--json`, a line or a few for people:

```
Saved /Users/me/Desktop/band.gif: 30.0 s of tinySA ULTRA+ ZS406 · v1.4-333, 39 frames, 960 × 672, 1.3 MB
```

With `--json`, one line of JSON, the same as the control socket's reply:

```json
{"bytes":1258291,"end":"2026-11-29T10:15:32.104-05:00","file":"/Users/me/Desktop/band.gif","frames":39,"framesLetGo":0,"height":672,"images":70,"ok":true,"peaks":[…],"playing":30,"seconds":30,"source":"tinySA ULTRA+ ZS406 · v1.4-333","speed":1,"start":"2026-11-29T10:15:02.104-05:00","t":1795965332.104,"t0":1795965302.104,"t1":1795965332.104,"type":"reply","width":960}
```

| Field | |
| --- | --- |
| `ok` | `true` when done; otherwise `error` says why, with its `code`. |
| `t` | When the line was sent; `t0` and `t1`, when the work began and ended (a recording's first and last moments, a screenshot's picture, a command's send and reply): seconds since 1970, to the ms, by the Mac's clock. |
| `file`, `bytes`, `width`, `height` | The file written. |
| `seconds`, `start`, `end` | How long the GIF runs, and the moments it starts and ends (ISO 8601, the Mac's time zone). |
| `playing`, `speed` | How long it plays, at what speed. |
| `frames`, `images` | Frames of the screen in the GIF (one a picture), and images in the file (frames, and the time ticking on). |
| `source` | Where the picture came from: the analyzer and its firmware, or the feeding program. |
| `notes` | What a viewer should know: the span it swept, where it stopped, and the picture stopping and coming back, with times. |
| `setUp` | What was set up first, as recommended ("Trace 2: Max Decay", "Trace 2: Max Decay, Hidden", "Waterfall: Small"): given when something was. |
| `tracesCleared`, `quiet`, `quietWaited` | For a recording that [started clean](#starting-clean): the traces shown that were cleared, whether a quiet spell came first, and how long it waited, in seconds. |
| `peaks`, `from`, `clears`, `holdSeconds`, `resolution`, `unread` | The peaks it held, and how ([Peaks](#peaks)). |
| `framesLetGo` | Pictures a recording or `capture` let go over its seconds, the Mac far behind (40 waiting to be stored): its GIF skips them. 0 when none. |
| `labels` | How the screen's labels read, which give the peaks' frequencies and levels: `"read"`, `"reading"` (the Mac's text recognition still at them) or `"unreadable"` (a menu over them, say). Until they're read there's no `peaks` from the screen at all: the peaks are unknown, which isn't the same as none (`"peaks": []`). Peaks from the analyzer's own levels (`"from": "data"`) need no labels: a recording's are given while its `labels` are still `"reading"`. |
| `marks` | A recording's marks: when (`t`) and what (`text`). |
| `sweep`, `previousSweep` | The span now, and before a change: `{"start": 902000000, "stop": 928000000, "points": 450}` (hertz). `points` is there when the analyzer said the span, not when it was read from the screen's labels (fed pictures, `peaks` from the screen). |
| `replies` | For `send`: each command, its reply, `value` for a setting read back, `values` for `data`, `frequencies` and `scan`, and its `t0` and `t1`. |
| `id` | The recording's id, from `record-start` and `record-stop`. |
| `opened` | `true` when `--show` opened the window for this command, so a `close` after it can close it. |
| `closed` | For `close`: whether the window closed. |

`status --json` answers with `app` (whether the app answered), `version`, `build` and `protocol`, `analyzers` (the
tinySAs on USB, then any NanoVNA) and `devices` (the same, as text), `analyzer` (its `model`, `firmware` and `port`,
and `paused`: whether a program left it paused) and `span` (its span as last known), `sessions` and `holder` (the
programs using it, and the one holding it), `waiting` (requests waiting for it, and what for), `personKeeps` and
`personRecording` (the person at the window), `feeder` and `borrower`, and from the open app `source`, `picture`,
`usb`, `note` (why there's no picture), `labels` (with the window's peak hold on: `"read"`, or `"reading"` while it
reads the screen's labels), `keptSeconds`, `availableSeconds`, `recordings` and `editing` (recordings stopped and open
in the editor, not saved yet: quitting the app saves them as the editor shows them), and while the app holds the
reference level up for a strong signal (Settings › Recommended Setup › Ref level hold), `referenceHeld` (its dBm) and
`referenceAutoAt` (when AUTO goes back on if no strong signal comes and no recording runs, in seconds since 1970),
while the attenuation hold keeps an attenuation by hand (Settings › Recommended Setup › Attenuation hold),
`attenuationHeld` (its dB), and while the window warns of the tinySA's input, `inputWarning`: `near` (near its
compression point), `compressing` or `overLimit` (over its input limit), as [the guide](GUIDE.md#the-tinysas-input)
says. From the open app it also has `rbw` (the resolution bandwidth in use, in hertz, AUTO's choice too), `sweepTime`
(a sweep's time, in seconds) and `externalGain` (the tinySA's External gain in dB, −20 for a 20 dB pad on its input),
each where it's known. They're what the app last read of the tinySA's set-up, so asking costs no sweep.

`version --json` answers with `version` and `build` (the app's when it's open), `cli` (the command line's own),
`protocol`, `commands`, `events`, `features` and `python`. When the open app is another copy than the command line
(an update installed while the app ran), any command says so on the standard error, once: quit and reopen tinySA
Screen.

## For AI agents

`tinysa-screen mcp` is an [MCP](https://modelcontextprotocol.io) server: tools an AI agent calls, each going through
the app (opened without the focus when needed). The person at the window comes first, as with any program.
[MCP.md](MCP.md) has its tools, options and rules. To add it to Claude Code, for every folder (`-s user`), and to
Codex:

```bash
claude mcp add tinysa-screen -s user -- tinysa-screen mcp
codex mcp add tinysa-screen -- "$(command -v tinysa-screen)" mcp
```

The steps for Claude Desktop and the ChatGPT desktop app are in [MCP.md](MCP.md#adding-it).

- **Tools:** `status`, `screenshot`, `get_span` and `set_span`, `peaks`, `record`, `record_start` and `record_stop`,
  `capture_last`, `clear_peaks`, `set_purpose`, `mark`, `escape` and `read_sweeps`. With `--allow-send`, `send` takes
  console commands from a list of safe ones; with `--allow-hold`, `hold` holds the analyzer, let go after 10 minutes
  without a tool call or once the person asks for it back. `--read-only` leaves out `set_span`, `escape`, `send` and
  `hold`. Screenshots, peaks, sweeps and recordings still apply the Recommended Setup first unless the agent passes
  `reset: false`.
- **Files** go to its own folder, `--save-to DIR` (`~/Pictures/tinySA Screen MCP`), each with a new name.
- **One session** per server, named after the client, ended when the client goes.

The command line suits a shell agent as well: one command per action, a result to read, a non-zero exit status with
the reason, and `--dry-run` to check a request first. Things worth knowing:
- A recording takes as long as asked: `record -s 120` returns after two minutes, once the GIF is made. On the span as
  it is, the end of its input stops it early (Control-D, a pipe that closes), so a program that gives it no input runs
  it with `< /dev/null`.
- To record a given band, give it: `record -s 20 --start 902M --stop 928M`. The span is set, a whole sweep of it is
  drawn before the recording begins, and the analyzer's own span is put back afterwards (the notes say whether it
  was).
- `capture` is the one to use after the fact: with the app open, it has the last 5 minutes (by default) at any moment.
- `peaks` answers "what's on the band?" in numbers, without a picture. Its levels and frequencies are read from the
  screen, so they're as fine as its pixels (`resolution`), unless a program reads every sweep meanwhile (`from:
  data`). For exact levels, read them: `trace`, or `data 2` in a session.

## Feature names

`version --json` lists what this copy of tinySA Screen can do, as `features`: names that stay the same from version to
version, so a program looks for the one it needs rather than a version number. What each one promises:

| Name | What a program can count on |
| --- | --- |
| `status` | `status`: what tinySA Screen sees (its window, the analyzer, the span, who holds it) |
| `sweep` | `sweep`: the span read, or set |
| `peaks` | `peaks`: the highest peaks held over some seconds |
| `screenshot` | `screenshot`: a PNG of the analyzer's screen |
| `screenshot-bare` | a screenshot of the screen alone, pixel for pixel (`--scale 1 --no-peaks`) |
| `record` | `record`: a GIF of the screen for some seconds |
| `capture` | `capture`: a GIF of the seconds the open app kept |
| `send` | `send`: the analyzer's console commands, each with its reply |
| `send-stdin` | `send --stdin`: a session on the command line's input and output |
| `escape` | `escape`: a keypad, a menu, the file browser, the name keyboard or the Version screen on the analyzer closed |
| `picture` | `picture`: pictures while there's no live screen, after so many sweeps or seconds |
| `version` | `version`: the versions, the protocol, the requests, the events and these names |
| `error-codes` | a failure always has its `code` in a word (`busy`, `held`, `keypad`…), and the command line's exit status follows it |
| `command-times` | each console command's reply has `t0` and `t1`: when it went to the analyzer and when its prompt came back |
| `session` | sessions: a first line, replies by `ref`, events, the program named in the window |
| `hold` | holds: a session keeps other programs from changing the analyzer |
| `purpose` | `purpose`: what a session is doing, shown in the window |
| `on-end` | `on-end`: commands sent to the analyzer as the session ends, however it ends |
| `events` | a session's events, numbered (`seq`) and dated (`t`) |
| `wait` | `wait --picture`: waits until there's a picture of the analyzer's screen |
| `show` | `--show`: the window opened for the program, without the focus |
| `close` | `close`: the window a program's `--show` opened closed again, never one the person uses |
| `record-start` | `record-start` and `record-stop`: a recording until it's stopped |
| `record-peaks` | a recording's reply lists each peak it held |
| `screenshot-peaks` | a screenshot with tinySA Screen's peaks over it, held as the window holds them |
| `screenshot-label-overflow` | `screenshot` and the picture of `peaks` are taller where their labels need room above the screen, and take `labelOverflow` (false: the screen's height) |
| `picture-theme` | GIFs, `screenshot` and the picture of `peaks` take `theme` (`light`, `dark` or `window`), and their replies say the `theme` used |
| `speed` | GIFs played faster than they happened (`speed`), the speed shown under the screen |
| `caption-purpose` | a GIF's caption follows the session's purpose as it changes |
| `long-recordings` | recordings with no time limit, written as they're made, never all in memory |
| `strip-options` | the parts of the strip under a GIF's screen turned off one at a time (`--no-date` and the rest) |
| `peaks-follow` | `peaks --follow`: the peaks as they change, as events |
| `peak-events` | `peak.appeared`, `peak.rose` and `peak.left`, each peak by its key |
| `clear-peaks` | `clear-peaks`: a session's held peaks start over |
| `peak-hold` | how long a peak stays held (`peakHold`, in seconds; 0 until cleared) |
| `hold-request` | `hold` as a request of its own during a session: the analyzer taken, or let go |
| `session-end` | the end as a handshake: `end`, then `session.closed` with what was saved and sent |
| `keep-alive` | a space on a request's connection each 10 s while it's worked on |
| `request-waiting` | `request.waiting`: what a request waits for (the person, a holder, a recording) |
| `strict-requests` | a field no request has, or one a command doesn't take, refused (`usage`) and named |
| `beside-console` | requests that don't use the console (recordings, peaks) run beside console work, given a `ref`; a screenshot takes its picture in order and waits for its labels beside it |
| `keep-going` | `send` with `keepGoing`: on past a refused command, each refusal on its own reply |
| `setting-values` | a setting read back (`rbw` alone, say) gives its `value`, the usage line left out |
| `quiet-access` | `picture` with `live: false`: the live screen off for a holder, with a picture each sweep |
| `peak-keys` | a peak's `key` stays the same while it's held, in events and in lists |
| `person-events` | `person.keeps`, `person.released`, `person.recording`: what the person at the window does |
| `trace` | `trace`: each sweep's levels as a stream, timed, with the sweeps that went by unread (`missed`) |
| `data-peaks` | peaks from the levels themselves (`"from": "data"`) when each sweep's `data 2` is read |
| `live-whole-reads` | reads over the live screen that cut no sweep, each a whole sweep |
| `session-requests` | a session's own connection takes its requests |
| `session-wrapper` | `session -- COMMAND`: a session for a script and what it runs |
| `mark` | `mark`: a moment noted in a session's recordings |
| `live-reads-unechoed` | a read over the live screen takes its reply without the echo the analyzer drops while it draws, and the first read after the live screen comes back (after a screenshot, say) is of a new whole sweep |
| `send-values` | `send`'s replies to `data`, `frequencies` and `scan` list their numbers (`values`; `columns` for `scan`) |
| `sweeps-dropped` | sweeps a session's program doesn't take in time are dropped only past ten minutes' worth, and said (`sweeps.dropped`) |
| `record-stop-line` | a `record` stops early when the line `stop` comes on its connection: its GIF saved, its span put back, its reply saying where it stopped |
| `first-sweep-read` | after a hold with the live screen off, the first read over the live screen reads the first sweep after the `menu 1` that resumed the analyzer, also when asked while that sweep is drawn |
| `data-peaks-exact` | a recording's and `peaks`' peaks come from the reads only when each sweep they show was read; `unread` says how many weren't |
| `frames-let-go` | a recording's and `capture`'s replies count the pictures let go over their seconds (`framesLetGo`), the Mac far behind |
| `no-app-nap` | while the app holds the analyzer, the Mac doesn't slow it down when its window can't be seen (behind others, the display asleep, the screen locked) |
| `setup` | screenshots, recordings, `peaks` and `trace` set the tinySA up as recommended first, only what differs (`reset` false: as it is, but Trace 1 live for peaks and levels; not in a session that changed the settings itself; in a session, from what tinySA Screen knows, nothing read and the waterfall not pressed), their reply's `setUp` saying what was set |
| `unread-exact` | a recording's and `peaks`' `unread` and `from` hold through a Mac held up in the middle of a drawing, a read lost or answered with what isn't levels and sent again, a measuring the analyzer makes faster without a program's setting (once learned, from a few sweeps the Mac reads under 16 KB behind), a keypad or menu over the graph as the live screen starts, a recording started while a sweep is drawn, and a recording of hours: a sweep counts as read only once its levels reached the recording |
| `peaks-range` | `peaks` takes `start` and `stop`, in hertz: only the peaks from one to the other, in the reply and in its picture, the span left as it is |
| `peak-heights` | `peaks`, `trace`, recordings, `capture` and `screenshot` take `minHeight` (dB over the noise floor and the dips beside a peak) and `relativeHeight` (percent of the way up to the strong peaks): which peaks get labels, Settings › Peaks' otherwise |
| `record-kept` | a `record` still running when its program goes away, its session is interrupted or the app quits is saved with what it recorded, and is among the session's `files` |
| `session-close` | `close` asked in a session closes the window as the session ends, under the same rules as `closeAtEnd` |
| `clean-start` | `record` and `record-start` take `cleanStart`: a quiet spell waited for (`quietFor`, `quietBelow`, `quietWait`), the tinySA's held traces cleared, the recording begun once the next sweep is drawn, that sweep its first frame, its reply's `tracesCleared`, `quiet` and `quietWaited` saying what was done |
| `peaks-paused` | `status`, `screenshot`, `peaks` and `trace` replies say `"peaksPaused": true` while the window's peak hold is paused (its side list's Pause, ⌥P): it picks up no new peaks, so screenshots show only the ones it had, and `peaks` and `trace` read the tinySA's sweeps over their own seconds as always |
| `input-warning` | `status` and `peaks` replies say `inputWarning` (`near`, `compressing` or `overLimit`) while the window warns that the tinySA's input is near compression, compressing or over its limit, and each peak of `peaks` has its own `inputWarning` when the side list warns of its signal |
| `peaks-seen` | `peaks` replies over the screen give each peak `firstSeen` and `lastSeen` (ISO 8601 times, to the millisecond), `durationSeconds` (to a tenth) and `sweeps`: how long its signal was seen in the live sweeps over the seconds asked, as the side list measures it |

## The control socket

The command line talks to the open app through a Unix-domain socket in the app's folder,
`~/Library/Caches/tinySA Screen/control.sock`, which only your user can open. Any language can use it the same way:
connect, send one request as a line of JSON, and read the reply line. A request runs as long as it takes (a recording,
its seconds); the app writes a space every 10 s meanwhile, so a client can tell it's still at it. Closing the
connection before the reply cancels it, but for a `record`, which stops there and saves its GIF with what it recorded.
A `record` stops early when the client writes the line `stop` after its request: its GIF is saved, its span put back,
and the reply's notes say where it stopped. Nothing answering at the
socket means the app isn't open. A client that closes its sending side after the request still gets the reply. If it
then closes the connection, the app finds out within 10 s, when its next space doesn't go, and the request ends as for
any connection closed before the reply.

```json
{"command":"record","seconds":30,"output":"/Users/me/band.gif","scale":2,"name":"my-script","ref":"r1"}
```

Requests are read strictly: a field no request has, or one a command doesn't take, is a `usage` failure naming the
`field`, never quietly left out. Any request may carry `name` (who asks), `ref` (given back in its reply), `session`
(the session it's in), `wait` (seconds to wait while the analyzer is held) and `pid`. Besides those:

| Command | Takes |
| --- | --- |
| `record` | `seconds`, `start`, `stop`, `restore` (false: keep the span), the clean start's (`cleanStart`, `quietFor`, `quietBelow`, `quietWait`), and the GIF's: `output`, `scale`, `date`, `time`, `elapsed`, `progress`, `speedIndicator`, `speed`, `fps`, `minPlaying`, `peaks`, `peakHold`, `minHeight`, `relativeHeight`, `caption`, `labelOverflow`, `theme` (since 1.8.1) |
| `record-start` | `id`, the clean start's and the GIF's |
| `record-stop`, `clear-peaks` | `id` |
| `capture` | `seconds` and the GIF's |
| `screenshot` | `output`, `scale`, `peaks`, `minHeight`, `relativeHeight`, `labelOverflow` and `theme` (since 1.8.1) |
| `sweep` | `start`, `stop` (hertz) |
| `peaks` | `seconds`, `count`, `above` (dBm: only peaks at or above it), `start` and `stop` (hertz: only peaks from one to the other, the span left as it is, not with `follow`; since 1.6.5), `output`, `scale`, `labelOverflow` and `theme` (a PNG of the screen labelled with the peaks the reply lists, not with `follow`; `labelOverflow` and `theme` since 1.8.1), `follow`, `events`, `peakHold`, `minHeight` (dB) and `relativeHeight` (percent): which peaks count, Settings › Peaks' otherwise |
| `trace` | `sweeps`, `seconds`, `follow`, `trace`, `peaks`, `count`, `peakHold`, `minHeight`, `relativeHeight` |
| `send` | `lines`, `keepGoing` |
| `session` | `hold`, `purpose`, `closeAtEnd`, `cwd` |
| `hold` | `hold` (true takes it, false lets go) |
| `purpose` | `purpose` |
| `mark` | `text` |
| `on-end` | `lines` |
| `picture` | `live`, `sweeps`, `every` |
| `escape`, `status`, `version`, `close`, `end` | nothing more |

A `session` request keeps its connection open: its requests, replies and events all go on it, as
[SESSIONS.md](SESSIONS.md#on-the-control-socket) describes. In Python, `integrations/python/tinysa_screen.py` has
`ask()` for one request and `Session` for a session (through `send --stdin`, so it works with the window closed too):

```python
from tinysa_screen import ask

reply = ask('record', seconds=10, output='/tmp/band.gif', name='my-script')
if reply is None:
    print('tinySA Screen is not open')
elif not reply['ok']:
    print('Failed:', reply['code'], reply['error'])
```

In Swift, the package's `TinySAKit` library has the same client the command line uses: `ControlClient.send` for one
request, and `ControlClient.openSession` for a session (requests written on its connection, events handed to a
closure), with `ControlRequest` and `ControlReply`. Add this repository as a package and depend on its `TinySAKit`
product:

```swift
import TinySAKit

let request = ControlRequest(command: "record", seconds: 10, output: "/tmp/band.gif", name: "my-tool")
if let reply = try ControlClient.send(request, timeout: 30) {
  print(reply.ok ? reply.file ?? "" : "Failed: [\(reply.code ?? "")] \(reply.error ?? "")")
} else {
  print("tinySA Screen is not open")
}
```
