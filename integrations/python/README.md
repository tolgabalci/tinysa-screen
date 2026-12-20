# Python helpers

`tinysa_screen.py` works alongside tinySA Screen from Python 3.9 or later on macOS (the Mac's own `python3` will do), with the standard library only. Copy it
next to your script, or add this folder to `PYTHONPATH`. It also comes with the app, the same version as it:
`tinysa-screen version --json` says where (`"python"`).

- `Session(name, purpose=, hold=, show=, close_after=, wait=, cli=)`: a session
  ([docs/SESSIONS.md](../../docs/SESSIONS.md)), the way to work with the analyzer through tinySA Screen, with its
  window open or closed:
  - `send(*commands)`: console commands, and their replies. `values(*settings)` reads settings back.
  - `sweeps(count)`: each sweep's levels, with its times. `sweep(start, stop)` reads the span, or sets it.
  - `record_start` and `record_stop` (or `record_stop_later`, its GIF made beside the work that follows), `record`,
    `capture`, `screenshot`, `peaks`, `follow` and `unfollow`, `clear_peaks`. `clean_start=True` starts a recording
    with nothing from before ([Starting clean](../../docs/COMMAND-LINE.md#starting-clean)). `theme='light'` makes a light
    GIF or screenshot, as in `s.screenshot('screen.png', theme='light')`: `'light'`, `'dark'` (the default) or
    `'window'` ([Light or dark](../../docs/COMMAND-LINE.md#light-or-dark)).
  - `take_hold` and `let_go`, `on_end`, `set_purpose`, `mark`, `picture`, `escape`, `status`, `version`.
  - `request(command, ...)`: any request, and its reply. `submit` sends one and gives its reply to come, a `Future`.
  - Failures are exceptions named by their code (`Busy`, `Held`, `Keypad`, `Refused`…; `retry` says whether to try
    again). A request made after the session has ended, or still waiting as it ends, raises `Closed`. Events go to
    handlers (`on('hold.wanted', …)`) or a queue (`events()`).
  - `Session(stand_in=True)` answers in-process like an analyzer on firmware v1.4-333 would, for your program's tests
    with neither the app nor an analyzer (`StandIn`: set `replies[command]` to answer as given, and `emit(event)` to
    send one; `keypad`, `go()` and `come_back()`, `typed`, `peaks`, `data()`, `sent`, `clean_starts`). With `keypad`
    set, it refuses what the firmware refuses while a keypad is open, the commands of its sweep thread (`data`,
    `sweep`, `trace`, `vbat`…), and answers the shell's own (`status`, `marker`, `frequencies`, `version`…). Its parts
    named with an underscore are its own, and change between versions: don't override or call them.
  - `cli=`, or `$TINYSA_SCREEN_CLI`, names the `tinysa-screen` it runs. Without either, it's the one on the `PATH`, or
    the app's.

- `borrow(name)`: use the tinySA for a `with` block while tinySA Screen is open.
- `Feeder(name)`: keep the tinySA in your program and show its screen in tinySA Screen's window; with `taps=True` the
  window's clicks come back as taps, typed on the analyzer by `pass_taps(live)` (made to be `LiveScreen.picture`'s
  `between`). `lend_requested()` names a program asking to borrow the analyzer (tinySA Screen itself, to set a span):
  lend it. With `markers=True` you follow the window's choice of the analyzer's own markers: `markers_wanted()` reads
  it, `markers_stamp()` changes each time the window writes it (apply it again then), `markers_done(on)` says what you
  did (again each time you hold the analyzer after a lend, before its first
  picture: until then the feeder says "on").
- `Console()`: the tinySA's USB console (found by its USB name), with `cmd()` and `screen_png()`.
- `LiveScreen(console)`: the analyzer's screen as it is drawn while it sweeps on its own, for a picture of every sweep
  (`picture()`, `png()`), with commands between sweeps (`cmd()`); `sweep_on(console)` starts the analyzer sweeping
  with its traces kept (`resume` would start its max holds over).
- `ask(command, ...)`: asks the open app to record a GIF (`'record'`), save the seconds it keeps (`'capture'`), save a
  screenshot, or say what it sees (`'status'`).

`example_borrow.py`, `example_feeder.py` and `example_record.py` show them, and run as they are.
`test_tinysa_screen.py` and `test_session.py` test them without a tinySA: `python3 -m unittest discover -s integrations/python`. The protocols
themselves are in [docs/INTEGRATION.md](../../docs/INTEGRATION.md) and [docs/COMMAND-LINE.md](../../docs/COMMAND-LINE.md),
for other languages.
