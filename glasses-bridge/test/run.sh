#!/bin/bash
# Tries the bridge against a stand-in library: the packets' angles, the rate, and quitting. No glasses needed.
set -euo pipefail
cd "$(dirname "$0")"
OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT
EXT=so; [ "$(uname)" = Darwin ] && EXT=dylib
cc -Wall -Wextra -O2 ../glasses_bridge.c -o "$OUT/glasses-bridge" -lm -ldl
cc -shared -fPIC fake_glasses.c -o "$OUT/libglasses.$EXT" -lm
cc -shared -fPIC fake_carina.c -o "$OUT/libcarina_vio.$EXT"
"$OUT/glasses-bridge" --check
python3 -I check.py "$OUT/glasses-bridge"
