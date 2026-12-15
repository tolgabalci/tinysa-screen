"""Tests for tinysa_screen.py that need no tinySA: a socket pair stands in for its console.

    python3 -m unittest discover -s integrations/python
"""
import contextlib
import json
import os
import select
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import types
import unittest
import zlib
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tinysa_screen  # noqa: E402
from tinysa_screen import Feeder, LiveScreen, sweep_on  # noqa: E402

WIDTH, HEIGHT = 480, 320


def region(kind, x, y, w, h, body):
    return kind + struct.pack('<hhhh', x, y, w, h) + body + b'ch> '


class FakeConsole:
    """The parts of Console that LiveScreen uses, answering as a sweeping tinySA Ultra with a black screen."""

    def __init__(self, fd, replies=None):
        self.fd = fd
        self.replies = replies or {}
        self.sent = []

    def screen_size(self):
        return WIDTH, HEIGHT

    def cmd(self, line, timeout=10):
        self.sent.append(line)
        answer = self.replies.get(line, 'Resumed' if line == 'status' else '')
        return answer.pop(0) if isinstance(answer, list) else answer

    def capture(self, timeout=10):
        return bytes(WIDTH * HEIGHT * 2)

    def resync(self):
        pass


def answer(analyzer, line, extra=b''):
    """Answers one command on the analyzer's side of the socket pair: its echo, `extra`, the prompt."""
    got = b''
    while not got.endswith(b'\r'):
        got += analyzer.recv(100)
    assert got == (line + '\r').encode(), got
    analyzer.sendall((line + '\r\n').encode() + extra + b'ch> ')


