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
| `mac/guard/` | A small program that switches macOS's own shortcuts, and puts them back however the app ends | Yes |
| `mac/trial/` | A program that tries the whole Mac layer on test windows and keys | Yes |
| `mac/header/` | A small program that generates `mac/shim_types.h` from `mac/wire/` | No |
| `replay/` | Plays the session scripts in `sessions/` | No |
| `bench/` | Times the search, the engine and the panel, and watches memory | No |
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
- Nothing polls. The list changes only when macOS reports a change. The one exception is Dock badges, which
  macOS doesn't report.
- Private calls are looked up while the app runs, never linked.
- No code from AltTab, which is under the GPL. It is a source of facts only.

[mac-layer.md](mac-layer.md) describes the Mac side.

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
`Engine.problems`. Of two that clash, the first in the settings works.

## Search and the letter jump

`core.Search` (`core/search.blood`) finds, `core.Picks` (`core/picks.blood`) remembers what was chosen, and the
engine opens the panel and switches. The app passes the whole text of the search field on with `Input.Typed`,
once an input method has finished composing it, and draws `Engine.marks` as the highlights.

- **When the list changes**, the names and titles are written into one buffer without accents, with the letters
  that the words of each app's name start with as one number per app. That is the first-letter index.
- **On each keystroke**, only that buffer is read, and finding allocates nothing. `bench` checks it, and the time.
  A word is looked for in the first 128 bytes first, which is several times faster, and in the rest only when it
  isn't there.
- **A query** is split at spaces, and every word has to fit the app's name and the title, letter after letter.
  Blood's `fuzzy` package gives the scores. Two things are added: a word that fits the name alone is worth a bit
  more, and an acronym counts at least as much as letters in a row inside a word.
- **The order:** first the apps whose name has a word that starts like the query, last used first, then the rest
  by score, then what fits only with a typo. What was chosen for the same query before comes first of all.
- **One letter** lists only the apps with a word that starts with it. When there is none, it finds all that have
  the letter anywhere.
- **A word starts** after a space or a sign. TextEdit is one word, so E doesn't jump there. In the scores its E
  does count as a start.
- **A fixed letter** puts its app first in the list as well, before any remembered choice.
- **The app that the user is in** doesn't count for a jump, also when its window isn't listed or is minimized.
- **With one app left**, the jump goes to its window that was used last, even if another was chosen for this query.
- **A jump** happens only while typing, never while deleting, and isn't remembered as a choice. With "always best
  match" the usual pick is therefore what was last chosen after a space first, or with Fast Search.
- **After a jump**, `HoldKeys` drops what is still being typed. It goes out before the window is raised.
- **While the modifiers from opening are still down**, letters do nothing. The first one of a quick query would
  otherwise be Command-Q or Command-W.
- **Fast Search** is off until the settings name a key for it, because while that is held, no app gets letters or
  digits, and macOS has shortcuts of its own with Fn. Letting go switches, so there is no jump. It takes what the
  keys type in the current keyboard language, or on a US keyboard when the search has a language of its own.
- **Search from a list** finds what that list shows, and Command can be let go to type. In the list of one app
  nothing jumps, because its windows are looked for by title.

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

In a search, the same panel has a text field above its rows:

- **The field is the UI package's own,** so the cursor, selecting, pasting, undo and input methods work as
  everywhere. It has the keyboard for as long as the search is open. `Engine.field_takes` says which keys it
  gets, and all others are for the list.
- **The panel keeps its size while the user types,** with room for all that can be found. So no window is resized
  between a key and its result.
- **What was found is marked** with a color behind the letters. Only the rows in sight are asked for it.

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
  from the settings, because the app never writes to the settings file. The state file keeps them.

What doesn't work shows in a notice, a small panel in the corner of the main display (`app/notice.blood`):

- **One notice at a time, with one thing to do about it.** They come in the order of `About`: the permission, then
  mistakes in the settings, then shortcuts that don't work, then shortcuts that a password field keeps from working.
