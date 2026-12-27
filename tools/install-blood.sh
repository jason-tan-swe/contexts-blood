#!/bin/sh
# Installs the one Blood release this project is pinned to, into ~/.blood, after checking it against the
# checksums below. They are the ones published with the release.
# To move to another release, see docs/toolchain.md.
set -eu
version=0.0.23
case "$(uname -sm)" in
    "Linux x86_64") host=linux-x86_64 sum=22bc7b4896607dfc0d69dab91db54416b94367b81646e77d12054f682866ec9a ;;
    "Linux aarch64") host=linux-arm64 sum=d91624e00ac7560d213b17b6e0e44bd147710971a15a4fbd6985bf6efb506d7e ;;
    "Darwin arm64") host=macos-arm64 sum=f211878a859e2c230a952092a10b07979783afc18d68ab321f4ea927c3e34355 ;;
    *) echo "Blood has no release for $(uname -sm)" >&2; exit 1 ;;
esac
target="$HOME/.blood/toolchains/v$version"
if [ ! -x "$target/blood" ]; then
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    curl -fsSL --retry 3 -o "$tmp/blood.tar.gz" \
        "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-$host.tar.gz"
    if command -v sha256sum >/dev/null; then actual=$(sha256sum "$tmp/blood.tar.gz"); else actual=$(shasum -a 256 "$tmp/blood.tar.gz"); fi
    if [ "${actual%% *}" != "$sum" ]; then echo "checksum mismatch: ${actual%% *}" >&2; exit 1; fi
    mkdir -p "$target.new"
    tar -xzf "$tmp/blood.tar.gz" -C "$target.new"
    mv "$target.new" "$target"
fi
mkdir -p "$HOME/.blood/bin"
ln -sfn "$target/blood" "$HOME/.blood/bin/blood"
"$HOME/.blood/bin/blood" --version
