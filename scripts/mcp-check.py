"""A check of tinySA Screen's MCP server (`tinysa-screen mcp`) with no analyzer and no window: the server's JSON-RPC
from the agent's side, through the control socket of a debug build's own session (`debug-host`, the app's request
handling with no window), to a stand-in for the analyzer's firmware (scripts/standin-analyzer.py), all in a home of the
check's own. Each tool, the options' limits, the person first (Keep the tinySA to Myself, Take Back, quitting), files,
failures, progress, the protocol versions and the Mac's log. Nothing on USB, nothing on the screen.

    swift build && python3 -I scripts/mcp-check.py
"""
from __future__ import annotations

import importlib.util
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time

work = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location('live_check', os.path.join(work, 'scripts', 'live-check.py'))
lc = importlib.util.module_from_spec(spec)
arguments, sys.argv = sys.argv[1:], [sys.argv[0]]
spec.loader.exec_module(lc)
check, say = lc.check, lc.say
PEAKS = sorted((lc.frequency(point), level) for point, level in lc.PEAKS.items())


class Server:
    """A `tinysa-screen mcp` process: requests by id, the notifications it sends kept in order."""

    def __init__(self, env: dict, *flags: str):
        self.process = subprocess.Popen([lc.binary, 'mcp', *flags], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                        stderr=subprocess.PIPE, env=env, text=True, bufsize=1)
        lc.running.append(self.process)
        self.replies: dict = {}
        self.notes: list[dict] = []
        self.ready = threading.Condition()
        self.next = 1
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self) -> None:
        for line in self.process.stdout:
            try:
                message = json.loads(line)
            except ValueError:
                continue
            with self.ready:
                if 'id' in message and ('result' in message or 'error' in message):
                    self.replies[message['id']] = message
                else:
                    message['at'] = time.time()
                    self.notes.append(message)
                self.ready.notify_all()

    def send(self, message: dict) -> None:
        self.process.stdin.write(json.dumps(message) + '\n')
        self.process.stdin.flush()

    def request(self, method: str, params: dict | None = None, timeout: float = 60) -> dict | None:
        with self.ready:
            ref = self.next
            self.next += 1
        self.send({'jsonrpc': '2.0', 'id': ref, 'method': method, 'params': params or {}})
        deadline = time.time() + timeout
        with self.ready:
            while ref not in self.replies:
                left = deadline - time.time()
                if left <= 0:
                    return None
                self.ready.wait(left)
            return self.replies.pop(ref)

    def initialize(self, version: str = '2025-06-18') -> dict:
        reply = self.request('initialize', {'protocolVersion': version, 'capabilities': {},
                                            'clientInfo': {'name': 'mcp check', 'version': '1'}}) or {}
        self.send({'jsonrpc': '2.0', 'method': 'notifications/initialized'})
        return reply.get('result') or {}

    def call(self, name: str, args: dict | None = None, progress: str | None = None, timeout: float = 150) -> dict:
        params: dict = {'name': name, 'arguments': args or {}}
        if progress:
            params['_meta'] = {'progressToken': progress}
        began = time.time()
        reply = self.request('tools/call', params, timeout)
        result = (reply or {}).get('result') or {'isError': True, 'error': (reply or {}).get('error'),
                                                  'timedOut': reply is None}
        result['took'] = time.time() - began
        return result

    def tools(self) -> dict:
        return {t['name']: t for t in ((self.request('tools/list') or {}).get('result') or {}).get('tools', [])}

    def said(self, since: float, text: str) -> bool:
        with self.ready:
            return any(n.get('method') == 'notifications/message' and n['at'] >= since
                       and text in str(n.get('params', {}).get('data', '')) for n in self.notes)

    def progress(self, token: str) -> list[dict]:
        with self.ready:
            return [n['params'] for n in self.notes if n.get('method') == 'notifications/progress'
                    and n.get('params', {}).get('progressToken') == token]

    def close(self) -> None:
        try:
            self.process.stdin.close()
            self.process.wait(30)
        except (subprocess.TimeoutExpired, OSError):
            self.process.kill()


