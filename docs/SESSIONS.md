# Sessions: a program working through tinySA Screen

A session is how a program uses the analyzer through tinySA Screen for as long as it needs it: a test run, a survey,
an hour of logging. The program sends requests as lines of JSON and reads back replies and events, also as lines of
JSON. It works the same with the window open or closed:
- **With the window open:** the session goes through the app. The window names the program and what it's doing, and
  the person at the window comes first.
- **With the window closed:** the command line keeps the analyzer for the session itself. A window opened meanwhile
  says the tinySA is in use by the session's program, through tinySA Screen's command line, until the session ends.

The simplest way in is the command line's `send --stdin`: start it, write requests to its standard input, and read its
standard output. An AI agent gets the same through the MCP server, as tools ([MCP.md](MCP.md)).

```bash
tinysa-screen send --stdin --name survey.py --purpose "step 1 of 3" --hold --show
```

From Python, [integrations/python](../integrations/python)'s `Session` does it for you. It ships with the app, and
`tinysa-screen version --json` says where (`"python"`).

```python
import json, subprocess, sys, threading
version = json.loads(subprocess.run(['tinysa-screen', 'version', '--json'], capture_output=True, text=True).stdout)
if 'python' in version:  # none when built from source: then put tinysa_screen.py next to your script
    sys.path.insert(0, version['python'])
from tinysa_screen import Session

wanted = threading.Event()  # someone asks for the analyzer: let go at the next safe point
with Session(name='survey.py', purpose='step 1 of 3', hold=True, show=True, wait=600) as s:
    s.on('hold.wanted', lambda event: wanted.set())
    s.on_end(['menu'])
    recording = s.record_start('/tmp/step1.gif', speed=20)
    for sweep in s.sweeps(count=100):  # waitscan 1, then data 2: each sweep's own levels
        print(sweep.n, sweep.t0, sweep.t1, max(sweep.levels))
        if wanted.is_set():
            s.let_go()
            break
    print(s.record_stop(recording).get('peaks'))  # no 'peaks' while they're unknown
```

## The lines

Each line out has a `type`:

| `type` | What it is |
|---|---|
| `hello` | The session's first line: it's made. |
| `reply` | The answer to one request, carrying the request's `ref`. |
| `event` | Something that happened, sent of the app's own accord. It has no `ok`, so it can't be mistaken for a reply. |

Each line also says when it was sent, `t`: seconds since 1970, to the ms, by the Mac's clock. Events are numbered `seq`,
1, 2, 3… within the session, so a gap or a repeat shows.

### The hello

```json
{"type":"hello","ok":true,"protocol":1,"version":"1.6.0","build":"153","app":true,"session":"8F2C…",
 "cli":{"version":"1.6.0","build":"153"},"holder":{"name":"survey.py","pid":48211,"purpose":"step 1 of 3"},
 "commands":[…],"events":[…],"features":[…]}
```

- `protocol` is this protocol's version. It changes only when a change would break a program written for it.
- `app` says whether the session goes through the open app (true) or the command line's own (false).
- `session` names the session: its id through the app, `"local"` with the window closed.
- `version` and `build` are the app's, or with the window closed the command line's. In a session `send --stdin`
  runs, `cli` is the command line's own version and build beside them (a session made on the control socket has none).
