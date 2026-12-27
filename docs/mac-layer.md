# The Mac layer

What `mac/` does on a real Mac, and why. [architecture.md](architecture.md) has the rules between it and the
core.

| File | What it does |
|---|---|
| `shim_mac.m` | Starts everything, routes commands, puts scans together |
| `windows_mac.m` | Apps and windows: listing, changes, raising, closing and the other actions |
| `spaces_mac.m` | Displays, Spaces, and which of them a window is on |
| `input_mac.m` | The watches for keys, touches and scrolling |
| `filter.c` | Decides which keys and scrolling the apps don't get, and follows the fingers. Plain C, tested on Linux by `filter_test.c` |
| `system_mac.m` | macOS's shortcuts, badges, the permission, Secure Input, input sources, start at login, settings |
| `guard/` | The process that puts macOS's shortcuts back |
| `trial/` | Runs all of it against test windows and made-up keys on a hosted Mac |

## Who waits for whom

- **The hub** is one serial queue that owns everything known, and sends the events about it. It never waits
  for another app.
- **Each app has its own queue** for the questions to it, with a limit of one second for each. An app that
  hangs holds up only its own windows, and a scan goes on without it after 0.8 seconds.
- **The input thread** does nothing but watch keys and touches.
- **The main thread** has to run its run loop, because macOS announces apps, Spaces and sleep there. Blood's
  UI does that.

## Windows

- A window is listed when Accessibility calls it a standard window or a dialog, or when it is full screen.
  Palettes and tooltips aren't.
- Accessibility leaves out windows on Spaces that don't show. Known ones are kept, and unknown ones are looked
  for by element number, for 0.4 seconds once for each window. One that isn't found turns up when its Space
  shows.
- Mac tabs are one window, because Accessibility lists only the front tab. Another tab has another window
  number, so the core sees one window close and one open. `Window.tabs` stays empty. On a Space that doesn't
  show, the tabs behind are found too, and left out because macOS wouldn't show them there.
- A window that the user drags to another Space in Mission Control keeps its old Space in the list until its app
  is used or another Space shows, because macOS doesn't announce it.
- A window that is missing from its app's list but still exists is kept for a second, because it may be on its
  way to full screen.
- **Raising** follows [probe.md](probe.md): the private calls, then the Accessibility action, then a look at
  what is in front. If it is the wrong window, it pushes again after 0.3, 1 and 2 seconds, and gives up after 3.
  It stops as soon as the user or the core goes elsewhere, and then says `Ok`. In the first quarter of a second
  another app that comes to the front doesn't count, because macOS may still be telling about an earlier switch.
- A window with a sheet counts as having the keyboard when its sheet has it. One that its app keeps behind a window
  of its own counts as in front when a second push changes nothing. Behind a modal dialog the answer can be `Refused`.

## Keys

- The watch for modifiers only listens. A second watch may drop keys. macOS waits for it at every key press, so
  it only runs while a key is claimed or held back.
- An app gets a whole key press or none of it: when the press was kept from it, so are its repeats and its
  release.
- When macOS stops a watch, it starts again and says which modifiers are really held. After five times within ten
  seconds it stays off, `WatchChanged` says so, and `SetWatch` is refused until the ten seconds are over. Then the
  layer starts it again by itself, if the core still wants it.
- Fn counts as lifted as soon as any key arrives without it, because its lift can go unseen while a password
  field has the keyboard.
- After a held gesture, what is left of its scrolling doesn't reach the apps either. When the core lets go while
  fingers are still down, because it wasn't a gesture, their scrolling goes on, and an app that didn't see it begin
  is told that it begins there.
- Without the permission a watch that may drop keys would freeze the keyboard, so it ends when the permission
  goes.

## Command-Tab always comes back

Switching off macOS's Command-Tab lasts until somebody switches it on, for the whole Mac. So the app never does
it itself. At its start it starts `contexts-blood-guard`, which switches it and writes down what it found, first on disk.
The app holds the guard's input open. However the app ends, macOS closes that, and the guard puts everything
back and ends.

| What ends | What puts it back |
|---|---|
| The app quits, crashes or is forced to stop | The guard, in about 0.1 seconds |
| The guard is stopped | The guard, before it ends |
| The guard is forced to stop | A new guard, which the app starts at once |
| Both are forced to stop at once | The next start of the app, or `contexts-blood-guard --restore` |

Without the guard or its file, the app doesn't switch anything off. It doesn't without the Accessibility permission
either, because then it couldn't switch to anything itself, and when the permission goes, it puts everything back.

An app that hangs is the one case that the guard doesn't notice. Forcing it to stop, in Activity Monitor or with
`killall -9 contexts-blood`, brings Command-Tab back, and so does `contexts-blood-guard --restore`.

## What macOS doesn't announce

- **Dock badges** are read every 5 seconds while they are on, and at each switch between apps. The Dock offers
  no report for them. This is the only thing that is looked at over and over.
- **Secure Input** is checked whenever the keyboard moves to another app or field.
- **Start at login** is read again at every scan.
- **macOS's own shortcuts**, which the user can change in System Settings, are read at each switch between apps.

- **The permission** is read again whenever macOS sends its undocumented word that the list of allowed apps
  changed, and at each switch between apps.

The input source that `UseInputSource` switches to comes back when the app stops, but not when it crashes. Then it
has to be switched back by hand.

## The app's bundle

`tools/app.sh` makes, installs and removes it. `tools/app.sh certificate` makes a certificate once, in the
login keychain. macOS remembers the permission by it, so a rebuild keeps the permission. The identifier is
`local.contexts-blood`, and changing it means granting the permission again.

## What the trial checked

| | macOS 15 | macOS 26 |
|---|---|---|
| Checks that work | 131 of 131 | 131 of 131 |
| Raise another window of the same app | 91 ms | 49 ms |
| Raise a back window of another app | 90 ms | 276 ms |
| The same without the private calls | 155 ms | 105 ms |
| Raise a window on another Space | 466 ms | 491 ms |
| Raise a minimized window | 587 ms | 600 ms |
| Scan while one app hangs | 838 ms | 837 ms |
| Command-Tab back after a request to stop | 87 ms | 72 ms |
| after a crash | 57 ms | 53 ms |
| after a forced stop | 55 ms | 86 ms |

The times are from GitHub's hosted Macs, which are slower than a real one, and no two runs agree.

On macOS 27, all 121 checks of an earlier version worked. A later run found one fault, a raise to another Space that was
called done too soon. It is fixed, and the run that confirms it there is still to come.

## What needs the owner's Mac

- Touches on a trackpad, and keeping the scrolling away while a gesture runs. The watches start, but no hosted
  Mac has a trackpad.
- Several displays, and Spaces that a person made. With them, windows that are on every Space, also while a full-screen
  Space shows, and the two halves of Split View.
- Granting the permission and taking it away, above all on macOS 27.3, where it can be limited to some apps.
  There macOS may say that the app is allowed and still refuse its questions, and the settings page that
  `OpenSettings` opens may be the wrong one, because the choice has moved.
- A Space that a person has just made, before it showed for the first time.
- Tabs of an app that was hidden when this one started. On a Space that doesn't show, each may be listed until the
  app shows again.
- Whether Fn is reported as held when the core asks, and when a password field no longer has the keyboard.
- Real key presses, sleep, and the speed targets.
