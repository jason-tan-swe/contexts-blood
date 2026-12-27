#!/bin/sh
# Copies Blood's UI package, and the one package it needs, into pkg/.
# Usage: tools/vendor-ui.sh PATH_TO_BLOOD_CLONE [TAG]
#
# Source files are copied unchanged. Upstream tests, examples and the hosts for other platforms are
# left out, so the manifests lose the lines that name those tests. The patches in tools/ui-patches come on
# top. Nothing else is edited.
set -eu
src=$1
tag=${2:-v0.0.23}
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

git -C "$src" archive "$tag" LICENSE THIRD-PARTY-NOTICES.md pkg/ui pkg/abi | tar -x -C "$tmp"
for d in android desktop examples inbox terminal web win; do rm -rf "$tmp/pkg/ui/$d"; done
rm -rf "$tmp/pkg/abi/export_tests"
find "$tmp/pkg" -name '*_tests.blood' -type f -exec rm -f {} +
find "$tmp/pkg" -name package.blood -type f | while IFS= read -r m; do
    grep -v -e 'Batch { name: "tests"' -e '^ *test_deps: \[Dep { name: "verify" }\]$' "$m" > "$tmp/m"
    cat "$tmp/m" > "$m"
done

rm -rf "$root/pkg"
mkdir "$root/pkg"
cp -R "$tmp/pkg/ui" "$tmp/pkg/abi" "$root/pkg/"
for p in "$root"/tools/ui-patches/*.patch; do patch --no-backup-if-mismatch -d "$root" -p1 < "$p"; done
cp "$tmp/LICENSE" "$root/pkg/LICENSE"
cp "$tmp/THIRD-PARTY-NOTICES.md" "$root/pkg/THIRD-PARTY-NOTICES.md"
printf 'repository https://github.com/anomalyco/blood\ntag %s\ncommit %s\n' \
    "$tag" "$(git -C "$src" rev-parse "$tag^{commit}")" > "$root/pkg/UPSTREAM"
