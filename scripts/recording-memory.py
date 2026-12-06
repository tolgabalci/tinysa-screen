"""Measures the memory a long recording takes, with no analyzer and no window: a debug build's command line keeps the
session itself (TINYSA_SCREEN_LIVE_CLI: no app, no window, no Dock icon) on the stand-in analyzer
(scripts/standin-analyzer.py, TINYSA_SCREEN_STANDIN_PORT: no other port is looked at), which sweeps a made-up band
(--band quiet or busy). The session does the window's work on each frame as well (TINYSA_SCREEN_WINDOW_WORK), its peak
hold kept for GIFs as the window's is (TINYSA_SCREEN_WINDOW_HOLD), and a program records for --minutes
(record-start, record-stop), reading every sweep's levels meanwhile with --reads.

It writes to --out: memory.csv (every --sample seconds: the seconds recorded, the process's memory as Activity Monitor
shows it and its highest so far, in MB, and its resident size), heap-<minutes>.txt (what's in the heap, by kind, at
each of --heap-at, and heap-after.txt once the GIF is made with --heap-after) with screen-<minutes>.png (the screen
then), the GIF, and summary.json (how fast the memory grew
over each part of the recording, how high it went while the GIF was made, and what the recording's reply said). It
stops at once if the session doesn't connect to the stand-in, leaving nothing running.

    swift build -c release -Xswiftc -DDEBUG
    python3 -I scripts/recording-memory.py --band busy --minutes 30 --out /tmp/busy
"""
from __future__ import annotations

import argparse
import ctypes
import hashlib
import json
import os
import subprocess
import sys
import threading
import time

work = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(work, 'integrations', 'python'))
import tinysa_screen  # noqa: E402

running: list[subprocess.Popen] = []
sessions: list[tinysa_screen.Session] = []


def say(text: str) -> None:
    print(f'{time.strftime("%H:%M:%S")} {text}', flush=True)


def stop_everything() -> None:
    for s in sessions:
        if s._process is not None and s._process.poll() is None:
            s._process.kill()
    for process in running:
        if process.poll() is None:
            process.kill()
            process.wait()


def fail_now(why: str) -> None:
    say(f'FAIL {why}: stopped')
    stop_everything()
    sys.exit(1)


class RUsage(ctypes.Structure):
    """rusage_info_v2 (libproc): the fields up to the footprint's highest."""
    _fields_ = [('uuid', ctypes.c_uint8 * 16)] + [(name, ctypes.c_uint64) for name in (
        'user_time', 'system_time', 'pkg_idle_wkups', 'interrupt_wkups', 'pageins', 'wired_size', 'resident_size',
        'phys_footprint', 'proc_start_abstime', 'proc_exit_abstime', 'child_user_time', 'child_system_time',
        'child_pkg_idle_wkups', 'child_interrupt_wkups', 'child_pageins', 'child_elapsed_abstime', 'diskio_bytesread',
        'diskio_byteswritten')]


libproc = ctypes.CDLL('/usr/lib/libproc.dylib')


def memory(pid: int) -> tuple[float, float, float] | None:
    """A process's memory in MB: its footprint (what Activity Monitor shows), its resident size, and what it has
    written to disk; None once it's gone."""
    usage = RUsage()
    if libproc.proc_pid_rusage(pid, 2, ctypes.byref(usage)) != 0:
        return None
    return usage.phys_footprint / 2**20, usage.resident_size / 2**20, usage.diskio_byteswritten / 2**20