class LiveScreenTests(unittest.TestCase):
    def setUp(self):
        self.ours, self.analyzer = socket.socketpair()
        self.ours.setblocking(False)
        helper = threading.Thread(target=answer, args=(self.analyzer, 'refresh on'))
        helper.start()
        self.live = LiveScreen(FakeConsole(self.ours.fileno()))
        helper.join()

    def tearDown(self):
        self.ours.close()
        self.analyzer.close()

    def pixel(self, x, y):
        at = (y * WIDTH + x) * 2
        return bytes(self.live.pixels[at : at + 2])

    @contextlib.contextmanager
    def console_clock(self, due, start=1000.0):
        """Runs the block on a clock of the test's own, the regions in `due` ((when, bytes), in order) coming when it
        says. Timed for real, the moments these tests are about move on a busy machine (a CI runner), where this
        program can be held up for tens of milliseconds."""
        clock = [start]
        wall = time.time()
        real_select = select.select

        def console_select(readers, writers, errors, timeout=None):
            """Waits as a console does: until the next region comes (sent then), else the whole timeout."""
            ready, _, _ = real_select(readers, [], [], 0)
            if ready:
                return ready, [], []
            if due and due[0][0] <= clock[0] + (timeout or 0):
                clock[0] = max(clock[0], due[0][0])
                self.analyzer.sendall(due.pop(0)[1])
                return real_select(readers, [], [], 1)
            clock[0] += timeout or 0
            return [], [], []

        with mock.patch.object(tinysa_screen.time, 'monotonic', lambda: clock[0]), \
                mock.patch.object(tinysa_screen.time, 'time', lambda: wall + clock[0] - start), \
                mock.patch.object(tinysa_screen.select, 'select', console_select):
            yield clock

    def feed(self, data, piece=None):
        piece = piece or len(data)
        for i in range(0, len(data), piece):
            self.analyzer.sendall(data[i : i + piece])
            end = time.monotonic() + 0.01
            while time.monotonic() < end:
                self.live._read(0.002)

    def test_regions_in_pieces_of_any_size(self):
        stream = region(b'bulk\r\n', 10, 20, 2, 2, bytes(range(8))) + region(b'fill\r\n', 0, 0, 3, 1, b'\xab\xcd')
        for piece in (1, 2, 3, 5, 7, 13, 64):
            with self.subTest(piece=piece):
                self.live.pixels[:] = bytes(len(self.live.pixels))
                self.feed(stream, piece)
                self.assertEqual([self.pixel(10, 20), self.pixel(11, 20), self.pixel(10, 21), self.pixel(11, 21)],
                                 [b'\x00\x01', b'\x02\x03', b'\x04\x05', b'\x06\x07'])
                self.assertEqual([self.pixel(x, 0) for x in range(4)], [b'\xab\xcd'] * 3 + [b'\x00\x00'])
                self.assertEqual(self.live.damaged, 0)

    def test_a_keypads_value_line_is_cleared_past_its_digits(self):
        # Recorded on a tinySA Ultra+ (v1.4-345), 4 then 5 typed on FREQUENCY > CENTER's keypad: the line after the
        # digits is cleared with fills that run 4 rows past the screen's bottom, which its LCD clips.
        fixtures = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'Tests', 'TinySAKitTests',
                                'Fixtures')
        with open(os.path.join(fixtures, 'stream-keypad-v1.4-345.bin'), 'rb') as f:
            self.feed(f.read(), 1024)
        self.assertEqual({self.pixel(x, y) for x in range(100, 479) for y in range(292, 320)}, {b'\xff\xff'})
        self.assertEqual(self.live.damaged, 0)
        # Further past it, or a bulk past it, isn't what the firmware sends: damaged.
        good = region(b'fill\r\n', 0, 0, 1, 1, b'\x01\x01')
        self.feed(region(b'fill\r\n', 64, 292, 415, 33, b'\x12\x34') + good)
        self.feed(region(b'bulk\r\n', 0, 318, 1, 3, bytes(6)) + good)
        self.assertEqual(self.live.damaged, 2)
        self.assertEqual(self.pixel(64, 319), b'\xff\xff')

    def test_a_reply_between_regions(self):
        extra = region(b'fill\r\n', 0, 0, 1, 1, b'\x01\x02') + b'-7.0e+01\r\n' + region(b'fill\r\n', 1, 0, 1, 1,
                                                                                          b'\x03\x04') + b'-6.5e+01\r\n'
        helper = threading.Thread(target=answer, args=(self.analyzer, 'data 2', extra))
        helper.start()
        self.assertEqual(self.live.cmd('data 2', timeout=2), '-7.0e+01\n-6.5e+01')
        helper.join()
        self.assertEqual(self.pixel(1, 0), b'\x03\x04')

    def test_an_echo_inside_a_region_is_skipped_and_counted(self):
        hit = region(b'bulk\r\n', 4, 5, 2, 1, b'\x55\x66\x77\x88')
        self.feed(region(b'bulk\r\n', 0, 5, 2, 1, b'\x11\x22\x33\x44') + hit[:16] + b'data 1\r\n' + hit[16:]
                  + region(b'fill\r\n', 8, 5, 1, 1, b'\x99\xaa'), 4)
        self.assertEqual([self.pixel(0, 5), self.pixel(4, 5), self.pixel(8, 5)],
                         [b'\x11\x22', b'\x00\x00', b'\x99\xaa'])
        self.assertEqual(self.live.damaged, 1)
        self.assertEqual(bytes(self.live._text), b'')  # the rest of the damaged region isn't taken for a reply

    def test_a_reply_after_a_damaged_region_is_kept(self):
        hit = region(b'bulk\r\n', 4, 5, 2, 1, b'\x55\x66\x77\x88')
        self.feed(hit[:16] + b'xx' + hit[16:])
        helper = threading.Thread(target=answer, args=(self.analyzer, 'marker 1 off'))
        helper.start()
        self.assertEqual(self.live.cmd('marker 1 off', timeout=2), '')
        helper.join()

    def test_a_picture_once_the_burst_pauses(self):
        burst = b''.join(region(b'fill\r\n', x, 0, 1, 1, b'\x01\x01') for x in range(20))
        with self.console_clock([(1000.05, burst)]) as clock:
            asked = time.time()
            self.assertTrue(self.live.picture(2))
            self.assertGreaterEqual(clock[0] - 1000.0, 0.05 + 0.05)  # the burst, then a pause as long as `settle`
            self.assertAlmostEqual(self.live.drawn, asked + 0.05, delta=0.001)  # when its last region came
            self.assertFalse(self.live.picture(0.2))  # nothing more drawn

    def test_bytes_waiting_after_a_delay_are_read_before_the_burst_ends(self):
        self.feed(region(b'fill\r\n', 0, 9, 1, 1, b'\x01\x01'))
        self.analyzer.sendall(region(b'fill\r\n', 1, 9, 1, 1, b'\x02\x02'))  # came while this program was busy
        time.sleep(0.08)
        self.assertTrue(self.live.picture(1))
        self.assertEqual(self.pixel(1, 9), b'\x02\x02')

    def test_a_pause_inside_a_burst_lengthens_the_wait_for_its_end(self):
        due = [(1000.2, region(b'fill\r\n', 0, 8, 1, 1, b'\x01\x01')),
               (1000.23, region(b'fill\r\n', 1, 8, 1, 1, b'\x02\x02'))]
        with self.console_clock(due):
            self.assertTrue(self.live.picture(3))
        self.assertEqual(self.pixel(1, 8), b'\x02\x02')
        self.assertGreater(self.live.settle, 0.07)  # three times the 30 ms pause
        self.assertLessEqual(self.live.settle, 0.12)

    def test_between_runs_while_nothing_is_drawn_and_keeps_the_wait_open(self):
        busy = [True, True]
        calls = []

        def between():
            calls.append(1)
            return busy.pop(0) if busy else False

        self.live._last_byte = 0.0  # nothing has come for long: the console is quiet
        with self.console_clock([]) as clock:
            self.assertFalse(self.live.picture(0.1, between=between))
            waited = clock[0] - 1000.0
        self.assertGreaterEqual(len(calls), 3)
        self.assertGreater(waited, 0.1)  # each busy call started the wait over

    def test_a_header_off_the_screen_is_skipped(self):
        self.feed(b'bulk\r\n' + struct.pack('<hhhh', 470, 0, 32, 32) + region(b'fill\r\n', 2, 2, 1, 1, b'\x07\x08'))
        self.assertEqual(self.pixel(2, 2), b'\x07\x08')
        self.assertEqual(self.live.damaged, 1)

    def test_the_png_has_the_screens_colours(self):
        self.feed(region(b'fill\r\n', 0, 0, 1, 1, b'\xf8\x00') + region(b'fill\r\n', 1, 0, 1, 1, b'\x07\xe0'))
        png = self.live.png()
        self.assertEqual(png[:8], b'\x89PNG\r\n\x1a\n')
        width, height = struct.unpack('>II', png[16:24])
        self.assertEqual((width, height), (WIDTH, HEIGHT))
        at, idat = 8, b''
        while at < len(png):
            n, kind = struct.unpack('>I4s', png[at : at + 8])
            if kind == b'IDAT':
                idat += png[at + 8 : at + 8 + n]
            at += 12 + n
        first_row = zlib.decompress(idat)[: 1 + 3 * WIDTH]
        self.assertEqual(first_row[1:7], bytes([255, 0, 0, 0, 255, 0]))  # pure red, then pure green


