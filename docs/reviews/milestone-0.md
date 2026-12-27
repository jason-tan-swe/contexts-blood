# Milestone 0: B-01 to B-04

## Round 1

One checker on Fable 5.2 and three on Opus 5.6, all at medium effort, on commit `dc451bd`. Fable had no
major finding. The three Opus checkers had four between them, all fixed:

| Major finding | Fix |
|---|---|
| The bridge couldn't carry Fast Search, Fn, or left and right modifiers | `ClaimKeys` and `KeyPressed` |
| A second gap in the queue could go unmarked, and a rescan had no start | One `Lost` for each gap, `ScanStarted` and `ScanEnded` |
| The fake Mac's rescan came in the wrong order and left out what is in front | Rewritten to send the same scan as the start |
| The raise checks started with the helper in front, so they didn't show a switch from another app | They start from the Finder, and a new check raises a window on another Space |

Minor findings that were fixed:

- **Bridge:** an app can be marked as one that runs in the background, Control-Space can be switched off, the
  keyboard shortcut settings can be opened, and the documents say when `HoldScroll` ends.
- **Tests:** commands are checked as the C side gets them, every flag is checked both ways, and so are long
  texts and a restart after a backlog.
- **Probe:** it now covers windows that open, close and change title, a badge that is known beforehand,
  Command-Tab stopping while its shortcut is off, and a control run for the dropped events. It puts the
  macOS shortcuts back when a check dies, says "can't tell here" for the trackpad, and refuses process
  numbers that would signal many processes.

Turned down: a keyboard name with a NUL character in it would be cut short. macOS names have none.

## Round 2

Four new checkers with the same models, on commit `25e1ada`. All four confirmed the round 1 fixes, and none
had a major finding. Each minor one was fixed:

- **Fake Mac:** it could report a window as having the keyboard while another app was in front, and nothing
  tested what it forgets when something closes. Activating an app now also brings its windows forward, as a
  click on the Dock does.
- **Bridge's rules:** a scan with a `Lost` in it forgets nothing, `Lost` lifts every finger, the `Modifiers`
  watch covers claimed keys, and a scan includes badges and stalled apps.
- **Probe:** the macOS shortcuts are put back when a check can't start, the keyboard is checked before the
  raise action, and a full-screen window is also raised from the Finder.

## Round 3

Four new checkers with the same models, on commit `cef6999`, looking at what changed since round 2. All four
confirmed the fixes, and none had a major finding. Their minor ones were fixed:

- **Probe:** it checks that a window on another Space ends up with the keyboard, counts the windows that
  Accessibility gives while one is full screen, and no longer cuts its longest detail short.
- **Fake Mac:** tests now pin the order of the windows after a raise, badges leave the scan while they are
  off, and Secure Input is reported as off when the app that holds it quits.

## Round 4: approved

Four new checkers with the same models, on commit `85ae01a`, looking at what changed since round 3. All four
confirmed the fixes, and none had a major finding. CI passed on Linux and on macOS 15, 26 and 27.

Two minor findings are left for the first task that needs them, because nothing uses that part yet:

- The fake Mac forgets its badges when they are switched off, but not that they are off. So a badge that a
  test sends while they are off still shows up in a scan, and switching them on again brings none back.
- No test quits an app while another one holds Secure Input.
