# Architecture

It is one app with two layers. Blood holds all the logic and screens, and an Objective-C file set of four small modules holds only the calls that touch macOS.

How a Command-Tab press travels:

1. Blood's own shortcut support reports the press.
2. Core logic picks the list for that switcher, which is already in memory, and shows a panel that was drawn in advance.
3. The shim's listen-only key watch reports that Command was released.
4. Core logic names the chosen window and the shim raises it.

Why part of it is Objective-C:

- **Input safety:** macOS calls back into the app for every modifier key and touch. Slow or crashed code there can freeze typing or get cut off by macOS, so it stays tiny and does no thinking.
- **Private calls:** they are looked up while the app runs, so a missing one turns off a feature instead of stopping the launch.
- **Object lifetimes:** Accessibility hands out many short-lived objects that Objective-C manages with less code.

Blood could take over more later. Its own file watcher already receives Apple callbacks in pure Blood, so the shim is a choice for speed of work and safety, not a hard limit.

## Packages

| Folder | What it holds | May touch macOS |
|---|---|---|
| `app/` | The program and its screens. Opens windows through Blood's UI package | No |
| `bridge/` | What the core and the Mac layer say to each other, and a fake Mac for tests | No |
| `core/` | Everything the switcher decides: what is open and in which order, what a list shows, and what keys do | No |
| `mac/` | The Mac layer: the event queue and the Objective-C, and `mac.Live`, which makes them a `bridge.Mac` | Yes |
| `mac/wire/` | The flat records that cross between Blood and C | No |
| `mac/header/` | A small program that generates `mac/shim_types.h` from `mac/wire/` | No |
| `probe/` | A program that reports which Mac calls work | Yes |
| `stage/` | Runs the whole app without a Mac, for tests of whole sessions and for the pictures in `docs/pictures` | No |
| `stage/windows/` | A program for the hosted Macs: opens the app's real windows, with a made-up Mac behind them, and checks that macOS puts them where the app wants them | Yes |
| `pkg/` | A pinned copy of Blood's UI package. See [toolchain.md](toolchain.md) | Yes |

`core/` depends only on `bridge/` and on packages of Blood's own that touch nothing outside: `verify` for its
tests. `package.lock` pins their contents.

## The window list

`core.World` takes in the bridge's events and keeps what is open, most recently used first. `World.list` turns
that into one switcher's list. What the rules are:

- **What the user is in leads a list by last use,** also when it would otherwise go last, like an app without a
  window. A switcher starts at the item after it. When the options leave it out, `List.current` says so and the
  switcher starts at the first item. So Command-Tab always leads to the window before.
- **While macOS has named the app in front but not yet its window,** it is that app's window that was used last.
  A window counts as used once it had the keyboard.
- **A raise counts at once.** The window that the switcher just asked for is current until macOS says what
  really is in front, so a second switch right after the first starts from the right place.
- **A window that opens in the background goes last,** so that Command-Tab still leads back to the window
  before.
- **What macOS hasn't said hides nothing.** A window without a known Space or display passes every filter.
- **Rules compare without case and accents,** and `*` stands for any text.

## Rules for the code

- The shim makes no decisions and holds no settings.
- Each app is asked for its windows on a background thread with a time limit, so one frozen app can't
  stall the list.
- Nothing polls. The list changes only when macOS reports a change.
- Private calls are looked up while the app runs, never linked.
- No code from AltTab, which is under the GPL. It is a source of facts only.

## The bridge

`bridge/event.blood` and `bridge/command.blood` are the full list. The rules around them:

- **Events state what is now true.** A repeated event is harmless, and one about something already
  forgotten is ignored.
- **The start is a scan:** `Started`, `ScanStarted`, then everything that is true now, then `ScanEnded`.
  Windows arrive front to back, which gives the first most-recent order.
- **A rescan is the same scan again.** Whatever the core knew and didn't hear about between `ScanStarted`
  and `ScanEnded` is gone. `command.blood` lists what a scan covers.
- **Commands never wait.** Each returns a ticket, and exactly one `Done` with that ticket follows, even
  when the core has fallen behind.
- **Falling behind:** past 4,096 waiting events the Mac layer drops events, and puts one `Lost` in each
  place where some are missing. The core answers with `Rescan`.
- **Waking:** the Mac layer keeps a descriptor readable while events wait, and Blood's main loop sleeps
  on it. The Mac layer calls no Blood code.

Shortcuts arrive in one of two ways:

- Blood's UI package reports the ordinary ones: Command, Shift, Option or Control with a key.
- It has no Fn, can't tell left from right, and takes 32 at most. So Fast Search and one-sided shortcuts
  use `ClaimKeys`, and their presses arrive as `KeyPressed`. The claimed keys never reach the app in front.

## The engine

`core.Engine` is the switcher without its screens. The app gives it everything that happens with `step`, and
draws `Engine.panel`. It has to do four more things:

- **Wake it** with `Input.Wake` when the bridge's descriptor is readable, and at the time of `wake_at`.
- **Register** the shortcuts of `hotkeys`, and again when `hotkeys_revision` changes.
- **Pass on keys** with `Key.typing` for a character, and say which are repeats. A list that Option holds gets its letters through
  `ClaimKeys`, because macOS turns Option with a letter into another character.
