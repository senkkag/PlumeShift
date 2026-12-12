#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
rev=f5d3c13b336d0e002cf5079dc3b22d51c22dd738
test -d build/sunbird || ./plugins/build.sh
work=$(mktemp -d "$PWD/build/sidebar-check.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
git -C build/sunbird archive "$rev" | tar -xf - -C "$work"
patch -s -p1 -d "$work" < plugins/sidebar/menu.patch
export CARGO_TARGET_DIR="$PWD/build/sidebar-src/target"
(cd "$work" && cargo check --locked -p phoenix-runtime-desktop)
