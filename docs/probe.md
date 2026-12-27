# What the probe found

`probe/` runs 22 checks of the Mac calls that the plan depends on. Every check worked on all three macOS
versions, on December 27, 2026, on GitHub's hosted Macs (Apple Silicon virtual machines).

Each run of the `check` workflow makes a new report for each version, on the run's summary page and in its
downloads. To run it on another Mac, use `build/probe` after `tools/check-mac.sh`.

| Check | macOS 15.8.3 | macOS 26.7.3 | macOS 27.0.1 |
|---|---|---|---|
| Permission: Accessibility | works | works | works |
| Permission: watch input | works | works | works |
| Permission: send input | works | works | works |
| Windows: list an app's windows | works | works | works |
| Windows: number of a listed window (private) | works | works | works |
| Windows: find windows that the list leaves out (private) | works | works | works |
| Windows: reports of changes | works | works | works |
| Raise: one exact window (private) | works | works | works |
| Raise: public fallback | works | works | works |
| Spaces: list them (private) | works | works | works |
| Spaces: which one a window is on (private) | works | works | works |
| Spaces: windows on them (private) | works | works | works |
| Shortcuts: numbers of the four macOS shortcuts (private) | works | works | works |
| Shortcuts: switch them off and on (private) | works | works | works |
| Input: watch modifier keys | works | works | works |
| Input: drop key presses | works | works | works |
| Input: drop scrolling | works | works | works |
| Input: watch trackpad gestures | works | works | works |
| Input: which app holds Secure Input | works | works | works |
| Dock: badges | works | works | works |
| Windows: minimize and restore | works | works | works |
| Windows: close | works | works | works |

## What it settles

- **Hosted Macs pass on Accessibility.** A program started by the workflow has the Accessibility
  permission, and may watch and send input. So N-01 to N-04 can be tested with real windows there, not
  only compiled.
- **Raising one exact window takes both steps.** The private calls name the window and give it the
  keyboard, but the window only came to the front after the Accessibility raise action. The public
  fallback works too.
- **The macOS shortcut numbers** are 1 for Command-Tab, 2 for Command-Shift-Tab, 27 for Command-Backquote
  and 64 for Command-Space. All four switch off and on again.
- **Left and right modifier keys** are told apart by the key code of the change. The flags of the made-up
  key press didn't carry the side.
- **Windows that the normal list leaves out** can be reached by element number, the way that windows on
  other Spaces need.
- **Dropping key presses and scrolling** works with a watch that may change events. The plan only counted
  on watches that listen.

## What it can't settle

These need Jason's Mac, in A-01:

- Trackpad touches. The watch starts, but a hosted Mac has no trackpad, so nothing shows that finger
  positions arrive.
- More than one Space or display. The hosted Macs have one of each.
- The permission as a person grants it, and macOS 27.3, which changed how. There is no hosted 27.3.
- Real key presses. The checks send made-up ones.
- Speed.
