"""Checks reads over the live screen with no analyzer and no window: the debug build's command line keeps the session
itself (TINYSA_SCREEN_LIVE_CLI: no app, no window, no Dock icon) and opens the stand-in analyzer
(scripts/standin-analyzer.py) in place of USB (TINYSA_SCREEN_STANDIN_PORT: no other port is looked at). A program's
work goes through the Python client, as it would through the app.

It stops at once if the session doesn't connect to the stand-in. It passes if:
- every `data 2` is a whole sweep, and none is cut (the stand-in logs a cut for a read sent while a sweep measures);
- `waitscan 1` + `data 2` reads one sweep after another, the waitscan's t0 and t1 the very sweep's that `data 2` read
  (when it began and ended, as the stand-in logged them), also when the drawing waited for came in too late to send
  with and the read went with the next;
- the shell's commands and the other sweep-thread reads are answered, cutting nothing;
- a pause on the analyzer's own screen is handed over to the paused way in under 8 s, sweeps still whole;
- the session ends with the analyzer sweeping again and the live screen off, and nothing is left running.

    python3 -I scripts/live-check.py [--reads 60]
"""
from __future__ import annotations

import argparse
import json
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


def open_session(standin: StandIn, home: str, **env: str) -> tinysa_screen.Session:
    os.environ.update({'TINYSA_SCREEN_HOME': home, 'TINYSA_SCREEN_STANDIN_PORT': standin.path,
                       'TINYSA_SCREEN_LIVE_CLI': '1', 'TINYSA_SCREEN_CLI': binary, **env})
    for name in ('TINYSA_SCREEN_SESSION', 'TINYSA_SCREEN_BACKGROUND'):
        os.environ.pop(name, None)
    s = tinysa_screen.Session(name='live check', cli=binary)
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


def frequency(point: int) -> int:
    start, stop, points = SPAN
    return start + ((stop - start) * point + (points - 1) // 2) // (points - 1)


def read_pairs(s: tinysa_screen.Session, count: int) -> list[dict]:
    reads = []
    for _ in range(count):
        waited, data = s.send('waitscan 1', 'data 2')
        levels = [float(v) for v in data['reply'].split()]
        reads.append({'waited': waited, 'data': data, 'levels': levels, 'at': time.time()})
    return reads


def judge_reads(standin: StandIn, reads: list[dict], since: float, step: set[int], label: str) -> None:
    kept = [r for r in reads if whole(r['levels'])]
    check(f'{label}: every data 2 a whole sweep of 450 points', len(kept) == len(reads),
          f'{len(reads) - len(kept)} of {len(reads)} mixed or short')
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
    check(f'{label}: t0 is when the sweep read began (within 0.12 s)', all(abs(x) < 0.12 for x in start_off),
          f'worst {max(start_off, key=abs):+.3f} s')
    check(f'{label}: t1 is when it ended, its drawing begun (within 0.05 s)', all(abs(x) < 0.05 for x in end_off),
          f'worst {max(end_off, key=abs):+.3f} s')
    if len(reads) > 1:
        gaps = [b['data']['t1'] - a['data']['t1'] for a, b in zip(reads, reads[1:])]
        say(f'{label}: {len(reads)} reads, a read every {statistics.median(gaps):.2f} s (median), '
            f'longest {max(gaps):.2f} s; t0 off by {statistics.median(start_off):+.3f} s, '
            f't1 by {statistics.median(end_off):+.3f} s (medians)')


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument('--reads', type=int, default=60)
    args = parser.parse_args()
    # Never anything but the debug build with the stand-in's hooks, never beside another debug run.
    built = open(binary, 'rb').read() if os.path.exists(binary) else b''
    for hook in (b'TINYSA_SCREEN_STANDIN_PORT', b'TINYSA_SCREEN_LIVE_CLI', b'TINYSA_SCREEN_STALE_BYTES'):
        if hook not in built:
            sys.exit(f'{binary} is not a debug build with the stand-in\'s hooks (swift build): nothing run')
    if debug_processes():
        sys.exit(f'a debug tinysa-screen is running already: nothing run\n' + '\n'.join(debug_processes()))
    folder = tempfile.mkdtemp(prefix='tsa-live-check-')
    try:
        run(args, folder)
    finally:
        stop_everything()
    left = debug_processes()
    check('nothing left running', not left, '; '.join(left))
    if not problems:
        shutil.rmtree(folder, ignore_errors=True)
    say('PASS' if not problems else f'FAIL {problems} (logs in {folder})')
    sys.exit(0 if not problems else 1)


def run(args, folder: str) -> None:
    # 1. Sweeps drawn in time: each read with the sweep it waited for.
    os.makedirs(os.path.join(folder, 'a'))
    a = StandIn(os.path.join(folder, 'a'))
    s = open_session(a, os.path.join(folder, 'home-a'))
    time.sleep(2.5)  # a few sweeps drawn: how long one takes known
    gif = os.path.join(folder, 'reads.gif')
    recording = s.record_start(gif)  # its frames taken meanwhile, on the session's own thread
    since = time.time()
    reads = read_pairs(s, args.reads)
    judge_reads(a, reads, since, {1}, 'in time')
    made = s.record_stop(recording)
    with open(gif, 'rb') as fh:
        head = fh.read(6)
    check('a recording meanwhile: its GIF made, a frame a sweep',
          head in (b'GIF89a', b'GIF87a') and made.get('frames', 0) >= args.reads - 3,
          json.dumps({k: made.get(k) for k in ('frames', 'seconds', 'from', 'labels')}))
    listed = sorted((p['frequency'], p['level']) for p in made.get('peaks') or [])
    wanted = sorted((frequency(point), level) for point, level in PEAKS.items())
    check('its peaks from the reads, exact (from: data)', made.get('from') == 'data' and listed == wanted,
          f'from {made.get("from")}: {listed} against {wanted}')
    check('its resolution a point and a hundredth of a dB', made.get('resolution') == {
        'hertz': (SPAN[1] - SPAN[0]) // (SPAN[2] - 1), 'decibels': 0.01}, str(made.get('resolution')))
    say(f'recording: {made.get("frames")} frames, {made.get("seconds")} s, peaks from {made.get("from")}: {listed}, '
        f'labels {made.get("labels")}')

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

    # 5. Drawings that come in too late to send with (every other one): each read goes with the next, the waitscan's
    # times following it.
    os.makedirs(os.path.join(folder, 'b'))
    b = StandIn(os.path.join(folder, 'b'), '--stale-every', '2')
    s = open_session(b, os.path.join(folder, 'home-b'), TINYSA_SCREEN_STALE_BYTES='800')
    time.sleep(2.5)
    since = time.time()
    late = read_pairs(s, max(10, args.reads // 3))
    # Every other drawing comes in too late, so a read goes with the next. With the threshold lowered to 800 bytes, a
    # reader a few hundred bytes behind takes an in-time one for late now and then too: the read goes two later.
    judge_reads(b, late, since, {2, 4}, 'late')
    sweeps = b.sweeps()
    stale_read = [r for r in late if any(sweeps[k]['stale'] for k in sweeps
                                         if abs(sweeps[k]['drawn_from'] - r['data']['t1']) < 0.05)]
    check('late: no read went with a drawing that came in too late', not stale_read, str(len(stale_read)))
    closed = s.close()
    check('late: the session ended', bool(closed) and closed.get('reason') == 'ended', str(closed))


if __name__ == '__main__':
    main()
