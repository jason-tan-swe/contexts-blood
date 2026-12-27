# The top-edge gesture: C-06

## Round 1

One checker on Fable 5.2 and three on Opus 5.6, all at medium effort, on commit `06896bb`. One approved. The
others had these major findings, both fixed:

| Major finding | Fix |
|---|---|
| What the first finger did before the second one landed counted, so a tap could switch windows, and a good slide could be cancelled | The slide is measured from where the fingers are when the last one lands |
| When macOS stopped the trackpad watch, nothing asked for it again | The Mac layer restarts it, which the bridge contract now says. If it can't, the core asks again with the next list, on waking up and with new settings |

These minor ones were fixed too: going down again from above the start could move two items at once, one finger
could slide alone while the other rested, a finger that rested for five seconds stopped counting, with a gesture
of one finger a new touch could leave the list open, scrolling stayed held after a shortcut took the list over,
and a paused app closed the gesture's list. The generated slides now land mostly at the edges of the corners.

Turned down:

- Going past an end of the list and back moves the selection at the first step back. That is on purpose, so that
  nobody has to undo a way that did nothing.
- `GestureOptions.switcher` stays. There can be any number of switchers, so the gesture has to say which it opens.

Left for C-07, the settings file: refusing a step of 0 and a finger count that makes no sense.

## Round 2

The same four, on commit `22a7365`: all approved, no major finding. Fixed before merging: scrolling wasn't held
back when the gesture went on after a shortcut's list had come and gone, and was free too early when a shortcut
had nothing to list. One finger that slides while the other rests now gives scrolling back after two steps. More
tests hold the limits. Recorded paths and tuning are part of A-01 and A-05, on a real trackpad.
