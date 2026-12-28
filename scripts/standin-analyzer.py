"""A stand-in for a tinySA Ultra (firmware v1.4-333) on a pseudo-terminal, for checks of the live screen with no
analyzer and no window: a debug build's command line opens it in place of USB when TINYSA_SCREEN_STANDIN_PORT names its
port (scripts/live-check.py). It behaves as the firmware's source says (commit 347a1df):
- Sweeping, it measures for --measure seconds (nothing drawn), then draws the sweep: a burst of real regions from a
  recorded live screen (Tests/TinySAKitTests/Fixtures/stream.bin.deflate), at up to --rate bytes a second (150 KB by
  default, and live-check.py's 600 KB is about what a tinySA Ultra sends while it draws). As over USB, a reader that
  falls behind holds the drawing up: it's over once its last byte is taken.
- The shell echoes each character at once, and answers its own commands (status, marker, frequencies, version, info,
  waitscan…) at once, but reads nothing more while a command for the sweep thread waits to run (the shell thread waits
  for it in main.c), so replies come in the order the lines were sent. While a drawing fills its USB output, the echo is dropped (--echo dropped, the default: what
  firmware v1.4-333 does on a tinySA Ultra, none of the echo's characters anywhere), lands whole in the middle of a
  region (--echo whole), or a character at a time among the drawing (--echo pieces).
- Commands for the sweep thread (data, vbat, a setting read back, capture, pause, menu…) run only when a sweep returns:
  sent while it measures, they break it off (a cut, logged, its first points in `data`'s levels, as measured[] is
  written in place); sent while it's drawn, they run after the drawing, the next sweep measuring nothing before (no
  cut). Either way the next sweep measures once the command's reply is sent, at --rate (the firmware runs the command
  to its end in its sweep thread, its reply written over USB: on a tinySA Ultra the first drawing after a capture came
  a whole sweep's measuring later), however slowly the program reads it.
- Paused after a completed sweep (waitscan) with the live screen on, it redraws without end; paused in the middle of
  one (pause, menu 1, PAUSE on its own screen), it draws nothing.
- `waitscan N`, and `wait` alone (one sweep), run in the shell's own thread (main.c cmd_waitscan and cmd_wait): the
  sweep paused, N fresh sweeps run, the prompt once they're done. Meanwhile the shell reads nothing: what's typed isn't
  echoed or run until then. With a keypad open and --keypad-stops-sweeps no sweep comes, so the shell reads nothing
  until the keypad closes, as firmware v1.4-345 leaves its console deaf until a touch closes the keypad or the lever
  is pressed (no keypad check for the shell's own commands, and the wait ends only on a pause or the lever).
- As the live screen comes on (`refresh on`), a few regions of its graph are redrawn 30 ms later (88 bytes, no sweep's
  drawing), after every other `refresh on` (--redraw); turned on in the middle of a drawing, the rest of it comes.
- `data 2` gives each point of sweep n the level -(50 + n % 40) but two peaks, the same every sweep (point 100 at
  -20.25 dBm, point 300 at -35.5): a whole sweep has one level besides them, a cut one two.
- Each sweep draws the next part of the recorded screen, then a small square in its graph coloured by the sweep's
  number, so the screen changes every sweep (a GIF frame each).
- SIGUSR1 presses PAUSE on its own screen (a pause the program doesn't know about), and again to sweep. SIGUSR2 opens a
  keypad on its screen, and again closes it: meanwhile it answers the sweep thread's commands (capture aside) with
  "keypad active", as the firmware does.
- `touch X Y` and `release X Y` work as the firmware's remote touch (main.c cmd_touch and cmd_release, ui.c touch_check):
  a press counts only if ui_process looks while it's still down, which it does at once while measuring or idle (the
  sweep breaks off), but during a drawing only once the drawing is over. A release typed before then loses the press.
  The log says "touch seen" or "touch lost" for each, so lost clicks can be counted with --usb-buffer 0. While a press
  is down the analyzer doesn't sweep, and its sweep thread waits for the release (ui.c touch_wait_release), running
  none of its commands, capture included: each holds the shell as on the Version screen below, the release typed
  after it run only once the command has timed out.
- --stale-every N: every Nth sweep's drawing comes 4 KB at once, its first regions with more behind them, as a reader
  that fell behind finds a drawing (from the graph's first cell, as each sweep's); with TINYSA_SCREEN_STALE_BYTES
  lowered, a debug build takes that drawing for too late to send a read with.
- --measure-change N:SECONDS: from sweep N on it measures SECONDS, as when the person sets another RBW at the analyzer
  (no program's setting says so).
- --peak-in-sweep N:POINT:LEVEL: sweep N's levels have a peak no other sweep has, at POINT and LEVEL dBm.
- --lose-replies K,...: the Kth `data 2` it takes (counting from 1) gets no reply at all, as one lost among the regions;
  --junk-replies K,...: one that isn't numbers. Each is logged with its mode, `lost` or `junk`: no level of that sweep
  reached the program.
- With a keypad open (SIGUSR2, or --keypad at its start), a capture is its screen with the keypad over the graph (the
  raw screen, as firmware answers `capture rle` with more colours than it packs), the grid hidden.
- --number-keypad: the keypad is the tinySA Ultra's number keypad (FREQUENCY › CENTER, as tinySA Screen saw it:
  Fixtures/screen-keypad-center.rgb565.deflate), drawn over the live screen as it opens, in rows as the firmware's
  draw_keypad sends it, and given by a capture; no sweep comes while it's open (--keypad-stops-sweeps). A touch let go
  on a key works as ui.c's num_keypad_click: a digit or the period goes on its line (12 characters at most), drawn as
  draw_numeric_input draws it, in the glyphs of its own keys; the erase key takes the last one off, or with none
  cancels the keypad; G, M, k and ×1 set the value (logged, `keypad set` by `key`) and close it. The
  screen is cleared as it closes, and the next sweep draws the whole graph (redraw_frame).
- A touch held down on the number keypad draws its key in focus (its face pale blue), and again as it was as it's let
  go, before the key acts (ui.c keypad_apply_touch).
- --device-key KEY: SIGWINCH touches KEY on the open number keypad as a finger on the analyzer's own screen would
  (`keypad key` by `tinySA`), with nothing typed on its console.
- --keypad-in-form: the number keypad is one a form opened (a large-button menu: in v1.4-345 the generator's, such as
  LOW OUTPUT's LEVEL, and the level correction tables). As it closes, the form is drawn again in its place (ui.c
  ui_process_keypad: ui_mode_menu after a form's keypad) and stays, a capture giving it, and no sweep is drawn while it
  shows. Implies --number-keypad.
- `text VALUE` works as the firmware's (main.c cmd_text, in the shell's own thread): with a keypad open it sets the
  value (logged, `keypad set`) and closes the keypad; with none open it sets the last keypad's value all the same
  (`text with no keypad`), and the next keypad opened closes at once, unset (`keypad closed at once`), as the
  firmware's keypad loop finds remote_text still set. Anything but one argument does nothing.
- `marker` keeps eight markers as main.c cmd_marker does: `marker N on|off`, `marker off` (all of them), `marker N
  <Hz>|<point>` (on, tracking off, by frequency from point 1 to 447 as set_marker_frequency searches), `marker N peak`,
  `trace`, `delta`, `tracking`, `noise`, `trace_aver`, and its usage for anything else. `marker` lists those on, a line
  each (number, point, Hz, level as %.2e), the level its trace's at that point: Trace 2's while it holds, else the
  levels `data 2` gives. A tracking marker is on its trace's highest maxima, as sa_core.c gives them at a sweep's end
  (setting.noise 5 dB, highest first). At the start the markers are what marker.txt lists (none on), marker 1
  tracking, as markers_reset leaves them. Nothing about them is drawn on its screen. The marker its menus act on
  (active_marker) is the last turned on or placed, and none once that one is turned off by `marker N off` or `marker
  off`. `menu 7 1` opens MARKER › MODIFY MARKERS: with none chosen it locks up, as a tinySA Ultra+ ZS406 does (logged,
  `locked up`): nothing drawn or answered any more. `menu 7 1 8` is its DELETE: the marker chosen off, and still chosen.
- SIGHUP opens its Version screen (CONFIG › VERSION, ui.c show_version), and again closes it, as a touch on the
  analyzer itself does: the screen cleared, lines of words drawn, then the time drawn again every 0.32 s, its sweep
  stopped until a touch (`touch X Y` closes it too: touch_check reads the remote touch every 40 ms, so a release
  typed before its next look takes the touch with it, and the screen stays). Closed, the screen is cleared and the
  graph drawn again (redraw_frame). Meanwhile the sweep thread
  runs only `capture` (CMD_RUN_IN_UI). Any other of its commands holds the shell 20 s (--command-timeout), nothing
  typed meanwhile echoed or run, then "Command timeout" with no prompt (main.c VNAShell_executeLine), and what was
  typed meanwhile runs; or, the screen closed first, the command runs then. With --wait-keeps-graph the screen isn't
  cleared and nothing is drawn: a screen that waits the same way with the graph still on it (a calibration's end, a
  picture the file browser shows).
- --trace quiet|busy: each sweep is a band's, made up (--seed), not the recording's: 450 levels, drawn as the analyzer
  draws them (the graph's cells the trace is in or was in, from the first at (30, 0), then the waterfall's 71 rows),
  given by `data 2`, and on the screen a capture gives. quiet: the noise floor, a little different every sweep. busy:
  bursts hopping over 50 channels on it, in rounds with pauses between (scripts/recording-memory.py: what a long
  recording keeps of each). Trace 2 is drawn too, in green, while its calc is maxd or maxh (Max Decay, as
  recommended, by default): held as v1.4-345's sweep() holds it, a level kept 20 sweeps (setting.decay) and then
  falling 0.5 dB a sweep. `calc N MODE` sets dirty every time, the same mode too (sa_core.c set_average, "Clear calc
  on second click"), so the next sweep starts every trace's calculation over (scandirty): Trace 2 is that sweep's
  levels, and its log line says `fresh`. --bursts-while FILE: the busy band's bursts only while FILE is there, each
  sweep's log line saying whether it had them (`bursts`), so a check makes the band quiet and busy as it goes.
  `data 1` gives Trace 2's levels while it holds, and `trace 2 value I LEVEL` sets one (main.c cmd_trace: the hold
  carries on from it).
- --attenuator FILE: its input attenuator, as sa_cmd.c cmd_attenuate and sa_core.c's AUTO have it, its state (AUTO or
  by hand, and the dB) written to FILE as JSON at each change, for a check to read in place of the screen's panel.
  `attenuate N` sets N dB by hand when it isn't the value in use (so on AUTO at N it does nothing), `attenuate auto`
  turns AUTO on at 30 dB (set_auto_attenuation), and `attenuate` alone answers its usage and the value. On AUTO, after
  a sweep, at most once a second, it moves the attenuation to bring the strongest level at the mixer to -35 dBm when
  that's more than 5 dB off (0 to 30 dB). A sweep is drawn as it was measured, and the attenuation set since counts
  from the next. --attenuation auto|N is where it starts (0 by hand by default). The levels
  `data 2` gives and its screen draws follow it (with --trace, the two peaks above on its band too), as the tinySA takes its attenuation off what it shows: the noise floor
  rises with the attenuation (the tinySA's own noise is after the attenuator), a signal on air keeps its level until
  its level at the mixer (shown, plus --ext-gain, less the attenuation) passes -2 dBm, where it stops (1 dB compressed
  at -1 dBm), and a point --origins names `inside` is a spur made after the attenuator, rising with it. --ext-gain is
  its External gain (`ext_gain` answers it). --strong-while FILE adds a signal on air at point 200, at --strong dBm
  (shown at 0 dB attenuation), while FILE is there.
- `sweep start N`, `sweep stop N` and `sweep START [STOP]` set the span that `sweep` alone answers, as main.c
  set_sweep_frequency does: the other end brought along when start would pass stop, a span too narrow for its points
  zero span at its middle. Its screen, its levels and its markers stay 902 to 928 MHz's.
- --unit dBmV|dBuV|dBV: its level unit (LEVEL › UNIT), as plot.c's `value` gives levels at 50 Ω: `trace` lists its
  traces in it, and `data` gives every level that many decibels over dBm's (46.99, 106.99, −13.01).
It closes its own end of the device once it's set up (so no program but the one checked has it open), writes the
port's path to PORT_FILE, and logs a JSON line for each command it took, each cut and each sweep to LOG.

    python3 -I scripts/standin-analyzer.py PORT_FILE LOG [--measure 0.5] [--rate 150000] [--stale-every 0]
        [--redraw alternate]
"""
from __future__ import annotations

