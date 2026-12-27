# The sidebar: U-03

## Round 1

One checker on Fable 5.2 and three on Opus 5.6, all at medium effort, on commit `dede828`. Two of them had a major
finding, both fixed:

| Major finding | Fix |
|---|---|
| At the edge, the sidebar never got thin again on a Mac: the UI package refuses sizes under 10 points in more places than the patch covered | The patch covers all of them. `stage/windows` opens and closes the sidebar in real windows on the hosted Macs |
| When windows closed while an item's menu was open, the menu could become invisible and still work, or stand beside the wrong item | While a menu is open, the list stays as it is |

Of the minor findings, these were fixed:

- A click could switch to another window when the list changed between press and release.
- Rows moved under the pointer when a window opened or closed.
- The only app that is listed could be left out, and with it the way to undo that.
- An app without a bundle ID and with a star in its name stood for others too.
- With the Dock on the same edge, the strip would have stayed in the middle of the screen.
- After a choice low in a menu, the sidebar closes by itself, because the pointer is outside then.
- Tests now cover menus with two displays, displays of different heights, a list that gets shorter, a small
  display, the sidebar switched off under the pointer, and pausing two apps.

## Round 2

Four new checkers on commit `fca1007`. One had a major finding, which two others also saw and called minor:

| Major finding | Fix |
|---|---|
| When windows closed under a pointer low in the sidebar, or a choice in the menu took rows away, the sidebar stayed open with the pointer outside it | Whenever the list changes, the sidebar closes if the pointer is below its last row |

These minor findings were fixed too:

- The sidebar that the pointer left for another display's stayed out of date until the next change.
- A display that got much lower under the pointer hid its sidebar until the next change.
- The menu offered "Pause shortcuts" for an app that the settings pause already.
- The UI package still took a panel for 10 points wide after macOS had made it thinner.
- Tests for a list that grows down to the end of the display, and for the right button on a menu.

## Round 3

Four new checkers on commit `6765e33`. None had a major finding, so the sidebar is approved. Three of them saw that
the sidebar closed when the list changed while the pointer was between the last row and the edge. That is fixed,
and there are tests for what they could break unnoticed: a menu that is longer than the list, a menu closed without
a choice, an app that goes full screen under a menu, and a display that moves under the pointer.

Turned down: when a window is minimized by other means while its menu is open, "Minimize" brings it back. It is
rare, and the next click undoes it.
