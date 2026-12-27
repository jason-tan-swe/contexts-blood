#!/usr/bin/env bash
# What only a Mac can check: the Objective-C compiles, macOS wakes Blood, and which Mac calls work.
# Leaves the program, the probe and its report in build/.
set -euo pipefail
cd "$(dirname -- "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
mkdir -p build

# The packages in package.lock, which a fresh machine doesn't have yet.
blood pkg fetch

blood test app bridge mac probe
blood build app.main -o build/contexts-blood
blood build probe.main -o build/probe
build/contexts-blood --check
blood build stage.windows.main -o build/windows
build/windows
build/probe > build/probe.md
cat build/probe.md
