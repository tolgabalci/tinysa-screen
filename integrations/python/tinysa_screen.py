"""Work alongside tinySA Screen (https://github.com/tolgabalci/tinysa-screen) from Python, standard library only.

- Session(name): a session, the way to work with the analyzer through tinySA Screen, its window open or closed:
  console commands, sweeps, GIFs and screenshots with peaks, a hold, events. Session(stand_in=True) answers in-process
  instead (a StandIn), for a program's tests with neither the app nor an analyzer.
- borrow(name): use the tinySA while tinySA Screen is open. tinySA Screen lets go of it for the `with` block and takes
  it back afterwards.
- Feeder(name): your program keeps the tinySA, and its screen shows in tinySA Screen's window while the window is open;
  with taps=True the window's clicks come back to type on the analyzer as taps (pass_taps); lend_requested() says when
  a program (tinySA Screen itself, to set a span) asks to borrow the analyzer; with markers=True it follows the
  window's choice of the analyzer's own markers (markers_wanted, markers_stamp, markers_done).
- Console(): the tinySA's USB console for this program alone, with commands, replies and the screen as a PNG.
- LiveScreen(console): the analyzer's screen as it is drawn while it sweeps on its own, for a picture of every sweep
  (a feeder's, say), with commands between sweeps; sweep_on(console) starts it sweeping with its traces kept.
- ask(command, ...): asks the open app to record a GIF, save the seconds it keeps, save a screenshot, or say what it
  sees.

The protocols are in docs/SESSIONS.md, docs/INTEGRATION.md and docs/COMMAND-LINE.md. example_borrow.py and
example_feeder.py use borrow, Feeder, Console and LiveScreen, and example_record.py uses ask.
"""
from __future__ import annotations

import collections
import concurrent.futures
import contextlib
import errno
import fcntl
import itertools
import json
import os
import queue
import re
import select
import socket
import struct
import subprocess
import sys
import termios
import threading
import time
import tty
import zlib

BORROW_FILE = os.path.expanduser('~/.tinysa-busy')
FEED_FOLDER = os.path.expanduser('~/Library/Caches/tinySA Screen')
WATCHING = os.path.join(FEED_FOLDER, 'watching')
WATCHING_FOR = 3  # seconds a touch of WATCHING means the window is open
CONTROL = os.path.join(FEED_FOLDER, 'control.sock')
PROMPT = b'ch> '
TAP_STALE = 5  # seconds: a touch clicked longer ago isn't typed (it came while the feeder couldn't pass it on)
TAP_HELD = 10  # seconds a touch stays down with no news before the feeder lets go of it (the app went mid-click)
TAP_HOLD_MOST = 3  # seconds at most a feeder waits to keep a touch held as long as it was clicked

Tap = collections.namedtuple('Tap', 'command at')
Tap.__doc__ = """A click in tinySA Screen's window for the analyzer: the console command ('touch 240 160' while the
button is down, again as it moves; 'release 240 160' when it comes up) and when it was clicked (seconds since 1970)."""


def _running(pid: int) -> bool:
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True


# Borrowing


def _borrower():
    """The process ID and name of a program that has borrowed the tinySA and still runs, or None."""
    try:
        with open(BORROW_FILE) as fh:
            parts = fh.read().split(maxsplit=1)
        pid = int(parts[0])
    except (FileNotFoundError, ValueError, IndexError):
        return None
    if pid == os.getpid() or not _running(pid):
        return None
    return pid, (parts[1].strip() if len(parts) > 1 else f'process {pid}')


@contextlib.contextmanager
def borrow(name: str):
    """Borrows the tinySA from tinySA Screen for the `with` block: it lets go within half a second (open the port with
    Console(), which waits for it) and takes the analyzer back when the block ends. Fails if another program has
    borrowed it."""
    while True:
        try:  # created only if it isn't there: two programs can't both think they have it
            fd = os.open(BORROW_FILE, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o644)
            os.write(fd, f'{os.getpid()} {name}\n'.encode())
            os.close(fd)
            break
        except FileExistsError:
            other = _borrower()
            if other:
                raise RuntimeError(f'{other[1]} (process {other[0]}) has borrowed the tinySA') from None
            with contextlib.suppress(FileNotFoundError):
                os.remove(BORROW_FILE)  # left by a program that has ended
    try:
        yield
    finally:
        try:
            with open(BORROW_FILE) as fh:
                if fh.read().split()[0] == str(os.getpid()):
                    os.remove(BORROW_FILE)
        except (OSError, IndexError):
            pass


# Feeding