- **Pass on the pointer** only when it really moved, so that a panel that opens under it keeps its selection.

How a list that is held open can't get stuck:

- News about the modifier keys and the presses of shortcuts come on different ways, so either can be first.
  So when a list opens, the engine asks what is held, and until the answer nothing closes it. The question is
  `SetWatch` for the modifiers: switched on once more, it is always answered with what is held.
- While the list is open it asks again once a second, and 20 times a second while macOS isn't reporting the
  keys, as in a password field. With no list open nothing is asked at intervals.
- A key that arrives without the modifiers shows that they were let go.
- After two and a half seconds without an answer it stops asking. The list then stays until macOS says
  something after all, or something is chosen or cancelled.

The gesture (`core/gesture.blood`) goes the same way: the Mac layer sends where the fingers are, `core.Gesture`
turns that into ready, start, move, switch and cancel, and the engine opens the same list.

- All fingers have to land in one top corner, and from there go down together before they go aside or up.
- From the moment they are in the corner, scrolling is held back from the app below. It is free again as soon as
  they do something else, or once all are up, because the end of a slide still scrolls.
- Lifting the first finger switches. Escape cancels, and then all have to lift before the next one.
- A list that a shortcut opened isn't the gesture's, so fingers scroll in it and don't close it.
- When touches were lost, the watch stopped or the Mac slept, every finger counts as lifted and the list closes
  without a switch.
- When macOS cuts the watch off, the Mac layer starts it again. If it can't, the core asks once more with each
  list that opens, when the Mac wakes and with new settings.
- Pausing the shortcuts in an app doesn't pause the gesture, which has its own switch.
- Switched off, the app doesn't watch the trackpad at all.

Shortcuts that clash, that macOS refuses, that macOS has itself or that it didn't take back are in
`Engine.problems`. Of two that clash, the first in the settings works. Checking the keys inside a list for
clashes is part of reading the settings (C-07).

## The screens

`app.Model` is the app without its windows. `on` takes in a message, `shell` says which windows should exist, and
`draw` fills one. `main` gives these three to Blood's UI package on a Mac, and `stage.Stage` does it in a test.
What the app asks of the UI package besides drawing goes through `app.Desk`: the time, the shortcuts and which
display the pointer is on.

- **The panel is always there and always up to date.** While it is hidden it holds the list that Command-Tab
  would open with, in its size and place. A press draws one more frame and shows it. That also has macOS load
  the icons ahead of time.
- **Only the rows in sight are drawn.** All rows are equally high, so what the pointer is on is a division.
- **Nothing moves by itself:** no animation, no fading, no previews.
- **The panel that has the keyboard is one window.** With `show_on = All`, the other displays get copies that
  never take keys but take the pointer. They show the same rows, as many as fit on the smallest display.
- **Losing the keyboard closes a list that stays open,** because the user clicked elsewhere. A list that is held
  open ends when the keys are let go, so it only follows those.

The sidebar is one window for each display. While the pointer is on it, only its width and its lower edge
change:

- **The strip and the open list have the same rows,** and the icons stay where they are, on the right edge too. So
  what the pointer went for is still under it when the strip opens.
- **At the edge** it is a line of 2 points that opens when the pointer touches it. No other way of watching the
  pointer is needed.
- **The menu of an item covers rows of the list,** so there is no window more that the pointer could leave by
  mistake. It opens below the item, or above it where the display ends.
- **As little as possible moves under the pointer.** The upper edge stays where it was, so a window that opens or
  closes only moves the rows below it. The list doesn't scroll by itself, and while a menu is open, it stays as
  it is. A click counts only for the item that the button went down on.
- **An always visible Dock on the same edge covers the strip,** because it is above it. The sidebar belongs on
  the other edge then.
- **"Don't list" and "Pause shortcuts" are kept in the engine,** in `World.ignored` and `Engine.paused_in`, apart
  from the settings, because the app never writes to the settings file. They last until the app ends, and from
  C-07 on they belong into its state file.

The tests in `stage/` press keys, move the pointer and read what is in the windows. `tools/check.sh` draws the
pictures again and compares them, so no change to the look goes unseen. In them the font is the viewer's, and app
icons are colored squares, because only macOS has the real ones.

## Staying idle

Blood's UI package sleeps until something happens only while a window exists. With none, it looks for
work every 4 ms. So the app keeps one hidden window for as long as it runs, which also owns the shortcuts.

With more than one window it looks for work every 16 ms. macOS doesn't need that, because one wait there covers
all windows, so `tools/ui-patches` takes it out on macOS.

## Ending

When macOS asks the app to quit, `Model.quitting` ends the main loop, and `main` closes everything in order. When
the user logs out or restarts, macOS ends the process at once, as it does with any app that agrees. So nothing
that has to be put back, such as macOS's own Command-Tab, may count on `main` getting to its end.

To test against it, provide `bridge.Mac.Fake()`. `Mac.FakeControl` then opens, focuses and closes
windows as a user would.
