# Working with other programs

This page is about tinySA Screen+, the download. The Mac App Store's edition, tinySA Screen, doesn't work with other
programs.

A tinySA's USB console takes one program at a time: two programs sending commands at once would get each other's
replies. tinySA Screen keeps the console while its window is open, and gives other programs ways in, each a few lines
of code in any language. The files involved are plain text and JSON in your home folder; nothing goes over the
network.

**Which way in:**
- **Sessions are how programs use the analyzer.** The window names the program, its hold keeps others out, the person
  at the window comes first, and it cleans up after itself. Start here.
- **Borrowing is for tools that must own the USB port themselves** (a firmware updater, another app's own driver).
  A borrower waits while a session holds the analyzer.
- **Feeding** is for a program that keeps the analyzer all the time and still wants its screen in the window. For
  anything new, use a session.
- **MCP** is for AI agents: a server that gives an agent tools within limits you set, each tool a request in the
  server's one session.

| | You want to | Your program |
| --- | --- | --- |
| [Borrowing](#borrowing) | use the analyzer for a while: a measurement, a script, another app | writes `~/.tinysa-busy`, uses the analyzer, removes the file |
| [Feeding](#feeding) | keep the analyzer in your program all the time, and still show its screen | writes pictures to `~/Library/Caches/tinySA Screen/` while the window is open, can type its clicks as taps, lends the analyzer to tinySA Screen for a span, and can follow its choice of markers |
| [Asking](#asking) | a GIF of the screen, the last seconds the app kept, a screenshot, what the app sees | runs `tinysa-screen record …`, or sends a line of JSON to the app's control socket |
| [Sessions](SESSIONS.md) | work with the analyzer through tinySA Screen for as long as you need it, the window open or closed: commands, sweeps, GIFs with peaks, a hold, events | runs `tinysa-screen send --stdin` (or Python's `Session`) and talks JSON lines |
| [MCP](MCP.md) | let an AI agent see and use the analyzer, within limits you set | is registered with Claude Code, Claude Desktop, Codex or the ChatGPT desktop app: [the steps for each](MCP.md#adding-it) |

Python helpers for sessions, borrowing, feeding and asking are in [integrations/python](../integrations/python):
`tinysa_screen.py` (standard library only) and three examples that run as they are. The MCP server needs none: the
agent's client starts it.

## The person at the window comes first

Whichever way a program comes in through tinySA Screen (a session, a single request, the MCP server), the person at the
window can step in, from the View menu:

- **Keep the tinySA to Myself** makes programs' changes to the analyzer wait until the person lets go: console
  commands (`send`), a span (`sweep`), a recording with a span of its own, `escape` and `picture`. A request without
  a `wait` waits as long as it's kept; one with a `wait` fails with `held` after that long. Requests that only look
  (status, peaks, screenshots, recordings on the span as it is) go on. Each session hears `person.keeps` and
  `person.released`, and the title bar names who waits. While the person records in the window, the changes of
  sessions made since the recording began wait the same way (those of sessions made before go on: it records their
  work).
- **Take the tinySA Back…** asks the session holding the analyzer to let go: its program gets `hold.wanted`, and lets
  go at its next safe point (`hold` false, or its end). A minute later the person can end its hold: the session gets
  `hold.ended`, its `on-end` commands are sent then, and its later changes are refused with `held`.

The MCP server lets go of a hold at once when the person asks for it between calls, and its changes wait 30 s at most
for the person, then fail with `held` ([MCP.md](MCP.md)). Borrowing and feeding don't go through tinySA Screen's
requests, so neither is held up by these. [SESSIONS.md](SESSIONS.md#holds-and-waiting) has the details.

## Borrowing

A program that needs the analyzer writes one line to `~/.tinysa-busy`: its process ID, a space, and a name to show.

```
48211 sweep-logger.py
```

Within half a second (a second or two if it was just connecting) tinySA Screen releases any tap in progress, turns the
analyzer's live screen off, closes its USB port and says in its window who has the analyzer. Open the port once it is
free (opening fails with "Resource busy" until then: try again every few tenths of a second). When you're done, close
the port and remove the file: tinySA Screen takes the analyzer back within half a second. If your program ends without
removing the file, tinySA Screen notices that the process is gone and takes the analyzer back anyway.

```python
from tinysa_screen import borrow

with borrow('sweep-logger.py'):
    # tinySA Screen has let go of the tinySA: open its port, measure, close the port.
    ...
```

```bash
if [ -e ~/.tinysa-busy ] && kill -0 "$(cut -d' ' -f1 ~/.tinysa-busy)" 2>/dev/null; then
  echo "In use: $(cat ~/.tinysa-busy)" >&2   # another program's note, its process still running
  exit 1
fi
echo "$$ my-script" > ~/.tinysa-busy   # tinySA Screen lets go within half a second
sleep 2
my-tinysa-tool /dev/cu.usbmodem1101     # whatever needs the analyzer, on its port
rm ~/.tinysa-busy                      # tinySA Screen takes it back
```

Rules of the road:

- One borrower at a time: the file holds one line. Check it isn't someone else's (its process still running) before
  you write it.
- The analyzer is as tinySA Screen found it, sweeping on its own. Put back anything you change that the next program
  wouldn't expect.
- When you open the port, send `refresh off` first and drop what comes back. tinySA Screen turns the live screen off
  before it lets go, but a viewer that crashed may have left it on; the analyzer would then send its screen between
  your replies.

## Feeding

A program that keeps the analyzer itself, a monitor or logger running all day, can still have its screen in tinySA
Screen's window. tinySA Screen and the program meet in one folder, `~/Library/Caches/tinySA Screen/`:

| File | Written by | What it is |
| --- | --- | --- |
| `watching` | tinySA Screen | Touched every second while the window is open; removed when it closes. |
| `screen.png` | your program | The analyzer's screen, any size (480 × 320 for the Ultra models). |
| `state.json` | your program | What your program is doing, with its process ID (below). |
| `taps` | tinySA Screen | The window's clicks, when your program passes them on ([Clicks as taps](#clicks-as-taps)). |
| `markers` | tinySA Screen | `on` or `off`: the window's choice of the analyzer's own markers ([The analyzer's markers](#the-analyzers-markers)). |

Replace both files in one step: write another file in the folder, then rename it over the old one, so tinySA Screen
never reads half of one.

`state.json`:

```json
{ "state": "holding", "pid": 48211, "name": "Band Monitor", "program": "", "since": 1792121828.13, "taps": true }
```

| Field | |
| --- | --- |
| `state` | `holding`: you have the analyzer, and pictures come while someone watches. `lent`: you lent it to `program` for a while. `waiting`: you're waiting for the analyzer (switched off or unplugged). `stopped`: you're done (write it as you exit). |
| `pid` | Your process ID. tinySA Screen uses your pictures only while this process runs, so a crash can't leave the window showing an old picture as if live. |
| `name` | Your program's name, for the window's notes ("No new picture from Band Monitor since …") and `tinysa-screen status` ("Pictures fed by Band Monitor."). |
| `program` | Who has the analyzer, when `state` is `lent`. |
| `since` | When the state began (seconds since 1970); optional. |
| `taps` | `true` when you pass the window's clicks on to the analyzer as taps ([below](#clicks-as-taps)); optional. |
| `markers` | `"on"` or `"off"`: what you have done with the analyzer's markers after reading `markers`, while `holding`. Leave it out if you don't follow the window's choice ([below](#the-analyzers-markers)). |

While a feeder runs (its `state.json` isn't `stopped` and its process is alive), tinySA Screen shows its pictures and
never opens the analyzer, even when the analyzer's port is free for a moment, except when it borrows it from you to set
a span ([Lending](#lending-the-analyzer-to-tinysa-screen)). Your program:

1. Writes `state.json` when it starts and whenever its state changes.
2. While `watching` is less than 3 seconds old, puts a new `screen.png` after each sweep, dated when the analyzer drew
   it (the file's modification time: the app and its GIFs take a picture's time from it). Otherwise it needn't make
   pictures at all: no one is looking. tinySA Screen looks for a new picture ten times a second and shows one as live
   for three times the usual interval between your pictures (at least 6 seconds); after that its note says "No new
   picture from Band Monitor since …". A picture of the analyzer's keypad stays live however old it gets: the analyzer
   doesn't sweep while its keypad is open and draws nothing until a key is pressed, so no picture comes after it.
3. Writes `"state": "stopped"` as it exits.

**A picture of every sweep.** The analyzer's live screen gives one: let the analyzer sweep on its own and turn it on
(`refresh on`), and the analyzer sends every region of its screen as it draws it, a burst of them for each sweep, then
nothing while it measures the next ([HOW-IT-WORKS.md](HOW-IT-WORKS.md)). Keep a copy of the screen from a capture and
the regions, and write it out when a burst ends. Your program's commands share the console with the regions, and one
typed while the analyzer draws can come inside a region, so type them only when it draws nothing: just after a burst
(a command that reads the analyzer then cuts the next sweep short) or just after another reply. A capture after each
sweep instead (`capture rle`, about 30 KB from firmware v1.4-252 on, `capture` raw on older firmware) is simpler but
slower: the analyzer reads its screen back for it, about 0.4 s, so with a half-second sweep there is a picture about
every 1.1 s, not every sweep.

With the Python helpers, `LiveScreen` does the live screen's part and `integrations/python/example_feeder.py` feeds a
picture of every sweep, passes the window's clicks on, lends the analyzer and follows the window's choice of markers,
in about sixty lines.

**Keep the analyzer's traces.** Don't send `resume` to start the analyzer sweeping again: it recomputes the sweep's
frequencies, which marks the settings changed, and its next sweep starts every max hold over (a max hold trace loses
what it held). The top menu's PAUSE only switches the sweep on or off: send `menu 1` when `status` says `Paused`
(`sweep_on` in the Python helpers). `waitscan` sweeps without starting anything over, but leaves the analyzer paused.

### Clicks as taps

Say `"taps": true` in `state.json` and tinySA Screen passes on the clicks on its picture, as it does over USB: the
pointer becomes a hand over the picture, and each click goes in `taps`, a line for each, the console command to type
and when it was clicked (seconds since 1970):

```
touch 240 160 1792452000.125
touch 244 160 1792452000.205
release 244 160 1792452000.610
```

`touch x y` while the button is down, again as it moves; `release x y` when it comes up. x and y are pixels of the
analyzer's screen from its top left, as the console takes them. Type each command without the time and the analyzer
acts as on its glass: a tap opens the menu or picks an item, a touch held drags a marker or slides a value, and a touch
held half a second is a long press (a right-click in the window is one). Your program:

1. Reads `taps` like a log that starts over: at first from its end (clicks from before are old), then on from where it
   was, whole lines only (the last one may still be on its way). When the file is another one (its inode changed: the
   app starts a new one when it opens, and when it has grown large) or shorter than where you were, from its start.
2. Types the commands while the analyzer draws nothing, as any command, as far apart as they were clicked: when a
   touch and its release come together (your program was busy), wait the difference before the release, or a long
   press becomes a tap; and when a release and the next touch come together, wait the difference before the touch, or
   two quick clicks become one long press. The app dates a release 0.4 s after its touch at least, and a touch 0.1 s
   after the release before it: the analyzer sees a touch only when its UI next looks, and loses one released before
   then, and while a touch is down it looks for the release every 20 ms.
3. Doesn't wait for a sweep while a touch is down: the analyzer stops sweeping until the release.
4. Leaves out a touch clicked more than 5 seconds ago (it came while you couldn't pass it on), but never the release of
   a touch it typed. A touch down 10 seconds with nothing new is released by your program (the app quit mid-click), and
   so is a touch down when you lend the analyzer or stop.
5. Holds back its own changes while someone clicks, and for a few seconds after: a command that redraws the screen, or
   `menu` (which closes an open menu first), pulls the menu from under them.
6. Minds the keypad. While the analyzer's keypad is open (a number being typed, light keys over its whole screen) it
   doesn't sweep: `waitscan` then holds the analyzer's console, taps included, until someone closes the keypad on the
   analyzer itself (or moves its jog wheel). A command the sweep has to run (`sweep`, `menu`, `pause`, `data`) is
   refused at once with "keypad active" from firmware v1.4-260 on. Older firmware gives up on it after 20 s with
   "Command timeout" and no prompt. `touch`, `release`, `status` and `capture` still answer.
   So don't take the missing sweeps for a failure while a keypad is open: keep the live screen on and keep passing
   taps (the window's Escape cancels a number keypad with its erase key).

A click in the window shows a small ring where it went, since the analyzer's answer comes with your next picture. With
the Python helpers, `Feeder(name, taps=True)` says so in `state.json`, `feeder.pass_taps(live)` types the clicks, made
to be `LiveScreen.picture`'s `between` (it runs while the analyzer draws nothing, and holds the wait open while a touch
is down), and `feeder.release_touch(live)` goes before you let go of the analyzer:

```python
with Feeder('Band Monitor', taps=True) as feeder:
    ...
    if live.picture(5, between=lambda: feeder.pass_taps(live)):
        feeder.picture(live.png(), live.drawn)
```

`example_feeder.py` passes them on.

### Lending the analyzer to tinySA Screen

tinySA Screen sets a span (the Band menu, Custom Span's Set Span on tinySA, `tinysa-screen sweep`) by borrowing the
analyzer from you for a few seconds, the way any program [borrows](#borrowing) it. The same goes for the analyzer's own
markers, if you don't follow the window's choice of them ([below](#the-analyzers-markers)), or if markers still show
3 seconds after the window chose its own peaks while you say `"off"`. It writes its note to `~/.tinysa-busy` ("PID
tinySA Screen"), created only where no other program's note stands, and waits for another running program's note to go
first. Lend it as you would to anyone:

1. Release a touch you were given, and close a number keypad you know is open (tap its erase key): the analyzer
   refuses a span while one is. tinySA Screen finds one you didn't close and says so (`example_feeder.py` leaves that
   to it).
2. Stop the live screen, say `"state": "lent", "program": "tinySA Screen"`, and close the port.
3. tinySA Screen opens the port, retrying while you finish: the one you had open as it asked (with more than one tinySA
   on USB it tells yours by that, and opens none when it can't; when yours is an original tinySA it doesn't ask at all).
   It sets the span, shows the analyzer in its window for about a second, closes the port and removes its note.
4. Take the analyzer back, and read its span again: keep the one it set.

tinySA Screen waits up to 10 seconds for you to lend the analyzer, and gives it back within 30 seconds at most. If a
keypad is open on the analyzer when it gets it, it says so and gives the analyzer back at once, as the analyzer refuses
a span then. A feeder should lend: one that has never lent is noticed the first time it doesn't. For a minute tinySA
Screen then says at once that it can't set a span, and its Peaks menu grays out tinySA Markers until you lend
it the analyzer (for a span, after that minute); one that has lent before is only told to try again. With a feeder
sending a picture a sweep, its pictures show the new span about 10 seconds after Set Span on tinySA, and the window
shows the analyzer itself for the few seconds tinySA Screen has it. With the Python helpers,
`feeder.lend_requested()` names the program that asked, and `example_feeder.py` lends.

### The analyzer's markers

The window shows its Peak hold or the analyzer's own markers, and its Peaks menu says which. Over USB, when markers
are turned on at the analyzer, the window's peak labels can show with them for a fraction of a second. A
feeder that places markers of its own can follow that choice. tinySA Screen writes it to `markers` in the folder, as the
window opens and whenever it changes, replacing the file in one step:

- `off`: the window shows its own peaks, or none. While `watching` is fresh, turn every marker off (yours, and any
  that another program left on) and place none.
- `on`: the user chose Peaks › tinySA Markers. Show your markers as you like.
- No file, or anything but `off`, is `on`, which is what windows from before 1.6.0 expect.

Apply it again each time the file is replaced, not only when its word changes: the choice can change and change back
between two of your looks, with a marker turned on meanwhile (by a click on the window's picture, which switches the
window's menu to the analyzer's markers until the user chooses Peak hold again).

Once you have done what the file says, say so in `state.json` (`"markers": "off"` or `"on"`), and only while
`holding`. Until you've said `"off"`, tinySA Screen takes markers in your pictures for yours, on their way off, and
keeps its own peaks back meanwhile; the same when you say `"on"` again while the file says `off` (holding the analyzer
again after a lend, before you've read the file). After that, markers in two pictures in a row were turned on at the
analyzer or by a click on the window's picture: the window switches its menu to tinySA Markers, hides its own
peaks, and writes `on`.

A feeder without the `markers` key doesn't follow the choice. tinySA Screen then turns the analyzer's markers on or off
itself, by borrowing the analyzer. If markers show anyway (you put yours back), its menu says the analyzer's markers are
on. With the Python helpers, `Feeder(name, markers=True)` says you follow it, `feeder.markers_wanted()` reads the
choice, `feeder.markers_stamp()` changes each time the window writes it, and `feeder.markers_done(on)` says what you
did. `example_feeder.py` follows it.

## Asking

A program that wants the screen recorded doesn't need the analyzer at all: it asks tinySA Screen. The command line does
it in one command, with the app open or not:

```bash
tinysa-screen record --seconds 30 --output /tmp/band.gif --name my-script --json
```

With the app open, the command line asks the app through its control socket,
`~/Library/Caches/tinySA Screen/control.sock` (this user only): one line of JSON in, one line of JSON back. A session
keeps its connection instead, its requests, replies and events all on it
([SESSIONS.md](SESSIONS.md#on-the-control-socket)). Recordings work on whatever the window shows, the analyzer over USB
or a feeding program's pictures, and the window's subtitle says who is recording. Requests, replies and the rest are in
[COMMAND-LINE.md](COMMAND-LINE.md); in Python, `ask('record', seconds=30, output='/tmp/band.gif')`; in Swift, the
package's `TinySAKit` library (`ControlClient`).

On a connection of its own, the request has to come within 5 seconds of connecting, and its `output` must be an
absolute path (`~` is taken as your home folder). `peaks` with `follow`, and `trace`, answer with several lines: an
`ok` reply first, then their events, numbered by `seq`, and `peaks.ended` or `sweeps.ended` once their seconds or
sweeps are over.

## Which program has the analyzer

Your program can tell what tinySA Screen is doing from the same files: its `watching` file is fresh while its window
is open. To see which process has the port open, `lsof /dev/cu.usbmodem*`.
