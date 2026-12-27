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