def slope(samples: list[tuple[float, float]]) -> float | None:
    """MB a minute, the least-squares line through (seconds, MB)."""
    if len(samples) < 3:
        return None
    n = len(samples)
    mean_t = sum(t for t, _ in samples) / n
    mean_m = sum(m for _, m in samples) / n
    spread = sum((t - mean_t) ** 2 for t, _ in samples)
    return 60 * sum((t - mean_t) * (m - mean_m) for t, m in samples) / spread if spread else None


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument('--band', choices=('quiet', 'busy'), default='busy', help='the band the stand-in sweeps')
    parser.add_argument('--minutes', type=float, default=30)
    parser.add_argument('--out', required=True, help='a folder for what it measures')
    parser.add_argument('--sample', type=float, default=10, help='seconds between looks at the memory')
    parser.add_argument('--heap-at', default='', help='minutes into the recording to list the heap at (5,15,29)')
    parser.add_argument('--heap-after', action='store_true', help='the heap listed once the GIF is made too')
    parser.add_argument('--window-hold', default='60',
                        help='the window\'s peak hold, kept for GIFs: seconds a level holds (0: until cleared), or '
                             '"off" for no window\'s work at all')
    parser.add_argument('--peak-hold', type=float, help='the recording\'s own hold: seconds (none: until cleared)')
    parser.add_argument('--reads', action='store_true', help='every sweep\'s levels read meanwhile (waitscan, data 2)')
    parser.add_argument('--speed', type=float, default=20, help='the GIF\'s speed')
    parser.add_argument('--measure', type=float, default=0.53, help='seconds the stand-in measures a sweep')
    parser.add_argument('--rate', type=int, default=600_000, help='bytes a second the stand-in draws at')
    parser.add_argument('--seed', type=int, default=1, help='which sweeps the stand-in makes up')
    parser.add_argument('--hello-wait', type=float, default=600,
                        help='seconds to wait for the session to begin, past the usual two minutes (the Mac\'s text '
                             'recognition prepares itself for a new build once, slowly on a busy Mac)')
    parser.add_argument('--binary', default=os.path.join(work, '.build', 'release', 'tinysa-screen'),
                        help='a debug build of tinysa-screen (an optimized one: swift build -c release -Xswiftc '
                             '-DDEBUG)')
    args = parser.parse_args()
    binary = os.path.abspath(args.binary)
    built = open(binary, 'rb').read() if os.path.exists(binary) else b''
    for hook in (b'TINYSA_SCREEN_STANDIN_PORT', b'TINYSA_SCREEN_LIVE_CLI', b'TINYSA_SCREEN_WINDOW_HOLD'):
        if hook not in built:
            sys.exit(f'{binary} is not a debug build with the stand-in\'s hooks: nothing run')
    out = os.path.abspath(args.out)
    os.makedirs(out, exist_ok=True)
    try:
        run(args, binary, out)
    finally:
        stop_everything()


