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
A="$PWD/apps/Ardia.app"; C="/Applications/Google Chrome.app"
loop() { pkill -9 -x "Google Chrome"; perl -e "alarm shift; exec @ARGV" "${LIMIT:-150}" node probe-16903/loop.mjs "$@" 2>&1 | tail -3 | while read -r l; do say "$l"; done; }
quiet() { for _ in $(seq 1 "${1:-40}"); do [ "$(sysctl -n vm.loadavg | awk '{print ($2 < 3.5)}')" = 1 ] && break; sleep 10; done; say "load $(sysctl -n vm.loadavg), busiest $(ps -Aceo pcpu,comm -r | sed -n 2,4p | tr '\n' ';')"; }
sudo mdutil -a -i off > /dev/null 2>&1; quiet 60
W="watch=1 gap=60 pace=1 loops=8 after=700"
LIMIT=90 loop ardia "$A" url ardia-try watch=1 gap=60 pace=1 after=900 loops=3 env=ARDIA_GPUI_LATENCY_LOG:1
grep -q "ardia-try: right 3/3" "$O/results.txt" || { say "the first try failed, stopping"; rm -f "$O/acperf" "$O/screen"; exit 1; }
quiet 6
for r in 1 2 3 4; do
  L="base latency1 nolink nodirect"; [ $((r % 2)) = 0 ] && L="nodirect nolink latency1 base"
  for v in $L; do
    case $v in base) E=ARDIA_GPUI_LATENCY_LOG:1 ;; latency1) E=ARDIA_GPUI_LATENCY_LOG:1,ARDIA_GPUI_FRAME_LATENCY:1 ;; nolink) E=ARDIA_GPUI_LATENCY_LOG:1,ARDIA_GPUI_METAL_DISPLAY_LINK:0 ;; nodirect) E=ARDIA_GPUI_LATENCY_LOG:1,ARDIA_GPUI_DIRECT_PRESENT:0 ;; esac
    loop ardia "$A" url "$v-$r" $W env=$E
  done
done
loop chrome "$C" url chrome-5 $W
rm -f "$O/acperf" "$O/screen"; say done