import argparse
import errno
import json
import math
import os
import random
import select
import signal
import struct
import time
import tty
import zlib

here = os.path.dirname(os.path.abspath(__file__))
fixtures = os.path.join(here, '..', 'Tests', 'TinySAKitTests', 'Fixtures')
CALC_USAGE = 'usage: calc [{trace#}] off|minh|maxh|maxd|aver4|aver16|aver|quasi|log|lin'
# The commands the firmware's shell answers itself (no CMD_WAIT_MUTEX in its command table): the rest are the sweep
# thread's.
SHELL = {'status', 'marker', 'frequencies', 'version', 'info', 'waitscan', 'wait', 'touch', 'release', 'refresh',
         'ext_gain', 'leveloffset', 'correction', 'help', 'threads', 'deviceid', 'text', 'remark', 'trigger',
         'reset', 'time', 'dac', 'sweep_voltage', 'nf', 'saveconfig', 'clearconfig', 'dump', 'gamma', 'abort', 'test',
         'repeat', 'caloutput', 'save', 'line', 'vbat_offset', 'color', 'if', 'if1', 'lna2', 'agc', 'levelchange',
         'modulation', 'load', 'output', 'usbdisk'}
POINTS = 450
PEAKS = {100: -20.25, 300: -35.5}  # the same every sweep, at exact levels
PTY_BUFFER = 1022  # what a macOS pseudo-terminal holds before a writer waits
STALE_BLOCK = 4 << 10  # a drawing that comes in too late: this much of it at once
CREDIT = 4 * PTY_BUFFER  # what a drawing may send late, once the reader makes room (7 ms at 600 KB/s)
HIDDEN_FIRST = 8192  # --hide-backlog: what a reader back from away gets at once (a sweep's first region is 2 KB)


def regions(stream: bytes) -> list[tuple[int, int, bytes]]:
    """The stream's regions, each whole (header, pixels, the prompt after), in order: (x, width, bytes)."""
    out, at = [], 0
    while True:
        b = stream.find(b'bulk\r\n', at)
        f = stream.find(b'fill\r\n', at)
        starts = [x for x in (b, f) if x >= 0]
        if not starts:
            return out
        start = min(starts)
        x, y, w, h = (int.from_bytes(stream[start + 6 + 2 * k:start + 8 + 2 * k], 'little', signed=True)
                      for k in range(4))
        body = 2 if stream[start] == ord('f') else w * h * 2
        end = start + 14 + body
        if w > 0 and h > 0 and stream[end:end + 4] == b'ch> ':
            out.append((x, w, stream[start:end + 4]))
            at = end + 4
        else:
            at = start + 1


def unpacked(packed: bytes) -> bytes:
    """A row of a `capture rle` screen, unpacked (PackBits)."""
    out, i = bytearray(), 0
    while i < len(packed):
        n = packed[i]
        if n < 128:
            out += packed[i + 1:i + 2 + n]
            i += 2 + n
        elif n > 128:
            out += packed[i + 1:i + 2] * (257 - n)
            i += 2
        else:
            i += 1
    return bytes(out)


def packed(row: bytes) -> bytes:
    """A row packed (PackBits) as `capture rle` packs it: runs of 3 or more, the rest as they are."""
    out, i = bytearray(), 0
    while i < len(row):
        j = i + 1
        while j < len(row) and j - i < 128 and row[j] == row[i]:
            j += 1
        if j - i >= 3:
            out += bytes([257 - (j - i), row[i]])
            i = j
            continue
        j = i
        while j < len(row) and j - i < 128 and not (j + 2 < len(row) and row[j] == row[j + 1] == row[j + 2]):
            j += 1
        out += bytes([j - i - 1]) + row[i:j]
        i = j
    return bytes(out)


class Band:
    """A band's sweeps, made up (--trace): each 450 levels in dBm. quiet: the noise floor alone. busy: on it, bursts
    hopping over 50 channels half a megahertz apart (as an RFID reader's on 902 to 928 MHz: a sweep catches it on a
    channel or two), in rounds of 20 to 60 sweeps with 5 to 20 quiet ones between."""
    NOISE, DEVIATION = -78.0, 1.6

    def __init__(self, kind: str, seed: int, bursts_while: str = ''):
        self.kind = kind
        self.bursts_while = bursts_while  # busy: bursts only while this file is there (all the time without one)
        self.random = random.Random(seed)
        self.made: dict[int, list[float]] = {}
        self.round = 0  # sweeps left of the round under way (busy), or of the pause after it (below 0)

    def levels(self, sweep: int) -> list[float]:
        if sweep not in self.made:
            for old in [n for n in self.made if n < sweep - 2]:
                del self.made[old]
            self.made[sweep] = self._sweep(quiet=bool(self.bursts_while) and not os.path.exists(self.bursts_while))
        return self.made[sweep]

    def bursting(self, sweep: int) -> bool:
        """Whether a sweep's levels have bursts in them, more than 15 dB over the noise."""
        return max(self.levels(sweep)) > self.NOISE + 15

    def _sweep(self, quiet: bool = False) -> list[float]:
        r = self.random
        levels = [self.NOISE + r.gauss(0, self.DEVIATION) for _ in range(POINTS)]
        if self.kind != 'busy' or quiet:
            return levels
        if self.round == 0:
            self.round = r.randint(20, 60)
        if self.bursts_while:
            self.round = 1  # while the file is there, bursts in every sweep: no pauses between rounds
        if self.round > 0:
            self.round -= 1
            if self.round == 0:
                self.round = -r.randint(5, 20)
            caught = (1, 1, 2, 2, 3) if self.bursts_while else (0, 1, 1, 1, 2, 2, 3)
            for _ in range(r.choice(caught)):  # the channels this sweep caught the reader on
                at = (0.75 + 0.5 * r.randrange(50)) / 26 * (POINTS - 1)
                top = r.gauss(-32, 4)
                for point in range(max(0, int(at) - 12), min(POINTS, int(at) + 14)):
                    level = top - 3 * ((point - at) / 2.6) ** 2  # 3 dB down 150 kHz either side
                    levels[point] = max(levels[point], level)
        else:
            self.round += 1
        return levels


