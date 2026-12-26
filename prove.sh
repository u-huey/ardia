#!/usr/bin/env bash
set -uo pipefail
F="crates/ardia-app/tests/macos_harnesses/webkit_native.rs $(printf 'crates/ardia-webkit/src/page/%s ' first_load.rs history_step.rs history_step/tests.rs stopped_load.rs stopped_load/tests.rs macos/delegate.rs macos/gate.rs macos/mod.rs macos/navigation.rs)"
mkdir -p target/fmt; rustfmt --edition 2024 $F; echo "PROOF rustfmt=$?"; git diff -- $F > target/fmt/fmt.patch; echo "PROOF fmt lines $(wc -l < target/fmt/fmt.patch)"; git checkout -q -- $F
node --test scripts/gpui-invariants.test.mjs 2>&1 | grep -E '^✖|ℹ (pass|fail)|^    [+-] | exceeds ' | cut -c1-240 | head -30 | sed 's/^/PROOF node /'
W=crates/ardia-webkit/src/page
off() { python3 - "$@" <<'P'
import sys
p, a, b = sys.argv[1:]; s = open(p).read(); assert s.count(a) == 1, a; open(p, "w").write(s.replace(a, b))
P
}
native() { cargo test --locked -p ardia-app --test macos_harnesses -- webkit_native --only=$2 > native.txt 2>&1; code=$?; grep -aE '^error|history|running load|passed, ' native.txt | head -${3:-24} | sed 's/^/PROOF /'; echo "PROOF $1 native=$code"; }
cargo test --locked -p ardia-webkit --lib -- first_load stopped_load history_step > unit.txt 2>&1; echo "PROOF unit=$?"; grep -E 'test result|FAILED|panicked|^error' -A4 unit.txt | sed 's/^/PROOF /' | head -30
native with-fix a_history_step
native with-fix-early-stop an_early_stop
cp $W/macos/navigation.rs navigation.keep
off $W/macos/navigation.rs '!load_dropped(web) && !list_lags(web)' '!load_dropped(web) && (true || !list_lags(web))'; native without-address a_history_step
cp navigation.keep $W/macos/navigation.rs; cp $W/macos/gate.rs gate.keep
off $W/macos/gate.rs 'if target.is_some() && delegate.ivars().stopped_load.get().unshown() {' 'if false && target.is_some() && delegate.ivars().stopped_load.get().unshown() {'; native without-stop a_history_step
cp gate.keep $W/macos/gate.rs; off $W/macos/gate.rs 'if missed && !delegate' 'if false && missed && !delegate'; native without-repair a_history_step
off $W/macos/gate.rs 'if target.is_some() && delegate.ivars().stopped_load.get().unshown() {' 'if false && target.is_some() && delegate.ivars().stopped_load.get().unshown() {'; native without-either a_history_step