class SweepOnTests(unittest.TestCase):
    def test_a_paused_analyzer_is_started_by_its_menu(self):
        console = FakeConsole(-1, {'status': ['Paused', 'Resumed']})
        sweep_on(console)
        self.assertEqual(console.sent, ['status', 'menu 1', 'status'])

    def test_a_sweeping_analyzer_is_left_alone(self):
        console = FakeConsole(-1, {'status': ['Resumed']})
        sweep_on(console)
        self.assertEqual(console.sent, ['status'])

    def test_firmware_without_status_is_left_alone(self):
        console = FakeConsole(-1, {'status': ['status?']})
        sweep_on(console)
        self.assertEqual(console.sent, ['status'])

    def test_a_menu_that_doesnt_start_it_is_an_error(self):
        console = FakeConsole(-1, {'status': ['Paused', 'Paused']})
        with self.assertRaises(RuntimeError):
            sweep_on(console)


class FeederTests(unittest.TestCase):
    def test_a_picture_is_dated_when_its_screen_was_drawn(self):
        with tempfile.TemporaryDirectory() as folder:
            original = tinysa_screen.FEED_FOLDER
            tinysa_screen.FEED_FOLDER = folder
            try:
                Feeder('tests').picture(b'png', made=1792000000.25)
                self.assertAlmostEqual(os.path.getmtime(os.path.join(folder, 'screen.png')), 1792000000.25, places=3)
            finally:
                tinysa_screen.FEED_FOLDER = original


