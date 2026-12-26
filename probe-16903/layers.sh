#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
O="$PWD/probe-out"; mkdir -p "$O" apps
say() { echo "RESULT $(date +%T) $*" | tee -a "$O/results.txt"; }
defaults write com.apple.loginwindow TALLogoutSavesState -bool false; say "$(sw_vers -productVersion) $(sysctl -n hw.ncpu) cores, $(sysctl -n machdep.cpu.brand_string), chrome $(defaults read "/Applications/Google Chrome.app/Contents/Info" CFBundleShortVersionString 2>/dev/null)"
curl -sfL -m 400 -o a.dmg https://github.com/ardia-browser/ardia/releases/download/v0.2.53/Ardia-0.2.53.dmg
[ "$(shasum -a 256 a.dmg | cut -d' ' -f1)" = 69d772f13a2d9bd65282adf2100d49775019e062867654087620f7333f40b4a9 ] || { say "wrong checksum"; exit 1; }
hdiutil attach -nobrowse -readonly -mountpoint "$PWD/mnt" a.dmg > /dev/null; ditto --noqtn mnt/Ardia.app apps/Ardia.app; hdiutil detach mnt > /dev/null
python3 - <<'Q'
t = open("scripts/benchmarks/desktop/acperf.swift").read()
a = '    printJSON(["spec": spec, "at": (first * 10).rounded() / 10])\n    fflush(stdout)\n'
assert t.count(a) == 1
open("acperf-gap.swift", "w").write(t.replace(a, a + "    if gap > 0, !spec.hasPrefix(\"text:\") { usleep(UInt32(gap * 1000)) }\n"))
Q
swiftc -O -o "$O/screen" probe-16903/screen.swift 2> "$O/screen.log" || { say "screen didn't build $(grep error "$O/screen.log" | head -2)"; exit 1; }
swiftc -O -o "$O/acperf" acperf-gap.swift 2> "$O/swiftc.log" || { say "acperf didn't build"; exit 1; }
clang -fobjc-arc -dynamiclib -framework AppKit -framework QuartzCore -o "$O/layers.dylib" probe-16903/layers.m 2> "$O/layers.log" || { say "layers didn't build $(grep error "$O/layers.log" | head -2)"; exit 1; }
node --input-type=module -e 'const { prepareApp, INJECTION_ENTITLEMENTS } = await import(process.cwd() + "/scripts/lib/app-copy.mjs"); prepareApp(process.argv[1], process.argv[2], { entitlements: INJECTION_ENTITLEMENTS, adhoc: true });' "$PWD/apps/Ardia.app" "$PWD/apps/injected" > "$O/prepare.log" 2>&1; codesign --verify "$PWD/apps/injected/Ardia.app" || { say "signing failed $(tail -2 "$O/prepare.log")"; exit 1; }
A="$PWD/apps/injected/Ardia.app"; C="/Applications/Google Chrome.app"
loop() { pkill -9 -x "Google Chrome"; perl -e "alarm shift; exec @ARGV" "${LIMIT:-150}" node probe-16903/loop.mjs "$@" 2>&1 | tail -3 | while read -r l; do say "$l"; done; }
quiet() { for _ in $(seq 1 "${1:-40}"); do [ "$(sysctl -n vm.loadavg | awk '{print ($2 < 3.5)}')" = 1 ] && break; sleep 10; done; say "load $(sysctl -n vm.loadavg), busiest $(ps -Aceo pcpu,comm -r | sed -n 2,4p | tr '\n' ';')"; }
sudo mdutil -a -i off > /dev/null 2>&1; quiet 60
W="watch=1 gap=60 pace=1 loops=8 after=700"
D="DYLD_INSERT_LIBRARIES:$O/layers.dylib"
LIMIT=90 loop ardia "$A" url ardia-try watch=1 gap=60 pace=1 after=900 loops=3 env=$D,LAYER_LOG:$O/ardia-try.layers.txt
grep -q "ardia-try: right 3/3" "$O/results.txt" && grep -q START "$O/ardia-try.layers.txt" || { say "the first try failed, stopping"; rm -f "$O/acperf" "$O/screen"; exit 1; }
say "animations on the page: $(grep -c 'page=1' "$O/ardia-try.layers.txt")"
quiet 6
for r in 1 2 3; do
  L="shown dropped"; [ $((r % 2)) = 0 ] && L="dropped shown"
  for v in $L; do E="$D,LAYER_LOG:$O/$v-$r.layers.txt"; [ $v = dropped ] && E="$E,LAYER_DROP:1"; loop ardia "$A" url "$v-$r" $W env=$E; done
done
rm -f "$O/acperf" "$O/screen" "$O/layers.dylib"; say done
