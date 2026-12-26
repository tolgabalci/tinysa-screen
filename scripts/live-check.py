"""Checks reads over the live screen with no analyzer and no window: the debug build's command line keeps the session
itself (TINYSA_SCREEN_LIVE_CLI: no app, no window, no Dock icon) and opens the stand-in analyzer
(scripts/standin-analyzer.py) in place of USB (TINYSA_SCREEN_STANDIN_PORT: no other port is looked at). A program's
work goes through the Python client, as it would through the app.

It runs a program's work in two orders, each followed by the live reads. One is a set-up as one job, a hold with the
live screen off, and a long recording with a GIF recording meanwhile. The other comes at each GIF's start: picture
live false, calc 2 off, a sweep the paused way, calc 2 maxh, status and menu 1, picture live true, clear-peaks,
record-start.

It stops at once if the session doesn't connect to the stand-in, and stops reading at the first read that takes
longer than it should (a job over 3 sweeps, or a step between reads over 1.5). It passes if:
- every `data 2` is a whole sweep, and none is cut (the stand-in logs a cut for a read sent while a sweep measures);
- `waitscan 1` + `data 2` reads one sweep after another, the waitscan's t0 and t1 the very sweep's that `data 2` read
  (when it began and ended, as the stand-in logged them), also when the drawing waited for came in too late to send
  with and the read went with the next;
- the shell's commands and the other sweep-thread reads are answered, cutting nothing;
- a pause on the analyzer's own screen is handed over to the paused way in under 8 s, sweeps still whole;
- the session ends with the analyzer sweeping again and the live screen off, and nothing is left running.

    swift build && python3 -I scripts/live-check.py [--reads 60]
"""
from __future__ import annotations

import argparse
import json
import re
import os
import shutil
import signal
import statistics
import subprocess
import sys
import tempfile
import threading
import time

work = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
binary = os.path.join(work, '.build', 'debug', 'tinysa-screen')
sys.path.insert(0, os.path.join(work, 'integrations', 'python'))
import tinysa_screen  # noqa: E402

MEASURE = 0.5
PEAKS = {100: -20.25, 300: -35.5}  # the stand-in's, every sweep
SPAN = (902_000_000, 928_000_000, 450)
problems: list[str] = []
running: list[subprocess.Popen] = []
sessions: list[tinysa_screen.Session] = []


def say(text: str) -> None:
    print(f'{time.strftime("%H:%M:%S")} {text}', flush=True)


def check(what: str, ok: bool, detail: str = '') -> bool:
    say(f'{"ok  " if ok else "FAIL"} {what}{": " + detail if detail and not ok else ""}')
    if not ok:
        problems.append(what)
    return ok


def stop_everything() -> None:
    for s in sessions:
        if s._process is not None and s._process.poll() is None:
            s._process.kill()
    for process in running:
        if process.poll() is None:
            process.kill()
            process.wait()


def fail_now(why: str) -> None:
    """Stops at once: nothing more is run."""
    say(f'FAIL {why}: stopped')
    stop_everything()
    sys.exit(1)


def debug_processes() -> list[str]:
    """Debug builds of tinySA Screen running (this one's or another checkout's), by their program's path: not a
    shell whose command line names one."""
    listed = subprocess.run(['ps', '-axo', 'pid=,args='], capture_output=True, text=True).stdout
    found = []
    for line in listed.splitlines():
        pid, _, args = line.strip().partition(' ')
        program = args.split(' ')[0] if args else ''
        if program.endswith('.build/debug/tinysa-screen') and int(pid) != os.getpid():
            found.append(line.strip())
    return found


class StandIn:
    def __init__(self, folder: str, *extra: str):
        self.port_file = os.path.join(folder, 'port')
        self.log = os.path.join(folder, 'standin.log')
        self.process = subprocess.Popen(
            [sys.executable, '-I', os.path.join(work, 'scripts', 'standin-analyzer.py'), self.port_file, self.log,
             '--measure', str(MEASURE), *extra], stdout=subprocess.DEVNULL, stderr=open(self.log + '.err', 'w'))
        running.append(self.process)
        deadline = time.time() + 10
        while not os.path.exists(self.port_file):
            if self.process.poll() is not None or time.time() > deadline:
                fail_now('the stand-in analyzer did not start: ' + open(self.log + '.err').read()[-300:])
            time.sleep(0.05)
        self.path = open(self.port_file).read().strip()

    def entries(self, since: float = 0) -> list[dict]:
        with open(self.log) as fh:
            return [e for e in map(json.loads, fh) if e['t'] >= since]

    def sweeps(self) -> dict[int, dict]:
        return {e['n']: e for e in self.entries() if e.get('event') == 'sweep'}

    def wait_for(self, what, timeout: float, since: float = 0) -> dict | None:
        deadline = time.time() + timeout
        while time.time() < deadline:
            for entry in self.entries(since):
                if what(entry):
                    return entry
            time.sleep(0.05)
        return None


stalled = False  # the session stopped now and then (--session-stalls): sweeps it misses are unread, and said


def unread_truth(standin: 'StandIn', t0: float, t1: float, edge: float = 0.15) -> tuple[int, int]:
    """The sweeps a GIF from t0 to t1 shows that no `data 2` returned, as the stand-in logged them: drawn with the live
    screen on at its start or end, its drawing over within the GIF. At least and at most: one ending within `edge` of
    either end may be counted either way."""
    log = standin.entries()
    changes = sorted((e['t'], e['command'] == 'refresh on') for e in log
                     if e.get('command') in ('refresh on', 'refresh off'))

    def live(t: float) -> bool:
        on = False
        for when, state in changes:
            if when > t:
                break
            on = state
        return on

    drawn = {e['n']: e['drawn_from'] for e in log if e.get('event') == 'sweep'}
    ended = {e['n']: e['drawn_to'] for e in log if e.get('event') == 'drawn'}
    read = {e['sweep'] for e in log if e.get('command') == 'data 2' and e.get('mode') in ('after-drawing', 'paused')}

    def count(lo: float, hi: float) -> int:
        return sum(1 for n, end in ended.items()
                   if lo < end <= hi and (live(end) or live(drawn.get(n, end))) and n not in read)
    return count(t0 + edge, t1 - edge), count(t0 - edge, t1 + edge)


def check_unread_exact(label: str, standin: 'StandIn', reply: dict) -> None:
    """A GIF's `unread` as the stand-in had it (its peaks from the reads exactly when none): with the session stopped now
    and then (--session-stalls), a sweep drawn while it was stopped, its read not on its way, is unread, and said."""
    unread = reply.get('unread') or 0
    lo, hi = unread_truth(standin, reply.get('t0') or 0, reply.get('t1') or 0)
    check(f'{label}: unread {unread}, as the stand-in had it ({lo} to {hi}), peaks from {reply.get("from")}',
          lo <= unread <= hi and (reply.get('from') == 'data') == (unread == 0),
          json.dumps({k: reply.get(k) for k in ('from', 'unread', 't0', 't1')}))


def unread_sweeps_said(gif: str, wait: float = 3.0) -> list[float] | None:
    """When each sweep a GIF counted unread ended, as the session's notice in the Mac's log says it ("lost.gif: …
    unread (#19 at 1796049322.468, …)"); [] when it counted none; None when no notice came."""
    deadline = time.time() + wait
    while time.time() < deadline:
        shown = subprocess.run(
            ['/usr/bin/log', 'show', '--last', '3m', '--style', 'compact', '--predicate',
             'subsystem == "io.github.tolgabalci.tinysa-screen" AND category == "live console"'],
            capture_output=True, text=True).stdout
        lines = [line for line in shown.splitlines() if f'{gif}: ' in line and 'sweeps read' in line]
        if lines:
            return [float(t) for t in re.findall(r'#\d+ at (\d+\.\d+)', lines[-1])]
        time.sleep(0.5)
    return None


def check_unread_sweeps(label: str, standin: 'StandIn', reply: dict, gif: str, edge: float = 0.15) -> None:
    """Not just how many: the sweeps a GIF counted unread are those the stand-in had unread, each matched by when the
    session says it ended: within its drawing (a drawing still under way as the GIF ended is dated by its start), 0.4 s
    either way (drawings read from a backlog are timed from their bytes; sweeps come 0.75 s apart or more), one at a
    time; one within `edge` of the GIF's start or end may be counted either way."""
    said = unread_sweeps_said(gif)
    if said is None:
        check(f'{label}: the session said which sweeps it counted unread', False, f'no notice for {gif}')
        return
    log = standin.entries()
    t0, t1 = reply.get('t0') or 0, reply.get('t1') or 0
    read = {e['sweep'] for e in log if e.get('command') == 'data 2' and e.get('mode') in ('after-drawing', 'paused')}
    drawn = {e['n']: e['drawn_from'] for e in log if e.get('event') == 'sweep'}
    ended = {e['n']: e['drawn_to'] for e in log if e.get('event') == 'drawn'}
    unread = sorted((drawn.get(n, end), end) for n, end in ended.items() if t0 - edge < end <= t1 + edge and n not in read)
    left = list(said)
    missing = []
    for began, end in unread:
        match = next((t for t in left if began - 0.4 <= t <= end + 0.4), None)
        if match is not None:
            left.remove(match)
        elif t0 + edge < end <= t1 - edge:
            missing.append(end)
    check(f'{label}: the sweeps it counted unread are the stand-in\'s unread ones', not missing and not left,
          f'said {[round(t - t0, 2) for t in said]} s into it, the stand-in\'s {[round(e - t0, 2) for _, e in unread]}')


class SessionStalls:
    """The session's process stopped (SIGSTOP) for each of `seconds` in turn, every `period` seconds, then let go on
    (SIGCONT): a reading thread the Mac doesn't run a while, the stand-in drawing on meanwhile (its --usb-buffer)."""

    def __init__(self, pid: int, seconds: list[float], period: float):
        self.pid, self.seconds, self.period = pid, seconds, period
        self.done: list[float] = []
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._run, daemon=True)
        if seconds:
            self._thread.start()

    def _run(self) -> None:
        k = 0
        while not self._stop.wait(self.period):
            length = self.seconds[k % len(self.seconds)]
            k += 1
            try:
                os.kill(self.pid, signal.SIGSTOP)
                try:
                    time.sleep(length)
                finally:
                    os.kill(self.pid, signal.SIGCONT)
            except ProcessLookupError:
                return
            self.done.append(length)

    def stop(self) -> None:
        self._stop.set()
        if self._thread.is_alive():
            self._thread.join(5)


def open_session(standin: StandIn, home: str, hold: bool = False, **env: str) -> tinysa_screen.Session:
    os.environ.update({'TINYSA_SCREEN_HOME': home, 'TINYSA_SCREEN_STANDIN_PORT': standin.path,
                       'TINYSA_SCREEN_LIVE_CLI': '1', 'TINYSA_SCREEN_CLI': binary, **env})
    for name in ('TINYSA_SCREEN_SESSION', 'TINYSA_SCREEN_BACKGROUND'):
        os.environ.pop(name, None)
    s = tinysa_screen.Session(name='live check', cli=binary, hold=hold)
    sessions.append(s)
    opened = time.time()
    hello = s.open()
    if hello.get('app'):
        fail_now('the session went through an app, not the command line\'s own')
    # Connected to the stand-in within a few seconds, or nothing more is run.
    deadline = time.time() + 8
    while True:
        analyzer = s.status().get('analyzer') or {}
        if analyzer.get('port') == standin.path:
            break
        if time.time() > deadline:
            fail_now(f'the session did not connect to the stand-in ({analyzer or "no analyzer"})')
        time.sleep(0.2)
    if not standin.wait_for(lambda e: e.get('command') == 'refresh on', 5, since=opened):
        fail_now('the session connected, but never turned the live screen on')
    say(f'connected to the stand-in at {standin.path} in {time.time() - opened:.1f} s, the live screen on')
    # No window, no Dock icon: the command line isn't an app the window server knows.
    pid = s._process.pid
    known = subprocess.run(['lsappinfo', 'find', f'pid={pid}'], capture_output=True, text=True).stdout.strip()
    check('the command line has no window and no Dock icon (not an app the window server knows)', not known, known)
    return s


def whole(levels: list[float]) -> bool:
    """A sweep's own levels, not two sweeps' (one level besides the stand-in's peaks)."""
    return len(levels) == 450 and len({v for i, v in enumerate(levels) if i not in PEAKS}) == 1 \
        and all(levels[i] == v for i, v in PEAKS.items())


def longest_equal_run(a: list[float], b: list[float] | None) -> int:
    """The longest run of points two sweeps share, level for level."""
    run = best = 0
    for x, y in zip(a, b or []):
        run = run + 1 if x == y else 0
        best = max(best, run)
    return best


