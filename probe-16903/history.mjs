export function bigSeed(count) {
  const now = Date.now(), entries = [];
  for (let k = 0; k < count; k++) { const last = now - 60_000 * (k + 5); entries.push({ url: `https://site${k % 400}.example.com/page/${k}/${(k * 7919) % 10007}`, title: `Page ${k} about topic ${(k * 31) % 977} and more words`, favicon: null, visits: 1 + (k % 9), lastVisit: last, visitTimes: [last] }); }
  return { version: 2, history: { default: entries } };
}
