#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
O="$PWD/probe-out"; mkdir -p "$O" apps
say() { echo "RESULT $(date +%T) $*" | tee -a "$O/results.txt"; }
defaults write com.apple.loginwindow TALLogoutSavesState -bool false; say "$(sw_vers -productVersion) $(sysctl -n hw.ncpu) cores, $(sysctl -n machdep.cpu.brand_string), chrome $(defaults read "/Applications/Google Chrome.app/Contents/Info" CFBundleShortVersionString 2>/dev/null)"
T="$(find "$AGENT_DOWNLOADS" -name artifact.tgz | head -1)"; [ -n "$T" ] || { say "no builds: $(ls -R "$AGENT_DOWNLOADS" | head -5)"; exit 1; }
mkdir -p builds apps/main; tar xzf "$T" -C builds; B="$(dirname "$(find builds -name main.app.tar.gz | head -1)")"
tar xzf "$B/main.app.tar.gz" -C apps/main
node --input-type=module -e 'const { prepareApp, INJECTION_ENTITLEMENTS } = await import(process.cwd() + "/scripts/lib/app-copy.mjs"); prepareApp(process.argv[1], process.argv[2], { entitlements: INJECTION_ENTITLEMENTS, adhoc: true });' "$PWD/apps/main/Ardia.app" "$PWD/ready/main" > "$O/prepare.log" 2>&1
codesign --verify ready/main/Ardia.app || { say "signing failed"; exit 1; }
A="$PWD/ready/main/Ardia.app"
python3 - <<'Q'
t = open("scripts/benchmarks/desktop/acperf.swift").read()
a = '    printJSON(["spec": spec, "at": (first * 10).rounded() / 10])\n    fflush(stdout)\n'
assert t.count(a) == 1
open("acperf-gap.swift", "w").write(t.replace(a, a + "    if gap > 0, !spec.hasPrefix(\"text:\") { usleep(UInt32(gap * 1000)) }\n"))
Q
swiftc -O -o "$O/screen" probe-16903/screen.swift 2> "$O/screen.log" || { say "screen didn't build $(grep error "$O/screen.log" | head -2)"; exit 1; }
swiftc -O -o "$O/acperf" acperf-gap.swift 2> "$O/swiftc.log" || { say "acperf didn't build"; exit 1; }
clang -fobjc-arc -dynamiclib -framework AppKit -framework QuartzCore -framework Metal -framework IOSurface -o "$O/layers.dylib" probe-16903/keys.m 2> "$O/layers.log" || { say "tracer did not build $(grep error "$O/layers.log" | head -2)"; exit 1; }
C="/Applications/Google Chrome.app"
loop() { pkill -9 -x "Google Chrome"; perl -e "alarm shift; exec @ARGV" "${LIMIT:-150}" node probe-16903/loop.mjs "$@" 2>&1 | tail -3 | while read -r l; do say "$l"; done; }
quiet() { for _ in $(seq 1 "${1:-40}"); do [ "$(sysctl -n vm.loadavg | awk '{print ($2 < 3.5)}')" = 1 ] && break; sleep 10; done; say "load $(sysctl -n vm.loadavg), busiest $(ps -Aceo pcpu,comm -r | sed -n 2,4p | tr '\n' ';')"; }
sudo mdutil -a -i off > /dev/null 2>&1; quiet 60
W="watch=1 gap=60 pace=1 loops=8 after=700"
W="watch=1 gap=90 pace=1 loops=6 after=700 tail=12"
one() { case $1 in
  chrome) loop chrome "$C" url "chrome-$2" $W ;;
  spotkey) loop ardia "$A" url "$1-$2" $W env=ARDIA_GPUI_HAND_OVER:spot,ARDIA_GPUI_KEY_PRESENT:1 ;;
  *) loop ardia "$A" url "$1-$2" $W env=ARDIA_GPUI_HAND_OVER:$1 ;;
esac; }
for r in 1 2 3 4 5 6; do L="off spot"; [ $((r % 2)) = 0 ] && L="spot off"; for v in $L; do one $v $r; done; done
one chrome 1; one chrome 2
for v in off spot; do loop ardia "$A" url "film$v" watch=1 shots=1 gap=90 pace=1 loops=3 after=700 tail=12 env=ARDIA_GPUI_HAND_OVER:$v; done
command -v ffmpeg > /dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install -q ffmpeg > "$O/brew.log" 2>&1
python3 -I probe-16903/film.py "$O" 2>&1 | tail -2 | while read -r l; do say "SIDE $l"; done
grep -oE "(off|spot)-[0-9]: right|cpu [0-9.]+ %" "$O/results.txt" | paste - - | while read -r l; do say "SIDE $l"; done
rm -rf "$O"/film*
python3 -I probe-16903/letters.py "$O" 2>&1 | while read -r l; do say "$l"; done
rm -f "$O"/acperf "$O"/screen "$O"/layers.dylib "$O"/*.frames.jsonl "$O"/*.layers.txt "$O"/*.png "$O"/*.app.log; gzip -f "$O/small.jsonl"; say "kept $(du -k "$O" | tail -1 | cut -f1) KB"; say done