def frequency(point: int) -> int:
    start, stop, points = SPAN
    return start + ((stop - start) * point + (points - 1) // 2) // (points - 1)


def sweep_time(standin: StandIn) -> float:
    """How long the stand-in takes a sweep, as its log says: the median from one drawing to the next."""
    starts = sorted(e['drawn_from'] for e in standin.sweeps().values())[-12:]
    gaps = [b - a for a, b in zip(starts, starts[1:])]
    return statistics.median(gaps) if gaps else MEASURE + 0.25


def read_pairs(s: tinysa_screen.Session, count: int, sweep: float | None = None, label: str = '',
               late: int = 1, standin: 'StandIn | None' = None) -> list[dict]:
    """`waitscan 1` + `data 2` as one job, `count` times, each checked as it comes back: the reading stops at the
    first job over 3 sweeps (`late` drawings later allowed), or step between reads over 1.5 sweeps (`late` too). A
    drawing the stand-in held up meanwhile (`--stall-every`) makes its sweep that much longer: allowed for."""
    reads = []
    for _ in range(count):
        asked = time.time()
        waited, data = s.send('waitscan 1', 'data 2')
        took = time.time() - asked
        levels = [float(v) for v in data['reply'].split()]
        reads.append({'waited': waited, 'data': data, 'levels': levels, 'at': time.time(), 'took': took})
        if sweep is None:
            continue
        step = data['t1'] - reads[-2]['data']['t1'] if len(reads) > 1 else None
        held = 0.0
        if standin is not None and step is not None:
            held = sum(e['seconds'] for e in standin.entries(reads[-2]['data']['t1'] - 0.05)
                       if e.get('event') == 'stall' and e['t'] <= data['t1'])
        if took > 3 * sweep * late + held or (step is not None and step > 1.5 * sweep * late + held):
            check(f'{label}: read {len(reads)} in time', False,
                  f'the job took {took:.2f} s, the step from the read before {step if step is None else round(step, 2)}'
                  f' s, a sweep {sweep:.2f} s: reading stopped')
            break
    return reads


def judge_reads(standin: StandIn, reads: list[dict], since: float, step: set[int], label: str,
                t0_within: float = 0.12, t1_within: float = 0.05) -> None:
    kept = [r for r in reads if whole(r['levels'])]
    check(f'{label}: every data 2 a whole sweep of 450 points', len(kept) == len(reads),
          f'{len(reads) - len(kept)} of {len(reads)} mixed or short')
    # No sweep cut, by a read or by a capture (the one bringing the live screen back included): each goes as a drawing
    # begins and runs between two sweeps.
    cuts = [e for e in standin.entries(since) if e.get('event') == 'cut']
    check(f'{label}: no sweep cut', not cuts, json.dumps(cuts[:3]))
    sweeps = standin.sweeps()
    numbers, timing = [], []
    for r in reads:
        n = -int(round(r['levels'][0])) - 50  # the stand-in's level: -(50 + n % 40)
        logged = [k for k in sweeps if k % 40 == n % 40 and abs(sweeps[k]['drawn_from'] - r['data']['t1']) < 0.3]
        numbers.append(logged[0] if len(logged) == 1 else None)
        if len(logged) == 1:
            sweep = sweeps[logged[0]]
            timing.append((r['waited']['t0'] - sweep['measured_from'], r['waited']['t1'] - sweep['drawn_from'],
                           r['data']['t0'] - r['waited']['t0'], r['data']['t1'] - r['waited']['t1']))
            if abs(timing[-1][0]) > t0_within or abs(timing[-1][1]) > t1_within:
                before = sweeps.get(logged[0] - 1, {})
                say(f'{label}: read {len(numbers)} off: t0 {r["waited"]["t0"]:.3f} t1 {r["waited"]["t1"]:.3f}; sweep '
                    f'{logged[0]} measured from {sweep["measured_from"]:.3f}, drawn from {sweep["drawn_from"]:.3f}; '
                    f'the one before drawn from {before.get("drawn_from", 0):.3f}; the job asked at '
                    f'{r["at"] - r["took"]:.3f}')
    check(f'{label}: each read matched to the sweep it read', None not in numbers, str(numbers[:10]))
    known = [n for n in numbers if n is not None]
    steps = [b - a for a, b in zip(known, known[1:])]
    check(f'{label}: reads one after another, sweeps stepping by {sorted(step)}', all(x in step for x in steps),
          f'steps {steps}')
    same = [t for t in timing if t[2] == 0 and t[3] == 0]
    check(f'{label}: the waitscan\'s t0 and t1 are the data\'s', len(same) == len(timing),
          f'{len(timing) - len(same)} differ')
    start_off = [t[0] for t in timing]
    end_off = [t[1] for t in timing]
    if not timing:
        check(f'{label}: reads matched to the stand-in\'s sweeps, to time them', False, 'none matched')
        return
    check(f'{label}: t0 is when the sweep read began (within {t0_within} s)',
          all(abs(x) < t0_within for x in start_off), f'worst {max(start_off, key=abs):+.3f} s')
    check(f'{label}: t1 is when it ended, its drawing begun (within {t1_within} s)',
          all(abs(x) < t1_within for x in end_off), f'worst {max(end_off, key=abs):+.3f} s')
    if len(reads) > 1:
        gaps = [b['data']['t1'] - a['data']['t1'] for a, b in zip(reads, reads[1:])]
        say(f'{label}: {len(reads)} reads, a read every {statistics.median(gaps):.2f} s (median), '
            f'longest {max(gaps):.2f} s; t0 off by {statistics.median(start_off):+.3f} s, '
            f't1 by {statistics.median(end_off):+.3f} s (medians)')


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument('--reads', type=int, default=60)
    parser.add_argument('--echo', choices=('dropped', 'whole', 'pieces'), default='dropped',
                        help='what the stand-in does with an echo while it draws (dropped: as firmware v1.4-333 does)')
    parser.add_argument('--shred-echo', action='store_true', help='--echo pieces')
    parser.add_argument('--gif-starts', type=int, default=30,
                        help='a recorder\'s GIF start (the quiet bracket) this many times, each with reads')
    parser.add_argument('--rate', type=int, default=600_000, help='bytes a second (a tinySA Ultra\'s USB: about 600 KB)')
    parser.add_argument('--window-work', action='store_true',
                        help='the session does the window\'s own work on each frame (TINYSA_SCREEN_WINDOW_WORK): the '
                             'last minute of frames kept, what covers the graph, the analyzer\'s markers, a peak hold')
    parser.add_argument('--sync-frames', action='store_true',
                        help='frames handled on the thread reading the analyzer, as before the frames queue '
                             '(TINYSA_SCREEN_SYNC_FRAMES): to show what the queue saves under load')
    parser.add_argument('--usb-buffer', type=int, default=0,
                        help='bytes the stand-in\'s "USB driver" keeps while the session doesn\'t read (a Mac\'s kept '
                             '331 KB and more): its sweeps then come back to back')
    parser.add_argument('--session-stalls', default='',
                        help='the session process stopped now and then (SIGSTOP), as a reading thread the Mac doesn\'t '
                             'run, for these seconds in turn (0.15,0.25,0.35), every --stall-period seconds, through the '
                             'reads and GIF starts')
    parser.add_argument('--stall-period', type=float, default=2.0)
    parser.add_argument('--stall-every', type=int, default=0,
                        help='the stand-in holds up every Nth sweep\'s drawing half way, 0.2, 0.3 or 0.45 s in turn (as '
                             'the analyzer waits on USB while the Mac doesn\'t read): each must stay one drawing')
    parser.add_argument('--resume-redraw', default='25000,150000',
                        help='bytes of its waterfall the stand-in redraws as `menu 1` resumes it, in turn (measured: '
                             'over by the time the live screen came on after most GIF starts, the rest of 25 to 36 KB '
                             'streamed after others)')
    parser.add_argument('--binary', help='another debug build of tinysa-screen (an optimized one, say)')
    parser.add_argument('--byte-log', help='the first session logs every byte to this file (TINYSA_SCREEN_BYTE_LOG)')
    parser.add_argument('--no-review-cases', action='store_true', help='leave out the edge cases')
    parser.add_argument('--only-review-cases', action='store_true', help='the edge cases alone')
    parser.add_argument('--review-case', type=int, choices=range(1, 15), help='of the fourteen, this one alone')
    args = parser.parse_args()
    global binary
    if args.binary:
        binary = os.path.abspath(args.binary)
    # Never anything but the debug build with the stand-in's hooks, never beside another debug run.
    built = open(binary, 'rb').read() if os.path.exists(binary) else b''
    for hook in (b'TINYSA_SCREEN_STANDIN_PORT', b'TINYSA_SCREEN_LIVE_CLI', b'TINYSA_SCREEN_STALE_BYTES'):
        if hook not in built:
            sys.exit(f'{binary} is not a debug build with the stand-in\'s hooks (swift build): nothing run')
    if args.byte_log and os.path.exists(args.byte_log):
        os.remove(args.byte_log)
    if debug_processes():
        sys.exit(f'a debug tinysa-screen is running already: nothing run\n' + '\n'.join(debug_processes()))
    folder = tempfile.mkdtemp(prefix='tsa-live-check-')
    try:
        if not args.only_review_cases:
            run(args, folder)
        if not args.no_review_cases:
            review_cases(args, folder)
    finally:
        stop_everything()
    left = debug_processes()
    check('nothing left running', not left, '; '.join(left))
    if not problems:
        shutil.rmtree(folder, ignore_errors=True)
    say('PASS' if not problems else f'FAIL {problems} (logs in {folder})')
    sys.exit(0 if not problems else 1)


def state(s: tinysa_screen.Session) -> dict:
    return {r['command']: r['reply'].strip() for r in s.send('sweep', 'marker', 'status', 'trace', keep_going=True)}


def setup_from(found: dict) -> list[str]:
    """A measuring script's set-up, from what it found: the trace's unit and scale, the span, no marker."""
    first = found['trace'].splitlines()[0].split() if found.get('trace') else []
    if len(first) < 4:
        fail_now(f'the state read came back wrong: {json.dumps(found)}')
    unit, scale = first[1], float(first[3])
    scale = int(scale) if scale == int(scale) else scale
    return [f'trace {unit}', f'trace scale {scale}', f'sweep {found["sweep"]}', 'marker 1 off']


def sweeping_again(s: tinysa_screen.Session, label: str) -> None:
    """As a measuring script and a recorder do after their sweep the paused way: menu 1 on "Paused", then Resumed."""
    if s.send('status')[0]['reply'].strip() == 'Paused':
        s.send('menu 1')
    check(f'{label}: sweeping again after the bracket', s.send('status')[0]['reply'].strip() == 'Resumed')


def run(args, folder: str) -> None:
    # 1. A measuring script's order: a long recording throughout; the state read; the set-up as one job; the quiet
    # bracket (picture live false, the set-up again, a sweep the paused way, menu 1 to sweep again, picture live
    # true); then a GIF recording and the live reads.
    os.makedirs(os.path.join(folder, 'a'))
    a = StandIn(os.path.join(folder, 'a'), '--echo', 'pieces' if args.shred_echo else args.echo,
                '--whole-sweeps', '--rate', str(args.rate), '--resume-redraw', args.resume_redraw,
                '--stall-every', str(args.stall_every), '--usb-buffer', str(args.usb_buffer))
    work = {**({'TINYSA_SCREEN_WINDOW_WORK': '1'} if args.window_work else {}),
            **({'TINYSA_SCREEN_SYNC_FRAMES': '1'} if args.sync_frames else {})}
    s = open_session(a, os.path.join(folder, 'home-a'), hold=True, **work,
                     **({'TINYSA_SCREEN_BYTE_LOG': args.byte_log} if args.byte_log else {}))
    os.environ.pop('TINYSA_SCREEN_BYTE_LOG', None)
    time.sleep(2.5)  # a few sweeps drawn: how long one takes known
    sweep = sweep_time(a)
    stalls = SessionStalls(s._process.pid, [float(x) for x in args.session_stalls.split(',') if x], args.stall_period)
    global stalled
    stalled = bool(stalls.seconds)
    long_gif = os.path.join(folder, 'long.gif')
    long_id = s.record_start(long_gif, id='long', speed=20)
    found = state(s)
    setup = setup_from(found)
    s.send(*setup)
    s.picture(live=False, sweeps=1)
    s.send(*setup)
    bracket = s.send('waitscan 1', 'data 2')
    check('script order: the bracket\'s sweep whole, the paused way', whole([float(v) for v in bracket[1]['reply'].split()]))
    sweeping_again(s, 'script order')
    s.picture(live=True)
    gif = os.path.join(folder, 'reads.gif')
    recording = s.record_start(gif, id='g')  # its frames taken meanwhile, on the session's own thread
    since = time.time()
    # `peaks` asked beside the reads (it doesn't use the console): every sweep read, its peaks from the reads.
    beside: dict = {}

    def ask_peaks():
        time.sleep(3)
        asked = time.time()
        try:
            beside['reply'] = s.peaks(seconds=4)
        except tinysa_screen.Error as failure:
            beside['error'] = str(failure)
        beside['took'] = time.time() - asked

    asker = threading.Thread(target=ask_peaks)
    asker.start()
    # The session stopped now and then (--session-stalls): a read asked while it was stopped goes with the next sweep
    # it can, a sweep later, the one between unread (each GIF's count is checked against the stand-in's).
    reads = read_pairs(s, args.reads, sweep, 'script order', late=2 if stalled else 1, standin=a)
    made = s.record_stop(recording)  # as such a script stops it: right after its reads
    asker.join(30)
    peaks = beside.get('reply') or {}
    listed = sorted((p['frequency'], p['level']) for p in peaks.get('peaks') or [])
    wanted = sorted((frequency(point), level) for point, level in PEAKS.items())
    check('peaks asked beside the reads: from the reads, exact', peaks.get('from') == 'data' and listed == wanted,
          f'{beside.get("error", "")} from {peaks.get("from")}: {listed}')
    check('peaks asked beside the reads: answered in its 4 s and 2 sweeps', beside.get('took', 99) < 4 + 2 * sweep,
          f'{beside.get("took", 99):.1f} s')
    judge_reads(a, reads, since, {1, 2} if stalled else {1}, 'script order')
    with open(gif, 'rb') as fh:
        head = fh.read(6)
    check('a recording meanwhile: its GIF made, a frame a sweep',
          head in (b'GIF89a', b'GIF87a') and made.get('frames', 0) >= args.reads - 3,
          json.dumps({k: made.get(k) for k in ('frames', 'seconds', 'from', 'labels')}))
    listed = sorted((p['frequency'], p['level']) for p in made.get('peaks') or [])
    wanted = sorted((frequency(point), level) for point, level in PEAKS.items())
    check_unread_exact('the recording meanwhile', a, made)
    if not stalled:
        check('its peaks from the reads, exact (from: data), each sweep it shows read',
              made.get('from') == 'data' and listed == wanted and made.get('unread') == 0,
              f'from {made.get("from")}, unread {made.get("unread")}: {listed} against {wanted}')
    if made.get('from') == 'data':
        check('its peaks exact, its resolution a point and a hundredth of a dB', listed == wanted and made.get(
            'resolution') == {'hertz': (SPAN[1] - SPAN[0]) // (SPAN[2] - 1), 'decibels': 0.01},
            f'{listed} against {wanted}, {made.get("resolution")}')
    say(f'recording: {made.get("frames")} frames, {made.get("seconds")} s, peaks from {made.get("from")}: {listed}, '
        f'labels {made.get("labels")}')

    # 1b. A recorder's order at each GIF's start, in the same session: picture live false, calc 2 off, a sweep
    # the paused way, calc 2 maxh, status and menu 1, picture live true, clear-peaks, record-start, the live reads.
    s.picture(live=False)
    s.send('calc 2 off')
    s.send('waitscan 1', 'data 2')
    s.send('calc 2 maxh')
    sweeping_again(s, 'recorder order')
    s.picture(live=True)
    s.clear_peaks()
    second = s.record_start(os.path.join(folder, 'recorder.gif'), id='r')
    since = time.time()
    reads = read_pairs(s, 20, sweep, 'recorder order', late=2 if stalled else 1, standin=a)
    judge_reads(a, reads, since, {1, 2} if stalled else {1}, 'recorder order')
    made = s.record_stop(second)
    check_unread_exact('recorder order', a, made)
    if not stalled:
        check('recorder order: its peaks from the reads, each sweep it shows read', made.get('from') == 'data'
              and made.get('unread') == 0, f'from {made.get("from")}, unread {made.get("unread")}')
    stopped = s.record_stop(long_id)
    check('the long recording through it all saved', bool(stopped.get('file')) and os.path.getsize(stopped['file']) > 0,
          json.dumps({k: stopped.get(k) for k in ('frames', 'seconds', 'from')}))
    check_unread_exact('the long recording', a, stopped)

    # 1c. A recorder's GIF start again and again, as a long run has it, each followed by reads, and a screenshot
    # between reads now and then: the first read after the live screen comes back each time is a new whole sweep,
    # timed as a full one, and repeats no run of 20 points of the sweep before. The live screen comes back at once
    # after `menu 1` or a while after (measured: 0.16 to 0.57 s), so with the stand-in's redraw as it
    # resumes still going (the rest of it streamed first) or over (the first sweep's own drawing first), or later, in the
    # middle of the first sweep's drawing (0.6 s: its start unseen, worked out).
    first_reads = []
    gif_replies = []
    delays = (0, 0.15, 0.3, 0.45, 0.6)
    previous = None
    phase = time.time()
    for start in range(args.gif_starts):
        s.picture(live=False)
        s.send('calc 2 off')
        bracket = s.send('waitscan 1', 'data 2')
        previous = [float(v) for v in bracket[1]['reply'].split()]
        s.send('calc 2 maxh')
        menu_at = time.time()
        if s.send('status')[0]['reply'].strip() == 'Paused':
            menu_at = time.time()
            s.send('menu 1')
        s.send('status')
        time.sleep(delays[(start // 2) % len(delays)])
        s.picture(live=True)
        s.clear_peaks()
        gif = s.record_start(os.path.join(folder, f'start{start}.gif'), id=f's{start}')
        for k in range(3):
            if k == 1 and start % 5 == 4:  # a screenshot between reads: the live screen paused and back
                s.screenshot(os.path.join(folder, f'shot{start}.png'))
                previous_is = 'the read before the screenshot'
            asked = time.time()
            waited, data = s.send('waitscan 1', 'data 2')
            levels = [float(v) for v in data['reply'].split()]
            run = longest_equal_run(levels, previous)
            first = k == 0 or (k == 1 and start % 5 == 4)
            if first:
                first_reads.append({'start': start, 'after': 'the bracket' if k == 0 else 'a screenshot',
                                    'menu_at': menu_at, 'asked': asked,
                                    'sweep': round(data['t1'] - data['t0'], 3), 'run': run,
                                    'whole': whole(levels), 'took': round(time.time() - asked, 3),
                                    't0': data['t0'], 't1': data['t1'], 'level': levels[0]})
            previous = levels
        stopped = s.record_stop(gif)
        gif_replies.append({'start': start, 'from': stopped.get('from'), 'unread': stopped.get('unread'),
                            'shot': start % 5 == 4, 'reply': stopped})
    # Each GIF's peaks from the reads, each sweep it shows read; with a screenshot between its reads, the sweep whose
    # drawing the screenshot's capture went with is unread (the read after it goes a sweep later): the screen's then.
    # A first read asked once the first sweep after `menu 1` was drawn (the bracket, clear-peaks and record-start
    # before it run late on a busy Mac) can't read that sweep: the analyzer measures the next one by then. Its GIF counts
    # that sweep unread, its peaks the screen's, and the read goes with the next sweep.
    sweeps = a.sweeps()
    drawn_ends = {e['n']: e['t'] for e in a.entries(phase) if e.get('event') == 'drawn'}
    resumed_at = [e['t'] for e in a.entries(phase) if e.get('event') == 'sweeping' and e.get('by') == 'menu 1']

    def first_after_menu(r):
        resumed = next((t for t in resumed_at if t >= r['menu_at']), None)
        return None if resumed is None else min(
            (x for x in sweeps.values() if x['measured_from'] >= resumed - 0.005), key=lambda x: x['n'], default=None)

    late = set()
    for r in first_reads:
        first_sweep = first_after_menu(r) if r['after'] == 'the bracket' else None
        if first_sweep and r['asked'] >= drawn_ends.get(first_sweep['n'], float('inf')):
            late.add(r['start'])
    if late:
        say(f'{len(late)} first reads asked after the first sweep was drawn (starts {sorted(late)}): that sweep unread')
    plain = [g for g in gif_replies if not g['shot'] and g['start'] not in late]
    check(f'{len(late)} GIFs whose first read was asked late: the sweep it missed unread, peaks the screen\'s',
          all(g['from'] == 'screen' and g['unread'] == 1 for g in gif_replies if g['start'] in late),
          json.dumps([{k: g[k] for k in ('start', 'from', 'unread')} for g in gif_replies if g['start'] in late]))
    shot = [g for g in gif_replies if g['shot']]
    for g in gif_replies:
        check_unread_exact(f'GIF start {g["start"] + 1}' + (' (a screenshot)' if g['shot'] else ''), a, g['reply'])
    if not stalled:
        check(f'{len(plain)} GIFs without a screenshot: peaks from the reads, no sweep they show unread',
              all(g['from'] == 'data' and g['unread'] == 0 for g in plain),
              json.dumps([{k: g[k] for k in ('start', 'from', 'unread')} for g in plain
                          if g['from'] != 'data' or g['unread'] != 0][:5]))
        check(f'{len(shot)} GIFs with a screenshot: the sweep its capture went with unread, peaks the screen\'s',
              all(g['from'] == 'screen' and g['unread'] == 1 for g in shot),
              json.dumps([{k: g[k] for k in ('start', 'from', 'unread')} for g in shot
                          if g['from'] != 'screen' or g['unread'] != 1][:5]))
    shortest = min(r['sweep'] for r in first_reads)
    longest_run = max(r['run'] for r in first_reads)
    check(f'{len(first_reads)} first reads after the live screen came back: each a full sweep (0.35 s or more)',
          shortest >= 0.35, json.dumps([r for r in first_reads if r['sweep'] < 0.35][:3]))
    check('none repeats a run of 20 points of the sweep before', longest_run < 20,
          json.dumps([r for r in first_reads if r['run'] >= 20][:3]))
    check('every one whole', all(r['whole'] for r in first_reads))
    # Each one timed as the stand-in measured it: t0 its sweep's start, t1 its drawing's.
    offs = []
    for r in first_reads:
        n = -int(round(r['level'])) - 50
        logged = [k for k in sweeps if k % 40 == n % 40 and abs(sweeps[k]['drawn_from'] - r['t1']) < 0.3]
        if len(logged) == 1:
            offs.append((r['t0'] - sweeps[logged[0]]['measured_from'], r['t1'] - sweeps[logged[0]]['drawn_from'], r))
    check(f'{len(offs)} of {len(first_reads)} first reads matched to their sweeps: t0 within 0.12 s, t1 within 0.05 s',
          len(offs) == len(first_reads) and all(abs(a0) < 0.12 and abs(a1) < 0.05 for a0, a1, _ in offs),
          json.dumps([(round(a0, 3), round(a1, 3), r['after']) for a0, a1, r in offs
                      if abs(a0) >= 0.12 or abs(a1) >= 0.05][:5]))
    if offs:
        say(f'first reads\' t0 off by {min(o[0] for o in offs):+.3f} to {max(o[0] for o in offs):+.3f} s, t1 by '
            f'{min(o[1] for o in offs):+.3f} to {max(o[1] for o in offs):+.3f} s')
    # The first read after each GIF start reads the first sweep measured after `menu 1` resumed the analyzer (its max
    # hold set before it): none goes unread, whether the live screen came on during the stand-in's redraw as it resumed
    # (its rest streamed first) or after it (that sweep's own drawing first).
    log = a.entries(phase)
    resumes = [e for e in log if e.get('event') == 'sweeping' and e.get('by') == 'menu 1']
    unread, kinds = [], {'during the redraw': 0, 'during its drawing': 0, 'after it': 0}
    for r in first_reads:
        if r['after'] != 'the bracket' or r['start'] in late:
            continue
        resumed = next((e for e in resumes if e['t'] >= r['menu_at']), None)
        first_sweep = min((x for x in sweeps.values() if resumed and x['measured_from'] >= resumed['t'] - 0.005),
                          key=lambda x: x['n'], default=None)
        if not resumed or not first_sweep:
            unread.append({'start': r['start'], 'why': 'no resume or sweep logged'})
            continue
        tail = any(e.get('event') == 'tail' and resumed['t'] <= e['t'] <= first_sweep['measured_from'] for e in log)
        drawn_end = next((e['t'] for e in log if e.get('event') == 'drawn' and e.get('n') == first_sweep['n']), None)
        midway = any(e.get('event') == 'tail' and first_sweep['drawn_from'] <= e['t'] <= (drawn_end or e['t'])
                     for e in log)
        kinds['during the redraw' if tail else 'during its drawing' if midway else 'after it'] += 1
        n = -int(round(r['level'])) - 50
        if n % 40 != first_sweep['n'] % 40 or abs(r['t1'] - first_sweep['drawn_from']) >= 0.05:
            unread.append({'start': r['start'], 'read': n % 40, 'first sweep': first_sweep['n'],
                           'drawn': round(first_sweep['drawn_from'] - resumed['t'], 3),
                           'read drawn': round(r['t1'] - resumed['t'], 3), 'tail': tail})
    # With the session stopped now and then, a first sweep drawn while it was stopped can't be read: its GIF says so
    # (checked above, against the stand-in); each first read is still a whole sweep, matched and timed.
    check(f'each first read after a GIF start reads the first sweep after menu 1 (the live screen back during the '
          f'redraw as it resumed {kinds["during the redraw"]} times, during that sweep\'s drawing '
          f'{kinds["during its drawing"]}, after it {kinds["after it"]})'
          + (f': {len(unread)} missed while the session was stopped, counted unread' if stalled else ''),
          (stalled or not unread) and kinds['during the redraw'] and kinds['during its drawing'] and kinds['after it'],
          json.dumps(unread[:5]) if unread else json.dumps(kinds))
    # Each capture (the live screen's restart, a screenshot) went as a drawing began, to run after it: none inside a
    # sweep, so no sweep cut (a capture's first points of a sweep would sit in a max hold no read returns).
    entries = a.entries(phase)
    # As each capture came: during a drawing (run after it), the analyzer paused (nothing to cut), or measuring (a cut).
    arrived = [e for e in entries if e.get('command') == 'capture rle'
               and (e.get('mode') in ('drawing', 'paused') or e.get('event') == 'cut')]
    inside = [e for e in arrived if e.get('event') == 'cut']
    check(f'{len(arrived)} captures in the GIF starts and screenshots, none inside a sweep',
          len(arrived) >= args.gif_starts + args.gif_starts // 5 and not inside,
          json.dumps(inside[:3]) if inside else f'{len(arrived)} captures for {args.gif_starts} starts')
    # The holder's own settings, sent the paused way while the analyzer sweeps, start the sweep over as any setting does.
    others = [e for e in entries if e.get('event') == 'cut' and e.get('command') != 'capture rle']
    say(f'the captures came: {sum(e.get("mode") == "drawing" for e in arrived)} during a drawing, '
        f'{sum(e.get("mode") == "paused" for e in arrived)} with the analyzer paused, {len(inside)} inside a sweep; '
        f'the holder\'s own commands broke off {len(others)} ({", ".join(sorted({e["command"] for e in others}))})')
    say(f'{len(first_reads)} first reads (after {args.gif_starts} GIF starts, {args.gif_starts // 5} screenshots): '
        f'their sweeps {shortest:.3f} to {max(r["sweep"] for r in first_reads):.3f} s, the longest equal run '
        f'{longest_run}, the jobs {min(r["took"] for r in first_reads):.2f} to {max(r["took"] for r in first_reads):.2f} s')

    # How far behind the stream the session kept: each read sent as a sweep's drawing began, it came that far into the
    # drawing; and each drawing's time against its bytes' at the rate (a session slow to read holds the analyzer up).
    log = a.entries(phase)
    drawn = {e['n']: e['drawn_to'] for e in log if e.get('event') == 'drawn'}
    began = {e['n']: (e['drawn_from'], e.get('bytes')) for e in log if e.get('event') == 'sweep'}
    stretch = sorted((drawn[n] - began[n][0]) / (began[n][1] / args.rate) for n in began
                     if n in drawn and began[n][1])
    into = sorted(e['t'] - began[e['sweep']][0] for e in log if e.get('command') == 'data 2'
                  and e.get('mode') == 'drawing' and e.get('sweep') in began)
    if stretch and into:
        say(f'the session behind the stream: reads came {statistics.median(into):.3f} s into their drawings (median), '
            f'{into[-1]:.3f} s at most; drawings took {statistics.median(stretch):.2f} times their bytes\' time '
            f'(median), {stretch[-1]:.2f} at most')

    stalls.stop()
    if stalls.done:
        say(f'the session stopped {len(stalls.done)} times ({min(stalls.done):.2f} to {max(stalls.done):.2f} s) through '
            f'the reads and GIF starts')

    # 2. Other jobs over the live screen.
    since = time.time()
    replies = s.send('status', 'frequencies')
    check('the shell\'s commands answered over the live screen', replies[0]['reply'] in ('Resumed', 'Paused')
          and len(replies[1]['reply'].split()) == 450, str([r['reply'][:40] for r in replies]))
    vbat = s.send('vbat')[0]
    check('vbat answered', vbat['reply'].endswith('mV'), vbat['reply'][:40])
    rbw = s.values('rbw')
    check('a setting read back (rbw) has its value', bool(rbw.get('rbw')), str(rbw))
    alone = [float(v) for v in s.send('data 2')[0]['reply'].split()]
    check('data 2 alone: a whole sweep', whole(alone))
    cuts = [e for e in a.entries(since) if e.get('event') == 'cut']
    check('none of them cut a sweep', not cuts, json.dumps(cuts[:3]))

    # 3. PAUSE pressed on the analyzer's own screen in the middle of a job: handed over to the paused way.
    result: dict = {}

    def job():
        try:
            result['reads'] = read_pairs(s, 1)
        except tinysa_screen.Error as failure:
            result['error'] = str(failure)
        result['at'] = time.time()

    worker = threading.Thread(target=job)
    since = time.time()
    worker.start()
    time.sleep(0.2)
    paused = time.time()
    os.kill(a.process.pid, signal.SIGUSR1)
    worker.join(30)
    handed = result.get('at', time.time()) - paused
    levels = result.get('reads', [{}])[0].get('levels', [])
    check('a pause on its screen handed over in under 8 s', 'reads' in result and handed < 8,
          f'{handed:.1f} s {result.get("error", "")}')
    check('the sweep read after the hand-over is whole', whole(levels))
    asked = [e for e in a.entries(since) if e.get('command') == 'status']
    check('the session asked status over the live screen to find it paused', bool(asked))
    after = time.time()
    more = read_pairs(s, 3)
    check('the paused way after: whole sweeps', all(whole(r['levels']) for r in more))
    sent = [e for e in a.entries(after) if e.get('command', '').startswith('waitscan')]
    check('the paused way sends waitscan to the analyzer', len(sent) >= 3, str(len(sent)))
    say(f'hand-over: {handed:.1f} s from the pause to the job\'s reply')

    # 4. The end: sweeping again (menu 1 after status said Paused), the live screen off, the command line gone.
    ended = time.time()
    closed = s.close()
    check('the session ended (session.closed, ended)', bool(closed) and closed.get('reason') == 'ended', str(closed))
    check('the command line exited 0', s._process.wait(10) == 0)
    restarted = a.wait_for(lambda e: e.get('event') == 'sweeping' and e.get('by') == 'menu 1', 5, since=ended)
    check('the analyzer sweeping again at the end (menu 1)', bool(restarted))
    time.sleep(1)
    refreshes = [e['command'] for e in a.entries() if e.get('command', '').startswith('refresh')]
    check('the live screen off at the end', refreshes[-1:] == ['refresh off'], str(refreshes[-3:]))
    if args.byte_log:
        lines = open(args.byte_log).read().splitlines() if os.path.exists(args.byte_log) else []
        ins = [json.loads(line) for line in lines if '"in"' in line]
        outs = [json.loads(line) for line in lines if '"out"' in line]
        sent = ''.join(bytes.fromhex(o['out']).decode(errors='replace') for o in outs)
        check('the byte log written at the session\'s end, both ways',
              len(ins) > 100 and 'data 2' in sent and 'refresh on' in sent,
              f'{len(ins)} reads, {len(outs)} writes')
        say(f'byte log: {len(ins)} reads ({sum(len(i["in"]) // 2 for i in ins)} bytes), {len(outs)} writes')

    # 5. Drawings that come in too late to send with (every other one): each read goes with the next, the waitscan's
    # times following it.
    os.makedirs(os.path.join(folder, 'b'))
    b = StandIn(os.path.join(folder, 'b'), '--stale-every', '2', '--whole-sweeps')  # 150 KB/s: the 800-byte test
    s = open_session(b, os.path.join(folder, 'home-b'), TINYSA_SCREEN_STALE_BYTES='800')
    time.sleep(2.5)
    since = time.time()
    late_gif = s.record_start(os.path.join(folder, 'late.gif'), id='late')
    late = read_pairs(s, max(10, args.reads // 3), sweep_time(b), 'late', late=3)
    made = s.record_stop(late_gif)
    # Reads with every other sweep at best: the GIF's peaks are the screen's, its unread sweeps counted.
    check('late: a recording of it says its sweeps unread, its peaks the screen\'s',
          made.get('from') == 'screen' and (made.get('unread') or 0) >= len(late) // 2,
          f'from {made.get("from")}, unread {made.get("unread")} with {len(late)} reads')
    # Every other drawing comes in too late, so a read goes with the next. With the threshold lowered to 800 bytes, a
    # reader a few hundred bytes behind takes an in-time one for late now and then too: the read goes two later.
    judge_reads(b, late, since, {2, 4}, 'late')
    sweeps = b.sweeps()
    stale_read = [r for r in late if any(sweeps[k]['stale'] for k in sweeps
                                         if abs(sweeps[k]['drawn_from'] - r['data']['t1']) < 0.05)]
    check('late: no read went with a drawing that came in too late', not stale_read, str(len(stale_read)))
    closed = s.close()
    check('late: the session ended', bool(closed) and closed.get('reason') == 'ended', str(closed))


def review_cases(args, folder: str) -> None:
    """Edge cases where earlier builds said what the data didn't bear out, each on a stand-in of its own: a recording's
    `unread` and `from`, and a read's times, against the stand-in's own log.
    1. The measuring time halves mid-run with no program's setting (the person sets a wider RBW at the analyzer): each
       drawing after it was taken for one read back to back, a measuring early, and the new time never learned.
    2. The Mac holds the reading thread up 0.3 s mid-drawing inside a job (TINYSA_SCREEN_HOLD_UP), the rest of the
       drawing kept by its USB driver: a tick closed the drawing first, and the rest began a sweep that isn't one.
    3. A read's reply lost, and one that isn't numbers, each sent again, a recording ending meanwhile: those sweeps
       were counted as read, their levels never reaching the recording.
    4. A keypad over the graph as the live screen starts (at connect, and at a restart after a hold), then the session
       stopped 1.4 s three times, two drawings coming back to back: the graph's left edge was lost, so the second
       drawing's first cell didn't begin a sweep, and two sweeps counted as one.
    5. A recording started while a sweep is drawn, a session reading every sweep: that sweep was counted read but its
       levels dropped, so a peak only it had was missing from a list `from: "data"` that said nothing was.
    6. As 5, the drawing held up half way, the recording begun during the pause: the sweep's end was taken as the pause
       closed the drawing, before the recording began, and its levels dropped: `unread: 1` for a sweep read.
    7. The session stopped while it reads every sweep, its USB driver handing on what it kept slowly: the session took
       the first drawing kept for one still under way and sent the read armed for it, which reached the analyzer in
       the next sweep: measured, it cut that sweep (mixed levels given as a sweep's); drawn, it read it, and the
       session gave those levels the sweep before's number and times.
    8. As 7's drawn case, the reading thread held up between deciding to send a read and writing it
       (TINYSA_SCREEN_LATE_SEND): the read's reply comes after the next sweep's drawing, and is that sweep's.
    9. A capture asked while the screen as last seen draws no sweeps (a keypad's, the file browser's) and one sent with
       a drawing is on its way (armed as the live screen came back on after the capture before): it was taken back and
       another sent, the two replies garbled each other, and the session started over ("The tinySA didn't answer.").
    10. The analyzer's Version screen (CONFIG › VERSION), as a forum report of 1.6.4 on firmware v1.4-345 had it: its
       screen cleared, its sweep stopped until a touch, a command the sweep runs held 20 s by its shell and given up
       with "Command timeout". 1.6.4 took the screen for the graph, sent its set-up read into it, took the missing
       answer for the analyzer gone, and couldn't connect again while the shell held the command ("The tinySA doesn't
       answer over USB. Switch it off and on").
    11. A keypad that opens while a program waits for a sweep (`waitscan 1`, then `data 2`), the copy still showing the
       graph (the stand-in draws no keypad over the live screen): no sweep came, so the session sent the waitscan the
       paused way, which the firmware runs in its shell's own thread with no keypad check. The shell then read nothing
       until a touch on the tinySA closed the keypad (a bench run of build 388 on v1.4-345: trace exited with
       "The tinySA didn't answer.", and the console stayed deaf). `wait` alone does the same.
    12. A program's `touch` with no `release` after it in the same request, as a bench run of build 394 had it: its
       release, sent on its own, was refused while another program held the tinySA, so the touch stayed down, and
       with it the tinySA's sweep (the firmware's touch_wait_release runs none of the sweep thread's commands) until a
       release came two minutes later.
    13. A value typed on the Mac for the tinySA's number keypad, the window's way (TINYSA_SCREEN_TYPE_ON_KEYPAD): sent
       with no keypad open it must never reach the firmware, which would set the last keypad's value and close the next
       keypad at once; with the keypad open (FREQUENCY › CENTER drawn over the live screen), `text 915M` once, which
       sets it and closes the keypad, and sweeps drawn again. A program's own `text` under the keypad goes as sent.
       Then Escape on the keypad: one touch on its erase key. And a keypad a form opened (the generator's, such as
       LOW OUTPUT's LEVEL, which a receive-only test shouldn't open): the value sent once, the form drawn again, and
       nothing more sent into it. And values finished with a click on a unit key, keys clicked and typed in one value,
       clicks that do nothing, the tinySA's own ×1 and erase key, Return pressed right after M, and a key touched on
       the tinySA's own screen under a value typed: each sets what it should, once, with the touches it should. And a
       value typed after clicks, the reading thread held up after each release (TINYSA_SCREEN_LATE_RELEASE, debug
       builds): nothing typed into the keypad M closed.
    14. Recordings that start clean on a band whose bursts Trace 2 holds in Max Decay long after they're over: each
       waits for a quiet spell on the live trace, clears the held traces with Trace 2's own `calc` once, and its first
       frame shows nothing held from before, as one begun without it does. Asked during the bursts, it waits them out;
       with a short wait and signals all along, it starts anyway and says so; Trace 2 in Max Hold stays in Max Hold.
       Beside others, through the app's request handling (debug-host): the person keeping the tinySA, or another
       program taking the hold, while one waits for its quiet spell gets nothing cleared; Control-C while one waits
       ends it there, with no GIF; a paused tinySA isn't waited on."""
    rate = str(args.rate)
    holds_up = b'TINYSA_SCREEN_HOLD_UP' in open(binary, 'rb').read()
    # A session takes what `open_session` set in this process's environment: none of the phases' before these.
    for name in ('TINYSA_SCREEN_STALE_BYTES', 'TINYSA_SCREEN_HOLD_UP', 'TINYSA_SCREEN_WINDOW_WORK',
                 'TINYSA_SCREEN_SYNC_FRAMES', 'TINYSA_SCREEN_BYTE_LOG', 'TINYSA_SCREEN_LATE_SEND',
                 'TINYSA_SCREEN_TYPE_ON_KEYPAD'):
        os.environ.pop(name, None)

    def wanted(n: int) -> bool:
        return args.review_case in (None, n)

    # 1. The measuring halves mid-run.
    if wanted(1):
        case_1(args, folder, rate)
    if wanted(2):
        case_2(args, folder, rate, holds_up)
    if wanted(3):
        case_3(args, folder, rate)
    if wanted(4):
        case_4(args, folder, rate)
    if wanted(5):
        case_5(args, folder, rate)
    if wanted(6):
        case_6(args, folder, rate)
    if wanted(7):
        case_7(args, folder, rate)
    if wanted(8):
        case_8(args, folder, rate)
    if wanted(9):
        case_9(args, folder, rate)
    if wanted(10):
        case_10(args, folder, rate, keeps_graph=False)
        case_10(args, folder, rate, keeps_graph=True)
    if wanted(11):
        case_11(args, folder, rate)
    if wanted(12):
        case_12(args, folder, rate)
    if wanted(13):
        case_13(args, folder, rate)
        case_13_form(args, folder, rate)
        case_13_clicks(args, folder, rate)
        case_13_reread(args, folder, rate)
        case_13_span(args, folder, rate)
        if b'TINYSA_SCREEN_LATE_RELEASE' in open(binary, 'rb').read():
            case_13_late(args, folder, rate)
        else:
            say('case 13, a value typed after a release held up: skipped, no TINYSA_SCREEN_LATE_RELEASE in this build')
    if wanted(14):
        case_14(args, folder, rate)
        case_14_beside(args, folder, rate)


def case_9(args, folder: str, rate: str) -> None:
    """A capture asked on a screen that draws no sweeps while one sent with a drawing is on its way: its screen sent
    over a second (--slow-capture), the second capture asked the moment the stand-in has the first."""
    os.makedirs(os.path.join(folder, 'r9'))
    # The file browser's screen while the "keypad" is open: its buttons read as a grid from x = 0, as on a tinySA.
    r9 = StandIn(os.path.join(folder, 'r9'), '--whole-sweeps', '--rate', rate, '--keypad', '--keypad-stops-sweeps',
                 '--keypad-screen', 'screen-browser.rgb565.deflate', '--slow-capture', '1.0')
    s = open_session(r9, os.path.join(folder, 'home-r9'))
    # The keypad's screen pictured: as last seen, the session's screen draws no sweeps from now on. The live screen
    # comes back on a moment after, a capture armed to go with its next drawing: none comes while the keypad is open.
    try:
        s.screenshot(os.path.join(folder, 'r9-keypad.png'), peaks=False)
    except Exception as error:
        check('case 9: the keypad pictured', False, str(error))
        s.close()
        return
    pictured = time.time()
    if not check('case 9: the live screen on again after the picture',
                 r9.wait_for(lambda e: e.get('command') == 'refresh on', 5, since=pictured) is not None):
        s.close()
        return
    # The keypad closed (as by Escape's touch): sweeps drawn again, the armed capture sent with the first of them.
    os.kill(r9.process.pid, signal.SIGUSR2)
    sent = r9.wait_for(lambda e: e.get('command') == 'capture rle' and e.get('mode') == 'drawing', 10, since=pictured)
    if not check('case 9: a capture sent with a drawing as the live screen came back on', sent is not None):
        s.close()
        return
    asked = time.time()
    try:
        reply = s.screenshot(os.path.join(folder, 'r9-after.png'), peaks=False)
        answered, detail = bool(reply.get('file') or reply.get('bytes')), json.dumps(reply)[:200]
    except Exception as error:
        answered, detail = False, str(error)
    took = time.time() - asked
    came = r9.wait_for(lambda e: e.get('event') == 'capture sent', 3, since=sent['t'])
    check('case 9, a capture asked while one sent with a drawing is on its way: answered', answered, detail)
    check('case 9: asked while the first was on its way', came is not None and asked < came['t'],
          f'asked {asked:.2f}, the first sent {came["t"] if came else None}')
    # The session kept the analyzer: answered in time, and still on the stand-in with nothing to say.
    status = s.status()
    kept = (status.get('analyzer') or {}).get('port') == r9.path and 'disconnected' not in str(status.get('note'))
    check('case 9: the session kept the analyzer', answered and took < 4 and kept,
          f'{took:.1f} s, {json.dumps(status)[:200]}')
    s.close()


def case_11(args, folder: str, rate: str) -> None:
    """A keypad that opens while a program waits for a sweep, the copy still showing the graph: the waitscan and a
    `wait` alone are refused with keypad, never sent where the firmware's shell would wait for the keypad to close, and
    the console answers all along."""
    label = 'case 11, a keypad the copy doesn\'t show'
    os.makedirs(os.path.join(folder, 'r11'))
    r = StandIn(os.path.join(folder, 'r11'), '--whole-sweeps', '--rate', rate, '--keypad-stops-sweeps')
    s = open_session(r, os.path.join(folder, 'home-r11'))
    time.sleep(2.0)  # a few sweeps drawn
    try:
        levels = s.send('waitscan 1', 'data 2')[-1].get('values') or []
        check(f'{label}: a sweep read before it opens', len(levels) == SPAN[2], f'{len(levels)} levels')
    except tinysa_screen.Error as error:
        check(f'{label}: a sweep read before it opens', False, f'{type(error).__name__}: {error}')
    opened = time.time()
    os.kill(r.process.pid, signal.SIGUSR2)  # the keypad, as a touch on FREQUENCY › START opens it

    def asked(lines: tuple[str, ...]) -> tuple[str, float]:
        t0 = time.time()
        try:
            s.send(*lines)
            return 'answered', time.time() - t0
        except tinysa_screen.Error as error:
            return f'{type(error).__name__}: {error}', time.time() - t0

    for lines in (('waitscan 1', 'data 2'), ('wait',)):
        outcome, took = asked(lines)
        check(f'{label}: {" then ".join(lines)} refused with keypad', outcome.startswith('Keypad'),
              f'{outcome} after {took:.1f} s')
    held = [e for e in r.entries(opened) if e.get('event') == 'shell waits for a sweep under a keypad']
    check(f'{label}: no wait for a sweep sent under the keypad', not held, json.dumps(held)[:200])
    try:
        check(f'{label}: the console answers under the keypad', s.send('status')[0].get('reply') == 'Resumed')
    except tinysa_screen.Error as error:
        check(f'{label}: the console answers under the keypad', False, f'{type(error).__name__}: {error}')
    status = s.status()
    connects = [e for e in r.entries(opened) if e.get('command') == 'version']
    check(f'{label}: the session kept the analyzer',
          (status.get('analyzer') or {}).get('port') == r.path and not status.get('note') and not connects,
          f'{len(connects)} connections since; {json.dumps(status)[:200]}')
    closing = time.time()
    os.kill(r.process.pid, signal.SIGUSR2)  # closed on the analyzer
    check(f'{label}: sweeping again once it\'s closed',
          r.wait_for(lambda e: e.get('event') == 'sweep', 5, since=closing) is not None)
    time.sleep(1.5)
    try:
        levels = s.send('waitscan 1', 'data 2')[-1].get('values') or []
        check(f'{label}: a whole sweep read once it\'s closed', len(levels) == SPAN[2] and whole(levels),
              f'{len(levels)} levels')
    except tinysa_screen.Error as error:
        check(f'{label}: a whole sweep read once it\'s closed', False, f'{type(error).__name__}: {error}')
    s.close()


def case_12(args, folder: str, rate: str) -> None:
    """A program's touch left down by its request, its release never sent: let go as the request ends, held long
    enough to be seen (a tap), and the tinySA sweeps on. A touch and its release in one request: spaced so the touch is
    seen, the release the program's own."""
    label = 'case 12, a touch left down'
    os.makedirs(os.path.join(folder, 'r12'))
    r = StandIn(os.path.join(folder, 'r12'), '--whole-sweeps', '--rate', rate)
    s = open_session(r, os.path.join(folder, 'home-r12'))
    time.sleep(2.0)  # a few sweeps drawn
    sent = time.time()
    try:
        s.send('touch 200 150')
        check(f'{label}: the request answered', True)
    except tinysa_screen.Error as error:
        check(f'{label}: the request answered', False, f'{type(error).__name__}: {error}')
    seen = r.wait_for(lambda e: e.get('event') == 'touch seen', 3, since=sent)
    gone = r.wait_for(lambda e: e.get('event') == 'touch let go', 3, since=sent)
    check(f'{label}: seen, and let go as its request ended', seen is not None and gone is not None
          and gone.get('held', 0) >= 0.3, json.dumps(gone or seen))
    try:
        levels = s.send('waitscan 1', 'data 2')[-1].get('values') or []
        check(f'{label}: a whole sweep read after it', len(levels) == SPAN[2] and whole(levels), f'{len(levels)} levels')
    except tinysa_screen.Error as error:
        check(f'{label}: a whole sweep read after it', False, f'{type(error).__name__}: {error}')
    held = [e for e in r.entries(sent) if e.get('mode') == 'held by a touch' or e.get('event') == 'command timeout']
    check(f'{label}: nothing held by the touch', not held, json.dumps(held)[:200])
    both = time.time()
    try:
        s.send('touch 200 150', 'release 200 150')
        check(f'{label}, with its release: answered', True)
    except tinysa_screen.Error as error:
        check(f'{label}, with its release: answered', False, f'{type(error).__name__}: {error}')
    time.sleep(1.0)
    events = r.entries(both)
    taps = [e.get('event') for e in events if e.get('event', '').startswith('touch') or e.get('event') == 'release typed']
    releases = [e for e in events if e.get('event') == 'release typed']
    gone = [e for e in events if e.get('event') == 'touch let go']
    check(f'{label}, with its release: seen, held long enough, released once',
          'touch seen' in taps and 'touch lost' not in taps and len(releases) == 1 and len(gone) == 1
          and gone[0].get('held', 0) >= 0.3, json.dumps(taps) + ' ' + json.dumps(gone))
    s.close()


def case_13(args, folder: str, rate: str) -> None:
    """A value typed for the number keypad through the session's own path, as the window sends it: never with no keypad
    on the screen, once with it, the keypad closed by it and sweeps drawn again; then Escape cancels a keypad with one
    touch on its erase key."""
    label = 'case 13, a value typed for the keypad'
    os.makedirs(os.path.join(folder, 'r13'))
    r = StandIn(os.path.join(folder, 'r13'), '--whole-sweeps', '--rate', rate, '--number-keypad')
    s = open_session(r, os.path.join(folder, 'home-r13'), TINYSA_SCREEN_TYPE_ON_KEYPAD='915M>')
    os.environ.pop('TINYSA_SCREEN_TYPE_ON_KEYPAD', None)  # this case's alone
    time.sleep(2.0)  # sweeps drawn, the value tried with no keypad open

    def texts(since: float = 0) -> list[dict]:
        return [e for e in r.entries(since) if str(e.get('command', '')).startswith('text')]

    check(f'{label}: nothing typed with no keypad open', not texts(), json.dumps(texts())[:200])
    opened = time.time()
    os.kill(r.process.pid, signal.SIGUSR2)  # the keypad, as a touch on FREQUENCY › CENTER opens it
    drawn = r.wait_for(lambda e: e.get('event') == 'number keypad open', 5, since=opened)
    check(f'{label}: the keypad drawn over the live screen', drawn is not None and drawn.get('stream') is True,
          json.dumps(drawn))
    set_to = r.wait_for(lambda e: e.get('event') == 'keypad set', 8, since=opened)
    sent = texts(opened)
    check(f'{label}: 915M typed once, in the shell\'s thread, the keypad open',
          set_to is not None and set_to.get('value') == '915M' and [e['command'] for e in sent] == ['text 915M']
          and sent[0].get('thread') == 'shell', json.dumps(sent)[:200])
    closed = r.wait_for(lambda e: e.get('event') == 'number keypad closed', 5, since=opened)
    check(f'{label}: the keypad closed by it', closed is not None)
    swept = r.wait_for(lambda e: e.get('event') == 'sweep', 5, since=closed['t'] if closed else opened)
    check(f'{label}: sweeping again', swept is not None)
    stale = [e for e in r.entries(opened) if e.get('event') in ('text with no keypad', 'keypad closed at once')]
    check(f'{label}: no text with no keypad open, none left set', not stale and not texts()[len(sent):],
          json.dumps(stale)[:200])
    time.sleep(1.5)
    try:
        levels = s.send('waitscan 1', 'data 2')[-1].get('values') or []
        check(f'{label}: a whole sweep read after it', len(levels) == SPAN[2] and whole(levels),
              f'{len(levels)} levels')
    except tinysa_screen.Error as error:
        check(f'{label}: a whole sweep read after it', False, f'{type(error).__name__}: {error}')
    # A program's own `text` under the keypad, opened again (the hook types on the first only): passed on as sent.
    third = time.time()
    os.kill(r.process.pid, signal.SIGUSR2)
    if r.wait_for(lambda e: e.get('event') == 'number keypad open', 5, since=third) is None:
        check(f'{label}: the keypad open again', False)
        s.close()
        return
    time.sleep(1.0)  # drawn, and in the session's copy
    try:
        reply = s.send('text 2.4G')[0]
        answered = 'code' not in reply
    except tinysa_screen.Error as error:
        answered, reply = False, {'error': f'{type(error).__name__}: {error}'}
    set_to = r.wait_for(lambda e: e.get('event') == 'keypad set', 5, since=third)
    check(f'{label}: a program\'s `text 2.4G` under the keypad answered, and sets it',
          answered and set_to is not None and set_to.get('value') == '2.4G', json.dumps(reply)[:200])
    closed = r.wait_for(lambda e: e.get('event') == 'number keypad closed', 5, since=third)
    check(f'{label}: the keypad closed by the program\'s', closed is not None)
    time.sleep(1.0)
    # Escape on the keypad, opened again: its erase key touched once.
    again = time.time()
    os.kill(r.process.pid, signal.SIGUSR2)
    if r.wait_for(lambda e: e.get('event') == 'number keypad open', 5, since=again) is None:
        check(f'{label}: the keypad open again', False)
        s.close()
        return
    time.sleep(1.0)  # drawn, and in the session's copy
    try:
        note = s.escape().get('note') or ''
    except tinysa_screen.Error as error:
        note = f'{type(error).__name__}: {error}'
    cancelled = r.wait_for(lambda e: e.get('event') == 'keypad cancelled', 3, since=again)
    touches = [e for e in r.entries(again) if e.get('event') == 'touch typed']
    check(f'{label}: Escape cancels the keypad with one touch on its erase key',
          cancelled is not None and len(touches) == 1 and not texts(again), f'{note}; {json.dumps(touches)[:200]}')
    status = s.status()
    connects = [e for e in r.entries(opened) if e.get('command') == 'version']
    check(f'{label}: the session kept the analyzer',
          (status.get('analyzer') or {}).get('port') == r.path and not status.get('note') and not connects,
          f'{len(connects)} connections since; {json.dumps(status)[:200]}')
    s.close()


def case_13_form(args, folder: str, rate: str) -> None:
    """A value typed for a number keypad a form opened, the window's way: sent once, the keypad closed and the form
    drawn again in its place (the firmware's ui_mode_menu after a form's keypad), and nothing more sent into the form,
    neither the value again, nor a touch, nor a menu."""
    label = 'case 13, a value typed for a form\'s keypad'
    os.makedirs(os.path.join(folder, 'r13f'))
    r = StandIn(os.path.join(folder, 'r13f'), '--whole-sweeps', '--rate', rate, '--keypad-in-form')
    s = open_session(r, os.path.join(folder, 'home-r13f'), TINYSA_SCREEN_TYPE_ON_KEYPAD='433.92M>')
    os.environ.pop('TINYSA_SCREEN_TYPE_ON_KEYPAD', None)
    time.sleep(2.0)
    opened = time.time()
    os.kill(r.process.pid, signal.SIGUSR2)  # the keypad, as a touch on the form's LEVEL opens it
    if r.wait_for(lambda e: e.get('event') == 'number keypad open', 5, since=opened) is None:
        check(f'{label}: the keypad open', False)
        s.close()
        return
    set_to = r.wait_for(lambda e: e.get('event') == 'keypad set', 8, since=opened)
    sent = [e for e in r.entries(opened) if str(e.get('command', '')).startswith('text')]
    check(f'{label}: 433.92M typed once, in the shell\'s thread',
          set_to is not None and set_to.get('value') == '433.92M' and [e['command'] for e in sent] == ['text 433.92M']
          and sent[0].get('thread') == 'shell', json.dumps(sent)[:200])
    closed = r.wait_for(lambda e: e.get('event') == 'number keypad closed', 5, since=opened)
    check(f'{label}: the keypad closed, the form drawn again', closed is not None and closed.get('to') == 'form',
          json.dumps(closed))
    time.sleep(3.0)  # the form in the session's copy a while, no sweep drawn under it
    after = [e for e in r.entries(closed['t'] if closed else opened)
             if str(e.get('command', '')).split(' ')[0] in ('text', 'touch', 'release', 'menu')
             or e.get('event') in ('touch typed', 'text with no keypad')]
    check(f'{label}: nothing more sent into the form', not after, json.dumps(after)[:200])
    status = s.status()
    connects = [e for e in r.entries(opened) if e.get('command') == 'version']
    check(f'{label}: the session kept the analyzer',
          (status.get('analyzer') or {}).get('port') == r.path and not status.get('note') and not connects,
          f'{len(connects)} connections since; {json.dumps(status)[:200]}')
    s.close()


def case_13_clicks(args, folder: str, rate: str) -> None:
    """Keys clicked on the number keypad's picture and typed, the window's way (TINYSA_SCREEN_TYPE_ON_KEYPAD, a script
    a keypad): each keypad opened in turn, and what reached the stand-in checked. A unit key clicked after typing sets
    the value typed with its unit, by `text`, with no touch; digits clicked after typing edit it; digits clicked first
    go as touches and typing goes on from them; a click on the value line does nothing; a double click on M sets once;
    ×1 and ⌫ with nothing typed are the tinySA's own touch; Return pressed right after M, clicked with nothing typed,
    sends nothing more; and a key touched on the tinySA's own screen under a value typed drops it, Return then setting
    what the tinySA shows."""
    label = 'case 13, clicks and keys'
    cases = [
        ('52[M]', 'typed, then M clicked', {'set': '52M', 'by': 'text', 'touches': 0}),
        ('52k[x1]', 'typed with k, then ×1 clicked', {'set': '52', 'by': 'text', 'touches': 0}),
        ('9[1][.][5][<]5>', 'typed and clicked in one value', {'set': '91.5', 'by': 'text', 'touches': 0}),
        ('[4][5]6>', 'clicked, then typed at once', {'set': '456', 'by': 'text', 'touches': 2}),
        ('[4]~6>', 'clicked, then typed once shown', {'set': '46', 'by': 'text', 'touches': 1}),
        ('52[line][M]', 'the value line clicked', {'set': '52M', 'by': 'text', 'touches': 0}),
        ('52[M][M]', 'M double-clicked', {'set': '52M', 'by': 'text', 'touches': 0}),
        ('[x1]', '×1 with nothing typed', {'set': '', 'by': 'key', 'touches': 1}),
        ('[9][1][5][M]>', 'clicked with M, then Return at once', {'set': '915M', 'by': 'key', 'touches': 4}),
        ('<', '⌫ with nothing typed', {'cancelled': True, 'touches': 1}),
        # Each erase key's touch draws its key in focus before it acts: the next touch waits for the line to change,
        # not the key (bench, 2026-12-15: four erase taps for three ⌫, the last on the graph).
        ('[4][5]~<<<', 'clicked, then ⌫ three times', {'cancelled': True, 'touches': 5}),
        ('8____>', 'typed, then 7 touched on the tinySA itself', {'set': '7', 'by': 'text', 'touches': 0,
                                                                  'device': True}),
    ]
    os.makedirs(os.path.join(folder, 'r13c'))
    r = StandIn(os.path.join(folder, 'r13c'), '--whole-sweeps', '--rate', rate, '--number-keypad', '--device-key', '7')
    s = open_session(r, os.path.join(folder, 'home-r13c'),
                     TINYSA_SCREEN_TYPE_ON_KEYPAD='|'.join(script for script, _, _ in cases))
    os.environ.pop('TINYSA_SCREEN_TYPE_ON_KEYPAD', None)
    time.sleep(2.0)  # sweeps drawn, the value tried with no keypad open
    for script, what, want in cases:
        opened = time.time()
        os.kill(r.process.pid, signal.SIGUSR2)  # the keypad, as a touch on FREQUENCY › CENTER opens it
        if r.wait_for(lambda e: e.get('event') == 'number keypad open', 5, since=opened) is None:
            check(f'{label}: {script}, {what}: the keypad open', False)
            break
        if want.get('device'):
            time.sleep(1.5)  # the value typed, shown over the line
            os.kill(r.process.pid, signal.SIGWINCH)
        end = r.wait_for(lambda e: e.get('event') in ('keypad set', 'keypad cancelled'), 10, since=opened)
        time.sleep(1.5)  # anything more it would send
        events = r.entries(opened)
        texts = [e['command'] for e in events if str(e.get('command', '')).startswith('text')]
        touches = [e for e in events if e.get('event') == 'touch typed']
        ends = [e for e in events if e.get('event') in ('keypad set', 'keypad cancelled')]
        if want.get('cancelled'):
            ok = end is not None and end['event'] == 'keypad cancelled' and not texts
        else:
            ok = (end is not None and end['event'] == 'keypad set' and end.get('value') == want['set']
                  and end.get('by') == want['by'] and texts == ([f"text {want['set']}"] if want['by'] == 'text' else []))
        check(f'{label}: {script}, {what}', ok and len(ends) == 1 and len(touches) == want['touches'],
              json.dumps({'texts': texts, 'touches': len(touches), 'ends': ends})[:300])
        if r.wait_for(lambda e: e.get('event') == 'number keypad closed', 5, since=opened) is None:
            check(f'{label}: {script}, {what}: the keypad closed', False)
            break
        time.sleep(1.0)  # sweeping again
    stale = [e for e in r.entries() if e.get('event') in ('text with no keypad', 'keypad closed at once')]
    check(f'{label}: nothing typed with no keypad open', not stale, json.dumps(stale)[:200])
    status = s.status()
    connects = [e for e in r.entries() if e.get('command') == 'version']
    check(f'{label}: the session kept the analyzer',
          (status.get('analyzer') or {}).get('port') == r.path and not status.get('note') and len(connects) <= 1,
          f'{len(connects)} connections; {json.dumps(status)[:200]}')


def first_frame(path: str) -> tuple[int, int, bytes, list[tuple[int, int, int]]]:
    """A GIF's first image, decoded: its width, its first row, its pixels (colour indices) and the colours. tinySA
    Screen's GIFs have a global colour table and images of whole rows, the first one the whole screen."""
    data = open(path, 'rb').read()
    flags = data[10]
    size = 3 << ((flags & 7) + 1) if flags & 0x80 else 0
    colours = [tuple(data[13 + i:16 + i]) for i in range(0, size, 3)]
    at = 13 + size
    while data[at] == 0x21:  # extensions, their blocks passed over
        at += 2
        while data[at]:
            at += data[at] + 1
        at += 1
    if data[at] != 0x2C:
        raise ValueError('no image')
    top = int.from_bytes(data[at + 3:at + 5], 'little')
    width = int.from_bytes(data[at + 5:at + 7], 'little')
    code_size = data[at + 10]
    at += 11
    stream = bytearray()
    while data[at]:
        stream += data[at + 1:at + 1 + data[at]]
        at += data[at] + 1
    clear, end = 1 << code_size, (1 << code_size) + 1
    table: list[bytes] = []
    out = bytearray()
    bits = nbits = 0
    width_bits = code_size + 1
    previous: bytes | None = None
    for byte in stream:
        bits |= byte << nbits
        nbits += 8
        while nbits >= width_bits:
            code = bits & ((1 << width_bits) - 1)
            bits >>= width_bits
            nbits -= width_bits
            if code == clear:
                table = [bytes([i]) for i in range(clear)] + [b'', b'']
                width_bits, previous = code_size + 1, None
                continue
            if code == end:
                return width, top, bytes(out), colours
            if code < len(table):
                entry = table[code]
                if previous is not None:
                    table.append(previous + entry[:1])
            elif previous is not None:
                entry = previous + previous[:1]
                table.append(entry)
            else:
                raise ValueError('a code before any')
            out += entry
            previous = entry
            if len(table) == 1 << width_bits and width_bits < 12:
                width_bits += 1
    return width, top, bytes(out), colours


def held_from_before(path: str) -> int:
    """In a GIF's first frame, the stand-in's Trace 2 (pure green) at -60 dBm or higher in its graph: a burst held in
    the green Max Decay, where the band's quiet noise (-78 dBm) never reaches."""
    width, top, pixels, colours = first_frame(path)
    scale = max(width // 480, 1)
    rows = (10 + 60) * 2.4  # the stand-in's graph: +10 dBm at the top, 24 rows a 10 dB division
    count = 0
    for y in range(top, int(rows) * scale):
        for x in range(30 * scale, width):
            r, g, b = colours[pixels[(y - top) * width + x]]
            if g > 180 and r < 60 and b < 60:
                count += 1
    return count // (scale * scale)


def case_14(args, folder: str, rate: str) -> None:
    """Recordings that start clean (cleanStart) on a band made busy and quiet in turn (--trace busy --bursts-while),
    Trace 2 holding the bursts in Max Decay long after: each waits for a quiet spell on the live trace, sends
    `calc 2 maxd` once, and its GIF's first frame shows nothing Trace 2 held from before. One begun without it, for
    contrast, shows the bursts held. One asked while the bursts go on waits until they're over; one with a short
    `quietWait` starts anyway and says so; one with Trace 2 in Max Hold and `reset` false keeps Max Hold."""
    label = 'case 14, a clean start'
    os.makedirs(os.path.join(folder, 'r14'))
    busy = os.path.join(folder, 'r14', 'busy')
    open(busy, 'w').close()
    r = StandIn(os.path.join(folder, 'r14'), '--trace', 'busy', '--bursts-while', busy, '--rate', rate)
    s = open_session(r, os.path.join(folder, 'home-r14'))

    def quiet_sweeps(since: float, count: int, timeout: float = 30) -> dict | None:
        """The first sweep of `count` without bursts one after another, all of them drawn after `since`."""
        deadline = time.time() + timeout
        while time.time() < deadline:
            run: list[dict] = []
            for entry in r.entries(since):
                if entry.get('event') == 'sweep':
                    run = run + [entry] if not entry.get('bursts') else []
                    if len(run) >= count:
                        return run[0]
            time.sleep(0.1)
        check(f'{label}: the band went quiet', False)
        return None

    def calcs(since: float) -> list[str]:
        return [e['command'] for e in r.entries(since)
                if str(e.get('command', '')).startswith('calc ') and len(e['command'].split()) == 3]

    def gif(name: str) -> str:
        return os.path.join(folder, name + '.gif')

    def said(reply: dict) -> str:
        return json.dumps({k: reply.get(k) for k in ('tracesCleared', 'quiet', 'quietWaited', 'notes')})

    time.sleep(3)  # bursts, held in Trace 2
    os.remove(busy)
    quiet_sweeps(time.time(), 2)
    s.record(gif('plain'), 2, scale=1, peaks=False)
    before = held_from_before(gif('plain'))
    check(f'{label}: begun without it, the first frame shows Trace 2 holding the bursts', before > 50, f'{before} pixels')

    asked = time.time()
    reply = s.record(gif('clean'), 2, scale=1, peaks=False, clean_start=True)
    fresh = [e for e in r.entries(asked) if e.get('event') == 'sweep' and e.get('fresh')]
    check(f'{label}: record sends calc 2 maxd once, a fresh sweep after it',
          calcs(asked) == ['calc 2 maxd'] and len(fresh) == 1, f'{calcs(asked)}, {len(fresh)} fresh')
    check(f'{label}: record says it waited for quiet and cleared Trace 2',
          reply.get('tracesCleared') == [2] and reply.get('quiet') is True and reply.get('quietWaited', 0) >= 1
          and not reply.get('notes'), said(reply))
    after = held_from_before(gif('clean'))
    check(f'{label}: record\'s first frame shows nothing held from before', after == 0, f'{after} pixels')

    # Bursts again, and a recording asked meanwhile: it waits them out, then 2 s of quiet sweeps.
    open(busy, 'w').close()
    time.sleep(3)
    asked = time.time()
    waiting = s.submit('record-start', output=gif('started'), id='clean', scale=1, peaks=False, cleanStart=True)
    time.sleep(3)
    calmed = time.time()
    os.remove(busy)
    began = waiting.result()
    first_quiet = quiet_sweeps(calmed, 1, timeout=1)
    calc = next((e for e in r.entries(asked) if e.get('command') == 'calc 2 maxd'), None)
    check(f'{label}: record-start waits through the bursts, then 2 s of quiet sweeps, before it clears',
          calc is not None and first_quiet is not None and calc['t'] >= first_quiet['measured_from'] + 1.8,
          f'calc at {calc and calc["t"]}, quiet from {first_quiet and first_quiet["measured_from"]}')
    check(f'{label}: record-start says it waited for quiet and cleared Trace 2',
          began.get('tracesCleared') == [2] and began.get('quiet') is True and began.get('quietWaited', 0) >= 3
          and not began.get('notes'), said(began))
    time.sleep(1.5)
    s.record_stop('clean')
    after = held_from_before(gif('started'))
    check(f'{label}: record-start\'s first frame shows nothing held from before', after == 0, f'{after} pixels')

    open(busy, 'w').close()
    time.sleep(1.5)
    asked = time.time()
    reply = s.record(gif('restless'), 1, scale=1, peaks=False, clean_start=True, quiet_wait=3)
    # The reads stop at the wait's end: at most a sweep's each over its 3 s, and the one under way (a loaded Mac
    # holds the drawings up, so a read can take seconds).
    calc_at = next((e['t'] for e in r.entries(asked) if e.get('command') == 'calc 2 maxd'), time.time())
    reads = [e for e in r.entries(asked) if e.get('command') == 'data 2' and e.get('mode') != 'drawing'
             and e['t'] <= calc_at]
    most = int(3 / sweep_time(r)) + 2
    check(f'{label}: with signals all along, it starts anyway after quietWait and says so',
          reply.get('quiet') is False and reply.get('quietWaited', 0) >= 3 and len(reads) <= most
          and reply.get('tracesCleared') == [2] and calcs(asked) == ['calc 2 maxd'],
          f'{said(reply)}, {calcs(asked)}, {len(reads)} reads, {most} at most')
    os.remove(busy)

    s.send('calc 2 maxh')
    asked = time.time()
    reply = s.record(gif('maxhold'), 1, scale=1, peaks=False, clean_start=True, quiet_for=0, reset=False)
    check(f'{label}: Trace 2 in Max Hold with reset false is cleared in Max Hold, with no wait',
          calcs(asked) == ['calc 2 maxh'] and reply.get('tracesCleared') == [2] and 'quiet' not in reply,
          f'{calcs(asked)}, {said(reply)}')
    s.close()


def case_13_reread(args, folder: str, rate: str) -> None:
    """A click while the panel's readings are read in the background (the window reads `rbw`, `sweeptime` and
    `ext_gain` as the tinySA's panel changes), `ext_gain`'s reply lost among the drawings, as in zero span on v1.4-345
    (--lose-shell-replies): the read gives way and the click goes at once. On the bench (2026-12-15) the clicks
    waited 12 s for that reply's time to run out, and keys typed meanwhile were lost."""
    label = 'case 13, a click during a readings read'
    os.makedirs(os.path.join(folder, 'r13r'))
    r = StandIn(os.path.join(folder, 'r13r'), '--whole-sweeps', '--rate', rate, '--lose-shell-replies', 'ext_gain')
    began = time.time()
    s = open_session(r, os.path.join(folder, 'home-r13r'), TINYSA_SCREEN_TYPE_ON_KEYPAD='',
                     TINYSA_SCREEN_ON_GRAPH='________R__T')
    for name in ('TINYSA_SCREEN_TYPE_ON_KEYPAD', 'TINYSA_SCREEN_ON_GRAPH'):
        os.environ.pop(name, None)
    lost = r.wait_for(lambda e: e.get('event') == 'reply lost', 15, since=began)
    touch = r.wait_for(lambda e: e.get('event') == 'touch typed', 20, since=began)
    # After the session's opening reads, the panel's read, and a click 2 s after it began, ext_gain's reply lost
    # before it: it waits for nothing.
    waited = touch['t'] - lost['t'] if lost and touch else None
    check(f'{label}: ext_gain\'s reply lost, and the click went at once',
          waited is not None and waited < 3.0,
          json.dumps({'lost': lost, 'touch': touch, 'the click after the lost reply': waited})[:400])
    s.close()


def case_13_span(args, folder: str, rate: str) -> None:
    """A value typed on CENTER's keypad that moves the span (--keypad-sets-span), and the set-up read as the window
    reads it when a number keypad closes: the read gives the new span from the console, for the peak hold to start
    over with. On the bench (2026-12-15) STOP typed under FREQUENCY's menu went unseen for 87 s, every label at the
    wrong MHz, as the labels under the menu didn't change."""
    label = 'case 13, the span read as a keypad closes'
    os.makedirs(os.path.join(folder, 'r13s'))
    r = StandIn(os.path.join(folder, 'r13s'), '--whole-sweeps', '--rate', rate, '--number-keypad',
                '--keypad-sets-span')
    s = open_session(r, os.path.join(folder, 'home-r13s'), TINYSA_SCREEN_TYPE_ON_KEYPAD='900M>__S')
    os.environ.pop('TINYSA_SCREEN_TYPE_ON_KEYPAD', None)
    time.sleep(2.0)  # sweeps drawn, the value tried with no keypad open
    opened = time.time()
    os.kill(r.process.pid, signal.SIGUSR2)  # the keypad, as a touch on FREQUENCY › CENTER opens it
    moved = r.wait_for(lambda e: e.get('event') == 'span set', 10, since=opened)
    time.sleep(6.0)  # the two seconds' wait, then the read
    typing = f'subsystem == "io.github.tolgabalci.tinysa-screen" AND category == "typing" AND processID == {s._process.pid}'
    said = subprocess.run(['/usr/bin/log', 'show', '--last', '2m', '--style', 'compact', '--predicate', typing],
                          capture_output=True, text=True).stdout
    reads = [line.split('typing: ', 1)[1] for line in said.splitlines() if 'typing: S set-up read' in line]
    check(f'{label}: 900M set, and the read after it gave 887–913 MHz',
          moved is not None and reads == ['S set-up read, span 887000000–913000000'],
          json.dumps({'span set': moved, 'reads': reads})[:300])
    s.close()


def case_13_late(args, folder: str, rate: str) -> None:
    """A value typed after clicks passed on, the session's reading thread held up after each release, as a busy Mac
    holds it (TINYSA_SCREEN_LATE_RELEASE): 9, 1, 5 and M clicked, and Return 4 s later (keys are refused for 3 s after
    a click that closes the keypad), before M's tap has gone. M sets 915 MHz and closes the keypad as it's let go, and
    the session, held up past the half second a value waits after a release, still has the keypad on its copy. The
    value waits for a read that shows what the analyzer did, so nothing is typed into the keypad M closed, and the
    window says nothing of it: M's click closed the keypad, with what it set."""
    label = 'case 13, a value typed after a release held up'
    os.makedirs(os.path.join(folder, 'r13l'))
    r = StandIn(os.path.join(folder, 'r13l'), '--whole-sweeps', '--rate', rate, '--number-keypad')
    s = open_session(r, os.path.join(folder, 'home-r13l'), TINYSA_SCREEN_TYPE_ON_KEYPAD='[9][1][5][M]____>',
                     TINYSA_SCREEN_LATE_RELEASE='1.5')
    for name in ('TINYSA_SCREEN_TYPE_ON_KEYPAD', 'TINYSA_SCREEN_LATE_RELEASE'):
        os.environ.pop(name, None)
    time.sleep(2.0)  # sweeps drawn, the value tried with no keypad open
    opened = time.time()
    os.kill(r.process.pid, signal.SIGUSR2)  # the keypad, as a touch on FREQUENCY › CENTER opens it
    if r.wait_for(lambda e: e.get('event') == 'number keypad open', 5, since=opened) is None:
        check(f'{label}: the keypad open', False)
        s.close()
        return
    end = r.wait_for(lambda e: e.get('event') in ('keypad set', 'keypad cancelled'), 20, since=opened)
    time.sleep(4.0)  # the value, if it went, came 1.5 s after M's release
    events = r.entries(opened)
    texts = [e['command'] for e in events if str(e.get('command', '')).startswith('text')]
    touches = [e for e in events if e.get('event') == 'touch typed']
    stale = [e for e in r.entries() if e.get('event') in ('text with no keypad', 'keypad closed at once')]
    check(f'{label}: M set 915 MHz, and nothing was typed after it',
          end is not None and end['event'] == 'keypad set' and end.get('value') == '915M' and end.get('by') == 'key'
          and not texts and len(touches) == 4 and not stale,
          json.dumps({'end': end, 'texts': texts, 'touches': len(touches), 'stale': stale})[:300])
    typing = f'subsystem == "io.github.tolgabalci.tinysa-screen" AND category == "typing" AND processID == {s._process.pid}'
    said = subprocess.run(['/usr/bin/log', 'show', '--last', '2m', '--style', 'compact', '--predicate', typing],
                          capture_output=True, text=True).stdout
    answers = [line.split('typing: ', 1)[1] for line in said.splitlines() if 'typing: 915 ' in line]
    check(f'{label}: Return sent 915, which didn\'t go, and the window says nothing of it',
          answers == ['915 not sent, the window says nothing'], json.dumps(answers)[:300])
    s.close()


def case_14_beside(args, folder: str, rate: str) -> None:
    """Clean starts beside the person and other programs, through the app's request handling with no window
    (debug-host), on a band made busy and quiet in turn. A recording waiting for its quiet spell as the person keeps the
    tinySA (SIGUSR1, as Keep the tinySA to Myself) clears nothing while they keep it, then waits for a fresh quiet spell
    before it clears. One whose quiet spell comes while another program holds the tinySA is refused busy, nothing
    cleared. A paused tinySA isn't waited on: cleared at once, its reply saying so. And a `record` stopped with
    Control-C while it waits ends there, nothing cleared and no GIF, through the app and through the command line's
    own session."""
    label = 'case 14, a clean start beside others'
    # In /tmp: the control socket sits in the home's Library/Caches/tinySA Screen, and a Unix socket's path can't pass
    # 104 bytes (the system's temporary folder is too deep).
    place = tempfile.mkdtemp(prefix='tsa-r14b-', dir='/tmp')
    busy = os.path.join(place, 'busy')
    open(busy, 'w').close()
    r = StandIn(place, '--trace', 'busy', '--bursts-while', busy, '--rate', rate)
    names = ('TINYSA_SCREEN_HOME', 'TINYSA_SCREEN_SESSION', 'TINYSA_SCREEN_BACKGROUND', 'TINYSA_SCREEN_LIVE_CLI',
             'TINYSA_SCREEN_CLI', 'TINYSA_SCREEN_STANDIN_PORT')
    saved = {name: os.environ.pop(name, None) for name in names}
    os.environ.update(TINYSA_SCREEN_HOME=os.path.join(place, 'home'), TINYSA_SCREEN_STANDIN_PORT=r.path)
    opened = time.time()
    host = subprocess.Popen([binary, 'debug-host'], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, env=dict(os.environ), text=True)
    running.append(host)

    def calcs(since: float) -> list[str]:
        return [e['command'] for e in r.entries(since)
                if str(e.get('command', '')).startswith('calc ') and len(e['command'].split()) == 3]

    def gif(name: str) -> str:
        return os.path.join(folder, name + '.gif')

    def said(reply: dict) -> str:
        return json.dumps({k: reply.get(k) for k in ('tracesCleared', 'quiet', 'quietWaited', 'notes')})

    def reading(since: float) -> dict | None:
        """The first sweep read for a quiet spell since then: the wait under way (a loaded Mac can take a while to
        set a recording up first)."""
        found = r.wait_for(lambda e: e.get('command') == 'data 2', 600, since=since)
        check(f'{label}: it waits for its quiet spell, reading sweeps', found is not None)
        return found

    def interrupted(how: str, name: str, **env: str) -> None:
        """`record --clean-start` as a person runs it, Control-C once it reads sweeps for its quiet spell."""
        open(busy, 'w').close()
        asked = time.time()
        cli = subprocess.Popen([binary, 'record', '--clean-start', '-s', '3', '-o', gif(name), '--no-peaks'],
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=dict(os.environ, **env))
        running.append(cli)
        waits = r.wait_for(lambda e: e.get('command') == 'data 2', 600, since=asked)
        time.sleep(1)
        cli.send_signal(signal.SIGINT)
        try:
            _, err = cli.communicate(timeout=120)
        except subprocess.TimeoutExpired:
            cli.kill()
            _, err = cli.communicate()
        check(f'{label}: Control-C while record waits for quiet, {how}: stopped there, nothing cleared, no GIF',
              waits is not None and cli.returncode == 1 and 'Stopped before the recording began' in err
              and "If the recording has begun, it's saved" in err and calcs(asked) == []
              and not os.path.exists(gif(name)),
              f'exit {cli.returncode}, {err.strip()[-300:]!r}, {calcs(asked)}')

    try:
        if host.stdout.readline().strip() != 'ready' or not r.wait_for(
                lambda e: e.get('command') == 'refresh on', 900, since=opened):
            check(f'{label}: the debug host live on the stand-in', False)
            return
        recorder = tinysa_screen.Session(name='recorder', cli=binary)
        holder = tinysa_screen.Session(name='holder', cli=binary)
        sessions.extend((recorder, holder))
        for s in (recorder, holder):
            s.open()
        time.sleep(3)  # bursts, held in Trace 2

        # The person keeps the tinySA while one waits: nothing cleared while they keep it, then a fresh quiet spell.
        asked = time.time()
        waiting = recorder.submit('record-start', output=gif('kept'), id='kept', scale=1, peaks=False, cleanStart=True)
        first = reading(asked)
        os.kill(host.pid, signal.SIGUSR1)  # Keep the tinySA to Myself
        os.remove(busy)
        time.sleep(max(5.0, 8 * sweep_time(r)))  # its quiet spell over, and more
        while_kept = calcs(asked)
        os.kill(host.pid, signal.SIGUSR1)  # let go
        released = time.time()
        began = waiting.result(timeout=600)
        calc = next((e for e in r.entries(asked) if e.get('command') == 'calc 2 maxd'), None)
        check(f'{label}: kept by the person when its quiet spell came, it clears nothing until they let go, then '
              f'waits for a fresh quiet spell',
              while_kept == [] and calc is not None and calc['t'] >= released + 1.8,
              f'{while_kept} while kept, calc {calc and calc["t"] - released:.2f} s after they let go')
        # quietWaited counts the waits for quiet alone; a note says how long the person held it back.
        notes = began.get('notes') or []
        kept_for = [float(m.group(1)) for m in (re.match(
            r'Waited ([0-9.]+) s while the person using tinySA Screen\+? kept the tinySA to themselves\.$', note)
            for note in notes) if m]
        waited = began.get('quietWaited', 0)
        check(f'{label}: then Trace 2 cleared after quiet, said in the reply, the time held back apart',
              began.get('tracesCleared') == [2] and began.get('quiet') is True and len(notes) == 1
              and len(kept_for) == 1 and kept_for[0] >= 1 and waited >= 1.8 and calc is not None and first is not None
              and waited + kept_for[0] <= calc['t'] - first['t'] + 2, said(began))
        recorder.record_stop('kept')

        # Another program takes the hold while one waits: refused busy as the quiet spell comes, nothing cleared.
        open(busy, 'w').close()
        time.sleep(1.5)
        asked = time.time()
        waiting = recorder.submit('record-start', output=gif('busy'), id='busy', scale=1, peaks=False, cleanStart=True)
        reading(asked)
        holder.take_hold()
        os.remove(busy)
        try:
            outcome = f'answered {said(waiting.result(timeout=600))}'
        except tinysa_screen.Error as error:
            outcome = f'{type(error).__name__}: {error}'
        check(f'{label}: held by another program when its quiet spell came, it\'s refused busy and clears nothing',
              outcome.startswith('Busy') and 'holder' in outcome and calcs(asked) == []
              and not os.path.exists(gif('busy')), f'{outcome}, {calcs(asked)}')
        holder.let_go()

        # Paused: no sweep comes to wait on, so none is waited for, bursts or not.
        open(busy, 'w').close()
        recorder.send('pause')
        asked = time.time()
        reply = recorder.record(gif('paused'), 1, scale=1, peaks=False, clean_start=True)
        reads = [e for e in r.entries(asked) if e.get('command') == 'data 2']
        check(f'{label}: a paused tinySA isn\'t waited on: cleared at once, its reply saying so',
              'quiet' not in reply and reply.get('tracesCleared') == [2] and calcs(asked) == ['calc 2 maxd']
              and any('paused' in note for note in reply.get('notes') or []) and not reads,
              f'{said(reply)}, {calcs(asked)}, {len(reads)} reads')
        if 'paused' in recorder.send('status')[0].get('reply', '').lower():
            recorder.send('menu 1')  # sweeping again (never resume)

        interrupted('through the app', 'stopped-app')
        for s in (recorder, holder):
            s.close()
        host.stdin.close()
        try:
            host.wait(40)
        except subprocess.TimeoutExpired:
            host.kill()
        # The command line's own session, the app gone: it opens the stand-in itself.
        interrupted('in the command line\'s own session', 'stopped-own', TINYSA_SCREEN_LIVE_CLI='1')
    finally:
        if host.poll() is None:
            host.stdin.close()
            try:
                host.wait(40)
            except subprocess.TimeoutExpired:
                host.kill()
        for name in ('TINYSA_SCREEN_HOME', 'TINYSA_SCREEN_STANDIN_PORT'):
            os.environ.pop(name, None)
        os.environ.update({name: value for name, value in saved.items() if value is not None})
        if not problems:
            shutil.rmtree(place, ignore_errors=True)  # kept, with the stand-in's log, when anything failed


def case_10(args, folder: str, rate: str, keeps_graph: bool) -> None:
    """A screen of the analyzer's that waits for a touch, its sweep stopped (SIGHUP), and the span asked meanwhile, as
    the window asks it. Its Version screen, the screen cleared: nothing a sweep runs is sent into it, and Escape closes
    it with one touch typed. Or one that keeps the graph on it (--wait-keeps-graph: a calibration's end, a picture from
    the SD card), which the session can't tell from the graph: the read goes, gets no answer, and the session keeps
    the analyzer all the same, its console answering again once the firmware has given the read up. Either way the
    session never connects again (no second `version`), and the span is read once the screen is closed."""
    label = 'case 10, a screen that waits with the graph on it' if keeps_graph else 'case 10, the Version screen'
    name = 'r10g' if keeps_graph else 'r10'
    os.makedirs(os.path.join(folder, name))
    r = StandIn(os.path.join(folder, name), '--whole-sweeps', '--rate', rate,
                *(['--wait-keeps-graph'] if keeps_graph else []))
    s = open_session(r, os.path.join(folder, 'home-' + name))
    time.sleep(2.5)  # a few sweeps drawn
    opened = time.time()
    os.kill(r.process.pid, signal.SIGHUP)
    if not check(f'{label}: shown by the stand-in',
                 r.wait_for(lambda e: e.get('event') == 'wait screen', 5, since=opened) is not None):
        s.close()
        return
    time.sleep(1.0)  # its words read, a frame taken

    def connects() -> int:
        return len([e for e in r.entries(opened) if e.get('command') == 'version'])

    def kept() -> tuple[bool, str]:
        status = s.status()
        analyzer = status.get('analyzer') or {}
        return analyzer.get('port') == r.path and not status.get('note') and connects() == 0, json.dumps(status)[:300]

    asked = time.time()
    try:
        s.sweep()
        outcome = 'answered'
    except tinysa_screen.Error as error:
        outcome = f'{type(error).__name__}: {error}'
    took = time.time() - asked
    held = [e['command'] for e in r.entries(opened) if e.get('mode') == 'held']
    if keeps_graph:
        check(f'{label}: the span read went, and got no answer', held == ['sweep'] and outcome != 'answered',
              f'{held}, {outcome}')
        # The firmware gives the read up 20 s after it came, then answers again: the session there all the while.
        gave_up = r.wait_for(lambda e: e.get('event') == 'command timeout', 25, since=opened)
        check(f'{label}: the stand-in gave the read up after 20 s', gave_up is not None)
        time.sleep(1.0)
    else:
        check(f'{label}: nothing a sweep runs is sent into it', not held, f'{held}')
        check(f'{label}: the span read waits for it to close, then says so', outcome.startswith('Timeout'),
              f'{outcome} after {took:.1f} s')
    ok, detail = kept()
    check(f'{label}: the session kept the analyzer', ok, f'{connects()} connections since; {detail}')
    # Closed: a touch typed (a click on the picture), or on the analyzer itself.
    closing = time.time()
    if keeps_graph:
        os.kill(r.process.pid, signal.SIGHUP)
    else:
        try:
            escaped = s.escape()  # the one screen with no graph Escape knows: a touch on its first line
            note = escaped.get('note') or ''
        except tinysa_screen.Error as error:
            note = f'{type(error).__name__}: {error}'
        touches = [e for e in r.entries(closing) if e.get('event') == 'touch typed']
        check(f'{label}: Escape closes it with one touch', note == 'Back on the graph after 1 touch' and len(touches) == 1,
              f'{note}; {json.dumps(touches)[:200]}')
    closed = r.wait_for(lambda e: e.get('event') == 'wait screen closed', 5, since=closing)
    check(f'{label}: closed {"on the analyzer" if keeps_graph else "by the touch typed"}',
          closed is not None and closed.get('by') == ('its screen' if keeps_graph else 'touch'), json.dumps(closed))
    swept = r.wait_for(lambda e: e.get('event') == 'sweep', 5, since=closing)
    check(f'{label}: sweeping again', swept is not None)
    time.sleep(1.5)
    try:
        span = s.sweep().get('sweep') or {}
        check(f'{label}: the span read once it\'s closed', (span.get('start'), span.get('stop')) == SPAN[:2],
              json.dumps(span))
        reads = s.send('waitscan 1', 'data 2')
        levels = reads[-1].get('values') or []
        check(f'{label}: a whole sweep read once it\'s closed', len(levels) == SPAN[2] and whole(levels),
              f'{len(levels)} levels')
    except tinysa_screen.Error as error:
        check(f'{label}: reads once it\'s closed', False, f'{type(error).__name__}: {error}')
    ok, detail = kept()
    check(f'{label}: the session never connected again', ok, f'{connects()} connections since; {detail}')
    s.close()


def case_1(args, folder: str, rate: str) -> None:
    """The measuring halves mid-run, no program's setting saying so."""
    os.makedirs(os.path.join(folder, 'r1'))
    r1 = StandIn(os.path.join(folder, 'r1'), '--whole-sweeps', '--rate', rate, '--measure', '1.0',
                 '--measure-change', '9:0.45')
    s = open_session(r1, os.path.join(folder, 'home-r1'))
    if not r1.wait_for(lambda e: e.get('event') == 'measure', 30):
        check('case 1: the stand-in measured faster from sweep 9', False)
    time.sleep(2.0)
    since = time.time()
    gif = s.record_start(os.path.join(folder, 'faster.gif'), id='faster')
    reads = read_pairs(s, 12, sweep_time(r1), 'case 1, measuring halved', standin=r1)
    made = s.record_stop(gif)
    judge_reads(r1, reads, since, {1}, 'case 1, measuring halved')
    check_unread_exact('case 1, measuring halved: its GIF', r1, made)
    s.close()


def case_2(args, folder: str, rate: str, holds_up: bool) -> None:
    """A hold-up mid-drawing inside a job."""
    if holds_up:
        os.makedirs(os.path.join(folder, 'r2'))
        r2 = StandIn(os.path.join(folder, 'r2'), '--whole-sweeps', '--rate', rate, '--usb-buffer', '400000')
        s = open_session(r2, os.path.join(folder, 'home-r2'), TINYSA_SCREEN_HOLD_UP='0.3,2')
        os.environ.pop('TINYSA_SCREEN_HOLD_UP', None)  # this session's alone
        time.sleep(2.5)
        since = time.time()
        gif = s.record_start(os.path.join(folder, 'held.gif'), id='held')
        reads = read_pairs(s, 12, sweep_time(r2), 'case 2, held up mid-drawing', standin=r2)
        made = s.record_stop(gif)
        judge_reads(r2, reads, since, {1}, 'case 2, held up mid-drawing')
        check_unread_exact('case 2, held up mid-drawing: its GIF', r2, made)
        check_unread_sweeps('case 2, held up mid-drawing', r2, made, 'held.gif')
        s.close()
    else:
        check('case 2: a build with TINYSA_SCREEN_HOLD_UP, to hold the reading up mid-drawing', False,
              f'{binary} has no such hook')


def case_3(args, folder: str, rate: str) -> None:
    # A lost reply and one that isn't numbers, each sent again, a recording ending meanwhile: each GIF begun with a
    # read every sweep, and ended 0.3 s after that read's drawing (before the next sweep's), so that its one sweep
    # unread is that one.
    os.makedirs(os.path.join(folder, 'r3'))
    r3 = StandIn(os.path.join(folder, 'r3'), '--whole-sweeps', '--rate', rate, '--lose-replies', '12',
                 '--junk-replies', '24')
    s = open_session(r3, os.path.join(folder, 'home-r3'))
    time.sleep(2.5)
    stop = threading.Event()
    answered: list = []

    def reader() -> None:
        while not stop.is_set():
            try:
                answered.append(s.send('waitscan 1', 'data 2'))
            except Exception as error:  # the session gone: said by the checks after
                answered.append(error)
                return

    def reads_answered(since: float) -> int:
        return sum(1 for e in r3.entries(since) if e.get('command') == 'data 2' and e.get('mode') == 'after-drawing')

    thread = threading.Thread(target=reader, daemon=True)
    thread.start()

    def reads_run(since: float = 0) -> int:
        return sum(1 for e in r3.entries(since) if e.get('command') == 'data 2'
                   and e.get('mode') in ('after-drawing', 'lost', 'junk', 'paused'))

    # A first recording, its labels read, so that a recording's start then holds no read up; then each GIF begun as a
    # read every sweep goes on, and stopped (after the job, as a client's stop waits for it) once that read was given.
    while reads_run() < 2:
        time.sleep(0.05)
    s.record_stop(s.record_start(os.path.join(folder, 'warm.gif'), id='warm'))
    for fate, label, k in (('lost', 'a reply lost', 12), ('junk', 'a reply that isn\'t numbers', 24)):
        while reads_run() < k - 3:
            time.sleep(0.01)
        begun = time.time()
        gif = s.record_start(os.path.join(folder, f'{fate}.gif'), id=fate)
        came = r3.wait_for(lambda e: e.get('mode') == fate, 30, since=begun)
        check(f'case 3: the stand-in gave {label} inside its GIF', bool(came))
        time.sleep(0.3)
        made = s.record_stop(gif)
        check_unread_exact(f'case 3, {label}: its GIF', r3, made)
        check_unread_sweeps(f'case 3, {label}', r3, made, f'{fate}.gif')
    stop.set()
    thread.join(30)
    failed = [a for a in answered if isinstance(a, Exception)]
    check('case 3: every read answered in the end, sent again where it had to be', not failed and len(answered) >= 8,
          f'{len(answered)} answered, {failed[:1]}')
    s.close()


def case_4(args, folder: str, rate: str) -> None:
    # A keypad over the graph as the live screen starts, at connect and at a restart, then the session stopped
    # 1.4 s three times while it reads every sweep: two drawings read back to back each time.
    os.makedirs(os.path.join(folder, 'r4'))
    # The USB driver keeping all of 1.4 s (2 MB): the stand-in never waits on the wire, which no reader could time.
    r4 = StandIn(os.path.join(folder, 'r4'), '--whole-sweeps', '--rate', rate, '--usb-buffer', '2000000', '--keypad')
    s = open_session(r4, os.path.join(folder, 'home-r4'), hold=True)
    os.kill(r4.process.pid, signal.SIGUSR2)  # the keypad closed again: the analyzer's screen as ever
    for where in ('at connect', 'at a restart'):
        if where == 'at a restart':
            s.picture(live=False, sweeps=1)
            opened = time.time()
            os.kill(r4.process.pid, signal.SIGUSR2)  # the keypad open as the hold's picture is taken
            # Taken by a screenshot: the firmware runs no sweep under a keypad, so a `waitscan` there is refused
            # (8708d6b), and `capture` is answered.
            s.screenshot(os.path.join(folder, 'r4-keypad.png'), peaks=False)
            check('case 4, at a restart: the hold\'s picture taken with the keypad open',
                  any(e.get('command', '').startswith('capture') for e in r4.entries(opened)), '')
            os.kill(r4.process.pid, signal.SIGUSR2)  # and closed before the live screen comes back
            sweeping_again(s, 'case 4')
            s.picture(live=True)
        time.sleep(2.5)
        stop = threading.Event()
        answered = []

        def reader() -> None:
            while not stop.is_set():
                try:
                    answered.append(s.send('waitscan 1', 'data 2'))
                except Exception as error:
                    answered.append(error)
                    return

        thread = threading.Thread(target=reader, daemon=True)
        thread.start()
        time.sleep(2.0)
        gif = s.record_start(os.path.join(folder, f'keypad-{len(where)}.gif'), id=f'keypad{len(where)}')
        for _ in range(3):
            # Stopped as a drawing ends, for 1.4 s: the next drawings kept by the stand-in, then read back to back, each
            # from the graph's first cell. (Stopped in the middle of one, its rest would be timed from the bytes behind
            # it, the measuring gaps among them unseen: a known limit, not this case's.)
            time.sleep(0.8)
            ended = time.time()
            r4.wait_for(lambda e: e.get('event') == 'drawn', 5, since=ended)
            time.sleep(0.1)
            os.kill(s._process.pid, signal.SIGSTOP)
            time.sleep(1.4)
            os.kill(s._process.pid, signal.SIGCONT)
        time.sleep(2.0)
        made = s.record_stop(gif)
        stop.set()
        thread.join(30)
        check_unread_exact(f'case 4, a keypad over the graph {where}: its GIF', r4, made)
        check_unread_sweeps(f'case 4, {where}', r4, made, f'keypad-{len(where)}.gif')
        check(f'case 4, {where}: reads answered meanwhile', len(answered) >= 5
              and not any(isinstance(a, Exception) for a in answered), str(len(answered)))
    s.close()


def case_5(args, folder: str, rate: str) -> None:
    """A recording started while a sweep is drawn, by one program while another reads every sweep (an agent's `record`
    beside a program's reads), through a debug build's own session behind the control socket (`debug-host`, as the app
    is): that sweep is one its GIF shows, so its levels are among those its peaks come from. Here that sweep alone has
    a peak, which must be in the list. (A program's own `record-start` waits for its read on its way, which ends as a
    drawing does: it never begins in the middle of one.)"""
    recording_mid_drawing(args, folder, rate, 5, held_up=False)


def case_6(args, folder: str, rate: str) -> None:
    """As case 5, the drawing held up half way (0.3 s, the analyzer waiting on USB): the pause closes the drawing for
    the session, its end noted then, and the rest opens it again. Begun during the pause, after that first end, the
    recording must still hold that sweep's levels."""
    recording_mid_drawing(args, folder, rate, 6, held_up=True)


def case_7(args, folder: str, rate: str) -> None:
    """The session stopped 1.4 s three times as a drawing ends, while it reads every sweep, the stand-in's USB driver
    keeping what it draws meanwhile and handing on only the first 8 KB of it at once (--hide-backlog): the session reads
    the first drawing kept from there and, seeing little waiting, sends the read armed for it at once, which reaches the
    stand-in during the next sweep and reads that one. Its reply comes after that sweep's drawing: the read is that
    sweep's, its times too, and the sweep it was sent with unread."""
    os.makedirs(os.path.join(folder, 'r7'))
    r7 = StandIn(os.path.join(folder, 'r7'), '--whole-sweeps', '--rate', rate, '--usb-buffer', '2000000',
                 '--hide-backlog', '0.05')
    s = open_session(r7, os.path.join(folder, 'home-r7'))
    time.sleep(2.5)
    # The labels' scale learned first: a recording's first start asks the analyzer `sweep` and `trace` once, which
    # would come between the reads.
    s.record_stop(s.record_start(os.path.join(folder, 'first-7.gif'), id='first'))
    since = time.time()
    stop = threading.Event()
    answered: list = []

    def reader() -> None:
        while not stop.is_set():
            try:
                waited, data = s.send('waitscan 1', 'data 2')
                answered.append({'waited': waited, 'data': data, 'levels': [float(v) for v in data['reply'].split()],
                                 'at': time.time(), 'took': 0.0})
            except Exception as error:
                answered.append(error)
                return

    thread = threading.Thread(target=reader, daemon=True)
    thread.start()
    time.sleep(2.0)
    gif = s.record_start(os.path.join(folder, 'half-seen.gif'), id='halfseen')
    stops = []
    for _ in range(3):
        # As case 4: stopped 0.1 s after a drawing ends, for 1.4 s; the next drawing and part of the one after kept.
        time.sleep(0.8)
        ended = time.time()
        r7.wait_for(lambda e: e.get('event') == 'drawn', 5, since=ended)
        time.sleep(0.1)
        os.kill(s._process.pid, signal.SIGSTOP)
        stops.append(time.time())
        time.sleep(1.4)
        os.kill(s._process.pid, signal.SIGCONT)
    time.sleep(2.0)
    made = s.record_stop(gif)
    stop.set()
    thread.join(30)
    reads = [a for a in answered if isinstance(a, dict)]
    check('case 7: reads answered meanwhile', len(reads) >= 5 and not any(isinstance(a, Exception) for a in answered),
          str(len(answered)))
    hidden = [e for e in r7.entries(since) if e.get('event') == 'backlog hidden']
    check('case 7: the stand-in handed on only the first 8 KB of what it kept, after each stop', len(hidden) == 3,
          json.dumps(hidden))
    # Each read the sweep its levels are, timed as it: with a stop between two reads, they step by 2 (the sweep the
    # read was armed for unread) or 3.
    judge_reads(r7, reads, since, {1, 2, 3}, 'case 7, a backlog half seen')
    check_unread_exact('case 7, a backlog half seen: its GIF', r7, made)
    check_unread_sweeps('case 7, a backlog half seen', r7, made, 'half-seen.gif')
    s.close()


def case_8(args, folder: str, rate: str) -> None:
    """The reading thread held up 0.9 s between deciding to send a read with a drawing and writing it, every third
    drawing (TINYSA_SCREEN_LATE_SEND, debug builds), while the session reads every sweep: the read reaches the stand-in
    in the next sweep's drawing and reads that one, its reply coming after that drawing. The read is that sweep's, its
    times too, and the sweep it was sent with unread."""
    if b'TINYSA_SCREEN_LATE_SEND' not in open(binary, 'rb').read():
        check('case 8: a build with TINYSA_SCREEN_LATE_SEND, to hold a read up before it goes', False,
              f'{binary} has no such hook')
        return
    os.makedirs(os.path.join(folder, 'r8'))
    r8 = StandIn(os.path.join(folder, 'r8'), '--whole-sweeps', '--rate', rate, '--usb-buffer', '2000000')
    s = open_session(r8, os.path.join(folder, 'home-r8'), TINYSA_SCREEN_LATE_SEND='0.9,3')
    os.environ.pop('TINYSA_SCREEN_LATE_SEND', None)  # this session's alone
    time.sleep(2.5)
    # The labels' scale learned first: a recording's first start asks the analyzer `sweep` and `trace` once, which
    # would come between the reads.
    s.record_stop(s.record_start(os.path.join(folder, 'first-8.gif'), id='first'))
    since = time.time()
    stop = threading.Event()
    answered: list = []

    def reader() -> None:
        while not stop.is_set():
            try:
                waited, data = s.send('waitscan 1', 'data 2')
                answered.append({'waited': waited, 'data': data, 'levels': [float(v) for v in data['reply'].split()],
                                 'at': time.time(), 'took': 0.0})
            except Exception as error:
                answered.append(error)
                return

    thread = threading.Thread(target=reader, daemon=True)
    thread.start()
    time.sleep(2.0)
    gif = s.record_start(os.path.join(folder, 'sent-late.gif'), id='sentlate')
    time.sleep(10.0)
    made = s.record_stop(gif)
    stop.set()
    thread.join(30)
    reads = [a for a in answered if isinstance(a, dict)]
    check('case 8: reads answered meanwhile', len(reads) >= 5 and not any(isinstance(a, Exception) for a in answered),
          str(len(answered)))
    notices = subprocess.run(
        ['/usr/bin/log', 'show', '--last', '2m', '--style', 'compact', '--predicate',
         'subsystem == "io.github.tolgabalci.tinysa-screen" AND category == "live console"'],
        capture_output=True, text=True).stdout
    late = notices.count('(TINYSA_SCREEN_LATE_SEND)')
    went = notices.count('its reply came after that one began')
    check('case 8: reads held up before they went, and taken for the sweeps they reached', late >= 3 and went >= 3,
          f'{late} held up, {went} taken for a later sweep')
    # A read that reached a later sweep has that sweep's times as its drawing was read: from what the Mac kept
    # while the reading thread was held up, so within a quarter of a second rather than the usual 0.12 and 0.05.
    judge_reads(r8, reads, since, {1, 2, 3}, 'case 8, a read sent late', t0_within=0.25, t1_within=0.25)
    check_unread_exact('case 8, a read sent late: its GIF', r8, made)
    check_unread_sweeps('case 8, a read sent late', r8, made, 'sent-late.gif')
    s.close()


def recording_mid_drawing(args, folder: str, rate: str, case: int, held_up: bool) -> None:
    # Sweep 30 (a tenth one, for the held-up case's stall): the sessions' start, which reads the setup between sweeps
    # with the command line alone, is over well before it.
    n, point, level = 30, 200, -12.5
    # In /tmp: the control socket sits in the home's Library/Caches/tinySA Screen, and a Unix socket's path can't pass
    # 104 bytes (the system's temporary folder is too deep).
    place = tempfile.mkdtemp(prefix=f'tsa-r{case}-', dir='/tmp')
    # Held up: sweep 30's drawing (every tenth: 10, 20, 30…) stops half way for 0.3 s.
    r5 = StandIn(place, '--whole-sweeps', '--rate', rate, '--peak-in-sweep', f'{n}:{point}:{level}',
                 *(('--stall-every', '10') if held_up else ()))
    names = ('TINYSA_SCREEN_HOME', 'TINYSA_SCREEN_SESSION', 'TINYSA_SCREEN_BACKGROUND', 'TINYSA_SCREEN_LIVE_CLI',
             'TINYSA_SCREEN_CLI', 'TINYSA_SCREEN_STANDIN_PORT')
    saved = {name: os.environ.pop(name, None) for name in names}
    # The programs' too, as the MCP check's: a command line that ran its own session would open the stand-in, which the
    # host has, never USB.
    os.environ.update(TINYSA_SCREEN_HOME=os.path.join(place, 'home'), TINYSA_SCREEN_STANDIN_PORT=r5.path)
    opened = time.time()
    host = subprocess.Popen([binary, 'debug-host'], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, env=dict(os.environ), text=True)
    running.append(host)
    try:
        if host.stdout.readline().strip() != 'ready' or not r5.wait_for(
                lambda e: e.get('command') == 'refresh on', 10, since=opened):
            check(f'case {case}: the debug host live on the stand-in', False)
            return
        # Two programs through it, as through the app.
        reader = tinysa_screen.Session(name='reader', cli=binary)
        recorder = tinysa_screen.Session(name='recorder', cli=binary)
        sessions.extend((reader, recorder))
        for s in (reader, recorder):
            s.open()
        names_there = {holder.get('name') for holder in reader.status().get('sessions') or []}
        if not check(f'case {case}: both programs through the debug host', {'reader', 'recorder'} <= names_there,
                     str(sorted(names_there))):
            return
        # The labels' scale learned first: a recording's start asks the analyzer `sweep` and `trace` once for a screen
        # it can't read yet, which would start this one a sweep or two later, behind the reads.
        recorder.record_stop(recorder.record_start(os.path.join(folder, f'first-{case}.gif'), id='first'))
        stop = threading.Event()
        answered = []

        def read() -> None:
            while not stop.is_set():
                try:
                    answered.append(reader.send('waitscan 1', 'data 2'))
                except Exception as error:
                    answered.append(error)
                    return

        thread = threading.Thread(target=read, daemon=True)
        thread.start()
        # As sweep n's drawing begins (the stand-in's log, read as it's written), the recording starts: n being drawn.
        # Held up, 0.15 s into the pause: the session has closed the drawing by then (no region for 0.1 s).
        event = 'stall' if held_up else 'sweep'
        deadline, drawing = time.time() + 60, None
        while drawing is None and time.time() < deadline:
            drawing = next((e for e in r5.entries() if e.get('event') == event and e.get('n') == n), None)
            if drawing is None:
                time.sleep(0.005)
        if drawing is None:
            check(f'case {case}: the stand-in drew sweep {n}' + (', held up half way' if held_up else ''), False)
        else:
            if held_up:
                time.sleep(max(0.0, drawing['t'] + 0.15 - time.time()))
            asked = time.time()
            gif = recorder.record_start(os.path.join(folder, f'middle-{case}.gif'), id='middle')
            time.sleep(3 * sweep_time(r5))
            made = recorder.record_stop(gif)
            log = r5.entries()
            drawn = next(e['drawn_from'] for e in log if e.get('event') == 'sweep' and e.get('n') == n)
            ended = {e['n']: e['drawn_to'] for e in log if e.get('event') == 'drawn'}
            began = made.get('t0') or 0
            # Held up: begun after the pause closed the drawing for the session, before its rest came and ended it.
            earliest = drawing['t'] + 0.1 if held_up else drawn
            check(f'case {case}: the recording began while sweep {n} was drawn'
                  + (', after its pause closed it' if held_up else ''),
                  earliest < began < ended.get(n, 0),
                  f'drawn {drawn:.3f} to {ended.get(n, 0):.3f}; asked {asked - drawn:.3f} s into it, begun '
                  f'{began - asked:.3f} s after' + (f'; held up from {drawing["t"]:.3f}' if held_up else ''))
            check_unread_exact(f'case {case}, begun mid-drawing: its GIF', r5, made)
            peaks = made.get('peaks') or []
            check(f'case {case}: the peak only sweep {n} had ({frequency(point) / 1e6:.3f} MHz, {level} dBm) in its list '
                  f'from the reads',
                  made.get('from') == 'data' and any(abs(p.get('level', 0) - level) < 0.005
                                                     and abs(p.get('frequency', 0) - frequency(point)) <= 70_000
                                                     for p in peaks),
                  json.dumps({'from': made.get('from'), 'unread': made.get('unread'),
                              'peaks': [(p.get('frequency'), p.get('level')) for p in peaks]}))
        stop.set()
        thread.join(30)
        check(f'case {case}: reads answered meanwhile', len(answered) >= 4
              and not any(isinstance(a, Exception) for a in answered), str(len(answered)))
        for s in (reader, recorder):
            s.close()
    finally:
        host.stdin.close()
        try:
            host.wait(40)
        except subprocess.TimeoutExpired:
            host.kill()
        for name in ('TINYSA_SCREEN_HOME', 'TINYSA_SCREEN_STANDIN_PORT'):
            os.environ.pop(name, None)
        os.environ.update({name: value for name, value in saved.items() if value is not None})
        if not problems:
            shutil.rmtree(place, ignore_errors=True)  # kept, with the stand-in's log, when anything failed


if __name__ == '__main__':
    main()
