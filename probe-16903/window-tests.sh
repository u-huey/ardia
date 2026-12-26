#!/bin/bash
cd "$(dirname "$0")/.."
command -v ffmpeg > /dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install -q ffmpeg > /dev/null 2>&1
command -v ffmpeg > /dev/null || echo "RESULT no ffmpeg"
cargo test --locked -p gpui_platform --test attached_macos --no-run > build.txt 2>&1 || { echo "RESULT build failed $(grep -aE '^error' build.txt | head -3 | tr '\n' ' ')"; exit 1; }
names=$(python3 - <<'Q'
import re
s = open("third_party/gpui/gpui_platform/tests/attached_macos.rs").read()
out = []
for n in ("OWN_THREAD_CHECKS", "FIRST_CHECKS", "LATER_CHECKS"):
    body = re.search(r"const " + n + r": &\[Check\] = checks!\[(.*?)\n    \];", s, re.S).group(1)
    out += re.findall(r"^        (\w+)(?:,| =)", body, re.M)
print("\n".join(dict.fromkeys(out)))
Q
)
echo "RESULT $(echo "$names" | wc -l | tr -d ' ') checks"
one() { perl -e 'alarm shift; exec @ARGV' 240 cargo test --locked -p gpui_platform --test attached_macos -- --only=$2 > "$1-$2.txt" 2>&1 && return 0; echo "RESULT $1 FAILED $2 $(grep -aE -A3 'panicked' "$1-$2.txt" | head -6 | tr '\n' ' ' | cut -c1-330)"; }
for n in $names; do ARDIA_GPUI_STEADY=stay ARDIA_GPUI_KEY_PRESENT=0 one before "$n"; ARDIA_GPUI_STEADY=leave ARDIA_GPUI_KEY_PRESENT=1 one after "$n"; done
for v in "stay 0 before" "leave 1 after"; do set -- $v; ARDIA_GPUI_STEADY=$1 ARDIA_GPUI_KEY_PRESENT=$2 cargo test --locked -p gpui_macos --lib > unit.txt 2>&1; echo "RESULT unit $3 $(grep -aE 'test result|FAILED' unit.txt | head -6 | tr '\n' ' ' | cut -c1-400)"; done
echo "RESULT done"