class Feeder:
    """Feeds tinySA Screen the analyzer's screen while your program keeps the analyzer. As a context manager it says
    "holding" when it starts and "stopped" when it ends; in between, put a picture with `picture()` whenever
    `watched()` (the window is open), and say what you're doing with `state()`.

    With `taps=True` it also says it passes the window's clicks on, and tinySA Screen writes them for it: type them on
    the analyzer with `pass_taps(live)` (made to be `LiveScreen.picture`'s `between`), and call `release_touch(live)`
    before you let go of the analyzer. A touch down stops the analyzer's sweep until its release.

    Lend the analyzer when `lend_requested()` names a program: tinySA Screen borrows it that way to set a span or the
    analyzer's markers. Say `state('lent', name)`, close the port, and take the analyzer back once `lend_requested()`
    is None again.

    With `markers=True` it says it follows the window's choice of the analyzer's own markers: while
    `markers_wanted()` is False (the window shows its own peaks, or none) keep every marker off, and say so with
    `markers_done(False)`; when it's True, the analyzer's markers are yours to show (`markers_done(True)`)."""

    def __init__(self, name: str, taps: bool = False, markers: bool = False):
        self.name = name
        self.passes_taps = taps
        self.follows_markers = markers
        self._markers_done = None  # what it last said it did with the markers: True (on), False (off), None (nothing)
        self._read_to = None  # (inode, offset) of the taps file read so far; None before the first look
        self._down = None  # the touch handed out and not released yet: (x, y)
        self._pressed = None  # its press: (when clicked, when typed on the monotonic clock)
        self._released = None  # the release before: (when clicked, when typed on the monotonic clock)
        self._news = 0.0  # when a tap last came, on the monotonic clock
        self._dropped = 0  # clicks left out as too old (TAP_STALE), said in state.json for the window to say
        self._said = ('holding', '')  # the state last said, to say again with a new count
        os.makedirs(FEED_FOLDER, exist_ok=True)

    def __enter__(self) -> 'Feeder':
        self.state('holding')
        return self

    def __exit__(self, *_) -> None:
        self.state('stopped')

    def watched(self) -> bool:
        """Whether tinySA Screen's window is open: worth making pictures."""
        try:
            return time.time() - os.path.getmtime(os.path.join(FEED_FOLDER, 'watching')) < WATCHING_FOR
        except OSError:
            return False

    def lend_requested(self) -> str | None:
        """The name of a running program that asked to borrow the analyzer (its note in ~/.tinysa-busy: tinySA Screen
        itself, to set a span or the analyzer's markers), or None. Lend it: say `state('lent', name)`, close the port,
        and take the analyzer back when this is None again."""
        found = _borrower()
        return found[1] if found else None

    def markers_wanted(self) -> bool:
        """The window's choice of the analyzer's own markers: False while it shows its own peaks or none (keep every
        marker off), True when it chose the analyzer's markers, or when no window is open (yours as you like)."""
        if not self.watched():
            return True
        try:
            with open(os.path.join(FEED_FOLDER, 'markers')) as fh:
                return fh.read().strip() != 'off'
        except OSError:
            return True

    def markers_stamp(self) -> tuple | None:
        """Which writing of the window's choice is there (the window replaces the file each time it writes it), or None
        without one: apply the choice again whenever this changes, not only when `markers_wanted()` does, as it can
        change and change back between two looks (a marker turned on meanwhile, by a click on the window's picture)."""
        try:
            st = os.stat(os.path.join(FEED_FOLDER, 'markers'))
        except OSError:
            return None
        return (st.st_ino, st.st_mtime_ns)

    def markers_done(self, on: bool) -> None:
        """Says what you did with the markers after `markers_wanted()` (True: on as you like, False: every one off), in
        state.json while holding: the window counts markers in your pictures as turned on at the analyzer only once
        you have. Call it again each time you hold the analyzer again (after a lend), before its first picture."""
        if self._markers_done != on:
            self._markers_done = on
            self.state('holding')

    def picture(self, png: bytes, made: float | None = None) -> None:
        """The analyzer's screen, as a PNG (LiveScreen.png() or Console.screen_png()), dated `made` (seconds since 1970)
        when given: the app takes a picture's date for when the screen was so, in GIFs too."""
        self._put('screen.png', png, made)

    def state(self, state: str, program: str = '') -> None:
        """'holding', 'lent' (to `program`), 'waiting' (for the analyzer) or 'stopped'. Holding it again after any
        other, a feeder that follows the window's choice says "on" until `markers_done` again: the program it lent the
        analyzer to may have left markers on, and the window waits for your "off" before it shows its own peaks."""
        if self.follows_markers and state != 'holding' and self._markers_done is not None:
            self._markers_done = True
        self._said = (state, program)
        body = {
            'state': state,
            'program': program,
            'pid': os.getpid(),
            'name': self.name,
            'since': time.time(),
            'taps': self.passes_taps,
        }
        if self._dropped:
            body['tapsDropped'] = self._dropped
        if self.follows_markers and state == 'holding' and self._markers_done is not None:
            body['markers'] = 'on' if self._markers_done else 'off'
        self._put('state.json', json.dumps(body).encode())

    def taps(self) -> list:
        """The clicks in tinySA Screen's window since the last call, in order, as Taps. The first call starts at the end
        of the file: clicks from before are old. A touch clicked more than TAP_STALE seconds ago is left out (it came
        while you couldn't pass it on: typed this late, it would press whatever the analyzer shows by then), and counted in
        state.json for the window to say so. A touch down TAP_HELD seconds with no news gets its release."""
        found = []
        dropped = 0
        now = time.time()
        for line in self._tap_lines():
            parts = line.split()
            if len(parts) != 4 or parts[0] not in ('touch', 'release'):
                continue
            try:
                x, y, at = int(parts[1]), int(parts[2]), float(parts[3])
            except ValueError:
                continue
            if now - at > TAP_STALE and (parts[0] == 'touch' or self._down is None):
                dropped += parts[0] == 'touch'
                continue  # a release is never left out while its touch is down
            self._down = (x, y) if parts[0] == 'touch' else None
            found.append(Tap(f'{parts[0]} {x} {y}', at))
        if dropped:  # said, so the window can say the click didn't reach the analyzer
            self._dropped += dropped
            self.state(*self._said)
        if found:
            self._news = time.monotonic()
        elif self._down is not None and time.monotonic() - self._news > TAP_HELD:
            found.append(Tap(f'release {self._down[0]} {self._down[1]}', now))
            self._down = None
        return found

    def pass_taps(self, live: 'LiveScreen') -> bool:
        """Types the window's clicks on the analyzer through `live.cmd`, which waits until it draws nothing, as far
        apart as they were clicked, waiting the difference (at most TAP_HOLD_MOST s) when it reads them together:
        before a release, so a long press stays one, and before the press after a release, so two quick clicks stay
        two. True when it typed something or a touch is down, the analyzer busy with them (it doesn't sweep while a
        touch is down). Made to be `LiveScreen.picture`'s `between`."""
        taps = self.taps()
        for tap in taps:
            release = tap.command.startswith('release')
            since = self._pressed if release else self._released if self._pressed is None else None
            if since is not None:
                clicked, typed = since
                wait = min(TAP_HOLD_MOST, tap.at - clicked - (time.monotonic() - typed))
                if wait > 0:
                    time.sleep(wait)
            live.cmd(tap.command)
            if release:
                self._pressed = None
                self._released = (tap.at, time.monotonic())
            elif self._pressed is None:  # the press; the touches after it move it
                self._pressed = (tap.at, time.monotonic())
        return bool(taps) or self._down is not None

    def release_touch(self, live: 'LiveScreen') -> None:
        """A touch still down is released: call it before you let go of the analyzer (lent, or stopping)."""
        if self._down is not None:
            live.cmd(f'release {self._down[0]} {self._down[1]}')
            self._down = None
            self._pressed = None

    def _tap_lines(self) -> list:
        """Whole lines added to the taps file since the last look: from its end at the first look, from its start when
        it is another file (tinySA Screen starts a new one when it opens, and when it has grown large)."""
        try:
            fd = os.open(os.path.join(FEED_FOLDER, 'taps'), os.O_RDONLY)
        except FileNotFoundError:
            if self._read_to is None:
                self._read_to = (None, 0)  # the first file to come is all new
            return []
        try:
            st = os.fstat(fd)
            if self._read_to is None:
                self._read_to = (st.st_ino, st.st_size)
                return []
            inode, offset = self._read_to
            if inode != st.st_ino or st.st_size < offset:
                offset = 0
            data = b''
            if st.st_size > offset:
                os.lseek(fd, offset, os.SEEK_SET)
                data = os.read(fd, st.st_size - offset)
        finally:
            os.close(fd)
        end = data.rfind(b'\n') + 1  # whole lines: the rest is still being written
        self._read_to = (st.st_ino, offset + end)
        return data[:end].decode(errors='replace').splitlines()

    def _put(self, name: str, data: bytes, made: float | None = None) -> None:
        part = os.path.join(FEED_FOLDER, f'.{name}.{os.getpid()}.part')
        with open(part, 'wb') as fh:
            fh.write(data)
        if made is not None:
            os.utime(part, (made, made))
        os.replace(part, os.path.join(FEED_FOLDER, name))  # in one step: never half a file


# Asking the open app


def ask(command: str, **fields) -> dict | None:
    """Asks the open tinySA Screen: 'record' (seconds=, output=, and start=, stop= in hertz for a given band),
    'capture' (output=, seconds=), 'screenshot' (output=), 'sweep' (start=, stop= to set the span), 'peaks' (seconds=,
    count=) or 'status'; also scale=1 or 2, date=, time=, name=, and minHeight=, relativeHeight= for which peaks
    count. Its reply as a dict ('ok', and 'error' or 'file', 'seconds'...), or None when the app isn't open. Waits as
    long as the request takes; output paths must be absolute."""
    request = {'command': command, **fields}
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as connection:
        try:
            connection.connect(CONTROL)
        except (FileNotFoundError, ConnectionRefusedError):
            return None
        connection.sendall((json.dumps(request) + '\n').encode())
        # No time limit: a long GIF takes a while on a busy Mac, and its reply comes late rather than not at all. The
        # app quitting closes the connection, which ends the wait.
        connection.settimeout(None)
        reply = b''
        while not reply.endswith(b'\n'):
            chunk = connection.recv(65536)
            if not chunk:
                raise ConnectionError('tinySA Screen closed before answering')
            reply += chunk
    return json.loads(reply)


# Sessions: a program's work through tinySA Screen, the window open or closed


class Error(Exception):
    """A request tinySA Screen answered with "ok": false. `code` says why in a word that stays the same from version to
    version (docs/SESSIONS.md); `retry` whether the same request can work if asked again later (busy, held, keypad,
    timeout); `field` the request's field that was wrong (usage); `reply` the whole reply."""

    code = 'failed'

    def __init__(self, reply: dict):
        self.reply = reply
        self.error = reply.get('error') or self.code
        self.field = reply.get('field')
        self.ref = reply.get('ref')
        self.retry = bool(reply.get('retry'))
        super().__init__(f'[{reply.get("code") or self.code}] {self.error}')


class Usage(Error):
    """The request itself is wrong: an unknown command or field, a value out of range."""
    code = 'usage'


class Unavailable(Error):
    """No analyzer to ask: none on USB, lent to another program, or no picture coming."""
    code = 'unavailable'


class Busy(Error):
    """Another program holds the analyzer (named in reply['holder'])."""
    code = 'busy'


class Held(Error):
    """The person at the window keeps the analyzer to themselves, records with it, or ended this session's hold."""
    code = 'held'


class Keypad(Error):
    """A keypad is open on the analyzer: it refuses until it closes (escape() closes a number keypad)."""
    code = 'keypad'


class Refused(Error):
    """The analyzer refused the command, or tinySA Screen doesn't pass it on."""
    code = 'refused'


class Timeout(Error):
    """No answer in time from the analyzer."""
    code = 'timeout'


class Unanswered(Error):
    """tinySA Screen itself didn't answer (gone, or silent)."""
    code = 'unanswered'


class Failed(Error):
    """Anything else: the analyzer stopped answering, a file couldn't be written."""
    code = 'failed'


class Unsupported(Error):
    """What this analyzer can't do (a span on an original tinySA)."""
    code = 'unsupported'


class Cancelled(Error):
    """Given up: the program went away or was stopped, or the session ended meanwhile."""
    code = 'cancelled'