class Scene:
    """The screen a made-up band's sweeps are drawn on (--trace): the recorded screen's graph without its traces, the
    trace of each sweep in trace 1's yellow on it, and a waterfall under it; drawn as the analyzer draws a sweep."""
    LEFT, WIDTH, HEIGHT, CELL = 30, 450, 240, 32
    WATERFALL, ROWS = 240, 71
    YELLOW, GREEN, GRID, LABEL = 0xFFE0, 0x07E0, 0x8410, 0xC638
    DECAY = 20  # setting.decay's default: sweeps a level is held before it falls 0.5 dB a sweep

    def __init__(self, capture: bytes):
        colours = int.from_bytes(capture[8:10], 'little') // 2
        palette = [capture[10 + 2 * i] << 8 | capture[11 + 2 * i] for i in range(colours)]
        at = 10 + 2 * colours
        screen = []
        for _ in range(320):
            n = int.from_bytes(capture[at:at + 2], 'little')
            screen.append([palette[i] for i in unpacked(capture[at + 2:at + 2 + n])])
            at += 2 + n
        self.screen = screen
        # The graph without its traces: the grid, the same every 24 rows, and the levels' labels at its right edge.
        self.base = []
        for y in range(self.HEIGHT):
            clear = screen[y % 24 + 24][self.LEFT:self.LEFT + self.WIDTH]
            own = screen[y][self.LEFT:self.LEFT + self.WIDTH]
            self.base.append([self.LABEL if own[x] == self.LABEL else self.GRID if clear[x] == self.GRID else 0
                              for x in range(self.WIDTH)])
        self.runs: list[tuple[int, int]] = []  # each column's rows of the trace now: its first and last
        self.held: list[float] | None = None  # Trace 2's levels, while it holds (maxd, maxh)
        self.ages: list[int] = []
        self.held_runs: list[tuple[int, int]] = []  # its rows, as the trace's
        self.waterfall: list[bytes] = [bytes(2 * self.WIDTH)] * self.ROWS

    @staticmethod
    def row(level: float) -> int:
        """+10 dBm at the top, 10 dB a division of 24 rows."""
        return min(max(int(round((10 - level) * 2.4)), 0), Scene.HEIGHT - 1)

    @classmethod
    def runs_of(cls, levels: list[float]) -> list[tuple[int, int]]:
        rows = [cls.row(level) for level in levels]
        return [(min(rows[i], rows[min(i + 1, len(rows) - 1)]), max(rows[i], rows[min(i + 1, len(rows) - 1)]))
                for i in range(cls.WIDTH)]

    def hold(self, levels: list[float], mode: str, fresh: bool) -> None:
        """Trace 2 after this sweep, as sweep() computes it: the sweep's levels on the first pass after dirty, the higher
        of the two after, Max Decay's falling 0.5 dB a sweep once a level is DECAY sweeps old."""
        if mode not in ('maxd', 'maxh'):
            self.held = None
            return
        if fresh or self.held is None:
            self.held, self.ages = list(levels), [0] * len(levels)
            return
        for i, level in enumerate(levels):
            if self.held[i] < level:
                self.held[i], self.ages[i] = level, 0
            elif mode == 'maxd':
                if self.ages[i] > self.DECAY:
                    self.held[i] -= 0.5
                else:
                    self.ages[i] += 1

    def draw(self, levels: list[float], trace2: str = 'off', fresh: bool = False) -> bytes:
        runs = self.runs_of(levels)
        self.hold(levels, trace2, fresh)
        held_runs = self.runs_of(self.held) if self.held else []
        # The cells either trace is in now, or was in: each drawn whole, the first at the graph's top left first.
        cells = {(0, 0)}
        for before, now in ((self.runs, runs), (self.held_runs, held_runs)):
            for column in range(self.WIDTH):
                for run in (before[column] if before else None, now[column] if now else None):
                    for cell in range(run[0] // self.CELL, run[1] // self.CELL + 1) if run else ():
                        cells.add((cell, column // self.CELL))
        self.runs, self.held_runs = runs, held_runs
        out = bytearray()
        for cell_row, cell_column in sorted(cells):
            x, y = cell_column * self.CELL, cell_row * self.CELL
            width, height = min(self.CELL, self.WIDTH - x), min(self.CELL, self.HEIGHT - y)
            pixels = [self.base[y + j][x:x + width] for j in range(height)]
            for colour, drawn in ((self.GREEN, held_runs), (self.YELLOW, runs)):
                for i in range(width if drawn else 0):
                    top, bottom = drawn[x + i]
                    for j in range(max(top, y) - y, min(bottom, y + height - 1) - y + 1):
                        pixels[j][i] |= colour
            out += b'bulk\r\n' + struct.pack('<hhhh', self.LEFT + x, y, width, height)
            out += b''.join(struct.pack(f'>{width}H', *line) for line in pixels) + b'ch> '
        # The waterfall: this sweep's row at its top, the rows before a row down, all drawn again.
        line = bytearray()
        for level in levels:
            strength = round(min(max((level + 90) / 60, 0), 1) * 31) / 31  # 32 colours, as a palette has
            red, green, blue = int(31 * strength ** 2), int(8 + 55 * strength), int(18 + 13 * strength)
            line += struct.pack('>H', red << 11 | green << 5 | blue)
        self.waterfall = [bytes(line)] + self.waterfall[:-1]
        for k, pixels in enumerate(self.waterfall):
            out += b'bulk\r\n' + struct.pack('<hhhh', self.LEFT, self.WATERFALL + k, self.WIDTH, 1) + pixels + b'ch> '
        return bytes(out)

    def picture(self) -> bytes:
        """The whole screen as it is now, for a capture: packed as firmware packs a screen of 256 colours or fewer
        (main.c capture_rle8: a header, the palette, each row's indices packed), else raw."""
        rows = []
        for y, row in enumerate(self.screen):
            line = list(row[:self.LEFT])
            if y < self.HEIGHT:
                graph = list(self.base[y])
                for colour, drawn in ((self.GREEN, self.held_runs), (self.YELLOW, self.runs)):
                    for i, (top, bottom) in enumerate(drawn):
                        if top <= y <= bottom:
                            graph[i] |= colour
                line += graph
            elif y < self.WATERFALL + self.ROWS:
                line += struct.unpack(f'>{self.WIDTH}H', self.waterfall[y - self.WATERFALL])
            else:
                line += row[self.LEFT:]
            rows.append(line)
        palette = sorted({colour for line in rows for colour in line})
        if len(palette) > 256:
            return b''.join(struct.pack(f'>{len(line)}H', *line) for line in rows)
        index = {colour: i for i, colour in enumerate(palette)}
        out = bytearray(struct.pack('<HHHBB', 0x4D42, len(rows[0]), len(rows), 8, 1))
        out += struct.pack('<H', 2 * len(palette)) + struct.pack(f'>{len(palette)}H', *palette)
        for line in rows:
            row = packed(bytes(index[colour] for colour in line))
            out += struct.pack('<H', len(row)) + row
        return bytes(out)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument('port_file')
    parser.add_argument('log')
    parser.add_argument('--measure', type=float, default=0.5)
    parser.add_argument('--rate', type=float, default=150_000)
    parser.add_argument('--burst', type=int, default=30_000, help='bytes a sweep draws')
    parser.add_argument('--marker-drag', action='store_true',
                        help='a touch picks up a marker: its readout, at the graph\'s first cell, drawn again and again '
                             'for as long as the touch is down (ui.c drag_marker), and no sweep')
    parser.add_argument('--stall-every', type=int, default=0,
                        help='every Nth sweep, its drawing held up half way (as when the Mac stops reading a while and '
                             'the analyzer waits on USB): for the --stalls seconds, in turn')
    parser.add_argument('--stalls', default='0.2,0.3,0.45')
    parser.add_argument('--usb-buffer', type=int, default=0,
                        help='bytes the Mac\'s USB driver keeps for a reader that stops reading a while (a Mac\'s '
                             'kept 331 KB and more): up to that, it draws on at its rate, its sweeps waiting there to be '
                             'read back to back; 0, it waits on the reader as soon as the pseudo-terminal is full')
    parser.add_argument('--hide-backlog', type=float, default=0,
                        help='seconds: a reader back after half a second or more away, with more than 8 KB kept for it '
                             '(--usb-buffer), gets those 8 KB at once and the rest only this much later, as from a USB '
                             'driver handing its backlog on slowly: the reader sees little waiting meanwhile')
    parser.add_argument('--whole-sweeps', action='store_true',
                        help='each sweep drawn as the recording\'s own, from the graph\'s first cell (30, 0) as the '
                             'analyzer does (146 to 184 KB), instead of --burst bytes of it')
    parser.add_argument('--stale-every', type=int, default=0)
    parser.add_argument('--let-go-draw', type=int, default=0,
                        help='bytes drawn as a tap takes effect (a menu opening), a drawing of its own')
    parser.add_argument('--draw-in-refresh-off', type=int, default=0,
                        help='bytes of a drawing begun as `refresh off` is typed, after "refresh o" is echoed: the race '
                             'of a let-go written just as a sweep\'s drawing begins')
    parser.add_argument('--echo', choices=('dropped', 'whole', 'pieces'), default='dropped')
    parser.add_argument('--shred-echo', action='store_true', help='--echo pieces')
    parser.add_argument('--resume-redraw', default='',
                        help='bytes of its waterfall it redraws as `menu 1` resumes it, before it sweeps, in turn '
                             '(25000,150000: one over before a `refresh on` soon after, one still going then); the '
                             'first sweep after it draws the whole graph, the same size each time')
    parser.add_argument('--measure-change', default='', help='N:SECONDS: from sweep N on it measures SECONDS')
    parser.add_argument('--lose-replies', default='', help='K,...: the Kth `data 2` gets no reply')
    parser.add_argument('--keypad-sets-span', action='store_true',
                        help='a value set on the number keypad (CENTER) moves the span there, 26 MHz wide, as `sweep` '
                             'says it')
    parser.add_argument('--lose-shell-replies', default='',
                        help='WORD,...: over the live screen these shell commands get no reply, as in zero span, '
                             'whose drawings follow on without a gap (`ext_gain`\'s, seen on v1.4-345)')
    parser.add_argument('--junk-replies', default='', help='K,...: the Kth `data 2` gets a reply that isn\'t numbers')
    parser.add_argument('--keypad', action='store_true', help='a keypad open at its start (SIGUSR2 closes it)')
    parser.add_argument('--keypad-screen', default='',
                        help='FIXTURE: the screen a capture gives while the keypad is open, raw RGB565 deflated (the '
                             'file browser\'s, screen-browser.rgb565.deflate), in place of the keypad\'s')
    parser.add_argument('--keypad-stops-sweeps', action='store_true',
                        help='no sweep measured or drawn while a keypad is open, as the firmware')
    parser.add_argument('--number-keypad', action='store_true',
                        help='the keypad is the number keypad (CENTER), drawn over the live screen as it opens; its '
                             'erase key closes it, and `text VALUE` sets it')
    parser.add_argument('--device-key', default='7',
                        help='the key SIGWINCH touches on the open number keypad, as on the analyzer\'s own screen')
    parser.add_argument('--keypad-in-form', action='store_true',
                        help='the number keypad opened from a form: the form drawn again as it closes, and kept, no '
                             'sweep drawn under it (implies --number-keypad)')
    parser.add_argument('--slow-capture', type=float, default=0,
                        help='SECONDS: a capture\'s screen sent over that long, nothing drawn meanwhile (a capture '
                             'still on its way when the next is asked)')
    parser.add_argument('--peak-in-sweep', default='',
                        help='N:POINT:LEVEL: sweep N\'s levels (`data 2`) have a peak of their own at POINT, LEVEL dBm')
    parser.add_argument('--command-timeout', type=float, default=20,
                        help='seconds the shell waits for the sweep thread to take a command (the firmware: 4 x 5 s)')
    parser.add_argument('--wait-keeps-graph', action='store_true',
                        help='SIGHUP\'s screen that waits for a touch keeps the graph on it (nothing cleared or drawn)')
    parser.add_argument('--redraw', choices=('every', 'alternate', 'never'), default='alternate',
                        help='the small redraw as the live screen comes on: after every `refresh on`, every other one '
                             '(the default: a tinySA showed it after some and not others), or never')
    parser.add_argument('--trace', choices=('quiet', 'busy'), default='',
                        help='each sweep a made-up band\'s, not the recording\'s: its graph and waterfall drawn as the '
                             'analyzer draws them, its levels given by `data 2`; quiet: the noise floor; busy: bursts '
                             'hopping over it')
    parser.add_argument('--seed', type=int, default=1, help='--trace: which sweeps are made up')
    parser.add_argument('--bursts-while', default='',
                        help='--trace busy: bursts only while this file is there (all the time without it)')
    parser.add_argument('--attenuator', default='', help='its input attenuator, its state written to this file')
    parser.add_argument('--attenuation', default='0', help='--attenuator: auto, or the dB set by hand at its start')
    parser.add_argument('--ext-gain', type=float, default=0.0, help='its External gain, dB')
    parser.add_argument('--origins', default='', help='POINT:inside,...: spurs made after the attenuator')
    parser.add_argument('--strong-while', default='', help='a signal on air at point 200 while this file is there')
    parser.add_argument('--strong', type=float, default=2.0, help='--strong-while: its level, dBm shown at 0 dB')
    parser.add_argument('--unit', default='dBm', choices=('dBm', 'dBmV', 'dBuV', 'dBV'),
                        help='its level unit (LEVEL › UNIT): `trace` lists it, and `data` gives its levels in it')
    args = parser.parse_args()

    recorded = zlib.decompress(open(os.path.join(fixtures, 'stream.bin.deflate'), 'rb').read(), -15)
    graph = [r for x, w, r in regions(recorded) if x + w > 60 and len(r) > 64]
    drawings, burst, total = [], [], 0
    if args.whole_sweeps:
        # The recording's own sweeps: each begins with the graph's first cell, a bulk at (30, 0).
        for region in graph:
            if region[:4] == b'bulk' and struct.unpack('<hh', region[6:10]) == (30, 0) and burst:
                drawings.append(b''.join(burst))
                burst = []
            burst.append(region)
        drawings.append(b''.join(burst))
        drawings = drawings[:8]
        burst = []
    for region in graph if not drawings else []:  # each sweep's drawing: the recording's next part, in turn
        burst.append(region)
        total += len(region)
        if total >= args.burst:
            drawings.append(b''.join(burst))
            burst, total = [], 0
            if len(drawings) == 8:
                break
    if not drawings:
        drawings.append(b''.join(burst))
    # What the first sweep after a `menu 1` that resumed it draws: the whole graph, the biggest of them (a tinySA
    # Ultra+ drew 287,340 bytes then, each time).
    whole_graph = max(drawings, key=len)

    def fill(x: int, y: int, colour: int) -> bytes:
        """A small region of the graph: a 4-pixel square of one colour."""
        return b'fill\r\n' + struct.pack('<hhhhH', x, y, 4, 4, colour & 0xFFFF) + b'ch> '

    capture = open(os.path.join(fixtures, 'capture-rle.bin'), 'rb').read()
    band = Band(args.trace, args.seed, args.bursts_while) if args.trace else None
    scene = Scene(capture) if args.trace else None
    # Its screen with a keypad open: dark, the keypad's keys over the whole graph, no grid (raw RGB565, high byte
    # first, as firmware sends a screen it can't pack).
    key, edge = struct.pack('>H', 0x18E3), struct.pack('>H', 0xFFFF)
    keypad_screen = b''.join(
        (edge if (x - 30) % 75 in (0, 1) or y % 50 in (0, 1) else key) if x >= 30 else b'\x00\x00'
        for y in range(320) for x in range(480))
    if args.keypad_screen:  # another screen that draws no sweeps: the file browser's, say
        keypad_screen = zlib.decompress(open(os.path.join(fixtures, args.keypad_screen), 'rb').read(), -15)
    if args.keypad_in_form:
        args.number_keypad = True
    if args.number_keypad:  # the number keypad, as the analyzer drew it for FREQUENCY › CENTER
        with open(os.path.join(fixtures, 'screen-keypad-center.rgb565.deflate'), 'rb') as packed:
            keypad_screen = zlib.decompress(packed.read(), -15)
        args.keypad_stops_sweeps = True

    # A form, as the firmware draws one: black, its first row a title, then buttons from x 30 to 449 in rows of 35
    # pixels, each 34 high, white with a grey edge and dark words.
    def form_pixel(x: int, y: int) -> bytes:
        row = y // 35
        if row == 0 or x < 30 or x >= 450 or y % 35 >= 34:
            return b'\x00\x00'
        if y % 35 == 0 or x in (30, 449):
            return struct.pack('>H', 0x8410)
        return b'\x00\x00' if 40 < x < 120 and 12 < y % 35 < 24 else struct.pack('>H', 0xFFFF)

    form_screen = b''.join(form_pixel(x, y) for y in range(320) for x in range(480)) if args.keypad_in_form else b''

    # The number keypad's keys (ui.c keypads_freq, CENTER's), by column and row: 7 8 9 G / 4 5 6 M / 1 2 3 k / 0 . < x1.
    KEYS = {(c, r): k for r, row in enumerate(['789G', '456M', '123k', '0.<x']) for c, k in enumerate(row)}

    def pixel(screen: bytes, x: int, y: int) -> int:
        return struct.unpack_from('>H', screen, (y * 480 + x) * 2)[0]

    def key_glyph(key: str) -> list[bool]:
        """A key's glyph, 16 by 22 where draw_keypad_button centres it, as ink: the number font a typed value is drawn
        with too."""
        c, r = next(at for at, k in KEYS.items() if k == key)
        x0, y0 = c * 120 + 52, r * 72 + 25
        face = pixel(keypad_screen, c * 120 + 6, r * 72 + 6)
        return [pixel(keypad_screen, x0 + i, y0 + j) != face for j in range(22) for i in range(16)]

    glyphs = {k: key_glyph(k) for k in '0123456789.'} if args.number_keypad else {}
    LINE_TOP = 292  # draw_numeric_input: from x 64, typed characters from y 292 down to the screen's bottom
    line_ink, line_paper = struct.pack('>H', 0x0000), struct.pack('>H', 0xFFFF)

    def line_region(typed: str, screen: bytes) -> bytes:
        """The value line right of the keypad's name with `typed` on it, as draw_numeric_input draws it: 2 pixels before
        each character, 12 before each group of three digits counted from the period; with nothing typed, as the keypad
        opened (its help)."""
        if not typed:
            return b''.join(screen[(y * 480 + 64) * 2:(y * 480 + 480) * 2] for y in range(LINE_TOP, 320))
        rows = [bytearray(line_paper * 416) for _ in range(LINE_TOP, 320)]
        period = typed.find('.') if '.' in typed else len(typed)
        groups = (0b00100100100100100 >> (2 - period % 3)) & ~1
        x = 64
        for ch in typed:
            if ch == '.':
                groups <<= 4
            x += 12 if groups & 1 else 2
            groups >>= 1
            for j in range(22):
                for i in range(16):
                    if glyphs[ch][j * 16 + i]:
                        rows[j][(x - 64 + i) * 2:(x - 64 + i) * 2 + 2] = line_ink
            x += 16
        return b''.join(bytes(r) for r in rows)

    def keypad_regions(screen: bytes = b'') -> bytes:
        """The number keypad (or `screen`) over the live screen: the whole screen in rows of 16 pixels, as bulk
        regions."""
        rows = 16
        screen = screen or keypad_screen
        return b''.join(b'bulk\r\n' + struct.pack('<hhhh', 0, y, 480, rows) + screen[y * 960:(y + rows) * 960]
                        + b'ch> ' for y in range(0, 320, rows))
    # The Version screen in the firmware's form (show_version): the screen cleared, then lines of words from 5 pixels
    # in at its top left, a region a character as the firmware blits each, the analyzer's name in its 10 by 14 font and
    # the rest in 7 by 13; its last line the time, drawn again every 0.32 s.
    white, black = b'\xff\xff', b'\x00\x00'

    def glyph(k: int, big: bool = False) -> bytes:
        width, height = (10, 14) if big else (7, 13)
        return b''.join(white if (i * 3 + j * 5 + k) % 4 < 2 and 0 < i < width - 1 and (big or 1 < j < 12) else black
                        for j in range(height) for i in range(width))

    def words(line: int, count: int, k: int = 0) -> list[tuple[int, int, int, int, bytes]]:
        if line == 0:
            return [(5 + 11 * c, 5, 10, 14, glyph(c + k, big=True)) for c in range(count)]
        return [(5 + 8 * c, 24 + 15 * (line - 1), 7, 13, glyph(c + line + k)) for c in range(count)]

    version_words = [w for line in range(16) for w in words(line, 14 + (line * 11) % 36)]
    TIME_LINE = 16

    def as_regions(chars: list[tuple[int, int, int, int, bytes]]) -> bytes:
        return b''.join(b'bulk\r\n' + struct.pack('<hhhh', x, y, w, h) + pixels + b'ch> ' for x, y, w, h, pixels in chars)

    def version_picture() -> bytes:
        rows = [bytearray(black * 480) for _ in range(320)]
        for x, y, w, h, pixels in version_words + words(TIME_LINE, 30):
            for j in range(h):
                rows[y + j][2 * x:2 * x + 2 * w] = pixels[2 * w * j:2 * w * (j + 1)]
        return b''.join(bytes(r) for r in rows)

    change = [float(x) for x in args.measure_change.split(':')] if args.measure_change else None
    lose = {int(x) for x in args.lose_replies.split(',') if x}
    junk = {int(x) for x in args.junk_replies.split(',') if x}
    own_peak = [float(x) for x in args.peak_in_sweep.split(':')] if args.peak_in_sweep else None
    replies = {name: open(os.path.join(fixtures, 'firmware-v1.4-333', name + '.txt'), 'rb').read().decode()
               for name in ('version', 'info', 'trace', 'sweeptime', 'rbw', 'attenuate', 'ext_gain', 'vbat',
                            'frequencies', 'marker')}

    replies['ext_gain'] = f'usage: ext_gain -100.0..+100.0\n{args.ext_gain:.1f}'
    if args.unit != 'dBm':  # its traces listed in that unit, the font's µ at character 0x1D
        replies['trace'] = replies['trace'].replace('dBm', args.unit.replace('µ', '\x1d').replace('dBuV', 'dB\x1dV'))
    inside = {int(x.split(':')[0]) for x in args.origins.split(',') if x.endswith(':inside')}
    attenuator = {'auto': args.attenuation == 'auto', 'db': 30.0 if args.attenuation == 'auto' else float(args.attenuation),
                  'moved': 0.0}
    attenuator['measured'] = attenuator['db']  # in the latest whole sweep: its levels are drawn and given as measured

    def attenuator_noted(why: str) -> None:
        if not args.attenuator:
            return
        with open(args.attenuator + '.tmp', 'w') as f:
            json.dump({'auto': attenuator['auto'], 'attenuation': attenuator['db']}, f)
        os.replace(args.attenuator + '.tmp', args.attenuator)
        note(event='attenuation', auto=attenuator['auto'], db=attenuator['db'], by=why, sweep=state['sweep'])

    def seen(levels: list[float]) -> list[float]:
        """Levels as shown with the attenuator (--attenuator): from what they'd be at 0 dB attenuation."""
        if not args.attenuator:
            return levels
        a = attenuator['measured']
        floor = sorted(levels)[len(levels) // 2]
        if band:  # the made-up band with the two peaks every sweep has, at their exact levels
            levels = list(levels)
            for point, peak in PEAKS.items():
                levels[point] = max(levels[point], peak)
        out = []
        for i, level in enumerate(levels):
            if args.strong_while and os.path.exists(args.strong_while) and abs(i - 200) <= 2:
                level = max(level, args.strong - 3 * abs(i - 200))
            if i in inside:
                out.append(level + a)  # made after the attenuator: not attenuated, still corrected
            elif level < floor + 10:
                out.append(level + a)  # the tinySA's own noise
            else:
                mixer = level + args.ext_gain - a
                out.append(max(min(mixer, -2.0) - args.ext_gain + a, floor + a))
        return out

    def attenuator_after_sweep(levels: list[float]) -> None:
        """AUTO after a sweep (sa_core.c): the strongest level at the mixer brought to -35 dBm, at most once a second, only
        when more than 5 dB off."""
        if not args.attenuator or not attenuator['auto'] or time.time() - attenuator['moved'] < 1.0:
            return
        actual = max(levels) - attenuator['measured'] + args.ext_gain
        delta = actual - (-35)
        if abs(delta) > 5:
            db = min(max(attenuator['db'] + round(delta), 0.0), 30.0)
            if db != attenuator['db']:
                attenuator['db'], attenuator['moved'] = db, time.time()
                attenuator_noted('auto')

    # Each trace's calculation, as recommended: Trace 1 live (off), Trace 2 Max Decay, 3 and 4 off.
    calc_modes = {'1': 'off', '2': 'maxd', '3': 'off', '4': 'off'}

    master, slave = os.openpty()
    tty.setraw(slave)
    path = os.ttyname(slave)
    os.close(slave)  # only the program checked has the device open: none "in use by another program"
    os.set_blocking(master, False)
    log = open(args.log, 'a', buffering=1)

    def note(**fields):
        log.write(json.dumps({'t': round(time.time(), 4), **fields}) + '\n')

    now = time.time()
    state = {'stream': False, 'paused': False, 'completed': False, 'sweep': 0, 'mode': 'measuring', 'drawing_now': b'',
             'keypad': args.keypad, 'kp': '', 'span': (902_000_000, 928_000_000),
             'quiet_until': 0.0,
             'until': now + args.measure, 'measure_from': now, 'draw': b'', 'drawn_from': None, 'pending': [],
             'waitscan': 0, 'levels_from': None,
             'away_since': None, 'hide_left': 0, 'hidden_until': 0.0}  # the reader away; --hide-backlog
    attenuator_noted('start')
    out = bytearray()
    line = bytearray()
    later: list = []  # (when, bytes): output due a moment from now
    shredded = bytearray()  # echoed characters waiting for the drawing's next piece (--shred-echo)

    def write(data: bytes) -> None:
        out.extend(data)

    echo_mode = 'pieces' if args.shred_echo else args.echo

    def echo(data: bytes) -> None:
        """The shell's echo of what came in: at once; while a drawing fills the USB output, dropped (--echo dropped), at
        once among it (whole), or a character between each two of its pieces (pieces)."""
        drawing = state['mode'] in ('drawing', 'redrawing', 'resume-redraw') and state['draw']
        if drawing and echo_mode == 'dropped':
            return
        if drawing and echo_mode == 'pieces':
            shredded.extend(data)
        else:
            write(bytes(shredded) + data)
            shredded.clear()

    def level(sweep: int) -> str:
        return f'{-(50 + sweep % 40):.6e}'

    fifty = 10 * math.log10(50)  # plot.c `value`: 50 ohms
    unit_offset = {'dBm': 0.0, 'dBmV': 30 + fifty, 'dBuV': 90 + fifty, 'dBV': -30 + fifty}.get(args.unit, 0.0)

    def data_reply() -> str:
        """`data`'s levels in its level unit (--unit): dBm's, the unit's decibels over it added."""
        levels = data_reply_dbm()
        if not unit_offset:
            return levels
        return '\r\n'.join(f'{float(x) + unit_offset:.6e}' for x in levels.split())

    def data_reply_dbm() -> str:
        cut = state['levels_from']  # (points measured of the next sweep, its number) when a sweep was cut
        n = state['sweep']
        if band:  # the band's own levels, as drawn
            levels = [f'{x:.6e}' for x in seen(band.levels(n))]
            if cut:
                levels[:cut[0]] = [f'{x:.6e}' for x in seen(band.levels(cut[1]))[:cut[0]]]
            return '\r\n'.join(levels)
        levels = [level(n)] * POINTS
        if cut:
            k, nxt = cut
            levels = [level(nxt)] * k + [level(n)] * (POINTS - k)
        for point, peak in PEAKS.items():
            levels[point] = f'{peak:.6e}'
        if own_peak and n == int(own_peak[0]) and not cut:
            levels[int(own_peak[1])] = f'{own_peak[2]:.6e}'  # that sweep's alone
        if args.attenuator:
            levels = [f'{x:.6e}' for x in seen([float(x) for x in levels])]
        return '\r\n'.join(levels)

    # The markers (sa_core.c markers_reset, then what marker.txt lists as on), each trace numbered from 1.
    frequencies = [int(x) for x in replies['frequencies'].split()]
    markers = [{'on': False, 'index': 0, 'frequency': frequencies[0], 'trace': 1, 'tracking': k == 0,
                'delta': k != 0, 'ref': 0, 'noise': False, 'aver': False} for k in range(8)]
    for listed in replies['marker'].splitlines():
        n, index, hz = (int(x) for x in listed.split()[:3])
        markers[n - 1].update(on=True, index=index, frequency=hz)
    MARKER_USAGE = 'marker [n] [on|off|peak|delta|noise|tracking|trace|trace_aver|{freq}|{index}] [{n}|off|on]'

    def trace_levels(trace: int) -> list[float]:
        """A trace's levels as `data` gives them: Trace 2's while it holds, else the live levels (`data 2`)."""
        if trace == 2 and scene and scene.held:
            return list(scene.held)
        return [float(x) for x in data_reply().split()]

    def maxima(levels: list[float]) -> list[int]:
        """sa_core.c add_to_peak_finding with setting.noise 5: a trace's maxima, highest first, eight at most, and at
        least one (its highest point, the last of equals)."""
        found: list[int] = []
        down, at, top = True, 0, levels[0]
        highest, highest_level = 0, levels[0]
        for i, x in enumerate(levels):
            if not found and highest_level <= x:
                highest, highest_level = i, x
            if down:
                if top > x:
                    at, top = i, x
                elif top + 5 < x:
                    at, top, down = i, x, False
            elif top < x:
                at, top = i, x
            elif x < top - 5:
                j = 0
                while j < len(found) and levels[found[j]] >= top:
                    j += 1
                if j < 8:
                    found.insert(j, at)
                    del found[8:]
                at, top, down = i, x, True
        return found or [highest]

    def interpolated(i: int, levels: list[float]) -> int:
        """sa_core.c interpolate_maximum: the top of the parabola through point i and its neighbours."""
        f = frequencies[i]
        if 0 < i < POINTS - 1:
            y1, y2, y3 = levels[i - 1], levels[i], levels[i + 1]
            f = int(f + abs(f - frequencies[i + 1]) * 0.5 * (y1 - y3) / ((y1 - 2 * y2 + y3) + 1e-12))
        return f

    def track() -> None:
        """A sweep's end in sa_core.c: each trace's maxima, highest first, go to its tracking markers in order, and
        those left over to point 0. Done before each `marker`, as the levels are those of the last sweep."""
        for trace in sorted({m['trace'] for m in markers if m['on'] and m['tracking']}):
            levels = trace_levels(trace)
            tops = maxima(levels)
            following = [m for m in markers if m['on'] and m['tracking'] and m['trace'] == trace]
            for k, m in enumerate(following):
                m['index'] = tops[k] if k < len(tops) else 0
                m['frequency'] = interpolated(tops[k], levels) if k < len(tops) else frequencies[0]

    def set_marker_index(m: dict, i: int) -> None:
        if 0 <= i < POINTS:
            m['index'], m['frequency'] = i, frequencies[i]

    def set_marker_frequency(m: dict, hz: int) -> None:
        """main.c set_marker_frequency: the point whose half-spacing either side holds hz, from 1 to POINTS - 3; the
        marker keeps hz as its frequency. Nowhere else: it stays."""
        m['tracking'] = False
        s = (frequencies[1] - frequencies[0]) // 2
        for i in range(1, POINTS - 2):
            if frequencies[i] - s <= hz < frequencies[i + 1] - s:
                m['index'], m['frequency'] = i, hz
                return

    def center_set(value: str) -> None:
        """A value set on the number keypad (--keypad-sets-span): CENTER moved there, as `sweep` then says."""
        if not args.keypad_sets_span:
            return
        scale = {'G': 1e9, 'M': 1e6, 'k': 1e3}.get(value[-1:], 1)
        try:
            hz = int(float(value.rstrip('GMk')) * scale)
        except ValueError:
            return
        state['span'] = (hz - 13_000_000, hz + 13_000_000)
        note(event='span set', start=hz - 13_000_000, stop=hz + 13_000_000, sweep=state['sweep'])

    def sweep_set(end: str, hz: int) -> None:
        """main.c set_sweep_frequency, for a start or a stop."""
        start, stop = state['span']
        start, stop = (hz, max(stop, hz)) if end == 'start' else (min(start, hz), hz)
        half = (stop - start) // 2
        if half and half < POINTS // 2:
            middle = (start + stop) // 2
            start = stop = middle + middle % 2
        state['span'] = (start, stop)

    def atoi(text: str) -> int:
        digits = text.lstrip('+-')
        n = len(digits) - len(digits.lstrip('0123456789'))
        value = int(digits[:n]) if n else 0
        return -value if text.startswith('-') else value

    def atoui(text: str) -> int:
        """main.c my_atoui, in decimal: digits, a point and a k, M or G after them (`915M`, `915.25M`)."""
        whole, _, rest = text.lstrip('+').partition('.')
        n = len(whole) - len(whole.lstrip('0123456789'))
        if n < len(whole):
            digits, fraction, unit = whole[:n], '', whole[n:n + 1]
        else:
            k = len(rest) - len(rest.lstrip('0123456789'))
            digits, fraction, unit = whole, rest[:k], rest[k:k + 1]
        scale = {'k': 3, 'M': 6, 'G': 9}.get(unit, 0)
        return int(float(f'{digits or 0}.{fraction or 0}e{scale}'))

    def marker_command(args: list[str]) -> str:
        """main.c cmd_marker on what follows `marker`: what it prints, if anything."""
        track()

        def line(k: int) -> str:
            m = markers[k]
            return f"{k + 1} {m['index']} {m['frequency']} {trace_levels(m['trace'])[m['index']]:.2e}"

        if not args:
            return '\r\n'.join(line(k) for k in range(8) if markers[k]['on'])
        if args[0].startswith('?'):
            return MARKER_USAGE
        if args[0] == 'off':
            state['active'] = None
            for m in markers:
                m['on'] = False
            return ''
        k = atoi(args[0]) - 1
        if not 0 <= k < 8:
            return MARKER_USAGE
        m = markers[k]
        if len(args) == 1:
            m['on'], state['active'] = True, k
            return line(k)
        what = args[1]
        if what in ('on', 'off'):
            m['on'] = what == 'on'
            if m['on']:
                state['active'] = k
            elif state.get('active', 0) == k:
                state['active'] = None  # MARKER_INVALID, whatever others are on
            return ''
        if what == 'peak':
            # marker_search_max: the first point whose level, cut to a whole number, tops those before it.
            levels = trace_levels(m['trace'])
            best, value = 0, levels[0]
            for i, x in enumerate(levels):
                if int(x) > value:
                    best, value = i, int(x)
            m['on'], state['active'] = True, k
            set_marker_index(m, best)
            return line(k)
        if what not in ('delta', 'noise', 'tracking', 'trace', 'trace_aver'):
            m['on'] = True
            if not what[0].isdigit():
                return MARKER_USAGE
            value = atoui(what)
            m['tracking'], state['active'] = False, k
            if value > POINTS:
                set_marker_frequency(m, value)
            else:
                set_marker_index(m, value)
            return ''
        if what == 'delta':
            if len(args) != 3:
                return MARKER_USAGE
            if '1' <= args[2][0] <= '9':
                if atoui(args[2]) - 1 >= 8:
                    return MARKER_USAGE
                m['delta'], m['ref'] = True, atoui(args[2]) - 1
            elif args[2] == 'off':
                m['delta'] = False
            return ''
        if what == 'trace':
            if len(args) != 3 or not '1' <= args[2][0] <= '9' or atoui(args[2]) > 4:
                return MARKER_USAGE
            m['trace'] = atoui(args[2])
            return ''
        if len(args) == 3:  # noise, tracking, trace_aver
            if args[2] not in ('off', 'on'):
                return MARKER_USAGE
            m[{'trace_aver': 'aver'}.get(what, what)] = args[2] == 'on'
        return ''

    def measuring() -> float:
        if change and state['sweep'] + 1 >= change[0]:
            if not state.get('changed'):
                state['changed'] = True
                note(event='measure', seconds=change[1], from_sweep=state['sweep'] + 1)
            return change[1]
        return args.measure

    def measure(at: float) -> None:
        state['mode'], state['until'], state['measure_from'] = 'measuring', at + measuring(), at

    def pause_now(why: str) -> None:
        """Paused in the middle of a sweep (pause, menu 1, PAUSE on the screen): broken off, nothing drawn after."""
        state['paused'], state['completed'] = True, False
        if state['mode'] == 'measuring':
            state['mode'] = 'idle'
        note(event='paused', by=why, sweep=state['sweep'])

    resume_redraws = [int(x) for x in args.resume_redraw.split(',') if x]

    def waterfall_rows(size: int) -> bytes:
        """Rows of the waterfall, 450 by 4 from its bottom up, as the analyzer redraws them: about `size` bytes."""
        rows = b''
        for k in range(max(1, size // 3618)):
            y = 263 - 4 * (k % 60)
            rows += b'bulk\r\n' + struct.pack('<hhhh', 30, y, 450, 4) + bytes([0x10, 0x82]) * (450 * 4) + b'ch> '
        return rows

    def resume_redraw(at: float) -> None:
        """Its waterfall redrawn first, then the sweep (as a tinySA Ultra+ does after PAUSE)."""
        rows = waterfall_rows(resume_redraws[state.get('resumes', 0) % len(resume_redraws)])
        state['resumes'] = state.get('resumes', 0) + 1
        state['mode'], state['drawn_from'], state['drawing_now'] = 'resume-redraw', at, rows
        state['draw'] = rows if state['stream'] else b''
        state['quiet_until'] = at + len(rows) / args.rate
        note(event='resume-redraw', bytes=len(rows), stream=state['stream'])

    def sweep_again(why: str) -> None:
        state['paused'], state['completed'] = False, False
        redraws = resume_redraws and why == 'menu 1'
        # The first sweep after it draws the whole graph, the same size each time (a tinySA Ultra+'s: 287,340 bytes).
        state['whole_next'] = bool(redraws)
        if state['mode'] in ('idle', 'redrawing'):
            if redraws:
                resume_redraw(time.time())
            else:
                measure(time.time())
        elif redraws and state['mode'] == 'drawing':
            state['redraw_after'] = True  # the drawing under way finished first, then the redraw
        note(event='sweeping', by=why, sweep=state['sweep'])

    def fate(text: str) -> str | None:
        """For a `data 2` taken: lost or junk (--lose-replies, --junk-replies), counted from 1; else None."""
        if text.split()[:2] != ['data', '2']:
            return None
        state['reads'] = state.get('reads', 0) + 1
        return 'lost' if state['reads'] in lose else 'junk' if state['reads'] in junk else None

    def run_sweep_thread(text: str, fated: str | None = None) -> None:
        words = text.split()
        word = words[0].lower()
        reply = ''
        if fated == 'lost':
            return  # no reply, no prompt: lost among the regions
        if fated == 'junk':
            write(b'-7.500000e+01\r\nbulk not a level\r\nch> ')
            return
        if word == 'data' and words[1:2] == ['1'] and scene and scene.held:
            reply = '\r\n'.join(f'{x:.6e}' for x in scene.held)  # Trace 2, holding
        elif word == 'data':
            reply = data_reply()
        elif word == 'trace' and len(words) == 5 and words[2] == 'value':
            # A point of a trace's levels set (main.c cmd_trace: measured[t][i] = v); Trace 2's, while it holds.
            try:
                i, value = int(words[3]), float(words[4])
            except ValueError:
                i, value = -1, 0.0
            if words[1] == '2' and scene and scene.held and 0 <= i < len(scene.held):
                scene.held[i] = value
            elif not 0 <= i < POINTS:
                reply = 'trace {%s}' % 'copy|freeze|subtract|view|value'  # its usage
        elif word == 'vbat':
            reply = replies['vbat'].strip()
        elif word == 'sweep' and len(words) == 1:
            reply = '%d %d %d' % (*state['span'], POINTS)
        elif word == 'sweep' and len(words) == 3 and words[1] in ('start', 'stop'):
            sweep_set(words[1], atoui(words[2]))
        elif word == 'sweep' and words[1].isdigit():
            sweep_set('start', atoui(words[1]))
            if len(words) > 2 and atoui(words[2]):
                sweep_set('stop', atoui(words[2]))
        elif word == 'trace' and len(words) == 1:
            reply = replies['trace'].strip()
        elif word == 'attenuate' and args.attenuator:
            if len(words) != 1 and words[1] == 'auto':
                if not attenuator['auto']:
                    attenuator['auto'], attenuator['db'], attenuator['moved'] = True, 30.0, time.time()
                    attenuator_noted(text)
            elif len(words) == 2:
                try:
                    a = float(int(words[1]))
                except ValueError:
                    a = 0.0
                if attenuator['db'] != a:  # cmd_attenuate: only a value other than the one in use
                    attenuator['auto'], attenuator['db'] = False, min(max(a, 0.0), 31.5)
                    attenuator_noted(text)
            else:
                reply = f'usage: attenuate 0..31|auto\r\n{attenuator["db"]:5.2f}'
        elif word in ('rbw', 'attenuate', 'sweeptime', 'ext_gain') and len(words) == 1:
            reply = replies[word].strip()
        elif word == 'ext_gain' and len(words) == 2:
            # As v1.4's cmd_ext_gain: set, no reply; read back as its usage, then the value to a tenth.
            try:
                replies['ext_gain'] = 'usage: ext_gain -100.0..+100.0\n%.1f' % float(words[1])
            except ValueError:
                pass
        elif word == 'calc' and len(words) >= 2 and words[1] in ('1', '2', '3', '4'):
            # As v1.4-333: a trace's calculation set (`calc 2 maxh`), or read back (`calc 2`: its usage, then its mode).
            if len(words) == 2:
                reply = CALC_USAGE + '\r\n' + calc_modes[words[1]].upper()
            else:
                calc_modes[words[1]] = words[2]
                state['scandirty'] = True  # set_average: dirty every time, so the next sweep starts every calc over
        elif word == 'pause':
            pause_now('pause')
        elif word == 'resume':
            sweep_again('resume')
        elif word == 'menu':
            if words[1:2] == ['1']:  # the top menu's PAUSE
                if state['paused']:
                    sweep_again('menu 1')
                else:
                    pause_now('menu 1')
            elif words[1:3] == ['7', '1']:  # MARKER › MODIFY MARKERS
                active = state.get('active', 0)
                if active is None:
                    note(event='locked up', by=text, sweep=state['sweep'])
                    while True:
                        time.sleep(1)
                if words[3:4] == ['8']:  # DELETE: the marker chosen, and those whose DELTA refers to it
                    for m in markers:
                        m['on'] = m['on'] and not (m['delta'] and m['ref'] == active)
                    markers[active]['on'] = False
                    note(event='marker deleted', marker=active + 1, sweep=state['sweep'])
        elif word == 'capture':
            waiting = state.get('wait_screen') and not args.wait_keeps_graph
            screen = (version_picture() if waiting else typed_screen() if state.get('keypad') else
                      form_screen if state.get('form') else scene.picture() if scene else capture) + b'ch> '
            if args.slow_capture > 0:
                # Sent over --slow-capture seconds, nothing drawn meanwhile, as the analyzer's sweep thread sends it.
                state['slow'] = {'bytes': bytearray(screen), 'total': len(screen), 'from': time.time(), 'sent': 0}
                note(event='capture on its way', bytes=len(screen), seconds=args.slow_capture)
            else:
                write(screen)
            return
        write((reply + '\r\n' if reply else '').encode() + b'ch> ')

    def typed_screen() -> bytes:
        """The keypad's screen with its line as typed on."""
        if not args.number_keypad or not (state['kp'] or state.get('focus')):
            return keypad_screen
        screen = bytearray(keypad_screen)
        if state.get('focus'):  # a key held down, in focus
            col, row = state['focus']
            pixels = key_pixels(col, row, True)
            for j in range(72):
                at = ((row * 72 + j) * 480 + col * 120) * 2
                screen[at:at + 240] = pixels[j * 240:(j + 1) * 240]
        region = line_region(state['kp'], keypad_screen)
        for j in range(320 - LINE_TOP):
            screen[((LINE_TOP + j) * 480 + 64) * 2:((LINE_TOP + j) * 480 + 480) * 2] = region[j * 832:(j + 1) * 832]
        return bytes(screen)

    def key_region(col: int, row: int, focused: bool) -> bytes:
        """A key of the number keypad as ui.c keypad_apply_touch draws it: in focus while a touch holds it down (its
        face in the menu's light active colour, here a pale blue), then as it was once let go, before the key acts."""
        return b'bulk\r\n' + struct.pack('<hhhh', col * 120, row * 72, 120, 72) + key_pixels(col, row, focused) + b'ch> '

    def key_pixels(col: int, row: int, focused: bool) -> bytes:
        face = keypad_screen[((row * 72 + 6) * 480 + col * 120 + 6) * 2:((row * 72 + 6) * 480 + col * 120 + 7) * 2]
        out = bytearray()
        for y in range(row * 72, row * 72 + 72):
            part = keypad_screen[(y * 480 + col * 120) * 2:(y * 480 + col * 120 + 120) * 2]
            if focused:
                part = b''.join(FOCUS if part[i:i + 2] == face else part[i:i + 2] for i in range(0, len(part), 2))
            out += part
        return bytes(out)

    FOCUS = struct.pack('>H', 0xCEFF)  # (200, 220, 255): light, as the keypad's faces are

    def focus_key(now: float) -> None:
        """A touch seen down on the open number keypad: the key under it drawn in focus."""
        x, y = state.get('touch_at', (0, 0))
        if args.number_keypad and state.get('keypad') and state.get('keypad_drawn') and 0 <= x < 480 and 0 <= y < 288:
            state['focus'] = (x // 120, y // 72)
            if state['stream']:
                write(key_region(*state['focus'], True))

    def unfocus_key() -> None:
        focus = state.pop('focus', None)
        if focus and state['stream'] and state.get('keypad_drawn'):
            write(key_region(*focus, False))

    def keypad_key(key, by: str) -> None:
        """A key of the open number keypad touched (ui.c num_keypad_click), or the line or nothing (None)."""
        typed = state['kp']
        if key is None:
            note(event='keypad key', key=None, by=by, line=typed, sweep=state['sweep'])
            return
        if key in 'GMkx':
            value = typed + ('' if key == 'x' else key)
            state['keypad'] = False  # KP_DONE: its value set, the keypad closed
            note(event='keypad key', key=key, by=by, line=typed, sweep=state['sweep'])
            note(event='keypad set', value=value, by='key', sweep=state['sweep'])
            center_set(value)
            return
        if key == '<':
            if not typed:
                state['keypad'] = False  # KP_BS on an empty line: the keypad cancelled
                note(event='keypad key', key=key, by=by, line=typed, sweep=state['sweep'])
                note(event='keypad cancelled', by='erase key', sweep=state['sweep'])
                return
            typed = typed[:-1]
        elif key == '.':
            if '.' not in typed and len(typed) < 12:
                typed += key
        elif len(typed) < 12:
            typed += key
        state['kp'] = typed
        if state['stream'] and state.get('keypad_drawn'):
            write(b'bulk\r\n' + struct.pack('<hhhh', 64, LINE_TOP, 416, 320 - LINE_TOP)
                  + line_region(typed, keypad_screen) + b'ch> ')
        note(event='keypad key', key=key, by=by, line=typed, sweep=state['sweep'])

    def ui_look(now: float, why: str) -> None:
        """ui_process with OP_TOUCH set: touch_check reads remote_mouse_down as it is now."""
        if not state.get('op_touch'):
            return
        state['op_touch'] = False
        if not state.get('ui_down'):
            if state.get('remote') == 1:
                state['ui_down'] = True
                state['seen_at'] = now
                note(event='touch seen', after=round(now - state['typed_at'], 3), at=why, sweep=state['sweep'])
                focus_key(now)
            elif state.get('typed_at') is not None:
                note(event='touch lost', after=round(now - state['typed_at'], 3), at=why, sweep=state['sweep'],
                     released_after=round(state.get('released_at', now) - state['typed_at'], 3))
            state['typed_at'] = None if state.get('remote') != 1 else state.get('typed_at')
        elif state.get('remote') != 1:
            state['ui_down'] = False
            note(event='touch let go', held=round(now - state['seen_at'], 3), sweep=state['sweep'])
            x, y = state.get('touch_at', (0, 0))
            unfocus_key()
            if args.number_keypad and state.get('keypad'):
                keypad_key(KEYS.get((x // 120, y // 72)) if 0 <= x < 480 and 0 <= y < 288 else None, 'touch')
            if args.let_go_draw and state['stream'] and state['mode'] == 'measuring':
                # what the firmware draws as the tap takes effect (a menu opening): a drawing of its own
                state['mode'] = 'drawing'
                state['drawn_from'] = now
                state['drawing_now'] = state['draw'] = whole_graph[:args.let_go_draw]
                state['quiet_until'] = now + args.let_go_draw / args.rate
                note(event='let-go drawing', bytes=args.let_go_draw)
            elif state['mode'] == 'measuring' and not state['paused']:
                measure(now)

    def open_wait(now: float) -> None:
        """Its Version screen opened (show_version): the sweep stopped where it was, the screen cleared and drawn."""
        state['wait_screen'], state['wait_from'] = True, now
        state['mode'], state['draw'] = 'waiting', b''
        state['wait_tick'] = now + 0.32
        if state['stream'] and not args.wait_keeps_graph:
            write(b'fill\r\n' + struct.pack('<hhhhH', 0, 0, 480, 320, 0) + b'ch> ' + as_regions(version_words))
        note(event='wait screen', sweep=state['sweep'], stream=state['stream'], keeps_graph=args.wait_keeps_graph)

    def close_wait(now: float, why: str) -> None:
        """Left (a touch, here or typed): ui_mode_normal and redraw_frame, the screen cleared, the whole graph drawn by
        the next sweep."""
        state['wait_screen'] = False
        state['whole_next'] = True
        state.pop('wait_touch', None)
        if state['stream'] and not args.wait_keeps_graph:
            write(b'fill\r\n' + struct.pack('<hhhhH', 0, 0, 480, 320, 0) + b'ch> ')
        note(event='wait screen closed', by=why, after=round(now - state['wait_from'], 3), sweep=state['sweep'])
        if state['paused'] and state['waitscan'] == 0:
            state['mode'] = 'idle'
        else:
            measure(now)

    def tap(word: str, now: float) -> None:
        state['remote'] = 1 if word == 'touch' else 2
        if word == 'touch' and not state.get('ui_down'):
            state['typed_at'] = now
        if word == 'release':
            state['released_at'] = now
        state['op_touch'] = True
        note(event=word + ' typed', mode=state['mode'], sweep=state['sweep'], down=bool(state.get('ui_down')))
        # Looked at once while it measures (the sweep breaks off at its next point), while idle (paused), or while it
        # waits for a release (touch_wait_release, every 20 ms); while a drawing is under way, once that's over.
        if state.get('ui_down') or state['mode'] in ('measuring', 'idle'):
            ui_look(now, state['mode'])

    def take(text: str) -> None:
        if not text.strip():
            write(b'ch> ')
            return
        word = text.split()[0].lower()
        now = time.time()
        if word in SHELL:
            note(command=text, thread='shell', mode=state['mode'], sweep=state['sweep'])
            if word in ('touch', 'release'):
                where = text.split()[1:3]
                if len(where) == 2 and all(w.lstrip('-').isdigit() for w in where):
                    state['touch_at'] = (int(where[0]), int(where[1]))
                if word == 'touch' and state.get('wait_screen'):
                    state['wait_touch'] = now + 0.04  # touch_check in show_version's loop, every 40 ms
                tap(word, now)
                write(b'ch> ')
                return
            if word == 'refresh':
                on = text.split()[1:2] == ['on']
                if on and not state['stream']:
                    state['refreshes'] = state.get('refreshes', 0) + 1
                if on and not state['stream'] and not state.get('wait_screen') and (
                        args.redraw == 'every' or args.redraw == 'alternate' and state['refreshes'] % 2 == 1):
                    # As the live screen comes on, a small region of the graph redrawn at once (88 bytes, 30 ms after
                    # `refresh on`, measured after 3 of 19 GIF starts): not a sweep's drawing.
                    later.append((now + 0.03, fill(220, 60, 0x1234) * 4))
                if on and not state['stream'] and state['mode'] in ('drawing', 'resume-redraw') and not state['draw']:
                    # Turned on in the middle of a drawing: the regions it hasn't drawn yet come (whole ones).
                    drawing = state['drawing_now']
                    done = (now - state['drawn_from']) / max(state['quiet_until'] - state['drawn_from'], 1e-3)
                    at = int(len(drawing) * min(max(done, 0), 1))
                    starts = [x for x in (drawing.find(b'bulk\r\n', at), drawing.find(b'fill\r\n', at)) if x >= 0]
                    if starts:
                        state['draw'] = drawing[min(starts):]
                        note(event='tail', bytes=len(drawing) - min(starts))
                state['stream'] = on
                write(b'ch> ')
            elif word == 'status':
                write(('Paused' if state['paused'] else 'Resumed').encode() + b'\r\nch> ')
            elif word == 'marker':
                rest = text.split()[1:]
                reply = marker_command(rest)
                # The list ends its lines as the other read replies do (an empty one, too, as before).
                write((reply + '\r\n' if reply or not rest else '').encode() + b'ch> ')
            elif word == 'text':
                values = text.split()[1:]
                if len(values) == 1 and state.get('keypad'):
                    state['keypad'] = False  # the keypad loop breaks on remote_text, its value set
                    note(event='keypad set', value=values[0], by='text', sweep=state['sweep'])
                    center_set(values[0])
                elif len(values) == 1:
                    state['remote_text'] = True  # left set: the next keypad's loop ends at once
                    note(event='text with no keypad', value=values[0], sweep=state['sweep'])
                write(b'ch> ')
            elif word in ('waitscan', 'wait'):
                n = int(text.split()[1]) if len(text.split()) > 1 else 1
                state['waitscan'] = n  # fresh sweeps from now (pause_sweep, resume_once), then paused: the prompt after
                if args.keypad_stops_sweeps and state.get('keypad'):
                    note(event='shell waits for a sweep under a keypad', command=text, sweep=state['sweep'])
                state['completed'] = False
                if state['mode'] in ('idle', 'measuring'):
                    measure(now)  # a drawing under way is finished first
                return
            elif word in replies and len(text.split()) == 1 and state['stream'] \
                    and word in args.lose_shell_replies.split(','):
                note(event='reply lost', command=text, sweep=state['sweep'])
            elif word in replies and len(text.split()) == 1:
                write(replies[word].strip().encode() + b'\r\nch> ')
            else:
                write(b'ch> ')
            return
        if state.get('keypad') and word != 'capture':
            note(command=text, thread='sweep', mode='keypad', sweep=state['sweep'])
            write(b'keypad active\r\nch> ')  # the firmware's answer while a keypad is open
            return
        if state.get('ui_down'):
            # A press down: the sweep thread waits in touch_wait_release, which runs nothing pending, for the release
            # the shell can't read until the command times out.
            state['blocked'] = {'text': text, 'until': now + args.command_timeout}
            note(command=text, thread='sweep', mode='held by a touch', sweep=state['sweep'])
            return
        if state.get('wait_screen'):
            if word == 'capture':  # CMD_RUN_IN_UI: run from the screen's own loop (shell_run_pending(true))
                note(command=text, thread='sweep', mode='waiting', sweep=state['sweep'])
                run_sweep_thread(text)
                return
            # Any other waits for the sweep loop, the shell with it: 20 s, then "Command timeout" and no prompt.
            state['blocked'] = {'text': text, 'until': now + args.command_timeout}
            note(command=text, thread='sweep', mode='held', sweep=state['sweep'])
            return
        # The sweep thread's: at once while paused; while measuring, the sweep cut; while drawing, after it.
        sweeping = not state['paused'] or state['waitscan'] > 0
        if not sweeping or state['mode'] in ('idle', 'redrawing'):
            fated = fate(text)
            note(command=text, thread='sweep', mode=fated or 'paused', sweep=state['sweep'])
            run_sweep_thread(text, fated)
        elif state['mode'] == 'measuring':
            measured = min(1.0, (now - state['measure_from']) / measuring())
            k = int(measured * POINTS)
            note(event='cut', command=text, sweep=state['sweep'] + 1, points=k, stream=state['stream'])
            state['levels_from'] = (k, state['sweep'] + 1) if k > 0 else None
            sent = len(out)
            run_sweep_thread(text, fate(text))
            state['levels_from'] = None
            if state['mode'] == 'measuring':
                measure(now + (len(out) - sent) / args.rate)  # started over once its reply is sent
        else:
            state['pending'].append(text)  # run when the drawing's done, before the next sweep measures
            note(command=text, thread='sweep', mode='drawing', sweep=state['sweep'])

    def press_pause(*_):
        state['signal'] = True

    signal.signal(signal.SIGUSR1, press_pause)

    def keypad(*_):
        state['keypad'] = not state.get('keypad', False)
        if state['keypad'] and state.get('remote_text'):
            state['keypad'] = False  # an earlier `text` with no keypad: this one's loop ends at once
            state['remote_text'] = False
            state['closed_at_once'] = True

    signal.signal(signal.SIGUSR2, keypad)

    def device_key(*_):
        state['device_key'] = True

    signal.signal(signal.SIGWINCH, device_key)

    def version_screen(*_):
        state['wait_signal'] = True

    signal.signal(signal.SIGHUP, version_screen)
    typed_ahead = bytearray()  # typed while the shell waits (the sweep thread, a waitscan): not echoed, not run yet

    def typed(data: bytes) -> None:
        for at, byte in enumerate(data):
            # The shell waits while the sweep thread hasn't run a command it was given (main.c: the shell thread sits
            # in osalThreadEnqueueTimeoutS until shell_run_pending dequeues it), so what follows is read only then, in
            # order: a `status` after a `data` sent during a drawing is answered after the data, never before.
            if state.get('blocked') or state['waitscan'] > 0 or state['pending']:
                typed_ahead.extend(data[at:])
                return
            if byte == 0x0D:
                echo(b'\r\n')
                text = line.decode(errors='replace')
                line.clear()
                take(text)
            elif byte >= 0x20:
                line.append(byte)
                if (args.draw_in_refresh_off and bytes(line) == b'refresh o' and state['stream']
                        and state['mode'] == 'measuring'):
                    # A drawing begun as `refresh off` is being typed: the rest of its echo dropped (--echo dropped)
                    now = time.time()
                    state['mode'] = 'drawing'
                    state['drawn_from'] = now
                    state['drawing_now'] = state['draw'] = whole_graph[:args.draw_in_refresh_off]
                    state['quiet_until'] = now + args.draw_in_refresh_off / args.rate
                    note(event='drawing begun in refresh off', bytes=args.draw_in_refresh_off)
                echo(bytes([byte]))  # echoed at once, wherever the stream is

    def shell_free() -> None:
        """The shell reading again: what was typed meanwhile, in order."""
        waiting = bytes(typed_ahead)
        typed_ahead.clear()
        typed(waiting)

    def unblock() -> None:
        del state['blocked']
        shell_free()
    with open(args.port_file + '.tmp', 'w') as fh:
        fh.write(path)
    os.replace(args.port_file + '.tmp', args.port_file)
    note(event='ready', port=path, measure=args.measure, rate=args.rate, drawings=[len(d) for d in drawings],
         stale_every=args.stale_every)

    last = time.time()
    while True:
        try:
            # Awake as soon as the reader makes room, while there's more to send.
            ready, _, _ = select.select([master], [master] if out else [], [], 0.002)
        except InterruptedError:
            ready = []
        if state.pop('signal', False):
            if state['paused']:
                sweep_again('its screen')
            else:
                pause_now('its screen')
        if ready:
            try:
                data = os.read(master, 4096)
            except BlockingIOError:
                data = b''
            except OSError:
                data = None
            if not data:
                time.sleep(0.005)  # nobody has the device open: nothing comes
            typed(data or b'')
        now = time.time()
        # Its Version screen: opened once the drawing under way is over (SIGHUP), closed by SIGHUP again; its time
        # drawn again every 0.32 s; a command the shell holds for the sweep thread given up, or run once it's closed.
        if state.get('wait_signal') and (state.get('wait_screen') or state['mode'] in ('measuring', 'idle')):
            del state['wait_signal']
            if state.get('wait_screen'):
                close_wait(now, 'its screen')
            else:
                open_wait(now)
        if state.get('wait_screen') and state.get('wait_touch') and now >= state['wait_touch']:
            del state['wait_touch']
            if state.get('remote') == 1:  # still down as the screen looks: it closes, the touch held until released
                close_wait(now, 'touch')
                state['ui_down'], state['seen_at'], state['op_touch'] = True, now, False
                note(event='touch seen', after=round(now - state['typed_at'], 3), at='waiting', sweep=state['sweep'])
            else:
                note(event='touch lost', after=round(now - state['typed_at'], 3), at='waiting', sweep=state['sweep'])
        if state.get('wait_screen') and now >= state['wait_tick']:
            state['wait_tick'] = now + 0.32
            if state['stream'] and not args.wait_keeps_graph and len(out) < PTY_BUFFER:
                write(as_regions(words(TIME_LINE, 30, int(now))))
        if args.marker_drag and state.get('ui_down') and state['stream'] and now >= state.get('drag_tick', 0) \
                and len(out) < PTY_BUFFER:
            state['drag_tick'] = now + 0.03
            write(regions(whole_graph)[0][2])
        blocked = state.get('blocked')
        if blocked and not state.get('wait_screen') and not state.get('ui_down'):
            note(command=blocked['text'], thread='sweep', mode='run late', sweep=state['sweep'])
            run_sweep_thread(blocked['text'])
            unblock()
        elif blocked and now >= blocked['until']:
            note(event='command timeout', command=blocked['text'], sweep=state['sweep'])
            write(b'Command timeout\r\n')
            unblock()
        slow = state.get('slow')
        if slow is not None:  # --slow-capture: the capture's screen so far
            due = int(min(1.0, (now - slow['from']) / args.slow_capture) * slow['total']) - slow['sent']
            if due > 0:
                write(bytes(slow['bytes'][:due]))
                del slow['bytes'][:due]
                slow['sent'] += due
            if not slow['bytes']:
                del state['slow']
                note(event='capture sent', bytes=slow['total'])
        while later and later[0][0] <= now and state['stream'] and not state['draw'] and 'slow' not in state:
            write(later.pop(0)[1])  # never inside a region, nor a capture's screen
        if state.pop('closed_at_once', False):
            note(event='keypad closed at once', why='an earlier text', sweep=state['sweep'])
        # The number keypad drawn as it opens, and the screen cleared as it closes (the whole graph drawn next), once
        # the drawing under way is over.
        if args.number_keypad and bool(state.get('keypad')) != bool(state.get('keypad_drawn')) \
                and state['mode'] not in ('drawing', 'redrawing', 'resume-redraw') and 'slow' not in state:
            state['keypad_drawn'] = bool(state.get('keypad'))
            if state['keypad_drawn']:
                state['kp'] = ''  # a keypad opens empty
                if state['stream']:
                    write(keypad_regions())
                note(event='number keypad open', stream=state['stream'], sweep=state['sweep'])
            elif args.keypad_in_form:
                if state['stream']:
                    write(keypad_regions(form_screen))  # the form it was opened from, drawn again
                state['form'] = True
                note(event='number keypad closed', to='form', stream=state['stream'], sweep=state['sweep'])
            else:
                if state['stream']:
                    write(b'fill\r\n' + struct.pack('<hhhhH', 0, 0, 480, 320, 0) + b'ch> ')
                state['whole_next'] = True
                note(event='number keypad closed', stream=state['stream'], sweep=state['sweep'])
        if state.pop('device_key', False) and args.number_keypad and state.get('keypad') and state.get('keypad_drawn'):
            keypad_key(args.device_key, 'tinySA')  # a finger on its own screen: let go at once
        # The sweep: measuring, then drawn (not while a capture's screen is on its way).
        sweeping = not state['paused'] or state['waitscan'] > 0
        held = args.keypad_stops_sweeps and state.get('keypad') or state.get('form')
        if sweeping and state['mode'] == 'measuring' and now >= state['until'] and 'slow' not in state and not held \
                and not state.get('ui_down'):
            state['sweep'] += 1
            state['mode'] = 'drawing'
            state['drawn_from'] = now
            whole = state.pop('whole_next', False)
            fresh = state.pop('scandirty', False)
            if args.attenuator:
                attenuator['measured'] = attenuator['db']
                attenuator_after_sweep(seen(band.levels(state['sweep'])) if band else
                                       [float(x) for x in data_reply_dbm().split()])
            if scene and not whole:
                drawing = scene.draw(seen(band.levels(state['sweep'])), calc_modes['2'], fresh)
            else:
                drawing = (whole_graph if whole else drawings[state['sweep'] % len(drawings)]) \
                    + fill(300, 120, state['sweep'] * 2654435761)
            state['drawing_now'] = drawing
            state['draw'] = drawing if state['stream'] else b''
            # With the live screen off it still takes its time, drawn on its own screen.
            state['quiet_until'] = now + len(drawing) / args.rate
            stale = args.stale_every > 0 and state['sweep'] % args.stale_every == 0
            if stale and state['draw'] and not out:
                # As a reader that fell behind finds it: its first regions with more behind them, at once (4 KB; the
                # rest comes as the reader makes room). It begins at the graph's first cell, as each sweep's does.
                write(state['draw'][:STALE_BLOCK])
                state['draw'] = state['draw'][STALE_BLOCK:]
            note(event='sweep', n=state['sweep'], measured_from=round(state['measure_from'], 4),
                 drawn_from=round(now, 4), stale=stale, bytes=len(drawing), **({'fresh': True} if fresh else {}),
                 **({'bursts': band.bursting(state['sweep'])} if band and band.bursts_while else {}))
            state.pop('stall_at', None)
            state.pop('stalled_until', None)
            if args.stall_every and state['stream'] and state['sweep'] % args.stall_every == 0:
                stalls = [float(x) for x in args.stalls.split(',') if x]
                state['stall_at'] = len(drawing) // 2  # bytes into the drawing
                state['stall_for'] = stalls[(state['sweep'] // args.stall_every) % len(stalls)]
            if state['waitscan'] > 0:
                state['waitscan'] -= 1
                if state['waitscan'] == 0:
                    state['paused'], state['completed'] = True, True
                    write(b'ch> ')  # waitscan's prompt, as the shell polls (drawing or not)
                    if typed_ahead:
                        note(event='shell reads again', held=len(typed_ahead), sweep=state['sweep'])
                    shell_free()
        if state['mode'] in ('drawing', 'redrawing', 'resume-redraw') and 'slow' not in state:
            # What it may send by now at its rate: what it couldn't send while the pseudo-terminal was full is kept a
            # moment (a few ms' worth), so a reader that keeps up gets the drawing at the rate, as the analyzer's USB
            # sends it; one that doesn't still holds it up.
            budget = state.get('credit', 0) + int((now - last) * args.rate)
            # A drawing held up half way, nothing sent for a while (as the analyzer waits on USB for the Mac).
            if state.get('stall_at') is not None and state['mode'] == 'drawing' and state['draw'] \
                    and len(state['drawing_now']) - len(state['draw']) >= state['stall_at']:
                if 'stalled_until' not in state:
                    state['stalled_until'] = now + state['stall_for']
                    note(event='stall', n=state['sweep'], seconds=state['stall_for'],
                         bytes_in=len(state['drawing_now']) - len(state['draw']))
                if now < state['stalled_until']:
                    budget = 0
                else:
                    del state['stall_at'], state['stalled_until']
            if state['draw'] and budget > 0 and len(out) < max(PTY_BUFFER, args.usb_buffer):
                chunk, state['draw'] = state['draw'][:budget], state['draw'][budget:]
                write(chunk)
                budget -= len(chunk)
                if shredded:  # the shell's next character, between this piece and the next
                    write(bytes(shredded[:1]))
                    del shredded[:1]
            state['credit'] = min(max(budget, 0), CREDIT) if state['draw'] else 0
            if shredded and not state['draw']:
                write(bytes(shredded))  # the drawing over: the rest of the echo at once
                shredded.clear()
            # Over once all of it has gone to USB: on the wire, or kept by the Mac's driver for the reader.
            if not state['draw'] and len(out) <= args.usb_buffer and (state['stream'] or now >= state['quiet_until']):
                if state['mode'] == 'drawing':
                    note(event='drawn', n=state['sweep'], drawn_to=round(now, 4))
                sent = len(out)
                while state['pending']:
                    for text in state['pending']:
                        fated = fate(text)
                        note(command=text, thread='sweep', mode=fated or 'after-drawing', sweep=state['sweep'])
                        run_sweep_thread(text, fated)
                    state['pending'] = []
                    # The shell reads on once each has run: the next sweep-thread line runs after it in turn (no
                    # sweep between), a shell one is answered then.
                    shell_free()
                if state['paused'] and state['waitscan'] == 0:
                    if state['completed'] and state['stream']:
                        state['mode'], state['draw'] = 'redrawing', drawings[state['sweep'] % len(drawings)]  # no end
                    else:
                        state['mode'] = 'idle'
                else:
                    measure(now + (len(out) - sent) / args.rate)  # sweeping, or a waitscan's sweeps to come
                ui_look(now, 'drawing over')
                if state.pop('redraw_after', False) and not state['paused']:
                    resume_redraw(now + (len(out) - sent) / args.rate)
        elif state['mode'] == 'idle' and (not state['paused'] or state['waitscan'] > 0):
            measure(now)
        last = now
        # What it has kept for a reader that fell behind is there for it at once, as from the Mac's USB driver: the
        # pseudo-terminal refilled the moment the reader makes room (5 ms at most a turn), so a reader reading on
        # while its reads come back full (`SerialPort.readAll`) finds all of it, not a part.
        flush_until = now + 0.005
        while out and time.time() >= state['hidden_until']:
            try:
                n = os.write(master, bytes(out[:min(4096, state['hide_left']) if state['hide_left'] else 4096]))
            except BlockingIOError:
                state['away_since'] = state['away_since'] or time.time()
                if len(out) > PTY_BUFFER and time.time() < flush_until:
                    select.select([], [master], [], 0.001)
                    continue
                break
            except OSError as error:
                if error.errno != errno.EIO:
                    raise
                out.clear()  # nobody has the device open: what it sends goes nowhere
                break
            # --hide-backlog: the reader back after half a second or more away, more than 8 KB kept for it: those first,
            # the rest a moment later.
            if args.hide_backlog and state['away_since'] and time.time() - state['away_since'] >= 0.5 \
                    and len(out) - n > HIDDEN_FIRST:
                state['hide_left'] = HIDDEN_FIRST
                note(event='backlog hidden', kept=len(out) - n, first=HIDDEN_FIRST, seconds=args.hide_backlog)
            elif state['hide_left']:
                state['hide_left'] = max(0, state['hide_left'] - n)
                if not state['hide_left']:
                    state['hidden_until'] = time.time() + args.hide_backlog
            state['away_since'] = None
            del out[:n]


if __name__ == '__main__':
    main()
