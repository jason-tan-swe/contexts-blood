# The settings file (C-07)

Four checkers at medium effort: one Fable 5.2 and three Opus 5.6. The cycle is in [review-cycle.md](../review-cycle.md).

## Round 1

Commit `aea82aa`. One approved, three asked for changes. Major findings, all fixed:

- **A settings file that is a link was read once and never again,** because the date looked at was the link's own. Now
  it is that of the file at its end.
- **A shortcut that clashes with a default wasn't noticed** when the file left that default alone. The second of the
  two then did nothing, and nobody was told.
- **The window of `--key-names` heard no key** until the user clicked into it. It asks for the focus now, and a test
  presses keys in the window.
- **A list opened by a key without modifiers stayed on the screen** when the user clicked elsewhere, because it was
  set to switch when the keys are let go, and there are none.

Small ones that are fixed as well: a file that is empty or gone counts only at the second look, so an editor that is
saving doesn't bring back the defaults; a file that can't be read isn't taken for a missing one, and neither needs a
new version to be read again once its permissions are right; Shift or Command alone is refused for Fast Search; a mark
at the start of the file does no harm; clashes inside a list are told with the line of the key; `--check-settings`
without a file says that the defaults hold; a file that is right again is told; failed writes of the state file are
tried again; every option has its own comment; every limit has a test; the loop that follows the file has one, too.

Known and left as it is:

- `command+tab` and `command+shift+tab` can belong to two switchers. The first then has no way back with Shift, which
  the comment on `back` says.
- The window of `--key-names` goes by what a key types, so a keyboard layout other than US can mislead it.
