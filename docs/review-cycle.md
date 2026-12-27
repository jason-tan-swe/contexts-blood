# The review cycle

The owner requires this for every piece of work, without exception. While it is being built, four checker
agents, one on Fable 5.2 and three on Opus 5.6, all at medium effort, make sure that there is no scope creep,
that it meets the product requirements, that its tests reflect the intended behaviour, and that no major bug is
left.

A piece of work is one or a few backlog tasks that make sense together. The cycle runs on each piece, not
once at the end of a milestone.

1. **Branch.** Work on a branch, never on `main`.
2. **Build it with its tests.** Run `tools/check.sh` until it passes, then push, and CI runs it again. If the
   piece changes `mac/`, `probe/`, `tools/check-mac.sh` or anything else that only a Mac can check, start the
   hosted Macs too, which run `tools/check-mac.sh`. `CLAUDE.md` says how.
3. **Check.** Start four checker agents at the same time, all at medium effort: one on Fable 5.2 and three
   on Opus 5.6. If one of those models can't be used, tell the owner. Don't replace it with another.
4. **Fix.** Fix every major finding, and each minor one that is right and cheap. Write down why a finding
   was turned down.
5. **Check again.** Four new checkers look at the result. Repeat until none of them has a major finding.
6. **Record it** in `docs/reviews/`, one file for each piece: what each round found and how it ended.
7. **Merge.** Move `main` forward to the commit that passed. The owner lets anything be merged
   once it is approved in this cycle, so this needs no further question. Approved means that CI passed, on
   the Macs too where the piece needs them, and none of the four checkers has a major finding.

## What a checker gets

- The code: the branch, and what changed against `main`.
- `docs/requirements.md`, and the "Done when" of the tasks in `docs/backlog.md`.
- The CI results, if there are any.

It doesn't get the author's opinion of the work, or what earlier checkers said. From the second round on it
gets the list of findings that were fixed, so that it can confirm the fixes, and those turned down, with the
reasons.

## What a checker looks for

1. **Scope creep:** anything that no requirement and no task in this piece asks for.
2. **Requirements:** anything asked for that is missing or behaves differently.
3. **Tests:** behaviour that no test covers, and tests that would still pass if the behaviour broke.
4. **Major bugs:** crashes, hangs, lost or wrong events, leaks, races, and anything that could leave the Mac
   in a bad state, such as Command-Tab staying off.

Each finding names the file and line, says what goes wrong and when, and is marked major or minor. Major
means that it breaks a requirement or a "Done when", loses or corrupts something, or hides one of these.
A checker reads and runs code but changes nothing in the repository.
