#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
O="$PWD/probe-out"; mkdir -p "$O" apps
say() { echo "RESULT $(date +%T) $*" | tee -a "$O/results.txt"; }
defaults write com.apple.loginwindow TALLogoutSavesState -bool false; say "$(sw_vers -productVersion) $(sysctl -n hw.ncpu) cores, $(sysctl -n machdep.cpu.brand_string), chrome $(defaults read "/Applications/Google Chrome.app/Contents/Info" CFBundleShortVersionString 2>/dev/null)"
T="$(find "$AGENT_DOWNLOADS" -name artifact.tgz | head -1)"; [ -n "$T" ] || { say "no builds: $(ls -R "$AGENT_DOWNLOADS" | head -5)"; exit 1; }
mkdir -p builds apps/main apps/fix; tar xzf "$T" -C builds; B="$(dirname "$(find builds -name main.app.tar.gz | head -1)")"
tar xzf "$B/main.app.tar.gz" -C apps/main; cp -cR apps/main/Ardia.app apps/fix/; gunzip -c "$B/fix.gz" > apps/fix/Ardia.app/Contents/MacOS/Ardia; chmod +x apps/fix/Ardia.app/Contents/MacOS/Ardia
for v in main fix; do
  node --input-type=module -e 'const { prepareApp, INJECTION_ENTITLEMENTS } = await import(process.cwd() + "/scripts/lib/app-copy.mjs"); prepareApp(process.argv[1], process.argv[2], { entitlements: INJECTION_ENTITLEMENTS, adhoc: true });' "$PWD/apps/$v/Ardia.app" "$PWD/ready/$v" > "$O/prepare-$v.log" 2>&1
  codesign --verify "ready/$v/Ardia.app" || { say "signing $v failed $(tail -2 "$O/prepare-$v.log")"; exit 1; }
  say "$v $(shasum -a 256 "apps/$v/Ardia.app/Contents/MacOS/Ardia" | cut -c1-16) from $(cut -c1-12 "$B/commit")"
done
python3 - <<'Q'
t = open("scripts/benchmarks/desktop/acperf.swift").read()
a = '    printJSON(["spec": spec, "at": (first * 10).rounded() / 10])\n    fflush(stdout)\n'
assert t.count(a) == 1
open("acperf-gap.swift", "w").write(t.replace(a, a + "    if gap > 0, !spec.hasPrefix(\"text:\") { usleep(UInt32(gap * 1000)) }\n"))
Q
swiftc -O -o "$O/screen" probe-16903/screen.swift 2> "$O/screen.log" || { say "screen didn't build $(grep error "$O/screen.log" | head -2)"; exit 1; }
swiftc -O -o "$O/acperf" acperf-gap.swift 2> "$O/swiftc.log" || { say "acperf didn't build"; exit 1; }
C="/Applications/Google Chrome.app"
loop() { pkill -9 -x "Google Chrome"; perl -e "alarm shift; exec @ARGV" "${LIMIT:-150}" node probe-16903/loop.mjs "$@" 2>&1 | tail -3 | while read -r l; do say "$l"; done; }
quiet() { for _ in $(seq 1 "${1:-40}"); do [ "$(sysctl -n vm.loadavg | awk '{print ($2 < 3.5)}')" = 1 ] && break; sleep 10; done; say "load $(sysctl -n vm.loadavg), busiest $(ps -Aceo pcpu,comm -r | sed -n 2,4p | tr '\n' ';')"; }
sudo mdutil -a -i off > /dev/null 2>&1; quiet 60
W="watch=1 gap=90 pace=1 loops=6 after=700 tail=12"
for v in main fix; do LIMIT=90 loop ardia "$PWD/ready/$v/Ardia.app" url "try$v" watch=1 gap=60 pace=1 after=900 loops=3; grep -q "try$v: right 3/3" "$O/results.txt" || { say "$v failed its first try, stopping"; exit 1; }; done
quiet 6
for r in 1 2 3 4 5 6 7 8; do L="main fix"; [ $((r % 2)) = 0 ] && L="fix main"; for v in $L; do loop ardia "$PWD/ready/$v/Ardia.app" url "$v-$r" $W; done; [ $((r % 4)) = 0 ] && loop chrome "$C" url "chrome-$r" $W; done
for v in main fix; do loop ardia "$PWD/ready/$v/Ardia.app" url "film$v" $W shots=1 loops=3; done
python3 -I - "$O/loops.jsonl" <<'Q' | while read -r l; do say "SIDE $l"; done
import json, random, statistics as st, sys
R = {r["name"]: r for r in map(json.loads, open(sys.argv[1]))}; random.seed(1)
def ci(d): b = sorted(st.mean(random.choices(d, k=len(d))) for _ in range(20000)); return f"mean {st.mean(d):+.2f}, 95 % {b[500]:+.2f} to {b[19500]:+.2f}, pairs {[round(x, 1) for x in d]}"
for key in ("cpu", "screen"): print(key, "fix minus main", ci([R[f"fix-{k}"][key] - R[f"main-{k}"][key] for k in range(1, 9)]))
for side in ("main", "fix"): print(side, "request after Enter", [round(st.median(e["afterEnter"] for e in R[f"{side}-{k}"]["each"] if e.get("afterEnter"))) for k in range(1, 9)])
Q
python3 -I probe-16903/letters.py "$O" 2>&1 | while read -r l; do say "$l"; done
command -v ffmpeg > /dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install -q ffmpeg > "$O/brew.log" 2>&1
python3 -I probe-16903/film.py "$O" 2>&1 | tail -2 | while read -r l; do say "SIDE $l"; done
rm -rf "$O"/film* "$O"/acperf "$O"/screen "$O"/*.frames.jsonl "$O"/*.app.log "$O"/*before.png; gzip -f "$O/small.jsonl"; say done