- `holder` is who holds the analyzer as the session begins, as everywhere: the session itself with `--hold`, another
  program, or nobody (then there's no `holder`).
- `opened` is true when `--show` opened the window.
- `commands`, `events` and `features` list what this copy of tinySA Screen does.

When the session can't start, the first line is a reply with `ok` false instead: `busy` when another program holds the
analyzer, say. A session opened with `--hold` waits for the hold (as long as `--wait` says) before its hello. Stopped
by Control-C or another signal before its hello, `send --stdin` says so in such a reply, with `cancelled`, as its only
line, and exits with 128 plus the signal. An event never comes before the hello.

If the open app is another copy than the command line (an update installed while it ran), the command line says so on
its standard error, once: quit and reopen tinySA Screen. Any command does, as soon as it has the app's answer.

### Requests and replies

A request is a line of JSON with a `command`. Give it a `ref`, any text you like, and its reply carries the same `ref`:

```json
{"command":"send","lines":["waitscan 1","data 2"],"ref":"s7"}
{"type":"reply","ref":"s7","ok":true,"t":1795000123.456,"t0":1795000122.88,"t1":1795000123.45,"replies":[…]}
```

A line that isn't JSON is a console command, as typed at the analyzer's console: `waitscan 1`. Its ref is its line
number in the input.

The requests are those of the command line and the control socket ([COMMAND-LINE.md](COMMAND-LINE.md#the-control-socket)),
`clear-peaks` and `close` among them, plus these for sessions:
- `purpose`: what the session is for now, shown in the window.
- `on-end`: console commands sent when it ends, however it ends.
- `hold`: take the hold, or let go of it.
- `picture`: the live screen off for the hold (`live` false), or on again. With it off, a picture comes after each
  sweep the session runs (`sweeps` says how many), taken as that sweep ends, the analyzer paused. A picture every
  `every` seconds, while the analyzer sweeps, breaks off the sweep under way (with no live screen, a sweep's end can't
  be waited for), so it's only taken when asked.
- `mark`: a note (`text`) in the session's recordings running now, listed in each one's reply and its GIF's comment.
- `peaks` with `follow`, and `trace`: the peaks, or each sweep's levels, as events. A session has one of each at a
  time, and a new one replaces the old. `{"command":"peaks","follow":false}` stops the peaks followed, with no
  `peaks.ended`. `{"command":"trace","follow":false}` stops the sweeps, and `sweeps.ended` says how many came.
- `end`: end the session.

`close` asked in a session closes the window as the session ends, not at once, since closing the window quits the app
and would end the session under its program. Its reply has `"closed": false` and a note saying so. The window closes
then if a program opened it, the person hasn't turned to it and nothing else is using it, as with `--close-after`
(`"closeAtEnd": true` in the session request). Up to 1.6.4 `close` in a session failed with `busy`. Asked outside a
session, `close` still leaves the window open while any session is.

A recording's id belongs to its session: `record-stop` and `clear-peaks` in a session reach only the recordings started
in it, and outside a session only those started outside one.

A recording asked with `"cleanStart": true` starts with nothing from before: it waits for a quiet spell on the live
trace, clears the tinySA's held traces (Trace 2's Max Decay among them) and begins once the next sweep is drawn, its
peaks held from there ([Starting clean](COMMAND-LINE.md#starting-clean)). That sweep is the GIF's first frame and isn't
counted, and the reply's `t0` is the moment its drawing ended. To have every sweep the recording counts read from the
levels (`unread` 0), send the first `waitscan 1` and `data 2` in one job at once after the reply, as Python's
`Session.sweeps()` does. A read that comes more than about one sweep's measuring later gets a later sweep, and the first
counted one goes unread. The clear goes in order with the session's console work.

The first request on a connection to the socket, `session`, makes the session ([On the control socket](#on-the-control-socket)).

**Requests are read strictly.** A field no request has, or one the command doesn't take, is refused before anything
is done, with `code` "usage" and the `field` named. So are a value of the wrong kind and a value out of range:

```json
{"type":"reply","ref":"r3","ok":false,"code":"usage","field":"minplaying",
 "error":"minplaying: no request has this field (minPlaying?). Check the spelling, or update tinySA Screen."}
```

Two spellings are taken as well: `"text"` for a `purpose` request's words, and `"fps": "full"` for every frame.

**When a request fails,** `ok` is false and `code` says why, in a word that stays the same from version to version:

| `code` | Why it failed |
|---|---|
| `usage` | The request is wrong. |
| `unavailable` | No analyzer: not on USB, lent, or no picture coming. |
| `busy` | Another program holds the analyzer; the holder is named in `holder`. |
| `held` | The person keeps the analyzer, is recording, or ended your hold. |
| `keypad` | A keypad is open on the analyzer, or a screen of its own with no graph on it (its version). |
| `refused` | The analyzer refused the command, or tinySA Screen doesn't pass it on. |
| `timeout` | The analyzer didn't answer in time. |
| `unanswered` | tinySA Screen itself didn't answer. |
| `unsupported` | This analyzer can't do it. |
| `cancelled` | The program went away, or the session ended meanwhile. |
| `failed` | Anything else. |

`busy`, `held`, `keypad` and `timeout` also say `"retry": true`: the same request can work if asked again later.

**Peaks and the screen's labels.** The peaks' frequencies and levels come from the screen's labels, read by the Mac's
text recognition. Replies with peaks (`peaks`, `record`, `record-stop`, `capture`) say how the labels read, as `labels`:
`"read"`, `"reading"` (the text recognition still at them) or `"unreadable"` (a menu over them, say). Until they're read
there's no `peaks` from the screen at all: the peaks are unknown, which isn't the same as none (`"peaks": []`). Peaks
from the analyzer's own levels (`"from": "data"`, when each sweep's levels are read) need no labels: a recording's are
given while its `labels` are still `"reading"`.

### Events

| Event | When |
|---|---|
| `hold.wanted` | The window (`by`: "window") or another program (`by`: "program") asks for the analyzer: let go at your next safe point. |
| `hold.ended` | The person took the analyzer back: your hold is over, and your changes are refused (`held`) from now on. |
| `hold.granted` | You took the hold (`hold` true). |
| `request.waiting` | A request of yours waits its turn (`ref`). `for` says what for: the person (`person`), their recording (`recording`) or another program's hold (`holder`). Sent once, and again only if that changes. |
| `person.keeps`, `person.released` | The person kept the analyzer to themselves (Keep the tinySA to Myself), or let go. |
| `person.recording`, `person.recording-ended` | The person started or stopped recording. A session made before the recording began goes on; one made since waits. |
| `analyzer.gone` | The picture stopped. `reason`: `usb` (unplugged, switched off), `lent`, `in-use`, `not-answering`, `feeder-quiet`, `other`. The window's words are in `note`. |
| `analyzer.back` | The picture is back: `source`, and the span (`sweep`) as the screen's labels read, the event waiting for them. |
| `peak.appeared`, `peak.rose`, `peak.left` | A peak you follow (`peaks` with `follow` and `events`), with its `key` and the following request's `ref`. |
| `peaks.changed` | The held peaks you follow (`follow` without `events`). Until the screen's labels are first read it has no `peaks`, as they're unknown, and says `"labels": "reading"`, or `"unreadable"` while they can't be read (a menu over them, say), each time that changes. |
| `peaks.ended` | A follow with `seconds` is over: nothing more comes of it. |
| `sweep` | A sweep of a `trace` you asked for: its `n`, `t0` and `t1`, its `levels`, and with `peaks` the peaks held from them. With `"source": "screen"`, its levels come from its picture, as its read was held back while the Mac was behind the drawing (`unread`: how many so far). |
| `sweeps.ended` | The `trace` is over: how many sweeps, how many of them came from the screen (`unread`), and how many went by unread (`missed`); with `code` and `note` when it failed before its first sweep. |
| `sweeps.dropped` | The program didn't take its sweeps in time (ten minutes' worth waiting): the oldest dropped, how many in `dropped`, the latest kept. |
| `session.closed` | The session's last line (see [Ending](#ending)). |

## What runs in order, and what runs beside it

The console work goes in order: console commands, `send`, `escape`, `sweep`, `screenshot` (its picture shows the
screen as the commands before it left it), `picture`, `purpose`, `on-end` and `hold`.

Requests that use the analyzer's console little or not at all run beside the console work when you give them a `ref`.
Those are `record-stop`, `capture`, `peaks`, `status`, `version`, and `record` without a span of its own or a clean
start (`cleanStart`). `record` and
`peaks` may first set the tinySA up as recommended, and with the window closed, `peaks` asks `sweep` and `trace` once.
Their replies come when they're done, matched by `ref`, and the lines after them carry on meanwhile. So making a GIF
(up to a minute and a half when the screen's labels are read for the first time) doesn't hold up the analyzer's next
sweep.

A `screenshot` with a `ref` takes its picture in order, as the commands before it left the screen. When its peaks
wait for the screen's labels (read for the first time, say), that wait and its file run beside, and its reply comes
when they're done. If the span or the levels change meanwhile, its peaks are drawn as they were held with the picture,
without their numbers. Without a `ref`, everything is answered in order.

## Holds and waiting

`--hold` on the command line, or `"hold": true` in the session request, holds the analyzer for the session. No other
program changes it meanwhile (they get `busy`, or wait as long as their `wait` says), and the window's controls that
would reach it are locked. Inside a session:
- `{"command":"hold","hold":false}` lets go of the hold. The session stays on.
- `{"command":"hold","hold":true,"wait":600}` takes it back, waiting for it as any change would.

A session's `wait` (`--wait`, or `wait` in the session request) is also the `wait` of each of its requests that doesn't
give its own.

Requests that wait go on in the order they came. One that comes just as the analyzer is let go waits behind those
already waiting for it.

Without a hold, another program's commands can come between two of yours: a setting it changes between your setting
and your read, say. The commands of one `send` always go together, so a short sequence can go as one request; for
steps that must follow one another over a while, hold the analyzer.

**A tap** is two commands, `touch X Y` and then `release X Y`. Send them in one `send`, and a drag's touches with
them. The release goes 0.4 s after its touch at least, as a click in the window holds its touch, since the analyzer
looks for a touch only now and then. A touch that a request leaves down is released as the request ends. While a touch
is down the analyzer doesn't sweep, and a release sent on its own waits, or is refused, while another program holds
the analyzer. Its Version screen (CONFIG › VERSION) closes only on a touch it sees still down.

**The person comes first:**
- **Keep the tinySA to Myself** makes programs' changes wait. A request without `wait` waits as long as it's kept;
  one with `wait` ends `held` after that long.
- **Take the tinySA Back…** sends `hold.wanted`. A minute later the person can end the hold (`hold.ended`), and the
  session's `on-end` commands are sent then.

**Reading doesn't wait.** Requests that only look at the screen (`status`, `peaks`, `screenshot` from a fed picture)
never wait for a hold.

**The reference level.** While tinySA Screen holds the reference level up for a strong signal (Settings › Recommended
Setup › Ref level hold), setting the tinySA up as recommended counts the level held as AUTO. A session that sets the
reference level itself (`trace reflevel …`, `trace scale auto`) has it to itself until it ends: tinySA Screen holds no
level meanwhile.

## Speed, batching and quiet access

Through the window, each console request costs about 0.04 s (measured on a tinySA Ultra+ on firmware v1.4-333):
- After a job, the live screen stays off for 0.4 s, in case another job follows.
- Console commands already waiting in the input together go to the analyzer as one job, each still answered on its
  own. Fifteen lines sent at once took 0.11 s in all.
- A sweep and its levels (`waitscan 1` then `data 2`) take one sweep's time and a little more: 0.80 s with a 535 ms
  sweep.

**Batching.** To send several commands as one job, put them in one `send` (`"lines": [...]`), or write the plain lines
together. `"keepGoing": true` (`--keep-going`) sends every one even when one is refused, each refusal on its own reply
(`code`, `error`). A setting read back with the command alone (`rbw`, `sweeptime`) gives its `value` without the usage
line, and the replies to `data`, `frequencies` and `scan` list their numbers in `values` (with `columns` for `scan`):

```json
{"command":"rbw","reply":"usage: rbw 0.2..850|auto\n300kHz","value":"300kHz","t0":…,"t1":…}
```

A value the analyzer can't take (`rbw 9999`) gets the same usage and value back, and is `refused` (with
`keepGoing`, on its own reply). So is the usage alone (`data` without a trace's number).

**Quiet access.** A session holding the analyzer can turn the live screen off for its hold:

```json
{"command":"picture","live":false,"sweeps":1}
```

Then there's a picture after each of its sweeps, and no pausing of the live screen around each command. The window
says so, and it ends with the hold.

With the window closed, a new command-line process pays the USB connection (about a second). Its first reading of the
screen's labels also takes the Mac's text recognition a while: tens of seconds the first time a new copy of the app
reads them. A session pays both once.

## Reading sweeps

`waitscan 1` waits for one whole sweep, and `data 2` gives that sweep's levels (450 numbers, dBm, one a line). On the
tinySA Ultra (v1.4-333):
- `data 2` is trace 1, the live trace: each sweep's own levels.
- `data 1` is trace 2: the green trace, when it holds (max hold, max decay). With tinySA Screen's Peaks › tinySA
  Markers, trace 2 holds their peaks in max hold, each level kept the Peak hold time after the live trace last reached
  it. tinySA Screen doesn't lower its levels while a session is open, so a session sees them only rise.
- `data 0` is trace 4.

`waitscan` (like `pause`, `wait`, `scan` and a single trigger) leaves the analyzer paused. When a session that found
the analyzer sweeping ends with it paused, tinySA Screen starts it again with its traces kept. It asks `status` and,
on "Paused", sends `menu 1` (the top menu's PAUSE). It never sends `resume`, which would start the max holds and
averages over.

**Over the live screen.** With the window open and the analyzer sweeping, a job that only reads goes over the live
screen: `waitscan`, `data`, `frequencies`, `status`, `vbat`, and a setting read back with the command alone (`rbw`,
`sweep`). The window and its GIFs then get every sweep, and `waitscan N` is answered from the sweeps drawn: nothing is
sent, so the analyzer keeps sweeping. The reads the analyzer answers between sweeps (`data`, `vbat`, a setting read
back) are sent just as a sweep's drawing begins: they run before the next sweep starts, so none cuts a sweep short, and
`data` gives that sweep's levels whole. In `waitscan 1` then `data 2`, both replies' `t0` and `t1` are the sweep read:
when it began and when it ended (Python's `Sweep` has them). Asked while the first sweep since the live screen came back
is still being drawn, the read gets that sweep when there's time left to send it with its drawing, the next one
otherwise. At any other time, a read asked during a drawing or after one gets the next sweep. `waitscan 1` then `data 2`
reads the sweep waited for only in one job. Sent as two jobs, `data 2` gets the sweep after it. A read the Mac was too
far behind on the stream to send with a drawing goes with the next one, with that sweep's times. A job with any setting
in it goes the paused way, the live screen off around it. A setting redraws the screen, and its reply would be lost
among the drawing. So:
- Send the settings as a job of their own, and the sweeps (`waitscan 1`, `data 2`) as others.
- A `waitscan` in the same job as a setting is sent to the analyzer, which then stays paused, as the firmware leaves
  it. The session's later commands go the paused way too, with a picture at its rate, until the analyzer sweeps again
  (`status` says "Resumed": after `menu 1`, say).
- If no sweep is drawn for three sweeps' time (3 s at least, 5 s while a sweep's time isn't known yet), the session
  asks `status` over the live screen. Paused (on its own screen, say: its graph then stays still), the rest of the job
  goes the paused way. Sweeping (a slow sweep), it waits on.

## Ending

`{"command":"end"}`, or the end of the input, ends the session:
- its recordings still running are saved;
- the peaks it follows are let go of;
- its `on-end` commands are sent, while it still holds the analyzer (no other program comes between);
- a pause it left on the analyzer is undone.

Its last line is then `session.closed`:

```json
{"type":"event","event":"session.closed","reason":"ended","ref":"z","files":["/tmp/step3.gif"],"onEnd":["menu"],"seq":42,"t":…}
```

`ref` is the end request's. `files` lists the recordings saved as it ended, and `onEnd` the end commands sent. Nothing
after `end` in the input is read. The command line exits 0 once it has the line.

| `reason` | How it ended | Exit status |
|---|---|---|
| `ended` | The program ended it, with `end` or the input's end. | 0 |
| `gone` | The program went away without ending it. Its recordings are saved and its end commands sent all the same. | None |
| `app-quit` | The app quit. Quitting asks the person first while programs use the tinySA. | 1, at once |
| `app-gone` | The app went away without a word (said by the command line). | 1 |
| `interrupted` | Control-C, or another signal, after the hello. Its recordings are saved all the same. | 130 (128 plus the signal) |

Ended as `gone`, `app-quit` or `interrupted`, a session's `record` still running stops there and is saved with what it
recorded, as recordings from `record-start` are, and it's among `files`. Up to 1.6.4 it was thrown away.

## Waiting and timeouts

While the app works on a request, it writes a space every 10 s on the request's connection. Spaces are allowed before
a line's JSON. The command line waits as long as those keep coming, so a recording of hours, or a wait for the person,
is never cut off by a total time. Silence for a minute, or the app closing the connection first, is `unanswered`.

## From a shell script

`session -- COMMAND` runs a script in a session, and everything the script runs:

```bash
tinysa-screen session --hold --name survey.sh --purpose "survey of 902–928 MHz" -- ./survey.sh
```

- The window is opened first if it's closed (without the focus): the script's calls reach the analyzer through it.
- The script runs with `TINYSA_SCREEN_SESSION` set. Its own `tinysa-screen` calls (`send`, `sweep`, `record`,
  `record-start`, `screenshot`, `peaks`…) are then the session's: its hold lets them in, and the window names it.
- `send --stdin` and `console` open sessions of their own, and so does Python's `Session`, which runs `send --stdin`.
  Requests on the control socket, those of Python's `ask()` too, are in no session unless they say so. Under
  `session --hold`, their changes get `busy`, as another program's would. To join the script's session, a request on
  the socket gives `"session"` the value of `TINYSA_SCREEN_SESSION` (`session=` in `ask()`).
- Inside it, `tinysa-screen purpose TEXT`, `on-end COMMAND...`, `picture --quiet --sweeps 1` (or `--live`) and
  `hold --release` (or `hold` to take it back) change the session. Outside a session they're usage errors.
- `tinysa-screen clear-peaks` without `--id` clears all the session's peaks, as the session's own request does.
- `peaks --follow` and `trace` keep to their own connection, their lines on their own output.
- SIGTERM and SIGHUP are passed on to the script; Control-C reaches it directly (the same process group).
- When the script ends, so does the session: its recordings saved, its end commands sent. The exit status is the
  script's. Events that matter to the person running it (`hold.wanted`, `hold.ended`, the analyzer going and coming
  back) are said on the standard error.

## On the control socket

With the window open, a program can skip the command line: the same lines go straight to the app. Connect to its
control socket, `~/Library/Caches/tinySA Screen/control.sock` (this user only), and write the session request as the
first line:

```json
{"command":"session","name":"survey.py","purpose":"step 1 of 3","hold":true,"cwd":"/Users/me/survey"}
```

Then go on as with `send --stdin`, on the same connection:
- The hello comes back first. Write requests after it, and read replies and events as they come.
- A plain line's ref is its line number, counted from the line after the session request.
- Plain lines written together go to the analyzer as one job, each answered on its own.
- `cwd` is the folder a relative `output` is taken from (the home folder without it).
- `{"command":"end"}`, or closing only the sending side (`shutdown`), ends the session. `session.closed` comes last,
  then the connection closes. Closing the connection whole is going away: the session ends as `gone`.

With the app open, `send --stdin` is exactly this: it pipes its standard input to the session's connection, and the
connection's lines to its standard output. With the window closed there's no socket to connect to: use
`send --stdin`, whose command line keeps the analyzer itself.

## Python and bash

**Python: a reader thread.** One thread reads the lines and hands them out, replies by `ref` and events to whoever
wants them; requests can then be made from any thread. That's what `Session` in
[integrations/python](../integrations/python) does. With `stand_in=True` it answers in-process like an analyzer on
v1.4-333 would, for a program's tests with neither the app nor an analyzer. Shape a test with the stand-in's public
parts (`replies`, `emit`, `keypad`, `typed`, `go` and `come_back`, `peaks`, `data`, `sent`, `clean_starts`). Its parts
named with an underscore are its own, and change between versions: don't override or call them.

**Bash: a coprocess.** `coproc` needs bash 4 or later, such as Homebrew's: macOS's own `/bin/bash` is 3.2, and zsh's
`coproc` works another way. Copy the coprocess's file descriptors first, as below: bash closes its own once the command
line exits, which can be before you've read its last line.

```bash
coproc TSA { tinysa-screen send --stdin --name survey.sh --hold; }
exec 3<&"${TSA[0]}" 4>&"${TSA[1]}"               # copies, still open after the command line exits
read -r hello <&3                                # {"type":"hello",…}
echo '{"command":"send","lines":["sweep"],"ref":"a"}' >&4
while read -r line <&3; do                       # events may come before the reply
  case $line in *'"ref":"a"'*'"type":"reply"'*|*'"type":"reply"'*'"ref":"a"'*) echo "$line"; break ;; esac
done
echo '{"command":"end"}' >&4
while read -r line <&3; do case $line in *session.closed*) break ;; esac; done
```
