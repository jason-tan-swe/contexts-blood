# Session scripts

A file in `sessions/` is a whole session: what the user does, and what should come of it. `build/replay FILE...` plays
it with the real engine and a Mac made of plain data, and names the line where the two part.

Each line is one step. Lines that start with `#` and empty lines are skipped. What belongs to a step stands below it,
two spaces further in.

| Step | What happens |
|---|---|
| `settings` | At the top only: the lines below are a settings file |
| `open Mail \| Inbox` | Opens a window in front, and its app if that isn't running. `open Mail` opens an app without a window |
| `focus Inbox`, `close Inbox`, `quit Mail` | By the window's title, or the app's name. It has to be open, and only once |
| `hold command+shift`, `release` | From now on exactly these modifiers are held, or none. `left-` and `right-` say which side |
| `release-unheard` | The same, but the news of it gets lost |
| `press tab` | A key, with what is held. It goes to a shortcut of the switcher, to a key that it claimed, or into its panel, as macOS would have it. It is a mistake when that changes nothing |
| `press x in vain` | The same for a key that should change nothing |
| `type slack` | One letter after the other, all in the same moment, into the open search or else the app in front. In quotes, spaces at the ends count |
| `landed s` | What was typed while no search was open, and so went to the app in front. The next step fails without this line |
| `delete 2` | Takes letters back in the search |
| `click Mail \| Inbox`, `point Mail \| Inbox` | The pointer, on an item of the open list |
| `scroll 2`, `elsewhere` | The wheel, and a click outside the panel |
| `wait 300` | Milliseconds |
| `fingers 0.1,0.95 0.2,0.95` | Fingers land on the trackpad, each at a share of its width and height. The top edge is 1 |
| `slide 0 -0.09` | All of them go this far to the right and up |
| `lift` | All of them |

| What should be so | |
|---|---|
| `list` | The list is open with exactly the items below it. `> ` marks the selected one |
| `list hidden` | The same, but it doesn't show yet |
| `list for sl` | The same, as a search for this. In quotes, spaces at the ends count |
| `list closed` | |
| `front Mail \| Inbox` | What has the keyboard, on the Mac and as the switcher knows it. `front Mail` for an app without a window |
