"""Tests of tinysa_screen.Session against its StandIn (no app, no analyzer):
python3 -m unittest discover -s integrations/python"""
import importlib.util
import os
import tempfile
import threading
import time
import unittest
from unittest import mock

import tinysa_screen
from tinysa_screen import Busy, Closed, Refused, Session, StandIn, Usage


class SessionTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp()

    def path(self, name):
        return os.path.join(self.folder, name)

    def test_a_session_begins_and_ends(self):
        stand_in = StandIn()
        with Session(name='test.py', purpose='step 1', stand_in=stand_in) as s:
            self.assertEqual(s.hello['type'], 'hello')
            self.assertEqual(s.hello['protocol'], 1)
            self.assertNotIn('holder', s.hello, 'nobody holds the analyzer')
            self.assertFalse(s.app)
            s.on_end(['menu'])
            recording = s.record_start(self.path('left.gif'))
        self.assertEqual(s.closed['event'], 'session.closed')
        self.assertEqual(s.closed['reason'], 'ended')
        self.assertEqual(s.closed['onEnd'], ['menu'])
        self.assertEqual(s.closed['files'], [self.path('left.gif')], 'a recording left running is saved')
        self.assertTrue(os.path.exists(self.path('left.gif')))
        self.assertTrue(recording)
        with self.assertRaises(Closed):
            s.status()
        with Session(name='test.py', purpose='step 2', hold=True, stand_in=StandIn()) as held:
            self.assertEqual(held.hello['holder']['purpose'], 'step 2', 'this session holds it')

    def test_console_commands_their_replies_and_values(self):
        with Session(stand_in=True) as s:
            replies = s.send('sweep', 'vbat')
            self.assertEqual([r['command'] for r in replies], ['sweep', 'vbat'])
            self.assertEqual(replies[0]['reply'], '902000000 928000000 450')
            self.assertIsNotNone(replies[1]['t0'])
            self.assertEqual(s.values('rbw', 'sweeptime', 'nonsense'),
                             {'rbw': '300kHz', 'sweeptime': '535ms', 'nonsense': None})
            with self.assertRaises(Refused) as refused:
                s.send('vbat', 'nonsense', 'version')
            self.assertEqual(refused.exception.code, 'refused')
            self.assertEqual([r['command'] for r in refused.exception.reply['replies']], ['vbat', 'nonsense'],
                             'up to the one refused')
            kept = s.send('vbat', 'nonsense', 'version', keep_going=True)
            self.assertEqual([r.get('code') for r in kept], [None, 'refused', None])

    def test_sweeps_one_after_another(self):
        stand_in = StandIn(peak_point=100)
        with Session(stand_in=stand_in) as s:
            sweeps = list(s.sweeps(count=3))
        self.assertEqual([sweep.n for sweep in sweeps], [1, 2, 3])
        self.assertEqual(len(sweeps[0].levels), 450)
        self.assertEqual(max(sweeps[0].levels), -40.0)
        self.assertEqual(sweeps[0].levels.index(-40.0), 100)
        self.assertLessEqual(sweeps[0].t0, sweeps[0].t1)
        self.assertEqual(stand_in.sent[:2], ['waitscan 1', 'data 2'], 'the live trace, each sweep')

    def test_failures_are_exceptions_by_their_code(self):
        stand_in = StandIn()
        stand_in.replies['sweep'] = {'ok': False, 'code': 'busy', 'retry': True, 'error': 'other.py holds the tinySA',
                                     'holder': {'name': 'other.py'}}
        with Session(stand_in=stand_in) as s:
            with self.assertRaises(Busy) as busy:
                s.sweep(902_000_000, 928_000_000)
            self.assertTrue(busy.exception.retry)
            self.assertEqual(busy.exception.reply['holder']['name'], 'other.py')
            self.assertIn('[busy]', str(busy.exception))
            with self.assertRaises(Usage):
                s.request('dance')
            self.assertIsInstance(tinysa_screen.error_for({'code': 'keypad'}), tinysa_screen.Keypad)
            self.assertIsInstance(tinysa_screen.error_for({'code': 'something new'}), tinysa_screen.Error)

    def test_events_to_handlers_and_the_queue(self):
        stand_in = StandIn()
        wanted = threading.Event()
        with Session(stand_in=stand_in) as s:
            s.on('hold.wanted', lambda event: wanted.set())
            seen = []
            s.on('*', seen.append)
            stand_in.emit('hold.wanted', by='window')
            stand_in.emit('analyzer.gone', reason='usb')
            self.assertTrue(wanted.wait(2))
            events = s.events(timeout=2)
            self.assertEqual(next(events)['event'], 'hold.wanted')
            gone = next(events)
            self.assertEqual((gone['event'], gone['reason'], gone['seq']), ('analyzer.gone', 'usb', 2))
        self.assertEqual([e['event'] for e in seen], ['hold.wanted', 'analyzer.gone', 'session.closed'])

    def test_requests_from_several_threads_are_answered_by_ref(self):
        stand_in = StandIn(sweep_seconds=0.2)
        with Session(stand_in=stand_in) as s:
            recording = s.record_start(self.path('beside.gif'))
            later = s.record_stop_later(recording)
            swept = s.send('waitscan 1', 'data 2')  # meanwhile
            stopped = later.result(timeout=5)
            self.assertEqual(stopped['file'], self.path('beside.gif'))
            self.assertEqual(len(swept), 2)
            answers = []
            threads = [threading.Thread(target=lambda: answers.append(s.values('rbw'))) for _ in range(5)]
            for thread in threads:
                thread.start()
            for thread in threads:
                thread.join(5)
            self.assertEqual(answers, [{'rbw': '300kHz'}] * 5)

    def test_the_restart_the_stand_in_keeps_state(self):
        stand_in = StandIn()
        with Session(stand_in=stand_in) as s:
            s.send('pause')
            self.assertEqual(s.send('status')[0]['reply'], 'Paused')
            s.send('menu 1')
            self.assertEqual(s.send('status')[0]['reply'], 'Resumed')
            s.sweep(2_400_000_000, 2_483_500_000)
            self.assertEqual(s.sweep()['sweep']['start'], 2_400_000_000)
            shot = s.screenshot(self.path('shot.png'))
            self.assertTrue(os.path.exists(shot['file']))
            gif = s.record(self.path('quick.gif'), seconds=0.1)
            self.assertTrue(os.path.exists(gif['file']))
            self.assertEqual(s.peaks()['peaks'][0]['level'], -40.0)

    def test_the_stand_in_takes_what_the_firmware_takes(self):
        script_setup = ['menu', 'trace dBm', 'trace reflevel auto', 'trace scale 10', 'sweep 902000000 928000000 450',
                       'ext_gain -20', 'attenuate 0', 'rbw auto', 'trace 1 view on', 'calc 1 off', 'trace 2 view on',
                       'trace 2 freeze off', 'calc 2 off', 'calc 2 maxd', 'marker 1 off', 'menu 6 3', 'save 0']
        with Session(stand_in=True) as s:
            replies = s.send(*script_setup)
            self.assertEqual([r['reply'] for r in replies], [''] * len(script_setup), 'each taken: just the prompt')
            with self.assertRaises(Refused):
                s.send('nonsense 1')

    def test_a_keypad_and_the_analyzer_going(self):
        stand_in = StandIn()
        with Session(stand_in=stand_in) as s:
            stand_in.keypad = True
            self.assertEqual(s.send('status')[0]['reply'], 'Resumed', 'status answers under a keypad')
            with self.assertRaises(tinysa_screen.Keypad) as keypad:
                s.send('data 2')
            self.assertTrue(keypad.exception.retry)
            # The firmware runs these in its sweep thread, which the keypad keeps: each refused, vbat among them.
            for line in ('vbat', 'sweep', 'trace', 'rbw', 'calc 2', 'attenuate 0', 'menu 1', 'pause'):
                with self.assertRaises(tinysa_screen.Keypad, msg=line):
                    s.send(line)
            # waitscan and wait would wait for a sweep that doesn't come.
            for line in ('waitscan 1', 'wait'):
                with self.assertRaises(tinysa_screen.Keypad, msg=line):
                    s.send(line)
            # Its shell answers its own commands all the same.
            for line in ('status', 'version', 'info', 'marker', 'frequencies', 'ext_gain', 'trigger auto', 'help'):
                self.assertNotIn('code', s.send(line)[0], line)
            self.assertEqual(len(s.send('frequencies')[0]['reply'].split()), 450)
            with self.assertRaises(Refused):
                s.send('nonsense')  # a command it doesn't know: "nonsense?", keypad or not
            s.escape()
            self.assertEqual(len(s.send('data 2')[0]['reply'].split()), 450, 'escape closed it')
            self.assertEqual(s.send('vbat')[0]['reply'], '4259 mV')
            stand_in.go(reason='lent', note='The tinySA is lent to tinysa.py.')
            with self.assertRaises(tinysa_screen.Unavailable):
                s.send('vbat')
            stand_in.come_back()
            self.assertTrue(s.send('vbat'))
            events = [e['event'] for e in s.events(timeout=1)]
            self.assertEqual(events[:2], ['analyzer.gone', 'analyzer.back'])
        stand_in = StandIn()
        stand_in.peaks = [{'frequency': 915_000_000, 'level': -35.5}, {'frequency': 920_000_000, 'level': -50.0}]
        with Session(stand_in=stand_in) as s:
            recording = s.record_start(self.path('peaks.gif'))
            stopped = s.record_stop(recording)
            self.assertEqual([(p['frequency'], p['level'], p['number']) for p in stopped['peaks']],
                             [(915_000_000, -35.5, 1), (920_000_000, -50.0, 2)])
            self.assertEqual(s.peaks()['peaks'][0]['frequency'], 915_000_000)

    def test_which_peaks_count_by_name(self):
        """peaks, follow and screenshot take min_height and relative_height, sent as the protocol's minHeight and
        relativeHeight (0 too: no relative height). Left out, they aren't sent, and Settings › Peaks decides."""
        with Session(stand_in=StandIn()) as s:
            with mock.patch.object(s, '_send_line', wraps=s._send_line) as sending:
                s.peaks(seconds=1, min_height=8, relative_height=50)
                s.follow(events=True, min_height=10)
                s.unfollow()
                s.screenshot(self.path('shot.png'), relative_height=0, label_overflow=False, theme='light')
                s.peaks()
            sent = [call.args[0] for call in sending.call_args_list]
        rule = [{key: line[key] for key in ('minHeight', 'relativeHeight') if key in line} for line in sent]
        self.assertEqual(rule, [{'minHeight': 8, 'relativeHeight': 50}, {'minHeight': 10}, {}, {'relativeHeight': 0},
                                {}])
        self.assertTrue(sent[1]['follow'])
        self.assertEqual([line.get('labelOverflow') for line in sent], [None, None, None, False, None])
        self.assertEqual([line.get('theme') for line in sent], [None, None, None, 'light', None])

    def test_text_sets_an_open_keypads_value_and_closes_it(self):
        """`text VALUE` as firmware v1.4-109 to v1.4-345 takes it (main.c cmd_text, in its shell's own thread): under a
        keypad it's answered, sets the value and closes the keypad. With no keypad open it sets the last keypad's value
        all the same, and the next keypad opened closes at once, unset."""
        stand_in = StandIn()
        with Session(stand_in=stand_in) as s:
            stand_in.keypad = True
            self.assertNotIn('code', s.send('text 915M')[0], 'answered under the keypad')
            self.assertFalse(stand_in.keypad, 'the keypad closed')
            self.assertEqual(stand_in.typed, ['915M'])
            self.assertEqual(len(s.send('data 2')[0]['reply'].split()), 450, 'sweeping again')
            s.send('text')  # no value: nothing done
            s.send('text 1 2')  # two: nothing done
            self.assertEqual(stand_in.typed, ['915M'])
            s.send('text 52')  # no keypad open: set all the same, and left pending
            self.assertEqual(stand_in.typed, ['915M', '52'])
            stand_in.keypad = True
            self.assertFalse(stand_in.keypad, 'the next keypad closed at once')
            stand_in.keypad = True
            self.assertTrue(stand_in.keypad, 'the one after it stays open')

    def test_the_stand_in_takes_the_firmwares_commands_and_only_those(self):
        """A command of v1.4-333's table is taken, as the firmware takes it (measure, restart and channel were answered
        "measure?" and the like), and a word the table lacks is refused as the firmware refuses it (avg, and dfu, whose
        reset is `reset dfu`)."""
        with Session(stand_in=StandIn()) as s:
            for line in ('measure', 'restart', 'channel 1', 'touchtest', 'if1', 'line', 'text'):
                self.assertNotIn('code', s.send(line)[0], line)
            for line in ('avg', 'dfu'):
                with self.assertRaises(Refused, msg=line):
                    s.send(line)

    def test_both_stand_ins_go_by_the_firmwares_threads(self):
        """What a keypad stops is what the firmware runs in its sweep thread: the commands with CMD_WAIT_MUTEX in
        v1.4-333's command table (main.c at commit 347a1df), capture aside. vbat is one of them. The rest are its
        shell's own. This module's StandIn and the stand-in analyzer of the live checks
        (scripts/standin-analyzer.py) both go by that table, so a program's test and a live check see the same."""
        sweep_thread = {
            'freq', 'data', 'scan', 'hop', 'scanraw', 'zero', 'sweep', 'touchcal', 'touchtest', 'pause', 'restart',
            'resume', 'recall', 'trace', 'channel', 'measure', 'usart', 'usart_cfg', 'capture', 'ui', 'vbat',
            'actual_freq', 'freq_corr', 'attenuate', 'level', 'sweeptime', 'rbw', 'mode', 'spur', 'avoid', 'lna',
            'direct', 'ultra', 'selftest', 'calc', 'menu', 'sd_list', 'sd_read', 'sd_delete', 'fwupdate',
        }
        shell = {
            'version', 'reset', 'time', 'dac', 'sweep_voltage', 'nf', 'saveconfig', 'clearconfig', 'dump',
            'frequencies', 'gamma', 'abort', 'test', 'wait', 'waitscan', 'repeat', 'status', 'caloutput', 'save',
            'trigger', 'marker', 'line', 'refresh', 'touch', 'release', 'vbat_offset', 'help', 'info', 'color', 'if',
            'if1', 'lna2', 'agc', 'leveloffset', 'levelchange', 'modulation', 'load', 'ext_gain', 'output', 'deviceid',
            'correction', 'text', 'remark', 'usbdisk', 'threads',
        }
        self.assertFalse(sweep_thread & shell)
        self.assertEqual(StandIn.KNOWN, sweep_thread | shell, 'every command of the table known, and nothing else')
        self.assertEqual(StandIn.SHELL, shell)
        self.assertEqual(StandIn.SWEEP_THREAD, sweep_thread - {'capture'})
        self.assertIn('vbat', StandIn.KEYPAD_STOPS)
        self.assertFalse(StandIn.UNDER_KEYPAD & StandIn.KEYPAD_STOPS)
        self.assertEqual(StandIn.UNDER_KEYPAD, StandIn.KNOWN - sweep_thread - {'waitscan', 'wait'} | {'capture'})
        script = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'scripts', 'standin-analyzer.py')
        if not os.path.exists(script):
            self.skipTest('scripts/standin-analyzer.py comes with the repository only')
        spec = importlib.util.spec_from_file_location('standin_analyzer', script)
        analyzer = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(analyzer)
        self.assertFalse(analyzer.SHELL & sweep_thread, 'none of the sweep thread\'s answered as the shell\'s')
        self.assertFalse(shell - analyzer.SHELL, 'each of the shell\'s answered as the shell\'s')
        self.assertEqual(StandIn.SHELL, analyzer.SHELL, 'both stand-ins answer the same commands as the shell\'s')
        for word in sorted(sweep_thread | shell):
            refused_there = word not in analyzer.SHELL and word != 'capture'
            self.assertEqual(word in StandIn.SWEEP_THREAD, refused_there, word)

    def test_marks_in_a_recording(self):
        with Session(stand_in=True) as s:
            recording = s.record_start(self.path('marked.gif'))
            s.mark('antenna 2 on')
            s.mark('antenna 2 off')
            with self.assertRaises(Usage):
                s.mark('  ')
            stopped = s.record_stop(recording)
        self.assertEqual([m['text'] for m in stopped['marks']], ['antenna 2 on', 'antenna 2 off'])

    def test_a_recording_that_starts_clean(self):
        stand_in = StandIn()
        with Session(stand_in=stand_in) as s:
            made = s.record(self.path('clean.gif'), 0, clean_start=True)
            self.assertEqual(made['tracesCleared'], [2])
            self.assertTrue(made['quiet'])
            began = s.request('record-start', output=self.path('now.gif'), id='now', clean_start=True, quiet_for=0)
            self.assertEqual(began['tracesCleared'], [2])
            self.assertNotIn('quiet', began, 'no quiet spell waited for')
            s.record_stop('now')
            began = s.request('record-start', output=self.path('at-once.gif'), id='at-once', clean_start=True,
                              quiet_wait=0)
            self.assertNotIn('quiet', began, 'no time to wait for one')
            s.record_stop('at-once')
            stand_in.keypad = True
            refused = s.request('record-start', output=self.path('keypad.gif'), id='keypad', clean_start=True)
            self.assertNotIn('tracesCleared', refused)
            self.assertIn('keypad', refused['notes'][0])
            stand_in.keypad = False
            s.record_stop('keypad')
            plain = s.record(self.path('plain.gif'), 0)
            self.assertNotIn('tracesCleared', plain)
        self.assertEqual([r['command'] for r in stand_in.clean_starts],
                         ['record', 'record-start', 'record-start', 'record-start'])
        self.assertEqual(stand_in.clean_starts[1]['quietFor'], 0, 'in the protocol\'s spelling')

    def test_find_cli(self):
        old = os.environ.get('TINYSA_SCREEN_CLI')
        os.environ['TINYSA_SCREEN_CLI'] = '/x/tinysa-screen'
        try:
            self.assertEqual(tinysa_screen.find_cli(), '/x/tinysa-screen')
        finally:
            if old is None:
                del os.environ['TINYSA_SCREEN_CLI']
            else:
                os.environ['TINYSA_SCREEN_CLI'] = old


@unittest.skipUnless(os.environ.get('TINYSA_SCREEN_CLI') and os.environ.get('TINYSA_SCREEN_HOME'),
                     'set TINYSA_SCREEN_CLI (a debug build) and TINYSA_SCREEN_HOME (a stand-in feeder\'s home)')
class RealCommandLineTests(unittest.TestCase):
    """Through a real `tinysa-screen send --stdin` (a debug build in a home of its own, a stand-in feeder there)."""

    def test_a_real_session(self):
        with Session(name='python check') as s:
            self.assertEqual(s.hello['type'], 'hello')
            self.assertTrue(s.status()['ok'])
            with self.assertRaises(Usage) as wrong:
                s.request('status', colour='red')
            self.assertEqual(wrong.exception.field, 'colour')
            recording = s.record_start(os.path.join(tempfile.mkdtemp(), 'real.gif'))
            time.sleep(1)
            self.assertTrue(s.record_stop(recording)['ok'])
        self.assertEqual(s.closed['reason'], 'ended')


if __name__ == '__main__':
    unittest.main()
