# Backlog

The 32 tasks of the plan, and what counts as done for each. In the Mac column,
"No" means Linux is enough, "Hosted" means a hosted Mac can build and check it, and "Yes" means
the owner's own Mac.

## Changes since the plan

Milestone 0 found things that version 1 needs and no task named. They belong to these tasks:

- **N-04** also drops the letters typed after a jump (`HoldKeys`). That takes a watch that may change
  events, which the probe showed to work.
- **N-04** also takes the keys that Blood's UI package can't: Fast Search, Fn, and left or right modifiers
  (`ClaimKeys`). It uses the same watch.
- **N-01** lists the windows that Accessibility gives, because the screen's own list has extra ones.
- **N-03** looks at what is in front after a raise and tries again if it is wrong. See [probe.md](probe.md).
- **U-01** keeps one hidden window, without which the app would poll. See [architecture.md](architecture.md).
- **B-03**'s Macs no longer build every change. They are started by hand for the changes that need them.
- **N-04** switches macOS's shortcuts in a process of its own, because nothing inside the app can put them back
  after a forced stop. See [mac-layer.md](mac-layer.md).
- **N-06** also sets the keyboard's input source for search (`UseInputSource`), for the "Fixed keyboard
  language" feature.

### Milestone 0: Proof

| ID | Task | Scope | After | Done when | Mac |
|---|---|---|---|---|---|
| B-01 | Toolchain and project skeleton | Install Blood 0.0.23, lay out the packages, pin the UI package copy | None | A sample screen test passes on Linux and a sample Mac binding passes Blood's checker | No |
| B-02 | Bridge contract | The list of commands and events, their data shapes, and the fake bridge | B-01 | A test drives the fake bridge through open, close and focus events | No |
| B-03 | Hosted Mac build | Build on macOS 15, 26 and 27 for every change, keep the app as a download | B-01 | A Blood program with one Objective-C file runs there and an event from the shim wakes Blood | Hosted |
| B-04 | Mac capability probe | Small program that reports which private calls, shortcut numbers, event watches and permissions work | B-03 | A report for each macOS version, including whether hosted Macs pass on Accessibility | Hosted |

### Milestone 1: Logic

| ID | Task | Scope | After | Done when | Mac |
|---|---|---|---|---|---|
| C-01 | Window list and recent order | Apps, windows, tabs, state, most-recent order | B-02 | Replayed event scripts give the expected order, with random-event tests | No |
| C-02 | Rules, filters and grouping | Ignore rules, Space and display filters, less-used windows, sort orders | C-01 | Each option has a test that shows its effect | No |
| C-03 | Shortcut engine | Any key combination, left or right modifiers, Fn, hold and release, several switchers, clash detection, pause per app | B-02 | Lost and out-of-order key events never leave the panel stuck in tests | No |
| C-04 | Search | Accent folding, first-letter index, fuzzy scoring, one-typo option, remembered picks | C-01 | 200 windows match in 0.2 ms or less with no memory allocated per keystroke | No |
| C-05 | Letter jump | Three behaviours, fixed letters, Space to turn the jump off, leftover-key guard | C-03, C-04 | Every rule in the letter-jump section has a test | No |
| C-06 | Gesture recognizer | Turns finger positions into start, step, switch and cancel | B-02 | Recorded and generated touch paths trigger only from the top corners | No |
| C-07 | Settings file and commands | TOML reading, checking, live reload, default file, key-name helper | C-02, C-03 | A bad file keeps the last good settings and names the line | No |
| C-08 | Session replays and benchmarks | Whole sessions from script files, speed and memory checks on each change | C-01 to C-07 | Replays pass and a slowdown fails the build | No |

### Milestone 2: Screens

| ID | Task | Scope | After | Done when | Mac |
|---|---|---|---|---|---|
| U-01 | Switcher panel | Plain icon-and-title list, badges, scrolling, pointer selection, one per display | C-02, C-03 | Pictures at 1, 20 and 200 windows look right in light and dark | No |
| U-02 | Search panel | Query field, highlighted letters, empty state | U-01, C-05 | Keyboard-only session passes in a headless test | No |
| U-03 | Sidebar | Edge strip, expand, groups, item menu | U-01 | Layout tests pass for left, right and two displays | No |
| U-04 | Permission and warning panel | Permission steps per macOS version, Secure Input and settings errors | U-01, C-07 | Every state has a picture and one clear action | No |

### Milestone 3: Mac shim

These are written and compiled without the owner's Mac, then proven in milestone 4.

| ID | Task | Scope | After | Done when | Mac |
|---|---|---|---|---|---|
| N-01 | Apps and windows | Running apps, their windows, titles and state, change reports, time limit per app | B-04 | Test windows on a hosted Mac are listed, or it compiles if permission is missing | Hosted |
| N-02 | Spaces and displays | Which Space each window is on, windows on other Spaces, all displays | N-01 | Calls return sensible values with one Space | Hosted |
| N-03 | Raise and control windows | Raise one window, close, minimize, hide, quit, windowless apps | N-01 | The right test window comes forward, with the public fallback also tested | Hosted |
| N-04 | Keys and system shortcuts | Modifier watch, Fn, taking over Command-Tab and Command-Space, safe restore | B-04, C-03 | Shortcuts are restored after quit, crash and forced stop | Hosted |
| N-05 | Trackpad touches | Finger positions, start and end, keeping the scroll from reaching the app underneath | B-04, C-06 | It compiles and stays silent with no trackpad | Hosted |
| N-06 | System information | Dock badges, permission changes, Secure Input, start at login, sleep and wake | B-04 | Each value is read or reported as unavailable | Hosted |
| N-07 | App bundle and signing | Build script, app details, icon, the owner's own certificate, install and remove | B-03 | A signed app opens on a hosted Mac | Hosted |

### Milestone 4: First Mac days

| ID | Task | Scope | After | Done when | Mac |
|---|---|---|---|---|---|
| A-01 | Install, permission and probe | Install the app, grant the permission, run B-04 and record touches for C-06 | N-07, B-04 | The probe report is saved and the permission survives a rebuild | Yes |
| A-02 | Command-Tab | Connect list, keys and raise, with several Spaces and displays | A-01, U-01, N-01 to N-04 | 100 switches in a row land on the right window | Yes |
| A-03 | Search and letter jump | Connect the panel, Command-Space and typing in the owner's keyboard languages | A-02, U-02 | No letter leaks into an app in 50 fast jumps | Yes |
| A-04 | Sidebar | Connect edge hover, clicks, badges, full screen | A-02, U-03, N-06 | It follows Spaces and hides in full screen | Yes |
| A-05 | Gestures | Connect touches and tune the start zone | A-02, N-05 | 45 of 50 tries work, with no accidental starts in an hour of normal use | Yes |

### Milestone 5: Daily use

| ID | Task | Scope | After | Done when | Mac |
|---|---|---|---|---|---|
| H-01 | App compatibility | The apps the owner uses most, plus browsers with tabs, terminals, full-screen video and virtual machines | A-04 | Each app passes a short checklist or has an ignore rule | Yes |
| H-02 | Speed and idle targets | Measure every target and fix what misses | A-05 | All targets are met or changed with the owner's agreement | Yes |
| H-03 | Crash and recovery | Forced stops, sleep, display changes, frozen apps, permission removed | A-05 | Command-Tab always works again within a few seconds | Yes |
| H-04 | Update routine | Steps for a new macOS or Blood version: probe, build, short checklist | H-01 to H-03 | The owner can follow it alone from the written steps | Yes |

After version 1: dragging onto the panel, number switching, making room for the sidebar, swipe to hide, and a settings window if the file isn't enough.