class Closed(Error):
    """The session has ended (`closed` says how: its reason, the files it saved, its end commands sent)."""
    code = 'closed'


ERRORS = {kind.code: kind for kind in (Usage, Unavailable, Busy, Held, Keypad, Refused, Timeout, Unanswered, Failed,
                                       Unsupported, Cancelled, Closed)}


def error_for(reply: dict) -> Error:
    """The exception for a failed reply, by its code."""
    return ERRORS.get(reply.get('code'), Error)(reply)


Sweep = collections.namedtuple('Sweep', 'n t0 t1 levels source', defaults=('data',))
Sweep.__doc__ = """One sweep's levels (dBm, one a point) and when it ran: t0 when it started, t1 when it was done (the Mac's
time, seconds since 1970). n counts the sweeps this generator read. source is 'data' for levels the analyzer gave, or
'screen' for a sweep whose read was held back while the Mac was behind the drawing (a `trace` event's "source"): its
levels read from its own picture, coarser. `Sweep.of(event)` makes one from a `trace`'s sweep event."""


def _sweep_of(event: dict) -> 'Sweep':
    return Sweep(event.get('n'), event.get('t0'), event.get('t1'), event.get('levels') or [],
                 event.get('source') or 'data')


Sweep.of = staticmethod(_sweep_of)


def find_cli() -> str:
    """The `tinysa-screen` command line: $TINYSA_SCREEN_CLI, the one on the PATH (Homebrew links it), the app's in
    ~/Applications or /Applications, or the one in the app this file came in (Contents/Resources/python)."""
    named = os.environ.get('TINYSA_SCREEN_CLI')
    if named:
        return named
    for folder in os.environ.get('PATH', '').split(os.pathsep):
        candidate = os.path.join(folder, 'tinysa-screen')
        if os.access(candidate, os.X_OK):
            return candidate
    here = os.path.dirname(os.path.abspath(__file__))
    # "tinySA Screen.app" is what it was called up to 1.8.2, and what the App Store's edition is called, which has no
    # command line: this module comes with the app that has one.
    folders = [os.path.join(folder, name, 'Contents') for name in ('tinySA Screen+.app', 'tinySA Screen.app')
               for folder in (os.path.expanduser('~/Applications'), '/Applications')]
    for contents in folders + [os.path.normpath(os.path.join(here, '..', '..'))]:
        candidate = os.path.join(contents, 'MacOS', 'tinysa-screen')
        if os.access(candidate, os.X_OK) and os.path.isdir(os.path.join(contents, 'Resources', 'python')):
            return candidate
    raise FileNotFoundError('tinysa-screen not found: install tinySA Screen+, or set TINYSA_SCREEN_CLI')


def _camel(name: str) -> str:
    head, *rest = name.split('_')
    return head + ''.join(part.title() for part in rest)


