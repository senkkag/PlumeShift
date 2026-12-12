#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
sdk="$PWD/build/sunbird"
rev=f5d3c13b336d0e002cf5079dc3b22d51c22dd738
if [ ! -d "$sdk" ]; then
  git clone --no-checkout https://github.com/sunbird-tools/sunbird.git "$sdk"
  git -C "$sdk" checkout --detach "$rev"
fi
test "$(git -C "$sdk" rev-parse HEAD)" = "$rev"
(cd "$sdk" && cargo build --locked -p plugin-pack)
"$sdk/target/debug/plugin-pack" plugins/sunbird/plumeshift plugins/sunbird/plumeshift-logger --out build/plugins
