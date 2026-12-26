#!/usr/bin/env bash
set -uo pipefail
FIX=$1; BASE=$2; OUT=$PWD/target/film; mkdir -p "$OUT" "$HOME/apps"
command -v ffmpeg >/dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install -q ffmpeg >/dev/null 2>&1
engine() { packages/ardiacore/scripts/fetch-engine.sh --help 2>&1 | head -30 | sed 's/^/PROOF engine: /'; }
build() { git checkout -q "$2" -- crates && scripts/build-gpui-macos.sh --out "$HOME/apps/$1" > "$OUT/build-$1.txt" 2>&1; echo "PROOF build $1=$?"; tail -5 "$OUT/build-$1.txt" | sed 's/^/PROOF   /'; }
build before "$BASE"; build after "$FIX"
B=$(find "$HOME/apps/before" -maxdepth 2 -name '*.app' | head -1); A=$(find "$HOME/apps/after" -maxdepth 2 -name '*.app' | head -1); echo "PROOF apps $B $A"; ls "$A/Contents/Frameworks" | head -5 | sed 's/^/PROOF frameworks /'
python3 film-prep.py && scripts/agent/film-flow --scenario webkit-back --before "$B" --after "$A" --mode light --out "$OUT/back.mp4" > "$OUT/film.txt" 2>&1; echo "PROOF film=$?"; tail -30 "$OUT/film.txt" | cut -c1-300 | sed 's/^/PROOF   /'; ls -la "$OUT" | sed 's/^/PROOF /'
