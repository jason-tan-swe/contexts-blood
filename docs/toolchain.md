# Blood and the UI copy

Blood is early and changes without keeping old code working, so this project uses one release and moves
only on purpose.

| What | Pinned to | Where the pin is |
|---|---|---|
| Blood | 0.0.23 | `workspace.blood`, and with its checksums in `tools/install-blood.sh` |
| The UI package | tag `v0.0.23` of the Blood repository | `pkg/UPSTREAM` |

`tools/install-blood.sh` downloads the release from GitHub and refuses it if the checksum differs.

## The UI copy

`pkg/ui` and `pkg/abi` are copied from Blood by `tools/vendor-ui.sh`. The source files are unchanged.
The copy leaves out upstream's tests and examples and the parts for Android, Windows, the web, terminals
and the desktop services, and the manifests lose the lines that name the missing tests.

Blood is under the MIT licence, kept in `pkg/LICENSE`, with its third-party notices beside it.

Don't edit files under `pkg/` by hand. If the project ever needs a fix there, add it as a patch that the
script applies, so that the next copy keeps it.

## Moving to a newer release

1. Put the new version in `workspace.blood`, and the version and checksums in `tools/install-blood.sh`.
   The checksums are in the release's `SHA256SUMS.txt`.
2. Clone the Blood repository and run `tools/vendor-ui.sh PATH_TO_CLONE vX.Y.Z`.
3. Run `blood run mac.header.main` and `tools/check.sh`, and fix what no longer compiles. The release's
   `UPGRADE.md` lists what changed.
4. Push a branch, start the hosted Macs as `CLAUDE.md` says, and wait for them.
