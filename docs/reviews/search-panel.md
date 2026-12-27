# The search panel: U-02

## Round 1

One checker on Fable 5.2 and three on Opus 5.6, all at medium effort, on commit `e34c7ee`. Two of them had the
same major finding, which is fixed:

| Major finding | Fix |
|---|---|
| After Command-Space in an open Command-Tab list, what was typed got lost, and after Command-Tab in an open search, the keys of the list did nothing. The focus went to the hidden window that owns the shortcuts | The panel gets a message of its own when the search field comes or goes. A test goes from each to the other |

Of the minor findings, these were fixed:

- Tests now cover which keys the field gets, the marks and the scroll bar further down in the list, and the space
  bar as the key that it is on a Mac.
- A comment had moved to the wrong function.

Turned down: when a long title fits only near its end, the marked letters are cut off with the rest of the title.
Rows look the same in the list and in the search that way, and the title is still in the list for being found.

For A-03, on a real Mac: whether an input method that is composing gets Escape, Enter and the arrows first.
