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
- In a list that Command holds, `w` and `command+w` are the same press. Given to two actions, the first one in the
  order of the default file counts.
- A shortcut with the modifiers of Fast Search wins over the letter, which the comment on `fast` says.

## Round 2

Commit `273afd4`. Three approved, one asked for a change, and it was fixed:

- **`--key-names` couldn't name some shortcuts that the app itself uses.** Command-W closed its window, Command-Tab went
  to macOS, and F13 and up did nothing. Now it claims every key from the Mac layer while it has the keyboard, which also
  tells keypad digits from others and works with any keyboard layout. Without the permission, it says what is missing.

Small ones that are fixed as well: `[switcher]` with one pair of brackets is told how to write it, and brings no second
mistake; a file that was wrong and is deleted is told as gone; `--help` is the program's ordinary output; tests for a
file that can't be looked at, for one that is moved away and back, and for a gesture's list that loses the keyboard.

## Round 3

Commit `ac0d733`, a round on those fixes. One approved, three asked for the same change, and it was fixed: when the
permission came while the window of `--key-names` was open, the window stopped warning, but nothing asked macOS for the
keys again. Small ones that are fixed as well: a file whose folder goes away and comes back twice doesn't bring back
the defaults; the keys for new modifiers are claimed before the old ones are let go; a gesture that names a switcher
adds nothing when the switchers can't be read; the window says that the mouse closes it; tests for all of these.

## Round 4

Commit `4bbb548`, a short round on those fixes: all four approved, no major finding. Fixed before merging: a test for the
order in which keys are claimed, and one more case of a gesture whose switchers can't be read.
