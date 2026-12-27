# contexts-blood

A fast, plain window switcher for the Mac, written in [Blood](https://github.com/anomalyco/blood). It
follows what [Contexts](https://contexts.co) does, for one person's Apple Silicon Mac.

It isn't usable yet. So far it proves that Blood and macOS can talk to each other. The
[backlog](docs/backlog.md) shows what comes next.

## Build it

```sh
tools/install-blood.sh   # the pinned Blood compiler, into ~/.blood
tools/check.sh           # everything that can be checked without a Mac
tools/check-mac.sh       # the rest, on macOS 15 or newer with Xcode's command line tools
```

Both checks leave the programs in `build/`. `build/probe` reports which Mac calls work on the Mac it runs on.

## Set it up

`build/contexts-blood --print-settings` prints a settings file that explains every option. Put it, or only the lines
that you want to change, into `~/.config/contexts-blood/settings.toml`. The running app follows the file, and
`--check-settings` says what is wrong with it. `--key-names` says what the file calls the keys you press.

To put it on your own Mac:

```sh
tools/app.sh certificate   # once, so that macOS remembers the permission between builds
tools/app.sh install       # builds it, puts it in /Applications and opens it
tools/app.sh remove
```

If Command-Tab should ever stay off, start the app again or run
`/Applications/contexts-blood.app/Contents/MacOS/contexts-blood-guard --restore`.

## Read more

- [Requirements](docs/requirements.md)
- [Architecture](docs/architecture.md)
- [Blood and the UI copy](docs/toolchain.md)
- [The Mac layer](docs/mac-layer.md)
- [What the probe found](docs/probe.md)
- [Session scripts](docs/sessions.md)
- [The review cycle](docs/review-cycle.md)

The files under `pkg/` come from Blood and keep its [MIT licence](pkg/LICENSE).
