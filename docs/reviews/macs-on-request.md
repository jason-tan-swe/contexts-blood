# Hosted Macs only when asked

Not a backlog task. The repository is private and hosted Mac minutes count about ten times, so a push now
runs Linux only, and the Macs are started by hand.

## Round 1: approved

One checker on Fable 5.2 and three on Opus 5.6, all at medium effort, on commit `37c34f3`. None had a major
finding. These minor ones were fixed:

- A push would have cancelled Macs that were already running. The two kinds of run no longer share a group.
- The documents say which changes need the Macs, that a green push doesn't cover them, and that B-03 changed.

No Mac has run under the new condition yet. A run started by hand was cancelled during its Linux part.