- **It goes away by itself** when it is no longer true. What the user puts away stays away until it is over or says
  something else. Shortcuts are the exception, because they are let go and taken again all the time: the same notice
  about them doesn't come twice before the app ends.
- **It never takes the keyboard,** so it is no hindrance to typing or to an open list.
- **A password field is news only after ten seconds, and only while the user is in another app.** Typing a password
  takes the shortcuts away by design, and so does an app that always does this while it is in front, such as a
  terminal with secure keyboard entry. An app that forgets to end that is what the user has to know about. Shortcuts
  that macOS itself brings go on working, so when all are of that kind, there is no notice (`core/blocked.blood`).
- **The panel's height is known before it is drawn,** so the text is broken into lines by the letters' usual widths,
  a little too early rather than too late.

The tests in `stage/` press keys, move the pointer and read what is in the windows. `tools/check.sh` draws the
pictures again and compares them, so no change to the look goes unseen. In them the font is the viewer's, and app
icons are colored squares, because only macOS has the real ones.

## Settings and state

The settings are one TOML file, `~/.config/contexts-blood/settings.toml`, which the app only reads. The option names
and what they do are in `core/default_file.blood`, and `contexts-blood --print-settings` prints that. A test keeps it
the same as `Settings.default()`.

- `Settings.parse` (`core/config.blood`) turns the text into settings, or into every mistake with its line. A file
  with a mistake changes nothing. Names that no option has are mistakes too, so that a typo doesn't go unnoticed.
- **What it refuses besides wrong values:** two shortcuts or two keys inside a list that clash, a shortcut that would
  take a plain key from every app, one side of a modifier or Fn inside a list, a list without a key to choose or
  cancel, rules that say nothing, fixed letters that aren't one letter, and a gesture for a switcher that isn't there.
- **Keys inside a list and shortcuts can meet:** in a list that Command holds, a backquote is Command-Backquote. The
  shortcut wins then, macOS's own included, and that isn't a mistake.
- `app.Files` looks at the file's size and dates every two seconds, half as often as the idle target allows. It
  follows links, so the file can live in a folder with other settings. macOS could report changes instead, but
  only for a folder or an open file, so an editor that replaces the file or a link would each need their own care.
- A file that is gone or empty counts from the second look on, because an editor may be saving it.
- **An option is in four places:** the struct it belongs to, `config.blood`, `default_file.blood` and the test with
  every option. The one with the defaults fails when the default file and the code differ.
- `Files.mistakes` go to the notice (`Model.mistakes`), and to the program's error output.
- **What the app remembers by itself** (`core/state.blood`) is in
  `~/Library/Application Support/contexts-blood/state.toml`: what was chosen for a query, and the apps ignored or paused
  in the sidebar. It is written at most every two seconds and when the app quits. It holds window titles, and
  nothing in it is ever sent anywhere.

`--key-names` opens a small window that says what the settings call each press. While it has the keyboard, it claims every
key from the Mac layer with exactly the modifiers held, so macOS's own shortcuts and those of menus show, too. That
needs the permission. Without it, only what the UI package reports is left: what a key types and not which key it is,
nothing for F13 and up, and nothing for what macOS or a menu takes. The names are in `core/keys.blood`.

## Whole sessions and speed

`sessions/` has scripts of what a user does and what should come of it. `replay` plays them with the engine and the
bridge's fake Mac, and `docs/sessions.md` explains the lines. `bench` times the search and the engine with 200 windows,
counts how often they allocate memory, and plays 30,000 sessions with the engine to see whether memory grows. Its limits
are a few times what it takes now, because the machines that run it differ, and at or below the targets in
`docs/requirements.md`. Only titles of 160 characters, all 200 of them, get twice the target.
It also times how long the app needs to draw the panel, without what macOS and the graphics chip add.
`tools/check.sh` runs both, so a session that goes another way, a slowdown or a leak fails the build.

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
