"""A stand-in for tinySA Monitor (it follows the window's choice of the analyzer's markers, as toolkit issue #156 made
it), for checking tinySA Screen's Peaks menu without an analyzer: while the window watches it feeds a recorded screen,
with the analyzer's markers on it or not as the window's `markers` file says, and says what it did in state.json
("markers"). While the CLICK file exists it shows markers anyway and still says "off", as if one had been turned on by
a click on the window's picture. With STANDIN_DELAY=<seconds> it follows a new choice that much later, as a real
feeder takes a second or two. With STANDIN_FOLLOWS=0 it's a feeder from before 1.6.0: it says nothing of the markers
and feeds the clean screen (the marked one with STANDIN_SHOWS_MARKERS=1, its markers its own). It never opens a serial
port, and keeps to HOME's feed folder.

With a debug build, in a folder of its own so a real feeder and its analyzer are left alone:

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


def put(name: str, data: bytes) -> None:
    part = os.path.join(feed, f'.{name}.{os.getpid()}.part')
    with open(part, 'wb') as fh:
        fh.write(data)
    os.rename(part, os.path.join(feed, name))


def tell(state: str, markers: str | None) -> None:
    body = {'state': state, 'program': '', 'pid': os.getpid(), 'name': 'Stand-in Monitor', 'since': time.time(),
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
            put('screen.png', images[own_markers])
            time.sleep(0.9)
            continue
        want = wanted()
        if want != done and not changed:
            changed = time.time()
        if want != done and time.time() - changed >= delay:
            done, changed = want, 0.0
            tell('holding', 'on' if want else 'off')
            print(time.strftime('%H:%M:%S'), 'markers', 'on' if want else 'off', flush=True)
        put('screen.png', images[bool(done) or os.path.exists(click)])
        time.sleep(0.9)
finally:
    tell('stopped', None)
