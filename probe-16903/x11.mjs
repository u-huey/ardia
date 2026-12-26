import { spawn, spawnSync } from "node:child_process";
import { createServer } from "node:http";
import { appendFileSync, mkdirSync, openSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";
import { gpuiSeedSession } from "../scripts/benchmarks/desktop/gpui-driver.mjs";
const [browser, app, name, loops = "6", gap = "90"] = process.argv.slice(2);
const work = resolve("probe-work"), keep = resolve("probe-out"), dir = join(homedir(), `.r${process.pid}`), home = join(dir, "home");
for (const path of [work, keep, dir, home]) mkdirSync(path, { recursive: true });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const COLORS = ["#d02020", "#20a030", "#2040d0", "#d0a010"], asked = new Map(), drawn = new Map(), other = [];
const server = createServer((q, r) => {
  const at = Date.now(), u = new URL(q.url, "http://x");
  if (u.pathname === "/seen") { drawn.set(u.searchParams.get("p"), at); return r.writeHead(204).end(); }
  if (u.pathname === "/favicon.ico") return r.writeHead(204).end();
  const key = u.pathname.split("/")[1];
  if (/^[a-z]\d+$/.test(key)) { if (!asked.has(key)) asked.set(key, at); } else other.push(q.url);
  r.writeHead(200, { "content-type": "text/html" }).end(`<!doctype html><title>${key}</title><body style="background:${COLORS[+key.replace(/\D/g, "") % 4]}"><h1>${key}</h1><script>requestAnimationFrame(()=>requestAnimationFrame(()=>fetch("/seen?p=${key}")))</script>`);
});
await new Promise((ok) => server.listen(8123, "127.0.0.1", ok));
const start = "http://127.0.0.1:8123/start0", log = openSync(join(keep, `${name}.app.log`), "w");
const env = { ...process.env, HOME: home, XDG_CONFIG_HOME: join(home, ".config"), XDG_DATA_HOME: join(home, ".local/share"), XDG_CACHE_HOME: join(home, ".cache"), XDG_SESSION_TYPE: "x11" };
delete env.WAYLAND_DISPLAY;
if (browser === "ardia") {
  writeFileSync(join(dir, "session.json"), JSON.stringify(gpuiSeedSession(start, { sendDiagnostics: false })));
  env.ARDIA_DATA_DIR = dir;
}
const own = browser === "ardia" ? ["--no-onboarding"] : [`--user-data-dir=${join(dir, "profile")}`, "--no-first-run", "--no-default-browser-check", "--disable-search-engine-choice-screen", "--start-maximized", start];
const child = spawn(app, [...own, "--ozone-platform=x11", "--password-store=basic", "--mute-audio", "--no-proxy-server", "--disable-background-networking", "--disable-component-update", "--disable-features=MediaRouter", "--no-sandbox"], { env, detached: true, stdio: ["ignore", log, log] });
const shot = (what) => spawnSync("import", ["-window", "root", join(keep, `${name}-${what}.png`)], { timeout: 10_000 });
const cpu = () => +spawnSync("bash", ["-c", `ps -o cputimes= -g ${child.pid} | paste -sd+ | bc`], { encoding: "utf8" }).stdout.trim();
const typing = (command, args, ms) => new Promise((ok, bad) => {
  const run = { stdout: "", stderr: "" }, p = spawn(command, args), timer = setTimeout(() => p.kill("SIGKILL"), ms);
  for (const name of ["stdout", "stderr"]) p[name].setEncoding("utf8").on("data", (d) => (run[name] += d));
  p.on("error", bad).on("close", () => { clearTimeout(timer); ok(run); });
});
const result = { name, each: [] };
try {
  for (let i = 0; i < 400 && !drawn.size; i++) await sleep(100);
  shot("start");
  if (!drawn.size) throw new Error("the first page didn't load");
  await sleep(6000);
  other.length = 0;
  const before = [cpu(), Date.now()];
  const run = await typing(join(work, "x11type"), [join(work, `${name}.frames.jsonl`), loops, gap, "900"], 120_000);
  result.each = run.stdout.trim().split("\n").filter(Boolean).map((line) => JSON.parse(line));
  result.looks = run.stderr.trim();
  result.cpu = +(100 * (cpu() - before[0]) / ((Date.now() - before[1]) / 1000)).toFixed(1);
  shot("end");
  await sleep(1000);
  for (const e of result.each) {
    e.afterEnter = asked.has(e.id) ? +(asked.get(e.id) - e.enter).toFixed(1) : null;
    e.drawn = drawn.has(e.id) ? +(drawn.get(e.id) - e.enter).toFixed(1) : null;
  }
} catch (e) {
  result.problem = String(e.message ?? e).slice(0, 300);
}
for (const signal of ["SIGTERM", "SIGKILL"]) {
  try { process.kill(-child.pid, signal); } catch {}
  await sleep(2000);
}
appendFileSync(join(work, "loops.jsonl"), JSON.stringify(result) + "\n");
const med = (values) => { const v = values.filter((x) => x != null).sort((a, b) => a - b); return v.length ? v[v.length >> 1] : NaN; };
console.log(`${name}: right ${result.each.filter((e) => e.afterEnter !== null).length}/${loops}, request ${med(result.each.map((e) => e.afterEnter))}, drew itself ${med(result.each.map((e) => e.drawn))}, cpu ${result.cpu} %, ${result.looks ?? "-"} | ${result.problem ?? "ok"} | wrong ${JSON.stringify([...new Set(other)].slice(0, 4))}`);
server.closeAllConnections();
process.exit(0);
