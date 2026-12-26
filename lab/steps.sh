set -uo pipefail
out=$PWD/target/film; mkdir -p "$out"; T=crates/ardia-ui/src/tests
cp lab/probe.rs $T/popup_probe.rs; sed -i 's/^mod command_routes;/mod command_routes;\nmod popup_probe;/' $T/mod.rs; grep -c popup_probe $T/mod.rs
cargo test --locked -p ardia-ui --lib popup_probe -- --nocapture > "$out/probe.txt" 2>&1; echo "cases probe $? $(grep '^test result' "$out/probe.txt" | head -1)"
grep -E "^error" -A9 "$out/probe.txt" | head -70 | cut -c1-260 | sed 's/^/cases /'; grep -E "panicked" -A2 "$out/probe.txt" | head -20 | cut -c1-260 | sed 's/^/cases /'
grep -oE "PROBE .*" "$out/probe.txt" | sort -u | sed 's/^/probe /'
exit 0
