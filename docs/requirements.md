# Requirements

What version 1 has to do. Checkers judge every change against this file, so change it only when the owner
decides something. The owner is the one person this app is for.

It is the requirements part of the plan that the owner agreed to. The core requirements come first and win
wherever the rest differs.

## Core requirements

1. **What it is:** the app does what [Contexts](https://contexts.co) does, for the Mac, written in Blood.
2. **For whom, and what is in it:** it is for the owner alone, on Apple Silicon. It has Command-Tab, a sidebar
   and gestures. The sidebar and the gestures can each be switched off.
3. **Search:** a shortcut such as Command-Space opens a window where typing finds things with fuzzy search, or
   with something even faster, as long as it isn't heavy. Typing a letter goes to that particular app among
   those that are open now.
4. **Shortcuts:** all of them can be changed, the one for search too.
5. **What a letter does:** whether a typed letter switches at once or waits for Enter is a setting.
6. **Two apps with the same letter:** both stay listed with the usual pick on top. An app can be given a fixed
   letter.
7. **Priorities:** performance comes first, and niceties of the interface matter less. It is minimal, and
   power users can customize a lot.

## Settled

- It is for the owner only, on an Apple Silicon Mac.
- Version 1 has Command-Tab, search with a letter jump, the sidebar and gestures. The sidebar and
  gestures each have an off switch.
- Every shortcut can be changed.
- Where goals conflict, performance wins, then customization, then looks. The screens stay plain: rows
  of icon and title, no animation, no window previews.
- Private Mac calls and a small Objective-C part are allowed. This follows the plan's recommendation,
  which the owner saw and then said to begin.

## Still open

- The macOS version on the owner's Mac. The plan supports 26 and 27, with 15 as the floor.
- The app's name. `contexts-blood` is the repository's name and a placeholder. The app can't be called
  Contexts or use its icon.
- The default search shortcut. The plan recommends Command-Space with Spotlight's shortcut turned off.

## Features and settings

This inventory comes from the Contexts 3.9 feature page and its full release history. "Later" items are designed for but not built in version 1.

### Command-Tab switcher

| Feature | How it behaves | Mac capability | Version |
|---|---|---|---|
| Window list | Lists windows, not only apps, most recent first. The second item starts selected | Window list, focus tracking | 1 |
| Hold and release | Hold Command, press Tab to move, release to switch | Shortcut, modifier-key watch | 1 |
| Same-app switcher | Command-Backquote lists the front app's windows | Shortcut | 1 |
| Move and cancel | Arrows, scroll wheel, pointer, Shift-Tab, optional K/J and P/N. Escape cancels | Panel input | 1 |
| Window actions | Close, quit, minimize or hide the selected item | Window control | 1 |
| Search from the list | Command-S turns the open list into search | Panel input | 1 |
| Space filter | All Spaces, visible plus full screen, or visible only | Spaces | 1 |
| Less-used windows | Minimized, hidden and windowless apps can be shown, moved to the bottom or left out | Window state | 1 |
| Several switchers | Each has its own shortcut and rules, such as Command-Tab and Option-Tab | Shortcut | 1 |
| Appearance delay | A short delay before the list shows, which can be turned off | None | 1 |
| Panel display | On every display, the active display or the pointer's display | Display list | 1 |
| Drag onto the panel | Hold a dragged file over a row to raise that window | Drag destination | Later |
| Number switching | Command-number jumps to a numbered window, with numbers reserved per app | Shortcut | Later |

### Search

| Feature | How it behaves | Mac capability | Version |
|---|---|---|---|
| Search window | Opens on a shortcut and matches app names and window titles | Shortcut, panel that takes keys | 1 |
| Loose matching | Letters need not be adjacent. Word starts and acronyms rank higher | None | 1 |
| One-typo tolerance | Optional: one character may be wrong | None | 1 |
| Remembered picks | A chosen window comes first next time for the same query, up to a set query length | None | 1 |
| Fast Search | Hold a modifier such as Fn, type one or two letters, release to switch | Modifier-key watch | 1 |
| Left or right modifier | The left and right keys can be set separately | Modifier-key watch | 1 |
| Fixed keyboard language | Search can always use one input source | Input source | 1 |
| Letter jump | An addition to what Contexts does, described in the next section | None | 1 |

### Sidebar

| Feature | How it behaves | Mac capability | Version |
|---|---|---|---|
| Edge list | A thin strip that expands under the pointer. Click to switch | Panel that never takes keys | 1 |
| Grouping | By Space, by app, or one alphabetical list | Spaces | 1 |
| Position | Left or right edge, one per display, optionally only that display's windows | Display list | 1 |
| Hiding | Always shown, shown at the edge, hidden for full-screen windows, or off | Full-screen state | 1 |
| Badges | Unread counts as on the Dock, which can be turned off | Dock badges | 1 |
| Item menu | Close, quit, minimize, hide, ignore the app, pause shortcuts for the app | Panel input | 1 |
| Swipe to hide | Swipe over the sidebar to hide it for now | Scroll input | Later |
| Make room | Narrows windows that would sit under the sidebar | Window resize | Later |

### Gestures

| Feature | How it behaves | Mac capability | Version |
|---|---|---|---|
| Top-edge switcher | Two fingers slide down from the top edge, near the left or right end. The selection follows and lifting switches | Trackpad touches | 1 |
| Guard against accidents | Both fingers must start near a top corner. Escape cancels | Trackpad touches | 1 |
| Tuning | Finger count, start zone and step size | None | 1 |

### Tracking and general

| Feature | How it behaves | Mac capability | Version |
|---|---|---|---|
| Ignore rules | Skip an app, or windows whose title matches a pattern | None | 1 |
| Pause per app | Turns shortcuts off while an app such as a virtual machine is in front | Front app | 1 |
| Window tabs | A window with Mac tabs counts as one item | Window list | 1 |
| Windowless apps | Choosing one acts like clicking its Dock icon | App activation | 1 |
| Secure Input warning | Says which app is blocking keyboard shortcuts | Secure Input state | 1 |
| Permission guide | Explains the permission and notices when it is removed | Permission state | 1 |
| Start at login | On or off | Login item | 1 |
| Theme | Light or dark, font size, icon size, width | None | 1 |
| Automatic updates | Contexts updates itself. A personal build doesn't need this | Updater | Not planned |

## Search and the letter jump

One shortcut opens a plain panel. A single letter can take you straight to an open app, and a longer query falls back to loose matching across app names and window titles.

### What a letter does

| Setting | One app matches | Several apps match |
|---|---|---|
| Switch when unique (default) | Switches at once | List stays, usual pick on top, Enter takes it, another letter narrows |
| Always wait | Highlights it until Enter | Same list, same Enter |
| Always best match | Switches at once | Switches at once to your usual pick, or the most recent |

A fixed letter can be given to an app, such as S for Slack. It switches at once whatever else is open.

### Rules that make it dependable

1. **A match for the jump means the start of a word in the app's name.** Titles and mid-word letters never count, because almost every window would match one letter. Google Chrome answers to G and C, and Visual Studio Code to V, S and C.
2. **Apps are counted, not windows.** Slack with three windows is still one match and opens its most recent window. Command-Backquote reaches the others.
3. **The app you are in doesn't count** unless it is the only match. If it is, the jump goes to its next window.
4. **A second letter can't always separate two apps.** Slack and Slides both start with SL, and Safari and Safari Technology Preview share a whole name. The list stays until one app is left, and Tab or the arrows always move the selection.
5. **An instant jump cuts off longer searches.** If S switches at once, you can't go on to type a Slack window's title. Pressing Space first turns the jump off for that search.
6. **Fast typing must not leak.** After a jump, the switcher swallows leftover letters for a short, configurable time (250 ms proposed), so the K of a quick "SLACK" doesn't land in the app.
7. **The result can change with what is open.** S may switch at once today and wait tomorrow when Safari is also open. Fixed letters are the answer for apps you use by habit.
8. **A fixed letter never opens an app.** If the app isn't running, ordinary matches are listed and wait for Enter.

### Matching method

Speed doesn't separate the methods at this size, so the choice rests on behaviour. The plan timed three simple versions in C on a Linux server, not in Blood and not on a Mac.

| Method | 20 windows | 100 windows | 500 windows | Use |
|---|---|---|---|---|
| First-letter index, rebuilt when the list changes | 0.05 µs | 0.24 µs | 0.95 µs | Letter jump |
| Prefix scan, per keystroke | about 0.1 µs | up to 0.6 µs | up to 3.3 µs | Not needed |
| Loose scoring, per keystroke | up to 6.3 µs | up to 17 µs | up to 172 µs | Two letters or more |

The plan uses the index for the first letter, a table of remembered picks, and Blood's own fuzzy package for the rest. Even 500 windows take under 0.2 ms per keystroke, and nothing runs between keystrokes. Accents are folded before matching, so "pho" finds "Phở". Blood's package folds case only, so that step is ours.

### Command-Space and Spotlight

macOS gives Command-Space to Spotlight. The dependable fix is to turn that shortcut off once in System Settings, under Keyboard Shortcuts. The app can detect the clash and take you there. It can also switch it off itself with the same private call used for Command-Tab, but then it has to restore it on exit. Contexts' own default, Control-Space, clashes with switching keyboard languages if you use more than one.

## Customization

Version 1 is configured with one plain-text TOML file that reloads when saved, with no settings window.

|  | Config file | Settings window |
|---|---|---|
| Reach | Every option, any number of switchers and rules | Only what has a control |
| Power use | Can be versioned, copied and commented | Clicks |
| Cost | Reading and checking the file | The largest screen in the app, plus a shortcut recorder |
| Weak spot | A typo needs a clear message | None |

- A mistake keeps the last good settings and shows the line and the reason.
- A command prints the full default file with a comment on every option, and another checks a file without applying it.
- The app never writes to your file. Remembered picks live in a separate state file.
- A press-a-key helper prints the name of any shortcut, so you don't have to guess key names.
- Settings that decide windows, such as rules and sort order, can differ per switcher.

## Performance targets

These are proposals until they are measured on your Mac. A timing log inside the app checks each one, so you can run it yourself.

| Measure | Target | How it is checked |
|---|---|---|
| Shortcut press to list on screen | 50 ms or less, 95 times in 100 | Key event time against the time the frame is shown, 200 presses |
| Typed letter to updated list | 16 ms or less, 95 in 100 | Same log |
| Release to window in front, same Space | 100 ms or less, 95 in 100 | Release time against macOS's focus report |
| Our share of that switch | 5 ms or less | Time until the raise call is made |
| Matching across 200 windows | 0.2 ms or less | Blood benchmark, on Linux and Mac |
| Idle processor use | 0.1% or less over 10 minutes | Activity sampling with 50 windows open |
| Idle wake-ups | 1 a second or fewer | Same sampling |
| Memory after a day | 100 MB or less, with no steady growth | Footprint at 1, 8 and 24 hours |
| Launch to ready | 1 second or less with 50 windows | Timing log |

The time to change Spaces isn't a target, because macOS plays its own slide animation, and yabai's way of skipping it without extra system changes broke in macOS 27. The matching and memory-use checks for the logic run on every change, so a slowdown shows before it reaches the Mac.

## Permissions, signing and distribution

The app needs one permission. Because it is only for you, it can skip Apple's paid signing and review.

| macOS | Where to grant it | What to choose |
|---|---|---|
| 15 and 26 | Privacy & Security, Accessibility | Turn the app on |
| 27.0 to 27.2 | The same list under its new name, Device Control and Data Access | Turn the app on |
| 27.3 and later | Privacy & Security, System & App Protection Override | Bypass System Protections, for all apps |

- **The 27.3 choice matters.** macOS now offers access to chosen apps only, and a switcher limited that way can't see the rest. Apple's screen warns that full access lets an app control the Mac, see all windows and capture every keystroke. That is accurate, and this app needs it for the window and modifier-key parts.
- **Screen Recording isn't needed**, because the list shows icons and titles, not previews.
- **No network access.** The app has no updater, analytics or accounts.
- **Signing:** use a certificate you create once on your own Mac. macOS ties the permission to the app's signature, and an unsigned rebuild can look like a new app and lose it.
- **Packaging:** Blood's own terminal app ships with a script that builds, bundles and signs a Mac app. Ours can follow the same steps.
- **Releasing it later** would need Apple's paid developer program and notarization. The App Store would stay out of reach because of the private calls.
