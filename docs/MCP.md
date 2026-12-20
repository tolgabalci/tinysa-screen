# The MCP server

`tinysa-screen mcp` is an [MCP](https://modelcontextprotocol.io) server: tools an AI agent calls to see and use the
tinySA through tinySA Screen. It's one process for the agent's whole session, over standard input and output. Each tool
goes through the app, which it opens without taking the focus the first time a tool needs the analyzer, so the person at
the window comes first, as with any program. The server never opens the analyzer's USB port itself.

## Adding it

Where an AI app asks for the command, give it the full path that `command -v tinysa-screen` prints. Claude Code and
Codex can also add it themselves when asked. Apps like Cursor and VS Code take the same command, with the argument
`mcp`. The [README](../README.md#the-mcp-server) has the same steps.

### Claude Code

```bash
claude mcp add tinysa-screen -s user -- tinysa-screen mcp
```

`-s user` adds it for all projects, not only the folder it's run in.

### Claude Desktop

```bash
tinysa-screen mcp --print-config
```

That prints the setting as JSON, with the full path and any options given after `mcp`. Copy its `tinysa-screen` entry
into the `mcpServers` list in `~/Library/Application Support/Claude/claude_desktop_config.json`, then quit and reopen
Claude Desktop. If that file doesn't exist yet, the printed JSON is the whole file.

### Codex

```bash
codex mcp add tinysa-screen -- "$(command -v tinysa-screen)" mcp
```

That puts it in `~/.codex/config.toml`, with the full path. Codex's IDE extension and the ChatGPT desktop app read the
same file, so they have it too.

### ChatGPT desktop app

1. Open **Settings › Plugins**, choose **MCPs**, then **Add › Add MCP server**.
2. For **Name**, enter `tinysa-screen`. For **Type**, choose **STDIO**.
3. For **Command to launch**, enter the full path that `command -v tinysa-screen` prints.
4. Under **Arguments**, enter `mcp`. Click **Add argument** for each option, such as `--read-only`.
5. Click **Save**, then the restart button beside **Servers**.

Its tools work in Codex and Work chats, not in plain Chat. The Codex command line and IDE extension read the same
list, so they have it too.

### What the agent may do

The person chooses when adding the server, with options after `mcp`:

| Option | What it allows |
| --- | --- |
| (none) | the screen, the span, peaks and sweeps read; GIFs and screenshots; the span set; Escape on the analyzer |
| `--read-only` | no `set_span`, `escape`, `send`, `hold` or `clean_start`. Screenshots, peaks, sweeps and GIFs still work, and still apply the Recommended Setup first unless `reset` is false |
| `--allow-send` | `send`: the analyzer's console commands, from a list of safe ones |
| `--allow-hold` | `hold`: the agent may hold the analyzer, so no other program changes it |
| `--save-to DIR` | where its files go (`~/Pictures/tinySA Screen MCP` unless told) |

## Tools

| Tool | What it does | What it gives back |
| --- | --- | --- |
| `status` | what tinySA Screen sees: its window open or not, its version and build, the analyzer, the span as last known, who holds the analyzer, programs waiting, the person keeping it or recording, and with the window open the tinySA's RBW, sweep time and External gain | the status, and a line of text |
| `screenshot` `{peaks?, scale?, label_overflow?, theme?, reset?, min_height_db?, relative_height_percent?}` | the screen now as a PNG, tinySA Screen's held peaks labeled on it unless `peaks` is false (a running recording's, else the window's, else the screen's own peaks now, so they can be older than the call); twice the screen's size unless `scale` is 1, and taller where its labels need room above the screen, unless `label_overflow` is false, and dark unless `theme` says another | the image, its `file`, `t0`, `source`, `span` |
| `get_span` | the span the analyzer sweeps | `start` and `stop` in hertz, `points`, `source` |
| `set_span` `{start, stop}` | sets the span | `sweep` (after) and `previousSweep` |
| `peaks` `{seconds?, count?, above_dbm?, image?, label_overflow?, theme?, reset?, min_height_db?, relative_height_percent?}` | the highest peaks held over some seconds (10 unless told, up to 600), from the call's start only | `peaks` (frequency, level; from the screen, `firstSeen`, `lastSeen`, `durationSeconds` and `sweeps`, how long each was seen live, and `inputWarning` while the window warns of its signal), `inputWarning` (the worst now), `resolution`, `sweep`, `from`, `unread`, `labels`; with `image`, a PNG of the screen with those peaks labeled, held over the same seconds and with room above it as a screenshot has, and its `file` |
| `record` `{seconds, speed?, fps?, min_playing?, peaks?, label_overflow?, theme?, caption?, caption_purpose?, reset?, clean_start?, quiet_for?, quiet_below_dbm?, quiet_wait?, min_height_db?, relative_height_percent?}` | records a GIF for as many seconds as asked (1 at least), starting with the window's held peaks, or with `clean_start` with nothing from before; dark unless `theme` says another | the reply, a still of its last frame, a link to the GIF file; progress while it records; with `clean_start`, `tracesCleared`, `quiet`, `quietWaited` |
| `record_start` `{id?, …}` | starts a recording, until `record_stop` (or the session's end, which saves it) | `id`, `file`, `t0`; with `clean_start`, `tracesCleared`, `quiet`, `quietWaited` |
| `record_stop` `{id, keyframes?}` | stops it and makes the GIF | as `record`, with up to 4 stills from along it |
| `capture_last` `{seconds?, theme?, min_height_db?, relative_height_percent?}` | a GIF of the seconds the window kept (all of them, or the last ones asked) | as `record` |
| `clear_peaks` `{id?}` | the session's held peaks start over (its recordings' too, or one's), and its next recording starts with none | `t` |
| `set_purpose` `{text}` | what the session is doing, shown in the window (and in a GIF's caption with `caption_purpose`) | |
| `mark` `{text}` | notes the moment in the session's recordings running now | |
| `escape` | closes a keypad, a menu, the SD card's file browser, the keyboard for a name or the Version screen on the analyzer (a keypad makes it refuse commands) | `note` |
| `read_sweeps` `{sweeps?, levels?, reset?, min_height_db?, relative_height_percent?}` | 1 to 20 sweeps' levels (`data 2`, the live trace), read between the analyzer's sweeps | `start`, `stop`, `points`, `sweeps` (each `n`, `t0`, `t1`, `max`, its own `peaks`, `levels` if asked, and `source` "screen" for one read from its picture as its read was held back), `unread` (those), `missed` |
| `send` `{commands, wait_seconds?}` | 1 to 50 console commands in order, stopping at one the analyzer refuses (with `--allow-send`) | `replies` (each `command`, `reply`, `t0`, `t1`, `value` for a setting read back, and `values` for `data` and `frequencies`), `stopped` |
| `hold` `{hold, wait_seconds?}` | holds the analyzer, or lets go (with `--allow-hold`) | `holding`, `holder`; when it couldn't, `waiting_for` |

`peaks` says where its numbers came from. `from: data` means a program read each sweep's levels meanwhile (`data 2`, as
`read_sweeps` does), so the peaks come from those: frequencies to a sweep point, levels to 0.01 dB. `from: screen` means
they were read off the screen, as fine as its pixels (`resolution`); when sweeps were read but not each one, `unread`
says how many weren't. Either way that's how finely the numbers are given, not how accurate the analyzer is. Read off
the screen, they can lack numbers while the screen's labels are read: the Mac's text recognition takes a while the first
time in a new process.

Peaks have times. `read_sweeps` gives each sweep's own peaks, up to 5 found in its levels, with nothing held from the
sweep before. `peaks` holds them over its own seconds only, and its picture labels those. Its cyan line is the whole
hold over those seconds, so it can show peaks the reply left out, unlabeled. A recording starts with the peaks tinySA
Screen's window holds, as the window shows them, so a short GIF can list peaks from before it began. Each peak's
`first` and `at` say when it came. `clear_peaks` just before a recording starts that one with none. Which peaks count
is tinySA Screen's Settings › Peaks: at least 6 dB over the noise floor (Minimum height) and, next to strong
signals, a third of the way up to them (Relative height), so the noise near the floor beside a strong signal isn't
listed. `min_height_db` and `relative_height_percent` change them for one call. A picture can also
show the analyzer's own green trace, Trace 2. The Recommended Setup puts it in Max Decay, which keeps a signal for a
while after it's gone, so it can show one from before the call. It's hidden while tinySA Screen keeps peaks for under
a minute (Settings › Peaks › Peak hold time), still in Max Decay, unless the person shows it with the app's Max Decay button. While the app's Peaks shows tinySA Markers, Trace 2 holds
their peaks in Max Hold instead, each level kept the Peak hold time after the live trace last reached it, and Max Decay
is on Trace 3, so `data 1` reads the held levels. They aren't lowered while a session is open.

`record` and `record_start` with `clean_start` start with nothing from before, the green trace included. They wait for a
quiet spell on the live trace (2 s with nothing 15 dB or more above the noise floor, `quiet_for` and `quiet_below_dbm`
to change it, up to `quiet_wait`, 60 s), clear the tinySA's held traces, which clears Traces 3 and 4 too, and begin once
the next sweep is drawn, with that sweep as the GIF's first frame, not counted as one of its sweeps. The result's
`tracesCleared` lists the traces cleared, `quiet` says whether a quiet spell came, and `quietWaited` how long that took
([Starting clean](COMMAND-LINE.md#starting-clean)). A read-only server doesn't offer `clean_start`, as clearing changes
the person's traces.

`send` passes on only these commands: `version`, `info`, `sweep`, `frequencies`, `data`, `rbw`, `attenuate`,
`ext_gain`, `sweeptime`, `marker`, `trace`, `vbat`, `status`, `waitscan`, `pause`, `calc`, `lna`, `spur`, `avg`, and
`leveloffset` and `correction` only to read them. It doesn't pass on `touch`, `release`, `menu` or `text`, which reach
any button or keypad on the analyzer's own screen, its settings and self-test included (`escape` covers what's
needed). Nor does it
pass on anything that saves, tests or erases, or `resume` (tinySA Screen restarts a paused analyzer when the session
ends). So `pause`, or a `waitscan` in the same call as a setting, leaves the analyzer paused for the rest of the
session.

A call with any command off the list is refused, and nothing is sent. Once the analyzer has answered a command, a stop
isn't a tool error. The result's `stopped` gives the `command`, its `code` and the `error`. A setting read back with
the command alone (`rbw`, `sweeptime`) also gives its `value`.

`screenshot`, `peaks`, `record`, `record_start` and `read_sweeps` set the tinySA up as recommended first, with
`--read-only` too, only what differs (Settings › Recommended Setup in the app: Trace 2 in Max Decay, hidden while peaks are kept for under a minute, Traces 3 and 4 off, the small waterfall, no
MEASURE, no markers, sweeping, the spectrum analyzer, dBm, a span, MULTI BAND off, the reference level on AUTO, the
attenuation set by hand), unless `reset` is
false; their reply's `setUp` says what was
set. Peaks and sweeps get Trace 1 live either way: tinySA Screen's peaks and `data 2` read it. In a session, the setup
is put right from what tinySA Screen knows, without reading the tinySA or pressing its waterfall mid-work.

While tinySA Screen holds the reference level up for a strong signal (Settings › Recommended Setup › Ref level hold),
the setup counts it as AUTO, and `status` says the level held and when AUTO goes back on. A session that sets the
reference level itself (`trace reflevel`, `trace scale auto`) has it to itself until it ends: no hold starts meanwhile.

There are two resources as well: `tinysa://screen`, the screen now as a PNG with the peaks, and `tinysa://status`, the
status as JSON.

### Light or dark

`screenshot`, `peaks` with `image`, `record`, `record_start` and `capture_last` take `theme`, the GIF's or picture's own:

- `light`: dark words and traces on light grey, for a white page or a light slide
- `dark`, the default: the analyzer's own colours on black
- `window`: as the GIFs you make in tinySA Screen are now (Settings › GIFs › Theme)

Ask for it in your own words, such as "take a light screenshot of the tinySA" or "record 30 seconds as a white GIF", and
the app calls `record` with `{"seconds": 30, "theme": "light"}`. The result's `theme` says `light` or `dark`. The window's
own theme never changes. `record_stop` makes its GIF in the theme `record_start` was given. Since 1.8.1.

## The person comes first

- To tinySA Screen the server is one more program: the window names the agent while it works.
- **Keep the tinySA to Myself:** a tool that would change the analyzer waits up to 30 seconds (`wait_seconds` sets
  it for `send` and `hold`), then fails with `held`. With another program holding the analyzer it's the same wait,
  then `busy`.
- **Take the tinySA Back…**, or another program asking for the analyzer: a hold is let go at once when no tool call is
  running, or at the end of the one that is. A hold is also let go after 10 minutes without a tool call.
- **Quitting tinySA Screen:** the agent's session ends, and its next call that needs the app opens it again without
  the focus, as its first call did. That call's result says so in its notes. Up to 1.6.4 the server's calls said
  `unavailable` until the person opened the app. To keep an agent from the tinySA, stop the agent or take the server
  out of its app.
- **The agent going away:** when its client closes the server, the session ends: a `record` under way is finished and
  saved, recordings from `record_start` are saved, a hold is let go, and a tinySA the agent left paused sweeps again.

## Failures, progress and events

- A failure comes back as a tool error: its code in a word, and why. `busy`, `held`, `keypad` and `timeout` can be
  tried again later (with a keypad, `escape` first). `usage` means the arguments; `unavailable`, no picture or no app;
  `refused`, the analyzer or the server said no; `unsupported`, not with this analyzer; `unanswered`, `failed`.
- The long calls (`record`, `peaks`, `read_sweeps`, `screenshot`, `record_stop`, `capture_last`, `send`, `hold`)
  report progress when the client asks for it. A call cancelled stops, with no answer. A `record` cancelled keeps what
  it recorded: its GIF is saved in the server's folder.
- What happens in the session meanwhile (the person keeping the analyzer or recording, a call that has to wait, a hold
  asked back or ended, the analyzer going off USB and coming back) comes to the client as log messages, and in the
  next result's `notes`.
- With a protocol version older than 2025-06-18, results have text and images only: no structured content, and the GIF
  named by its path. So `read_sweeps` gives no levels or per-sweep peaks, and `status` leaves out the span, the holder,
  the programs waiting and the person keeping the analyzer or recording.

## Files

The server writes only in its own folder, each file with a new name, never over another one: screenshots, GIFs and the
stills beside them.

## The Mac's log

Each tool call goes to the Mac's log with the agent's name, its arguments and how it went:

```bash
/usr/bin/log show --last 1h --predicate 'subsystem == "io.github.tolgabalci.tinysa-screen" AND category == "mcp"'
```

zsh has a `log` command of its own, so give the path.