def run(args, binary: str, out: str) -> None:
    port_file, log = os.path.join(out, 'port'), os.path.join(out, 'standin.log')
    for stale in (port_file, log):
        if os.path.exists(stale):
            os.remove(stale)
    standin = subprocess.Popen(
        [sys.executable, '-I', os.path.join(work, 'scripts', 'standin-analyzer.py'), port_file, log,
         '--measure', str(args.measure), '--rate', str(args.rate), '--trace', args.band, '--seed', str(args.seed)],
        stdout=subprocess.DEVNULL, stderr=open(log + '.err', 'w'))
    running.append(standin)
    deadline = time.time() + 10
    while not os.path.exists(port_file):
        if standin.poll() is not None or time.time() > deadline:
            fail_now('the stand-in analyzer did not start: ' + open(log + '.err').read()[-300:])
        time.sleep(0.05)
    port = open(port_file).read().strip()

    os.environ.update({'TINYSA_SCREEN_HOME': os.path.join(out, 'home'), 'TINYSA_SCREEN_STANDIN_PORT': port,
                       'TINYSA_SCREEN_LIVE_CLI': '1', 'TINYSA_SCREEN_CLI': binary})
    if args.window_hold != 'off':
        os.environ.update({'TINYSA_SCREEN_WINDOW_WORK': '1', 'TINYSA_SCREEN_WINDOW_HOLD': args.window_hold})
    for name in ('TINYSA_SCREEN_SESSION', 'TINYSA_SCREEN_BACKGROUND'):
        os.environ.pop(name, None)
    s = tinysa_screen.Session(name='recording memory', cli=binary, wait=args.hello_wait)
    sessions.append(s)
    hello = s.open()  # after its first read of the screen's text: minutes, the first time a new build reads any
    if hello.get('app'):
        fail_now('the session went through an app, not the command line\'s own')
    deadline = time.time() + 8
    while True:
        analyzer = s.status().get('analyzer') or {}
        if analyzer.get('port') == port:
            break
        if time.time() > deadline:
            fail_now(f'the session did not connect to the stand-in ({analyzer or "no analyzer"})')
        time.sleep(0.2)
    pid = s._process.pid
    say(f'connected to the stand-in at {port}, a {args.band} band; the session is process {pid}')
    time.sleep(5)  # a few sweeps drawn

    samples: list[tuple[float, float, float, float]] = []  # seconds recorded, footprint, resident, written
    highest = [0.0]
    stop = threading.Event()
    began = time.time()
    fast = threading.Event()  # while the GIF is made: looked at four times a second

    def watch() -> None:
        # Looked at four times a second for its highest; a line every --sample seconds, each look while the GIF is made.
        with open(os.path.join(out, 'memory.csv'), 'w', buffering=1) as csv:
            csv.write('seconds,footprint_mb,highest_mb,resident_mb,written_mb\n')
            written = -args.sample
            while not stop.is_set():
                now = memory(pid)
                if now is None:
                    return
                highest[0] = max(highest[0], now[0])
                at = time.time() - began
                if fast.is_set() or at - written >= args.sample:
                    written = at
                    samples.append((at, *now))
                    csv.write(f'{at:.1f},{now[0]:.1f},{highest[0]:.1f},{now[1]:.1f},{now[2]:.1f}\n')
                stop.wait(0.25)

    before = memory(pid)
    gif = os.path.join(out, 'recording.gif')
    options = {'speed': args.speed}
    if args.peak_hold is not None:
        options['peak_hold'] = args.peak_hold
    recording = s.record_start(gif, id='long', **options)
    began = time.time()
    watcher = threading.Thread(target=watch, daemon=True)
    watcher.start()
    say(f'recording for {args.minutes:g} minutes; {before[0]:.0f} MB before it began')

    reading = threading.Event()
    reads = [0]

    def read() -> None:
        while not reading.is_set():
            try:
                s.send('waitscan 1', 'data 2')
                reads[0] += 1
            except tinysa_screen.Error as failure:
                say(f'a read failed: {failure}')
                time.sleep(1)

    reader = threading.Thread(target=read, daemon=True)
    if args.reads:
        reader.start()

    heap_at = sorted(float(x) for x in args.heap_at.split(',') if x)
    end = began + 60 * args.minutes
    told = began
    while time.time() < end:
        if s._process.poll() is not None:
            fail_now('the session ended while it recorded')
        if heap_at and time.time() >= began + 60 * heap_at[0]:
            minutes = heap_at.pop(0)
            listed = subprocess.run(['heap', '-s', str(pid)], capture_output=True, text=True)
            with open(os.path.join(out, f'heap-{minutes:g}.txt'), 'w') as fh:
                fh.write(listed.stdout or listed.stderr)
            if not args.reads:  # the screen then, for a frame's size (not beside reads: a capture takes a sweep)
                s.screenshot(os.path.join(out, f'screen-{minutes:g}.png'), peaks=False, scale=1)
        if time.time() - told >= 300 and samples:
            told = time.time()
            say(f'{(told - began) / 60:.0f} min: {samples[-1][1]:.0f} MB')
        time.sleep(1)
    reading.set()
    if args.reads:
        reader.join(30)

    at_end = samples[-1][1] if samples else 0
    fast.set()
    stopping = time.time()
    made = s.record_stop(recording)
    took = time.time() - stopping
    time.sleep(2)
    after = memory(pid)
    if args.heap_after:
        listed = subprocess.run(['heap', '-s', str(pid)], capture_output=True, text=True)
        with open(os.path.join(out, 'heap-after.txt'), 'w') as fh:
            fh.write(listed.stdout or listed.stderr)
    stop.set()
    watcher.join(5)
    closed = s.close()

    recorded = [(t, m) for t, m, _, _ in samples if t <= 60 * args.minutes]
    parts = {}
    for name, lo, hi in (('first 5 minutes', 0, 300), ('minutes 5 to 15', 300, 900), ('minutes 15 to 30', 900, 1800),
                         ('from minute 5 on', 300, 1e9), ('the last third', 40 * args.minutes, 1e9)):
        rate = slope([(t, m) for t, m in recorded if lo <= t <= hi])
        if rate is not None:
            parts[name] = round(rate, 3)
    with open(gif, 'rb') as fh:
        picture = fh.read()
    sweeps = sum(1 for line in open(log) if '"event": "sweep"' in line)
    summary = {
        'band': args.band, 'minutes': args.minutes, 'windowHold': args.window_hold, 'peakHold': args.peak_hold,
        'reads': reads[0] if args.reads else None, 'binary': binary,
        'beforeMB': round(before[0], 1), 'atEndMB': round(at_end, 1),
        'highestWhileTheGIFWasMadeMB': round(highest[0], 1),
        'afterMB': round(after[0], 1) if after else None,
        'writtenMB': round(samples[-1][3], 1) if samples else None,
        'growthMBPerMinute': parts, 'gifSeconds': round(took, 1), 'gifBytes': len(picture),
        'gifSHA256': hashlib.sha256(picture).hexdigest(), 'sweeps': sweeps,
        'reply': {k: made.get(k) for k in ('frames', 'seconds', 'from', 'labels', 'unread', 'holdSeconds', 'notes',
                                           'framesLetGo')},
        'peaks': len(made.get('peaks') or []),
        'closed': (closed or {}).get('reason'),
    }
    with open(os.path.join(out, 'summary.json'), 'w') as fh:
        json.dump(summary, fh, indent=2)
    with open(os.path.join(out, 'reply.json'), 'w') as fh:
        json.dump(made, fh, indent=1)
    say(json.dumps(summary, indent=2))
    if s._process.poll() is None:
        say(f'the session (process {pid}) is still running: ended now')


if __name__ == '__main__':
    main()