class Session:
    """A program's work with the analyzer through tinySA Screen, the window open or closed: the `tinysa-screen send
    --stdin` protocol (docs/SESSIONS.md), with requests answered by their ref, failures as exceptions (`Error` and its
    codes), and events (hold.wanted, analyzer.gone, peak.appeared...) to handlers (`on`) or a queue (`events`).

        with Session(name='survey.py', purpose='step 1 of 3', hold=True, show=True, wait=600) as s:
            s.on('hold.wanted', lambda event: stop.set())
            s.on_end(['menu'])
            recording = s.record_start('/tmp/step1.gif', speed=20)
            for sweep in s.sweeps(count=10):
                print(sweep.t0, max(sweep.levels))
            print(s.record_stop(recording).get('peaks'))

    name and purpose are shown in the window; hold keeps other programs from changing the analyzer meanwhile (waiting
    as long as `wait` seconds for it); show opens the window (without the focus) when it's closed, close_after closes
    it again after. stand_in=True (or a StandIn) answers in-process like an analyzer on v1.4-333 would, for tests
    with neither the app nor an analyzer. Requests may be made from several threads at once; those that don't use the
    analyzer's console (record_stop, capture, peaks, status) then run beside the console work."""

    def __init__(self, name: str | None = None, purpose: str | None = None, hold: bool = False, show: bool = False,
                 close_after: bool = False, wait: float | None = None, cli: str | None = None, stand_in=None):
        self.name = name or os.path.basename(sys.argv[0] or 'python') or 'python'
        self.purpose = purpose
        self.hold_at_start = hold
        self.show = show
        self.close_after = close_after
        self.wait = wait
        self.cli = cli
        self.stand_in = StandIn() if stand_in is True else stand_in
        self.hello: dict | None = None
        self.closed: dict | None = None
        self._process = None
        self._lock = threading.Lock()
        self._pending: dict[str, concurrent.futures.Future] = {}
        self._refs = itertools.count(1)
        self._handlers: dict[str, list] = collections.defaultdict(list)
        self._events: queue.Queue = queue.Queue()
        self._first: queue.Queue = queue.Queue()
        self._ended = threading.Event()

    # Opening and closing

    def __enter__(self) -> 'Session':
        self.open()
        return self

    def __exit__(self, *_) -> None:
        self.close()

    def open(self, timeout: float | None = None) -> dict:
        """Starts the session: its hello (what it talks to), or the failure that kept it from starting. Waits as long as
        the helper takes to start (a busy Mac, the app opening), or `timeout` seconds when given: then the helper is
        stopped and Unanswered raised."""
        if self.stand_in is not None:
            self._write_line, lines = self.stand_in.connect(self)
        else:
            args = [self.cli or find_cli(), 'send', '--stdin', '--name', self.name]
            if self.purpose:
                args += ['--purpose', self.purpose]
            if self.hold_at_start:
                args.append('--hold')
            if self.wait is not None:
                args += ['--wait', str(self.wait)]
            if self.show:
                args.append('--show')
            if self.close_after:
                args.append('--close-after')
            self._process = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
                                             bufsize=1)
            lines = self._process.stdout
            self._write_line = self._write_to_process
        threading.Thread(target=self._read, args=(lines,), name='tinySA Screen session', daemon=True).start()
        try:
            first = self._first.get(timeout=timeout)  # None once the helper's output ends: it has gone
        except queue.Empty:
            self._ended.set()
            if self._process is not None:
                self._process.terminate()
            raise Unanswered({'code': 'unanswered',
                              'error': f"tinySA Screen didn't begin the session within {timeout:g} seconds"})
        if first is None or first.get('type') != 'hello':
            self._ended.set()
            raise error_for(first or {'code': 'unanswered', 'error': 'tinySA Screen ended before the session began'})
        self.hello = first
        return first

    def close(self, timeout: float | None = None) -> dict | None:
        """Ends the session (end): its recordings saved, its end commands sent, then its session.closed (reason,
        files, onEnd), which this returns. Waits as long as that takes (a long recording's GIF on a busy Mac), or
        `timeout` seconds when given: None then, and the helper goes on saving by itself. A helper still saving is
        never stopped."""
        if self.hello is None or self._ended.is_set():
            return self.closed
        try:
            self._send_line({'command': 'end', 'ref': f'end{next(self._refs)}'})
        except (BrokenPipeError, OSError, ValueError):
            pass
        self._ended.wait(timeout)  # set once session.closed comes, or the helper's output ends
        if self._process is not None:
            try:
                self._process.stdin.close()
            except (BrokenPipeError, OSError, ValueError):
                pass
            if self._ended.is_set():  # its last line sent, nothing left to save: it's ending
                try:
                    self._process.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    self._process.kill()
        return self.closed

    @property
    def app(self) -> bool:
        """Whether the session goes through the open app (its window), rather than the command line's own."""
        return bool(self.hello and self.hello.get('app'))

    # Requests

    def request(self, command: str, **fields) -> dict:
        """A request (docs/SESSIONS.md), its reply once it comes; a failure raised as its `Error`. Fields are given in
        Python's style (min_playing=3) or the protocol's (minPlaying=3)."""
        return self.submit(command, **fields).result()

    def submit(self, command: str, **fields) -> concurrent.futures.Future:
        """A request sent now, its reply to come (a Future: `.result()` waits for it, raising its `Error`)."""
        if self._ended.is_set():
            raise Closed(self.closed or {'code': 'closed', 'error': 'The session has ended'})
        ref = f'p{next(self._refs)}'
        line = {'command': command, 'ref': ref}
        line.update({_camel(key): value for key, value in fields.items() if value is not None})
        future: concurrent.futures.Future = concurrent.futures.Future()
        with self._lock:
            self._pending[ref] = future
        self._send_line(line)
        return future

    def send(self, *commands: str, keep_going: bool = False, wait: float | None = None) -> list:
        """Console commands, as typed at the analyzer's console, in order: each one's reply ({'command', 'reply',
        't0', 't1'; 'value' for a setting read back}). It stops at one the analyzer refuses, raising it (Refused,
        Keypad...); keep_going sends every one, each refusal on its own reply ('code', 'error')."""
        try:
            return self.request('send', lines=list(commands), keepGoing=keep_going or None, wait=wait)['replies']
        except Error as failure:
            if keep_going and failure.reply.get('replies'):
                return failure.reply['replies']
            raise

    def values(self, *settings: str) -> dict:
        """Settings read back (rbw, sweeptime, attenuate...): what each is set to, None for one refused."""
        return {r['command']: r.get('value') for r in self.send(*settings, keep_going=True)}

    def sweeps(self, count: int | None = None, trace: int = 2):
        """Sweeps one after another, each `waitscan 1` then `data trace` (2: the live trace, each sweep's own
        levels), as long as asked (count) or for ever: Sweep(n, t0, t1, levels)."""
        n = 0
        while count is None or n < count:
            waited, data = self.send('waitscan 1', f'data {trace}')
            n += 1
            yield Sweep(n, waited.get('t0'), waited.get('t1'), [float(v) for v in data['reply'].split()])

    def sweep(self, start: int | None = None, stop: int | None = None) -> dict:
        """The span (hertz): the one swept, or with start and stop, set (its 'previousSweep' too)."""
        return self.request('sweep', start=start, stop=stop)

    def screenshot(self, output: str, peaks: bool | None = None, scale: int | None = None,
                   min_height: float | None = None, relative_height: float | None = None,
                   label_overflow: bool | None = None, theme: str | None = None) -> dict:
        """The analyzer's screen as the commands before left it, as a PNG (tinySA Screen's peaks on it unless
        peaks=False; min_height and relative_height as for peaks). Labels that crowd near the top can go above the
        screen, the picture taller for them, unless label_overflow=False. theme='light' gives dark words and traces on
        light grey, 'dark' (the default) the analyzer's own colours on black, and 'window' what the app's own GIFs have
        (Settings › GIFs › Theme). It's the picture's theme, never the window's. The reply's 'theme' says which it is."""
        return self.request('screenshot', output=os.path.abspath(output), peaks=peaks, scale=scale,
                            min_height=min_height, relative_height=relative_height, label_overflow=label_overflow,
                            theme=theme)

    def record(self, output: str, seconds: float, **options) -> dict:
        """A GIF of the next `seconds` (speed=, fps=, min_playing=, peaks=, min_height=, relative_height=, theme='light',
        caption='purpose', start=/stop= for a span of its own, clean_start=True to wait for a quiet spell and clear
        the tinySA's held traces first...): its file, frames, playing time and every peak it held."""
        return self.request('record', output=os.path.abspath(output), seconds=seconds, **options)

    def record_start(self, output: str, id: str | None = None, **options) -> str:
        """A recording begun, until record_stop: its id. Options as record's, its GIF's theme= among them."""
        return self.request('record-start', output=os.path.abspath(output), id=id, **options)['id']

    def record_stop(self, id: str) -> dict:
        """The recording stopped and its GIF made: as record's reply. The commands after it needn't wait: call it
        from another thread, or use record_stop_later."""
        return self.request('record-stop', id=id)

    def record_stop_later(self, id: str) -> concurrent.futures.Future:
        """record_stop, its reply to come (the GIF made beside the work that follows)."""
        return self.submit('record-stop', id=id)

    def capture(self, output: str, seconds: float | None = None, **options) -> dict:
        """A GIF of the seconds the open app keeps (all of them, or the last `seconds`). Options as record's."""
        return self.request('capture', output=os.path.abspath(output), seconds=seconds, **options)

    def peaks(self, seconds: float | None = None, count: int | None = None, min_height: float | None = None,
              relative_height: float | None = None) -> dict:
        """The highest peaks on the screen, held over `seconds` (10 by default). Which peaks count: at least min_height
        dB over the noise floor and the dips beside them, and relative_height percent of the way up to the strong
        peaks (0 for none). Without them, Settings › Peaks' (6 dB and 33% unless changed there)."""
        return self.request('peaks', seconds=seconds, count=count, min_height=min_height,
                            relative_height=relative_height)

    def follow(self, events: bool = False, count: int | None = None, peak_hold: float | None = None,
               seconds: float | None = None, min_height: float | None = None,
               relative_height: float | None = None) -> dict:
        """The peaks followed from now as events: peaks.changed (no 'peaks' in it while the screen's labels are still
        being read: they're unknown until then), or with events=True peak.appeared, peak.rose and peak.left, each with
        its key. With seconds, until they're over: then peaks.ended. min_height and relative_height as for peaks."""
        return self.request('peaks', follow=True, events=events or None, count=count, peakHold=peak_hold,
                            seconds=seconds, min_height=min_height, relative_height=relative_height)

    def unfollow(self) -> dict:
        return self.request('peaks', follow=False)

    def clear_peaks(self, id: str | None = None) -> dict:
        """The session's peaks (its recordings', those it follows) held afresh from now; or one recording's."""
        return self.request('clear-peaks', id=id)

    def picture(self, sweeps: int | None = None, every: float | None = None, live: bool | None = None) -> dict:
        """Pictures while there's no live screen: after every so many sweeps, or seconds; live=False (holding the
        analyzer) turns the live screen off for the hold."""
        return self.request('picture', sweeps=sweeps, every=every, live=live)

    def set_purpose(self, text: str) -> dict:
        """What the session is for now, shown in the window (and in a recording's caption)."""
        return self.request('purpose', purpose=text)

    def mark(self, text: str) -> dict:
        """A note at this moment in the session's recordings running now: listed in each one's record_stop reply
        (`marks`) and in its GIF's comment."""
        return self.request('mark', text=text)

    def on_end(self, commands: list) -> dict:
        """Console commands sent as the session ends, however it ends: its way to put the analyzer back."""
        return self.request('on-end', lines=list(commands))

    def take_hold(self, wait: float | None = None) -> dict:
        """The analyzer held: no other program changes it meanwhile (waiting as long as `wait` for it)."""
        return self.request('hold', hold=True, wait=wait)

    def let_go(self) -> dict:
        """The hold let go of (when the window asks for it: hold.wanted), the session staying on."""
        return self.request('hold', hold=False)

    def escape(self) -> dict:
        """The analyzer back to its main screen: a number keypad, a menu, the SD card's file browser, the keyboard
        for a name or its Version screen closed."""
        return self.request('escape')

    def status(self) -> dict:
        return self.request('status')

    def version(self) -> dict:
        return self.request('version')

    # Events

    def on(self, event: str, handler) -> None:
        """handler(event) for each event of that name ('hold.wanted', 'analyzer.gone'...; '*' for every one), on the
        session's reading thread: keep it short, or hand the work to another thread."""
        self._handlers[event].append(handler)

    def events(self, timeout: float | None = None):
        """The events as they come, until the session ends (or `timeout` seconds pass with none)."""
        while True:
            try:
                event = self._events.get(timeout=timeout)
            except queue.Empty:
                return
            if event is None:
                return
            yield event

    # Underneath

    def _send_line(self, line: dict) -> None:
        with self._lock:
            self._write_line(json.dumps(line) + '\n')

    def _write_to_process(self, text: str) -> None:
        self._process.stdin.write(text)
        self._process.stdin.flush()

    def _read(self, lines) -> None:
        try:
            for raw in lines:
                raw = raw.strip()
                if not raw:
                    continue
                line = json.loads(raw)
                if self.hello is None and self._first.empty() and line.get('type') != 'event':
                    self._first.put(line)
                    continue
                if line.get('type') == 'reply':
                    with self._lock:
                        future = self._pending.pop(line.get('ref'), None)
                    if future is not None:
                        if line.get('ok'):
                            future.set_result(line)
                        else:
                            future.set_exception(error_for(line))
                    continue
                if line.get('event') == 'session.closed':
                    self.closed = line
                for handler in self._handlers.get(line.get('event'), []) + self._handlers.get('*', []):
                    try:
                        handler(line)
                    except Exception:  # a handler's own trouble isn't the session's
                        pass
                self._events.put(line)
        finally:
            self._first.put(None)
            self._ended.set()
            gone = self.closed or {'code': 'closed', 'error': 'The session has ended'}
            with self._lock:
                pending, self._pending = self._pending, {}
            for future in pending.values():
                if not future.done():
                    future.set_exception(Closed(gone))
            self._events.put(None)


