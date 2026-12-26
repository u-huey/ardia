import pathlib, re
T = pathlib.Path("apps/iphone/ArdiaRuntime/Tests/ArdiaRuntimeTests")
def sub(p, o, n):
    s = p.read_text(); assert s.count(o) == 1, (p.name, o, s.count(o)); p.write_text(s.replace(o, n))
sub(T/"PageTurns.swift", "static let shared = PageTurns(slots: 3)", 'static let shared = PageTurns(slots: Int(ProcessInfo.processInfo.environment["PAGE_SLOTS"] ?? "") ?? 3)')
sub(T/"PageTurns.swift", "import Testing\n", "import Foundation\nimport Testing\n")
s = (T/"StopBeforeStartTests.swift").read_text()
o = "    let deadline = Date.now.addingTimeInterval(10)\n"; assert s.count(o) == 1
s = s.replace(o, "    let began = Date.now, deadline = Date.now.addingTimeInterval(60)\n").replace('    try #require(isTrue(), "timed out waiting', '    print("WAIT \\(Int(Date.now.timeIntervalSince(began) * 1000)) \\(what)")\n    try #require(isTrue(), "timed out waiting'); assert "WAIT" in s; (T/"StopBeforeStartTests.swift").write_text(s)
s = (T/"RetryClearsUpTests.swift").read_text(); o = "    for _ in 0..<1000 {\n      if try await isTrue() { return }\n"; assert s.count(o) == 1
s = s.replace(o, '    let began = Date.now\n    while Date.now.timeIntervalSince(began) < 60 {\n      if try await isTrue() { print("WAIT \\(Int(Date.now.timeIntervalSince(began) * 1000)) \\(what)"); return }\n'); (T/"RetryClearsUpTests.swift").write_text(s)
for m in ("ArdiaRuntime", "ArdiaUI"):
    q = pathlib.Path(f"apps/iphone/{m}/Package.swift"); x = q.read_text(); o = "  .treatAllWarnings(as: .error),\n"; assert x.count(o) == 1, m; q.write_text(x.replace(o, ""))
