# The shortcut engine: C-03

## Round 1

One checker on Fable 5.2 and three on Opus 5.6, all at medium effort, on commit `dc75daf`. They had these
major findings, all fixed:

| Major finding | Fix |
|---|---|
| Holding W or Q down in the list closed one window or app after the other | A repeated key only moves the selection |
| When macOS refused once to take Command-Tab back, it stayed off until the app quit, and nobody was told | The engine keeps it as its own to give back, tries again at the next chance and reports it |
| Shift as the way back made a list that should stay open close when Shift was let go | A shortcut without modifiers never opens or turns into a held list |
| One missed answer about the keys made a held list ignore the release | The list keeps what holds it, and asks at least three times |

Of the minor findings, these were fixed: old news about the keys could close a list too early, Escape didn't
work while Shift was held, a refused shortcut stayed reported after it was registered again, a refused claim
wasn't reported, the same-app list closed when its app hid, and Left and Right didn't move the selection. Tests
now catch every change to the code that the checkers tried without a test failing.

Left for C-07, the settings file: clashes between the keys inside a list.

## Round 2

The same four, on commit `7fc725f`: all approved, no major finding. These minor ones were fixed before merging:

- A key that the Mac layer refused to hold back is asked for again when the settings change, and an old refusal
  says nothing about new settings.
- A macOS shortcut that the engine was refused to switch off is no longer switched on by it later.
- A failure to do what is no longer wanted isn't reported.
- Another switcher with nothing to list leaves the open list alone, and one with something shows it at once.
- `shift+f13` written out as the way back behaves like the one that is there by default.
- `left-command+right-command` is refused instead of silently meaning either side.
- The bridge contract says what the core does when a watch stops, and more tests hold what was right already.

Left for later: clashes between keys inside a list and macOS's own shortcuts (C-07), and whether a press can
arrive twice when a registered and a claimed shortcut overlap, which only a Mac can tell (N-04).

The list shows without a delay unless the settings ask for one. The requirements leave that open.
