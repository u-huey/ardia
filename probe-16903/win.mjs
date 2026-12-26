import { spawn, spawnSync } from "node:child_process";
import { createServer } from "node:http";
import { appendFileSync, mkdirSync, openSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { gpuiSeedSession } from "../scripts/benchmarks/desktop/gpui-driver.mjs";
const [browser, app, name, loops = "6", gap = "90"] = process.argv.slice(2);
const work = resolve("probe-work"), keep = resolve("probe-out"), dir = join(process.env.RUNNER_TEMP ?? work, `r${process.pid}`), folder = dirname(resolve(app));
for (const path of [work, keep, dir]) mkdirSync(path, { recursive: true });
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
const start = "http://127.0.0.1:8123/start0", log = openSync(join(keep, `${name}.app.log`), "w"), env = { ...process.env };
if (browser === "ardia") {
  writeFileSync(join(dir, "session.json"), JSON.stringify(gpuiSeedSession(start, { sendDiagnostics: false })));
  env.ARDIA_DATA_DIR = dir;
}
const own = browser === "ardia" ? ["--no-onboarding"] : [`--user-data-dir=${join(dir, "profile")}`, "--no-first-run", "--no-default-browser-check", "--disable-search-engine-choice-screen", "--start-maximized", start];
const child = spawn(app, [...own, "--mute-audio", "--no-proxy-server", "--disable-background-networking", "--disable-component-update", "--disable-features=MediaRouter"], { env, stdio: ["ignore", log, log] });
const pwsh = (code, timeout = 60_000) => spawnSync("pwsh", ["-NoProfile", "-Command", code], { encoding: "utf8", timeout });
const mine = `Get-Process | Where-Object { $_.Path -and $_.Path.StartsWith('${folder}', 'OrdinalIgnoreCase') }`;
const cpu = () => +pwsh(`(${mine} | Measure-Object -Property CPU -Sum).Sum.ToString([cultureinfo]::InvariantCulture)`).stdout.trim();
const shot = (what) => pwsh(`Add-Type -AssemblyName System.Drawing,System.Windows.Forms; $b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds; $i=New-Object System.Drawing.Bitmap $b.Width,$b.Height; [System.Drawing.Graphics]::FromImage($i).CopyFromScreen(0,0,0,0,$b.Size); $i.Save('${join(keep, `${name}-${what}.png`)}')`);
const typing = (command, args, ms) => new Promise((ok, bad) => {
  const run = { stdout: "", stderr: "" }, p = spawn(command, args), timer = setTimeout(() => p.kill("SIGKILL"), ms);
  for (const name of ["stdout", "stderr"]) p[name].setEncoding("utf8").on("data", (d) => (run[name] += d));
  p.on("error", bad).on("close", () => { clearTimeout(timer); ok(run); });
});
const result = { name, each: [] };
try {
  for (let i = 0; i < 600 && !drawn.size; i++) await sleep(100);
  shot("start");
  if (!drawn.size) throw new Error("the first page didn't load");
  await sleep(6000);
  other.length = 0;
  const before = [cpu(), Date.now()];
  const run = await typing("pwsh", ["-NoProfile", "-Command", `Add-Type -Path '${resolve("probe-16903/wintype.cs")}' -CompilerOptions '/unsafe'; [Typer]::Run('${folder}', '${join(work, `${name}.frames.jsonl`)}', ${loops}, ${gap}, 900)`], 150_000);
  result.each = run.stdout.trim().split(/\r?\n/).filter((line) => line.startsWith("{")).map((line) => JSON.parse(line));
  result.looks = run.stderr.trim().slice(0, 300);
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
spawnSync("taskkill", ["/T", "/F", "/PID", String(child.pid)]);
pwsh(`${mine} | Stop-Process -Force; exit 0`);
await sleep(2000);
appendFileSync(join(work, "loops.jsonl"), JSON.stringify(result) + "\n");
const med = (values) => { const v = values.filter((x) => x != null).sort((a, b) => a - b); return v.length ? v[v.length >> 1] : NaN; };
console.log(`${name}: right ${result.each.filter((e) => e.afterEnter !== null).length}/${loops}, request ${med(result.each.map((e) => e.afterEnter))}, drew itself ${med(result.each.map((e) => e.drawn))}, cpu ${result.cpu} %, ${(result.looks ?? "-").replace(/\s+/g, " ")} | ${result.problem ?? "ok"} | wrong ${JSON.stringify([...new Set(other)].slice(0, 4))}`);
server.closeAllConnections();
process.exit(0);
