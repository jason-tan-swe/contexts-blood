# contexts-blood

A window switcher for the Mac, written in Blood, for its owner's own use.

- What it must do: `docs/requirements.md`. Tasks and what counts as done: `docs/backlog.md`.
- How it is built: `docs/architecture.md`, and the Mac side `docs/mac-layer.md`. Pinned versions: `docs/toolchain.md`.
- **Every piece of work goes through `docs/review-cycle.md`**: four checker agents, one on Fable 5.2 and
  three on Opus 5.6, all at medium effort, until none has a major finding.

## Working here

- `tools/install-blood.sh` installs the pinned compiler. `tools/check.sh` runs everything that needs no Mac.
- `blood guide list` shows the language guides. `blood test FILE -k TEXT` is the fast inner loop.
- Work on a branch. CI doesn't run on `main`, which only moves to a commit that has passed. A green
  run after a push says nothing about the Macs, because it skips them.
- A push is checked on Linux only. Hosted Macs cost nothing, because the repository is public, but they join
  only a run that is started by hand. When a batch of changes touches what only a Mac can check, start them
  once for all of it: `gh api -X POST repos/{owner}/{repo}/actions/workflows/check.yml/dispatches -f ref=BRANCH`.
  Add `-f 'inputs[macs]=macos-26'` for one version, and `-f 'inputs[part]=layer'` for only the Mac layer.
- Don't edit `pkg/` or `mac/shim_types.h` by hand. Both are generated.
- Copy no code from AltTab. It is under the GPL.
- Anyone can read this repository. Put no names, personal details, quotes from chats or private links in it.