def span_of(s: 'Server') -> tuple:
    """The span the analyzer says it has now."""
    span = structured(s.call('get_span'))
    return span.get('start'), span.get('stop')


def structured(result: dict) -> dict:
    return result.get('structuredContent') or {}


def text(result: dict) -> str:
    return ' '.join(c.get('text', '') for c in result.get('content', []) if c.get('type') == 'text')


def kinds(result: dict) -> list[str]:
    return [c.get('type') for c in result.get('content', [])]


def ok(result: dict) -> bool:
    return result.get('isError') is False


def start_host(folder: str, env: dict) -> tuple[subprocess.Popen, lc.StandIn]:
    """The stand-in analyzer, and a debug build's own session behind the control socket, connected to it, live."""
    os.makedirs(folder, exist_ok=True)
    standin = lc.StandIn(folder, '--whole-sweeps', '--rate', '600000')
    env['TINYSA_SCREEN_STANDIN_PORT'] = standin.path
    began = time.time()
    host = subprocess.Popen([lc.binary, 'debug-host'], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, env=env, text=True)
    lc.running.append(host)
    if host.stdout.readline().strip() != 'ready':
        lc.fail_now(f'the debug host didn\'t start: {host.stderr.read()[:400]}')
    if not standin.wait_for(lambda e: e.get('command') == 'refresh on', 10, since=began):
        lc.fail_now('the debug host never turned the live screen on')
    known = subprocess.run(['lsappinfo', 'find', f'pid={host.pid}'], capture_output=True, text=True).stdout.strip()
    check('the debug host has no window and no Dock icon', not known, known)
    return host, standin


