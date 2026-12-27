# Search and the letter jump: C-04, C-05

## Round 1

One checker on Fable 5.2 and three on Opus 5.6, all at medium effort, on commit `854ed2d`. One approved. The
others had these major findings, all fixed:

| Major finding | Fix |
|---|---|
| The app that the user is in counted as a match when its window wasn't in the list, as when it is minimized | The search is told which app that is |
| With Option or Control as the Fast Search key, Escape, Tab and the arrows did nothing | The keys that hold the search open don't change what a key means |
| Typing Q or W before Command was up after Command-Space quit or closed something | Window actions count only once the modifiers were up |
| An invisible mark at the start of an app's name, or a no-break space, kept its letter from working | Such marks are left out, and all kinds of spaces, dashes and quotes are compared alike |

These minor ones were fixed too: Fast Search now knows fixed letters and the keyboard language for searching, a
letter typed over selected text jumps, a space after deleting doesn't, a search shortcut held down no longer
closes the search again, the selection stays near a window that was closed, the search never waits to be shown,
long titles take a third of the time they took, and the benchmark covers them and the remembered picks. Tests now
catch every change to the code that the checkers tried without one failing.

## Round 2

The same four, on commit `13a282d`: all approved, no major finding. Fixed before merging:

- Whether Command is still down when the search opens is asked for, instead of taken from the order of the news.
- With Control-Space as the shortcut, Control-H doesn't hide an app once Control was up.
- Command with the arrows left and right moves the cursor in the search field and not the selection.
- With Fn as the Fast Search key, the arrows work, which Apple's keyboards then send as Page Up and Page Down, and
  Backspace takes the last letter back.
- Command-S in a list that isn't shown yet shows the search at once.
- A generated session mixes everything about search, and more tests hold what was right already.

## Round 3

A short round on those fixes and on the merge with the switcher panel, commit `62af6c7`: all four approved, no major
finding. Fixed before merging: when macOS doesn't answer what is held, a letter isn't taken as Command-W, and with Fn
held, Apple's keyboards send Forward Delete for Backspace. Two tests now fail without what they are there for.

Known and left as it is: with Option as the Fast Search key, characters that Option types can't be typed into the
search field, and an app such as 1Password answers to 1 and not to P, unless P is a fixed letter for it.
