# The permission and warning panel: U-04

## Round 1

One checker on Fable 5.2 and three on Opus 5.6, all at medium effort, on commit `c216c67`. Two approved, and two had
a major finding:

| Major finding | Fix |
|---|---|
| macOS not giving up Command-Tab, with the default settings, had no picture and no test | Both added, and the notice says what to do when trying again doesn't help |
| Two shortcuts that are the same press had no picture and no test | Both added. The settings file can't bring this up, because it reports such shortcuts as mistakes with their line |

These minor findings were fixed too:

- The advice about `replace-macos-shortcuts` could show for a shortcut that has nothing to do with it.
- "Open the settings" waited for macOS's `open`, and the shortcuts would have waited with it.
- When a second app took over blocking the keys, it was told at once instead of after ten seconds.
- An app that macOS names but the switcher doesn't know was described as one that macOS doesn't name.
- With the permission given before the first look at the Mac was complete, its notice stayed until then.
- A shortcut of macOS that stays off had the same title as one of the switcher's.
- The refusal of Fast Search's letters had no picture.
- Tests now cover: waiting for the first look, a press that comes too late, what comes back after being put away and
  what doesn't, four shortcuts at most, no notice about a password field while shortcuts are paused, and that a
  mistake made while the app runs is passed on.

Turned down:

- An app that hides the keys the whole time while it is in front, such as a terminal with secure keyboard entry,
  isn't reported. It can't be told from a password being typed, and the notice would come up at every visit.
- A word that is wider than the panel is cut off. It stays readable in the file.
- Putting away a notice about shortcuts lasts until the app ends, as `docs/architecture.md` says.
- When the settings file is deleted while its notice shows, the button does nothing. The notice goes away two looks
  later, because a missing file has no mistakes.

## Round 2

Four new checkers on commit `461bd61`. None had a major finding, so the panel is approved.

Added after it, without a change to the app: tests for a missing permission that is reported before the first look is
complete, for which of two displays the notice is on, and for the limit of four shortcuts in the notice about a
password field.

Left as they are: the advice under several shortcuts is worded for one, and "turn it off and on again" also stands
under the steps for macOS 27.3. Both are understood as they are.

For N-06: `PermissionChanged { granted: true }` should come at the start too, because only then the notice can say that
the permission was lost.

For A-03, on a real Mac: the button that opens the settings file, which no test runs.

Then `main` was merged in, with the replays and the state file. Both sides had given `app.Files` a `start`, which is one
function now, and its test checks what each side needs.