class StandIn:
    """Answers a Session in-process as tinySA Screen would with a tinySA Ultra+ on firmware v1.4-333 (its real replies
    to the reads; the settings it takes answered with nothing, as the firmware does; "word?" for a command it doesn't
    know), for a program's tests with neither the app nor an analyzer. GIFs and PNGs are written as tiny files.

    To shape a test:
    - `replies[command] = {...}` answers a request as given (a failure, say);
    - `emit('hold.wanted', by='window')` sends an event;
    - `keypad = True`: a keypad open on the analyzer: the commands its firmware runs in its sweep thread (data, sweep,
      trace, calc, rbw, vbat, menu...) are refused ("keypad active", code 'keypad'), and so are waitscan and wait, which
      wait for a sweep; its shell's own (status, marker, frequencies, version, info...) are answered; escape() closes
      it, and so does `text VALUE`, which sets its value (`typed` lists the values set);
    - `text VALUE` with no keypad open, as the firmware: it sets the last keypad's value all the same, and the next
      keypad opened closes at once, unset (`keypad = True` then leaves it False);
    - `go(reason='usb')` and `come_back()`: the analyzer off USB (requests that need it fail 'unavailable', and
      analyzer.gone / analyzer.back are sent);
    - `peaks = [{'frequency': 915_000_000, 'level': -40.0}, ...]`: the peaks recordings and `peaks` give;
    - `data(trace)` makes a sweep's levels (noise near -80 dBm, a peak at `peak_point`);
    - `sent`: the console commands it was sent, in order;
    - `clean_starts`: the recordings asked to start clean (clean_start=True), each its request; their replies say Trace
      2 was cleared after a quiet spell (none waited for with quiet_for=0 or quiet_wait=0), or with a keypad open why
      it wasn't.

    Its parts named with an underscore are its own and change between versions: a test shouldn't override or call
    them."""

    #: The commands firmware v1.4-333 runs in its sweep thread (CMD_WAIT_MUTEX in its command table). A keypad open on
    #: the analyzer keeps that thread, so the firmware answers each of them "keypad active" at once. Not capture, which
    #: it still runs there.
    SWEEP_THREAD = {
        'data', 'scan', 'scanraw', 'hop', 'channel', 'freq', 'zero', 'sweep', 'pause', 'restart', 'resume', 'recall',
        'trace', 'measure', 'usart', 'usart_cfg', 'ui', 'vbat', 'actual_freq', 'freq_corr', 'attenuate', 'level',
        'sweeptime', 'rbw', 'mode', 'spur', 'avoid', 'lna', 'direct', 'ultra', 'calc', 'menu', 'selftest', 'touchcal',
        'touchtest', 'sd_list', 'sd_read', 'sd_delete', 'fwupdate',
    }
    #: The commands firmware v1.4-333's shell answers itself (no CMD_WAIT_MUTEX in its command table): a keypad open on
    #: the analyzer doesn't stop them, but for waitscan and wait.
    SHELL = {
        'version', 'reset', 'time', 'dac', 'sweep_voltage', 'nf', 'saveconfig', 'clearconfig', 'dump', 'frequencies',
        'gamma', 'abort', 'test', 'wait', 'waitscan', 'repeat', 'status', 'caloutput', 'save', 'trigger', 'marker',
        'line', 'refresh', 'touch', 'release', 'vbat_offset', 'help', 'info', 'color', 'if', 'if1', 'lna2', 'agc',
        'leveloffset', 'levelchange', 'modulation', 'load', 'ext_gain', 'output', 'deviceid', 'correction', 'text',
        'remark', 'usbdisk', 'threads',
    }
    #: Console commands the firmware takes, its command table as v1.4-333 has it (main.c at commit 347a1df): its
    #: shell's own, its sweep thread's, and capture. With values they set, alone most read or act; anything else
    #: answers "word?" (avg and dfu among them: a DFU reset is `reset dfu`).
    KNOWN = SHELL | SWEEP_THREAD | {'capture'}
    #: What a keypad open on the analyzer stops: the sweep thread's commands, and waitscan and wait, which wait for a
    #: sweep that doesn't come while it's open.
    KEYPAD_STOPS = SWEEP_THREAD | {'waitscan', 'wait'}
    #: What a keypad open on the analyzer doesn't stop: the commands the firmware's shell answers itself (status,
    #: marker, frequencies, version, info...).
    UNDER_KEYPAD = KNOWN - KEYPAD_STOPS

    REPLIES = {
        'version': 'tinySA4_v1.4-333-g347a1df\nHW Version:V0.4.6',
        'info': 'tinySA ULTRA+ ZS406\nVersion: tinySA4_v1.4-333-g347a1df',
        'rbw': 'usage: rbw 0.2..850|auto\n300kHz',
        'attenuate': 'usage: attenuate 0..31|auto\n   0',
        'ext_gain': 'usage: ext_gain -100.0..+100.0\n-20.0',
        'sweeptime': 'usage: sweeptime 0.003..60\n 535ms',
        'vbat': '4259 mV',
        'marker': '',
        'trace': '1: dBm 10.000000000 10.000000000 \n2: dBm 10.000000000 10.000000000',
    }

    def __init__(self, start: int = 902_000_000, stop: int = 928_000_000, points: int = 450, sweep_seconds: float = 0,
                 peak_point: int | None = 120):
        self.start, self.stop, self.points = start, stop, points
        self.sweep_seconds = sweep_seconds
        self.peak_point = peak_point
        self.paused = False
        self._keypad = False
        self._remote_text = False  # an earlier `text` with no keypad open: the next keypad's loop ends at once
        self.typed: list[str] = []
        self.gone: str | None = None
        self.peaks: list | None = None
        self.replies: dict[str, dict] = {}
        self.sent: list[str] = []
        self.clean_starts: list[dict] = []
        self.on_end: list[str] = []
        self.recordings: dict[str, dict] = {}
        self._out: queue.Queue = queue.Queue()
        self._seq = 0
        self._session = None
        self._lock = threading.Lock()

    @property
    def keypad(self) -> bool:
        return self._keypad

    @keypad.setter
    def keypad(self, open_: bool) -> None:
        if open_ and self._remote_text:
            self._remote_text = False  # closed at once, as the firmware's keypad loop finds remote_text set
            return
        self._keypad = open_

    def connect(self, session: Session):
        self._session = session
        hello = {'type': 'hello', 'ok': True, 'protocol': 1, 'version': 'stand-in', 'app': False,
                 'session': 'stand-in', 't': round(time.time(), 3)}
        if session.hold_at_start:  # who holds the analyzer as it begins: this session, with its hold
            hello['holder'] = {'name': session.name, 'pid': os.getpid(), 'purpose': session.purpose}
        self._out.put(json.dumps(hello))

        def lines():
            while True:
                line = self._out.get()
                if line is None:
                    return
                yield line
        return self._take, lines()

    def emit(self, event: str, **fields) -> None:
        """An event, as the app would send it (hold.wanted, analyzer.gone...)."""
        with self._lock:
            self._seq += 1
            self._out.put(json.dumps({'type': 'event', 'event': event, 'seq': self._seq, 't': round(time.time(), 3),
                                      **fields}))

    def go(self, reason: str = 'usb', note: str = 'The tinySA was disconnected. Plug it in again, or switch it on.') -> None:
        """The analyzer off USB (or lent, in use...): requests that need it fail 'unavailable' until come_back()."""
        self.gone = note
        self.emit('analyzer.gone', reason=reason, note=note)

    def come_back(self, source: str = 'tinySA ULTRA+ ZS406 · v1.4-333') -> None:
        self.gone = None
        self.emit('analyzer.back', note='The tinySA is back.', source=source,
                  sweep={'start': self.start, 'stop': self.stop, 'points': self.points})

    def data(self, trace: int = 2) -> list:
        """A sweep's levels: noise near -80 dBm, and a peak of -40 dBm at peak_point."""
        levels = [-80.0 + ((i * 7919) % 13) / 4 for i in range(self.points)]
        if self.peak_point is not None and 0 <= self.peak_point < self.points:
            levels[self.peak_point] = -40.0
        return levels

    def _take(self, text: str) -> None:
        request = json.loads(text)
        threading.Thread(target=self._answer, args=(request,), daemon=True).start()

    def _reply(self, request: dict, reply: dict) -> None:
        line = {'type': 'reply', 'ref': request.get('ref'), 't': round(time.time(), 3), **reply}
        self._out.put(json.dumps(line))

    def _answer(self, request: dict) -> None:
        command = request.get('command')
        if command in self.replies:
            self._reply(request, self.replies[command])
            return
        needs = {'send', 'sweep', 'screenshot', 'record', 'record-start', 'peaks', 'trace', 'escape', 'capture'}
        if self.gone and command in needs:
            self._reply(request, {'ok': False, 'code': 'unavailable', 'error': f'No picture from the tinySA. {self.gone}'})
            return
        now = round(time.time(), 3)
        if command == 'end':
            files = [r['file'] for r in self.recordings.values()]
            for recording in list(self.recordings):
                self._stop(recording)
            with self._lock:
                self._seq += 1
                closed = {'type': 'event', 'event': 'session.closed', 'reason': 'ended', 'ref': request.get('ref'),
                          'files': files, 'onEnd': list(self.on_end), 'seq': self._seq, 't': now}
            self._out.put(json.dumps(closed))
            self._out.put(None)
            return
        if command == 'send':
            replies, refusal = [], None
            for line in request.get('lines') or []:
                self.sent.append(line)
                t0 = round(time.time(), 3)
                text = self._console(line)
                one = {'command': line, 'reply': text, 't0': t0, 't1': round(time.time(), 3)}
                if text == 'keypad active':
                    one.update(code='keypad', error=f'A keypad is open on the tinySA, so it refused "{line}".')
                    refusal = refusal or one
                elif text.endswith('?'):
                    one.update(code='refused', error=f'The tinySA doesn\'t know "{line.split()[0]}"')
                    refusal = refusal or one
                elif text.startswith('usage:') and '\n' in text and ' ' not in line:
                    one['value'] = text.split('\n', 1)[1].strip()
                replies.append(one)
                if refusal and not request.get('keepGoing'):
                    break
            reply = {'ok': refusal is None, 'replies': replies}
            if refusal:
                reply.update(code=refusal['code'], error=refusal['error'], command=refusal['command'])
                if refusal['code'] == 'keypad':
                    reply['retry'] = True
            self._reply(request, reply)
        elif command == 'record-start':
            recording = request.get('id') or f'r{len(self.recordings) + 1}'
            clean = self._clean_start(request)
            self.recordings[recording] = {'file': request.get('output'), 't0': now, 'marks': []}
            self._reply(request, {'ok': True, 'id': recording, 'file': request.get('output'), 't0': now, **clean})
        elif command == 'record-stop':
            if request.get('id') not in self.recordings:
                self._reply(request, {'ok': False, 'code': 'usage', 'error': f'No recording with the id {request.get("id")} is running.'})
                return
            self._reply(request, self._stop(request['id']))
        elif command == 'record':
            clean = self._clean_start(request)
            time.sleep(min(float(request.get('seconds') or 0), 30))
            self.recordings['_record'] = {'file': request.get('output'), 't0': now}
            self._reply(request, {**self._stop('_record'), **clean})
        elif command == 'screenshot':
            with open(request['output'], 'wb') as fh:
                fh.write(_png(1, 1, 0, b'\x00\x00'))
            self._reply(request, {'ok': True, 'file': request['output'], 'width': 480, 'height': 320, 't0': now,
                                  't1': now})
        elif command == 'sweep':
            if request.get('start') is not None:
                before = {'start': self.start, 'stop': self.stop, 'points': self.points}
                self.start, self.stop = request['start'], request['stop']
                self._reply(request, {'ok': True, 'sweep': {'start': self.start, 'stop': self.stop,
                                                            'points': self.points}, 'previousSweep': before})
            else:
                self._reply(request, {'ok': True, 'sweep': {'start': self.start, 'stop': self.stop,
                                                            'points': self.points}})
        elif command == 'peaks':
            self._reply(request, {'ok': True, 'peaks': self._peaks(), 'from': 'screen', 'labels': 'read'})
        elif command == 'on-end':
            self.on_end = list(request.get('lines') or [])
            self._reply(request, {'ok': True})
        elif command == 'hold':
            self._reply(request, {'ok': True, 'holding': bool(request.get('hold'))})
        elif command == 'capture':
            self._reply(request, {'ok': False, 'code': 'unavailable',
                                  'error': 'tinySA Screen isn\'t open, and capture saves the seconds its window keeps. Open the app, or use record.'})
        elif command == 'escape':
            self.keypad = False
            self._reply(request, {'ok': True, 'note': 'Back to the main screen'})
        elif command == 'mark':
            if not str(request.get('text') or '').strip():
                self._reply(request, {'ok': False, 'code': 'usage', 'field': 'text', 'error': 'mark needs words, such as "transmitter on".'})
                return
            for made in self.recordings.values():
                made.setdefault('marks', []).append({'t': now, 'text': request['text']})
            self._reply(request, {'ok': True, 'note': f'Marked in {len(self.recordings)} recording(s).'})
        elif command in ('purpose', 'picture', 'clear-peaks', 'status', 'version'):
            reply = {'ok': True}
            if command in ('status', 'version'):
                reply.update(app=False, version='stand-in', protocol=1)
            self._reply(request, reply)
        else:
            self._reply(request, {'ok': False, 'code': 'usage', 'error': f'Unknown command "{command}"'})

    def _peaks(self) -> list:
        if self.peaks is not None:
            return [{'number': i + 1, 'key': i + 1, **peak} for i, peak in enumerate(self.peaks)]
        if self.peak_point is None:
            return []
        step = (self.stop - self.start) / max(self.points - 1, 1)
        return [{'frequency': int(self.start + self.peak_point * step), 'level': -40.0, 'number': 1, 'key': 1}]

    def _console(self, line: str) -> str:
        words = line.split()
        if not words:
            return ''
        if self.keypad and words[0] in self.KEYPAD_STOPS and words[0] not in self.UNDER_KEYPAD:
            return 'keypad active'
        if self.sweep_seconds and words[0] in ('waitscan', 'scan'):
            time.sleep(self.sweep_seconds)
        if words[0] == 'pause':
            self.paused = True
            return ''
        if words[0] == 'resume':
            self.paused = False
            return ''
        if words[0] == 'waitscan':
            self.paused = True
            return ''
        if line == 'menu 1':
            self.paused = not self.paused
            return ''
        if words[0] == 'status':
            return 'Paused' if self.paused else 'Resumed'
        if words[0] == 'text':
            # main.c cmd_text, in the shell's own thread: one value or nothing done.
            if len(words) == 2:
                self.typed.append(words[1])
                if self._keypad:
                    self._keypad = False
                else:
                    self._remote_text = True
            return ''
        if words[0] == 'sweep':
            if len(words) >= 3:
                self.start, self.stop = int(float(words[1])), int(float(words[2]))
                return ''
            return f'{self.start} {self.stop} {self.points}'
        if words[0] == 'frequencies':
            step = (self.stop - self.start) / max(self.points - 1, 1)
            return '\n'.join(str(int(self.start + i * step)) for i in range(self.points))
        if words[0] == 'data':
            return '\n'.join(f'{level:.6e}' for level in self.data(int(words[1]) if len(words) > 1 else 0))
        if line in self.REPLIES:
            return self.REPLIES[line]
        if words[0] in self.KNOWN:
            return ''  # a setting taken, or a command done: the firmware answers with just its prompt
        return f'{words[0]}?'

    def _clean_start(self, request: dict) -> dict:
        """What a recording that starts clean adds to its reply, as tinySA Screen's: Trace 2 cleared after a quiet spell
        (taken as quiet at once; none waited for with quietFor or quietWait 0), or why it wasn't."""
        if not request.get('cleanStart'):
            return {}
        self.clean_starts.append(dict(request))
        if self.keypad:
            return {'notes': ["Didn't clear the tinySA's traces. A keypad or another screen covers the tinySA's graph. "
                              'Close it, then try again.']}
        spell = request.get('quietFor', 2)
        waits = spell > 0 and request.get('quietWait', 60) > 0
        return {'tracesCleared': [2], **({'quiet': True, 'quietWaited': float(spell)} if waits else {})}

    def _stop(self, recording: str) -> dict:
        made = self.recordings.pop(recording)
        with open(made['file'], 'wb') as fh:
            fh.write(b'GIF89a\x01\x00\x01\x00\x00\x00\x00;')
        now = round(time.time(), 3)
        reply = {'ok': True, 'file': made['file'], 't0': made['t0'], 't1': now, 'frames': 1,
                 'seconds': round(now - made['t0'], 2), 'peaks': self._peaks(), 'from': 'screen', 'labels': 'read',
                 'clears': []}
        if recording != '_record':
            reply['id'] = recording
        if made.get('marks'):
            reply['marks'] = made['marks']
        return reply