class FeederLendingAndMarkersTests(unittest.TestCase):
    """A feeder lends the analyzer to a program that asks (tinySA Screen, to set a span) and follows the window's
    choice of the analyzer's own markers."""

    def setUp(self):
        self.folder = tempfile.mkdtemp()
        self.original = (tinysa_screen.FEED_FOLDER, tinysa_screen.BORROW_FILE)
        tinysa_screen.FEED_FOLDER = self.folder
        tinysa_screen.BORROW_FILE = os.path.join(self.folder, 'busy')
        self.feeder = Feeder('Monitor', markers=True)

    def tearDown(self):
        tinysa_screen.FEED_FOLDER, tinysa_screen.BORROW_FILE = self.original
        shutil.rmtree(self.folder)

    def state(self):
        with open(os.path.join(self.folder, 'state.json')) as fh:
            return json.load(fh)

    def watch(self):
        with open(os.path.join(self.folder, 'watching'), 'w'):
            pass

    def test_a_program_that_asks_is_named(self):
        self.assertIsNone(self.feeder.lend_requested())
        sleeper = subprocess.Popen(['sleep', '30'])
        self.addCleanup(sleeper.kill)
        with open(tinysa_screen.BORROW_FILE, 'w') as fh:
            fh.write(f'{sleeper.pid} tinySA Screen\n')
        self.assertEqual(self.feeder.lend_requested(), 'tinySA Screen')
        sleeper.kill()
        sleeper.wait()
        self.assertIsNone(self.feeder.lend_requested(), 'A program that has ended')

    def test_the_windows_choice_of_markers(self):
        self.assertTrue(self.feeder.markers_wanted(), "No window: the markers are the feeder's")
        self.watch()
        self.assertTrue(self.feeder.markers_wanted(), 'No choice written: on, as before')
        with open(os.path.join(self.folder, 'markers'), 'w') as fh:
            fh.write('off\n')
        self.assertFalse(self.feeder.markers_wanted())
        with open(os.path.join(self.folder, 'markers'), 'w') as fh:
            fh.write('on\n')
        self.assertTrue(self.feeder.markers_wanted())

    def test_what_it_did_is_said_while_holding(self):
        self.feeder.state('holding')
        self.assertNotIn('markers', self.state(), 'Nothing done yet')
        self.feeder.markers_done(False)
        self.assertEqual(self.state()['markers'], 'off')
        self.feeder.markers_done(True)
        self.assertEqual(self.state()['markers'], 'on')
        self.feeder.state('lent', 'tinySA Screen')
        self.assertNotIn('markers', self.state(), 'Not at the analyzer while it lends it')

    def test_holding_again_after_a_lend_it_says_on_until_done(self):
        self.feeder.state('holding')
        self.feeder.markers_done(False)
        self.feeder.state('lent', 'record.py')
        self.feeder.state('holding')
        self.assertEqual(self.state()['markers'], 'on', 'The other program may have left markers on')
        self.feeder.markers_done(False)
        self.assertEqual(self.state()['markers'], 'off', 'Said again once applied')

    def test_each_writing_of_the_choice_is_told_apart(self):
        self.assertIsNone(self.feeder.markers_stamp(), 'No choice written')
        path = os.path.join(self.folder, 'markers')

        def write(word):  # as the window does: a new file put in place
            part = path + '.part'
            with open(part, 'w') as fh:
                fh.write(word + '\n')
            os.replace(part, path)

        write('off')
        first = self.feeder.markers_stamp()
        write('on')
        write('off')
        self.assertNotEqual(self.feeder.markers_stamp(), first, 'Off again, but written since: applied again')

    def test_a_feeder_that_doesnt_follow_says_nothing(self):
        feeder = Feeder('Other')
        feeder.markers_done(False)
        self.assertNotIn('markers', self.state())


