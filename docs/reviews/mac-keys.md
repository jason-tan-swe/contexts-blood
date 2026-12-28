# The Mac layer, keys, system and bundle: N-04 to N-07

## Round 1

One checker on Fable 5.2 and three on Opus 5.6, all at medium effort, on commit `f5b90b6`, which had passed every
check on macOS 26. None found a way for Command-Tab to stay off after one thing went wrong. Two findings were major,
both fixed:

| Major finding | Fix |
|---|---|
| When the lift of Fn went unseen, letters stayed claimed and typing was blocked | Any key without the Fn flag means that Fn is up, and what is held is read again when Secure Input changes |
| After app and guard were both killed, the next app could take "off" for the original state, and a second death of the guard left Command-Tab off | Only the guard says what it found. When it dies, the app starts another at once, which goes by the record |

Minor findings that were fixed: the guard ignored a request to stop, because the app's thread blocks signals; a
watch that was cut off started again without the permission and without limit; a repeat dropped during `HoldKeys` let
the later ones through; the outcome of a shortcut went by its state and not by the guard's answer; badges stayed after
they were switched off, and one could be missing for an app that had just started; start at login could say `Ok` while
macOS waits for approval; an app that saw a scroll begin never saw it end; the rest of a held scroll got through when
the core let go early; the scroll watch could stay on; a command after a stop used a run loop that was gone; and
`tools/check-mac.sh` failed on a Mac that isn't a hosted one. Following the fingers moved to `filter.c`, so that Linux
tests it. New tests cover each of these, a full disk, a quick restart, an app that dies before it reads an answer, a
watch that macOS cuts off or forbids, the longest hold, a stop with a claim standing, and the guard in the bundle.

Turned down:

- The input source isn't put back after a crash. The Mac still types, the menu bar switches it, and teaching the
  guard about it adds risk to what protects Command-Tab. It is written down in docs/mac-layer.md.
- The settings page on macOS 27.3 may be the wrong one. That needs a Mac that has it, and is on the list in docs/mac-layer.md.
- When the permission goes, Command-Tab stays as it is, and the core decides that. Round 2 showed that the core doesn't,
  so this was fixed after all.

A run on macOS 27 then showed one more: asked what is held, macOS takes the right Command for the left one. The
layer now goes by the modifier flags.

## Round 2

Four new checkers with the same models, on commit `47c030c`. One had no major finding. The others had these, all fixed:

| Major finding | Fix |
|---|---|
| Without the permission, Command-Tab stayed off although the app couldn't switch either | The layer refuses to switch it off then, and puts it back when the permission goes |
| The first touch on a trackpad could crash the app, because the object for a trackpad may not allow copies | A table that doesn't copy its keys |
| The limit on restarting a watch did nothing, because the core asks for it again at once | The layer refuses until ten seconds are over |

Minor findings that were fixed: a scan told old modifiers, one cut-off counted several times, requests that waited when
the guard died were refused instead of passed on to the next one, a guard killed just before the app quit left its work
to the next start, the guard's record could be half written, an app that saw fingers rest never saw their scroll end,
and an input source could still be switched after a stop. New tests cover these, what is held without a watch, the last
fallback without any guard, an app that macOS itself opened, orders that arrive in pieces, and what mutations of the
filter and the guard had shown to be untested.

Turned down:

- The guard doesn't notice an app that hangs. Crashes, forced stops and frozen apps on the owner's Mac are H-03, and
  docs/mac-layer.md says what to do.

## Round 3: approved

Four new checkers with the same models, on commit `44b02ce`, where every check worked on macOS 15, 26 and 27. None had a
major finding, and all four confirmed the fixes. These minor ones were fixed afterwards: `tools/app.sh remove` left the
permission behind on macOS 15 and 26, a watch that had been cut off too often stayed off until something asked for it,
an order that the guard was still working on when the permission went was carried out, a scan could tell a modifier that
had just been let go, and a shortcut changed in System Settings wasn't noticed until the next scan. A second copy of the
app can't start any more. New tests cover the rest after repeated cut-offs, a stop right after the guard was killed, the
word that the permission changed, a shortcut that was off before, and two cases of the filter.

After the round, the gesture (C-06) was merged. It lets go of the scrolling while fingers are still down when they do
something else, and expects them to scroll then. The fix of round 1 for "the rest of a held scroll" had made that
impossible, so it now depends on whether fingers are down. The checkers of the window part looked at this change too.

## A crash while stopping

After everything was merged, the tests of the Mac layer crashed on macOS 15 and 26 in some runs, always in the stop.
`input_stop` told the input thread to end and then looked up in that thread's dictionary what to wait for, but the
dictionary goes with the thread. When the thread was quick, nothing was left there and the wait crashed. It is looked up
first now. The user would have seen the app crash while quitting, after macOS had its shortcuts back.

Four checkers with the usual models looked at commit `efd0a9e`, and none had a finding that needed a change. The tests of
the Mac layer then passed on macOS 15, 26 and 27.

Two checks of `mac/trial` failed once each on a busy hosted macOS 26 and passed when run again: "windows that stay open are
never said to be closed" and "a raise that never works says so". Whether that is the check or the layer isn't known yet.
