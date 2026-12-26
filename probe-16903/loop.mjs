import { spawn, spawnSync, execFileSync } from "node:child_process";
import { createServer } from "node:http";
import { appendFileSync, existsSync, mkdirSync, readdirSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";
import { GpuiControl, gpuiSeedSession, readyForGpui } from "../scripts/benchmarks/desktop/gpui-driver.mjs";
import { bigSeed } from "./history.mjs";
const [browser, app, mode, name] = process.argv.slice(2);
const opt = Object.fromEntries(process.argv.slice(6).map((x) => x.split("=")));
const loops = +(opt.loops ?? 25), gap = +(opt.gap ?? 5), rest = +(opt.rest ?? 0), rows = +(opt.history ?? 0), pace = +(opt.pace ?? 0), trace = opt.trace === "1", take = opt.sample === "1", wait = +(opt.wait ?? 0), watch = opt.watch === "1", COLORS = ["#d02020", "#20a030", "#2040d0", "#d0a010"];
const out = resolve("probe-out"), acperf = join(out, "acperf"), sleep = (ms) => new Promise((r) => setTimeout(r, ms)), now = () => Date.now() + (performance.now() % 1);
const dir = join(homedir(), `.r${process.pid}`); mkdirSync(dir, { recursive: true }); mkdirSync(out, { recursive: true });
const asked = new Map(), drawn = new Map(), other = [];
const server = createServer((q, r) => {
  const at = Date.now(), u = new URL(q.url, "http://x");
  if (u.pathname === "/seen") { drawn.set(u.searchParams.get("p"), at); return r.writeHead(204).end(); }
  if (u.pathname === "/favicon.ico") return r.writeHead(204).end();
  const key = u.pathname.split("/")[1] + (u.searchParams.has("q") ? u.searchParams.get("q") : "");
  if (/^[a-z]\d+$/.test(key)) { if (!asked.has(key)) asked.set(key, at); } else other.push([at, q.url]);
  const n = +key.replace(/\D/g, ""), answer = () => r.writeHead(200, { "content-type": "text/html" }).end(`<!doctype html><title>${key}</title><body style="background:${COLORS[n % 4]}"><h1>${key}</h1><script>requestAnimationFrame(()=>requestAnimationFrame(()=>fetch("/seen?p=${key}")))</script>`);
  setTimeout(answer, key === "start0" ? 0 : wait);
});
await new Promise((ok) => server.listen(8123, "127.0.0.1", ok));
const start = "http://127.0.0.1:8123/start0";
let ctl = null;
if (browser === "ardia") {
  const settings = { sendDiagnostics: false, ...(mode === "query" ? { searchEngine: "probe", customSearchEngines: [{ id: "probe", name: "Probe", keyword: "probe", url: "http://127.0.0.1:8123/?q=%s" }] } : {}), ...JSON.parse(opt.settings ?? "{}") };
  const seeded = gpuiSeedSession(start, settings), first = seeded.tabs[0];
  for (let k = 0; k < +(opt.tabs ?? 0); k++) { const t = { ...first, id: `t-old${k}`, url: `https://old${k}.example.com/page`, title: `Old tab ${k}`, createdAt: 1, lastActiveAt: 1 }; seeded.tabs.push(t); seeded.windows[0].tabIds.push(t.id); }
  writeFileSync(join(dir, "session.json"), JSON.stringify(seeded));
  if (rows) writeFileSync(join(dir, "history.json"), JSON.stringify(bigSeed(rows)));
  readyForGpui(dir);
  const env = { ARDIA_DATA_DIR: dir, ARDIA_TEST_INPUT: "1", ...(trace ? { ARDIA_PROFILE: "trace" } : {}), ...Object.fromEntries((opt.env ?? "").split(",").filter(Boolean).map((x) => [x.slice(0, x.indexOf(":")), x.slice(x.indexOf(":") + 1)])) };
  execFileSync("open", ["-n", "--stdout", join(out, `${name}.app.log`), "--stderr", join(out, `${name}.app.log`), ...Object.entries(env).flatMap(([k, v]) => ["--env", `${k}=${v}`]), app, "--args", "--no-onboarding", "--disable-features=MediaRouter", "--mute-audio", "--use-mock-keychain", "--password-store=basic"]);
} else spawn(join(app, "Contents/MacOS", "Google Chrome"), [`--user-data-dir=${dir}`, "--no-first-run", "--no-default-browser-check", "--use-mock-keychain", "--password-store=basic", "--disable-search-engine-choice-screen", start], { detached: true, stdio: "ignore" }).unref();
const exe = join(app, "Contents/MacOS");
const main = () => +(spawnSync("pgrep", ["-f", `^${exe}/[^ ]+( |$)`], { encoding: "utf8" }).stdout.split("\n").filter(Boolean)[0] ?? 0);
const until = async (test, ms) => { for (const end = Date.now() + ms; Date.now() < end; await sleep(2)) if (test()) return true; return !!test(); };
const result = { browser, mode, name, loops, gap, rest, rows, load: spawnSync("sysctl", ["-n", "vm.loadavg"], { encoding: "utf8" }).stdout.trim(), each: [] };
let pid = 0;
try {
  if (!await until(() => drawn.has("start0") || drawn.size, 40_000)) { if (!opt.quiet) spawnSync("screencapture", ["-x", join(out, `${name}-start.png`)]); throw new Error("the first page didn't load"); }
  if (browser === "ardia") ctl = await GpuiControl.open(dir, { timeoutMs: 1500 }).catch((e) => { result.control = e.message.slice(0, 200); return null; });
  pid = main(); if (!pid) throw new Error("no main process");
  await sleep(8000);
  result.front = spawnSync("bash", ["-c", "lsappinfo info -only pid $(lsappinfo front)"], { encoding: "utf8" }).stdout.trim() + ` own ${pid}`;
  result.canpost = spawnSync(acperf, ["canpost"], { encoding: "utf8" }).stdout.trim();
  let screen = null; const frames = [];
  if (watch) { let rest = ""; const shots = join(out, `${name}-shots`); if (opt.shots) mkdirSync(shots, { recursive: true }); screen = spawn(join(out, "screen"), opt.shots ? [shots] : []); screen.stdout.on("data", (d) => { rest += d; const lines = rest.split("\n"); rest = lines.pop(); for (const l of lines) frames.push(l); }); await until(() => frames.length, 8000); }
  const post = (...specs) => new Promise((ok) => { let text = ""; const p = spawn(acperf, ["postkeys", String(pid), String(gap), ...specs]); p.stdout.on("data", (d) => (text += d)); setTimeout(() => p.kill("SIGKILL"), 8000).unref(); p.on("close", () => ok(text.trim().split("\n").map((l) => JSON.parse(l)))); });
  if (take) spawn("sample", [String(pid), "8", "1", "-mayDie", "-file", join(out, `${name}.sample.txt`)], { stdio: "ignore" });
  const cpu = () => spawnSync("ps", ["-o", "time=", "-p", String(pid)], { encoding: "utf8" }).stdout.trim().split(":").reduce((sum, part) => sum * 60 + +part, 0);
  const server_ = () => spawnSync("bash", ["-c", "ps -o time= -p $(pgrep -x WindowServer)"], { encoding: "utf8" }).stdout.trim().split(":").reduce((sum, part) => sum * 60 + +part, 0);
  const before = [cpu(), now(), server_()];
  other.length = 0;
  const word = (k) => `${"abcdefgh"[k % 8]}${100 + k}`;
  const shot = (what) => opt.quiet || spawnSync("screencapture", ["-x", join(out, `${name}-${what}.png`)]);
  shot("before"); let missed = 0;
  for (let k = 0; k < loops; k++) {
    if (missed >= 3) throw new Error("three loops in a row reached nothing");
    const id = word(k), tail = opt.tail ? "/" + Array.from({ length: +opt.tail }, (_, i) => "wmkgxvqzh"[(i * 5 + k * 7) % 9]).join("") : "", text = mode === "query" ? id : `127.0.0.1:8123/${id}${tail}`;
    const keys = watch || opt.single ? await post("cmd+t", ...[...text].map((x) => `text:${x}`), "return") : await post("cmd+t", `text:${text}`, "return"), open = keys[0].at, sent = keys.length, enter = keys.at(-1).at;
    if (sent !== (watch || opt.single ? text.length + 2 : 3)) throw new Error(`only ${sent} keys were sent`);
    result.each.push({ id, open, enter, letters: watch || opt.single ? keys.slice(1, -1).map((x) => x.at) : undefined, typing: +(enter - open).toFixed(1) });
    if (pace) { await sleep(Math.max(0, open + pace - now())); if (opt.after) await sleep(Math.max(0, enter + +opt.after - now())); if (k === 4 && !asked.size) throw new Error("nothing arrived in five loops"); continue; }
    if (await until(() => asked.has(id), 3000)) missed = 0; else { missed++; shot(`miss${missed}`); }
    if (rest) { await until(() => drawn.has(id), 3000); await sleep(rest); }
  }
  result.screen = +(100 * (server_() - before[2]) / ((now() - before[1]) / 1000)).toFixed(1);
  result.cpu = +(100 * (cpu() - before[0]) / ((now() - before[1]) / 1000)).toFixed(1);
  await sleep(4000);
  for (const r of result.each) {
    const at = asked.get(r.id); Object.assign(r, { total: at ? +(at - r.open).toFixed(1) : null, afterEnter: at ? +(at - r.enter).toFixed(1) : null, wrong: [] });
    if (drawn.has(r.id)) r.drawn = drawn.get(r.id) - at;
  }
  if (screen) { screen.kill("SIGKILL"); writeFileSync(join(out, `${name}.frames.jsonl`), frames.join("\n")); result.frames = frames.length; }
  result.wrong = other.map(([, u]) => u);
  if (ctl) { const w = (await ctl.must("windows")).flatMap((x) => x.tabs); result.tabs = w.length; result.urls = w.slice(-4).map((t) => t.url); }
} catch (e) { result.problem = String(e.stack ?? e).slice(0, 400); }
if (ctl) await ctl.call("quit", {}, 4000).catch(() => {}); else if (pid) spawnSync(acperf, ["quit", String(pid)]);
for (const end = Date.now() + 12_000; main() && Date.now() < end; ) await sleep(200);
if (pid && main() === pid) process.kill(pid, "SIGTERM");
await sleep(1200);
if (trace) for (const f of readdirSync(dir).filter((x) => /^profile-.*json$/.test(x))) execFileSync("cp", [join(dir, f), join(out, `${name}.trace.json`)]);
server.close(); server.closeAllConnections(); setTimeout(() => process.exit(0), 3000).unref();
appendFileSync(join(out, "loops.jsonl"), JSON.stringify(result) + "\n");
const ok = result.each.filter((r) => r.total !== null), med = (xs) => xs.length ? [...xs].sort((a, b) => a - b)[xs.length >> 1] : NaN, p90 = (xs) => xs.length ? [...xs].sort((a, b) => a - b)[Math.min(xs.length - 1, Math.floor(xs.length * 0.9))] : NaN;
console.log(`${name}: right ${ok.length}/${result.each.length}, Cmd+T to request median ${med(ok.map((r) => r.total)).toFixed(0)} p90 ${p90(ok.map((r) => r.total)).toFixed(0)}, after Enter median ${med(ok.map((r) => r.afterEnter)).toFixed(0)} p90 ${p90(ok.map((r) => r.afterEnter)).toFixed(0)}, frames ${result.frames ?? "-"} ${watch ? "" : ""}, keys took ${med(result.each.map((r) => r.typing)).toFixed(0)}, drawn ${med(ok.filter((r) => r.drawn).map((r) => r.drawn)).toFixed(0)} | tabs ${result.tabs ?? "-"} | ${result.front} ${result.canpost} | ${(result.problem ?? "ok").replace(/\s+/g, " ")} | cpu ${result.cpu} % windowserver ${result.screen} % | control ${result.control ?? "ok"} | wrong ${JSON.stringify((result.wrong ?? []).slice(0, 6))}`);
