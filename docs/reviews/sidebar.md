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
