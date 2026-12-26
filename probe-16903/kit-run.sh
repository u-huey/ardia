#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")" || exit 1
O="$PWD/probe-out"
say() { echo "RESULT $(date +%T) $*" | tee -a "$O/results.txt"; }
[ "$("$O/acperf" canpost)" = '{"allowed":true}' ] || { say "keys aren't allowed here, stopping"; exit 1; }
say "$(sw_vers -productVersion) $(sysctl -n machdep.cpu.brand_string), load $(sysctl -n vm.loadavg)"
for r in $(seq 1 "${ROUNDS:-4}"); do
  L="off on"; [ $((r % 2)) = 0 ] && L="on off"
  for v in $L; do
    k=0; [ $v = on ] && k=1
    perl -e 'alarm shift; exec @ARGV' 80 node probe-16903/loop.mjs ardia "$PWD/Ardia.app" url "$v-$r" quiet=1 single=1 gap=90 pace=1 loops=7 after=700 tail=12 "env=ARDIA_GPUI_KEY_PRESENT:$k,DYLD_INSERT_LIBRARIES:$PWD/layers.dylib,LAYER_LOG:$O/$v-$r.layers.txt" 2>&1 | tail -2 | while read -r l; do say "$l"; done
    grep -q "$v-$r: right 7/7" "$O/results.txt" || { say "$v-$r wasn't clean, stopping"; exit 1; }
    say "times from the screen: $(grep -h '^SHOWN' "$O/$v-$r.layers.txt" | grep -vc 'glass=0.0') of $(grep -hc '^SHOWN' "$O/$v-$r.layers.txt")"
  done
done
say done
