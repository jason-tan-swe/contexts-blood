# The Mac layer, windows and Spaces: N-01, N-02 and N-03

## Round 1

One checker on Fable 5.2 and three on Opus 5.6, all at medium effort, on commit `f5b90b6`, which had passed every
check on macOS 26. They had these major findings, all fixed:

| Major finding | Fix |
|---|---|
| Of two quick switches to different apps, the second could be given up, because late word of the first looked like the user going elsewhere | Word that comes within a quarter of a second of a raise is about something earlier, and doesn't count |
| Mac tabs on a Space that doesn't show would be listed as windows of their own | Windows that macOS wouldn't show there are left out |
| A window that closed while its app was being read came back | The reading leaves out what closed during it, and the app is read again |
| A window that opened out of sight could stay missing after its Space showed | What is out of sight is read for each look at an app, and a Space that shows brings the apps with unknown windows up to date |

Minor findings that were fixed: a doubtful window closed at once when a window opened on another Space, one refused
question ended the search for good, any error counted as a closed window, a scan's group leaked when an app quit, a
raise went on after a stop, asked the app a slow question first and never counted a floating window as in front, an
app that came to the front before it was known never became the front app, an old reading could tell an old focus, a
window that came back from the Dock got no focus event, a data race on a window's element, and an app that never
answers was asked every 8 seconds for good. The trial now compares exact titles and covers two quick switches, a
raise whose first or every push is lost, going elsewhere during a raise, tabs and new windows out of sight, windows
that close at once, and undoing minimize and hide.

Turned down:

- A raise that hasn't worked for a second can still take the keyboard back when the user meanwhile picks another
  window of the app that was in front. It needs a raise that already failed twice, and telling the two apart would
  mean asking that app too.
- A window dragged to another Space in Mission Control shows its old Space until its app is used or another Space
  shows. macOS doesn't announce it, and nothing should poll. It is written down in docs/mac-layer.md.

## Round 2

Four new checkers with the same models, on commit `47c030c`. One had no major finding. The others had these, all fixed:

| Major finding | Fix |
|---|---|
| A window moved to a Space that was just made dropped out of the list | A Space that isn't known yet makes the layer read the Spaces again, and never counts against a window |
| A raise held up by an app that hangs could still take the front from a newer one | It looks for a newer switch right before it pushes |
| A window with an open sheet would never count as having the keyboard | The window under the sheet counts |
| Two known windows that turn into Mac tabs could both stay listed | A look at one window no longer settles whether its app still lists it |
| The trial's test of two quick switches would have passed without the fix | The first switch now always leaves the app in front |

Minor findings that were fixed: a window that no search can find was searched for again at each change of Spaces, the
search held up the news of the focus, activating one of two copies of an app could bring the other, retries of an app
that hangs piled up, a raise behind a modal dialog was refused after three seconds, and a failed private call counted as
an empty answer. The trial has a check for each fix that a hosted Mac can show.

Turned down:

- Word of an earlier switch that takes longer than a quarter of a second still ends a raise, and a click elsewhere within
  that time doesn't. Any limit has both sides, and a person can't click that soon after asking for a switch.
- An app that hangs while it is asked to bring a window back from the Dock does so when it recovers, and the window then
  covers the newer one. The keyboard stays where it belongs. The request can't be taken back.
- Reading what is out of sight costs a little for each look at an app. The speed targets are measured in H-02.
- An app that is only introduced because it owns Secure Input stays known to the core until the next scan. It has no
  windows, so nothing shows it.

## Round 3

Four new checkers with the same models, on commit `44b02ce`, where every check worked on macOS 15, 26 and 27. Two had
the same major finding and the others had none:

| Major finding | Fix |
|---|---|
| A window on every Space was said to be closed while a full-screen Space showed | It counts as out of sight when none of its Spaces shows |

Minor findings that were fixed: the search still held up the news of the focus, Mac tabs behind another were searched for
again at each change of Spaces, a raise behind a modal dialog said `Ok`, a dialog that an app keeps above its window
ended a raise as refused, a raise could undo a minimize or a hide that came after it, and the halves of Split View are
taken for their full-screen Space. The trial now also covers a modal dialog, both copies of an app, the list after the
permission comes back, and that no open window is ever said to be closed.

Turned down:

- An app that answers a request for its reports with an unusual error isn't asked for them again. Trying again until it
  works would leave such an app out of the list for good.
- `ActivateApp` for one of two copies of an app doesn't make it open a window when it has none. macOS can't address the
  request for that to one copy.
- An app that is opened just before another window is raised could come forward last. It can't be withdrawn, and the
  core learns what is in front.

## Round 4: approved

Four new checkers with the same models, on commit `9040041`. None had a major finding, and all four confirmed the fixes
and the change to scrolling. These minor ones were fixed afterwards: a raise accepted a window of the same app in front too
early, one look at a modal dialog was enough to refuse a raise, minimizing or hiding one window ended the raise of
another, both halves of Split View could count as two Spaces, and momentum could reach an app that saw no scroll begin.
The trial now also has a window on every Space, a minimize during a raise, and a raise that can't get past a dialog.

Turned down: a window that one search missed and that is minimized when its Space shows turns up only at its app's next
report. Searching for it at every change of Spaces is what round 3 took out.

## Round 5: approved

Four new checkers with the same models, on commit `4d360c7`, for what had changed since round 4. None had a major finding.
A run on macOS 27 then showed one of their minor ones for real: a raise to another Space could be called done while the old
Space was still in front, because the window already had the keyboard. A raise now waits longer after its last push, and
the window itself has to be on the screen. Also fixed: going back to the old input source could be lost when it was used
again at once or when the app stopped just then, it could undo a choice made in the same moment, and momentum could reach
an app after two holds in a row. The trial now also has a minimize of another window during a raise, and a time limit
that tells a dialog's refusal from giving up.

Not covered by the trial: Split View, because no program can set it up on a hosted Mac. It is on the list for the
owner's Mac.
