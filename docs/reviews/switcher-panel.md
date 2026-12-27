# The switcher panel: U-01

## Round 1

One checker on Fable 5.2 and three on Opus 5.6, all at medium effort, on commit `d6a9000`. They had these
major findings, all fixed:

| Major finding | Fix |
|---|---|
| On a Mac, the UI package's own menu bar would take Command-Q and Command-H, and maybe Command-W and Command-M, before the list sees them | A patch to the UI package: panels get their Command keys |
| With the list on every display, a copy on a smaller display ran off its edges | All displays show the same rows, as many as fit on the smallest |
| The app couldn't be asked to quit, and it cancelled a logout or restart | It ends when macOS asks, and a second patch lets a logout go on |

Of the minor findings, these were fixed:

- Letting go of the button beside the panel or on another row still switched, and so did the right button.
- A panel had square corners behind its round ones.
- A long app name pushed out the title.
- With the list on the pointer's display, shortcuts that the Mac layer holds back opened it elsewhere.
- Badges weren't asked for again after the permission came, and the hidden list ignored new settings.
- Tests now cover what the checkers could break unnoticed: the engine's timer, headings, the scroll bar, what a
  new list starts with, letters without modifiers, and shortcuts registered twice.

Turned down:

- *A panel can open on the display of an earlier press when the pointer's display isn't found.* That needs a
  display that macOS hasn't reported yet, and an earlier choice is as good as any other until then.
- *Nothing in the repository measures how long drawing takes.* Speed checks on each change are C-08.

## Round 2

The same four, on commit `b550624`. Three approved. One had a major finding, which the other two on Opus 5.6 rated minor:

| Major finding | Fix |
|---|---|
| The fake Mac always said that events were waiting, so the tests woke the app when a Mac wouldn't. Without the engine's timer, all tests still passed | It says so only while some wait, and the test of the delay now fails without the timer |

These minor ones were fixed:

- When a row went away, the others moved under a pointer at rest, and the next report of it selected another row.
- Tests now also cover a larger display that has the keyboard, shortcuts registered again for nothing, a press
  left over from the last list, switchers with different rules, settings without a switcher, an empty Mac, and
  displays of equal size.
- With a heading for each app, the rows no longer repeat the app's name.
- `docs/architecture.md` says that a logout ends the app at once, so that N-04 doesn't count on more.

## Round 3

The same four, on commit `4456ecf`: all approved, no major finding. The hosted Macs built it and it connected. Before
merging, a test was added that rows under a Space's heading still name their app, and the script that copies the UI
package no longer leaves backup files behind.

Left for A-02, on a real Mac: whether the panel shows as fast as planned, and whether macOS reports the frame of a
scaled display in the same whole points as the window list.
