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

## Read more

- [Requirements](docs/requirements.md)
- [Architecture](docs/architecture.md)
- [Blood and the UI copy](docs/toolchain.md)
- [What the probe found](docs/probe.md)
- [The review cycle](docs/review-cycle.md)

The files under `pkg/` come from Blood and keep its [MIT licence](pkg/LICENSE).