def run(folder: str) -> None:
    home = os.path.join(folder, 'home')
    files = os.path.join(folder, 'files')
    env = dict(os.environ, TINYSA_SCREEN_HOME=home)
    for name in ('TINYSA_SCREEN_SESSION', 'TINYSA_SCREEN_BACKGROUND', 'TINYSA_SCREEN_LIVE_CLI', 'TINYSA_SCREEN_CLI'):
        env.pop(name, None)
    host, standin = start_host(os.path.join(folder, 'a'), env)
    say(f'the debug host is live on the stand-in at {standin.path}')

    # 1. The plain server: what it says it is, its tools, each one.
    s = Server(env, '--save-to', files)
    hello = s.initialize()
    check('initialize: the protocol asked, the server named, its instructions',
          hello.get('protocolVersion') == '2025-06-18' and hello.get('serverInfo', {}).get('name') == 'tinysa-screen'
          and 'Console commands (send) are off' in hello.get('instructions', ''), json.dumps(hello)[:300])
    tools = s.tools()
    plain = {'status', 'screenshot', 'get_span', 'peaks', 'record', 'record_start', 'record_stop', 'capture_last',
             'clear_peaks', 'set_purpose', 'mark', 'read_sweeps', 'set_span', 'escape'}
    check('tools/list: the 14 tools, no send or hold', set(tools) == plain, str(sorted(set(tools) ^ plain)))
    marked = {name for name, t in tools.items() if t.get('annotations', {}).get('readOnlyHint')}
    check('read-only marked: status, screenshot, get_span and peaks', marked == {'status', 'screenshot', 'get_span',
                                                                                'peaks'}, str(sorted(marked)))
    status = s.call('status')
    check('status: the analyzer on the stand-in\'s port', ok(status)
          and (structured(status).get('analyzer') or {}).get('port') == standin.path, json.dumps(status)[:300])
    span = s.call('get_span')
    check('get_span: start, stop and points, flat', ok(span) and (structured(span).get('start'),
          structured(span).get('stop'), structured(span).get('points')) == (902_000_000, 928_000_000, 450),
          json.dumps(structured(span))[:200])
    shot = s.call('screenshot')
    file = structured(shot).get('file', '')
    check('screenshot: a PNG with the reply, its file in the server\'s folder, its span',
          ok(shot) and 'image' in kinds(shot) and file.startswith(files) and os.path.exists(file)
          and (structured(shot).get('span') or {}).get('start') == 902_000_000, json.dumps(structured(shot))[:300])
    # Another program turns the attenuation to AUTO, as recommended: the session's next screenshot follows it from what's
    # known, as a session's set-up doesn't read the analyzer mid-work, and has nothing to set up for it.
    other = subprocess.run([lc.binary, 'send', 'attenuate auto', '--name', 'another program', '--json'], env=env,
                           capture_output=True, text=True, timeout=60)
    after = s.call('screenshot')
    check('screenshot after another program\'s attenuate auto: AUTO followed, nothing set up for it',
          '"ok":true' in other.stdout.replace(' ', '') and ok(after)
          and 'Attenuation: Auto' not in (structured(after).get('setUp') or []),
          f'{other.stdout[-200:]} {json.dumps(structured(after))[:300]}')
    settled = s.call('screenshot')
    check('the screenshot after that: nothing more to set up', ok(settled) and not structured(settled).get('setUp'),
          json.dumps(structured(settled))[:200])
    sweeps = s.call('read_sweeps', {'sweeps': 3})
    listed = structured(sweeps).get('sweeps') or []
    exact = all(sorted((p['frequency'], p['level']) for p in one.get('peaks', [])) == PEAKS for one in listed)
    check('read_sweeps: 3 sweeps, each timed, its peaks from the levels', ok(sweeps) and len(listed) == 3 and exact
          and all(one['t1'] > one['t0'] > 0 for one in listed) and structured(sweeps).get('points') == 450,
          json.dumps(structured(sweeps))[:400])

    # peaks asked while a program (here the same agent) reads every sweep: from those reads, exact.
    beside: dict = {}
    reader = threading.Thread(target=lambda: beside.update(sweeps=s.call('read_sweeps', {'sweeps': 9})))
    reader.start()
    time.sleep(1.5)
    peaks = s.call('peaks', {'seconds': 4}, progress='p1')
    reader.join(60)
    got = sorted((p['frequency'], p['level']) for p in structured(peaks).get('peaks') or [])
    check('peaks beside read_sweeps: from the reads, exact', ok(peaks) and structured(peaks).get('from') == 'data'
          and got == PEAKS, json.dumps(structured(peaks))[:300])
    check('peaks beside read_sweeps: its text says the measured levels, not the screen',
          'from the measured levels' in text(peaks) and 'read from the screen' not in text(peaks), text(peaks)[-200:])
    check('peaks beside read_sweeps: in its 4 s and a few more, progress told', peaks['took'] < 9
          and len(s.progress('p1')) >= 2, f'{peaks["took"]:.1f} s, {len(s.progress("p1"))} progress')
    check('read_sweeps beside peaks: 9 sweeps', len(structured(beside.get('sweeps', {})).get('sweeps') or []) == 9)
    # With image, beside read_sweeps: one peak from the reads, the picture the app's (labelled with that one only);
    # then a level none reaches. (The stand-in's screen is a fixed picture whose live trace is noise, at times with a
    # menu over its labels: its peaks come from its levels.)
    again: dict = {}
    reader = threading.Thread(target=lambda: again.update(sweeps=s.call('read_sweeps', {'sweeps': 20})))
    reader.start()
    time.sleep(1.5)
    pictured = s.call('peaks', {'seconds': 4, 'count': 1, 'image': True})
    nothing = s.call('peaks', {'seconds': 3, 'above_dbm': 50, 'image': True})
    reader.join(90)
    picture = structured(pictured).get('file', '')
    check('peaks with image beside read_sweeps: its one peak from the reads, the app\'s picture in the server\'s folder',
          ok(pictured) and structured(pictured).get('from') == 'data' and len(structured(pictured).get('peaks') or []) == 1
          and 'image' in kinds(pictured) and picture.startswith(files) and os.path.exists(picture),
          json.dumps(structured(pictured))[:300])
    check('peaks with none at or above the level: says so, not a quiet trace, and still a picture', ok(nothing)
          and structured(nothing).get('from') == 'data' and structured(nothing).get('peaks') == []
          and 'None at or above 50.0 dBm' in text(nothing) and 'within 6 dB' not in text(nothing)
          and 'image' in kinds(nothing), json.dumps({'text': text(nothing), 'from': structured(nothing).get('from')}))
    templates = s.request('resources/templates/list') or {}
    check('resources/templates/list: an empty list', (templates.get('result') or {}).get('resourceTemplates') == [],
          json.dumps(templates)[:200])

    record = s.call('record', {'seconds': 3, 'speed': 2}, progress='r1')
    gif = structured(record).get('file', '')
    check('record: a GIF in the server\'s folder, a still, a link to it', ok(record) and gif.startswith(files)
          and os.path.exists(gif) and 'image' in kinds(record) and 'resource_link' in kinds(record),
          json.dumps({k: structured(record).get(k) for k in ('file', 'frames', 'seconds')}))
    check('record: progress while it records', len(s.progress('r1')) >= 2, str(s.progress('r1')))
    started = s.call('record_start', {'id': 'r1', 'caption': 'mcp check'})
    check('record_start: its id and file', ok(started) and structured(started).get('id') == 'r1', text(started))
    marked = s.call('mark', {'text': 'tag 2 in the field'})
    time.sleep(2)
    stopped = s.call('record_stop', {'id': 'r1', 'keyframes': 2})
    stills = [c for c in stopped.get('content', []) if c.get('type') == 'image']
    pngs = [f for f in os.listdir(files) if f.endswith('.png')]
    check('mark, then record_stop: the mark listed, a GIF and 3 stills (2 keyframes and its last frame)',
          ok(marked) and ok(stopped) and any(m.get('text') == 'tag 2 in the field' for m in
                                             structured(stopped).get('marks') or [])
          and len(stills) == 3 and len(pngs) == len(set(pngs)), json.dumps(structured(stopped))[:300])
    captured = s.call('capture_last', {'seconds': 2})
    check('capture_last: a GIF of the kept seconds', ok(captured) and os.path.exists(structured(captured).get('file', '')),
          text(captured)[:200])
    check('clear_peaks and set_purpose', ok(s.call('clear_peaks')) and ok(s.call('set_purpose', {'text': 'step 1'})))
    since = time.time()
    moved = s.call('set_span', {'start': 905_000_000, 'stop': 925_000_000})
    sent = [e.get('command') for e in standin.entries(since) if 'command' in e]
    check('set_span: the span sent to the analyzer', ok(moved) and any('905000000' in (c or '') for c in sent),
          f'{text(moved)[:120]} {sent[:6]}')
    check('set_span: read back as set', span_of(s) == (905_000_000, 925_000_000), str(span_of(s)))
    back = s.call('set_span', {'start': 902_000_000, 'stop': 928_000_000})
    check('set_span back, read back as set', ok(back) and span_of(s) == (902_000_000, 928_000_000),
          f'{text(back)[:120]} {span_of(s)}')
    escaped = s.call('escape')
    check('escape', ok(escaped), text(escaped)[:200])
    check('an unknown tool: usage', 'usage' in text(s.call('nope')))
    check('record of 0 s: usage, at least 1', 'at least 1' in text(s.call('record', {'seconds': 0})))
    check('an argument a tool doesn\'t take: usage', 'doesn\'t take it' in text(s.call('screenshot', {'x': 1})))
    check('a fraction where a whole number goes: usage', 'should be a whole number' in text(s.call('read_sweeps', {'sweeps': 1.5}))
          and 'should be a whole number' in text(s.call('peaks', {'seconds': 1, 'count': 1.5})))

    # The agent going away in the middle of a recording: it's finished and saved, then the server ends.
    leaving_files = os.path.join(folder, 'leaving')
    leaving = Server(env, '--save-to', leaving_files)
    leaving.initialize()
    leaving.send({'jsonrpc': '2.0', 'id': 999, 'method': 'tools/call',
                  'params': {'name': 'record', 'arguments': {'seconds': 5}}})
    time.sleep(1.5)
    gone_at = time.time()
    leaving.process.stdin.close()
    leaving.process.wait(90)
    gifs = [f for f in os.listdir(leaving_files) if f.endswith('.gif')] if os.path.isdir(leaving_files) else []
    check('the client gone mid-record: the GIF finished and saved, then the server ended',
          len(gifs) == 1 and os.path.getsize(os.path.join(leaving_files, gifs[0])) > 0 and time.time() - gone_at > 3,
          f'{gifs}, {time.time() - gone_at:.1f} s')

    # 2. An older protocol: text and images only, the GIF named by its path.
    old = Server(env, '--save-to', files)
    check('initialize 2025-03-26: agreed', old.initialize('2025-03-26').get('protocolVersion') == '2025-03-26')
    shown = old.call('record', {'seconds': 2})
    check('2025-03-26: no structured content, no resource link, the GIF\'s path in the text',
          shown.get('isError') is False and 'structuredContent' not in shown and 'resource_link' not in kinds(shown)
          and 'The GIF:' in text(shown), json.dumps(shown)[:300])
    old.close()

    # 3. Read-only: nothing that changes the analyzer; reading as ever.
    ro = Server(env, '--read-only', '--save-to', files)
    told = ro.initialize().get('instructions', '')
    check('--read-only instructions: the setup still applied unless reset is false',
          'no set_span, escape, send, hold or clean_start' in told and 'unless reset is false' in told, told[-300:])
    names = set(ro.tools())
    check('--read-only: no set_span, escape, send or hold; read_sweeps still there',
          not names & {'set_span', 'escape', 'send', 'hold'} and 'read_sweeps' in names, str(sorted(names)))
    refused = ro.call('set_span', {'start': 905_000_000, 'stop': 925_000_000})
    check('--read-only: set_span refused', refused.get('isError') is True and 'No tool set_span' in text(refused))
    # A clean start clears the tinySA's held traces, the person's Traces 3 and 4 too: refused, nothing sent.
    asked = time.time()
    refused = ro.call('record_start', {'clean_start': True})
    check('--read-only: clean_start refused, nothing cleared',
          refused.get('isError') is True and 'read-only' in text(refused)
          and not [e for e in standin.entries(asked) if str(e.get('command', '')).startswith('calc ')], text(refused))
    ro.close()

    # 4. Console commands and holds, the person first.
    a = Server(env, '--allow-send', '--allow-hold', '--save-to', files)
    a.initialize()
    check('--allow-send --allow-hold: send and hold listed', {'send', 'hold'} <= set(a.tools()))
    replies = structured(a.call('send', {'commands': ['sweep', 'data 2']})).get('replies') or [{}, {}]
    check('send: replies in order, data 2\'s values', len(replies) == 2 and '902000000' in replies[0].get('reply', '')
          and len(replies[1].get('values') or []) == 450, json.dumps(replies)[:300])
    check('send: touch refused', 'refused' in text(a.call('send', {'commands': ['touch 10 10']})))
    check('send: 51 commands refused, at most 50', 'at most 50' in text(a.call('send', {'commands': ['status'] * 51})))
    held = a.call('hold', {'hold': True})
    check('hold: holding', ok(held) and structured(held).get('holding') is True, text(held))
    since = time.time()
    os.kill(host.pid, signal.SIGUSR2)  # Take Back, no call running
    deadline = time.time() + 8
    while time.time() < deadline and not a.said(since, 'let go of its hold'):
        time.sleep(0.2)
    check('Take Back with no call running: let go at once', a.said(since, 'let go of its hold'),
          f'{time.time() - since:.1f} s')
    after = a.call('status')
    check('the status after: nobody holds it, the notes say it was let go', not structured(after).get('holder')
          and any('let go' in n for n in structured(after).get('notes') or []), json.dumps(structured(after))[:300])
    os.kill(host.pid, signal.SIGUSR1)  # Keep the tinySA to Myself
    time.sleep(0.5)
    waited = a.call('send', {'commands': ['sweep'], 'wait_seconds': 2})
    check('Keep: a change waits as long as asked, then held', 'held' in text(waited) and 1.5 < waited['took'] < 12,
          f'{waited["took"]:.1f} s: {text(waited)[:160]}')
    check('Keep: said in the next result\'s notes', any('keeping the tinySA' in n for n in
                                                         structured(waited).get('notes') or []),
          str(structured(waited).get('notes')))
    kept = a.call('set_span', {'start': 905_000_000, 'stop': 925_000_000}, timeout=90)
    check('Keep: set_span waits its 30 s, then held (no hang)', 'held' in text(kept) and 25 < kept['took'] < 50,
          f'{kept["took"]:.1f} s: {text(kept)[:160]}')
    os.kill(host.pid, signal.SIGUSR1)  # let go of it
    time.sleep(0.5)
    through = a.call('set_span', {'start': 905_000_000, 'stop': 925_000_000})
    check('after Keep: changes go through again', ok(through) and span_of(a) == (905_000_000, 925_000_000),
          f'{text(through)[:120]} {span_of(a)}')
    check('after Keep: set_span back', ok(a.call('set_span', {'start': 902_000_000, 'stop': 928_000_000}))
          and span_of(a) == (902_000_000, 928_000_000), str(span_of(a)))

    # 5. A stream failing before its first sweep (a keypad open on the analyzer): said at once, with why.
    os.kill(standin.process.pid, signal.SIGUSR2)
    time.sleep(0.3)
    keyed = s.call('read_sweeps', {'sweeps': 5}, timeout=120)
    os.kill(standin.process.pid, signal.SIGUSR2)
    check('read_sweeps with a keypad open: [keypad] in seconds, not after its whole wait',
          keyed.get('isError') is True and '[keypad]' in text(keyed) and keyed['took'] < 15,
          f'{keyed["took"]:.1f} s: {text(keyed)[:200]}')
    time.sleep(0.5)
    check('read_sweeps once the keypad is closed', ok(s.call('read_sweeps', {'sweeps': 1})))

    # 6. The person quits the app: the next call goes to open it again, as a first call does. A check opens no app in
    # its own home, so here the call says that, and the calls go on once the host is back.
    host.stdin.close()
    host.wait(40)
    time.sleep(1)
    quit_ = s.call('get_span', timeout=30)
    check('after a quit: the call goes to open the app again', quit_.get('isError') is True
          and 'none is opened for a check' in text(quit_) and quit_['took'] < 10,
          f'{quit_["took"]:.1f} s: {text(quit_)[:200]}')
    host, standin = start_host(os.path.join(folder, 'b'), env)
    back = s.call('get_span')
    check('open again: the calls go on', ok(back), text(back)[:200])
    for server in (s, a):
        server.close()
    host.stdin.close()
    host.wait(40)

    # 7. The Mac's log: each call with the client's name and how it went.
    logged = subprocess.run(['/usr/bin/log', 'show', '--last', '10m', '--style', 'compact', '--predicate',
                             'subsystem == "io.github.tolgabalci.tinysa-screen" AND category == "mcp"'],
                            capture_output=True, text=True).stdout
    check('the Mac\'s log: the calls, by name, with how they went', 'mcp check called status {}: ok' in logged
          and 'mcp check called nope {}: failed (usage)' in logged, logged[-400:])


def main() -> None:
    built = open(lc.binary, 'rb').read() if os.path.exists(lc.binary) else b''
    if b'debug-host: only' not in built:
        sys.exit(f'{lc.binary} is not a debug build with debug-host (swift build): nothing run')
    if lc.debug_processes():
        sys.exit('a debug tinysa-screen is running already: nothing run\n' + '\n'.join(lc.debug_processes()))
    # In /tmp: the control socket sits in the home's Library/Caches/tinySA Screen, and a Unix socket's path can't pass
    # 104 bytes (the system's temporary folder is too deep).
    folder = tempfile.mkdtemp(prefix='tsa-mcp-', dir='/tmp')
    try:
        run(folder)
    finally:
        lc.stop_everything()
    left = lc.debug_processes()
    check('nothing left running', not left, '; '.join(left))
    if not lc.problems:
        shutil.rmtree(folder, ignore_errors=True)
    say('PASS' if not lc.problems else f'FAIL {lc.problems} (files in {folder})')
    sys.exit(0 if not lc.problems else 1)


if __name__ == '__main__':
    main()
