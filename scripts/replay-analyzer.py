"""A recorded tinySA on a pseudo-terminal: plays back what a real analyzer sent, as a debug build's byte log kept it
(TINYSA_SCREEN_BYTE_LOG: a JSON line each, {"t": seconds, "in" or "out": the bytes in hex}), for the app's own session
to take in place of USB (TINYSA_SCREEN_STANDIN_PORT), as scripts/standin-analyzer.py stands in for one. Where the stand-in
behaves as the firmware's source says, this one is the firmware as a tinySA Ultra+ ZS406 on v1.4-345 ran it: its AUTO
reference level, its menus, its keypads, its restarts, with their timing.

    python3 -I scripts/replay-analyzer.py LOG.jsonl[.deflate] PORT_FILE [--speed 1] [--wait 10] [--events FILE]
    python3 -I scripts/replay-analyzer.py --selftest

It writes the pseudo-terminal's path to PORT_FILE, then plays the log in order. What the analyzer sent ("in") comes at
its time after the command before it. A command the log has ("out") is waited for: the program must type a line whose
first word is the same (`data 2` for `data 2`, `marker` for `marker 1 on`), up to --wait seconds, and the time runs on
from when it did. A line the program types that the log doesn't have next is answered with nothing, and said. Each of
these is a JSON line in --events (default: standard error), and the last says how many were matched, missed and
unexpected, so a check can tell where the program and the recording parted.
"""
import argparse
import json
import os
import select
import sys
import termios
import threading
import time
import tty
import zlib


def load(path):
    data = open(path, 'rb').read()
    if path.endswith('.deflate'):
        data = zlib.decompress(data)
    entries = []
    for line in data.decode('utf-8').splitlines():
        line = line.strip()
        if not line:
            continue
        j = json.loads(line)
        if 'in' in j:
            entries.append((j['t'], 'in', bytes.fromhex(j['in'])))
        elif 'out' in j:
            entries.append((j['t'], 'out', bytes.fromhex(j['out'])))
    entries.sort(key=lambda e: e[0])
    return entries


def commands(entries):
    """The log with the program's bytes joined into its typed lines: (t, 'out', line) once each line ends."""
    out = []
    typed = b''
    for t, kind, data in entries:
        if kind == 'in':
            out.append((t, 'in', data))
            continue
        typed += data
        while True:
            ends = [i for i in (typed.find(b'\r'), typed.find(b'\n')) if i >= 0]
            if not ends:
                break
            end = min(ends)
            line = typed[:end].strip()
            typed = typed[end + 1:]
            if line:
                out.append((t, 'out', line.decode('latin-1')))
    return out


class Replay:
    def __init__(self, entries, speed=1.0, wait=10.0, events=None):
        self.entries = commands(entries)
        self.speed = speed
        self.wait = wait
        self.events = events or sys.stderr
        self.master, slave = os.openpty()
        tty.setraw(slave)
        attrs = termios.tcgetattr(slave)
        attrs[3] &= ~termios.ECHO
        termios.tcsetattr(slave, termios.TCSANOW, attrs)
        self.slave = slave
        self.path = os.ttyname(slave)
        self.typed = b''
        self.lines = []
        self.counts = {'matched': 0, 'missed': 0, 'unexpected': 0, 'sent': 0}

    def note(self, **event):
        event['at'] = round(time.time(), 6)
        self.events.write(json.dumps(event) + '\n')
        self.events.flush()

    def read(self, timeout):
        ready, _, _ = select.select([self.master], [], [], max(timeout, 0))
        if not ready:
            return
        try:
            data = os.read(self.master, 4096)
        except OSError:
            return
        self.typed += data
        while True:
            ends = [i for i in (self.typed.find(b'\r'), self.typed.find(b'\n')) if i >= 0]
            if not ends:
                break
            end = min(ends)
            line = self.typed[:end].strip()
            self.typed = self.typed[end + 1:]
            if line:
                self.lines.append(line.decode('latin-1'))

    def wait_for(self, command):
        word = command.split()[0]
        deadline = time.time() + self.wait
        while True:
            while self.lines:
                line = self.lines.pop(0)
                if line.split()[0] == word:
                    self.counts['matched'] += 1
                    return True
                self.counts['unexpected'] += 1
                self.note(event='unexpected', line=line, waiting_for=command)
            left = deadline - time.time()
            if left <= 0:
                self.counts['missed'] += 1
                self.note(event='missed', command=command)
                return False
            self.read(min(left, 0.05))

    def play(self):
        self.note(event='ready', port=self.path, entries=len(self.entries))
        start = time.time()
        base = self.entries[0][0] if self.entries else 0
        for t, kind, data in self.entries:
            if kind == 'out':
                self.wait_for(data)
                start, base = time.time(), t  # the time runs on from the program's command
                continue
            due = start + (t - base) / self.speed
            while time.time() < due:
                self.read(due - time.time())
            os.write(self.master, data)
            self.counts['sent'] += len(data)
        # The program's last lines, after the recording's end, are said too.
        end = time.time() + 0.2
        while time.time() < end:
            self.read(0.05)
        for line in self.lines:
            self.counts['unexpected'] += 1
            self.note(event='unexpected', line=line, waiting_for=None)
        self.note(event='done', **self.counts)
        return self.counts


