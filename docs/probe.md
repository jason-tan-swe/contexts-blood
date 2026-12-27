# What the probe found

`probe/` runs 24 checks of the Mac calls that the plan depends on. 23 of them worked on all three macOS
versions, on December 27, 2026, on GitHub's hosted Macs (Apple Silicon virtual machines). The last one needs
a trackpad.

Each run of the `check` workflow on the hosted Macs makes a new report for each version, on the run's summary
page and in its downloads. To run it on another Mac, use `build/probe` after `tools/check-mac.sh`. It brings
the Finder and its own windows to the front, and presses a few keys.

| Check | macOS 15.8.3 | macOS 26.7.3 | macOS 27.0.1 |
|---|---|---|---|
| Permission: Accessibility | works | works | works |
| Permission: watch input | works | works | works |
| Permission: send input | works | works | works |
| Windows: list an app's windows | works | works | works |
| Windows: number of a listed window (private) | works | works | works |
| Windows: reach them by element number (private) | works | works | works |
| Windows: hear when one opens, closes, gets the keyboard or a new title | works | works | works |
| Raise: one exact window of another app (private) | works | works | works |
| Raise: the public fallback | works | works | works |
| Spaces: list them (private) | works | works | works |
| Spaces: which one a window is on (private) | works | works | works |
| Spaces: windows on them (private) | works | works | works |
| Shortcuts: numbers of the macOS shortcuts (private) | works | works | works |
| Shortcuts: switch their settings (private) | works | works | works |
| Shortcuts: macOS leaves Command-Tab alone while it is off (private) | works | works | works |
| Input: watch modifier keys | works | works | works |
| Input: drop key presses | works | works | works |
| Input: drop scrolling | works | works | works |
| Input: watch trackpad gestures | can't tell here | can't tell here | can't tell here |
| Input: which app holds Secure Input | works | works | works |
| Dock: read a badge | works | works | works |
| Spaces: reach and raise a window on another one (private) | works | works | works |
| Windows: minimize and restore | works | works | works |
| Windows: close | works | works | works |

## What it settles

- **Hosted Macs pass on Accessibility.** A program started by the workflow has the Accessibility
  permission, and may watch and send input. So N-01 to N-04 can be tested with real windows there, not
  only compiled.
- **Raising one exact window takes both steps.** From another app, the private calls bring the app forward and
  give the window the keyboard, but the window only came to the front after the Accessibility raise action.
  The public way works too: the raise action, then `NSRunningApplication`.
- **A raise can lose to an app that is still opening.** While the Finder was still opening a window, the
  helper's window got the keyboard but didn't come to the front, on all three versions. A second and a half
  later it worked. N-03 should look at what is in front afterwards, and raise again if it is wrong.
- **Windows on other Spaces** are missing from the app's own window list. They can be reached by element
  number, and the same two steps raise them and change the Space. That works both ways: to a window on the
  desktop, and from the Finder to a full-screen window. On macOS 15 and 26 a window on another Space may
  get the keyboard only after the raise action.
- **A full-screen window brings a second one**, a bar 32 to 44 points high above it. Accessibility doesn't
  list it, so N-01 takes its windows from Accessibility and not from the list of what is on the screen.
- **The macOS shortcut numbers** are 1 for Command-Tab, 2 for Command-Shift-Tab, 27 for Command-Backquote,
  60 for Control-Space and 64 for Command-Space. All five settings switch off and on again, and with
  Command-Tab's off, macOS doesn't react to the keys.
- **Left and right modifier keys** are told apart by the key code of the change, and by the flags.
- **Dropping key presses and scrolling** works with a watch that may change events. The plan only counted
  on watches that listen.

## What it can't settle

These need the owner's Mac, in A-01:

- Trackpad touches. The watch starts, but a hosted Mac has no trackpad, so nothing shows that finger
  positions arrive.
- Several displays, and Spaces that a person made. The checks use the Space of a full-screen window.
- The permission as a person grants it, and macOS 27.3, which changed how. There is no hosted 27.3.
- Real key presses. The checks send made-up ones.
- Speed.
