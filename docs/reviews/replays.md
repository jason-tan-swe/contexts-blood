# Session replays and speed checks (C-08), and the sidebar's settings

Four checkers at medium effort: one Fable 5.2 and three Opus 5.6. The cycle is in [review-cycle.md](../review-cycle.md).
This piece also holds the `[sidebar]` options and what the app remembers of its menu, because the sidebar and the
settings file were merged at the same time.

## Round 1

Commit `685d1b2`. One approved, three asked for changes. Major findings, all fixed:

- **An app that was quit never came back in a script,** because the player kept its own list of names. So the part of the
  Command-Tab session about clicks and the wheel ran with fewer windows, and showed nothing. Names now come from the made-up
  Mac, a step that can't happen is told, and that part has a list to compare.
- **`front` asked the switcher where the user is, not the Mac.** A switch that never reached the Mac passed. Now both have
  to agree with the script.
- **One entry leaked on every switch passed the memory check.** The limit went from 1 MB to 200 KB in 30,000 sessions.

Small ones that are fixed as well: time limits of three to five times what a step takes now, instead of up to 66 times; a
key that changes nothing has to be marked as such; numbers that make no sense, scripts without a step and titles that
two windows share are told; the memory check also starts and quits an app each time; a test that the app starts with
what it remembers; sessions for the rules of the letter jump that had none, for "best-match", for turning a list into
a search, for minimizing and hiding, and for options that are off. The default file says that ignored and paused apps
stay so with the sidebar off.

## Round 2

Commit `1ce97c1`, a round on those fixes. All four approved it. Small ones that are fixed as well: every step that can
do nothing is told; a session no longer waits for something that has happened already; a search with one or two letters
has a limit of its own; an app that is ignored twice is kept once.

Known and left as it is:

- The memory check covers the engine, not the screens, and lets one lost number of 8 bytes in a whole session pass.
- The longer searches may take as long as the target allows, which is several times what most of them take.
- The question whether keys are still held, once a second, has tests in `core` and no session.
