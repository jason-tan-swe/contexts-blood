# Blood and the UI copy

Blood is early and changes without keeping old code working, so this project uses one release and moves
only on purpose.

| What | Pinned to | Where the pin is |
|---|---|---|
| Blood | 0.0.23 | `workspace.blood`, and with its checksums in `tools/install-blood.sh` |
| The UI package | tag `v0.0.23` of the Blood repository | `pkg/UPSTREAM` |

`tools/install-blood.sh` downloads the release from GitHub and refuses it if the checksum differs.

## The UI copy

`pkg/ui` and `pkg/abi` are copied from Blood by `tools/vendor-ui.sh`. The source files are unchanged
except for the patches in `tools/ui-patches`, which the script applies:

| Patch | Why |
|---|---|
| `panels-can-be-beside-the-dock.patch` | A panel wasn't moved to where the Dock is, and so not to the edge that the Dock is on |
| `panels-can-be-thin.patch` | A window couldn't be thinner than 16 points, and the sidebar that waits at the edge is a line of 2 |
| `panels-get-command-keys.patch` | The package's menu bar took Command-Q, H, M and W before a panel could see them, though the app shows no menu bar |
| `panels-get-the-right-button.patch` | On a Mac the package reports only the left button, and the sidebar's menu is under the right one |
| `panels-have-clear-corners.patch` | A panel had an opaque square behind it, which would show at its round corners |
| `quit-does-not-stop-a-logout.patch` | The package refuses to quit until its windows have closed, and that cancels a logout or restart |
| `sleep-with-several-windows.patch` | On macOS, an app with more than one window sleeps until something happens, instead of waking 60 times a second |

The copy leaves out upstream's tests and examples and the parts for Android, Windows, the web, terminals
and the desktop services, and the manifests lose the lines that name the missing tests.

Blood is under the MIT licence, kept in `pkg/LICENSE`, with its third-party notices beside it.

Don't edit files under `pkg/` by hand. A fix that the project needs there is a patch in `tools/ui-patches`, so
that the next copy keeps it. If a patch no longer applies to a newer release, the script stops.

## Moving to a newer release

1. Put the new version in `workspace.blood`, and the version and checksums in `tools/install-blood.sh`.
   The checksums are in the release's `SHA256SUMS.txt`.
2. Clone the Blood repository and run `tools/vendor-ui.sh PATH_TO_CLONE vX.Y.Z`.
3. Run `blood run mac.header.main` and `tools/check.sh`, and fix what no longer compiles. The release's
   `UPGRADE.md` lists what changed.
4. Push a branch, start the hosted Macs as `CLAUDE.md` says, and wait for them.
