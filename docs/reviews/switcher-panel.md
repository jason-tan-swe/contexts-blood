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
