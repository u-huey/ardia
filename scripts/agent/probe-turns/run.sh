set -uo pipefail
export DEVELOPER_DIR=/Applications/Xcode_27.1.app/Contents/Developer ARDIA_MOBILE_SIM_ONLY=1 ARDIA_MOBILE_PROFILE=mobile-ci CARGO_PROFILE_DEV_DEBUG=0
python3 scripts/agent/probe-turns/patch.py > /dev/null || exit 1
rustup target add aarch64-apple-ios-sim >/dev/null 2>&1
scripts/mobile/build-core.sh --force --sim-only --profile mobile-ci > "$RUNNER_TEMP/core.log" 2>&1 || { tail -40 "$RUNNER_TEMP/core.log"; exit 1; }
echo "core built"
device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; print(next(x["udid"] for k in sorted(d,reverse=True) if "iOS" in k for x in d[k] if "iPhone" in x["name"]))'); echo "device $device"
cd apps/iphone/ArdiaRuntime
build() { xcodebuild build-for-testing -scheme ArdiaRuntime -destination "id=$device" -derivedDataPath "$RUNNER_TEMP/rt" COMPILER_INDEX_STORE_ENABLE=NO -quiet > "$RUNNER_TEMP/build.log" 2>&1 || { grep -E "error:" "$RUNNER_TEMP/build.log" | sort -u | head; exit 1; }; }
cold() { xcrun simctl shutdown "$device" > /dev/null 2>&1; xcrun simctl erase "$device"; xcrun simctl boot "$device"; xcrun simctl bootstatus "$device" -b > /dev/null; }
build
for i in $(seq 1 $(( $(sysctl -n hw.ncpu) / 2 ))); do yes > /dev/null & done
for n in 1 2 3 4; do for slots in 99 1 2 3; do cold; began=$(date +%s); TEST_RUNNER_PAGE_SLOTS=$slots xcodebuild test-without-building -scheme ArdiaRuntime -destination "id=$device" -derivedDataPath "$RUNNER_TEMP/rt" > "$RUNNER_TEMP/t.log" 2>&1; code=$?
echo "== slots $slots run $n exit $code wall $(( $(date +%s) - began )) s $(grep -oE "tests in [0-9]+ suites (passed|failed) after [0-9.]+ seconds" "$RUNNER_TEMP/t.log" | head -1) longest waits $(grep -oE "^WAIT [0-9]+" "$RUNNER_TEMP/t.log" | awk '{print $2}' | sort -rn | head -4 | tr '\n' ' ') $(uptime | sed 's/.*averages*/load/')"
grep -E "✘ Test .* failed after|timed out waiting" "$RUNNER_TEMP/t.log" | sort -u | cut -c1-190; done; done
jobs -p | xargs kill > /dev/null 2>&1
