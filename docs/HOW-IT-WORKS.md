# How it works

tinySA Screen talks to the analyzer the way a terminal would: the tinySA is a USB serial device (CDC ACM), and its
firmware runs a text console, a command line ending in a carriage return, the reply, then the prompt `ch> `. Everything
here comes from that console; the firmware's source is at [erikkaashoek/tinySA](https://github.com/erikkaashoek/tinySA).

## Finding the analyzer

The app looks through the Mac's serial ports (IOKit) for one whose USB device calls itself "tinySA" (the Ultra models
say "tinySA4"), or "NanoVNA-H4", "NanoVNA-H" or "NanoVNA", so it never opens another serial device: the NanoVNAs share
the tinySA's USB vendor and product IDs, and a NanoVNA V2, which speaks binary, calls itself otherwise. A tinySA comes
first when both are there. It opens the port for itself alone (`TIOCEXCL`) and checks with `lsof` that no other program
has it open.

### NanoVNA

A NanoVNA's console is the tinySA's ancestor: the same prompt, `capture`, and with DiSlord's NanoVNA-D firmware `capture
rle`, `refresh on`, `touch` and `release`. The differences the app knows: `version` says only the version ("1.2.52")
and `info` the board on its first line ("Board: NanoVNA-H 4"); the screen's size comes from the USB name (480 × 320
for the -H4, 320 × 240 for the others); each region of the live screen ends with the prompt and a new line
(`ch> \r\n`), the new line being text between regions; `data` lists a point a line, its real and imaginary parts
(NanoVNA-D prints `%f %f`), where a tinySA lists a level a line, so a program's `data` over the live screen is taken
as numbers in that form; and without the live screen there is no `waitscan`, so the app captures every half second,
leaving the sweep alone.

## Connecting

```
refresh off        a live screen left on by a viewer that crashed would pour in between replies
(a blank line)     a clean prompt
release            a touch a program left down let go (with none down, nothing)
version            "tinySA4_v1.4-252-g2b4aa51": an Ultra (480 × 320), firmware v1.4-252
info               the model on its first line: "tinySA ULTRA+ ZS406"
capture rle        the whole screen, once
refresh on         from now on, every region the analyzer draws
```

## The screen, whole: `capture` and `capture rle`

`capture` sends the screen raw: width × height pixels, row by row from the top left, each RGB565 in two bytes, high
byte first: 307,200 bytes on the Ultra (480 × 320 × 2).

`capture rle` (firmware v1.4-252 and later, Ultra models) sends it packed, in the RLE8 format of the NanoVNA-D firmware,
about 30 KB instead of 300:

| Bytes | |
| --- | --- |
| 8 | the header: `BM` (0x4D42, little-endian), the width and height (16 bits each, little-endian), 8 (bits a pixel), 1 (compressed) |
| 2 | the palette's size in bytes (little-endian) |
| 2 × colours | the palette, RGB565 each, high byte first |
| per row | the packed size (16 bits, little-endian), then the row's palette indices packed with PackBits |

PackBits: a count byte n, then n + 1 bytes as they are (n < 128), or one byte repeated 257 − n times (n > 128); 128 is
nothing. Older firmware, or a screen with more than 256 colours at once, answers `capture rle` with the raw screen
instead, so a reader tells the two apart by the header. Neither ends in a way you can find by looking for the prompt:
the prompt's four bytes can occur inside the picture. Read the reply by its length (raw: known at once; packed: once
the row sizes have come), then the prompt.

## The screen, live: `refresh on`

After `refresh on`, each time the analyzer draws a region of its screen it also sends it, as it draws it:

| Bytes | |
| --- | --- |
| 6 | `fill\r\n` (one colour) or `bulk\r\n` (pixels) |
| 8 | x, y, width, height: 16 bits each, little-endian |
| 2 or width × height × 2 | the colour (`fill`), or the pixels row by row (`bulk`); RGB565, high byte first |
| 4 | the prompt, `ch> ` |

A sweep sends the graph's 32 × 32 cells that changed, the text it redraws, and, with the waterfall on, each line of it
as the waterfall scrolls: about 150 KB a second with the small waterfall on. The analyzer keeps sweeping as usual.

Commands still work meanwhile: their echoes and replies come between regions. A region the analyzer was sending when a
command's echo went out can arrive with the echo inside it. An echo the app expects is taken out of the region, which
is kept whole. Otherwise the app checks that each region ends with the prompt and skips one that doesn't (that part of
the screen is redrawn soon enough). `refresh off` stops the stream.

Every region starts on the screen, and nearly all of them end on it. The analyzer sends each one as it tells its
display to draw it, without cutting it to the screen. A keypad's line of digits is cleared with fills 32 rows tall from
4 rows below the line's top, so they run 4 rows past the screen's bottom, which the display cuts off. The app cuts
them off the same way. Any other region that runs off the screen is taken for a damaged one, as its numbers can say
anything when a command's echo came inside them.

The stream goes on while no one reads it, so a viewer must turn it off as it lets go of the analyzer: tinySA Screen
does when it quits, before it lends the analyzer, and on `kill`. Only a crash leaves it on, and the next connection
turns it off.

## Keeping the picture right

- **Skipped regions.** A region skipped because a command's echo came inside it would leave that part of the copy
  stale until the analyzer happens to draw it again, which for a quiet corner may be never. When regions were skipped,
  the app takes one whole capture (live screen off and on again, then `capture rle` as the first sweep's drawing
  begins), at most once a second and never in the middle of a tap.
- **A quiet stream.** The analyzer turns its live screen off by itself when the USB link sleeps (the Mac sleeping, say),
  and nothing turns it on again. After 3 seconds without a byte the app sends `refresh on`: it runs beside the sweep
  without cutting it short, turns the live screen on if it was off, and its echo shows the console still answers. No
  echo within 2 seconds, and the app connects to the analyzer again.
- **A tap in progress.** While a touch is down the analyzer waits for its release with its sweep stopped, and none of
  the commands its sweep runs is answered, `capture` included. The app sends the release before it lets go of the
  analyzer (a borrow, quitting), and a bare `release` when it connects, in case a program ended mid-tap; with no touch
  down it does nothing. A touch a program's request leaves down is released as the request ends, 0.4 s after the
  touch at least, and a release in the request waits as long.
- **A busy Mac.** The thread reading the analyzer does as little as it can with each region. A command's echo, which the
  analyzer's shell drops while it draws, is looked for only where a region's name isn't whole: looked for through all
  the bytes not parsed yet at each region and each read, it took half the reading's time. The rest of the work on each
  picture (packing it for GIFs and the minutes kept, the window's peak hold, telling what covers the graph) is done
  beside the reading, one picture after another, in order. While it holds the analyzer, the app tells the Mac not to
  slow it down (an activity, latency critical). With its window out of sight (behind others, the display asleep, the
  screen locked), macOS otherwise held all of the app's threads at a low priority from 30 s after it started (App Nap,
  though the app's own activity kept the rest of App Nap off), and under eight busy loops the reading stopped for tenths
  of a second at a time. When the reading is held up all the same, the analyzer goes on sending, and the Mac's USB
  driver keeps what comes, hundreds of kilobytes, where the port's own queue shows a kilobyte: so the app reads all
  that's waiting before it parses any of it (and before it turns the live screen off for a job the paused way), which
  tells how far behind it is, and a region at the graph's first cell begins a new sweep's drawing even with no pause
  before it (two sweeps read back to back come with none). Begun within half a measuring of the drawing before, with
  16 KB or more waiting behind it, it was read back to back with that one, which ended a measuring earlier; with nothing
  waiting, the gap is the analyzer's own, a faster measuring (a wider RBW set at the analyzer, say), and learned. Where
  the graph's grid can't be seen as the live screen starts (a keypad, a menu over it), its left edge is the one found
  last on the connection, or the tinySA's own (x = 30). A recording as it ends, `capture` and a screenshot wait for the
  pictures taken until then. With 40 pictures waiting (a Mac far behind), the next is let go, with a notice in the Mac's
  log, and a recording's or `capture`'s reply counts them (`framesLetGo`).

## Taps

`touch x y` presses the analyzer's touch screen at a pixel (0, 0 at the top left), again as the finger moves, and
`release x y` lifts it. The firmware handles them as touches on its own screen, menus included, and times them as it
does a finger: a touch held half a second (its `BUTTON_DOWN_LONG_TICKS`) is a long press, which on the keypad's erase
key clears the whole entry and on a value in a form menu turns it into a slider. The mouse is the finger: the button
down is a touch, each move while it is down (at most 25 a second) another, and the button up the release. A right-click
holds its touch at least 0.6 s, a long press without holding the button, and any touch is held at least 0.4 s. The
analyzer sees a touch only when its UI next looks, once `touch` has stopped its sweep and its screen is drawn, which
with the live screen on takes up to a few tenths of a second, and a release that comes first takes the touch with it
(`remote_mouse_down`, read by `touch_check`). On firmware v1.4-333, taps over USB typed back to back, as the window's
Escape typed them, were noticed 0 times in 6; held 0.15 s, 10 in 14; 0.3 s, 6 in 8; 0.4 s, 22 in 24. The analyzer
times a press from when it sees it, so 0.4 s stays a tap, short of its long press (0.5 s). And a touch goes down 0.1 s
after the release before it at least: while a touch is down the analyzer looks for its release every 20 ms
(`touch_wait_release`), and a touch right after a release would make two quick clicks one long press.

Over the live screen, a touch or a release that isn't due yet waits for a later turn, the stream read meanwhile: the
analyzer looks for a touch only between its drawings, and a drawing it sends while the stream isn't read finishes only
once the Mac's USB driver has room for it. A release also waits while the drawing its touch came into is still coming,
1.5 s at most (`Session.longestHold`), so the analyzer has looked before the release clears the touch. Programs' jobs
wait for the taps. While a program holds the analyzer, clicks on the picture are locked.

The picture's pointer area stops 4 points inside the window's left, right and bottom edges (`ScreenView.pointerRect`),
clear of the resize band, where macOS shows its two-headed arrow. The peak list, hidden, is out of the window
(`ScreenAndList`), so it takes no clicks.

While a feeding program has the analyzer, the app writes the same commands to `taps` in the feed folder, each with the
time it was clicked, and the program types them ([Clicks as taps](INTEGRATION.md#clicks-as-taps)); it keeps each
touch down as long as it was clicked, so a long press stays one when it reads a touch and its release together. A
release is dated 0.4 s after its touch at least, and a touch 0.1 s after the release before it, so the program keeps
quick clicks as far apart too.

**Where a tap lands** (the tinySA Ultra's firmware, `ui_process_touch`). Over a menu a tap picks the item under it, and
a tap beside a menu closes it (a form menu ignores it). With no menu open the firmware tries, in this order: the SD card
icon on the left, which saves a screenshot to the card when the analyzer is set to; the labels down the left edge
(x under 30), each opening its quick menu or keypad (the Scan label opens SPEED); a marker near the tap, picked up to
drag; the line along the bottom, whose left part gives the jog wheel to START and right part to STOP, a second tap
there opening its keypad, while its middle (x from 310 to 410) switches between START/STOP and CENTER/SPAN; and the
strip along the top (y under 25), which gives the jog wheel to the markers. The bottom line's part starts 10 pixels
above the graph's bottom: y over 300 with no waterfall, but a waterfall shortens the graph (to 240 pixels with the
small one, 180 with the big one, 90 with the biggest), and everything below it counts as the bottom line, y over 230,
170 or 80, the waterfall included: a tap on the waterfall at x 360 switches to CENTER/SPAN. Anywhere else opens the
menu where it was last left: after a quick menu, a tap on the graph opens that quick menu again, not the top menu.

**The keypad.** A number is typed on a keypad that covers the analyzer's screen, and the firmware runs it as a loop of
its own (`ui_process_keypad`): no sweep until it closes. `waitscan`, which waits on the console's own thread for a
sweep to end, then holds the console until the keypad closes (or the jog wheel moves). From firmware v1.4-260 a
command the sweep runs (`sweep`, `menu`, `pause`, `data`) is refused at once with "keypad active" (a `keypad` failure
for programs). Earlier firmware gave up on one after 20 s (four waits of 5 s) with "Command timeout" and no prompt.
The app reads what the screen shows (`ScreenState`: the graph, a menu, the number keypad, the keyboard for a name, the
SD card's file browser, a file it couldn't show, a form of large buttons, another screen) from its pixels, and sends
no such command of its own while a keypad is open: a band waits, and older firmware's picture after each sweep becomes
a picture every half second. Programs' commands still go, and get the analyzer's answer. The app refuses `waitscan`,
and `wait` alone, itself, as the analyzer isn't sweeping. A keypad can open before the picture shows it, so before the
app sends either one it asks the analyzer `sweep`, which it refuses at once while a keypad is open. Nothing is drawn
until a key is pressed, so a feeder's picture of the keypad stays live however old it gets, with no "No new picture"
note.

**Typing a value.** While the picture shows the number keypad, the window takes the keys typed on the Mac
(`KeypadTyping`) and keeps the value itself. The tinySA would show nothing of it until it's set. The keypad is read from
the picture once, as typing starts (`NumberKeypad`): its right column says which keypad it is (G, M and k for a
frequency; µ, m and a minus for a level; three blank keys for a plain number; m alone for a time; n, µ and m with
SCALE's 1-2-5 keys), so a unit typed is taken as that keypad's (m is MHz on a frequency keypad, milli elsewhere), and a
key it doesn't have is refused. Its keys' glyphs are the very bitmaps the firmware draws a typed value with (its 16 × 22
number font, `draw_keypad_button` and `draw_numeric_input`), so the window draws the value from them on a layer over the
picture: the line right of the keypad's name in the line's own background, then each character where the firmware places
what's typed, from x 64, 2 pixels apart and 12 before each group of three digits counted from the period. Laid over
CENTER's keypad, "45" comes out as the tinySA drew it when 4 and 5 were typed on its keys, every pixel. Return sends
`text VALUE` (firmware `cmd_text`, in the shell's own thread): it fills the keypad's buffer, sets the value as the
keypad's unit or ×1 key does (`set_numeric_value`, so a value out of range does what it does there), and the keypad's
loop ends on the flag it sets (`remote_text`), the graph drawn again, or the form that opened the keypad. It's typed as
a tap is, after the taps clicked before it, and only while the session's copy shows a number keypad as it goes: sent
with no keypad open, the firmware sets the last keypad's value and leaves the flag set, so the next keypad anyone opens
closes at once. After a tap's release the copy is trusted once it holds what the analyzer did with it: half a second on,
a read of the live screen that finds nothing more coming (or a capture, taken for it while the live screen is off). The
analyzer acts on a release at once, and a Mac held up past the half second has read nothing of the graph it drew as the
keypad closed. `text` came in v1.4-105, waiting for the sweep thread then. It runs in the shell's thread and ends the
keypad from v1.4-107, and is the same from v1.4-109 to v1.4-345 but for v1.4-231, which bounds its copy into the 14-byte
buffer. The window keeps a value to 12 characters and a unit, the keypad's own limit, and types nothing on older
firmware.

**Clicks and keys in one value.** On a number keypad every touch above the value line lands on a key, four columns of
120 pixels and four rows of 72 (`keypad_apply_touch`), and the firmware acts on it as it's let go (`num_keypad_click`):
a digit or the period goes on the line, the minus turns the sign, the erase key takes the last character off or, with
none, cancels the keypad, and a unit key, ×1 or ENT sets the value with its suffix and closes the keypad. A blank key
and the line itself do nothing. The window keeps to that (`KeypadInput`). Until a key is typed, clicks go to the tinySA
as touches, and the window follows its line: read from each picture in the keypad's own glyphs where
`draw_numeric_input` puts them (anything else on the line, half drawn or not read right, isn't taken), with each click
passed on applied as the firmware applies it, so a key typed right after a click goes on from it before the picture
shows it. From the first key typed the window holds the value, started from that line and drawn over it, and the
keypad's keys work on it: digits, the period, the minus and the erase key edit it, a unit key sends it with that key's
suffix in place of one typed, and none of those clicks reaches the tinySA. As `text` replaces the tinySA's own line,
what's drawn is what's set, a tap the tinySA missed included. A change on the tinySA's line that the window's clicks
don't explain (a touch on its own screen, its jog button) drops the value typed and shows the tinySA's. ⌫ past
characters of the tinySA's own cancels the keypad as Escape does, its erase key tapped until the keypad closes. Once a
value is sent, clicks are the window's and keys beep until the keypad closes. After a click that closes the keypad is
passed on, clicks are the window's for a second, so a double click's second can't land on the graph behind the closing
keypad, and keys beep for 3 seconds, so Return pressed out of habit after a unit key doesn't send the value again. Keys
wait longer because the click's tap may wait behind taps clicked before it. A value sent and not yet typed when the
keypad leaves the picture is taken back, and the window says it wasn't sent, unless a click passed on before it closed
the keypad, which then shows what that click set. One not typed 5 seconds after Return is taken back too, and the window
says it wasn't sent in time. If the keypad is still open 3 seconds after the value was typed on the console, the window
says the tinySA kept it open. The keypad is read only once drawn whole, its line last.

**A screen that waits for a touch.** CONFIG › VERSION clears the screen, writes the versions, and waits in a loop of
its own for a touch or the jog button (`show_version`), drawing the time again every 0.32 s. TOUCH TEST (until the
jog button is pressed), a calibration's end ("Touch screen to continue") and a picture the file browser shows wait
the same way. No sweep runs meanwhile, and of the commands the sweep runs only `capture` is answered (firmware
v1.4-333 runs it from the wait itself). Any other holds the shell for 20 s, deaf to everything typed meanwhile, a
touch too; then the shell says "Command timeout", with no prompt, and runs what was typed. No "keypad active" is said
there, as the source of firmware v1.4-333 and v1.4-345 has it.

So the app takes a tinySA Ultra's screen with no graph on it for one that waits (`ScreenState.other`: none of the
grid's grey lines, three of which, a quarter of their dots showing, make a graph). Its own work waits as for a
keypad, the peak hold isn't drawn, and a click is typed as ever, which closes the Version screen. A screen that waits
draws no sweep, so the live screen has the last word: two sweeps' drawings in a row begun at the graph's first cell
while the copy shows such a screen say the analyzer sweeps (the copy gone stale while the live screen was off, a grid
in a colour the picture isn't told by). The app's work then goes as on the graph, and one whole capture puts the copy
right. With no live screen the copy is the last picture taken, so before work is held back for what it shows, a
picture is taken now, a second apart at most. A NanoVNA's screen isn't judged this way (a NanoVNA-H4's is 480 × 320
too, and a Smith chart alone has no grid across it).

Where the graph is still on the screen (a calibration's end, a picture from the SD card), the app can't tell and the
command goes. With no answer, it waits for the prompt as long as the firmware holds the command (20 s from when it
was sent, and 2 s), fails the work, and keeps the analyzer: only a console that still doesn't answer then is taken
for gone. The rest of a program's job for the sweep isn't sent after such a command.

**Escape** takes the analyzer back to its graph with the analyzer's own touches, one at a time:

- On the number keypad, its erase key (`touch 300 252`). Each press erases a character, and with nothing typed the
  keypad closes, the value unchanged.
- On the keyboard for a name (a file, a preset, a band), its ← key (408, 264). It's held 0.9 s first, which clears the
  name (the firmware takes 500 ms for a long press), then pressed, which closes the keyboard with nothing renamed or
  saved. Only PRESET › STORE stores its slot even then, as on the tinySA itself.
- On the SD card's file browser, its X (460, 310), whatever mode it's in. A file is never tapped, as DEL mode deletes
  one at once.
- On the box the browser shows for a file it can't open, the middle third of the screen, which closes it.
- On a menu, a tap on the graph beside it (the firmware closes a menu on a touch outside it).
- On the tinySA Ultra's Version screen (CONFIG › VERSION), one tap on its first line: any touch closes it. It's told
  by its form, not its words: black and one light grey, ten lines of words at least from one left edge 5 pixels in,
  the first (the analyzer's name) at the top in a larger font, and nothing else drawn. It's touched once, and if it
  stays, Escape says so.

Each touch waits until the part of the screen it touched has changed, as through a feeder the next picture may still
be a sweep from before the touch was typed, and Escape stops at the graph, after 24 touches or after 15 s. A screen it
doesn't know is never touched, as a touch there can act: on firmware v1.4-345 a firmware file opened from the SD card
asks UPDATE FIRMWARE?, and a touch on its button starts the update, and a touch ends USB DISK MODE. That includes a
form of large buttons (MODE, LEVEL CAL: black right of its buttons,
where a menu has them), whose buttons can start a calibration, and the touch calibration screen, which stores every
touch as calibration. Each of these screens is told from the firmware's own drawing: the browser's raised and sunk
button edges along its bottom, the keyboard's keys every 48 pixels over the white line with the name, and the box's
grey title and white field on a black screen.

One press is the app's (`FrequencyRow`): on a tinySA Ultra's 480 × 320 screen showing its graph, the frequencies
under it, where the firmware (`touch_lever_mode_select`) takes a first touch to pick the start or center (columns 30
to 309) or the stop or span (from 410), and a second to open the number keypad for it. Its row starts 10 above the
graph's bottom (310, or 240, 180 or 90 with a waterfall, which the row then takes in). There the span picker opens
instead and the analyzer gets nothing; with ⌥ held it goes through. Only the start's side does this: columns 310 to
409, the word STOP, switch START/STOP and CENTER/SPAN on the analyzer, and the stop's side (from 410) picks the stop
there, as on the tinySA itself. Each picture is read for what covers the graph
(`ScreenState`): over the number keypad or another keypad the peak hold isn't drawn, and over a menu only left of it
(the window masks its layer; a GIF's moments and a still leave those pixels as the screen has them).

## Programs' commands

Other programs' console commands (`send`, a session's lines) go to the analyzer through the same connection the
window uses, one job at a time, in the order they came. Commands written together are one job, each still answered
on its own. A few are never passed on (`AnalyzerConsole.withheld`): `refresh` and `capture`, as the app keeps the live
screen and reads captures its own way (`screenshot` stands in for `capture`), `scanraw`, whose reply is binary, and
`reset`, `dfu`, `clearconfig`, `touchcal` and `touchtest`, which could put the analyzer out of reach or erase its
calibration. A job goes one of two ways.

**The paused way.** `refresh off`, the commands one after another (each reply up to its prompt), then the live screen
on again 0.4 s later unless another job came meanwhile: a program's next command usually comes within that, and then
costs no capture. Settings always go this way: a setting redraws the screen (a span change, all of it), and its
reply would be lost among the regions.

**Over the live screen.** A job that only reads goes with the live screen on and the analyzer sweeping, so the window
and its GIFs keep every sweep. A sweep shows as a burst of regions over the graph, milliseconds apart, then a quiet of
half a second or so while the analyzer measures the next. Regions left of the graph (the battery, the clock) don't
count. A tinySA draws each sweep from the graph's first cell (on a tinySA Ultra the cell at (30, 0), in 186 of 186
drawings logged), and a new sweep can't begin before it has been measured: so a region that isn't that first cell, less
than 0.9 of a measuring after the drawing's last one (as the last four gaps between drawings say), is the same drawing
still, even when the time going by closed it while the Mac held the reading up after a parse (its rest then read from
the USB driver's backlog, timed as it came); after a longer pause too (5 s at most), while the drawing is under three
quarters of a whole one (the first sweep after the live screen came back against its own whole size). That's the Mac
held up reading the stream (busy), the analyzer waiting on USB meanwhile: under 8 busy loops the pauses inside a drawing
were up to 0.48 s. Commands go two ways in firmware v1.4-333 (commit 347a1df):
- **Shell commands** (`status`, `marker`, `frequencies`, `version`) are answered at once by the shell thread, which
  outranks the drawing. They're sent in the quiet between drawings, so their reply never comes among the regions.
- **Sweep-thread commands** (`data`, `vbat`, a setting read back) set a flag that breaks off the sweep then running
  after its current point. They run once the sweep returns. The levels are written point by point as they're measured,
  so a read that cuts a sweep returns that sweep's first points with the rest of the sweep before, and a max hold merges
  the cut points. The sweep thread runs a pending command right after a sweep, before drawing it. So these are sent the
  moment a sweep's drawing begins, from the parsing of its first region: they run before the next sweep measures
  anything, that one breaks off at its first point (the point thrown away), and nothing is cut. A `data` gets the sweep
  whose drawing began. With nearly as much of the stream waiting behind that region as the drawing could hold (the Mac
  behind on it, so the drawing may be over: the latest drawings' size says how much), the read goes with the next
  drawing instead. With 16 KB or more waiting (read from what the Mac's USB driver kept), the drawing's own size isn't
  known: the smallest of the latest sweep-sized drawings must leave a quarter of a drawing still to come, or the read
  goes with the next drawing, a sweep later, the one between counted unread. One asked while the first sweep since the
  live screen came back is drawn, not read yet (the program slow, the Mac busy), is sent at once when that drawing has a
  quarter of a drawing's bytes or more still to come, as the latest four drawings' sizes say, and nothing the analyzer
  sends only after a drawing (a reply, a capture) has come since it began: it runs after it all the same, and gets that
  sweep.
- `waitscan 1` then `data 2` in one job: the read goes with the drawing of the sweep waited for, and both replies'
  `t0` and `t1` are that sweep's own, from when it began (the drawing before it ended) to when it ended (its drawing
  began). When the read went with a later drawing, the times are that sweep's. These times are when the regions came,
  not when the Mac got round to them: with bytes already waiting behind a region (the Mac busy for a moment), it came
  that many bytes earlier at the rate the analyzer sends, as the latest drawings with no pause inside say.
- A whole capture (`capture rle`) goes the same way, as a sweep's drawing begins. The analyzer runs it in its sweep
  thread: sent while a sweep is measured, it would break that sweep off, the sweep's first points already in the traces
  (a max hold's among them) and in no read. Sent as a drawing begins, it runs after that drawing, before the next
  sweep measures anything, and its whole screen comes in the stream after the drawing's regions (found by its header),
  then its prompt. A screenshot's capture goes with the next drawing.
- When the live screen comes back (after a job the paused way, a hold with it off), `refresh on` goes first, and the
  capture that makes the copy whole again goes with the first drawing that's a sweep's own; until it comes, the copy is
  the screen as last seen with what's drawn since. The sweep under way when the live screen came back began as the last
  command of the sweep thread ended (a resume, a read or a setting the paused way), or a capture did. The few regions
  the analyzer redraws as the live screen comes on (88 bytes, 30 ms after `refresh on`) aren't a drawing: a region of
  under 64 pixels doesn't begin the first one. When the sweep's start was under 2 s before, the first drawing after
  `refresh on` is that sweep's own if it begins most of a sweep's measuring later (0.8 of it, as the last four gaps from
  a drawing's end to the next one's start say): a read due goes with it too, so the first sweep after a `menu 1` that
  resumed the analyzer is read. When the live screen came back in the middle of that sweep's drawing (its regions at
  once after `refresh on`, and not from the graph's first cell, where a drawing seen from its start begins), only its
  rest is seen: a read's `t1` is when it began, worked out from the bytes of it not seen at the fastest rate a recent
  drawing came (with the live screen off, nothing held it up) and how big that first drawing was the last time it was
  seen whole, but not before a measuring after the sweep began; its `t0` a measuring before that. One that begins sooner
  is what the analyzer redraws as it resumes: on a tinySA Ultra with firmware v1.4-333 and the waterfall on, the rest of
  the waterfall (25 to 36 KB) came 6 to 9 ms after a `refresh on` sent during it, and the first sweep's own drawing (the
  whole graph, 287 KB) 0.75 to 0.86 s after `menu 1`, 0.6 s measured. That redraw isn't counted as a sweep, and the next
  sweep began as it ended. Otherwise the first drawing carries no read or capture, and its size isn't counted among the
  drawings': it can be the rest of a drawing under way. Under 1 KB, it isn't counted as a sweep and its end isn't taken
  for a sweep's start. The measuring time is learned afresh after a setting that may change it (a span other than the
  one set already, RBW, a sweep time, a menu other than `menu 1`). With no drawing in time (the analyzer paused), a
  capture goes the paused way: there's no sweep under way to cut then.
- With the live screen off for a holder (`picture`), a picture comes after each sweep the holder runs, as that sweep
  ends (the analyzer paused then). A picture each so many seconds, asked for with `every`, breaks off the sweep under
  way when the analyzer sweeps: with no live screen, a sweep's end can't be waited for. Connecting takes one capture
  before the live screen comes on (there's no picture yet), which breaks off the sweep then under way.
- The shell echoes each character at once, but not while its USB output is full of a drawing: on a tinySA Ultra with
  firmware v1.4-333, a read sent as a drawing began came back with no echo at all, its reply once the drawing was over
  (0.27 s and 165 KB of a drawing with the waterfall later), then the prompt. So the reply is the text from the moment
  it's sent up to the prompt, echo or not. Should an echo come inside a region instead (whole, or a few characters at a
  time), the parser takes it out, wherever its pieces are, the region kept whole; the shell's prompt too. A reply that
  doesn't come within a few sweeps' time is read again with the next drawing, then the paused way; but while the
  drawing it went with is still coming (held up by a busy Mac slow to read it), it's waited for, 30 s at most. A read's
  reply that isn't numbers alone (text taken from among the regions, seen once on a busy Mac) is read again the same
  way, never given as levels.
- `waitscan N` isn't sent: it's done as the Nth sweep begins to be drawn, that sweep whole then. Asked with a read
  after it while the first sweep since the live screen came back is drawn, with time left for the read to go with it,
  that sweep is the first.

When no sweep has been drawn for three sweeps' time (3 s at least, 5 s until the sweep time is known, learned afresh
after a setting), `status` is asked over the live screen: a shell command, answered at once, cutting nothing.
"Paused", the rest of the job goes the paused way; "Resumed" (a slow sweep), it waits on. A drawing without end goes
the paused way at once. A paused analyzer whose last sweep broke off draws nothing in its graph. One whose last
sweep completed (after `waitscan`) redraws it without end.

**Quiet access.** A session holding the analyzer can turn the live screen off for its hold (`picture`, `live` false):
then a picture after every N sweeps it runs, or every S seconds, and no pausing of the live screen around each
command.

**Who goes first.** A request that would change the analyzer is let in only when no other program holds it and the
person at the window isn't keeping it or recording (a session made before the recording began goes through, as the
recording shows its work). Another program's hold makes it fail at once with `busy`, unless it has a `wait`; the
person keeping the analyzer or recording makes it wait as long as they do (with a `wait`, that long at most, then
`held`). It waits in line, the window naming who waits, and requests go on in the order they came: one that comes as
the analyzer is let go waits behind those already waiting, and one that nothing holds back goes on past those still
held back. A session's hold is taken in the same step as the check that it's free, so two programs never both hold it.
Programs that only look (`status`, `peaks`, a screenshot from a fed picture) never wait.

**Paused, then sweeping again.** `waitscan`, `wait`, `scan`, `pause` and a single trigger leave the analyzer paused.
A session that found it sweeping (its `status` at its first console command) and leaves it paused has it sweeping
again as it ends: `status`, and on "Paused", `menu 1` (the top menu's PAUSE, a toggle), then `status` again. A keypad
open refuses `menu 1`, so a number keypad is closed first. It never sends `resume`, which starts the max holds,
minimum holds and averages over.

**The MCP server.** `tinysa-screen mcp` is one more program on the control socket: one session for the agent's whole
time, named after its client, each tool one request in it. It never opens the analyzer's port. Its rules sit in the
server, on top of the app's: the tools its options leave out aren't offered, `send` passes on only a list of safe
commands (`MCPServer.sendable`), a change waits 30 s at most for the person (`wait`), and a hold the person asks back
is let go between calls or as the running call ends. A hold is also let go by itself after 10 minutes without a call
([MCP.md](MCP.md)).

## The tinySA's setup

Peak hold reads Trace 1, so the app wants it live: on, its calculation off, not frozen, no SUBTRACT. Changed at the
analyzer, Peak hold goes off with a note and a button that makes it live again. The rest of Settings › Recommended
Setup (`AnalyzerSetup.Item`) is put right only when asked, and only where it differs. The guide lists the items
([The tinySA's setup](GUIDE.md#the-tinysas-setup)).

`SetupKeeper` keeps track of the setup. It reads it (`AnalyzerSetup.read`: `trace`, `calc 1` to `calc 4`, `marker`,
`status`, `level` and `sweep`, then the left panel and the waterfall of a picture drawn after them, the panel read with
Vision), follows the commands sent through the app since, and reads it again once it may have changed another way.
The window reads it as the tinySA is found and, once no program's session is open, as a Trace menu opens, after the
analyzer's own menu closes (TRACE may have been used there), and a few seconds after a program's commands that may
have changed it. While the latest picture shows a screen where the analyzer waits for a touch (a keypad, or a screen
with no graph on it such as CONFIG › VERSION), these reads, and the setup put right as the tinySA is found or before a
program's work, are put off with nothing sent: the commands a read sends run in the sweep and get no answer there. The
window makes them once its graph is back (`SetupReads`), and a program's work goes on at once, the setup left as it
is. Each read's line in the log says what asked for it. The setup is put right:

- As the tinySA is found: Trace 1 alone, without asking.
- On Reset, and by the check at launch (the first time the tinySA is found each launch, when the person agrees).
- Before a program's screenshot, recording, peaks or levels, over USB from a tinySA Ultra, unless the request says
  `--no-reset` (MCP: `"reset": false`) or its session set the analyzer itself. Peaks and levels get Trace 1 live
  anyway. Within a program's session the setup is put right from what's known, as a read would cut the sweeps the
  program reads: nothing is read unless nothing is known yet, and the waterfall, the signal generator, zero span and
  MULTI BAND are left alone. The command line alone reads the setup between sweeps as a session opens.

Some items take more than a command:

- **The waterfall** has no command. DISPLAY › WATERFALL is pressed (`menu 6 2`, then `menu`, which closes any menu
  left open), each press the next size (small, big, biggest, off), four presses at most. Each press is judged from the
  second picture drawn after it, as the first can be from before it. It isn't pressed while the analyzer is paused,
  when that button is SINGLE SWEEP.
- **MULTI BAND** has no command either. FREQUENCY › MULTI BAND is pressed (`menu 3 6`, `menu`) only when the panel
  just read shows it on, as it's a toggle, and the last span the app saw (or 0 to 800 MHz) is set again, as MULTI BAND
  leaves the first band's span. A band chosen while the latest picture shows MULTI BAND turns it off first. The press
  goes by the button's place in the menu, so it's made only on firmware where the source has it there
  (`AnalyzerSetup.multiBandPressVersions`): `menu` numbered a menu's buttons from 0 when it came in v1.4-105, numbers
  them from 1 since v1.4-106 and closes an open menu first since v1.4-109, and from there to v1.4-345 FREQUENCY is the
  top menu's third button and MULTI BAND the sixth of its menu. On another version, or when the analyzer doesn't say
  its version, nothing is pressed, and the setup's outcome says to turn MULTI BAND off on the tinySA.
- **AUTO attenuation** is turned off with `attenuate 1`, then `attenuate 0`. Firmware v1.4-333 acts on `attenuate`
  only when the value differs from the one in use, so `attenuate 0` alone leaves AUTO on at 0 dB. The panel's Atten is
  green when set by hand, white on AUTO at 0 dB and red on AUTO above it.
- **Trace 1 frozen** (TRACE › FREEZE) can't be read from the console. `FreezeWatch` tells it from the pictures: Trace 1
  the same to the pixel through four sweeps over 2 s or more, while the waterfall or the other traces go on changing.
- **The signal generator**: leaving it (`mode input`) sets the analyzer's own defaults, so the setup is read again
  after it.
- **The level unit** (`LevelUnit`, `UnitWatch`). The tinySA's levels are in its unit (LEVEL › UNIT: dBm, dBmV, dBµV,
  dBV, Vrms, Vpp, W or RAW): the labels, `data` (plot.c `value`) and the markers' readouts. Each picture's print of the
  unit's text under the reference level (rows 15 to 23 of the panel, lit or not, whatever its colour) shows a change at
  once; the unit's name is the one seen with that print before, or the tinySA's own list (`trace`, asked between
  drawings, again every 5 s until it answers). The peak hold starts over on another print, live and in replays, and
  stands aside in a unit that isn't decibels; its state says the unit for the labels, the box, the Side List, its CSV and
  `peaks` (`ControlReply.unit`). The Ref level hold acts only in a known decibel unit, its margins in decibels, and
  puts AUTO back on as the unit changes if it had set the level. tinySA Markers write Trace 2 in dBm (dBmV 46.99 dB
  over it, dBµV 106.99, dBV −13.01) and write nothing in the others.
- **Ref level hold** (`ReferenceHold`, over USB). On AUTO the tinySA raises the reference level a division as a signal
  comes near the graph's top, and lowers it as soon as the signal is gone. When AUTO raises it, the app sets that level
  by hand (`trace reflevel <dBm>`) and does AUTO's job meanwhile: a division up for a signal near the top, and
  `trace reflevel auto` once nothing has come within a division and a half of the top for the hold's time. That time
  follows Instant replay memory unless another is chosen (5 minutes while that's off). AUTO doesn't go back on while a
  recording runs, and the app puts it back on as it lets go of the analyzer. The hold never touches a level someone
  else set, and a program's session that sets the reference level itself has it until the session ends. `status` says
  what's held (`referenceHeld`, `referenceAutoAt`). With Peaks › tinySA Markers it also keeps the markers' points
  (`marker`, listed every 2 s while the graph changes) under their readouts' text, which the firmware writes two to a
  row from the graph's top, row j's text 1 + 16 j pixels down and 11 high (plot.c `cell_draw_marker_info`): a point
  must be 16 × rows − 4 pixels down, 12, 28, 44 or 60 for one to four rows, its symbol (14 pixels above the point)
  free to touch or cover the last row. In decibels at 10 dB a division that's 5, 11.67, 18.33 and 25 with the small
  waterfall (24 pixels a division), 3.87, 9.03, 14.19 and 19.35 with none (31), 6.67, 15.56, 24.44 and 33.33 with the
  big one (18), and half the graph at most. A level raised for the markers alone comes down as soon as they need a
  division or more less, held 3 s (`Rules.markersSettle`): to the level they need in whole divisions, or AUTO back on
  when that's AUTO's level or no marker needs room; Clear Peaks puts AUTO back on at once
  (`ReferenceHold.markersStartedOver`). A level held for AUTO's own rise keeps the hold's time.

The Mac's log says what each read found and what each set-up sent (category "setup"), and what the reference level
hold did and why ("reference hold").

### A clean start

A recording that starts clean (`cleanStart`) first waits for a quiet spell (`QuietSpell`). It reads each sweep's own
levels as the live screen draws them (`waitscan 1`, then `data 2`, which cuts nothing), never Trace 2's held ones, and a
sweep is quiet when no point is 15 dB or more above its median level, or at a level given. The spell is the seconds from
the first quiet sweep's start to the last one's end. A sweep the reads missed isn't counted as quiet, as it could have
held a signal, but the quiet seen before it still is: reads that fall behind (a busy Mac, fast sweeps) make a spell of
the sweeps they saw rather than none. The 2 s it waits for by default are three quiet sweeps in a row at 902–928 MHz and
RBW 300 kHz. On the bench there, an RFID reader's minute-long inventory left single sweeps without it (5 of 57), never
two in a row, so no spell came inside it, and a spell came 2.6 s after it ended. A `status` first says whether the
analyzer is paused, and its panel as last read whether a trigger is armed: either way no sweep comes on its own, and a
read would make it sweep, or wait for the trigger until it gave up, so there's no wait.

The wait can be long, so the request is let change the analyzer again just before the clear, as when it came: another
program's hold that began meanwhile fails it, and the person keeping the analyzer or recording makes it wait, then wait
for a fresh quiet spell. Then it sends `calc 2` with Trace 2's own mode, after the setup. Firmware v1.4-345's
`set_average` sets `dirty` each time a trace's CALC is chosen, the same mode too ("Clear calc on second click" in
`sa_core.c`), and the sweep after it is a first pass with new settings: every trace that isn't frozen takes that sweep's
level, Max Decay's ages start over, and so do the holds and averages of the other traces. There's no command that clears
one trace alone. On a tinySA Ultra+ ZS406 on v1.4-345, Trace 2 in Max Decay held a burst at -10 dBm, and the first sweep
after `calc 2 maxd` read -73.9 dBm at most (`data 1`), the noise floor. `calc` runs in the sweep thread and breaks off
the sweep under way, so the sweep after it is the fresh one. The command goes with the live screen off for a moment, and
the analyzer meanwhile draws sweeps on its own screen alone, redrawing only the cells that changed there. Its drawings
over USB could then leave cells of the old traces in the Mac's copy, so the recording waits for a whole capture sent
with the first sweep drawn after the command (`Session.screenNow`), and begins with the frame of it. While the analyzer
is paused or waits for its trigger there's no fresh sweep, and the reply says the traces clear with its next one.

## Bands

A band is two commands, `sweep start <Hz>` and `sweep stop <Hz>`, sent with the live screen paused for a moment
(`refresh off`, the commands, `refresh on`, then a whole capture as the first sweep's drawing begins), and `sweep`
before and after to read the span. They go one at a time in the order that keeps start below stop: the analyzer takes
a start above the old stop as a zero span (start and stop meet), and switching to a zero span resets its sweep time.
The firmware's own two-number form, `sweep <start> <stop>`, always sets start first, so it can do that when going up in
frequency. `sweep` runs in the analyzer's sweep thread, so sent the paused way it cuts the sweep under way short: the
app reads the span when a band is chosen and with the rest of the setup ([The tinySA's setup](#the-tinysas-setup)),
never to keep the menu up to date.

The Band menu is the user's band list (`BandList` in the defaults' `bandList`): bands and lines between groups, the
built-in groups to start with, after any bands saved by earlier versions (`savedBands`, read once).

- **The span picker** (`SpanPicker`, `FrequencyScale` and `EdgeSnap`): the chart is logarithmic, a decade the
  same width anywhere, as radio charts are drawn, so 100 kHz to 6 GHz fits and a 26 MHz band is still a hand's width
  when zoomed. Its bands (`ChartBand.all`), each with what it's for and where (Americas, Europe, worldwide), go in up
  to six lanes, the first free one in order of start, so overlapping bands stack. A box shows its band's symbol and
  the longest of its names that fits (`ChartBand.names`: the whole name, without its brackets, then without the word
  the symbol says), else the symbol alone. A dragged end keeps the distance from the pointer it was grabbed at, snaps
  to the nearest edge of a band shown within 10 points, holds it until dragged 24 points away, and is otherwise rounded
  to a step of a thousandth of what the chart shows (a 1, 2 or 5); with ⌘, ⌥ or Control held (Keynote's key, and
  Adobe's) it doesn't snap. The scroll wheel over the chart zooms around the pointer when pushed away or pulled back
  (a notch of a mouse's wheel by a quarter, a trackpad's points by 0.6 % each, whichever way natural scrolling turns
  them) and moves along sideways. The boxes below take a typed number alone as GHz under 10, MHz from 10 and hertz from
  100,000 (`Frequency.parseTyped`); dragged sideways (`ScrubField`), Start, Stop and Center move as an end dragged on
  the chart at half the pace (⌥ a tenth, ⇧ four times), and Width grows or shrinks by ten times every 250 points, to
  two figures. A width button keeps the center, moved along to stay in range. The range shown is the analyzer's by its
  model (`AnalyzerRange`), from the name it gives over USB, or its USB product when another program feeds its
  pictures. Set sends the span as a band does; the span read when the picker opens is the analyzer's own over USB, or
  what the screen's labels say while a program feeds the pictures.
- **Borrowing from a feeder** (`OwnBorrow`): while a program feeds the pictures, a span (Set, a band, `sweep`) or the
  analyzer's markers (for a feeder that doesn't follow the window's choice, or one that says `off` while they show) wait
  in the session until it has borrowed the analyzer: its note `PID tinySA Screen` in `~/.tinysa-busy`, created
  exclusively (never over another program's, which goes first for up to 10 s); the feeder says `lent` to tinySA Screen;
  the session connects as over USB (retrying the port quietly while the feeder lets go) to the tinySA Ultra whose port
  the feeder had open as it was asked (with more than one on USB and that not known, none; with an original tinySA on
  USB too, spans aren't offered while the original is the one it has open), does the work, keeps the analyzer 1.2 s so
  the window shows what it did, lets go and removes its note. A keypad found open is said at once, and the analyzer
  given back. Through the lend, the feeder's last word on the markers stands. An "off" the analyzer wasn't there for is
  sent again 10, 20 and 30 s later at most, never while a keypad shows.

## Peak hold

The window's peak hold reads the analyzer's screen, not the analyzer: the analyzer's own traces, markers and settings
are left as they are, and a feeding program's pictures are all there is when it has the analyzer. When a program reads
every sweep's levels (`data 2`), the peaks of a recording and of `peaks` come from those instead (`LevelHold`,
`LevelPeaks`), to a sweep point and 0.01 dB, with `"from": "data"`. That needs every sweep they show read. Otherwise
their peaks are the screen's, and `unread` says how many sweeps weren't read.

- **The graph**: the horizontal grid lines are the rows where much of the width is the grid's grey, dotted; the
  evenly spaced run of them is the graph's grid (24 rows a division with the small waterfall, 18 with the big one, 9
  with the biggest), and its left edge is the first column with a grid line down it.
- **The trace**: in each column of the graph, the highest pixel of trace 1's yellow, alone or where it's ORed with the
  grid or another trace (red and green full, blue not). One column a sweep point on a tinySA Ultra. The analyzer
  writes its markers' readouts ("1: 166.4MHz -55.4dBm") in the same yellow at the top of the graph; the trace is one
  unbroken line, so yellow in the top two divisions that ends there, with more yellow below it, is that text and is
  passed over. Each marker's symbol (the firmware's `marker_bitmap`, drawn over the traces) is a plate in its trace's
  colour pointing down at the marker's point, its number in black on it: on a tinySA Ultra 9 pixels wide and 13 high,
  with a black border on its top and sides (7 by 10 without one on a tinySA). The plates are found by that shape,
  their top and tip whole (a line from point to point never runs down from one row in three columns side by side),
  and the trace counts from its highest pixel outside them.
- **The labels**: the level labels at the graph's right and the span under it, enlarged smoothly, dark on light, and
  read with the Mac's text recognition (Vision) at four and at eight times, the two reads having to agree. Look-alike
  letters are taken for what they look like ("$TART", a Cyrillic "М", "Ö" for an O), each level label belongs to the
  grid line at its top, and the labels that agree on one step a division win (a misread is outvoted). A level label
  ending in a minus was read upside down, as macOS 27 does now and then, and is turned back ("09-" is "−60"); one
  without its minus may be negative ("30" for "−30"). They are read again only when the white pixels around the graph
  change. Another span starts the hold over; other levels of the same span (the reference level, by hand or by the
  analyzer's automatic reference level, the decibels a division, the waterfall's size when both layouts' labels have
  been read) move each held level to its row on the new scale, at the graph's top or bottom when it's beyond them, its
  peak keeping its number and time. Frames taken while the live screen comes back after a pause, until a whole capture
  lands on the copy (3 s at most from the first resume, never put off by another), are marked
  (`Snapshot.levelsMayBeStale`, kept in recordings): the window's copy of the screen is the screen as last seen with
  what's drawn since, and after a reference level set meanwhile it showed the new labels over the trace drawn at the old
  levels (measured on a tinySA Ultra+: the noise read 10 dB high). The holds that read levels from pictures (the
  labels, the reference level hold, tinySA Markers' held trace) pass a marked frame over, in replays too; recordings,
  GIFs, the window and programs get every frame. The tinySA's own AUTO changes, with the live screen on all along, mark
  none. A column's frequency is
  the span spread over the graph's width as the firmware draws it (plot.c: point `i` of `n` at column `(i × width +
  (n − 1) / 2) / (n − 1)`, the last past the right edge), not over one column fewer, which put the labels up to a
  point high toward the right. The first reading after a macOS update takes most of a minute: the text recognition
  compiles its models for the Mac's Neural Engine, once for each program and macOS version. The window shows the
  frequencies and levels once that's done, and `tinysa-screen peaks` waits for it. Labels read once are kept in the
  feed folder's `labels.json` (`LabelCache`), keyed by their pixels, so a later process (the command line, the app
  opened again) knows them at once. What changes the hold wholesale (starting over and why, other levels, labels
  changed or unreadable) goes to the Mac's log: `/usr/bin/log show --predicate
  'subsystem == "io.github.tolgabalci.tinysa-screen"' --last 1h` (the full path, as zsh has a `log` command of its own).
- **What covers the graph**: the analyzer's menu, its light buttons down the screen's right side, and its keypads,
  light over most of the screen, are told from the graph by their pixels (`ScreenState`, as Escape tells them). Under
  a menu the hold carries on: the trace is read left of the menu (its buttons and their edges would read as levels at
  the top of the graph), the graph stays the one held (found beside the menu it's narrower, and the hold would start
  over), and what's held under the menu stays as it was. The menu covers the levels at the graph's right edge, which
  the labels' fingerprint goes by, so there the hold tells whether the span or the levels changed by what the menu
  leaves in sight (`Graph.sidePrint`: the span's text left of the menu, and the panel's reference level, unit and
  decibels a division). The hold is drawn up to the menu's left edge and not over it (`PeakHold.menuEdge`). With a
  keypad open nothing is read at all (the analyzer doesn't sweep while one is).
- **Peaks**: a top of the held trace that stands at least the minimum height (6 dB) above the valleys on either side
  (before the next higher ground) and above the trace's median, its noise floor, and at least the relative height (33%)
  of the way from the floor up to the strong peaks (`PeakRule`): the average height of the highest three quarters of
  the 20 highest tops, the most a hold labels, so the bar doesn't depend on how many labels are asked for. With nothing
  strong on air, the minimum decides. Strong signals raise the bar, so the noise near the floor beside them goes
  unlabeled. Averaging the strong peaks with the next ones keeps a few very high peaks from hiding a signal well over
  the floor. Against the single strongest, a third of the way up from a floor at −73 dBm to a reader at +8 dBm would
  hide everything under −46 dBm. Measured on 409 GIFs' worth of an RFID bench's sweeps (266 with a strong peak), the
  labels under 11 dB over the floor went from 409 to 33, and 5 of 3,368 labels 20 dB or more over it went too, beside
  12 or more peaks 60 dB over. With three or more peaks near the top of the screen and almost nothing else, the bar
  reaches a third of theirs, about 26 dB. The same rule judges the levels read with `data 2` (`LevelHold.peaks`), the
  bar worked out over the tops as found on both, before peaks a label would show alike are joined. Settings › Peak
  hold sets both values, which a program's request can change for itself (`minHeight`, `relativeHeight`). Each
  column's held level keeps the time of the sweep that first reached it, so each peak has the time its level came in;
  the box lists the peaks in that order. Peaks a label
  would show alike, at the same megahertz and decibels (a signal's two tips, or a signal that drifted a column or two),
  are one peak (`PeakHold.together`): at their middle, at the highest one's level, timed from when the signal first
  showed there.
- **Drawn into a GIF or a screenshot** as the window draws it (`PeakPicture`): the line in the hold's colour edged in
  black, crisp; the tags, boxes and labels opaque, their words in eight shades over them, so a GIF's colours stay exact.
  The recorder keeps the hold's changes with the frames (and always the latest, so a recording knows it from its start),
  and each moment of a GIF draws the hold as it was then.
- **Where labels go** (`PeakLabels`, the same for the window and for pictures): each label's spots around its peak are
  priced once. Right above its top and centred on it costs nothing; centred higher with an arrow straight down costs 100
  and half the arrow's length; shifted with its peak still under it, 150; shifted further with an arrow, 200 and its
  length (four to six times that for a shallow arrow); beside the peak, 300 or 400; below it, 600. Each column of the
  held line a label covers adds 2. A label right by its peak needs no arrow unless another peak's top is right by it
  too, or, for one beside its peak, right under it: there it would read as that peak's label, labeled or not (the held
  line's other peaks, `PeakHold.unlabelled`: every top 6 dB tall, the ones the rising bar left unlabeled among them). No label covers a peak's top, labeled
  or not. An arrow is at least 5 times the gap a label keeps from its peak, so its line shows as well as its head, and
  passes by no other labeled peak's top. An arrow starts at the middle of the label's edge facing the peak: its bottom
  for a label above the peak, its top for one below, the side for one beside it. The labels are laid out together
  (`LabelSolver`), the oldest peak's first so a newer one gives way. A label whose spot of last time is still clean
  stays there, in its form. Each other label takes its cheapest clean spot, near its peak, then anywhere in the graph
  and the room above it: clean meaning a margin clear of every other label and their arrows, with no arrow crossing
  another or passing behind a label. Where none is clean, the labels around it are freed a ring at a time and laid out
  again together by an exact search; then its crowd goes in tiers above and below the peaks, or a row side by side, or
  its arrow runs under another label's corner, and only then does it take a smaller form. The layout then moves each
  label while one gets cheaper, keeps a clean spot where it was, brings far labels nearer, and swaps two labels whose
  arrows get shorter or stop crossing. With room above the picture, a far label tries a second round with the room
  near its far neighbours' peaks freed (a neighbour's room is held only while that neighbour needs it more), and a
  label far from its peak is laid out afresh with its neighbours once more, taken only where clearly nearer. A label never goes back onto a spot it left a moment ago while where it is now
  is still clean. Last frame's places (`LabelMemory`, by peak number while the peak is within a few columns of where it
  was) are where each starts. Laid out off the main thread, most frames in a few thousandths of a second and nearly
  all within a tenth, on RFID inventories at the window's size. The labels' edges and the arrows are in a colour of
  their own, the Mac's theme colour unless another is chosen, so neither is taken for the held line. With the peaks listed (in a box, or
  in the list beside the screen), each peak's number goes in a small tag of the hold's colour, placed the same way:
  right above its peak where there's room, by the same rules where peaks crowd or the graph's top is too near. A tag
  keeps 2 of the screen's pixels from its peak, a label 4 (`PeakLabels.tagGap`, `labelGap`), so that a tag beside its
  peak can sit level with its top, and one at the graph's top finds room by it.
- **A GIF's hold** (`Clip.peaksReplayed`): the recording's frames replayed through a hold of their own, with one period
  for the whole GIF (the editor's Peak hold time: the entire recording unless changed, or a minute to five). With New
  peak capture, it starts empty at the GIF's first frame, the frame showing then taken as coming in then; without,
  it starts from the hold the recording had at its start (`PeakHold.seed`: each column's level kept from when it came
  in, so the period lets go of it on time) and carries on. Each frame's labels say what the window's hold had read them
  to say just after it (they aren't read again), and a span it read only after a moment is known from its first frame: a
  span chosen during the GIF has its frequencies at once, and nothing of the span before is held over. The window's hold
  notes a frame's state at the frame's own time (a feeder's picture is dated when the analyzer drew it, before the app
  has it), so the frame the window held its peaks back on (the analyzer's markers on it) is the one the GIF leaves bare,
  however soon the next one came. Clear Peaks pressed while recording starts the GIF's hold over there, and while the
  hold was off it has none; another period chosen while recording (the window's hold started over, its next state a
  moment later with the new period) is no start over in the GIF. Under a millisecond a frame in the app as built (420
  frames in a third of a second): the editor replays a moment after the period or (for New peak capture) its start stops
  changing, and the size estimate and the GIF saved do the same.
- **The analyzer's own markers** (`AnalyzerMarkers`, the Peaks menu's last choice): markers 1 to the number of peaks
  labeled turned on (8 at most), each tracking a peak, the rest off; the app's hold off. They hold their peaks on
  trace 2 (`trace 2 view on`, `calc 2 off`, `calc 2 maxh`), which the app starts over on Clear Peaks, and Max Decay
  moves to trace 3 (`calc 3 maxd`, `trace 3 view on`, or `off` while peaks are kept for under a minute). Over USB, with
  no feeder, the app then places them itself and lets trace 2's levels go point by point (`HeldMarkers`, below). A marker and its readout take their trace's colour (firmware v1.4-345's `marker_color()`), and the
  tinySA ORs the colours of traces on the same pixel (`cell_drawline`): trace 3's magenta over the green draws white,
  apart from the live yellow, where trace 4's red would draw yellow. `calc` sets `dirty`, so Clear Peaks starts Max
  Decay over too. They follow trace 1, the live one, when trace 2 or 3 is on at the analyzer in another mode than Max
  Decay, or a feeder has the analyzer. Any other choice sends `marker n tracking off` and `marker n off` for all eight,
  `marker n trace 1`, and where they held on trace 2, `calc 2 maxd`, `calc 3 off` and `trace 3 view off`, Trace 2 then
  shown or hidden as the set-up has it: a marker turned off keeps its tracking otherwise, and one turned on again later
  (at the analyzer, or by another program) would jump to a peak. Before 1.7.0 they held on trace 3 (`calc 3 maxh`),
  Max Decay staying on trace 2: a hold from then moves to trace 2 when the app finds the tinySA. The choice goes to a feeder in `markers` in
  the feed folder (`FeedMarkers`: `on` for these, `off` for anything else); one that follows it says what it did in its
  state.json (`"markers"`), and then shows its own markers for `on` and keeps every marker off for `off`, the app
  sending nothing (unless markers still show 3 s after another choice while it says `off`, one turned on by a click on
  the picture: then the app sends its own "off", borrowing the analyzer from a feeder that lends it). Markers are told
  on the screen by their symbols in any trace's bright colour (`Graph.markerSymbols`), on the graph beside the
  analyzer's open menu too (left of its buttons), not under a keypad; the app's peaks step aside from the first picture
  with them (`MarkersWait`, the check running before the peak hold hears of the picture; on a tinySA Ultra's screen also
  where the app can't turn them off, the window saying why once a minute at most), and after two in a row where it can,
  the Peaks menu says the analyzer's markers are on. Another choice while the analyzer is lent to another program keeps
  its "off" until the app can send it (`markersOffPending`). For five seconds after the app turns them off (15 through a
  feeder, and 10 from a feeder's first picture, or from a following feeder's `"on"` as it holds the analyzer again after
  a lend: `MarkersWait.graceBegins`), pictures still showing them are taken for the analyzer catching up; a feeder that
  follows the choice is waited for until it says `"off"` (10 s past that grace at most), and meanwhile the app's own
  peaks aren't drawn, so the two never show together. Each picture is judged with the status it came with: a feeder's
  status is told before its picture goes to the frame handlers, which run in the order they were added. Markers count
  only where the app can turn them off: over USB, or from a feeder that follows the choice or lends the analyzer (one
  that has never lent is passed over until it lends the analyzer for a span, asked of it again a minute after it didn't;
  one that has lent before is only told to try again).
- **tinySA Markers placed by the app** (`HeldMarkers`, with `RollingHold` and `MarkerPlacement` in TinySAKit): while
  the markers hold their peaks on trace 2 and the window has the tinySA over USB with no feeder. A hold of its own runs
  on every picture in the background, the Labels' `PeakHold` with Settings' rule, number and Peak hold time, reading
  the live trace where the tinySA's holds meet it as white (`Graph.traceRows`' `whiteHidesLive`: trace 3's magenta ORed
  with the yellow or the green), and passing over the markers' plates of any trace's colour. Beside it, a model of
  trace 2 a point at a time. Point `i` of `n` is drawn at column `(i × width + (n − 1) / 2) / (n − 1)` of the graph,
  and a column holds the line from its point half way to each neighbour (`Graph.traceRuns`): its top tells whether the
  live trace came back to a level (the line to a strong neighbour lifts it: later, never sooner), and the point's own
  level (the top where the point is at least as high as its neighbours' columns, the run's bottom otherwise) is what a
  point is lowered or put back to, so no level the point never had is written. Each is kept at its highest a second
  over the Peak hold time, with trace 2's level as Max Hold would make it. A point is due once its level is more than 3
  dB over the live trace's highest of the hold time, judged as of the latest picture (pictures still on the frames
  queue may show the live trace back at it). A point a picture can't show (under a menu, a keypad, labels not read,
  the first three pictures after the labels' levels change, a picture the session marks as maybe stale, a gap of more
  than a sweep and a half between pictures)
  counts as the live trace back at its level, so a level goes later rather than sooner. Trace 2 is read exactly
  (`sweep`, `calc 2`, `data 1`) before points are lowered, after each batch of writes, and every hold time (15 s at
  least, a minute until cleared): a level the pictures missed, and a rise since the last read no picture showed (Max
  Hold rises only where the live trace reached it), counts as seen as it's read, and a point lowered as its own level
  was reached in the sweep the write went with is put back, every point written checked once a picture newer than its
  write has come (the sweep's own picture may still be on the frames queue). The hold time's buckets are let go as of
  the latest picture, not the read's time. Whether trace 2 follows the live trace is shown by a probe that goes with
  every batch on one of its own points: the one whose level is nearest the live level the latest picture showed there
  is written `trace 2 value p -150` instead of its level, and the read after a later drawing (`Session.between` gives
  the drawing each went with) has the next sweep's level there (Max Hold, which the firmware updates point by point as
  it measures: `sa_core.c`) or still -150 (frozen, TRACE › FREEZE, which no console command reports:
  `setting.stored`). That read's last line writes the point's level, after the level is read, so the next sweep's
  level shows there for one drawing as the point goes down, on no point the batch didn't lower (an earlier design
  probed an untouched point and dipped it: on a tinySA Ultra+ with the noise under the graph, point 0 held at -60.75
  dBm showed -76 to -85). A burst there in that sweep goes back in. Frozen, that batch's points go back to their
  levels from before, and a probe goes alone, on a point due, every 15 s, until one shows it follows. Not judged while
  `status` says the tinySA is paused (it draws then without measuring), nor from a read whose reply was lost after its
  last line: those batches stay to be undone with the next one. The judging read is refused, nothing sent, if a
  setting may have changed since the batch (a span set: the point's level would go into the new span's trace), and the
  model starts again as after another span. As the app lets go of the tinySA, as a program's session opens and as the
  markers stop being placed, a probe out has its point's level written if the last probe showed the trace following,
  and the batch is undone if it showed it frozen or none has been judged; a frozen trace's writes not put back yet go
  back too. After Clear Peaks or another span, what was out goes back at the next read if the trace kept its levels
  (frozen: Clear Peaks' `calc` and a new span leave a frozen trace as it was). `data` prints levels in the tinySA's unit and `trace 2 value` takes
  dBm (plot.c `value`, main.c `cmd_trace`): the unit is read with every read (`trace`'s list), and writes go in dBm
  (dBmV 46.99 dB over, dBµV 106.99, dBV −13.01); another unit has what was out sent first in the old one. In V, Vpp, W
  or RAW, or with no trace listed (the unit not known), nothing is written and no marker placed: Trace 2 stays in Max
  Hold, and the markers follow the peaks themselves, as they do once 15 pictures of the graph in a row have labels
  that aren't read (the window's peak hold doesn't always read them in dBµV; menus and keypads don't count), placed
  again after 5 in a row with them read. A point is lowered to the live trace's
  highest of the hold time, never under it. Nothing is written while the latest picture isn't of the graph (a menu, a
  keypad), and nothing read then but for a probe out and a read every hold time (15 s at least). A level beyond the graph
  is drawn on its first row or its last inside (the row above the bottom grid line), and taken as that level or
  beyond. The points due go as `trace 2 value i level` (firmware v1.4-345, main.c `cmd_trace`: `measured[1][i] = v`, no
  `dirty`, so nothing else starts over, and Max Hold carries on from the value), 64 at most with one drawing. The
  reads and the writes each go as one write when a sweep's drawing begins (`Session.between`): the firmware's shell
  thread hands them to the sweep thread one by one, each after the drawing and before the next sweep measures, so no
  sweep is cut (the next one waits a few milliseconds a write, and a `data` read's text). They aren't a program's
  reads (`lastReadSweep` stays). The session counts the work that may change a setting (a span set, the app's own
  commands, a program's settings, clicks on the picture, a value typed for a keypad), and refuses writes worked out from
  a read before any of it, as it may have started every trace over. After a refusal nothing is written until the next
  read. The markers then go where Trace 2's own peaks changed (`HeldPeaks`: `LevelHold.peaks` on the model's levels,
  exact from `data 1` and raised by the pictures since, by the Labels' rule, a peak keeping its number while its top
  stays within 2 % of the points), once a second at most: marker 1 on the highest, the others each kept on its signal
  while that's held (so the readouts stay put), a new peak taking the lowest marker free in the Side List's order. A marker
  the app has on that two `marker` lists in a row don't show was turned off at the tinySA: it's left off, and its peak
  without a marker, while Trace 2 holds that peak (`MarkerPlacement.off`), even when higher peaks take its place among
  the Number of peaks. Not the
  Labels' peaks from the pictures: with Max Decay on Trace 3 its magenta over the green draws white, which the
  pictures' live trace takes in, and markers landed on flanks while a peak the green held went unmarked; and a new hold
  time started the pictures' hold over, every marker off. Each sits on its peak's highest point, refined as the
  firmware's `interpolate_maximum` does from the model's levels,
  with `marker N <Hz>` (or `marker N <point>` at the span's ends, where `set_marker_frequency` doesn't look), which
  turns the marker on and its tracking off. A marker coming on gets `marker N trace 2` and `marker N delta off`
  first, and those with no peak `marker N tracking off` and `marker N off`. These are the shell's own commands, sent
  between drawings (`Session.console`, reads), never through a borrow from a program feeding the pictures (they fail
  at once instead, as Trace 2's reads and writes do). Nothing is read or written while a program has a session open or
  holds the analyzer: every marker that may be on with its tracking off (placed, or in a placement that may not have
  gone) gets `marker N tracking on` as a session opens, once (not later in it: the program may be using the markers by
  then), as they do as the session lets go of the analyzer (`Session.beforeLetGo`: quitting, lending it; one that goes
  through after that is handed back at the next), only ever to the tinySA they're on (its port and model, as the
  session says them): another analyzer connected meanwhile gets nothing. After the session every marker is set again. The model goes on
  with the pictures meanwhile, and what's due is caught up after. Trace 2 read in another mode than Max Hold (a
  program's set-up, say) gets nothing written, and is put back in Max Hold as Clear Peaks puts it (`calc 2 off`, `calc
  2 maxh`, every trace starting over), a minute apart at most. The work is logged in the category "markers".
- **The list beside the screen** (`PeakLog`): a row a peak, matched from one hold to the next by its number and place
  (2 % of the graph's width, as the numbers are kept), its level and time brought up to date while it's held, kept
  once it's gone; a peak that comes again after it went is a new row. Its CSV file is the rows as the list shows them,
  the time with its date and a plain minus for the level, for a spreadsheet.

## The app's two looks

The app has two looks, and Settings › Appearance › Theme chooses between them (`AppTheme`): its own, in Dark, Light
or Auto, and on macOS 26 and later Liquid Glass, always dark.

macOS draws a program the way of the SDK its file says it was built with, Liquid Glass from macOS 26's on, and
decides it once, as the program starts: glass in every control, title bar and menu, or in none. From macOS 27 a
program built with a newer SDK can't opt out (`UIDesignRequiresCompatibility` is ignored). So `scripts/build-app.sh`
puts the program in the app twice. `tinysa-screen` has macOS 13's SDK written into it (`vtool -set-build-version`),
the oldest macOS the app runs on, and has the app's own look on every macOS. `tinysa-screen-glass` is the same
program saying the SDK it was really built with, and has macOS 26's look. As the app starts, before anything of
AppKit's is asked for, the copy that's running hands over to the other one if the other's look is the one wanted
(`LookChoice.handOver`, an `execv`): the same process, so the Dock, the window's place and the settings are the
same. Dark, Light and Auto change at once. Only a change to or from Liquid Glass takes a restart, which Settings
offers. Built with Xcode 16 there's no second copy, and the Liquid Glass choice isn't offered.

- **The app's own look** is drawn by the app (`Look`, `LineIcon`, `ToolbarLook`, `MenuLook`): neutral greys, buttons
  with no outline that fill under the pointer and while pressed, and thin line icons. The whole window is on a
  material of the Mac's (`Frost`), which shows what's behind the window, blurred, while the window is in front, with a
  wash of black over it under the picture and the side list, or of a very light grey while the window is light. The
  picture's black is drawn clear, and its traces, grid, words and waterfall stay opaque. While the window is light
  they're drawn in light colours (`LightPicture`), each colour worked out once and kept in a table, the waterfall in a
  scale of its own that's clear at its quietest, and the analyzer's menus and keypads as they are.
- **In Liquid Glass** the system draws the glass. The toolbar's buttons are segments of the system's segmented
  controls, a group to a glass platter (`GlassSegments`), and the window's content is the system's inspector as wide
  as the window (`ScreenAndInspector`), so the picture and the side list lie on one sheet of the system's glass.
- **One model.** What the window has is said once and each look only draws it: the toolbar's buttons, their order
  and groups (`ToolbarPlan`), how they give way as the window narrows (`ToolbarFit`), and the side list
  (`PeakListView`, its colours and sizes from `SideListLook`).
- **The theme colour** (`ThemeColor`) is the Mac's own unless Settings › Appearance › Theme color says another: a
  button that's on, a highlighted row, the circles around the list's peaks and the labels' edges are in it.
- **A recording keeps the analyzer's own pictures**, black and all, in every look, so its GIF can be made light or dark
  (below, under [The file](#the-file)).

## Firmware without the live screen

If `refresh on` gets `refresh?` (an unknown command), the app falls back to one picture after each sweep:
`waitscan 1` (one sweep, then the analyzer pauses) and a capture, in turn. The analyzer's own screen shows PAUSED
between them. As the app lets go it asks `status`, and on "Paused" sends `menu 1` (the top menu's PAUSE, a toggle), so
the analyzer sweeps on its own again with its max holds, minimum holds and averages kept: `resume` would start them
over (it recomputes the sweep's frequencies).

## GIFs

### One frame a sweep

The analyzer draws each sweep in a burst of regions a few milliseconds apart (about 140 regions in a quarter of a
second on a tinySA Ultra with the small waterfall), then sends nothing while it measures the next sweep (about half a
second at its usual speed). The app takes a frame of its copy of the screen once the regions pause for 100 ms, so each
frame is a whole sweep, never one half redrawn. A big waterfall makes the analyzer pause for some tens of milliseconds
inside a burst while it scrolls, which the 100 ms rides over. When the regions never pause, with very fast sweeps, a
frame is taken every half second. Each picture a feeding program writes is a frame, at the time the file is dated
(the app looks for one ten times a second, so a picture replaced sooner than that may not be seen), and so is each
capture when the firmware has no live screen. A frame the same as the one before isn't kept twice.

### Keeping the last minutes

Frames are kept in memory packed with LZFSE, a few tens of kilobytes each. The last 5 minutes are kept all the time
(Settings › Recording › Instant replay memory: 15 seconds to 10 minutes, or off), from the screen as it was when it
began, so a recording can start before Record is pressed: it holds on to its frames from as far back as those went,
and the editor's GIF is a part of them.

Another program's recording runs as long as it asks, hours if it likes, and reads its frames only once, as it ends. So
a frame older than ten minutes (the most the window keeps or records), and older than any recording of the window's own
still running, goes to a file in the temporary folder while a program records. The peak hold's history goes with it:
with a period the hold has a new state at nearly every sweep, a row and a time for each column of the graph, 16 KB on
a tinySA Ultra. Both are read back as the recording ends, for its peaks and its GIF. So a long recording's memory
stops growing after its first ten minutes. New frames past 256 MB in memory go to the file too. The file is deleted
as soon as it's opened, so it's gone with what's in it, however the app ends. Short of that, nothing goes to the disk
until a GIF is saved.

### The file

- **Colours**: the GIF's colour table holds the screen's own colours in the order they first appear, so nothing is
  dithered. A tinySA's screen uses well under the 256 a GIF holds, waterfall included; a colour beyond those (only a
  feeding program's pictures could have one) takes the nearest.
- **Light or dark** (`GIFOptions.theme`): a dark GIF has the analyzer's own pixels. A light one has each picture in
  the light window's colours as it's made (`LightPicture.Painter`), each colour worked out once, over the light sheet's
  plain grey, with the light labels (`LabelColours`) and a light strip. Everything else is the same: the moments, the rows
  that changed, where each label goes. Last recording's small picture and preview tell a light GIF by that grey and read
  it as they read a dark one.
- **Only what changed**: after the first, each image is the rows that changed since the frame before, from the first
  to the last, across the whole width, drawn over it (disposal: keep), every pixel in its own colour. The smallest
  rectangle around the change with its unchanged pixels transparent, as GIFs were made before 1.1.2, is a fifth to a
  half smaller, but a site that shrinks a GIF image by image, fitting each to a width (groups.io does, as ImageMagick
  does resizing to a width without `-coalesce`), scales an image narrower than the GIF more than the rest and puts it
  out of place, and what shows through its transparent pixels piles up frame after frame. Images as wide as the GIF,
  with nothing transparent, come out right.
- **Compression**: GIF's LZW, with codes from one bit more than the colours need up to 12 bits, and a fresh table when
  it fills. Each image's code size is just enough for the colours it uses.
- **Timing**: the GIF's moments are a tenth of a second of the recording apart, or a fiftieth of a second of playing
  when it plays more than five times faster, so every frame shows (Full); with fewer frames a second, a frame's share
  of a second of playing (at 10× and 2 a second, every 5 seconds of the recording). They're on whole multiples of that
  on the clock, each the screen as it was then, so a frame shows up to a moment late and the clock's seconds fall on
  moments. Each image stays up until the next one that differs, in hundredths of a second counted from the start so
  nothing drifts, and none is shorter than two hundredths, which players take as they are (one they take as ten). A
  pause at the end is one more image, held.
- **Room above the screen**: the labels are laid out with the most room the window's took in the recording
  (`Clip.labelRoom`), over the GIF's own pictures, so they can use less of it than the window's did. The most any
  picture uses is known only once all are made. Only the first image covers the rows above it, as they never change, so
  that one is compressed again without them and the others move up by as many rows. Every label is where it was, for no
  more layouts. The editor makes the GIF in the background for its estimated size, and its preview has that GIF's room.
- **The strip**: the text drawn with the Mac's system font in eight shades, white on black like the analyzer's (black on
  the light grey in a light GIF): the day,
  date and time at its right ("FRI, Nov 27, 2026", the day in capitals), the time into the GIF of its length at its
  left, counted on the clock's seconds so both tick together, in a bar that fills a step each tick (square but for its
  corner pixels, so its colours stay few: a grey to come, a blue played, the text's eight shades over each). Each tick
  adds an image of the strip's rows that changed, half a kilobyte at the screen's size and one and a half at twice that,
  so the clock runs on while the screen keeps still. The app notes the time of every picture that comes, the ones the
  same as the one before too, which aren't kept twice; a moment with none in the second before it (or twice the
  recording's usual time between two pictures, or its time between moments when faster, if that's longer) is drawn in pink. Through the pause at the end, "END OF RECORDING" in red: in the
  middle, or left of there as far as the widest date and time can reach; on a screen too narrow for all three (the
  original tinySA's, 320 pixels), the date and time step aside for the pause. All of it is laid out once for the whole
  GIF, so nothing moves as it plays.
- **A comment** in the file says where the picture came from and when.

Measured on 48 seconds of a tinySA Ultra watching the busy 915 MHz band with its big waterfall on, 63 frames, the date
and time under the screen: 2.0 MB at the screen's own size and 5.0 MB at twice that, the waterfall being most of it (it
changes all over every sweep). The same frames with the waterfall's rows blanked take 178 KB and 442 KB. The smallest
rectangles with transparent pixels took 1.7 MB and 4.3 MB, and 121 KB and 303 KB: whole rows cost a fifth more with the
waterfall and a half more without, the clock's ticks being most of that. Making either GIF takes a quarter of a second
at most.

## Threads

- **The session's thread** (`Session`, "tinySA session") owns the analyzer's port: it reads and parses the live screen,
  sends the taps and programs' jobs, one at a time, and takes the frames. The rest of each frame's work (packing it for
  the minutes kept and for recordings, the window's peak hold, what covers the graph, the analyzer's markers) runs on
  the frames queue, one frame after another, in order.
- **Reading labels**: the peak hold and the reference level hold read the screen's labels with Vision on queues of
  their own, at a low priority, never on the main thread. The setup is read and put right off the main thread too.
- **The control socket** (`ControlServer`): a thread accepts connections, each connection gets a thread of its own,
  and a session's requests are read on one more.
- **GIFs** are made on a queue of their own (`GIFController`), and the editor's size estimate on another.
- **A replay** plays on a thread of its own (`Replay`).
- **The MCP server** is a process of its own, and answers each tool call and resource read on a thread of its own.

## The Mac's log

The app logs to the subsystem `io.github.tolgabalci.tinysa-screen`, in the categories "live console" (the connection,
the live screen and programs' work), "clicks", "peak hold", "reference hold", "markers", "setup", "replay", "window"
and "mcp".
In zsh, `log` is a command of its own, so read it with `/usr/bin/log`:

```bash
/usr/bin/log show --style compact --info --last 10m \
  --predicate 'subsystem == "io.github.tolgabalci.tinysa-screen" AND category == "clicks"'
