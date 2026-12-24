# tinySA Screen

[![Build](https://github.com/tolgabalci/tinysa-screen/actions/workflows/ci.yml/badge.svg)](https://github.com/tolgabalci/tinysa-screen/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/tolgabalci/tinysa-screen)](https://github.com/tolgabalci/tinysa-screen/releases/latest)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-blue)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

**The big screen your tinySA deserves**

tinySA Screen lets you view and control your [tinySA](https://tinysa.org) from your Mac.

![tinySA Screen showing five minutes of RFID readers on the 902–928 MHz band at 10 times speed, the peak hold labeling each signal with its time, frequency and level as it comes in, and each label fading a while after its signal ends](docs/images/hero.gif)

It holds the peaks and labels each one with its frequency, level and time. It replays the last 5 minutes with one
click, and it makes animated GIFs of the screen.

![The recording editor: the GIF's start handle dragged back to before Record was pressed, then played from there with the peaks labeled as they come in](docs/images/editor-drag.gif)

Saw something and pressed Record too late? Drag the start of the recording back to before you pressed Record.

On the go and need to monitor a spectrum range? Have your AI agent do it for you with tinySA Screen+'s
[MCP server](#the-mcp-server).

## Install

The app comes in two editions with the same window, peaks, recordings and GIF editor, both free:

- **tinySA Screen+** is the download, below. It also has the [command line](#the-command-line), the
  [MCP server](#the-mcp-server), and it shares the tinySA with [other programs](#other-programs).
- **tinySA Screen** is in the [Mac App Store](https://apps.apple.com/app/id6851033783). It has no command line or MCP
  server, and its GIFs and screenshots go to Downloads, or to a folder chosen in the editor.

They can both be installed, each with its own settings, but only one at a time can use the tinySA.

With [Homebrew](https://brew.sh):

```bash
brew install --cask tolgabalci/tap/tinysa-screen
```

That puts **tinySA Screen+** in your Applications folder and `tinysa-screen` (the [command line](#the-command-line)) on
your `PATH`. `brew upgrade` brings new versions.

**Or download** `tinySA-Screen-<version>.zip` from the [latest release](https://github.com/tolgabalci/tinysa-screen/releases/latest),
unzip it and move **tinySA Screen+** to your Applications folder. It's signed with a Developer ID and notarized by Apple,
so it opens like any other app. Versions up to 1.8.2 were called tinySA Screen. If you have one of those, put it in the
Trash. Your settings stay.

**Or build it yourself** (with Xcode or its command line tools):

```bash
git clone https://github.com/tolgabalci/tinysa-screen.git
cd tinysa-screen
scripts/install.sh
```

That builds the app and puts it in `~/Applications`, where Spotlight finds it.

## Requirements

- A Mac with macOS 13 Ventura or later, Apple silicon or Intel.
- A tinySA on USB. tinySA Screen is made and tested with a tinySA Ultra+ (ZS406), and the other tinySA Ultra models
  share its firmware. The original tinySA should work too but hasn't been tried yet.
  [Tell us](https://github.com/tolgabalci/tinysa-screen/issues) how it goes.
- Firmware v1.4-252 or later works best. It sends the whole screen quickly and fixes a console hang in earlier
  versions. See [Updating the firmware](#updating-the-firmware).
- A NanoVNA-H or -H4 shows too, live with [DiSlord's NanoVNA-D firmware](https://github.com/DiSlord/NanoVNA-D). This
  is experimental and hasn't been tried on a NanoVNA yet.

## Getting started

1. Connect the tinySA by USB and switch it on.
2. Open **tinySA Screen+**. It finds the tinySA automatically.

On a call, share its window. It keeps updating while the call's window is in front.

### Themes

On macOS 26 and later the window is Liquid Glass, always dark. **Settings › Appearance › Theme** also has tinySA
Screen's own frosted look, Dark, Light or Auto. **Theme color** picks the color for whatever is on or chosen.

| Liquid Glass | tinySA Screen's own look |
| --- | --- |
| ![Liquid Glass with the Mac's theme color: the toolbar's buttons that are on, and the labels, in blue](docs/images/theme-glass-default.jpg) | ![tinySA Screen's own look, Light, with the Mac's theme color: the analyzer's picture in dark words and traces on a light sheet, the buttons that are on, and the edges and arrows of the black-on-white labels, in blue](docs/images/theme-own-default.jpg) |
| ![Liquid Glass with Theme Color Orange: the buttons that are on, and the labels, in orange](docs/images/theme-glass-orange.jpg) | ![tinySA Screen's own look, Light, with Theme Color Orange: the buttons that are on, and the labels' edges and arrows, in orange](docs/images/theme-own-orange.jpg) |

### Mouse and keys

The picture is the tinySA's touch screen. Click to tap, hold the button to keep touching, and right-click for a long
press. Click the start frequency under the graph for **Custom Span**. When the tinySA's number keypad is open, type the
value on the Mac's keyboard (`915M`, `-30`) and press Return.

| Keys | |
| --- | --- |
| <kbd>⌘</kbd> <kbd>R</kbd> | Record, and again to stop |
| <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>R</kbd> | Stop & Save, without the editor |
| <kbd>⌘</kbd> <kbd>C</kbd> | Copy the highlighted rows of the side list, or a screenshot |
| <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>C</kbd> | Copy the recording: Stop & Copy while recording, else the last recording |
| <kbd>⌘</kbd> <kbd>O</kbd> | Open the last recording |
| <kbd>⌫</kbd> | Replay, or on the tinySA's keypad erase |
| <kbd>Esc</kbd> | Back to the tinySA's main screen |
| <kbd>⌘</kbd> <kbd>S</kbd> | Save a screenshot |
| <kbd>⌘</kbd> <kbd>P</kbd> | Peak hold on or off |
| <kbd>⌘</kbd> <kbd>⌫</kbd> | Clear Peaks |
| <kbd>⌘</kbd> <kbd>D</kbd> | Max Decay shown or hidden |
| <kbd>⌥</kbd> <kbd>W</kbd> | Waterfall on or off |
| <kbd>⌃</kbd> <kbd>⌘</kbd> <kbd>R</kbd> | Reset the tinySA's setup |
| <kbd>⌘</kbd> <kbd>L</kbd> &nbsp; <kbd>⌘</kbd> <kbd>I</kbd> | Pointer, Pen |
| <kbd>⌘</kbd> <kbd>1</kbd> <kbd>2</kbd> <kbd>3</kbd> | Actual, Double or Triple Size |

Each button's tooltip starts with its keys, and the menus in the title bar show them at the right. **Help › Keyboard
Shortcuts** lists them all, and the [guide](docs/GUIDE.md) has every menu, key and setting.

## Peaks

**Peaks** in the title bar holds the highest level at each frequency and points out the highest peaks. It's on from
the start, as labels. Choose how they show:

- **Labels** (⌥L): the time, frequency and level above each peak
- **Box** (⌥B): each peak numbered, with its readings in a box over the graph
- **tinySA Markers** (⌥M): the tinySA's markers on the highest peaks

**Side List** (⌘B) adds a list beside the screen of every peak, or every marker, sorted by time, frequency or level and
ready to save for a spreadsheet.

| Labels | Box |
| --- | --- |
| ![Peaks as labels: the time, frequency and level above each burst, with arrows down to the peaks where they crowd](docs/images/peaks-labels.png) | ![Peaks as a box: each peak numbered on the screen, and their times, frequencies and levels in a box over the graph](docs/images/peaks-box.png) |

![The window with its peaks labeled and the side list beside the screen, every peak with its time, frequency and level](docs/images/window-list.jpg)

Peaks stay for a minute. **View › Hold Peaks For** sets anything from 10 seconds to 24 hours, or until you click
**Clear Peaks**.

A peak gets a label when it stands at least 6 dB over the noise floor. Next to strong signals, a peak also needs a
third of the way up to them, so the noise near the floor goes unlabeled while a quiet band's weak signals keep their
labels. **Settings › Peaks** sets both, **Minimum height** and **Relative height**.

The held line follows the held levels, as a spectrum analyzer's max hold does. **Settings › Peaks › Line at peak
minimum** draws it instead 1 dB below the level a signal must reach to be a peak, faint, so every peak rises out of it.
To label a peak yourself, click it. It gets a custom label, filled in the labels' color, and a click on it takes it
away. **Peaks › Custom Labels…** shows how.

## Replay

**Replay** (⌫) plays the last 5 minutes back in the window, up to 20 times faster, with the peaks as they were. Then it
catches up and the window is live again. Press ⌫ or Esc to stop.

## Animated GIFs

**Record** (⌘R) makes an animated GIF of the screen, even starting before you pressed it. **Stop** opens the editor,
where you can:

- drag the start back to anywhere in the last 5 minutes
- trim the end
- play it up to 20 times faster
- choose the labels under the screen and how the peaks show
- save it, or copy it straight into a chat or an email

Hold ⌥ and **Stop** becomes **Stop & Save**, which saves the GIF without the editor. ⌥⌘C stops and copies the GIF
without the editor, and with no recording running it copies the last one. In the editor, ⌘C copies the frame at
the playhead and ⌥⌘C the GIF.

![A GIF made by tinySA Screen: 11 seconds of RFID readers at 902–928 MHz, the peaks labeled as they came in, the date and time under the screen](docs/images/gif-915mhz-inventory.gif)

The frames are the tinySA's screen exactly, with the date and time underneath. These 11 seconds take under 1 MB.

## Bands

**Band** in the title bar sets the span in one click, from FM radio to 5 GHz Wi-Fi. **Edit Band List** makes the menu
yours.

![The Band List: the built-in bands in groups between separators, each with its start and stop frequencies, and the buttons to add a band or a separator](docs/images/band-list.jpg)

**Custom Span** picks any span on a chart of the bands in your tinySA's range.

![Custom Span: the chart from 800 MHz to 1 GHz, the span 902–928 MHz between yellow handles, and the 915 MHz ISM band pointed at, with what uses it](docs/images/custom-span.png)

## Presenting

Sharing the window on a call? **Pointer** (⌘L) shows a red dot where you point, and **Pen** (⌘I) draws on the
picture. Strokes fade after a few seconds, and neither shows up in screenshots or GIFs.

## The command line

tinySA Screen+ is also a command-line tool, for scripts, automated tests and AI agents. Homebrew puts it on your `PATH`.
Otherwise, link it once:

```bash
ln -s "/Applications/tinySA Screen+.app/Contents/MacOS/tinysa-screen" /usr/local/bin/tinysa-screen
```

For a build of your own, link it from `~/Applications` instead.

| Command | Result |
| --- | --- |
| `tinysa-screen record --seconds 30 --output band.gif` | Records the next 30 seconds. Any length works. |
| `tinysa-screen record -s 600 --speed 20 -o ten-minutes.gif` | Ten minutes that play in 30 seconds, with "20×" on them |
| `tinysa-screen capture --seconds 15 --output last.gif` | The last 15 seconds the open app kept |
| `tinysa-screen screenshot --output screen.png` | A screenshot |
| `tinysa-screen record -s 20 --start 2.4G --stop 2.4835G -o wifi.gif` | A given band, then the span put back |
| `tinysa-screen record -s 30 --clean-start -o run.gif` | Waits for a quiet moment, clears the tinySA's Max Decay, then records |
| `tinysa-screen sweep --start 902M --stop 928M` | Sets the span (`sweep` alone reads it) |
| `tinysa-screen peaks --seconds 30 --json` | The highest peaks over 30 seconds, read from the screen |
| `tinysa-screen peaks --until-above -50 --timeout 60` | Waits for a signal |
| `tinysa-screen trace --sweeps 100 --csv > sweeps.csv` | Each sweep's levels, as it's drawn |
| `tinysa-screen send 'marker 1 off' sweeptime` | The tinySA's console commands |
| `tinysa-screen session --hold -- ./survey.sh` | A script working through tinySA Screen, holding the tinySA |
| `tinysa-screen status --json` | What it sees, for programs |

With the app open, the app does the work and its window shows who's recording. Without the app, the command connects to
the tinySA directly and shares it the same way. Results come back as a line of text, or as JSON with `--json`. A
failure names its kind (`tinysa-screen: [busy] …`), and exit status 3 means try again later.
`tinysa-screen help COMMAND` shows each command's options and examples.

GIFs from the command line have the date, the time, the elapsed time, the progress bar, the speed and the peaks,
labeled in the window's colors. They're dark unless `--theme light` asks for a light one.
`--no-date`, `--no-time`, `--no-elapsed`, `--no-progress`, `--no-speed-label` and `--no-peaks` turn each off, and
`--no-strip` the whole strip. Peaks build up over the whole recording unless `--peak-hold S` sets how long each one
stays. [docs/COMMAND-LINE.md](docs/COMMAND-LINE.md) has every command and option, and the socket the app answers on,
for other languages.

## The MCP server

`tinysa-screen mcp` is an [MCP](https://modelcontextprotocol.io) server. MCP, the Model Context Protocol, is how AI
apps like Claude, ChatGPT and Codex connect to tools. Register the server once, and you can ask your agent in plain
words to look at the tinySA, set the span, watch for signals and record GIFs.

### Registration

You don't start the server yourself. Registering it gives your AI app a name for it and the command to run:

```json
{
  "mcpServers": {
    "tinysa-screen": { "command": "/opt/homebrew/bin/tinysa-screen", "args": ["mcp"] }
  }
}
```

The AI app then starts `tinysa-screen mcp` for you, keeps it running while you work, and stops it when you're done.
They talk over standard input and output, so nothing listens on your network. The first time the agent needs the
tinySA, tinySA Screen opens in the background and does the work. The server never opens the tinySA's USB port, so
the window stays live while the agent works.

### Setup by AI app

Click your app for its steps. Where an app asks for the command, give it the full path that
`command -v tinysa-screen` prints. Claude Code and Codex can also do it for you. Ask either one to add the tinySA
Screen MCP server, read-only, and it finds the command itself.

<details>
<summary><strong>Claude Code</strong></summary>

```bash
claude mcp add tinysa-screen -s user -- tinysa-screen mcp
```

`-s user` adds it for all your projects. Without it, Claude Code adds it only for the folder you're in.
`claude mcp list` shows whether it connects, and `claude mcp remove tinysa-screen` removes it.

</details>

<details>
<summary><strong>Claude Desktop</strong></summary>

This prints the entry above with the full path to `tinysa-screen` and your options in it:

```bash
tinysa-screen mcp --print-config
```

Copy its `tinysa-screen` entry into the `mcpServers` list in
`~/Library/Application Support/Claude/claude_desktop_config.json`, then quit and reopen Claude Desktop. If that file
doesn't exist yet, the printed JSON is the whole file.

</details>

<details>
<summary><strong>Codex</strong></summary>

```bash
codex mcp add tinysa-screen -- "$(command -v tinysa-screen)" mcp
```

That puts it in `~/.codex/config.toml` with the full path. Codex's IDE extension and the ChatGPT desktop app read the
same file, so they have it too. `codex mcp list` lists it, and `codex mcp remove tinysa-screen` removes it.

</details>

<details>
<summary><strong>ChatGPT desktop app</strong></summary>

1. Open **Settings › Plugins**, choose **MCPs**, then **Add › Add MCP server**.
2. For **Name**, enter `tinysa-screen`. For **Type**, choose **STDIO**.
3. For **Command to launch**, enter the full path to `tinysa-screen`.
4. Under **Arguments**, enter `mcp`. Click **Add argument** for each option, such as `--read-only`.
5. Click **Save**, then the restart button beside **Servers**.

Its tools work in Codex and Work chats, not in plain Chat, and ChatGPT on the web doesn't read this local setup. The
Codex command line and IDE extension read the same list, so they have it too.

</details>

<details>
<summary><strong>Other AI apps</strong></summary>

Other apps that support MCP servers, like Cursor and VS Code, take the same command and argument.
`tinysa-screen mcp --print-config` prints them as JSON, for apps that keep an `mcpServers` list.

</details>

### Agent permissions

You choose when you register it, with options after `mcp`:

| Option | Permissions |
| --- | --- |
| (none) | look at the screen, read peaks and sweeps, take screenshots, record GIFs, set the span and close menus on the tinySA |
| `--read-only` | look and record only, with no `set_span`, `escape`, `send` or `hold`. Its tools still apply the Recommended Setup first unless told not to |
| `--allow-send` | also send the tinySA's console commands, from a list of safe ones |
| `--allow-hold` | also hold the tinySA, so no other program changes it while the agent works |
| `--save-to DIR` | save its screenshots and GIFs in DIR instead of `~/Pictures/tinySA Screen MCP` |

For example, `claude mcp add tinysa-screen -s user -- tinysa-screen mcp --read-only`. In the ChatGPT desktop app, add
each option as an argument of its own, after `mcp`.

### Example requests

- "Take a screenshot of the tinySA and tell me what you see."
- "Which tinySA is connected, and what firmware is it running?"
- "What are the five strongest signals right now?"
- "Set the tinySA to 902–928 MHz and tell me the strongest signals over the next minute."
- "Watch 433 MHz for five minutes and tell me if anything goes above −60 dBm."
- "I'm about to press my key fob. Find the frequency it sends on."
- "Hold the peaks for two minutes, then show me a picture with them labeled."
- "Read 20 sweeps and tell me how much the noise floor moves."
- "Record 30 seconds of the 2.4 GHz band as a GIF."
- "Clear the peaks, then record 20 seconds with the caption 'Antenna B'."
- "Start recording. Mark it each time I say 'now', and stop when I say 'done'."
- "Make a GIF of the last two minutes."
- "Close the menu that's open on the tinySA."
- "Check the tinySA's battery voltage before we start."
- "Hold the tinySA while you take a minute of readings, so nothing else changes it."

The last two need `--allow-send` and `--allow-hold`.

### Your control of the tinySA

- The window names the agent while it works.
- **View › Keep the tinySA to Myself** makes the agent wait. A change it asks for waits up to 30 seconds, then fails,
  and the agent can try again later.
- **View › Take the tinySA Back…** ends the agent's hold.
- While you record, an agent that started after you pressed Record waits to change the tinySA, and the window says
  so.
- Quit tinySA Screen and the agent's next call opens it again, without taking the focus. To keep an agent from the
  tinySA, stop the agent or remove the server from its app.

The server's tools are `status`, `screenshot`, `get_span`, `set_span`, `peaks`, `read_sweeps`, `record`,
`record_start`, `record_stop`, `capture_last`, `clear_peaks`, `mark`, `set_purpose`, `escape`, `send` and `hold`.
[docs/MCP.md](docs/MCP.md) has each one's arguments and what it returns.

## Other programs

Only one program at a time can use the tinySA's USB port. tinySA Screen shares it:

- **Working through tinySA Screen.** This is where to start. A program uses the tinySA through tinySA Screen, with
  the window open or closed, and the title bar names the program and what it's doing. While it holds the tinySA,
  clicks on the picture and the controls that change the tinySA are locked, and **View › Take the tinySA Back…** ends
  its hold.
- **Borrowing.** A script that needs the USB port itself for a while writes its process ID and name to
  `~/.tinysa-busy`. tinySA Screen lets go within about half a second and takes it back when the file is gone.

  ```bash
  echo "$$ my-script" > ~/.tinysa-busy   # tinySA Screen lets go of the tinySA
  # ... use the tinySA ...
  rm ~/.tinysa-busy                      # and takes it back
  ```

  ![tinySA Screen while a script has borrowed the tinySA](docs/images/window-lent.jpg)

- **Feeding.** A program that keeps the tinySA all day, such as a logger, can show its screen in the window instead.

Closing the window quits tinySA Screen. While programs use the tinySA, it asks first.

[docs/SESSIONS.md](docs/SESSIONS.md) and [docs/INTEGRATION.md](docs/INTEGRATION.md) have the details, and
[integrations/python](integrations/python) has Python helpers.

## How it works

tinySA Screen talks to the tinySA over its USB console, as a terminal would, and the tinySA sends each part of its
screen as it draws it. [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md) covers the formats, the peak hold and the GIFs.

## Troubleshooting

| Message or symptom | Fix |
| --- | --- |
| "No tinySA found. Connect it with a USB cable and switch it on." | Check the cable. A charging-only cable doesn't carry data. |
| "The tinySA is in use by another program" | Quit that program (another viewer, a terminal, NanoVNA-Saver or QtTinySA), or have it [borrow](docs/INTEGRATION.md#borrowing) the tinySA. |
| "The tinySA doesn't answer over USB." | Switch the tinySA off and on. Firmware before v1.4-223 could stop answering after hours of use, so [update it](#updating-the-firmware). |
| The tinySA's screen froze after tinySA Screen crashed | Open tinySA Screen again, or switch the tinySA off and on. |
| The peaks went off, and Trace 1 shows a warning | Trace 1 isn't live. Click **Make Trace 1 Live**, or choose Peaks again. |
| The picture stands still | The tinySA is paused, waiting for a trigger, or in signal generator mode. **Reset** in the title bar sets it sweeping again. |
| The whole graph jumps up and down with strong signals | The tinySA's AUTO reference level and AUTO attenuation move it. Settings › Recommended Setup has **Ref level hold**, on by default, which keeps the level where AUTO raised it, and **Attenuation hold**, which keeps AUTO attenuation from jumping with each burst. |
| The peaks all went at once | The hold starts over when the span or the level unit changes, on Clear Peaks or Reset, and when Peak hold is turned off and on. Another Peak hold time or Number of peaks keeps what's held. The app's log says why: `/usr/bin/log show --predicate 'subsystem == "io.github.tolgabalci.tinysa-screen"' --last 1h`. Type the full path, because zsh has a `log` command of its own. |

### Updating the firmware

The tinySA's maker publishes each firmware release in the [tinySA4 download folder](https://athome.kaashoek.com/tinySA4/DFU/)
(the Ultra models) with its changelog, and explains how to install it on the [tinySA wiki](https://tinysa.org/wiki/).
From v1.4-252 on, you can also update it from the SD card (STORAGE › MORE › UPDATE FIRMWARE).

## Contributing

Bug reports, ideas and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md). Reports about tinySA models
and firmware versions this hasn't been tried with are especially useful.

## Acknowledgments

- The [tinySA](https://tinysa.org) is designed by Erik Kaashoek. Its firmware ([on GitHub](https://github.com/erikkaashoek/tinySA))
  has the live screen and touch commands this app uses, made for the Windows app tinySA-App.
- `capture rle` sends the screen in the RLE8 format of DiSlord's NanoVNA-D firmware.

tinySA Screen is not affiliated with or endorsed by the makers of the tinySA.

## License

[MIT](LICENSE) © 2026 Tolga Balci
