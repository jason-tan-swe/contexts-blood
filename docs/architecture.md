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
| `app/` | The program and its screens | No |
| `bridge/` | What the core and the Mac layer say to each other, and a fake Mac for tests | No |
| `mac/` | The Mac layer: the event queue and the Objective-C, and `mac.Live`, which makes them a `bridge.Mac` | Yes |
| `mac/wire/` | The flat records that cross between Blood and C | No |
| `mac/header/` | A small program that generates `mac/shim_types.h` from `mac/wire/` | No |
| `probe/` | A program that reports which Mac calls work | Yes |
| `pkg/` | A pinned copy of Blood's UI package. See [toolchain.md](toolchain.md) | Yes |

The logic of milestone 1 gets a package of its own, `core/`, that depends only on `bridge/`.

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
- **Order at the start:** `Started`, then the apps, windows, Spaces and displays, then `Ready`. Windows
  arrive front to back, which gives the first most-recent order.
- **Commands never wait.** Each returns a ticket, and exactly one `Done` with that ticket follows, even
  when the core has fallen behind.
- **Falling behind:** past 4,096 waiting events the Mac layer drops events and says `Lost` once, where
  the gap is. The core answers with `Rescan`.
- **Waking:** the Mac layer keeps a descriptor readable while events wait, and Blood's main loop sleeps
  on it. The Mac layer calls no Blood code.

Shortcut presses are not in the bridge, because Blood's UI package reports those itself.

To test against it, provide `bridge.Mac.Fake()`. `Mac.FakeControl` then opens, focuses and closes
windows as a user would.