# The console


def find_tinysa() -> str:
    """The tinySA's serial port, found by its USB name ("tinySA4" for the Ultra models, "tinySA" for the original)."""
    for product in ('tinySA4', 'tinySA'):
        listing = subprocess.run(['ioreg', '-r', '-n', product, '-l', '-w0'], capture_output=True, text=True).stdout
        found = re.search(r'"IOCalloutDevice" = "([^"]+)"', listing)
        if found:
            return found.group(1)
    raise FileNotFoundError('No tinySA on USB: connect it and switch it on')


class Console:
    """The tinySA's USB console for this program alone. Opening waits for the port to be free (tinySA Screen lets go
    within half a second of a borrow), then turns off a live screen a viewer may have left on."""

    def __init__(self, path: str | None = None, wait: float = 10):
        self.path = path or find_tinysa()
        end = time.time() + wait
        while True:
            try:
                self.fd = os.open(self.path, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
                fcntl.ioctl(self.fd, termios.TIOCEXCL)
                break
            except OSError as error:
                if error.errno != errno.EBUSY or time.time() > end:
                    raise
                time.sleep(0.2)
        try:
            tty.setraw(self.fd)
            os.write(self.fd, b'refresh off\r')
            time.sleep(0.2)
            termios.tcflush(self.fd, termios.TCIOFLUSH)
            os.write(self.fd, b'\r')
            self._read(lambda buf: buf.endswith(PROMPT), 2)
        except BaseException:
            os.close(self.fd)  # held for this program alone: never left open
            raise

    def __enter__(self) -> 'Console':
        return self

    def __exit__(self, *_) -> None:
        self.close()

    def close(self) -> None:
        os.close(self.fd)

    def _read(self, done, timeout: float) -> bytes:
        buf = b''
        end = time.time() + timeout
        while not done(buf):
            if time.time() > end:
                raise TimeoutError(f'No complete reply after {timeout} s')
            ready, _, _ = select.select([self.fd], [], [], 0.1)
            if ready:
                buf += os.read(self.fd, 1 << 16)
        return buf

    def cmd(self, line: str, timeout: float = 10) -> str:
        """A command's reply as text, without its echo and the prompt."""
        os.write(self.fd, (line + '\r').encode())
        reply = self._read(lambda buf: buf.endswith(PROMPT), timeout)[: -len(PROMPT)]
        echo = (line + '\r\n').encode()
        return (reply[len(echo) :] if reply.startswith(echo) else reply).decode(errors='replace').strip()

    def resync(self) -> None:
        """After a reply that never came whole: what's pending dropped, and a fresh prompt."""
        termios.tcflush(self.fd, termios.TCIOFLUSH)
        os.write(self.fd, b'\r')
        self._read(lambda buf: buf.endswith(PROMPT), 3)

    def screen_size(self) -> tuple[int, int]:
        """The screen's width and height: 480 x 320 on the Ultra models, 320 x 240 on the original."""
        if not hasattr(self, '_size'):
            self._size = (480, 320) if self.cmd('version').lower().startswith('tinysa4') else (320, 240)
        return self._size

    def capture(self, timeout: float = 10) -> bytes:
        """The screen as `capture rle` sends it (firmware v1.4-252 on: "BM", the size, then a palette and packed rows),
        or the raw screen it sends instead on older firmware (RGB565, high byte first). Read by its length: the
        prompt's bytes can occur inside a picture."""
        width, height = self.screen_size()
        header = struct.pack('<HHHBB', 0x4D42, width, height, 8, 1)
        echo = b'capture rle\r\n'
        os.write(self.fd, b'capture rle\r')

        def size(data: bytes):
            if len(data) < 8:
                return None
            if data[:8] != header:
                return width * height * 2
            at = 10
            if len(data) < at:
                return None
            at += int.from_bytes(data[8:10], 'little')
            for _ in range(height):
                if len(data) < at + 2:
                    return None
                at += 2 + int.from_bytes(data[at : at + 2], 'little')
            return at

        def done(buf: bytes) -> bool:
            n = size(buf[len(echo) :])
            return n is not None and len(buf) >= len(echo) + n + len(PROMPT)

        data = self._read(done, timeout)[len(echo) :]
        return data[: size(data)]

    def screen_png(self, timeout: float = 10) -> bytes:
        """The analyzer's screen as a PNG (`capture`)."""
        width, height = self.screen_size()
        data = self.capture(timeout)
        if data[:8] != struct.pack('<HHHBB', 0x4D42, width, height, 8, 1):
            rows = b''.join(
                b'\x00' + b''.join(_rgb(data[i] << 8 | data[i + 1]) for i in range(2 * y * width, 2 * (y + 1) * width, 2))
                for y in range(height)
            )
            return _png(width, height, 2, rows)
        colors = int.from_bytes(data[8:10], 'little') // 2
        palette = b''.join(_rgb(data[10 + 2 * i] << 8 | data[11 + 2 * i]) for i in range(colors))
        at = 10 + 2 * colors
        rows = bytearray()
        for _ in range(height):
            n = int.from_bytes(data[at : at + 2], 'little')
            rows += b'\x00' + _unpackbits(data[at + 2 : at + 2 + n])
            at += 2 + n
        return _png(width, height, 3, bytes(rows), palette)


def sweep_on(console: Console, timeout: float = 10) -> None:
    """The analyzer sweeping on its own again, every trace as it was. Not `resume`: it recomputes the sweep's
    frequencies, which marks the settings changed, and the next sweep starts every max hold over. The top menu's PAUSE
    (`menu 1`) only switches the sweep on or off, so it is sent when `status` says Paused, and checked. Firmware without
    `status` is left as it is."""
    if console.cmd('status', timeout) != 'Paused':
        return
    console.cmd('menu 1', timeout)
    if console.cmd('status', timeout) != 'Resumed':
        raise RuntimeError("the top menu's PAUSE (menu 1) didn't start the tinySA sweeping")


class LiveScreen:
    """The analyzer's screen as it is drawn, for a picture of every sweep. While it sweeps on its own, its live screen
    (`refresh on`) sends every region it draws as it draws it: a sweep is a burst of them, then nothing while it
    measures the next. `picture()` waits for a burst to end, and `png()` is the screen then (`drawn` says when).

    The regions share the console with the replies to commands, and a command typed while the analyzer draws can land
    inside a region, damaging both, so `cmd()` types one only when it draws nothing: right after `picture()` (a reading
    there cuts the next sweep short) or after another reply. A region that doesn't end as it should is skipped and
    counted (`damaged`): its part of the screen is stale until `reload()`. Opening it starts the analyzer sweeping
    (`sweep_on`), and the analyzer must go on sweeping: paused after a whole sweep it redraws its graph without end, and a
    sweep of a second or more draws its progress bar while it measures, so neither leaves a quiet moment. `stop()` turns
    the live screen off and leaves the analyzer sweeping. Needs firmware with the live screen."""

    HEADERS = (b'fill\r\n', b'bulk\r\n')
    AFTER_REPLY = 0.02  # a reply's last byte, then quiet this soon
    # How far past the screen's bottom a fill can run: the firmware clears a keypad's value line with fills 32 rows
    # tall from 4 rows below the line's top (ui.c draw_numeric_input), sent unclipped. Any other region past an edge is
    # a damaged one.
    FILL_PAST_BOTTOM = 4

    def __init__(self, console: Console, timeout: float = 10):
        self.console = console
        self.width, self.height = console.screen_size()
        self.pixels = bytearray(self.width * self.height * 2)  # RGB565, high byte first, row by row
        self.damaged = 0
        self.drawn = 0.0  # when the screen was last drawn (seconds since 1970)
        self._buf = bytearray()
        self._text = bytearray()
        self._skipping = False
        self._last_byte = time.monotonic()
        self._last_region = 0.0
        self._new = False
        # A burst pauses a few milliseconds between regions; it has ended after three times the longest pause of the
        # last few, 50 to 120 ms.
        self.settle = 0.05
        self._pause = 0.0
        self._pauses: collections.deque = collections.deque(maxlen=16)
        sweep_on(console, timeout)
        self.reload(timeout, on=False)
        self.cmd('refresh on', timeout)

    def reload(self, timeout: float = 10, on: bool = True) -> None:
        """The whole screen again, from a capture (with the live screen off meanwhile)."""
        if on:
            self.stop(timeout)
        data = self.console.capture(timeout)
        if data[:8] == struct.pack('<HHHBB', 0x4D42, self.width, self.height, 8, 1):
            colors = int.from_bytes(data[8:10], 'little') // 2
            palette = [bytes(data[10 + 2 * i : 12 + 2 * i]) for i in range(colors)]
            at = 10 + 2 * colors
            rows = bytearray()
            for _ in range(self.height):
                n = int.from_bytes(data[at : at + 2], 'little')
                rows += b''.join(map(palette.__getitem__, _unpackbits(data[at + 2 : at + 2 + n])))
                at += 2 + n
            data = bytes(rows)
        if len(data) != len(self.pixels):
            raise ValueError(f'a capture of {len(data)} bytes for a {self.width} x {self.height} screen')
        self.pixels[:] = data
        self.drawn = time.time()
        self.damaged = 0
        # The capture cut a sweep short or came between two; the analyzer may redraw its graph once, unseen, then
        # measures: the live screen goes on while it does.
        time.sleep(0.1)
        if on:
            self.cmd('refresh on', timeout)

    def stop(self, timeout: float = 10) -> None:
        """The live screen off, the console as `Console.cmd` expects it; the analyzer goes on sweeping."""
        try:
            self.cmd('refresh off', timeout)
            self._quiet()
        except TimeoutError:  # the reply lost inside a region: off without one, and a fresh prompt
            for _ in range(2):
                os.write(self.console.fd, b'refresh off\r')
                time.sleep(0.3)
                termios.tcflush(self.console.fd, termios.TCIFLUSH)
            self.console.resync()
        self._buf.clear()

    def picture(self, timeout: float = 5, between=None) -> bool:
        """Waits for the analyzer to draw something (a sweep) and then pause: True with the screen up to date, False when
        it drew nothing in `timeout` seconds (paused, say). `between` is called while the analyzer draws nothing
        (`Feeder.pass_taps`, say): when it returns True the analyzer is busy with it, and the wait starts over."""
        end = time.monotonic() + timeout
        self._new = False
        while time.monotonic() < end:
            self._read(min(0.02, max(0.0, end - time.monotonic())))
            if self._new and self._idle():
                self._pauses.append(self._pause)
                self._pause = 0.0
                self.settle = min(0.12, max(0.05, 3 * max(self._pauses)))
                self.drawn = time.time() - (time.monotonic() - self._last_region)
                return True
            if between is not None and not self._new and self._idle() and between():
                end = time.monotonic() + timeout
        return False

    def png(self) -> bytes:
        """The screen as a PNG."""
        if not _RGB565:
            _RGB565.extend(_rgb((v & 0xFF) << 8 | v >> 8) for v in range(1 << 16))
        pixels = memoryview(bytes(self.pixels)).cast('H')  # read little-endian, so _RGB565 swaps the two bytes
        rows = b''.join(
            b'\x00' + b''.join(map(_RGB565.__getitem__, pixels[y * self.width : (y + 1) * self.width]))
            for y in range(self.height)
        )
        return _png(self.width, self.height, 2, rows)

    def cmd(self, line: str, timeout: float = 10) -> str:
        """A command's reply, as `Console.cmd`, typed while the analyzer draws nothing."""
        self._quiet()
        self._text.clear()
        self._skipping = False
        os.write(self.console.fd, (line + '\r').encode())
        end = time.monotonic() + timeout
        while PROMPT not in self._text:
            if time.monotonic() > end:
                raise TimeoutError(f'{line!r}: no reply in {timeout} s')
            self._read(min(0.05, max(0.0, end - time.monotonic())))
        reply, _, rest = bytes(self._text).partition(PROMPT)
        self._text = bytearray(rest)
        echo = (line + '\r\n').encode()
        if reply.startswith(echo):
            reply = reply[len(echo) :]
        return reply.decode(errors='replace').replace('\r', '').strip()

    def _quiet(self, limit: float = 3) -> None:
        end = time.monotonic() + limit
        while not self._idle():
            if time.monotonic() > end:
                raise TimeoutError(f'the tinySA never stopped drawing in {limit} s')
            self._read(max(0.0, max(self._last_region + self.settle, self._last_byte + self.AFTER_REPLY) - time.monotonic()))

    def _idle(self) -> bool:
        """Nothing drawn for `settle`, nothing at all for a moment, and nothing come meanwhile still to be read."""
        now = time.monotonic()
        if now - self._last_region < self.settle or now - self._last_byte < self.AFTER_REPLY:
            return False
        ready, _, _ = select.select([self.console.fd], [], [], 0)
        return not ready

    def _read(self, wait: float) -> None:
        asked = time.monotonic()
        ready, _, _ = select.select([self.console.fd], [], [], wait)
        if not ready:
            return
        try:
            chunk = os.read(self.console.fd, 1 << 16)
        except BlockingIOError:
            return
        if not chunk:
            raise OSError(errno.EIO, 'the tinySA went away')
        self._buf += chunk
        self._last_byte = time.monotonic()
        # A pause between regions is the analyzer's only when this waited for them: bytes already waiting were late
        # because this program was.
        self._parse(waited=self._last_byte - asked > 0.002)

    def _parse(self, waited: bool) -> None:
        buf = self._buf
        first = True
        while buf:
            if buf[:6] in self.HEADERS:
                at = 0
            else:
                found = [i for i in (buf.find(self.HEADERS[0]), buf.find(self.HEADERS[1])) if i >= 0]
                if not found:
                    # Text, but its last bytes may start a region still on its way.
                    keep = next((n for n in range(min(5, len(buf)), 0, -1)
                                 if any(h.startswith(bytes(buf[-n:])) for h in self.HEADERS)), 0)
                    self._take_text(len(buf) - keep)
                    return
                at = min(found)
                if at:
                    self._take_text(at)
                    continue
            if len(buf) < 14:
                return
            x, y, w, h = struct.unpack_from('<hhhh', buf, 6)
            fill = buf[0] == ord('f')
            end = 14 + (2 if fill else w * h * 2)
            past = self.FILL_PAST_BOTTOM if fill and y < self.height else 0
            if x < 0 or y < 0 or w <= 0 or h <= 0 or x + w > self.width or y + h > self.height + past:
                self._skip()
                continue
            h = min(h, self.height - y)  # a fill run past the bottom, clipped as the analyzer's LCD clips it
            if len(buf) < end + len(PROMPT):
                return
            if buf[end : end + len(PROMPT)] != PROMPT:
                self._skip()
                continue
            body = bytes(buf[14:end])
            stride = self.width * 2
            for row in range(h):
                at = (y + row) * stride + 2 * x
                self.pixels[at : at + 2 * w] = body * w if fill else body[2 * w * row : 2 * w * (row + 1)]
            del buf[: end + len(PROMPT)]
            now = time.monotonic()
            if first and waited and now - self._last_region < 0.25:
                self._pause = max(self._pause, now - self._last_region)
            first = False
            self._last_region = now
            self._new = True
            self._skipping = False

    def _take_text(self, end: int) -> None:
        if end <= 0:
            return
        if not self._skipping:
            self._text += self._buf[:end]
        del self._buf[:end]

    def _skip(self) -> None:
        if not self._skipping:
            self.damaged += 1
        self._skipping = True
        del self._buf[:1]


_RGB565: list = []  # each RGB565 pixel, its two bytes read little-endian, as RGB; made when first needed


def _rgb(pixel: int) -> bytes:
    return bytes(((pixel >> 11 & 0x1F) * 255 // 31, (pixel >> 5 & 0x3F) * 255 // 63, (pixel & 0x1F) * 255 // 31))


def _unpackbits(packed: bytes) -> bytes:
    out = bytearray()
    i = 0
    while i < len(packed):
        n = packed[i]
        if n < 128:
            out += packed[i + 1 : i + 2 + n]
            i += 2 + n
        elif n > 128:
            out += packed[i + 1 : i + 2] * (257 - n)
            i += 2
        else:
            i += 1
    return bytes(out)


def _png(width: int, height: int, color_type: int, rows: bytes, palette: bytes = b'') -> bytes:
    def chunk(kind: bytes, body: bytes) -> bytes:
        return struct.pack('>I', len(body)) + kind + body + struct.pack('>I', zlib.crc32(kind + body))

    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, color_type, 0, 0, 0))
    if palette:
        png += chunk(b'PLTE', palette)
    return png + chunk(b'IDAT', zlib.compress(rows, 6)) + chunk(b'IEND', b'')
