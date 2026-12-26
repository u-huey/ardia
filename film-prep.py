p='scripts/agent/film-flow-lib.mjs'; s=open(p).read()
def sub(a,b):
    global s
    assert s.count(a)==1,(a,s.count(a)); s=s.replace(a,b)
sub('  "swipe-history": {\n    name: "swipe-history",','''  "webkit-back": {
    name: "webkit-back",
    description: "Back over a page from another site that is still loading, then Forward",
    route: "ardia://newtab",
    fps: DEFAULT_FPS,
    window: "main",
    fixture: "two-pages",
    seed: {
      sidebarOpen: true,
      settings: { tabLayout: "sidebar", addressBar: "toolbar", engineMode: "webkit", pageEngine: "webkit" },
      env: {},
    },
    actions: [
      { type: "rpc", method: "new_tab", params: { url: "$fixture.url", background: false }, saveAs: "tab", label: "open-first" },
      { type: "wait", ms: 2500, label: "settle-first", capture: "first-page" },
      { type: "rpc", method: "navigate", params: { tab: "$tab.tab", url: "$fixture.second" }, label: "open-second" },
      { type: "wait", ms: 2000, label: "settle-second", capture: "second-page" },
      { type: "rpc", method: "navigate", params: { tab: "$tab.tab", url: "$fixture.slow" }, label: "open-slow-other-site" },
      { type: "wait", ms: 1500, label: "still-loading", capture: "loading" },
      { type: "rpc", method: "input", params: { actions: [{ type: "key", key: "cmd-[" }] }, label: "press-back" },
      { type: "wait", ms: 2000, label: "settle-back", capture: "after-back" },
      { type: "rpc", method: "input", params: { actions: [{ type: "key", key: "cmd-]" }] }, label: "press-forward" },
      { type: "wait", ms: 2000, label: "settle-forward", capture: "after-forward" },
    ],
    keyframes: [
      { label: "second-page", atSec: 4.2 },
      { label: "loading", atSec: 5.8 },
      { label: "after-back", atSec: 7.8 },
      { label: "after-forward", atSec: 9.8 },
    ],
  },
  "swipe-history": {
    name: "swipe-history",''')
sub('const FIXTURES = Object.freeze({ "slow-page": serveSlowPage,','''export async function serveTwoPages() {
  const server = createServer((request, response) => {
    if (request.url === "/slow") return;
    const [title, color] = request.url === "/second" ? ["Second page", "#dbeafe"] : ["First page", "#dcfce7"];
    response.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
    response.end(`<!doctype html><title>${title}</title><body style="font:32px system-ui;margin:64px;background:${color}"><h1>${title}</h1></body>`);
  });
  const served = await listenLocally(server, () => {});
  return { ...served, second: `${served.url}second`, slow: `${served.url.replace("127.0.0.1", "localhost")}slow` };
}

const FIXTURES = Object.freeze({ "two-pages": serveTwoPages, "slow-page": serveSlowPage,''')
open(p,'w').write(s)
s=open(p).read()
sub('{ fixture: { url: served.url } }','{ fixture: { ...served } }')
open(p,'w').write(s)