```

## Known limits

- On a Mac under heavy load the reading can fall behind the live screen, whole sweeps waiting in the Mac's USB driver.
  Reads then go with later drawings, a few sweeps late, until the session has caught up.
- A sweep's `t0` and `t1` are worked out from when its regions came, less the time the bytes behind them took at the
  rate the analyzer sends. When the Mac stops the app's process in the middle of a drawing, or while a drawing is on
  its way over USB, they can be off.
- A read that falls back to the paused way is given the latest counted sweep's number.
- A faster measuring (a wider RBW set at the analyzer, say) is learned late, as the median of the latest four gaps
  between drawings, and not while the session is more than 16 KB behind the stream.
- A frame is taken once a drawing's regions pause for 0.1 s. So a sweep that ended up to 0.1 s before a recording began
  can show in its GIF as a frame after its start, while its levels are left out of a `"from": "data"` peaks list
  without being counted as unread.
- Over USB, when the tinySA's markers are turned on at the analyzer, the window can show its peak labels with them for
  a fraction of a second: the window draws the screen as it comes, and the markers are looked for in each frame. GIFs
  never show the two together.
- With Peaks › tinySA Markers, the room kept under the markers' readouts changes the reference level up and down as
  their peaks come and go: up as soon as a marker needs it, down about 3 seconds after they need a whole division
  less. Each change makes the tinySA start the sweep under way again, so a reader's bursts that come and go cost a
  sweep at each change, and Max Hold and Max Decay redraw at the new scale. Fewer markers (Settings › Peaks ›
  Number of peaks) take less room and change it less often.
- With Peaks › tinySA Markers and Trace 2 frozen at the tinySA (TRACE › FREEZE), points tinySA Screen still has to put
  back are dropped when the span changes, or a setting that may have been the span, unless a probe still out shows
  the trace kept its levels: the trace may have been unfrozen meanwhile and started over in the new span. Those points
  keep the lower levels written to them until the trace is cleared.
- The window finds the trigger line where 16 or more of its blue pixels show in a row. A line the traces cover almost
  all along isn't found, so a press on it waits to be a click or moves the window instead of dragging the trigger
  level.
- Whether the tinySA is in MULTI BAND, which decides whether the trigger line counts across the whole graph or each
  band's line only over its band, is as the panel was last read. Changed at the tinySA since, a press near a band's
  line can be taken the other way until the next read.
