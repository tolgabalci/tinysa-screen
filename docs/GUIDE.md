# Using tinySA Screen

Every menu, key and setting of the window, in detail. The [README](../README.md) has the overview, the
[command line](../README.md#the-command-line) and the [MCP server](../README.md#the-mcp-server).

## Getting started

1. Connect the tinySA by USB and switch it on.
2. Open **tinySA Screen+**. It finds the analyzer by itself, by its USB name, so no other serial device is touched.
3. In a call, share the window: in Teams, **Share › Window › tinySA Screen+**; in Zoom, **Share Screen** and pick the
   window; in Meet, **Present › A window**. The window keeps updating while it's behind the call's own window.

### Firmware and other analyzers

- The live screen (`refresh on`) has been in the tinySA's firmware since 2021. v1.4-252 (September 2026) or later also
  sends the whole screen quickly and fixes a console hang of earlier versions. Firmware without the live screen gets a
  picture after every sweep instead (not tried yet on such firmware).
- The original tinySA (320 × 240 screen) should work too but hasn't been tried yet.
- **NanoVNA (experimental)**: a NanoVNA-H or -H4 shows the same way, live with
  [DiSlord's NanoVNA-D firmware](https://github.com/DiSlord/NanoVNA-D) (where the tinySA's console and live screen come
  from), or a picture every half second with older firmware. Clicks, screenshots, GIFs and the presenting tools work;
  bands and the peak hold are for the tinySA's spectrum. It's built from NanoVNA-D's source but not tried on a NanoVNA
  yet. With a tinySA and a NanoVNA both connected, the tinySA is shown.

### Using the analyzer with your mouse

The picture is the analyzer's touch screen. Click it and the tinySA reacts as if you tapped its glass. Hold the mouse
button to keep touching, to drag a marker along the trace, say, and a touch held half a second is a long press (on the
keypad, the erase key then clears the whole entry). A right-click, a two-finger click or a Control-click is a long press
without holding. Esc takes the analyzer back to its main screen: a number you're typing is cancelled, an open menu
closes, and so do the SD card's file browser, the keyboard for a name (nothing is renamed or saved) and the tinySA
Ultra's Version screen. While another app is in front (a call's window, say), the first click on the picture only
brings tinySA Screen forward, and the next one taps. Held still, or a right-click, it does no more. A drag from it is
the same drag as in the window in front: from a marker or the trigger line it moves them on the tinySA, on its menus,
forms and keypads it slides the value (touched where you pressed, once you've moved), with the pen on it draws, and
elsewhere on the graph it moves the window.

**Dragging on the picture.** Drag anywhere on the tinySA's graph to move the window: the grid, the panel at the left,
the readouts at the top, and the frequencies and the waterfall under the grid. A marker (its numbered symbol, or a
trace at its point) and the trigger line still move on the tinySA when you drag them, as on the tinySA itself: a press
within 20 of its pixels of a marker's point, or 10 rows of the trigger line, goes to it at once. Anywhere else on the
graph, a press waits until you let go or move: a click taps the tinySA as you let go, which does what a touch there
would, and a press held still for half a second is a touch held, as before. On the tinySA's menus, keypads and other
screens, a drag goes to the tinySA as before (it slides a value in a form, say). With Send Clicks to the tinySA off, a
drag anywhere on the picture moves the window, and the pointer and the pen keep their own drags. The empty space
around the picture, in the margins beside it and above and below it where the window is taller, moves the
window with any tool and from the first click too. A click there does nothing. The side list's empty space moves the
window the same way: below its last row, and in its header around the controls. A click below the rows takes the
highlight away.

One click is the app's own: the start frequency, at the left under the graph, opens **Custom Span** ([Bands](#bands))
instead of the analyzer's number keypad. ⌥-click for the keypad. The rest of that line is the analyzer's, as on the
tinySA itself: a click on the word STOP switches the line to center and span and back, and one on the stop frequency
picks it. Peak hold isn't drawn over the tinySA's keypads, forms and file browser, nor over a screen of the tinySA's
with no graph on it (CONFIG › VERSION, say: click the picture to close that one). What it holds is kept meanwhile, with
the side list's rows, and comes back with the graph, less what Peak hold time let go in the meantime. With the tinySA's
menu open it carries on and is drawn up to the menu's edge: a label the menu covers half of shows its other half.

Turning **View › Send Clicks to the tinySA** on or off (⌘K) says so over the picture, and while it's off a click on the
picture says so. Clicks are never sent to the tinySA's touch calibration screen (CONFIG › TOUCH CAL): the tinySA would
store a click there as a calibration point and save a wrong calibration, so touch its marks on the tinySA itself. The
window says so, and clicks go through again once that screen is gone.

When no live picture can come, a note over the picture says why: no tinySA on USB, another program using it, or the
analyzer lent to a program for a while. A click on a note isn't sent to the tinySA. Quit tinySA Screen before you
unplug the analyzer or hand it to another program by hand, since it switches the analyzer's live screen off as it
quits. A quit answers any question tinySA Screen has open with Cancel, or Not Now, and goes on. While programs use the
tinySA, it asks about them first.

While a program works through tinySA Screen, the title bar names it and what it's doing. While it holds the tinySA,
clicks on the picture, Esc, Band, Custom Span's Set, Reset, the Trace menus, Make Trace 1 Live, Max Decay, Waterfall
and tinySA Markers are locked, and each says which program has the tinySA. **View › Take the tinySA Back…** ends its
hold. While you record, a program whose session started after you pressed Record waits to change the tinySA, and the
title bar says it's waiting for your recording. With a program feeding the pictures, clicks reach the tinySA only if
that program passes them on.

### Typing a value on the tinySA's keypad

When the tinySA's number keypad is open (FREQUENCY › CENTER, LEVEL › REF LEVEL, any value it asks for), type the value
on the Mac's keyboard and press Return, or Enter on the number pad. As you type, the value shows on the keypad's line in
the tinySA's own digits, where the tinySA shows what's typed on its keys. Return sets it and closes the keypad, as the
keypad's own ×1 key does. Or finish with a click on a unit key in the window, as on the tinySA. Type 52 and click M for
52 MHz.

- Digits, a period (or a comma), and a minus on a keypad that has one.
- A unit letter last, one the keypad has a key for: G, M and k for a frequency (m is taken for M there), m and µ (⌥M,
  or u) for a level, m for a time, n, µ and m on SCALE. Case doesn't matter. A unit you type waits for Return, so a
  wrong one can still be erased.
- With no unit the value is the ×1 key's, as on the tinySA: 52 on a frequency keypad is 52 Hz. Type 52M for 52 MHz.
- Once you've typed, the keypad's keys in the window work on your value. Digits, the period, the minus and the erase
  key change it, and a unit key, ×1 or ENT sets it with its own unit, in place of one you typed. A click on a blank key
  or on the line does nothing, as on the tinySA.
- Keys you click before you type count. Click 5, type 2 and press Return for 52. Until you type, clicks go to the
  tinySA as ever.
- ⌫ erases the last character. With nothing typed, it's the keypad's own erase key.
- Return with nothing typed sets what the tinySA's line shows, as ×1 does.
- Esc cancels, as always.
- A character the keypad has no key for, a second period or a 13th character beeps. So do Return on an empty line, and
  keys in the 3 seconds after a click that closes the keypad, such as on M.
- If the value is changed on the tinySA itself while you type, the window drops what you typed, shows the tinySA's
  value and says so. Typing goes on from it.

A value out of the tinySA's range does what it does when typed on its own keys. Typing needs a tinySA Ultra on USB with
firmware v1.4-109 or later, and Send Clicks to the tinySA on. It isn't sent through a program that feeds the pictures,
nor while a program holds the tinySA. The keyboard for a name still takes clicks only. Screenshots and recordings show
the tinySA's own screen, without the value you're typing.

### Menus and keys

| Menu | Keys | What it does |
| --- | --- | --- |
| File › Save Screenshot to Desktop (or the folder's name) | ⌘S | The analyzer's screen as a PNG, at its own size (twice that with the peak hold over it), named `tinySA <date> at <time>.png`, on the Desktop or in the folder the GIF editor last saved to. It plays the Mac's screenshot sound and flashes the picture |
| File › Record GIF | ⌘R | Records the screen, starting 5 seconds before you pressed it, until you stop it (⌘R again); Stop opens the editor ([Recording GIFs](#recording-gifs)) |
| File › Stop & Save Recording | ⌥⌘R | Stops and saves the GIF as it is, without the editor |
| File › Stop & Copy Recording, or Copy Last Recording | ⌥⌘C | Copies the recording. While one is running it stops and copies the GIF as it is, without the editor, to paste into a chat or an email. Otherwise it copies the last recording's GIF |
| File › Open Last Recording | ⌘O | The latest GIF, to watch (**Last recording** in the title bar) |
| File › Close | ⌘W | Closes the window and quits tinySA Screen. While programs use the tinySA, it asks first, and quits once they've all gone |
| Edit › Copy Screenshot, or Copy 3 Rows | ⌘C | Copies what's selected: the side list's highlighted rows while there are some, as the list's own Copy does, else the screenshot, to paste anywhere, with the same sound and flash |
| View › Actual Size, Double Size, Triple Size | ⌘1, ⌘2, ⌘3 | The window at one, two or three of the Mac's points per analyzer pixel |
| View › Send Clicks to the tinySA | ⌘K | Clicks become taps on the tinySA (on by default) |
| View › Back to the tinySA's Main Screen | Esc | Closes what's open on the analyzer's screen |
| View › Take the tinySA Back… | | Asks the program working through tinySA Screen to let go of the analyzer. A minute later the item becomes **End &lt;name&gt;'s Hold…**, which ends it ([Other programs](../README.md#other-programs)) |
| View › Keep the tinySA to Myself | | Programs' changes to the analyzer wait until you turn it off; what only looks at it goes on |
| View › Pointer | ⌘L | A red dot follows the mouse over the picture ([Presenting](#presenting)) |
| View › Pen | ⌘I | Draw on the picture; strokes fade after a few seconds |
| View › Replay | ⌫ | The last minutes kept, played in the window at up to 20×, then on to the live screen ([Replay](#replay)). While the tinySA's number keypad is open, ⌫ erases instead ([Typing a value](#typing-a-value-on-the-tinysas-keypad)) |
| View › Max Decay | ⌘D | The analyzer's Max Decay trace shown or hidden (also Max Decay in the title bar): on the tinySA, TRACE › TRACE 2 › ENABLE ([The tinySA's setup](#the-tinysas-setup)) |
| View › Waterfall | ⌥W | The analyzer's waterfall on or off: on the tinySA, DISPLAY › WATERFALL ([The waterfall](#the-waterfall)) |
| View › Reset tinySA Setup | ⌃⌘R | Sets the tinySA up as recommended: what Settings › Recommended Setup checks, only what differs ([The tinySA's setup](#the-tinysas-setup)) |
| Trace 1 to Trace 4 (title bar), View › Traces | | Each of the analyzer's traces off, live, or held, decaying or averaged (TRACE › CALC); Trace 1 stays live |
| View › Peak Hold | ⌘P | The peak hold over the picture ([Peak hold](#peak-hold)) |
| View › Clear Peaks | ⌘⌫ | Starts the peak hold over (also Clear Peaks in the title bar and last in the Peaks menu) |
| View › Hold Peaks For | | How long the peak hold keeps each level: 10 seconds to 24 hours (a minute unless you change it), or until cleared |
| View › Enter Full Screen | ⌃⌘F | The picture as large as the screen allows |
| Window › Zoom (or a double-click on the title bar) | | The window fills the screen, the picture as large as it fits; again, back as it was |
| Band › (a band) | | Sets the analyzer to sweep that band, checked while it's the one being swept ([Bands](#bands)) |
| Band › Back to … | | Returns to the span the analyzer had before the first band you chose |
| Band › Custom Span… | | Any span, picked on a chart of the bands in the analyzer's range |
| Band › Save Current Span as a Band… | | Asks for a name, then puts the span the tinySA sweeps now at the top of the Band menu |
| Band › Edit Band List… | | Your own bands, in your order, with separators between groups |
| Window › Float on Top | | Keeps the window above other apps' windows |
| Help › Keyboard Shortcuts | | Every shortcut, grouped: the window's, the recording editor's, Custom Span's and Edit Band List's |
| Help › tinySA Screen+ on GitHub | | The project's page |
| Help › Working with Other Programs | | How programs share the tinySA with tinySA Screen |
| tinySA Screen+ › Settings… | ⌘, | The appearance (the theme and its colour), recording, GIFs, the peaks and the side list, the recommended setup, the band list, and clicks and the pen. ↑ and ↓ move through its sections |

## Peak hold

**Peaks** in the title bar holds the highest level the analyzer's live trace (the yellow one) reaches at each
frequency, as a cyan line over the picture, and points out the highest peaks with when each one came in, 15 of them
to begin with (Settings › Peaks › Number of peaks, and the GIF editor has its own). Its menu chooses how they show,
and ⌘P turns it on and off. Each choice has its key: None ⌥0, Labels ⌥L, Box ⌥B, Custom Labels… ⌥C, tinySA Markers ⌥M
and Side List ⌘B. They're in View › Peaks too.

- **Labels** (the default): the time, the frequency to the nearest megahertz and the level, right above
  each peak and centred on it: "11:09:21 / 911 MHz / −58 dBm". When a new peak comes up close to one that's labeled, its
  label goes higher, still centred, with an arrow straight down from the middle of the label. A label only moves aside,
  a little at first, then beside or below its peak, when there's no room above. Labels can go above the screen when
  that's their best spot, and when they crowd near the top, the screen moves down or shrinks a step to make room
  (Settings › Peaks › Allow label overflow, on by default; off, they stay on the screen). An arrow always starts at the middle of
  a label's edge, and no arrow crosses another or runs behind a label. Labels stay put from one sweep to the next: one
  moves only to make room for a new peak, or to go back right above its own when there's room again. They keep off the
  held line where they can, and they're edged in the theme colour (Settings › Appearance › Theme color, your Mac's
  own unless you choose another) so they're never mistaken for it (Settings
  › Peaks › Label color chooses another colour, orange among them, and a GIF or screenshot keeps the colour it was made
  with). Their edges and arrows are a little translucent, as their backgrounds are, so a trace under one stays in
  sight. Peaks that would read alike, at the same MHz and dBm, get one label, with the time the signal began.
- **Labels leaving** stay where they were and fade out whole, box, words and arrow, beneath the labels shown, so you
  have a moment to see what left. The graph can show a few more labels than Number of peaks while they fade. A label
  missing from the graph for two sweeps or less, and never less than a second and a half, hasn't left: it's itself as it
  comes back, with no sound, so a slow sweep's blink is never a leave. A label that comes back as it fades is itself
  again. It fades from the moment it leaves, together with any that leave with it, over as long as a new label's light
  takes (4 s, and less in Replay and GIFs played faster, down to 2 s at 20×), in the window, in Replay and in
  recordings, the command line's too. A GIF dissolves it, its pixels thinning out, which keeps its colours.
- **Sounds**: with Peak sounds on, a sound for each label that comes on the graph, one at a time, so you hear and see
  each together. They follow the labels, never the side list. With tinySA Markers, which draws no labels, they follow
  the markers: an enter sound as a marker lands on a signal, and one leave sound for the signals the markers leave
  together, as for labels. Labels that leave the graph together leave with one leave
  sound, at once, whatever else plays, and fade with it. Labels that leave while it plays stay as they were until it
  has finished, then leave together with one sound of their own, and one back by then stays. A sound on its own starts when the one before has finished, a quarter of
  a second after it at the least, and rings out. A new label shows at once, dim, its box solid and its edge and words
  faint, and lights as its sound starts. The Mac's sounds and the app's short ones start their label's light, which runs
  its usual course. The sonar's sounds time the light: a new label lights up on its ping's strike, holds, and fades out
  as the ping rings down, settled as it ends, in the usual shape of a wash. Each plays one of its versions, each with
  its own echo, a touch different in pitch and level from the last. A label that leaves before its sound's turn never
  has a sound. None is skipped: while a sound waits as another plays, they catch up in runs of two to five quicker ones,
  mostly two or three, each followed by one at the natural pace, until none waits. A quick sonar ping starts under a
  second after the one before, which rings on under it. A part whose sound is None has its labels light at once. Its
  new row in the side list lights with it. A label you add or take away by hand sounds at once, ahead of the others,
  which carry on after it, the sound playing turned down under it. Settings › Peak Sounds has them: **Peak sounds**
  turns them on and off (on to begin with, and ⌥S, Peaks › Peak Sounds or the speaker beside Peaks in the title bar
  does too). **Peak enter sound** and **Peak leave sound** each choose a sound, and **Enter volume** and **Leave
  volume** under them how loud it plays, from 1 to
  10 under your Mac's own volume: at 10 every sound plays as loud as the others, evened from its file, and the
  sonar's as loud as each other, each step down 5 dB quieter, and its sound plays as the slider rests a second at a
  level, the button still down, and as it's let go. They begin at 5 and 1, a return sounding far off. Each pop-up lists
  None, the sonar's (Sonar, to begin with, Sonar Deep Water or Sonar Short Pulse to enter, and Sonar Return, to begin
  with, Sonar Shallows, Sonar Undertow, Sonar Abyss or Sonar Echo to leave, the first four under the ping and wavering,
  the last a far double echo at the ping's pitch), then the app's own, in groups, Bells and Chimes, Glass, Drops, Tones,
  and Clicks and Taps, and your Mac's. Any two go together: a sonar ping times its label's light and catches up in quick
  runs, a sonar return comes half a second into its labels' fade, loudest there, and the fade lasts till it rings
  down, and another leave sound fades them over 2 seconds. A sonar
  ping and a sonar return may play at once, the return swelling in as the ping's strike fades, heard as its echo. Any
  other two keep that spacing: the second starts once the first's loud part has passed, 12 dB down, a quarter of a
  second or so for most sounds and never under 0.15 s. Labels leaving with a leave sound that isn't a sonar return begin
  to fade at once, and the sound comes as they're seen to fade, loudest three quarters of a second in, after the enter
  sound playing has passed its loud part. An enter sound waits so for a leave sound playing. An open list plays each
  sound as you move over it, and the play button beside it plays the one chosen. Peaks › Edit Sounds… opens Settings
  there. They never play in Replay or in recordings, which light every new label at once. The app's own sounds are in
  the public domain (CC0), and [Resources/Sounds](../Resources/Sounds/README.md) credits their authors.
- **Box**: a box over the graph, which finds itself an empty spot: the hold's period, then each peak by its number, in
  the order they came in. On the screen each number sits right above its peak, as a label would:

  ```
  Peak hold, last 1:00
  3  11:08:52 PM  906.17 MHz  −23 dBm
  1  11:09:21 PM  911.27 MHz  −55 dBm
  ```
- **Side List**, on or off whatever Peaks shows, None included (off unless you turn it on), also with the side list's
  button at the title bar's right: a list beside the screen of every signal since the app started, a row each with its
  time, frequency and level. A row opens as soon as a signal stands Minimum height over the floor around it in two
  sweeps out of three, labelled or not, and follows it for as long as it's seen, whatever Peak hold time or Number of
  peaks. A label marks its signal's row while the label shows. With Box each row has its peak's number, as in the box. With Labels, which have no numbers,
  the list has none either, and a custom label's time is filled in the labels' colour. Each frequency is in its own
  unit, as the tinySA writes it: kHz under 1 MHz, MHz under 1 GHz and GHz from there, to the decimals the span resolves,
  GHz to 3 at most. A row's time is when its signal was first seen, and it never changes. When the signal lasted a
  second or more, how long follows it, a little lighter, in whole seconds rounded down up to "+ 299 secs" and in whole
  minutes from five ("+ 5 mins"), its tooltip saying it's good to a sweep either way: from the first sweep that saw it
  at its own frequency to the latest. A signal missing from a few sweeps is still the same signal: two sweeps at first,
  more the longer it has been seen, and more for one the sweeps catch only now and then, never less than a second.
  Missing for longer, its row closes, and when the signal comes back it opens a new row. A signal on for an hour closes
  its row at "+ 60 mins" and goes on in a new one, so a long one doesn't stay buried at the top of the list. A signal
  whose level moves Minimum height (Settings › Peaks) up or down and stays there gets a new row from when it moved, as
  the row shows a level. A brief swing doesn't, nor a move of the whole trace, as when the tinySA's attenuation, RBW or
  reference level changes, nor a level drawn at the graph's top. It grows
  while the signal is seen, paused or not, and while paused no new rows open. The tinySA's own signal at 0 Hz, on a span
  from 0 Hz, has no row and no label.
  With tinySA Markers the rows build up a signal each, as the markers on the tinySA land on them, whoever turned the
  markers on: a row for each signal a marker lands on, numbered as the tinySA numbers the marker on it now, with the
  highest level the tinySA showed there and its frequency, and no "+ secs". A row's time is when a marker first landed
  on its signal. A row stays, grayed, once its marker moves on, and a marker that comes back within 3 sweep points of where the row
  began takes it again, whatever the level. Two markers on one signal share its row. The rows on the screen now are
  bright, and a peak no longer there stays, grayed. A row
  that just came has a bar in your theme colour at its right for 10 seconds, rows that came together sharing one, and
  every new row is washed in the colour as it comes, fading over four seconds, a burst's rows all of them. The bar goes by the row's age, not by whether you looked, and stays with its row whatever the order.
  When such rows are out of view, **2 New** at the list's edge says how many and scrolls to them. Both fade the same
  with Reduce Motion on, as a slow fade is the gentle way it asks for. Click a
  column's head to sort by it, as in Finder, and again for the other way round: **Time** (with its clock) the oldest at
  the top, **Frequency** the lowest, the level (**dBm**) the strongest. The sorted column shows an arrow, and the order
  you choose is kept. Time with the oldest at the top follows new rows to the bottom, and dBm with the strongest at the
  top goes back to its top as rows come, unless the pointer is over the list. Every other order goes to its top when
  chosen, then stays where you scroll it: with the newest at the top, new rows show at the top while the list is there,
  and leave the rows shown in place while it's scrolled down. A list at its bottom by Time stays there as the window or
  its text changes size, and in any other order it keeps its top. **Clear Peaks** empties it too, and it starts again
  from scratch ("No peaks" until the next). With None, it keeps what it has and nothing new comes. **Pause**, right
  after the list's title, (⌥P, or Peaks › Pause Peaks) stops new peaks from being picked up, and that's all it does. The
  peaks already there go on by their usual rules: their levels and times follow the signal, and each drops off when Peak
  hold time says, paused or not. The list keeps its rows, and their times never change. Pause turns to Play, and an
  orange Paused shows beside it. **Play** (Peaks › Resume Peaks) picks up new peaks again. A signal that came up during
  the pause gets its peak then, timed from when it's picked up. A label added by ⌘-click while paused stays. Programs'
  `status`, `screenshot`, `peaks` and `trace` replies say `peaksPaused`. Clear Peaks while paused empties everything and
  stays paused, so no peaks show until Play. Every launch starts playing. There's no Pause with tinySA Markers, as the
  tinySA keeps holding Trace 2 itself. Point at a peak's row and its peak gets a ring on the screen. **Save**, at the
  right of the popups, writes the list in the order shown, as a CSV file for a spreadsheet. Right-click a row for
  **Copy**, the row with its columns separated by tabs (pasted into Numbers or Excel, they're columns, the levels with a
  plain minus, the frequency in plain megahertz to every decimal resolved, then First seen, Last seen, Duration in
  seconds and Sweeps, the number of sweeps that saw it), or **Copy Frequency**, the megahertz alone (915.20, 5800.125),
  whatever unit the list shows. Press on a row and drag up or down to highlight a run of rows, past the list's top or
  bottom to scroll it. Copy and Copy Frequency on a highlighted row take them all, and **Copy Rows** adds a line naming
  the columns first. **Copy as CSV** gives the same rows as Save's CSV file has them, its header first, and **Save Rows
  as CSV** saves them as Save does, the file's name saying how many rows. The copied rows flash. A click in the list,
  Esc or Clear Peaks takes the highlight away, as a copy does, and while rows are highlighted the list doesn't follow
  new ones. The peak of the row under the pointer is circled on the picture in the theme colour, and so is the peak of
  every highlighted row that's on the picture. With tinySA Markers the circles are around the markers' points. ⌘C copies
  the highlighted rows, as Copy in a row's menu does, and a screenshot when none is highlighted. At its top, **Peak hold
  time** and **Number of peaks** are the same settings as in Settings (with tinySA Markers, the markers' number, up to
  8). **View › Larger Text** (⌘+ or ⌘=) and **Smaller Text** (⌘−) make everything in the list larger or smaller: Small,
  Medium (the default) or Large, also in Settings › Peaks › Side list text size, which Settings › Appearance shows too.
  The list is one width at each size, taking the room from the screen. A longer value takes from the gap before its
  column, and only a much longer one widens the list, until Clear Peaks. Where the list is narrow, its top shows Peak
  hold time and Number of peaks short ("1 min", "15"). With the list hidden, the keys change the size it shows at next.
  Peaks › List, a choice of its own up to 1.7, is Labels with the Side List on now.
  A wideband signal, such as a Wi-Fi or LTE channel held over time, is one row at the centre of its block, with its
  width after the frequency in a lighter ink ("5.775 GHz  78 MHz", in its tooltip where the column has no room):
  measured 6 dB under the block's typical top, at
  least four columns or three RBWs wide and flat on top, and "≥ 40 MHz" where the screen's edge cuts it. A carrier
  standing on the block keeps a row of its own, and two channels side by side with a dip between them are two rows.
  The CSV file has every row, with the **Width (MHz)** of a wideband signal. The labels on the screen don't change for
  it.
- **tinySA Markers**: the analyzer's markers on its highest peaks, with their readouts at the top of its
  screen, just as on the analyzer itself, and Peak hold off. As many as Settings labels, up to the
  analyzer's eight. tinySA Screen puts them on the peaks the green trace holds, by Peak hold's rule (Minimum height
  and Relative height), one to a signal: marker 1 on the highest, the others in the Side List's order as they come. A
  marker is always on a peak the green shows, never on its flank, and a new Peak hold time keeps every marker where it
  is. Each gets the frequency the tinySA's own tracking would give
  it, worked out from its peak's three points, and markers with no peak to mark are turned off, so the readouts show
  only real peaks. They hold their peaks on the analyzer's Trace 2, set to Max Hold (TRACE › CALC › MAX HOLD on the
  tinySA), so the markers and their readouts are green, which reads better than Trace 3's magenta. The tinySA catches
  every burst in every sweep, and tinySA Screen lowers each of Trace 2's points once the live trace hasn't come back to
  it for the Peak hold time, to the highest the live trace reached in that time. So each peak stays its whole hold
  time wherever it lands, as a label does, and goes on its own. Until Cleared keeps them until Clear Peaks, which starts
  Trace 2 over. A program that leaves Trace 2 in another mode has it put back in Max Hold, every trace starting
  over. A Trace 2 frozen at the tinySA (TRACE › FREEZE) is left as it is: a point written and read back after the next
  sweep tells, and what was written goes back. With levels in V, Vpp, W or RAW (LEVEL › UNIT), Trace 2 stays in Max
  Hold and the markers follow the peaks themselves. Every marker but marker 1 stays on its signal
  while it's held, so the readouts at the top stay put. A marker you move, by dragging it on the tinySA's screen or in
  the window, or with the tinySA's jog lever, stays where you put it, and the others go on the remaining peaks, until
  Clear Peaks, another span or another Peaks choice gives it back. It counts in Number of peaks, and tinySA Screen leaves it there as
  it quits. A marker you turn off on the tinySA (MARKER › MODIFY MARKERS › DELETE) stays off while the green trace holds
  the peak it was on, and no other marker goes on that peak. Once the peak is gone the marker is free for the next one.
  Clear Peaks, another span or another Peaks choice brings it back sooner, and so does turning it on again on the tinySA
  (MODIFY MARKERS, the marker, then its number).
  tinySA Screen reads and writes Trace 2 as a sweep's drawing begins, so no sweep is cut, and not while
  a program has a session open, so a program reading every sweep misses none. Meanwhile, and once tinySA Screen quits
  or lends the tinySA, the markers follow the peaks themselves, as the tinySA's own tracking does, and Trace 2 keeps
  every level until tinySA Screen is back. Max Decay's decay time can be set only on the tinySA, so this trace uses
  Max Hold. The
  readouts take a row at the top of the tinySA's graph for every two markers, with nothing behind them, and the tinySA
  can't hide them. So that a strong peak's marker doesn't run into them, tinySA Screen raises the reference level by
  whole divisions, as far as the highest marker needs to keep its peak under the readouts' text (its symbol may touch
  the last row), and lowers it again, or puts AUTO back on, about 3 seconds after the markers need a division less:
  fewer rows, or no marker near them. Clear Peaks puts AUTO back on at once. It doesn't raise it while a program
  holds the tinySA or works with it, as that would change the scale under the program, but once it's done. With the
  small waterfall (24 pixels a division) at 10 dB a division, one row takes the graph's top 12 pixels (5 dB), two 28
  (11.7 dB), three 44 (18.3 dB) and eight markers' four rows 60 (25 dB), so a reader's marker at −10 dBm under AUTO's
  +10 dBm takes the level to +20 dBm only with seven or eight markers, and one at 0 dBm to +20 dBm with three to six
  and +30 dBm with seven or eight. Fewer markers leave more room (Settings › Peaks › Number of peaks). With Ref level hold off, the reference level is left to the tinySA. Max Decay
  moves to Trace 3 meanwhile (hidden while peaks are kept for under a minute), where its magenta over the green draws
  white, apart from the live yellow. Clear Peaks starts Max Decay over too, as every calculation starts over together
  on the tinySA, but lowering Trace 2's points starts nothing over. Programs that read Trace 2 (`data 1`) get the
  markers' held levels then, and Trace 3's Max Decay
  only lists with `trace 3 value`. Trace 4 is left as it is. Any other choice puts Trace 2 back in Max Decay and Trace 3
  off. A hold on Trace 3 from a version before 1.7.0 moves to Trace 2 when tinySA Screen finds the tinySA. With Trace 2
  or 3 already on at the analyzer in another mode, or a program feeding the pictures, the markers follow the live trace
  instead and nothing is held. Choosing any of the others turns the analyzer's markers off again, so the two never show at once, and
  the menu always says which is on. Turn markers on at the analyzer while Peak hold shows, and Peak hold pauses from
  the first picture with the markers, and the menu says the analyzer's are on. The Peaks menu brings Peak hold back.
  Over USB, deleting every marker at the analyzer (MARKER › MODIFY MARKERS › DELETE) brings it back too: once two
  pictures of the whole graph show none and the tinySA lists none on, Peaks goes back to what it was before tinySA
  Markers, Peak hold or None, and the window says so. The same when Trace 2 is turned off under the markers holding
  their peaks on it, as markers on a hidden trace don't show.
  Choose another while a program borrows the analyzer, and the markers go off once tinySA Screen has it back. A
  program feeding the pictures is told the choice: its markers show only when you choose these, and are all off while
  Peak hold shows. A program that neither follows the choice nor lends the analyzer keeps its own markers. Once it has
  failed to lend, this choice is grayed out until it lends the analyzer for a span (asked again a minute later), and
  Peak hold pauses while its markers show.

![The window with the peaks labeled, and the side list with their times, frequencies and levels](images/window-list.jpg)

**Clear Peaks**, next to Peaks while the hold is on (⌘⌫), starts it over. It's also the last item in the Peaks menu.

**The held line.** It follows the held levels, as a spectrum analyzer's max hold does. With **Settings › Peaks › Line at
peak minimum** on, where nothing reaches a peak's height the line is 1 dB below the level a signal must reach to be a
peak, the Minimum height over the floor, and faint there. What rises above it is drawn at full strength, so every peak
rises out of it, and the line follows the floor as it moves. A custom label whose peak falls under that level goes. The peaks, the
list and what programs read go by the held levels either way, and GIFs, Copy GIF and screenshots draw the line as the
window does.

**Custom labels.** Click near a peak of the held line that has no label, and it gets a custom label, filled in the
labels' colour with black words so you can tell it from the ones Peak hold picks. Click it again, on its label or its
peak, to take it away. **Peaks › Custom Labels…** shows how, with a picture.

The pointer shows where a click labels: a crosshair over a peak a click would label, or a custom label it would take
away, and the hand elsewhere. Hold ⌘ to see where a ⌘-click labels. A click near a peak's line or anywhere inside the
peak, under its line, labels that peak. A click labels only a real peak (with Line at peak minimum on, one that rises 1 dB or more
out of the held line), so the tinySA's menu still opens from the graph: the peak must stand the Minimum height (Settings › Peaks) over the floor,
and be a top, not a ripple. Its neighbours may be close beside it, as in a busy band held for minutes. A click on the floor, in the empty
graph or on a label Peak hold picked goes to the tinySA as before. So do a drag (it moves the window), a press held
still (the tinySA's long press), a Control-click, a right-click and the click that brings the window forward. A press
the tinySA takes at once still goes to it first: on a marker, the trigger line, and the tinySA's menus, forms and
keypads. With Send Clicks to the tinySA off, a click on a peak labels it all the same.

⌘-click labels a peak that rises out of the held line too, and takes a custom label away. Where there's nothing to
label, as under the line, it plays the error sound. A custom label whose peak falls under a peak's level later, as the floor
rises, goes. A ⌘-click never taps the tinySA or moves
the window. With the pointer or the pen on, a click or a ⌘-click is the tool's. **Settings › Peaks › Custom labels
need ⌘-click** leaves every plain click to the tinySA, as before 1.8.0.

Either way, a click under a peak's line means that peak. Elsewhere the click picks the point of the held line nearest
it, within 20 of the tinySA's pixels, and follows the line up to its top, so a click on a peak's side labels that peak,
and one on a small peak beside a big one labels the small one. A custom label stays as long as its peak is held and goes
with it, as the others do, and on Clear Peaks or another span. It comes on top of Number of peaks, never pushing one of
the others out. It shows in Box and the Side List too (its number or time filled in the labels' colour), in screenshots, GIFs and
replays, and programs' recordings say `byHand` for it. Taken away, it's gone from the list, and from screenshots, GIFs
and what programs read from then on. With Peaks › None or tinySA Markers there are no custom labels, and a click is the
tinySA's.

It's all done on the Mac, from the analyzer's screen after each sweep. It needs Trace 1 live and the tinySA's markers
off, and leaves the rest of the analyzer's settings as they are. It works on a feeding program's pictures too. The
frequencies and levels come from the screen's own labels (the span under the graph, the levels at its right), read
with the Mac's text recognition. They're as fine as the screen's pixels: a column of the graph (58 kHz across 26 MHz)
and a row (about 0.4 dB at 10 dB a division). On a sweep that caught a reader's burst, the peak hold read 902.23 MHz
and −23 dBm where the analyzer's own marker said 902.231 MHz and −23.2 dBm.

A peak is a top that stands at least 6 dB above the valleys around it and above the noise floor, the middle level of the
held trace (Settings › Peaks › **Minimum height**). Next to strong signals, a labeled peak also rises at least a
third of the way from the floor up to the strong peaks, the average of the highest three quarters of the 20 highest
(**Relative height**, 33%). With an RFID reader's hops at +8 dBm over a floor at −73 dBm, the noise 7 to 11 dB over
the floor goes unlabeled, and the reader's skirts 14 dB and more over it keep their labels. On a quiet band the minimum
decides, so a signal 6 dB over the floor still gets one. A few very high peaks are averaged with the next ones, so they
don't hide a signal well over the floor. The held line still shows every top that reaches the Minimum height, labeled
or not. Each keeps its number
while it's held, the way an analyzer's markers stay on their peaks: a higher one coming along doesn't renumber the
others, and a new peak takes the lowest number free. The analyzer's menus and keypads aren't taken for the trace.

- **How long**: each level stays a minute after the trace last reached it, then goes, the way a monitoring hold keeps
  the last minute. **View › Hold Peaks For** (or Settings › Peaks › Peak hold time) makes that anything from 10 seconds
  to 24 hours, or until cleared. Under a minute, the tinySA's Trace 2 is hidden while peaks are kept, unless you show it
  with the **Max Decay** button ([The tinySA's setup](#the-tinysas-setup)).
- **Its colour**: cyan, the one colour none of the analyzer's own traces use (they're yellow, green, red and magenta),
  so the held line never passes for one of them. Settings › Peaks › Line color chooses another.
- **When the levels change**, by hand or by the analyzer's automatic reference level as strong signals come and go,
  what's held moves to the new scale and every peak keeps its number and time. A level above the new top stays at the
  top, as the analyzer draws it.
- **Another span** (a band chosen) starts the hold over. A menu opened over the labels for a while doesn't lose what
  was held.

Settings also chooses how many peaks to label (5 unless you change it, up to 20; past ten, the box lists them in two
columns), the two heights above, whether the peaks' times are on a 24-hour clock (17:05:32), and whether custom labels
need ⌘-click. Screenshots show the peak hold while it's on, at twice the screen's size so it can be read (Settings ›
Peaks › Include in screenshots turns that off), and GIFs show it where it was on while recording. Showing
the list keeps the window where it is: the picture gives the list its room. `tinysa-screen peaks` gives the same peaks to
scripts ([The command line](../README.md#the-command-line)).

## Replay

**Replay** in the title bar (⌫) plays back what you just missed, right in the window. tinySA Screen keeps the last 5
minutes of the screen in memory all the time (Settings › Recording › Instant replay memory), and Replay plays them in the
picture's place: "5 minutes replay" in large letters as it starts, then each picture in turn at up to 20 times the speed
it came at (a minute in about three seconds), the peaks as the window showed them then (labels, a box, or the list's
numbers, whichever they were), and at the bottom, where "Live" comes as it ends, how fast it plays and how far behind
the live screen it is. It never plays faster than 20×, and where the Mac can't show the pictures that fast it plays them
as fast as it can, leaving none out. As it reaches the end of what was kept it goes on through the pictures that came while
it played, so it catches up with the live screen without missing any, and the window is live again. ⌫ again, Esc or a
click on the picture stops it there and goes back to the live screen. Nothing is saved. To keep what it showed, press
Record, then Stop, and drag the GIF's start back in the editor.

## Recording GIFs

**Record** in the title bar (⌘R) makes an animated GIF of the analyzer's screen, to paste into a chat or put in a
report. tinySA Screen keeps the last 5 minutes of the screen in memory all the time, so the GIF starts 5 seconds
before you pressed Record, and all of those minutes are there if what you wanted came earlier. While it records, the button turns
into **Stop** with the GIF's length so far.

**Stop** opens the editor in a window of its own, with the whole recording on a filmstrip and the GIF between two
yellow handles:

![The GIF editor: playing the recording with its peak labels, then the GIF's start dragged back](images/editor.gif)

- **Drag the handles** to trim the GIF, or drag the start back into the dimmed part, the seconds kept from before you
  pressed Record. The picture shows the frame under the handle as the GIF will, date and time included. Hold ⌥ for finer
  steps, and double-click a handle to take it all the way to the recording's start or end.
- **Play** (Space, or a click on the picture) plays the GIF in a loop, as it will play.
- **The keys are QuickTime Player's**: ← and → move the playhead a frame (⇧ for a second), ⌥← and ⌥→ go to the GIF's
  start and end, ↑ or Home and ↓ or End go to them too, I and O set the In and Out points (the GIF's start and end) at
  the playhead, and ⌘Z undoes. The top
  of the editor says so, and how far before Record the recording goes: 5 minutes unless you change it in Settings ›
  Recording, or less when the app hadn't been open that long.
- **The estimated GIF size**, at the top right above the GIF's choices, in large type: green under 2 MB, orange to
  10 MB, red past that. It stays in view however far the choices are scrolled, and it's worked out again when a choice
  changes the size noticeably: the trim, Theme, Resolution, Speed, Frames a second, the peaks shown or not, Number of peaks,
  and the strip under the screen there or not.
- **Theme**: Light or Dark, for this GIF, each shown as a picture of a GIF in it. The window's own theme stays as it is. It starts as the window is, light while the window is light (the Light
  theme, or Auto on a light Mac) and dark otherwise, and the picture and the filmstrip follow as you change it. A light GIF has the light
  window's colours on a plain light grey. The recording itself keeps the analyzer's own picture, so it can be either.
- **Resolution**: Large (twice the screen, every pixel a 2 × 2 square, so the GIF isn't blurred where it's shown
  larger) or Actual (the screen's own size, a smaller file).
- **Speed**: 10× unless you change it, from 1× to 20×. A minute at 10× plays in 6 seconds. **Show speed** puts it on
  the GIF ("10×"), so whoever watches knows it's sped up. Above 1×, **Frames a second** can bring the frame rate down
  for a smaller file.
- **Peaks**: None, Labels or Box, where the hold was on while recording. **New peak capture at the start**, on unless
  you uncheck it, starts the hold over at the GIF's first frame, as if you'd pressed Clear Peaks right then, so people
  watching see only the peaks that came in during the GIF. Unchecked, the hold carries on from the recording. **Number
  of peaks** sets how many of the highest peaks the GIF labels, 15 unless you change it.
- **Peak hold time**: how long the GIF's peak hold keeps each level: the entire recording unless you change it, or 1
  to 5 minutes, a minute apart. The whole GIF uses it, even if you changed the window's period while recording. Clear
  Peaks pressed while recording still starts the GIF's hold over at that moment. The hold counts the recording's time,
  the clock under the screen, so a GIF that plays faster shows each peak for less: at 20×, a minute lasts 3 seconds.
- **Labels**, in a strip under the screen: the date, the time (to the second), the time into the GIF ("0:10 / 2:30")
  and a progress bar, each one optional.
- **Playing**: loop or play once, and a pause at the end before it plays again (3 seconds unless you change it).
  Played once, a GIF stops on its last frame with END OF RECORDING under it, so the pause is turned off.
- In a wide window the choices take two columns, and those that fit share a line, so there's less to scroll. In a
  tall window they go under the picture, in three columns or two, spread evenly and centered under it, so the picture
  can take the window's width.
- **Copy Frame** (⌘C) copies the picture at the playhead, as the GIF shows it, and the editor stays open. **Copy GIF**
  (⌥⌘C) puts the GIF on the clipboard to paste into a chat or an email. **Save** (Return) writes it, as `tinySA
  <date> at <time>.gif`, to the folder in **Save to** (⌘S does too); **Cancel** (Esc) asks before it throws the
  recording away.
- Your choices are kept for the next GIF once you save or copy one: the next editor starts with them, all but the trim and Theme,
  and Stop & Save uses them. Cancel keeps none of the changes made.

Hold ⌥ while recording and Stop becomes **Stop & Save**, which saves the GIF as it is without the editor (⌥⌘R too).
**Stop & Copy** (⌥⌘C) copies it as it is instead, to paste into a chat or an email. A recording stops by itself 5
minutes after Record and opens the editor, and quitting saves a recording that's running or waiting in the editor.

**Last recording** (⌘O), a small picture of your latest GIF next to Record once you've made one, opens it to watch.
It's still there when tinySA Screen starts again, for as long as the file is.
The picture is the graph and the top of the waterfall at a moment whose peaks are spread over the graph, not heaped
in one place, each group of peaks a small box apart from the others. Rest the pointer on it for
a preview: when it was recorded, that frame full size, the file's path as a link, and the app a click opens it in.
A click on the frame or the link opens it too, and an Option-click or a right-click there shows the menu below. When a GIF is saved its picture shows the new recording at once, and its border breathes, a slow
glow up and down for about 15 seconds (a steady glow that fades with Reduce Motion), so you can see where it went. While a GIF is being written it says Saving… (or Copying…) instead, so
it never opens the one before, and while the GIF opens its picture dims and takes no more presses. Option-click or
right-click it for more: **Open in Chrome** (or whichever app plays it on your Mac), **Show in Finder**, **Copy File Name**, **Copy Full
Path**, and **Copy Animated GIF**, which puts the GIF itself on the pasteboard.

![A GIF made by tinySA Screen: the 2.4 GHz band with Wi-Fi, its peaks labeled, the date and time ticking under the screen](images/gif-2400mhz-wifi.gif)

_A GIF from the editor: 15 seconds of the 2.4 GHz band, its peaks labeled as they came in, under 700 KB at the Large
size._

What's in a GIF:

- **The screen exactly**, as the analyzer drew it, in real time or as many times faster as you chose. The GIF moves on
  in tenths of a second, each the screen as it was then, so its seconds tick exactly a second apart in any player. No
  dithering and no blur: a tinySA's screen has fewer colours than a GIF can hold.
- **A strip under the screen**: on the right the day, date and time ("SAT, Nov 28, 2026   10:15:32 PM", as your Mac's
  language writes them); on the left a bar that fills as the GIF plays, with "0:10 / 2:30" in it. While no
  picture comes from the analyzer for a second, or for twice as long as its pictures usually take, the times tick on in
  pink. Through a pause at the end of 2 seconds or more, and on
  the last frame of a GIF that plays once, "END OF RECORDING" in red.
  A GIF that plays faster than it happened says how much, "20×", left of the date; with nothing under the screen, in
  the graph's top right corner, clear of the analyzer's level labels.
- **Small files**: only the rows of the screen that changed are stored, and a screen that keeps still costs nothing. A
  minute of a busy band takes about 550 KB at the Large size; with the analyzer's waterfall on, which changes every
  sweep, 3 to 6 MB.
- **Safe to post**: every image in the file is as wide as the GIF and has no transparent pixels, so forums that shrink
  GIFs frame by frame (groups.io does) still show the screen properly.

**Settings › Recording** (⌘,) sets **Instant replay memory**, how much is kept (15 seconds to 10 minutes, or nothing;
5 minutes unless you change it), how far before Record a GIF starts, and how long a recording runs at most after
Record (1 to 10 minutes; 5 unless you change it), so a GIF can be up to 20 minutes long.

**Settings › GIFs** has Theme (Match Window, Light or Dark, each a picture of a GIF in it), for your GIFs and your screenshots. Match Window, the
default, makes them light while the window is light. What programs ask for is dark unless they ask for another theme ([Light or dark](COMMAND-LINE.md#light-or-dark)). It also has the strip's labels (Date, Time, Elapsed and total time, Progress bar, Speed), Allow label
overflow, Resolution, Loop and Pause at the end. Stop & Save and Stop & Copy use them, and the editor starts with them.
With Allow label overflow on (the default), a GIF is as tall as the most room its labels use above the screen, from its
first picture to its last; off, it's the screen's height and its labels stay on it. The screenshots and peaks' pictures
programs ask for go by it too, each as tall as its own labels need.

### Where files go

GIFs and screenshots go to the Desktop until you save a GIF somewhere else. The editor's **Save to** shows the folder:
type over it (a new folder is made when the GIF is saved), click **Choose…**, or drop a folder on it. The folder you
save a GIF in is kept, so the next editor starts with it, and Stop & Save and ⌘S save there too.

- A folder that's moved or renamed is followed.
- While the folder can't be found (on a drive that's unplugged, say) or can't be written to, the file goes to the
  Desktop and the window says so. A recording is never lost for want of its folder.
- Files are named after when they start and never replace each other: a second file from the same second gets " (2)".
- The command line writes where its `--output` says. Without it, the file goes to this folder too.

## The waterfall

The **Waterfall** button in the title bar (⌥W) turns the analyzer's waterfall on and off: its history of the band under
the graph, each sweep a line of colour scrolling down, the strongest signals brightest. The button is the analyzer's own
menu pressed for you; on the tinySA it's DISPLAY › WATERFALL (tap the screen for the menu), each tap there the next size
(small, big, biggest), then off. Its tooltip says so too. The button turns it on at the small size and presses on
through the sizes to turn it off, and shows whether it's on from the picture. It works over USB with a tinySA Ultra, and
not while a program holds the analyzer.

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
for a moment, then lets it fade, so recent signals stay in sight beside the live trace. Traces 3 and 4 are yours, but
while Peaks has tinySA Markers, Trace 2 holds their peaks and Max Decay moves to Trace 3. Each tooltip says where the
setting is on the tinySA.

**Trace 2 is hidden while peaks are kept for under a minute**, by Peak hold (Labels or Box) or tinySA Markers with a
Peak hold time of 10 or 30 seconds (with tinySA Markers, it's Trace 3, which has Max Decay then). The tinySA's Max Decay
holds a new level for as many sweeps as its DECAY setting says (20 after a reset), then lets it fall 0.5 dB a sweep. At
20 and about a sweep a second, beside a 30-second hold the green would start fading just before the peak's label goes,
and beside a 10-second one it would outlast it. DECAY is set only on the tinySA. Hidden, Trace 2 stays in Max Decay
(TRACE › TRACE 2 › ENABLE off), so programs still read it (`data 1`), and showing it again starts nothing over. A Peak
hold time of 1 minute or more, Until Cleared, or Peaks › None shows it again. tinySA Screen hides or shows it as you
change these and as it finds the tinySA, and says so over the picture, while the tinySA is on USB, no program holds it,
and Trace 2 is in Max Decay and checked in Settings › Recommended Setup, so the check at launch never asks about it.
Reset and programs' set-ups go by the same rule.

**Max Decay** in the title bar (⌘D), left of Waterfall, shows or hides Max Decay's trace in one click: Trace 2, or Trace
3 while Peaks has tinySA Markers. It's pressed in while the trace shows, and follows the tinySA, so a trace turned on or
off at the tinySA (TRACE › ENABLE) or by a program shows in it. It only shows or hides the trace (`trace 2 view on` or
`off`), which starts nothing over: a trace in another mode, say Average of 16, is left as it is, and the window says to
choose Max Decay from that trace's menu, as setting it starts every trace's hold over on the tinySA. Your choice wins
over the rule above until you choose other Peaks or, while peaks are kept, Peak hold time crosses 1 minute, and Reset,
the check at launch and programs' set-ups keep it meanwhile, across launches too. Then the rule applies again. Like
Waterfall it works over USB with a tinySA Ultra, and not while a program holds the analyzer or feeds the pictures. View
› Max Decay does the same.

Dragging an edge or a corner resizes the window as any Mac window: only what you drag changes, so a window docked to a
side of the screen stays there. The picture fits inside at the largest size that keeps its shape, with a margin of 20
points or more at its left and right, the same at both sides. While the side list shows, the margin at the right goes up
to the list's words. The space beside the picture or above and below it moves the window. A double-click on the title
bar (or Window › Zoom) makes the window the largest of the picture's shape the screen has room for, the side list beside
it while it's shown; another puts the window back as it was. View › Actual Size, Double Size and Triple Size give the
picture that size beside its margins, the window no narrower than its title bar's buttons need. Showing or hiding the
side list, or changing its text size, keeps the window where and as large as it is: the picture gives the list its room.
Only a window too narrow for both grows, from its edge nearer a side of the screen.

In a narrower window the title bar's buttons give way in steps, as far as each window needs and back as it widens,
never into a » menu: **Clear Peaks** says **Clear**, **Max Decay** says **Decay**, and the Trace buttons say **T1** to
**T4**. The window's title shortens to **tinySA Screen+** with its version under it, where the tagline was (what other
programs are doing with the tinySA stays under the title). Then the four traces become one **Traces** button (each
trace's menu in it, a dot in the theme colour beside each trace that's shown), and **Last recording**'s picture
narrows from three times as wide as tall to a small one.
Then buttons show their pictures alone: Decay and Waterfall, then Band, then Replay. The title goes, and the rest show
their pictures alone one at a time: Reset, Clear, Record, Traces, and Peaks. A button with its picture alone keeps its
tooltip, and its hover and press. At the narrowest the gaps between them narrow and every button sits
snug around its picture.
Each button's tooltip starts with its keys and then says what it does, and the menus in the title bar show their keys
at the right, as the menu bar does.

**Reset** in the title bar (⌃⌘R, also first in each Trace menu and in View) sets the tinySA up as recommended,
changing only what differs, and says what it changed. It starts the peak hold over too. With a program feeding the
pictures, Reset, the Trace menus, Max Decay and Waterfall don't work, and the window says to set the traces in that
program. Settings › **Recommended Setup** chooses what it sets:

| Setting | Recommended | On the tinySA |
| --- | --- | --- |
| Trace 1 | Live, always: on, CALC OFF, not frozen, no SUBTRACT | TRACE › TRACE 1 › ENABLE, CALC › OFF |
| Trace 2 | Max Decay, hidden while peaks are kept for under a minute, unless the Max Decay button shows it | TRACE › TRACE 2 › CALC › MAX DECAY, ENABLE |
| Traces 3 and 4 | Off, their calculation off (with tinySA Markers, Trace 3 has Max Decay and Trace 2 their Max Hold) | TRACE › TRACE 3 (4) |
| Waterfall | Small (each tap of WATERFALL the next size: small, big, biggest, off) | DISPLAY › WATERFALL |
| MEASURE | Off | MEASURE › OFF |
| Markers | Off (but for Peaks › tinySA Markers) | MARKER |
| Sweeping | Not paused, TRIGGER on AUTO | PAUSE; TRIGGER |
| Mode | Spectrum analyzer, not signal generator | MODE |
| Levels | dBm | LEVEL › UNIT |
| Zero Span | Off: the last span tinySA Screen saw, or 0–800 MHz | FREQUENCY |
| Multi Band | Off: one span, the last one tinySA Screen saw. MEASURE › HARMONIC turns MULTI BAND on and MEASURE › OFF leaves it on | FREQUENCY › MULTI BAND |
| Sweep Points | 450, the most. With fewer, a peak's frequency is known only to the nearest point | DISPLAY › SWEEP POINTS |
| Ref Level | Auto (set by hand, it can leave the trace above or below the graph) | LEVEL › REF LEVEL › AUTO |
| Attenuation | Auto where it's 0 dB by hand, kept calm by Attenuation hold. Set by hand above 0 dB, it's left as it is | LEVEL › ATTENUATE › AUTO |

Reset also unlocks the tinySA's display (DISPLAY › LOCK DISPLAY › UNLOCK DISPLAY), on firmware v1.4-333 to v1.4-366.
A locked display ignores every touch, clicks in the window among them, and nothing shows that it's locked.

In another level unit (LEVEL › UNIT), tinySA Screen follows the tinySA. In dBmV, dBµV or dBV the peaks, the Side List, its
CSV file, `peaks` and MCP say the unit ("−58 dBµV"), and the Ref level hold works as in dBm. The peaks start over as
the unit changes, so no two units are mixed, and a reference level the hold set by hand goes back to AUTO. In V, Vpp,
W or RAW, whose levels aren't decibels, the peaks and the Ref level hold stand aside, and tinySA Markers leave the
markers to follow the peaks themselves.

**Ref level hold**, under Ref Level: Auto, keeps the graph from moving up and down with every strong signal. On AUTO
the tinySA raises the reference level a division as soon as a signal comes near the top of the graph, and lowers it
again as soon as the signal is gone, so bursts (a reader's inventory, a key fob) move the whole graph, and the
waterfall's colours, each time. When AUTO raises it, tinySA Screen sets that same level by hand, which turns AUTO off,
and does AUTO's job meanwhile: another division up for a stronger signal, and AUTO back on once nothing strong has come
for the hold's time and no recording is running. A rise still shows at once, and a recording never shows the graph drop
back. By default the hold lasts as long as Instant replay memory keeps (5 minutes while that's off), so a replay never
shows it drop back after a rise either, and 1, 2, 5 or 10 minutes can be chosen instead. It works with the tinySA on
USB, not with a feeding program's pictures. While it holds, the reference level on the tinySA's own screen is green
and REF LEVEL is on MANUAL. tinySA Screen puts AUTO back on before it quits or lends the tinySA to another program, and
leaves the reference level alone when you change it on the tinySA or a program sets it. With Peaks › tinySA Markers,
it also keeps the markers under their readouts at the top of the tinySA's graph, raising the level as far as the
highest marker needs, but not while a program holds the tinySA or works with it
([Peak hold](#peak-hold)). The reference level is then tinySA Screen's to set: the check at launch doesn't list a level
set by hand, and Reset doesn't put AUTO back on. A level set by hand that either finds stays while the markers need the
room, and AUTO goes back on about 3 seconds after they need a division less. **Off** leaves AUTO to the tinySA.

The first time the tinySA is found each launch, tinySA Screen compares it with the checked items and, if any differ,
lists them and asks whether to set them up. An attenuation set by hand to 0 dB isn't asked about: it goes on AUTO at
once, as Attenuation: Auto has it. **Don't ask again** stops the question (Settings › Recommended Setup ›
Check setup at launch turns it back on). A tinySA at its defaults shows marker 1. While the question is open Peak hold
stays chosen, **Set Up** turns the markers off and Peak hold carries on, and after **Not Now** the markers switch Peaks
to tinySA Markers, as markers turned on at the tinySA do. Quitting while the question is open answers it Not Now
for the quit alone. Peaks stays as it is, and if the quit is cancelled the question is asked again.

What tinySA Screen tells from the tinySA:

- **MEASURE** is read from the screen's left panel, which names the measurement running (OIP3, CP, SNR, PASS…). Its
  markers don't switch Peaks to tinySA Markers: the window says MEASURE is on, with **Turn MEASURE Off**, and
  Peak hold pauses while its markers show. A measurement that averages Trace 1 (OIP3, SNR, THD and others
  put it in AVER 4) turns the peaks off, and the note names it. Many measurements set the analyzer's span, reference
  level and traces for themselves, and turning them off doesn't put those back: the note after Turn MEASURE Off says
  what still differs, for Reset, and Band sets the span you want.
- **The signal generator** (MODE › Signal Generator) has no spectrum for peaks, so the window shows its form with no
  peaks over it, says so, and offers **Switch to Spectrum Analyzer**, which then sets up the rest as Reset does. Going
  back sets the analyzer to its own defaults first (a span of 0 to 800 or 900 MHz among them), as the tinySA itself
  does.
- **A trigger** on NORMAL or SINGLE (LEVEL › TRIGGER, "ARMED" in the panel) makes the tinySA sweep only when a signal
  crosses the trigger level, so the picture can stand still for long. The window says so, with **Set Trigger to
  Auto**, and `status` says `armed`.
- **MULTI BAND** shows as a green "MULTI" in the panel. While it's on, the tinySA sweeps a list of bands and ignores
  any span set, the Band menu's too. MEASURE › HARMONIC turns it on with a band at each harmonic, and MEASURE › OFF
  leaves it on. The tinySA has no console command for it, so Reset presses FREQUENCY › MULTI BAND and then puts back
  the last span tinySA Screen saw. A band chosen while it's on turns it off first. The button is pressed by its place
  in the menu, which is known for firmware v1.4-109 to v1.4-366. On another version MULTI BAND is left on, and the
  window says to turn it off on the tinySA (FREQUENCY › MULTI BAND). While it's on, its frequency line names no start
  or stop and the labels can't be read, so Peak hold stands aside. The window says so, with **Turn MULTI BAND Off**.
- **Paused**, or a **trigger** armed (NORMAL or SINGLE): the panel says PAUSED or ARMED, and Reset sets the tinySA
  sweeping again without starting its held traces over. While it's paused, the Waterfall button isn't pressed (the
  tinySA's WATERFALL button is SINGLE SWEEP then).

TRACE › SUBTRACT on Trace 1 (Trace 1 shown less another trace) is told by the panel's "Norm." and counts as Trace 1
not being live. So does TRACE › FREEZE on Trace 1: the console can't say so, but the window sees the yellow stay put to
the pixel through four sweeps while the waterfall and the green go on, about 2 seconds after the menu closes. A
reference level set by hand is drawn green in the panel (white on AUTO). While Trace 1 isn't live, `status` names how it
is (`traceOne`: "MIN HOLD", "AVER 4", "SUBTRACT", "FREEZE" or "off"), and a capture says so and holds no peaks of its
own. Other settings tried on the tinySA, and what
they do here:

- Scale (1 or 2 dB a division), fewer sweep points, DISPLAY › DRAW LINE, EXT GAIN: the screen's labels and levels are
  read as shown, so peaks follow them.
- FREQUENCY › SHIFT FREQ moves the frequencies the screen shows, as for a converter in front of the tinySA. The
  labels and peaks follow the screen, while the console's span stays unshifted, so `status`, `sweep` and MCP's
  `get_span` give the shift (`shift`, in hertz), and the check at launch lists it. Reset leaves it on, since its
  button opens a keypad when the shift is off. Turn it off on the tinySA.
- DISPLAY › ROTATE DISPLAY turns only the tinySA's own screen: what it sends is the right way up.
- DISPLAY › LOCK DISPLAY can't be told from the console or the screen: clicks in the window don't reach the tinySA
  while it's on (DISPLAY › LOCK DISPLAY again unlocks it).
- A frozen Trace 2, 3 or 4 can't be told (Reset unfreezes Trace 1 every time), nor TRACE › NORMALIZE. Nor can a
  frozen Trace 1 when nothing else on the graph moves (the waterfall off and the other traces off), while a sweep
  takes over a second (its progress line drawn under the graph), or with the app closed (the command line alone).
  While a program's session is open, a frozen Trace 1 is noticed only after the session ends.
- DISPLAY › BIG NUMBER shrinks the graph as the waterfall does, so tinySA Screen takes it for the waterfall (the
  Waterfall button turns it off as it presses through the sizes).

If the picture still looks wrong, the tinySA's own PRESET › LOAD DEFAULTS sets everything back (it replaces its
startup preset too).

Programs get the same setup: a screenshot, a recording, peaks or levels from the command line or MCP first sets up
what differs, unless they say `--no-reset` (MCP: `"reset": false`). A program's session that changes the analyzer's
settings itself (`send`) keeps them. Peaks and levels always get Trace 1 live. The reply's `setUp` lists what was set.
Within a session, the setup is put right from what tinySA Screen already knows (it reads the tinySA again whenever its
own menu closes, and follows the commands sent), never by reading it or pressing the waterfall in the middle of the
program's work, which would cut the sweeps it reads. With the command line alone (the app not running), the setup is
read as the session opens, before the session says hello, so never in the middle of the program's work either.

## The tinySA's input

Settings › **Device** describes the tinySA connected: its model and firmware, how it's connected (USB and its port, a
program that sends its pictures, or Not connected), and the RBW, sweep time and attenuation it uses now, as tinySA
Screen last read them. It asks the tinySA for nothing to show them, and it changes none of its settings except Input
pad. Its **Input pad** is the attenuator on the tinySA's input, if you use one to protect it from strong signals: None,
3, 6, 10, 20, 30 or 40 dB. It shows the pad the tinySA has, and choosing one sets the tinySA's own external gain to
minus the pad (LEVEL › EXT GAIN, −20 dB for a 20 dB pad), so the tinySA's screen and markers, the labels, the side list,
its CSV files, programs and the command line all show levels at the antenna. An amplifier on the input shows as gain
("+20 dB gain"). Reset and Recommended Setup leave it as it is, and so does the tinySA's own reset.

A signal strong enough to overload the tinySA makes it read levels too low and draw signals that aren't on air: its
own harmonics and mixing products, labelled like any other peak. tinySA Screen watches how close each sweep comes.

It goes by the level at the tinySA's mixer, after its attenuator, as the firmware does for AUTO attenuation: the level
shown, plus the External gain (LEVEL › EXTERNAL GAIN, a negative gain for a pad on the input), less the attenuation.
Behind a 20 dB pad with External gain set to −20 dB, a reading of −1 dBm is −21 dBm at the input. Compression goes by
the power of every signal in a sweep together, so two signals at −14 dBm count as −11 dBm. A hopping reader counts one
channel at a time, as each sweep catches it. The External gain is the one tinySA Screen reads from the tinySA, which
Settings › Device › Input pad shows and sets. The attenuation, AUTO or manual, and the LNA are read from the
tinySA's left panel ("Atten:", "LNA:ON"), only when it changes. While the External gain isn't known it's taken as
0 dB, and the warnings say so.

In dBmV, dBµV or dBV (LEVEL › UNIT) the levels are taken to dBm first. In V, W or RAW, and while the level unit isn't
known, the warnings are off. A level at the input over +30 dBm, more than the tinySA survives, can only be a misread,
so nothing is warned of, said or offered for it.

The figures are the tinySA Ultra's and Ultra+'s specification: a 1 dB compression point of −1 dBm and an absolute
maximum input of +6 dBm, both at 0 dB attenuation.

- **Near compression**, from −11 dBm at the mixer: the side list shows the level of each signal that brings much of
  that power in orange, with a warning sign. 10 dB under the compression point is the usual working margin, where the
  tinySA's own intermodulation products stay about 40 dB under the signal.
- **Compressing**, from −1 dBm: the same in red.
- Each clears once the level is 3 dB under where it started, so a signal near one doesn't flicker. A level drawn at
  the graph's top line may be higher than it shows, so it never clears one. Adding attenuation clears them at once.
- **Over the input limit**: a signal at the input over +6 dBm at 0 dB attenuation, more with attenuation (each dB of it
  adds a dB, up to +20 dBm), or compression at 0 dB, since a compressed level reads low. The window says so once, with
  a **Set 20 dB Attenuation** button (more for a stronger signal, up to 31 dB). It says it again only after 10 seconds
  under the limit. While Attenuation hold holds, the message has no button, since the hold has raised the attenuation
  already, by more.

Hovering over a warned level says what it means. The peak labels on the screen don't change. With the LNA on the
specification gives no limit, so near compression starts 10 dB over the firmware's own target for the LNA (−35 dBm at
the mixer), and the tooltip says the limit is estimated. Programs get the same warnings: `status` and `peaks` have
`inputWarning` (`near`, `compressing` or `overLimit`), and each peak of `peaks` its own. The side list's CSV file has
an Input warning column.

On a span from 0 Hz the tinySA shows its own signal at 0 Hz, its local oscillator leaking through, about +30 dBm and
drawn at the graph's top. It isn't at the input, so it counts for none of the warnings, and the attenuation check
below takes it as the tinySA's own.

The warnings see only what's in the span. A strong signal outside it, such as a phone or an access point beside the
antenna while you look at 902–928 MHz, can overload the tinySA too, especially above 800 MHz on the Ultra (900 MHz on
the Ultra+), where it measures without its input filter.

### Attenuation hold

On AUTO (LEVEL › ATTENUATE › AUTO) the tinySA moves its attenuation once a second to keep the strongest signal at
about −35 dBm at its mixer. A burst raises it and the burst's end lowers it again, so the noise floor and the whole
trace jump with every burst, by about 7 dB with an RFID reader nearby. Set by hand at 0 dB the trace stays put, but a
strong signal can then reach the input's limit. So Recommended Setup's Attenuation: Auto puts 0 dB set by hand, as
earlier versions of tinySA Screen set it, on AUTO, and the hold keeps it calm. The check at launch does it without
asking, since 0 dB is the least attenuation and AUTO can only add to it. An attenuation set by hand above 0 dB
is your protection, and Reset, the check at launch, programs' set-ups and the hold all leave it as it is. So does an
attenuation tinySA Screen couldn't read.

**Attenuation hold**, in Settings › Recommended Setup under Attenuation, keeps the attenuation automatic and calm.
While the tinySA is on AUTO, tinySA Screen sets the attenuation by hand to what the signals need: enough to keep the
strongest one 3 dB under near compression at the mixer, from the specification's compression point, and 0 dB when
nothing is strong. When a signal reaches near compression it raises the attenuation at once, by as much as that signal
needs, up to 31 dB. It lowers it only once the signals have needed at least 3 dB less for the hold's time and no
recording is running, and then to what they needed meanwhile. The hold's time is Instant replay memory's length by
default (5 minutes while that's off), so a replay never shows the floor drop, and 1, 2, 5 or 10 minutes can be chosen
instead.

AUTO doesn't go back on while tinySA Screen has the tinySA, since AUTO starts again at 30 dB for about a second, which
lifts the floor 30 dB. While it holds, "Atten:" on the tinySA's screen is green, set by hand. tinySA Screen puts AUTO
back on before it quits or lends the tinySA to another program, and when you turn the hold off. It leaves an attenuation
you set by hand alone, until AUTO is on again, and leaves it to a program that sets it. One reading of another
attenuation isn't enough to let go: tinySA Screen asks the analyzer for its attenuation, and lets go only when two
readings agree. An attenuation you set by hand while a level of its own is on its way is yours the same way, and left as
it is. If a level it set never shows, it keeps the level the analyzer shows set by hand, or puts AUTO back on when none
is. With the LNA on there's no attenuation, and the hold does nothing. It works with the tinySA on USB, not with a
feeding program's pictures. `status` says `attenuationHeld` while it holds. Its attenuation by hand counts as AUTO for
Recommended Setup, so the check at launch doesn't list it and Reset leaves it. With the hold off, AUTO is the tinySA's
own again, jumps and all. Behind a pad on the input, with External gain set for it, 0 dB by hand is safe too. To keep
it, uncheck Attenuation: Auto.

### The tinySA's own signals

Some peaks are made inside the tinySA. Above 800 MHz on the Ultra (900 MHz on the Ultra+) it measures without its
input filter, and the tinySA's documentation says mirrors and spurs appear there. Its spur removal needs several
measurements of a steady signal, so short bursts and wide signals, such as an RFID reader's hops or Wi-Fi, defeat it.
tinySA Screen labels and lists those peaks like any other until you check.

**Peaks › Check for tinySA Spurs** runs the classic test for spurs. The tinySA takes its attenuation off the levels it
shows, so when the attenuation goes up 10 dB a signal on air keeps its level. A signal made inside the tinySA, after
its attenuator, rises 10 dB with the noise floor. A harmonic or mixing product the tinySA makes from a strong signal
falls, by 10 or 20 dB. A signal on air that was compressing the tinySA rises, but by less than 10 dB. The check:

1. notes the attenuation and whether it's on AUTO, and on AUTO sets it by hand at the same level, so AUTO doesn't
   move it meanwhile;
2. measures a few sweeps, 3 at least and up to 20, enough to catch each signal at the rate it shows;
3. raises the attenuation 10 dB (less above 21 dB, so it stays within 31 dB) and measures as many sweeps again;
4. puts the attenuation back exactly, AUTO again or the level it had, and waits a sweep.

It takes a few seconds, and Peak hold and the side list take no sweeps meanwhile, so the raised floor isn't held.
Each step waits for the tinySA's panel to show the attenuation it set. Afterwards the side list's rows of signals the
tinySA made are grey with their frequency struck through, and their tooltip says when the check ran. Nothing is
hidden, since a real signal can sit on a spur's frequency, and the peak labels on the screen stay as they are. The
findings apply to rows at the same frequency and within Minimum height of the same level, until Clear Peaks or
another span. A signal that rose by less than the step was compressing, and the side list shows it red. The CSV file's
Origin column says what the check found of each row: real, real compressed, tinySA spur, tinySA-made, unclear or not
checked. Levels that changed by more than 3 dB within a step are unclear, and a signal caught too seldom to compare is
not checked. A hopping reader is seldom on the same channel in both halves of the check, so its channels usually can't
be compared, and the window's note says how many came and went that way, beside what it found of the rest.

If the noise floor doesn't rise with the attenuation, the attenuator didn't act on that span, and the check says so
and marks nothing. It doesn't run while a program uses the tinySA, with the LNA on (there's no attenuation then),
above 26 dB of attenuation, with a fractional attenuation set by hand that it couldn't set back, or in a level unit
that isn't decibels. If no sweep comes for 20 seconds it stops and puts the attenuation back, as it does if the app
quits or lets go of the tinySA meanwhile.

## Bands

The **Band** menu, in the title bar and the menu bar, sets the analyzer to sweep a band in one click: FM radio,
airband, marine VHF, the 2 m and 70 cm amateur bands, 433 MHz, 868 MHz (Europe) and 915 MHz (Americas) for LoRa and
RFID, 2.4 GHz and 5 GHz Wi-Fi, cellular 700–900 MHz, ADS-B and GPS. A checkmark shows the band the tinySA sweeps now,
when its start and stop are a band's, however they were set: from the menu, in Custom Span, or on the tinySA itself.
**Back to** returns to the span the analyzer had before the first band you chose.

**Custom Span** (or a click on the start frequency under the analyzer's graph) shows the analyzer's whole range
as a chart of the bands in it, from AM radio to Wi-Fi, colored by what they're for: broadcast, aviation, marine,
amateur, LoRa, RFID and ISM, cellular, navigation, Wi-Fi, two-way radio and science. Point at a band to read what uses
it. The span sits between two yellow handles, as in the GIF editor; drag them, and each one snaps to the edge of a band
it nears and lets go once you drag on past. Hold ⌘ or ⌥ as you drag to place a handle anywhere, without snapping.
Double-click a handle to take it to the chart's edge, as in the GIF editor. Drag between the handles to move the span
whole, or click a band to take it. **Width** buttons make the span 1 MHz to 2 GHz wide around its center, in one
click. Below the chart, the span's start and stop, or its center and width: drag a box
left or right to change it (⇧ faster, ⌥ finer), or click it and type. A number alone is GHz under 10 and MHz from 10
(`2.4` is 2.4 GHz, `915` is 915 MHz); kHz only when you write it (`100 kHz`).

The bar along the top is the analyzer's whole range, and its white box is the part the chart below shows: drag the box
along, or click elsewhere on the bar. Pinch or scroll on the chart to zoom in and out, and drag outside the yellow span
to move along. ← and → move a line along the chart (⇧ faster, ⌥ finer), and I and O set the start and stop at it, as in
the GIF editor. Buttons show a stretch of the range at once, chips hide or show each kind of band, and the region switch
shows the Americas' bands, Europe's, or both. **Set Span on tinySA** (Return) sweeps the span; **Save as Band** adds it
to the Band menu under a name, and the picker stays open for the next one (**Cancel**, or Esc, becomes **Close**).
The chart covers what your analyzer reaches, by its model: a tinySA Ultra+ goes further than a tinySA. While a program
feeds the pictures, the model is the one the tinySA last named over USB here. A span the tinySA sweeps outside that
range opens slid back into it, at the same width.

![Custom Span: the chart from 800 MHz to 1 GHz, the span 902–928 MHz between yellow handles, and the 915 MHz ISM band pointed at, with what uses it](images/custom-span.png)

**Edit Band List** is the Band menu laid out to change: rename a band, type its frequencies or pick them on the chart,
add bands and separators between groups (**Add Band**, **Add Separator**), drag them into order or move them with the ↑
and ↓ buttons, remove them (**Remove**, or Delete), or go back to the built-in bands (**Reset to Built-in Bands…**). A
band just added has its name selected, ready to type over. **Band › Save Current Span as a Band…** asks for a name, then
puts the span the analyzer sweeps now at the top of the list.

![The Band List: the built-in bands in groups between separators, each with its start and stop frequencies, and the buttons to add a band or a separator](images/band-list.jpg)

A band sets only the span, the analyzer's start and stop. Its other settings stay as they are, and the ones it works
out from the span (resolution bandwidth, sweep time) follow, just as when you set the span on the analyzer. Bands need
a tinySA Ultra on USB here. When a program feeds its pictures, tinySA Screen borrows the analyzer from it for the few
seconds a band takes, as any program can, and the program carries on at the new span.

## Appearance

**Settings › Appearance** is the first section of Settings, and sets how tinySA Screen looks.

- **Theme**, at the top, chooses the look, and light or dark. Each theme is a picture of the window's top in it, the
  title bar over the analyzer's picture with its peak labels, drawn in your theme colour. Click one to choose it, or
  move between them with the arrow keys and press Space or Return:
  - **Liquid Glass (Dark)**, on macOS 26 and later, where it's the theme until you choose another. The window is one
    sheet of the Mac's Liquid Glass, always dark, with the title bar's buttons in groups on glass platters.
  - **Dark** and **Light** are tinySA Screen's own look, the same on every macOS: frosted, with plain buttons that
    fill under the pointer.
  - **Auto** is that look following the Mac's appearance (System Settings › Appearance) as it changes.

  While the window is light, the analyzer's picture has dark words and traces on a light frosted sheet, and its
  waterfall is clear where it's quiet and blue to red where there are signals. Trace 1 is gold there instead of
  yellow, and the peak labels and the Box are black words on white. The analyzer's menus and keypads keep their own
  colours. GIFs and screenshots you make are light then too ([Light or dark](#recording-gifs)).

  Dark, Light and Auto change at once. A change to or from Liquid Glass takes a restart, which tinySA Screen offers
  then. It says so first if a recording is running, since the restart stops and saves it. On macOS 13 to 15 there's
  no Liquid Glass, and the choices are Dark, Light and Auto.
- **Theme color** is the colour of what's on or chosen: a title bar button that's on, highlighted rows, the circles
  around the list's peaks, the peak labels where their colour is Theme Color, Last recording's glow, and the text selected in a text field. **macOS
  Theme Color** follows your Mac's own (System Settings › Appearance) as it changes. Blue, Purple, Pink, Red, Orange,
  Yellow, Green and Graphite set it for tinySA Screen alone. The menus' highlights and the keyboard's focus ring
  stay the Mac's.
- **Peaks line color**, **Peaks side list text size** and **Peaks label color** are the same settings as in Settings
  › Peaks, shown here too.

In either look, what's behind the window shows through it, blurred, while the window is in front: through the title bar,
the side list and the background of the analyzer's picture, and while the window is light through the quiet parts of the
waterfall too. The traces, the grid, the words and the signals stay opaque and sharp. With **Reduce transparency** on in
the Mac's Accessibility settings, the window is a plain grey instead. GIFs and
screenshots have nothing showing through: a light one is on a plain light grey, and a dark one on the analyzer's black.

## Presenting

Two buttons at the left of the title bar's buttons help you talk people through what's on the screen:

- **Pointer** (⌘L): a red dot follows the mouse over the picture. A call doesn't always show your cursor, and when it
  does it's small; the dot is part of the picture, so everyone sees it. A click makes a ring around the spot.
- **Pen** (⌘I): drag to draw on the picture, to circle a peak, say. Each stroke fades away after three seconds
  (Settings changes how long), so there's nothing to clean up.

While either is on, clicks point or draw instead of tapping the analyzer; click its button again, or press Esc, to stop.
Neither goes into screenshots or GIFs. **Window › Float on Top** keeps the window above other apps' windows, for when
you share your whole screen.
