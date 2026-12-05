"""A stand-in for a program that feeds tinySA Screen its pictures and follows the window's choice of the analyzer's
markers, for checking tinySA Screen's Peaks menu without an analyzer: while the window watches it feeds a recorded
screen, with the analyzer's markers on it or not as the window's `markers` file says, and says what it did in
state.json ("markers"). While the CLICK file exists it shows markers anyway and still says "off", as if one had been
turned on by a click on the window's picture. With STANDIN_DELAY=<seconds> it follows a new choice that much later,
as a real feeder takes a second or two. With STANDIN_FOLLOWS=0 it's a feeder from before 1.6.0: it says nothing of
the markers and feeds the clean screen (the marked one with STANDIN_SHOWS_MARKERS=1 or while CLICK exists, its
markers its own). With STANDIN_LEND=<file>, while that file exists it lends the analyzer to another program (its
state.json says "lent", no pictures); when it's gone it holds the analyzer again as such a feeder does after a lend,
starting over: it says "on", its markers showing (the other program left them on), until it reads the choice again
STANDIN_RELOAD seconds later (2 by default). A picture every STANDIN_INTERVAL seconds (0.9 by default), each dated
STANDIN_LAG seconds before it's written (0 by default), as a fast feeder's are dated when the analyzer drew them. It
never opens a serial port, and keeps to HOME's feed folder.

With a debug build, in a folder of its own so a real feeder and its analyzer are left alone. Run with no command,
.build/debug/tinysa-screen starts the app, with a window that takes the focus, runs the check once the feeder's
pictures come and quits (<out> is a folder for what it saw and its pictures). `defaults delete tinysa-screen` then
wipes the debug build's settings.

    H=$(mktemp -d); F=Tests/TinySAKitTests/Fixtures
    python3 -I scripts/standin-feeder.py $H $F/screen-915-burst.png $F/screen-915.png $H/click &
    TINYSA_SCREEN_HOME=$H TINYSA_SCREEN_LIVE_FED_CHECK=<out> TINYSA_SCREEN_LIVE_FED_MARKERS=1 \
      TINYSA_SCREEN_LIVE_FED_SKIP_SPAN=1 TINYSA_SCREEN_LIVE_FED_CLICK=$H/click .build/debug/tinysa-screen
    kill %1; defaults delete tinysa-screen
"""
from __future__ import annotations

import json
import os
import signal
import sys
import time

home, marked, clean, click = sys.argv[1:5]
feed = os.path.join(home, 'Library', 'Caches', 'tinySA Screen')
os.makedirs(feed, exist_ok=True)


def put(name: str, data: bytes, lag: float = 0) -> None:
    part = os.path.join(feed, f'.{name}.{os.getpid()}.part')
    with open(part, 'wb') as fh:
        fh.write(data)
    if lag:
        drawn = time.time() - lag
        os.utime(part, (drawn, drawn))
    os.rename(part, os.path.join(feed, name))


def tell(state: str, markers: str | None, program: str = '') -> None:
    body = {'state': state, 'program': program, 'pid': os.getpid(), 'name': 'Stand-in Monitor', 'since': time.time(),
            'taps': False}
    if markers is not None:
        body['markers'] = markers
    put('state.json', json.dumps(body).encode())


def watched() -> bool:
    try:
        return time.time() - os.path.getmtime(os.path.join(feed, 'watching')) < 3
    except OSError:
        return False


def wanted() -> bool:
    try:
        with open(os.path.join(feed, 'markers')) as fh:
            return fh.read().strip() != 'off'
    except OSError:
        return True


signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))  # killed: says "stopped" on its way out, as a feeder should
images = {True: open(marked, 'rb').read(), False: open(clean, 'rb').read()}
delay = float(os.environ.get('STANDIN_DELAY', '0'))  # seconds before it follows a new choice, as a real feeder takes
follows = os.environ.get('STANDIN_FOLLOWS', '1') != '0'
own_markers = os.environ.get('STANDIN_SHOWS_MARKERS', '0') == '1'
lend = os.environ.get('STANDIN_LEND')
reload_after = float(os.environ.get('STANDIN_RELOAD', '2'))
interval = float(os.environ.get('STANDIN_INTERVAL', '0.9'))
picture_lag = float(os.environ.get('STANDIN_LAG', '0'))
lent = False
done = None
changed = 0.0  # when the choice it hasn't followed yet came
tell('holding', None)  # nothing done with the markers yet
deadline = time.time() + 600
try:
    while time.time() < deadline:
        if not watched():
            time.sleep(0.3)
            continue
        if not follows:
            put('screen.png', images[own_markers or os.path.exists(click)], picture_lag)
            time.sleep(interval)
            continue
        if lend and os.path.exists(lend):
            if not lent:
                lent = True
                tell('lent', None, 'record.py')
                print(time.strftime('%H:%M:%S'), 'lent to record.py', flush=True)
            time.sleep(0.3)
            continue
        if lent:
            # Holding again, starting over: markers on (left so by the other program) until the choice is read again.
            lent = False
            done, changed = True, time.time() - delay + reload_after
            tell('holding', 'on')
            print(time.strftime('%H:%M:%S'), 'holding again, markers on', flush=True)
        want = wanted()
        if want != done and not changed:
            changed = time.time()
        if want != done and time.time() - changed >= delay:
            done, changed = want, 0.0
            tell('holding', 'on' if want else 'off')
            print(time.strftime('%H:%M:%S'), 'markers', 'on' if want else 'off', flush=True)
        put('screen.png', images[bool(done) or os.path.exists(click)], picture_lag)
        time.sleep(interval)
finally:
    tell('stopped', None)