def selftest():
    """Plays a small log and checks what a program reading the port gets: the reply only after its command."""
    t = 1_796_000_000.0
    log = [
        {'t': t, 'in': b'ch> '.hex()},
        {'t': t + 0.1, 'out': b'version\r'.hex()},
        {'t': t + 0.15, 'in': b'version\r\ntinySA4_v1.4-345\r\nch> '.hex()},
        {'t': t + 0.3, 'out': b'status\r'.hex()},
        {'t': t + 0.32, 'in': b'status\r\nResumed\r\nch> '.hex()},
    ]
    entries = [(e['t'], 'in' if 'in' in e else 'out', bytes.fromhex(e.get('in') or e.get('out'))) for e in log]

    class Quiet:
        def __init__(self):
            self.lines = []

        def write(self, s):
            self.lines.append(s)

        def flush(self):
            pass

    events = Quiet()
    replay = Replay(entries, speed=1.0, wait=2.0, events=events)
    result = {}
    thread = threading.Thread(target=lambda: result.update(replay.play()))
    thread.start()
    port = os.open(replay.path, os.O_RDWR | os.O_NOCTTY)
    got = b''

    def take(seconds):
        nonlocal got
        end = time.time() + seconds
        while time.time() < end:
            ready, _, _ = select.select([port], [], [], 0.05)
            if ready:
                got += os.read(port, 4096)

    take(0.3)
    assert got == b'ch> ', got
    os.write(port, b'bogus\r')
    take(0.2)
    assert got == b'ch> ', 'nothing for a line the log does not have next'
    os.write(port, b'version\r')
    take(0.3)
    assert b'tinySA4_v1.4-345' in got and b'Resumed' not in got, got
    os.write(port, b'status\r')
    take(0.3)
    thread.join(5)
    assert b'Resumed' in got, got
    assert result == {'matched': 2, 'missed': 0, 'unexpected': 1, 'sent': len(b''.join(e[2] for e in entries if e[1] == 'in'))}, result
    os.close(port)
    print('replay-analyzer self-test passed')
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('log', nargs='?')
    parser.add_argument('port_file', nargs='?')
    parser.add_argument('--speed', type=float, default=1.0)
    parser.add_argument('--wait', type=float, default=10.0)
    parser.add_argument('--events')
    parser.add_argument('--selftest', action='store_true')
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    if not args.log or not args.port_file:
        parser.error('a byte log and a file for the port are needed')
    events = open(args.events, 'a') if args.events else None
    replay = Replay(load(args.log), speed=args.speed, wait=args.wait, events=events)
    with open(args.port_file, 'w') as f:
        f.write(replay.path)
    counts = replay.play()
    return 0 if counts['missed'] == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
