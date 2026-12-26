#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
KEEP="$PWD/probe-out" WORK="$PWD/probe-work"
mkdir -p "$KEEP" "$WORK/ardia"
say() { echo "RESULT $(date +%T) $*" | tee -a "$KEEP/results.txt"; }
N=Ardia-0.2.53-windows-x64-setup.exe U=https://github.com/ardia-browser/ardia/releases/download/v0.2.53
curl -sfL -m 400 -o "$WORK/$N" "$U/$N" && curl -sfL -m 60 -o "$WORK/$N.sha256" "$U/$N.sha256" && [ "$(sha256sum < "$WORK/$N" | cut -c1-64)" = "$(grep -oiE '[0-9a-f]{64}' "$WORK/$N.sha256" | tr 'A-F' 'a-f')" ] || { say "wrong or missing installer: $(ls -l "$WORK" | tail -3 | tr '\n' ' ')"; exit 1; }
MSYS_NO_PATHCONV=1 "$WORK/$N" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CURRENTUSER /NOICONS /PORTABLE=1 "/DIR=$(cygpath -w "$WORK/ardia")"
A="$(find "$WORK/ardia" -iname 'ardia.exe' | head -1)"
C="$(find "/c/Program Files/Google/Chrome/Application" "/c/Program Files (x86)/Google/Chrome/Application" -maxdepth 1 -iname chrome.exe 2>/dev/null | head -1)"
[ -n "$A" ] && [ -n "$C" ] || { say "missing app: ardia '$A' chrome '$C' $(ls "$WORK/ardia" | head -8 | tr '\n' ' ')"; exit 1; }
A="$(cygpath -w "$A")" C="$(cygpath -w "$C")"
pwsh -NoProfile -Command "Set-DisplayResolution -Width 1280 -Height 800 -Force" > "$KEEP/resolution.log" 2>&1
say "$(pwsh -NoProfile -Command "(Get-CimInstance Win32_OperatingSystem).Caption + ', ' + (Get-CimInstance Win32_Processor)[0].Name + ', ' + [Environment]::ProcessorCount + ' cores, ' + ((Get-CimInstance Win32_VideoController).Name -join '/') + ', Chrome ' + (Get-Item '$C').VersionInfo.ProductVersion" | tr -d '\r'), Ardia 0.2.53"
loop() { timeout 260 node probe-16903/win.mjs "$@" 2>&1 | grep -E "right|Error" | head -4 | cut -c1-300 | while read -r l; do say "$l"; done; }
loop ardia "$A" try-ardia 2
loop chrome "$C" try-chrome 2
tail -4 "$KEEP/try-ardia.app.log" | cut -c1-200 | while read -r l; do say "LOG $l"; done
[ "${1:-}" = try ] && { say done; exit 0; }
grep -q "try-ardia: right 2/2" "$KEEP/results.txt" && grep -q "try-chrome: right 2/2" "$KEEP/results.txt" || { say "a first try failed, stopping"; exit 1; }
for r in 1 2 3 4; do
  if [ $((r % 2)) = 1 ]; then loop ardia "$A" "ardia-$r"; loop chrome "$C" "chrome-$r"; else loop chrome "$C" "chrome-$r"; loop ardia "$A" "ardia-$r"; fi
done
python -I probe-16903/letters.py "$WORK" 2>&1 | tr -d '\r' | while read -r l; do say "$l"; done
cp "$WORK/loops.jsonl" "$KEEP/"
gzip -c "$WORK/small.jsonl" > "$KEEP/small.jsonl.gz"
say done
