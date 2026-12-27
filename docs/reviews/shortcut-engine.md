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
