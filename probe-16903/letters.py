import collections, json, os, statistics as st, sys
root = sys.argv[1]
def m(v): v = sorted(v); return f"{st.median(v):.0f} [{v[len(v)//10]:.0f}..{v[len(v)*9//10]:.0f}] mean {st.mean(v):.1f}" if v else "-"
sides, rounds = collections.defaultdict(list), collections.defaultdict(list)
small = open(f"{root}/small.jsonl", "w")
for r in map(json.loads, open(f"{root}/loops.jsonl")):
    f = f"{root}/{r['name']}.frames.jsonl"
    if not os.path.exists(f) or r["name"].startswith("try") or "letters" not in (r["each"] or [{}])[0]: continue
    F = [{"t": x["t"], "b": x["b"]} for x in map(json.loads, (l for l in open(f) if '"b"' in l)) if x.get("b")]
    small.write(json.dumps({"name": r["name"], "each": [{k: e[k] for k in ("open", "enter", "letters")} for e in r["each"]], "frames": F}) + "\n")
    keys = [(t, end) for e in r["each"][1:] for t, end in zip(e["letters"][-11:], e["letters"][-10:] + [e["enter"]])]
    hits = collections.Counter(b for t, end in keys for b in {y[0] for x in F if t <= x["t"] < end for y in x["b"]})
    text = [b for b, n in hits.items() if n >= .8 * len(keys)]
    if not text: print(f"ROUND {r['name']}: no text line found, {len(F)} frames, most seen {hits.most_common(3)} of {len(keys)}"); continue
    band = min(text)
    seen = [d for d in (next((x["t"] - t for x in F if t <= x["t"] < end and any(y[0] == band for y in x["b"])), None) for t, end in keys) if d is not None]
    side = r["name"].rsplit("-", 1)[0]; sides[side] += seen; rounds[side].append(round(st.median(seen)))
    print(f"ROUND {r['name']}: line {band}, {len(seen)}/{len(keys)} letters, {m(seen)}")
for side, v in sides.items(): print(f"SIDE {side}: {m(v)}, {len(v)} letters, rounds {rounds[side]}")
