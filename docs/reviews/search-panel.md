# The search panel: U-02

## Round 1

One checker on Fable 5.2 and three on Opus 5.6, all at medium effort, on commit `e34c7ee`. Two of them had the
same major finding, which is fixed:

| Major finding | Fix |
|---|---|
| After Command-Space in an open Command-Tab list, what was typed got lost, and after Command-Tab in an open search, the keys of the list did nothing. The focus went to the hidden window that owns the shortcuts | The panel gets a message of its own when the search field comes or goes. A test goes from each to the other. Round 2 found that this was only half of it |

Of the minor findings, these were fixed:

- Tests now cover which keys the field gets, the marks and the scroll bar further down in the list, and the space
  bar as the key that it is on a Mac.
- A comment had moved to the wrong function.

Turned down: when a long title fits only near its end, the marked letters are cut off with the rest of the title.
Rows look the same in the list and in the search that way, and the title is still in the list for being found.

For A-03, on a real Mac: whether an input method that is composing gets Escape, Enter and the arrows first.

## Round 2

Four new checkers on commit `3de3d36`. Two approved, and two showed that the fix for the major finding worked only
in the tests:

| Major finding | Fix |
|---|---|
| The message to the panel came before the panel was drawn with the field, and only what is drawn can get the focus. The stage drew it first, the UI package's runner doesn't | The panel asks for the focus after its next frame. The stage now delivers the message as the runner does, and the test fails with the old fix |

These minor findings were fixed too: a pointer at rest could select a row when the list turned into a search under
it, and nothing tested that the panel leaves room for the field on a lower display.

For A-03, on a real Mac: Command-Tab, then Command-Space, then typing at once. The line in `main` that sends the
message is the only part of this that no test runs.

## Round 3

Four new checkers on commit `6497044`. None had a major finding, so the search panel is approved. Three of them
note that a letter typed within the same few milliseconds as Command-Space in an open list is still lost, because
the field only gets the keyboard with the next frame. The check for A-03 above covers it.