class FeederTapsTests(unittest.TestCase):
    """The window's clicks for a feeder that passes them on: the `taps` file, read like a log that starts over."""

    def setUp(self):
        self.folder = tempfile.mkdtemp()
        self.original = tinysa_screen.FEED_FOLDER
        tinysa_screen.FEED_FOLDER = self.folder
        self.path = os.path.join(self.folder, 'taps')
        self.feeder = Feeder('tests', taps=True)

    def tearDown(self):
        tinysa_screen.FEED_FOLDER = self.original
        shutil.rmtree(self.folder, ignore_errors=True)

    def add(self, text):
        with open(self.path, 'a') as fh:
            fh.write(text)

    def new_file(self, text=''):
        """The app starting a new file, in one step (another inode)."""
        part = self.path + '.part'
        with open(part, 'w') as fh:
            fh.write(text)
        os.replace(part, self.path)

    def commands(self):
        return [tap.command for tap in self.feeder.taps()]

    def test_the_state_says_whether_it_passes_taps_on(self):
        self.feeder.state('holding')
        with open(os.path.join(self.folder, 'state.json')) as fh:
            self.assertIs(json.load(fh)['taps'], True)
        Feeder('other').state('holding')
        with open(os.path.join(self.folder, 'state.json')) as fh:
            self.assertIs(json.load(fh)['taps'], False)

    def test_clicks_from_before_are_old_and_lines_are_read_whole(self):
        now = time.time()
        self.add(f'touch 1 2 {now:.3f}\n')
        self.assertEqual(self.commands(), [])  # there before the first look
        self.add(f'touch 3 4 {now:.3f}\nrelease 3 4 ')
        self.assertEqual(self.commands(), ['touch 3 4'])
        self.add(f'{now:.3f}\n')
        self.assertEqual(self.commands(), ['release 3 4'])
        self.assertEqual(self.commands(), [])

    def test_a_new_file_is_read_from_its_start(self):
        self.new_file()
        self.commands()
        now = time.time()
        self.add(f'touch 1 1 {now:.3f}\nrelease 1 1 {now:.3f}\n')
        self.assertEqual(self.commands(), ['touch 1 1', 'release 1 1'])
        self.new_file(f'touch 5 6 {now:.3f}\n')
        self.assertEqual(self.commands(), ['touch 5 6'])

    def test_a_file_that_comes_after_the_first_look_is_all_new(self):
        self.assertEqual(self.commands(), [])
        self.add(f'touch 7 8 {time.time():.3f}\n')
        self.assertEqual(self.commands(), ['touch 7 8'])

    def test_old_clicks_are_left_out_but_never_the_release_of_a_touch_down(self):
        self.commands()
        now = time.time()
        self.add(f'touch 1 2 {now - 60:.3f}\nrelease 1 2 {now - 60:.3f}\n')
        self.assertEqual(self.commands(), [])  # clicked while it couldn't be passed on
        self.add(f'touch 3 4 {now:.3f}\n')
        self.assertEqual(self.commands(), ['touch 3 4'])
        self.add(f'release 3 4 {now - 60:.3f}\n')
        self.assertEqual(self.commands(), ['release 3 4'])
        # Counted in state.json, in the state last said, so the window can say the click didn't reach the analyzer.
        with open(os.path.join(self.folder, 'state.json')) as fh:
            said = json.load(fh)
        self.assertEqual(said['tapsDropped'], 1)
        self.assertEqual(said['state'], 'holding')

    def test_a_touch_left_down_is_released(self):
        self.commands()
        self.add(f'touch 9 9 {time.time():.3f}\n')
        clock = [1000.0]
        with mock.patch.object(tinysa_screen.time, 'monotonic', lambda: clock[0]):
            self.assertEqual(self.commands(), ['touch 9 9'])
            clock[0] += tinysa_screen.TAP_HELD - 1
            self.assertEqual(self.commands(), [])
            clock[0] += 2
            self.assertEqual(self.commands(), ['release 9 9'])
            self.assertEqual(self.commands(), [])

    def test_passing_them_on_keeps_a_long_press_long(self):
        self.commands()
        now = time.time()
        self.add(f'touch 10 20 {now:.3f}\ntouch 12 20 {now + 0.3:.3f}\nrelease 12 20 {now + 0.7:.3f}\n')
        typed, waits = [], []
        live = types.SimpleNamespace(cmd=typed.append)
        with mock.patch.object(tinysa_screen.time, 'sleep', waits.append):
            self.assertTrue(self.feeder.pass_taps(live))
        self.assertEqual(typed, ['touch 10 20', 'touch 12 20', 'release 12 20'])
        self.assertEqual(len(waits), 1)  # read together: the release waits as long as the button was held
        self.assertAlmostEqual(waits[0], 0.7, delta=0.05)
        self.assertFalse(self.feeder.pass_taps(live))  # nothing new, nothing down

    def test_passing_them_on_keeps_two_quick_clicks_apart(self):
        self.commands()
        now = time.time()
        self.add(f'touch 10 20 {now:.3f}\nrelease 10 20 {now + 0.4:.3f}\n'
                 f'touch 10 20 {now + 0.5:.3f}\nrelease 10 20 {now + 0.9:.3f}\n')
        typed, waits = [], []
        live = types.SimpleNamespace(cmd=typed.append)
        with mock.patch.object(tinysa_screen.time, 'sleep', waits.append):
            self.assertTrue(self.feeder.pass_taps(live))
        self.assertEqual(typed, ['touch 10 20', 'release 10 20', 'touch 10 20', 'release 10 20'])
        # Read together: each release waits as long as its button was held, and the second press as long after the
        # first release as it was clicked, so the analyzer sees two clicks, not one long press.
        self.assertEqual(len(waits), 3)
        for wait, expected in zip(waits, [0.4, 0.1, 0.4]):
            self.assertAlmostEqual(wait, expected, delta=0.05)

    def test_a_touch_down_keeps_it_busy_until_released_before_letting_go(self):
        self.commands()
        self.add(f'touch 1 2 {time.time():.3f}\n')
        typed = []
        live = types.SimpleNamespace(cmd=typed.append)
        self.assertTrue(self.feeder.pass_taps(live))
        self.assertTrue(self.feeder.pass_taps(live))  # still down: the analyzer waits for the release
        self.feeder.release_touch(live)
        self.assertEqual(typed, ['touch 1 2', 'release 1 2'])
        self.assertFalse(self.feeder.pass_taps(live))


if __name__ == '__main__':
    unittest.main()
