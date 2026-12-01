# tinySA Screen

[![Build](https://github.com/tolgabalci/tinysa-screen/actions/workflows/ci.yml/badge.svg)](https://github.com/tolgabalci/tinysa-screen/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/tolgabalci/tinysa-screen)](https://github.com/tolgabalci/tinysa-screen/releases/latest)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-blue)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

**The big screen your tinySA deserves**

tinySA Screen is a Mac app that shows your [tinySA](https://tinysa.org)'s screen in a window, live over USB and pixel
for pixel, at twice the analyzer's size or up to full screen. A click on the picture is a tap on the analyzer's touch
screen.

The app runs its own peak hold, without touching the analyzer's settings, and labels the highest peaks with their
frequency, level and the time each came in. Screenshots and GIFs are exact copies of the analyzer's screen, with those
labels on top. The last 5 minutes are always kept in memory, so the burst that made you press Record is already in
the GIF. Scripts and AI agents (over MCP) can use the analyzer through tinySA Screen instead of taking over its USB
port, and the window stays live while they work.

![tinySA Screen on a Mac: a tinySA Ultra+ on the 902–928 MHz band while an RFID reader runs an inventory, the peak hold labeling each burst with its time, frequency and level](docs/images/hero.gif)

_A tinySA Ultra+ on the 902–928 MHz band as an RFID reader starts an inventory, played at twice the speed. The peak hold
(cyan) catches each hop and labels the highest peaks, while the waterfall underneath fills with the bursts. The title
bar holds the pointer and pen, Reset, Waterfall, the traces, Peaks, Clear Peaks, Band, Replay, Record and the link to
the last recording. At this width the four Trace buttons are one Traces button, and Clear Peaks says Clear._

## What it does

- **The mouse** works like a finger on the analyzer's screen: hold the button to keep touching (to drag a marker),
  right-click for a long press, and press Esc to back out to the main screen. Clicks go through even while a call's
  window is in front.
- **Peaks**, in the title bar, chooses how the peaks show. Each label sits right above its peak, and where peaks crowd
  together a label goes higher, with an arrow straight down to its peak; the arrows never cross. Instead of labels it
  can show a box over the graph, or a list beside the screen that you can save for a spreadsheet.
- **Record** (⌘R) makes a GIF that starts 5 seconds before you pressed it, with the rest of the last 5 minutes
  there to drag back to. Trim it in the editor and play it up to 20 times faster, then save it or copy it straight into
  a chat. The peaks come along with the date and time, and the hold can start fresh at the GIF's first frame.
- **Band** sets the span in one click: FM radio, 433, 868 and 915 MHz, 2.4 GHz Wi-Fi, cellular and more, or a span you
  saved. **Custom Span** picks any span on a chart of the bands.
- **Pointer** and **Pen** are for calls: share the window in Teams, Zoom or Meet and everyone sees the red dot and what
  you draw. The pen's strokes fade by themselves.
- **The command line** (`tinysa-screen`) records GIFs, takes screenshots, sets the span and reads the peaks, with or
  without the app open. `tinysa-screen mcp` is an MCP server for AI agents.

![A GIF made by tinySA Screen: the 902–928 MHz band during an RFID inventory, its peaks labeled, the date and time ticking under the screen](docs/images/gif-915mhz-inventory.gif)

_The GIF tinySA Screen made of those same 12 seconds, under 1 MB. Each frame is the screen exactly as the analyzer drew
it, with the peaks labeled as they came in and the date and time ticking underneath._

## What it looks like

| | |
| --- | --- |
| ![902–928 MHz during an RFID inventory](docs/images/screen-915mhz-reader.png) | ![2.4 GHz with Wi-Fi](docs/images/screen-2400mhz-wifi.png) |
| **902–928 MHz**: an RFID reader hopping from channel to channel during an inventory. | **2.4 GHz**: Wi-Fi and Bluetooth bursts across the band, each a dash in the waterfall. |
| ![The cellular 850 MHz downlink](docs/images/screen-850mhz-cellular.png) | ![700 to 1000 MHz](docs/images/screen-700-1000mhz.png) |
| **865–895 MHz**: the cellular downlink, its LTE carriers as wide plateaus. | **700–1000 MHz**: the cellular bands at 700 and 850 MHz, and an RFID reader at 911 MHz. |

Screenshots straight from the app (⌘S): the analyzer's screen at twice its size, with the peak hold over it. Taken with
a tinySA Ultra+ (ZS406) on firmware v1.4-333, through a 20 dB attenuator and a 915 MHz antenna.

## Install

With [Homebrew](https://brew.sh):

```bash
brew install --cask tolgabalci/tap/tinysa-screen
```

That puts **tinySA Screen** in your Applications folder and `tinysa-screen` (the [command line](#the-command-line)) on
your `PATH`. `brew upgrade` brings new versions.

**Or download** `tinySA-Screen-<version>.zip` from the [latest release](https://github.com/tolgabalci/tinysa-screen/releases/latest),
unzip it and move **tinySA Screen** to your Applications folder. It's signed with a Developer ID and notarized by Apple,
so it opens like any other app.

**Or build it yourself** (with Xcode or its command line tools):

```bash
git clone https://github.com/tolgabalci/tinysa-screen.git
cd tinysa-screen
scripts/install.sh
```

That builds the app and puts it in `~/Applications`, where Spotlight finds it.

## What you need

- A Mac with macOS 13 Ventura or later (Apple silicon or Intel).
- A tinySA connected by USB. It's made and tested with a tinySA Ultra+ (ZS406). The other tinySA Ultra models share
  its firmware and should work the same way. The original tinySA (320 × 240 screen) should work too but hasn't been
  tried yet: [tell us](https://github.com/tolgabalci/tinysa-screen/issues) how it goes.
- Recent firmware. The live screen (`refresh on`) has been in the firmware since 2021. v1.4-252 (September 2026) or
  later also sends the whole screen quickly and fixes a console hang of earlier versions. Firmware without the live
  screen gets a picture after every sweep instead (not tried yet on such firmware). See
  [Updating the firmware](#updating-the-firmware).
- **NanoVNA (experimental)**: a NanoVNA-H or -H4 shows the same way, live with
  [DiSlord's NanoVNA-D firmware](https://github.com/DiSlord/NanoVNA-D) (where the tinySA's console and live screen come
  from), or a picture every half second with older firmware. Clicks, screenshots, GIFs and the presenting tools work;
  bands and the peak hold are for the tinySA's spectrum. It's built from NanoVNA-D's source but not tried on a NanoVNA
  yet. With a tinySA and a NanoVNA both connected, the tinySA is shown.

## Getting started

1. Connect the tinySA by USB and switch it on.
2. Open **tinySA Screen**. It finds the analyzer by itself, by its USB name, so no other serial device is touched.
3. In a call, share the window: in Teams, **Share › Window › tinySA Screen**; in Zoom, **Share Screen** and pick the
   window; in Meet, **Present › A window**. The window keeps updating while it's behind the call's own window.

### Using the analyzer with your mouse

The picture is the analyzer's touch screen. Click it and the tinySA reacts as if you tapped its glass. Hold the mouse
button to keep touching, to drag a marker along the trace, say, and a touch held half a second is a long press (on the
keypad, the erase key then clears the whole entry). A right-click, a two-finger click or a Control-click is a long press
without holding. Esc takes the analyzer back to its main screen: a number you're typing is cancelled, an open menu
closes, and so do the SD card's file browser and the keyboard for a name (nothing is renamed or saved). Clicks go
through even while the call's window is the active one.

One click is the app's own: the start frequency, at the left under the graph, opens **Custom Span** ([Bands](#bands))
instead of the analyzer's number keypad. ⌥-click for the keypad. The rest of that line is the analyzer's, as on the
tinySA itself: a click on the word STOP switches the line to center and span and back, and one on the stop frequency
picks it. Peak hold isn't drawn over a keypad or a menu that covers the graph.

When no live picture can come, a note over the picture says why: no tinySA on USB, another program using it, or the
analyzer lent to a program for a while. Quit tinySA Screen before you unplug the analyzer or hand it to another program
by hand, since it switches the analyzer's live screen off as it quits.

### Menus and keys

| Menu | Keys | What it does |
| --- | --- | --- |
| File › Save Screenshot | ⌘S | The analyzer's screen as a PNG, at its own size (twice that with the peak hold over it), named `tinySA <date> at <time>.png`, on the Desktop or in the folder the GIF editor last saved to |
| File › Record GIF | ⌘R | Records the screen, starting 5 seconds before you pressed it, until you stop it (⌘R again); Stop opens the editor ([Recording GIFs](#recording-gifs)) |
| File › Stop & Save Recording | ⌥⌘R | Stops and saves the GIF as it is, without the editor |
| Edit › Copy Screenshot | ⌘C | The screenshot, to paste anywhere |
| View › Actual Size, Double Size, Triple Size | ⌘1, ⌘2, ⌘3 | The window at one, two or three of the Mac's points per analyzer pixel |
| View › Send Clicks to the tinySA | ⌘K | Clicks become taps on the tinySA (on by default) |
| View › Back to the tinySA's Main Screen | Esc | Closes what's open on the analyzer's screen |
| View › Take the tinySA Back… | | Asks the program working through tinySA Screen to let go of the analyzer, and a minute later can end its hold ([Working with other programs](#working-with-other-programs)) |
| View › Keep the tinySA to Myself | | Programs' changes to the analyzer wait until you turn it off; what only looks at it goes on |
| View › Pointer | ⌘L | A red dot follows the mouse over the picture ([Presenting](#presenting)) |
| View › Pen | ⌘D | Draw on the picture; strokes fade after a few seconds |
| View › Replay | ⌫ | The last minutes kept, played in the window at up to 20×, then on to the live screen ([Replay](#replay)) |
| Reset (title bar) | | Sets the tinySA up as recommended: what Settings › Recommended Setup checks, only what differs ([The tinySA's setup](#the-tinysas-setup)) |
| Waterfall (title bar) | | The analyzer's waterfall on or off: on the tinySA, DISPLAY › WATERFALL ([The waterfall](#the-waterfall)) |
| Trace 1 to Trace 4 (title bar), View › Traces | | Each of the analyzer's traces off, live, or held, decaying or averaged (TRACE › CALC); Trace 1 stays live |
| View › Peak Hold | ⌥⌘P | The peak hold over the picture ([Peak hold](#peak-hold)) |
| View › Clear Peaks | ⌥⌘⌫ | Starts the peak hold over (also Clear Peaks in the title bar) |
| View › Hold Peaks For | | How long the peak hold keeps each level: 10 seconds to 24 hours (a minute unless you change it), or until cleared |
| View › Enter Full Screen | ⌃⌘F | The picture as large as the screen allows |
| Window › Zoom (or a double-click on the title bar) | | The window fills the screen, the picture as large as it fits; again, back as it was |
| Band › (a band) | | Sets the analyzer to sweep that band ([Bands](#bands)) |
| Band › Custom Span… | | Any span, picked on a chart of the bands in the analyzer's range |
| Band › Edit Band List… | | Your own bands, in your order, with lines between groups |
| Window › Float on Top | | Keeps the window above other apps' windows |
| tinySA Screen › Settings… | ⌘, | Recording, GIFs, the peak hold, the recommended setup, the band list, clicks and the pen |

## Peak hold

**Peaks** in the title bar holds the highest level the analyzer's live trace (the yellow one) reaches at each
frequency, as a cyan line over the picture, and points out the highest peaks with when each one came in. Its menu
chooses how they show, and ⌥⌘P turns it on and off:

- **Labels** (the default): the time, the frequency to the nearest megahertz and the level, right above
  each peak and centred on it: "11:09:21 / 911 MHz / −58 dBm". When a new peak comes up close to one that's labeled, its
  label goes higher, still centred, with an arrow straight down from the middle of the label. A label only moves aside,
  a little at first, then beside or below its peak, when there's no room above. An arrow always starts at the middle of
  a label's edge, and no arrow crosses another or runs behind a label. Labels stay put from one sweep to the next: one
  moves only to make room for a new peak, or to go back right above its own when there's room again. They keep off the
  held line where they can, and they're edged in orange so they're never mistaken for it (Settings › Peak hold › Label
  color chooses another colour).
- **Box**: a box over the graph, which finds itself an empty spot: the hold's period, then each peak by its number, in
  the order they came in. On the screen each number sits right above its peak, as a label would:

  ```
  Peak hold, last 1:00
  3  11:08:52 PM  906.17 MHz  −23 dBm
  1  11:09:21 PM  911.27 MHz  −55 dBm
  ```
- **List**: a list beside the screen of every peak since the app started, a row each with its number, time, frequency
  and level, its number right above its peak on the screen. The clock at the list's top orders it by time, the newest
  at the bottom and followed as they come; **dBm** orders it by level, the strongest at the top. A peak no longer held
  stays, grayed. Point at a row and its peak gets a ring on the screen. **Save** writes the list in the order shown,
  as a CSV file for a spreadsheet.
- **tinySA Markers**: the analyzer's markers on its highest peaks, with their readouts at the top of its
  screen, just as on the analyzer itself, and Peak hold off. As many as Settings labels, up to the
  analyzer's eight. They hold their peaks on the analyzer's trace 3, set to Max Hold (TRACE › CALC › MAX HOLD on the
  tinySA), which tinySA Screen starts over every Peak hold time, so the peaks go all at once rather than each a period
  after it came; Until Cleared keeps them until Clear Peaks. The analyzer's own Max Decay can't be set over USB. With
  trace 3 already on at the analyzer, or a program feeding the pictures, the markers follow the live trace instead and
  nothing is held. Choosing any of the others turns the analyzer's markers off again, so the two never show at once, and
  the menu always says which is on. Turn markers on at the analyzer while Peak hold shows, and Peak hold pauses from
  the first picture with the markers, and the menu says the analyzer's are on. The Peaks menu brings Peak hold back.
  Choose another while a program borrows the analyzer, and the markers go off once tinySA Screen has it back. A
  program feeding the pictures is told the choice: its markers show only when you choose these, and are all off while
  Peak hold shows. A program that neither follows the choice nor lends the analyzer keeps its own markers. Once it has
  failed to lend, this choice is grayed out until it lends the analyzer for a span (asked again a minute later), and
  Peak hold pauses while its markers show.

![tinySA Screen with the peak list beside the screen](docs/images/window-list.jpg)

**Clear Peaks**, next to Peaks while the hold is on (⌥⌘⌫), starts it over.

It's all done on the Mac, from the analyzer's screen after each sweep, so the analyzer's own traces, markers and
settings stay as they are, and it works on a feeding program's pictures too. The frequencies and levels come from the
screen's own labels (the span under the graph, the levels at its right), read with the Mac's text recognition. They're
as fine as the screen's pixels: a column of the graph (58 kHz across 26 MHz) and a row (half a decibel at 10 dB a
division). On a sweep that caught a reader's burst, the peak hold read 902.23 MHz and −23 dBm where the analyzer's own
marker said 902.231 MHz and −23.2 dBm.

A peak is a top that stands at least 6 dB above the valleys around it and above the trace's noise. Each keeps its
number while it's held, the way an analyzer's markers stay on their peaks: a higher one coming along doesn't renumber
the others, and a new peak takes the lowest number free. The analyzer's menus and keypads aren't taken for the trace.

- **How long**: each level stays a minute after the trace last reached it, then goes, the way a monitoring hold keeps
  the last minute. **View › Hold Peaks For** (or Settings › Peak hold time) makes that anything from 10 seconds to 24
  hours, or until cleared.
- **Its colour**: cyan, the one colour none of the analyzer's own traces use (they're yellow, green, red and magenta),
  so the held line never passes for one of them. Settings › Peak hold › Line color chooses another.
- **When the levels change**, by hand or by the analyzer's automatic reference level as strong signals come and go,
  what's held moves to the new scale and every peak keeps its number and time. A level above the new top stays at the
  top, as the analyzer draws it.
- **Another span** (a band chosen) starts the hold over. A menu opened over the labels for a while doesn't lose what
  was held.

Settings also chooses how many peaks to label (up to 20; past ten, the box lists them in two columns), and whether
the peaks' times are on a 24-hour clock (17:05:32). Screenshots show the peak hold while it's on, at twice the
screen's size so it can be read, and GIFs show it where it was on while recording. `tinysa-screen peaks` gives the same
peaks to scripts ([The command line](#the-command-line)).

## Replay

**Replay** in the title bar (⌫) plays back what you just missed, right in the window. tinySA Screen keeps the last 5
minutes of the screen in memory all the time (Settings › Recording › Keep in memory), and Replay plays them in the
picture's place: "5 minutes replay" in large letters as it starts, then each picture in turn at up to 20 times the speed
it came at (a minute in about three seconds), the peaks as the window showed them then (labels, a box, or the list's
numbers, whichever they were), and at the bottom, where "Live" comes as it ends, how fast it plays and how far behind
the live screen it is. It never plays faster than 20×, and where the Mac can't show the pictures that fast it plays them
as fast as it can, leaving none out. As it reaches the end of what was kept it goes on through the pictures that came while
it played, so it catches up with the live screen without missing any, and the window is live again. ⌫ again, Esc or a
click on the picture stops it there and goes back to the live screen. Nothing is saved: Record and Stop & Save make a
GIF of the same minute.

## Recording GIFs

**Record** in the title bar (⌘R) makes an animated GIF of the analyzer's screen, to paste into a chat or put in a
report. tinySA Screen keeps the last 5 minutes of the screen in memory all the time, so the GIF starts 5 seconds
before you pressed Record, and all of those minutes are there if what you wanted came earlier. While it records, the button turns
into **Stop** with the GIF's length so far.

**Stop** opens the editor in a window of its own, with the whole recording on a filmstrip and the GIF between two
yellow handles:

![The GIF editor: playing the recording with its peak labels, then the GIF's start dragged back](docs/images/editor.gif)

- **Drag the handles** to trim the GIF, or drag the start back into the dimmed part, the seconds kept from before you
  pressed Record. The picture shows the frame under the handle as the GIF will, date and time included. Hold ⌥ for finer
  steps, and double-click a handle to take it all the way to the recording's start or end.
- **Play** (Space, or a click on the picture) plays the GIF in a loop, as it will play.
- **The keys are QuickTime Player's**: ← and → move the playhead a frame (⇧ for a second), ⌥← and ⌥→ go to the GIF's
  start and end, I and O set the In and Out points (the GIF's start and end) at the playhead, and ⌘Z undoes. The top
  of the editor says so, and how far before Record the recording goes: 5 minutes unless you change it in Settings ›
  Recording, or less when the app hadn't been open that long.
- **The estimated GIF size**, at the top right above the GIF's choices, in large type: green under 2 MB, orange to
  10 MB, red past that. It stays in view however far the choices are scrolled, and it's worked out again when a choice
  changes the size noticeably: the trim, Resolution, Speed, Frames a second, the peaks shown or not, and the strip
  under the screen there or not.
- **Resolution**: Large (twice the screen, every pixel a 2 × 2 square, so the GIF isn't blurred where it's shown
  larger) or Actual (the screen's own size, a smaller file).
- **Speed**: from 1× to 20×, a minute at 10× playing in 6 seconds. **Show speed** puts it on the GIF ("20×"), so
  whoever watches knows it's sped up. Above 1×, **Frames a second** can bring the frame rate down for a smaller file.
- **Peaks**: None, Labels or Box, where the hold was on while recording. **New peak capture at the start**, on unless
  you uncheck it, starts the hold over at the GIF's first frame, as if you'd pressed Clear Peaks right then, so people
  watching see only the peaks that came in during the GIF. Unchecked, the hold carries on from the recording.
- **Peak hold time**: how long the GIF's peak hold keeps each level: 1 to 5 minutes, a minute apart, or the entire
  recording. It starts at the time chosen for the last GIF you saved; until you choose one, at the period the window
  had when you stopped (1 minute when that was shorter, the entire recording when it was longer or Until Cleared). The
  whole GIF uses it, even if you changed the window's period while recording. Clear Peaks pressed while recording still starts the GIF's hold over at that moment. The hold counts the
  recording's time, the clock under the screen, so a GIF that plays faster shows each peak for less: at 20×, a minute
  lasts 3 seconds.
- **Labels**, in a strip under the screen: the date, the time (to the second), the time into the GIF ("0:10 / 2:30")
  and a progress bar, each one optional.
- **Playing**: loop or play once, and a pause at the end before it plays again (3 seconds unless you change it).
  Played once, a GIF stops on its last frame with END OF RECORDING under it, so the pause is turned off.
- In a wide window the choices take two columns, and those that fit share a line, so there's less to scroll. In a
  tall window they go under the picture, in three columns or two, spread evenly and centered under it, so the picture
  can take the window's width.
- **Copy** (⌘C) puts the GIF on the clipboard to paste into a chat or an email; **Save** (Return) writes it, as `tinySA
  <date> at <time>.gif`, to the folder in **Save to**; **Cancel** (Esc) asks before it throws the recording away.
- Your choices are kept for the next GIF once you save or copy one: the next editor starts with them, all but the trim,
  and Stop & Save uses them. Cancel keeps none of the changes made. The peak hold time follows the window's until you
  choose one.

Hold ⌥ while recording and Stop becomes **Stop & Save**, which saves the GIF as it is without the editor (⌥⌘R too). A
recording stops by itself 5 minutes after Record and opens the editor, and quitting saves a recording that's running
or waiting in the editor.

**Last recording**, a link next to Record once you've made a GIF, opens the latest one to watch. It pulses for a few
seconds when a GIF is saved, so you can see where it went. While a GIF is being written it says Saving… (or Copying…)
instead, so it never opens the one before.

![A GIF made by tinySA Screen: the 2.4 GHz band with Wi-Fi, its peaks labeled, the date and time ticking under the screen](docs/images/gif-2400mhz-wifi.gif)

_A GIF from the editor: 15 seconds of the 2.4 GHz band, its peaks labeled as they came in, under 700 KB at the Large
size._

What's in a GIF:

- **The screen exactly**, as the analyzer drew it, in real time or as many times faster as you chose. The GIF moves on
  in tenths of a second, each the screen as it was then, so its seconds tick exactly a second apart in any player. No
  dithering and no blur: a tinySA's screen has fewer colours than a GIF can hold.
- **A strip under the screen**: on the right the day, date and time ("SAT, Nov 28, 2026   10:15:32 PM", as your Mac's
  language writes them); on the left a bar that fills as the GIF plays, with "0:10 / 2:30" in it. Through a second when
  no picture came from the analyzer, the times tick on in pink. Through the pause at the end, "END OF RECORDING" in red.
  A GIF that plays faster than it happened says how much, "20×", left of the date; with nothing under the screen, in
  the graph's top right corner, clear of the analyzer's level labels.
- **Small files**: only the rows of the screen that changed are stored, and a screen that keeps still costs nothing. A
  minute of a busy band takes about 550 KB at the Large size; with the analyzer's waterfall on, which changes every
  sweep, 3 to 6 MB.
- **Safe to post**: every image in the file is as wide as the GIF and has no transparent pixels, so forums that shrink
  GIFs frame by frame (groups.io does) still show the screen properly.

**Settings › Recording** (⌘,) sets how much is kept in memory (15 seconds to 10 minutes, or nothing; 5 minutes unless
you change it), how far before Record a GIF starts, and how long a recording runs at most after Record (1 to 10
minutes; 5 unless you change it), so a GIF can be up to 20 minutes long.

### Where files go

GIFs and screenshots go to the Desktop until you save a GIF somewhere else. The editor's **Save to** shows the folder:
type over it (a new folder is made when the GIF is saved), click **Choose…**, or drop a folder on it. The folder you
save a GIF in is kept, so the next editor starts with it, and Stop & Save and ⌘S save there too.

- A folder that's moved or renamed is followed.
- While the folder can't be found (on a drive that's unplugged, say) or can't be written to, the file goes to the
  Desktop and the window says so. A recording is never lost for want of its folder.
- Files are named after when they start and never replace each other: a second file from the same second gets " (2)".
- The command line writes where its `--output` says.

## The waterfall

The **Waterfall** button in the title bar turns the analyzer's waterfall on and off: its history of the band under the
graph, each sweep a line of colour scrolling down, the strongest signals brightest. The button is the analyzer's own
menu pressed for you; on the tinySA it's DISPLAY › WATERFALL (tap the screen for the menu), each tap there the next
size (small, big, biggest), then off. Its tooltip says so too. The button turns it on at the small size and presses
on through the sizes to turn it off, and shows whether it's on from the picture. It works over USB with a tinySA Ultra,
and not while a program holds the analyzer.

## The tinySA's setup

A tinySA has many settings that change what its screen shows, and some of them stop Peak hold from
working: a trace held or turned off, a measurement running, the analyzer paused or switched to its signal generator.
tinySA Screen looks after the ones it depends on, and puts the rest the way it recommends when you ask.

**Peak hold reads Trace 1.** It follows Trace 1, the yellow, as each sweep draws it, and programs' levels
(`data 2`) read it, so it's kept live: on, its calculation off (TRACE › CALC › OFF), not frozen. Whenever the tinySA is
found (the app opening, the analyzer plugged in) Trace 1 is made live without asking, and the window says so when it
wasn't. If it's changed at the analyzer afterwards, Peak hold goes off with a note and a **Make Trace 1 Live**
button, and the Trace 1 button shows a warning. Choosing Peak hold while it isn't live asks to make it live, and when
it's live again, Peak hold comes back by itself.

**Trace 1** to **Trace 4** in the title bar (and View › Traces) show each trace's mode, read from the analyzer as the
menu opens, and change it: **Off**, **Live**, **Max Hold**, **Max Decay**, **Min Hold**, **Average of 4**, **Average of
16**, **Average** and **Quasi-Peak**, as the analyzer's TRACE › CALC menu has them. A hold chosen again starts over.
Trace 1's menu shows its mode without changing it. Trace 2's marks **Max Decay (Recommended)**: the green holds each peak
for a moment, then lets it fade, so recent signals stay in sight beside the live trace. Traces 3 and 4 are yours (Trace 3
holds tinySA Markers' peaks while Peaks has them). Each tooltip says where the setting is on the tinySA.

A double-click on the title bar (or Window › Zoom) fills the screen with the window, the picture as large as it fits
(black either side on a wide screen), the list beside it while it's shown; another puts the window back as it was.
Dragging an edge or a corner keeps the picture's shape; once the window is as tall as the screen it can still be dragged
wider.

In a narrower window the title bar's buttons give way in steps, as far as each window needs and back as it widens,
never into a » menu: **Clear Peaks** says **Clear**, the Trace buttons say **T1** to **T4**, then the four become one
**Traces** button (each trace's menu in it), the window's title goes, and then the buttons show their pictures alone,
one at a time: Reset, Clear, Band, Replay, Record (its **Last recording** link saying **GIF**), Traces, and at the
narrowest (Actual Size) Peaks. Each tooltip says what its button does.

**Reset** in the title bar (also first in each Trace menu and in View › Traces) sets the tinySA up as recommended,
changing only what differs, and says what it changed. Settings › **Recommended Setup** chooses what it sets:

| Setting | Recommended | On the tinySA |
| --- | --- | --- |
| Trace 1 | Live, always: on, CALC OFF, not frozen, no SUBTRACT | TRACE › TRACE 1 › ENABLE, CALC › OFF |
| Trace 2 | Max Decay | TRACE › TRACE 2 › CALC › MAX DECAY |
| Traces 3 and 4 | Off, their calculation off | TRACE › TRACE 3 (4) |
| Waterfall | Small (each tap of WATERFALL the next size: small, big, biggest, off) | DISPLAY › WATERFALL |
| MEASURE | Off | MEASURE › OFF |
| Markers | Off (but for Peaks › tinySA Markers) | MARKER |
| Sweeping | Not paused, TRIGGER on AUTO | PAUSE; TRIGGER |
| Mode | Spectrum analyzer, not signal generator | MODE |
| Levels | dBm | LEVEL › UNIT |
| Zero span | Off: the last span tinySA Screen saw, or 0–800 MHz | FREQUENCY |
| Ref level | Auto (set by hand, it can leave the trace above or below the graph) | LEVEL › REF LEVEL › AUTO |

The first time the tinySA is found each launch, tinySA Screen compares it with the checked items and, if any differ,
lists them and asks whether to set them up. **Don't ask again** stops the question (Settings › Recommended Setup ›
Check setup at launch turns it back on).

What tinySA Screen tells from the tinySA:

- **MEASURE** is read from the screen's left panel, which names the measurement running (OIP3, CP, SNR, PASS…). Its
  markers don't switch Peaks to tinySA Markers: the window says MEASURE is on, with **Turn MEASURE Off**, and
  Peak hold pauses while its markers show. A measurement that averages Trace 1 (OIP3, SNR, THD and others
  put it in AVER 4) turns the peaks off, and the note names it. Many measurements set the analyzer's span, reference
  level and traces for themselves, and turning them off doesn't put those back: the note after Turn MEASURE Off says
  what still differs, for Reset, and Band sets the span you want.
- **The signal generator** (MODE › OUTPUT) draws no spectrum and sends no new screen, so the window says why its
  picture isn't updating, with **Switch to Spectrum Analyzer**, which then sets up the rest as Reset does. Going back sets
  the analyzer to its own defaults first (a span of 0 to 800 or 900 MHz among them), as the tinySA itself does.
- **Paused**, or a **trigger** armed (NORMAL or SINGLE): the panel says PAUSED or ARMED, and Reset sets the tinySA
  sweeping again without starting its held traces over. While it's paused, the Waterfall button isn't pressed (the
  tinySA's WATERFALL button is SINGLE SWEEP then).

TRACE › SUBTRACT on Trace 1 (Trace 1 shown less another trace) is told by the panel's "Norm." and counts as Trace 1
not being live. So does TRACE › FREEZE on Trace 1: the console can't say so, but the window sees the yellow stay put to
the pixel through four sweeps while the waterfall and the green go on, about 2 seconds after the menu closes. A
reference level set by hand is drawn green in the panel (white on AUTO). Other settings tried on the tinySA, and what
they do here:

- Scale (1 or 2 dB a division), fewer sweep points, DISPLAY › DRAW LINE, EXT GAIN: the screen's labels and levels are
  read as shown, so peaks follow them.
- DISPLAY › ROTATE DISPLAY turns only the tinySA's own screen: what it sends is the right way up.
- DISPLAY › LOCK DISPLAY can't be told from the console or the screen: clicks in the window don't reach the tinySA
  while it's on (DISPLAY › LOCK DISPLAY again unlocks it).
- A frozen Trace 2, 3 or 4 can't be told (Reset unfreezes Trace 1 every time), nor TRACE › NORMALIZE. Nor can a
  frozen Trace 1 when nothing else on the graph moves (the waterfall off and the other traces off), while a sweep
  takes over a second (its progress line drawn under the graph), or with the app closed (the command line alone).
- DISPLAY › BIG NUMBER shrinks the graph as the waterfall does, so tinySA Screen takes it for the waterfall (the
  Waterfall button turns it off as it presses through the sizes). If the picture still looks wrong, the tinySA's own
PRESET › LOAD DEFAULTS sets everything back (it replaces its startup preset too).

Programs get the same setup: a screenshot, a recording, peaks or levels from the command line or MCP first sets up
what differs, unless they say `--no-reset` (MCP: `"reset": false`). A program's session that changes the analyzer's
settings itself (`send`) keeps them. Peaks and levels always get Trace 1 live. The reply's `setUp` lists what was set.
Within a session, the setup is put right from what tinySA Screen already knows (it reads the tinySA again whenever its
own menu closes, and follows the commands sent), never by reading it or pressing the waterfall in the middle of the
program's work, which would cut the sweeps it reads. With the command line alone (the app not running), the setup is
read as the session opens, before the session says hello, so never in the middle of the program's work either.

## Bands

The **Band** menu, in the title bar and the menu bar, sets the analyzer to sweep a band in one click: FM radio,
airband, marine VHF, the 2 m and 70 cm amateur bands, 433 MHz, 868 MHz (Europe) and 915 MHz (Americas) for LoRa and
RFID, 2.4 GHz and 5 GHz Wi-Fi, cellular 700–900 MHz, ADS-B and GPS. **Back to** returns to the span the analyzer had
before the first band you chose.

**Custom Span** (or a click on the start frequency under the analyzer's graph) shows the analyzer's whole range
as a chart of the bands in it, from AM radio to Wi-Fi, colored by what they're for: broadcast, aviation, marine,
amateur, LoRa, RFID and ISM, cellular, navigation, Wi-Fi, two-way radio and science. Point at a band to read what uses
it. The span sits between two yellow handles, as in the GIF editor; drag them, and each one snaps to the edge of a band
it nears and lets go once you drag on past. Hold ⌘ or ⌥ as you drag to place a handle anywhere, without snapping. Drag
between the handles to move the span whole, or click a band to take it. **Width** buttons make the span 1 MHz to 2 GHz
wide around its center, in one click. Below the chart, the span's start and stop, or its center and width: drag a box
left or right to change it (⇧ faster, ⌥ finer), or click it and type. A number alone is GHz under 10 and MHz from 10
(`2.4` is 2.4 GHz, `915` is 915 MHz); kHz only when you write it (`100 kHz`).

The bar along the top is the analyzer's whole range, and its white box is the part the chart below shows: drag the box
along, or click elsewhere on the bar. Pinch or scroll on the chart to zoom in and out, and drag outside the yellow span
to move along. ← and → move a line along the chart (⇧ faster, ⌥ finer), and I and O set the start and stop at it, as in
the GIF editor. Buttons show a stretch of the range at once, chips hide or show each kind of band, and the region switch
shows the Americas' bands, Europe's, or both. **Set Span on tinySA** sweeps the span; **Save as Band** adds it to the
Band menu under a name, and the picker stays open for the next one (Cancel becomes Close). The chart covers what your
analyzer reaches, by its model: a tinySA Ultra+ goes further than a tinySA.

![Custom Span: the chart from 800 MHz to 1 GHz, the span 902–928 MHz between yellow handles, and the 915 MHz ISM band pointed at, with what uses it](docs/images/custom-span.png)

**Edit Band List** is the Band menu laid out to change: rename a band, type its frequencies or pick them on the chart,
add bands and lines between groups, drag them into order, remove them, or go back to the built-in bands. A band just
added has its name selected, ready to type over. **Save Current
Span as a Band** puts the span the analyzer sweeps now at the top of the list.

A band sets only the span, the analyzer's start and stop. Its other settings stay as they are, and the ones it works
out from the span (resolution bandwidth, sweep time) follow, just as when you set the span on the analyzer. Bands need
a tinySA Ultra on USB here. When a program feeds its pictures, tinySA Screen borrows the analyzer from it for the few
seconds a band takes, as any program can, and the program carries on at the new span.

## Presenting

Two buttons at the left of the title bar's buttons help you talk people through what's on the screen:

- **Pointer** (⌘L): a red dot follows the mouse over the picture. A call doesn't always show your cursor, and when it
  does it's small; the dot is part of the picture, so everyone sees it. A click makes a ring around the spot.
- **Pen** (⌘D): drag to draw on the picture, to circle a peak, say. Each stroke fades away after three seconds
  (Settings changes how long), so there's nothing to clean up.

While either is on, clicks point or draw instead of tapping the analyzer; click its button again, or press Esc, to stop.
Neither goes into screenshots or GIFs. **Window › Float on Top** keeps the window above other apps' windows, for when
you share your whole screen.

## The command line

The app is also a command-line tool, for scripts, automated tests and AI agents. Homebrew puts it on your `PATH`;
otherwise link it once:

```bash
ln -s "/Applications/tinySA Screen.app/Contents/MacOS/tinysa-screen" /usr/local/bin/tinysa-screen
```

```bash
tinysa-screen record --seconds 30 --output band.gif     # record 30 seconds from now (as long as you like)
tinysa-screen record -s 600 --speed 20 -o hour.gif      # ten minutes that play in 30 seconds, "20×" on them
tinysa-screen capture --seconds 15 --output last.gif    # the last 15 seconds the open app kept
tinysa-screen screenshot --output screen.png
tinysa-screen record -s 20 --start 2.4G --stop 2.4835G -o wifi.gif   # a given band, then the span put back
tinysa-screen sweep --start 902M --stop 928M            # set the span (sweep alone reads it)
tinysa-screen peaks --seconds 30 --json                 # the highest peaks over 30 seconds, read from the screen
tinysa-screen peaks --until-above -50 --timeout 60      # wait for a signal
tinysa-screen trace --sweeps 100 --csv > sweeps.csv     # each sweep's levels, as it's drawn
tinysa-screen send 'marker 1 off' sweeptime             # the analyzer's own console commands
tinysa-screen session --hold -- ./survey.sh             # a script working through tinySA Screen, holding the tinySA
tinysa-screen status --json                             # what it sees, for programs
```

With the app open, the app does the work and its window says who's recording; without it, the command works on its
own and shares the analyzer the same way. Results come back as a line of text, or of JSON with `--json`, and a failure
says its kind (`tinysa-screen: [busy] …`, exit status 3 for "try again later"). `tinysa-screen help COMMAND` gives
each command's options and examples. For AI agents, `tinysa-screen mcp` is an MCP server
(`claude mcp add tinysa-screen -- tinysa-screen mcp`): [docs/MCP.md](docs/MCP.md) has its tools and the limits you set.

A GIF from the command line has everything the strip can say, and tinySA Screen's peaks held over the screen as the
window holds them (Settings › Peak hold), unless told otherwise: `--no-date`, `--no-time`, `--no-elapsed`,
`--no-progress`, `--no-speed-label` and `--no-peaks` turn each off (`--no-strip`, the whole strip). A recording's peaks
build up for the whole recording, none fading, unless `--peak-hold S` says how long each level stays; the reply lists
every peak it held. [docs/COMMAND-LINE.md](docs/COMMAND-LINE.md) has every command and option, and the socket the app
answers on, for other languages.

## Working with other programs

A tinySA's USB console talks to one program at a time. tinySA Screen lets programs work through it (a session), shares
the analyzer with tools that must own it, and answers programs that ask it for GIFs; each takes a few lines in any
language. [docs/SESSIONS.md](docs/SESSIONS.md) and [docs/INTEGRATION.md](docs/INTEGRATION.md) have the details, and
there are Python helpers in [integrations/python](integrations/python), Python's `Session` among them.

- **Borrowing.** A script that needs the analyzer for a while writes its process ID and name to `~/.tinysa-busy`.
  tinySA Screen lets go within about half a second, says who has the analyzer, and takes it back when the file is gone.

  ```bash
  echo "$$ my-script" > ~/.tinysa-busy   # tinySA Screen lets go of the tinySA
  # ... use the tinySA ...
  rm ~/.tinysa-busy                      # and takes it back
  ```

  ![tinySA Screen while a script has borrowed the analyzer](docs/images/window-lent.jpg)

- **Feeding.** A program that keeps the analyzer all day (a monitor or a logger) can show its screen in the window
  instead: while tinySA Screen is open, the program writes the screen as a PNG, plus a few words about what it's doing,
  to a folder the app watches. tinySA Screen then shows those pictures and leaves the analyzer to it, borrowing it only
  for the moment a band or span you choose takes (or the analyzer's markers, when the program can't turn them off).
  Recording works on fed pictures too, clicks reach the analyzer through the program when it passes them on, and a
  program that follows the window's choice keeps the analyzer's markers off while tinySA Screen shows its own peaks.
- **Asking.** A program can ask the open app for a GIF, a screenshot or its status, through the
  [command line](#the-command-line) or the socket behind it.
- **Working through tinySA Screen.** A program can use the analyzer through tinySA Screen rather than take it over:
  its console commands, its pictures and GIFs, with the window open or closed. The window shows what it does and names
  it in the title bar with what it's doing ("record.py is using the tinySA: step 3 of 9"). While it holds the
  analyzer, the window's controls that would disturb it are locked, each saying why: clicks on the picture, Escape,
  the Band menu, Custom Span's Set. You still come first: **View › Keep the tinySA to Myself** makes programs wait
  until you let go (the title bar names who's waiting), and **View › Take the tinySA Back…** asks the program to let
  go, and a minute later can end its hold.

## How it works

tinySA Screen speaks the analyzer's USB console, as a terminal would. When it connects, it turns off any live screen a
crashed viewer may have left on, asks for the firmware version and the model, captures the whole screen (`capture rle`,
the screen packed into about 30 KB), then sends `refresh on`. From then on the analyzer sends every region it draws, as
it draws it, and the app paints the regions onto its copy of the screen. Clicks go back as `touch x y` and
`release x y`. GIFs come from the app's own encoder: a frame once each sweep is drawn, in its exact colours, only the
rows that changed, compressed with GIF's LZW. [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md) goes into the formats, the
peak hold and the GIFs.

## Troubleshooting

| What you see | What to do |
| --- | --- |
| "No tinySA found. Connect it with a USB cable and switch it on." | Check the cable (a charging-only cable doesn't carry data) and the switch on the analyzer. |
| "The tinySA is in use by another program" | Quit that program (another viewer, a terminal, NanoVNA-Saver or QtTinySA), or have it [borrow](docs/INTEGRATION.md#borrowing) the analyzer. |
| "The tinySA doesn't answer over USB." | Switch the analyzer off and on. Firmware before v1.4-223 could leave its console unable to answer after hours of use; [update it](#updating-the-firmware). |
| The analyzer's own screen froze after tinySA Screen crashed | Open tinySA Screen again (it turns the analyzer's live screen off as it connects), or switch the analyzer off and on. |
| The peaks went off, and Trace 1 shows a warning | Trace 1 isn't live on the tinySA: **Make Trace 1 Live** (the note, or Trace 1's menu), or choose Peaks again. [The tinySA's setup](#the-tinysas-setup) |
| The picture stands still | The tinySA is paused, waiting for a trigger, or a signal generator: **Reset** sets it sweeping as a spectrum analyzer. |
| The peaks all went at once | The hold starts over when the span changes, on Clear Peaks, or when its period changes. The app logs why: `/usr/bin/log show --predicate 'subsystem == "io.github.tolgabalci.tinysa-screen"' --last 1h` (the full path, since zsh has a `log` command of its own). |
| macOS says the app "can't be opened" | Only versions before 1.1.0, which weren't notarized: right-click › Open the first time, or System Settings › Privacy & Security › Open Anyway. |

### Updating the firmware

The tinySA's maker publishes each firmware release in the [tinySA4 download folder](https://athome.kaashoek.com/tinySA4/DFU/)
(the Ultra models) with its changelog, and explains how to install it on the [tinySA wiki](https://tinysa.org/wiki/).
From v1.4-252 on, the analyzer can also update itself from its SD card (STORAGE › MORE › UPDATE FIRMWARE).

## Contributing

Bug reports, ideas and pull requests are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). Reports about tinySA models
and firmware versions this hasn't been tried with are especially useful.

## Acknowledgments

- The [tinySA](https://tinysa.org) is designed by Erik Kaashoek. Its firmware ([on GitHub](https://github.com/erikkaashoek/tinySA))
  has the live screen and touch commands this app uses, made for the Windows app tinySA-App.
- `capture rle` sends the screen in the RLE8 format of DiSlord's NanoVNA-D firmware.

tinySA Screen is an independent project, not made or endorsed by the makers of the tinySA.

## License

[MIT](LICENSE) © 2026 Tolga Balci
