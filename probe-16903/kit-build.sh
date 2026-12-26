#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
K="$PWD/kit"; mkdir -p "$K/probe-out" "$K/scripts" builds apps
T="$(find "$AGENT_DOWNLOADS" -name artifact.tgz | head -1)"; tar xzf "$T" -C builds; tar xzf "$(find builds -name main.app.tar.gz | head -1)" -C apps
node --input-type=module -e 'const { prepareApp, INJECTION_ENTITLEMENTS } = await import(process.cwd() + "/scripts/lib/app-copy.mjs"); prepareApp(process.argv[1], process.argv[2], { entitlements: INJECTION_ENTITLEMENTS, adhoc: true });' "$PWD/apps/Ardia.app" "$PWD/ready" > prepare.log 2>&1
codesign --verify ready/Ardia.app; mv ready/Ardia.app "$K/"
python3 - <<'Q'
t = open("scripts/benchmarks/desktop/acperf.swift").read()
a = '    printJSON(["spec": spec, "at": (first * 10).rounded() / 10])\n    fflush(stdout)\n'
assert t.count(a) == 1
t = t.replace(a, a + '    if gap > 0, !spec.hasPrefix("text:") { usleep(UInt32(gap * 1000)) }\n')
b = '  func press(_ code: UInt16, _ flags: CGEventFlags, _ chars: String?) -> Double {\n'
assert t.count(b) == 1
t = t.replace(b, b + '''    RunLoop.current.run(until: Date().addingTimeInterval(0.001))
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    let top = windows.first { ($0[kCGWindowLayer as String] as? Int) == 0 }?[kCGWindowOwnerPID as String] as? pid_t
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    guard top == pid, front == pid else { FileHandle.standardError.write("not in front: window \\(top ?? 0), app \\(front ?? 0), wanted \\(pid)\\n".data(using: .utf8)!); exit(75) }
''')
if "import AppKit" not in t: t = "import AppKit\n" + t
open("acperf-kit.swift", "w").write(t)
Q
swiftc -O -o "$K/probe-out/acperf" acperf-kit.swift
clang -fobjc-arc -dynamiclib -framework AppKit -framework QuartzCore -framework Metal -framework IOSurface -o "$K/layers.dylib" probe-16903/keys.m
cp -R scripts/benchmarks scripts/lib "$K/scripts/"; cp package.json "$K/" ; cp -R probe-16903 "$K/"; cp probe-16903/kit-run.sh "$K/run.sh"
mkdir -p probe-out; tar czf probe-out/kit.tgz -C "$K" .; du -m probe-out/kit.tgz | cut -f1
cd "$K"; ROUNDS=1 bash run.sh; cp -R probe-out ../probe-out/tried; rm -f ../probe-out/tried/acperf
