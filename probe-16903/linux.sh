#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
KEEP="$PWD/probe-out" WORK="$PWD/probe-work"
mkdir -p "$KEEP" "$WORK/apps"
say() { echo "RESULT $(date +%T) $*" | tee -a "$KEEP/results.txt"; }
sudo apt-get update -qq > "$KEEP/apt.log" 2>&1
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq xvfb openbox gcc libx11-dev libxext-dev libxtst-dev mesa-vulkan-drivers libgl1-mesa-dri imagemagick bc curl xz-utils libgtk-3-0t64 libnss3 libasound2t64 libgbm1 libxss1 >> "$KEEP/apt.log" 2>&1 || say "apt: $(tail -2 "$KEEP/apt.log" | tr '\n' ' ')"
if ! command -v google-chrome > /dev/null; then
  curl -sfL -m 200 -o "$WORK/chrome.deb" https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb && sudo apt-get install -y -qq "$WORK/chrome.deb" >> "$KEEP/apt.log" 2>&1
fi
gcc -O2 -o "$WORK/x11type" probe-16903/x11type.c -lX11 -lXext -lXtst -lpthread 2> "$KEEP/gcc.log" || { say "typer didn't build $(head -3 "$KEEP/gcc.log")"; exit 1; }
N=Ardia-0.2.53-linux-x64.tar.xz U=https://github.com/ardia-browser/ardia/releases/download/v0.2.53
curl -sfL -m 400 -o "$WORK/$N" "$U/$N" && curl -sfL -m 60 -o "$WORK/$N.sha256" "$U/$N.sha256" && [ "$(sha256sum "$WORK/$N" | cut -d' ' -f1)" = "$(grep -oE '[0-9a-f]{64}' "$WORK/$N.sha256")" ] || { say "wrong or missing package"; exit 1; }
tar -xJf "$WORK/$N" -C "$WORK/apps"
A="$(find "$WORK/apps" -path '*/bin/ardia' | head -1)" C="$(command -v google-chrome)"
[ -x "$A" ] || { say "no launcher"; exit 1; }
Xvfb :77 -screen 0 1280x800x24 -nolisten tcp > "$KEEP/xvfb.log" 2>&1 &
sleep 2
export DISPLAY=:77
openbox > "$KEEP/openbox.log" 2>&1 &
sleep 1
say "$(. /etc/os-release; echo "$PRETTY_NAME") $(nproc) cores$(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2), $(google-chrome --version 2>/dev/null), Ardia 0.2.53, X11 without a real screen or graphics card"
loop() { timeout 200 node probe-16903/x11.mjs "$@" 2>&1 | grep -E "right|Error" | head -4 | cut -c1-300 | while read -r l; do say "$l"; done; }
loop ardia "$A" try-ardia 2
loop chrome "$C" try-chrome 2
tail -4 "$KEEP/try-ardia.app.log" | cut -c1-200 | while read -r l; do say "LOG $l"; done
[ "${1:-}" = try ] && { say done; exit 0; }
grep -q "try-ardia: right 2/2" "$KEEP/results.txt" && grep -q "try-chrome: right 2/2" "$KEEP/results.txt" || { say "a first try failed, stopping"; exit 1; }
for r in 1 2 3 4; do
  if [ $((r % 2)) = 1 ]; then loop ardia "$A" "ardia-$r"; loop chrome "$C" "chrome-$r"; else loop chrome "$C" "chrome-$r"; loop ardia "$A" "ardia-$r"; fi
done
python3 -I probe-16903/letters.py "$WORK" 2>&1 | while read -r l; do say "$l"; done
cp "$WORK/loops.jsonl" "$KEEP/"
gzip -c "$WORK/small.jsonl" > "$KEEP/small.jsonl.gz"
say done
