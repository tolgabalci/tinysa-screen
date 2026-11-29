"""A program that keeps the tinySA and feeds its screen to tinySA Screen, a picture of every sweep, and passes the
window's clicks on to the analyzer as taps. It lends the analyzer to a program that asks for it (tinySA Screen itself,
to set a span or the analyzer's markers), and follows the window's choice of the analyzer's own markers: all off while
the window shows its own peaks. Here it only watches; a monitor or a logger would read its measurements where the
comment says. Run it, then open tinySA Screen: the window shows the analyzer's screen (`tinysa-screen status` says
"Pictures from example_feeder.py"), a click on the picture taps the tinySA, and Band and Custom Span set its span.
Control-C stops it, and tinySA Screen takes the analyzer itself.

    python3 example_feeder.py
"""
import signal
import time

from tinysa_screen import Console, Feeder, LiveScreen, sweep_on

stopping = False


def stop(*_):
    global stopping
    stopping = True


signal.signal(signal.SIGINT, stop)
signal.signal(signal.SIGTERM, stop)


def markers_as_wanted(feeder, console):
    """Every marker off while the window shows its own peaks; three markers on the highest peaks when it chose the
    analyzer's own markers, each following its peak, as tinySA Screen puts them on over USB."""
    wanted = feeder.markers_wanted()
    if wanted:
        for n in (1, 2, 3):
            for command in (f'marker {n} on', f'marker {n} trace 1', f'marker {n} delta off', f'marker {n} tracking on'):
                console.cmd(command)
        console.cmd('marker 1 peak')
    else:
        for n in range(1, 9):
            console.cmd(f'marker {n} tracking off')  # a marker turned on again later stays where it's put
        console.cmd('marker off')  # all eight, in one redraw
    feeder.markers_done(wanted)


# The feeder first: seeing it, tinySA Screen lets go of the analyzer, and Console() waits until it has.
with Feeder('example_feeder.py', taps=True, markers=True) as feeder:
    print('Feeding tinySA Screen; Control-C stops.')
    while not stopping:
        with Console() as tinysa:
            feeder.state('holding')
            sweep_on(tinysa)  # sweeping on its own, whatever it was left doing
            live = None
            wanted = None
            try:
                while not stopping and not feeder.lend_requested():
                    if not feeder.watched():  # no one watching: no pictures, the screen needn't stream
                        if live:
                            feeder.release_touch(live)
                            live.stop()
                            live = None
                        time.sleep(0.5)
                        continue
                    # The window's choice, followed between sweeps, and before the first picture after a lend: the
                    # program it was lent to may have left markers on. Again each time the window writes it, the same
                    # word or not (it can change and change back between two looks, a marker clicked on meanwhile).
                    choice = (feeder.markers_wanted(), feeder.markers_stamp())
                    if choice != wanted:
                        wanted = choice
                        markers_as_wanted(feeder, live or tinysa)
                    if live is None:
                        live = LiveScreen(tinysa)  # its screen streaming in, from a capture
                        feeder.picture(live.png(), live.drawn)
                    # The window's clicks are typed while the analyzer draws nothing; a touch down stops its sweep.
                    if not live.picture(timeout=5, between=lambda: feeder.pass_taps(live)):
                        print('No sweep drawn in 5 s: paused on the analyzer?')
                        continue
                    if live.damaged:  # a command's echo landed inside a region: part of the screen is stale
                        live.reload()
                    feeder.picture(live.png(), live.drawn)
                    # ... read your measurements here, right after a sweep: live.cmd('data 2') lists its levels (and
                    # cuts the next sweep short); with no window open, tinysa.cmd('data 2') does ...
            finally:
                if live:
                    feeder.release_touch(live)
                    live.stop()  # the analyzer goes on sweeping on its own
        # Asked for the analyzer: lent until the program that asked is done (its note gone).
        if not stopping and (borrower := feeder.lend_requested()):
            print(f'Lending the tinySA to {borrower}.')
            feeder.state('lent', borrower)
            while not stopping and feeder.lend_requested():
                time.sleep(0.5)
print('Stopped.')
