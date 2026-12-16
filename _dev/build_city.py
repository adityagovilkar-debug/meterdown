"""Turn the map data in cache/ into the files the game loads:

    data/roads.bin    the road network as plain arrays
    data/city.json    names, signals, places, landmarks, runs, metro lines
    data/squares.bin  the index of data/squares/X_Y.bin: painted ground, buildings, trees and street life, one entry
                      per 100 m square, one file per 800 m block
    data/map.bin      the city map: an overview picture and detailed tiles

This file works out the roads and sorts everything into square-kilometre tiles; tiles.py builds the tiles,
many at once. places.py holds what was chosen by hand: neighbourhoods, landmarks, runs, signboards.

Needs Python with shapely, numpy and pillow. 10 game pixels = 1 metre, y points south.
Run:  python build_city.py WORK_FOLDER      (about five minutes; WORK_FOLDER is for temporary files)
      python build_city.py WORK_FOLDER 73.85,18.52,73.86,18.53     only the tiles in this box, for a quick look
"""
import collections, heapq, io, json, math, multiprocessing, os, pickle, random, struct, sys, time
import numpy as np
import shapely
from shapely.geometry import LineString, Point, Polygon, box
from shapely.ops import unary_union
from shapely.strtree import STRtree
from PIL import Image, ImageDraw
import places, stops, terrain, tiles
from tiles import CH, FLOOR, MARGIN, PX, TILE, lines, polys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "data")
LAT_TOP, LAT_BOT, LON_L, LON_R = 18.6150, 18.4780, 73.6750, 73.9750
KX = 111320.0 * math.cos(math.radians((LAT_TOP + LAT_BOT) / 2)) * PX
KY = 110650.0 * PX
W, H = (LON_R - LON_L) * KX, (LAT_TOP - LAT_BOT) * KY
BOUNDS = box(0, 0, W, H)
t0 = time.time()


def log(*a):
    print(f"[{time.time() - t0:6.1f}s]", *a, flush=True)


def xy(lat, lon):
    return ((lon - LON_L) * KX, (LAT_TOP - lat) * KY)


def load(name):
    with open(os.path.join(HERE, "cache", name), encoding="utf8") as f:
        return json.load(f)


def el_polys(e):
    """Polygon(s) of an OpenStreetMap way or multipolygon."""
    if "geom" in e:
        g = e["geom"]
        if len(g) < 4 or g[0] != g[-1]:
            return []
        p = Polygon([xy(*q) for q in g])
        return polys(p if p.is_valid else p.buffer(0))
    rings = {"outer": [], "inner": []}
    for role, g in e["parts"]:
        if len(g) >= 2:
            rings["inner" if role == "inner" else "outer"].append(LineString([xy(*q) for q in g]))
    out = []
    for role in ("outer", "inner"):
        out.append(unary_union(list(shapely.polygonize([unary_union(rings[role])]).geoms)) if rings[role] else None)
    if out[0] is None or out[0].is_empty:
        return []
    return polys(out[0].difference(out[1]) if out[1] is not None else out[0])


CLASS = {"motorway": 0, "trunk": 0, "primary": 1, "secondary": 2, "tertiary": 3, "residential": 4, "unclassified": 4,
         "living_street": 5, "service": 6}
WIDTH_OW = [10.5, 9.5, 8.5, 7.5, 5.6, 4.8, 4.0]       # metres, one-way / two-way defaults per class
WIDTH_TW = [14.0, 13.0, 12.0, 9.0, 6.4, 5.0, 4.2]
MIN_W = [7.5, 7.5, 7.0, 5.6, 4.4, 3.8, 3.4]
FOOT = [2.4, 2.4, 2.2, 1.8, 1.0, 0.6, 0.0]


def number(t, key):
    try:
        return int(float(t.get(key, "0")))
    except ValueError:
        return 0


def samples(line, step=100, skip=80):
    n = line.length
    if n <= 2 * skip:
        return [line.interpolate(n / 2)]
    k = max(1, int((n - 2 * skip) / step))
    return [line.interpolate(skip + (n - 2 * skip) * i / k) for i in range(k + 1)]


def read_water(areas):
    wet = []
    for e in areas:
        t = e["tags"]
        if t.get("natural") == "water" or t.get("waterway") == "riverbank" or t.get("landuse") in ("reservoir", "basin"):
            if t.get("intermittent") != "yes":
                wet += el_polys(e)
        elif t.get("waterway") == "canal" and "geom" in e and "tunnel" not in t:
            wet += polys(LineString([xy(*g) for g in e["geom"]]).buffer(25, quad_segs=2))
    return unary_union([w.buffer(0) for w in wet]).intersection(BOUNDS).simplify(4)


def read_roads(water):
    """The graph, plus the ways that run overhead and cannot be driven."""
    ways = []
    for e in load("roads.json"):
        t = e["tags"]
        hw = t["highway"]
        link = hw.endswith("_link")
        base = hw[:-5] if link else hw
        if base not in CLASS or t.get("area") == "yes" or len(e["geom"]) < 2:
            continue
        pts = [xy(*g) for g in e["geom"]]
        line = LineString(pts)
        if base == "service" and (t.get("service") in ("parking_aisle", "driveway", "drive-through") or t.get("access") in ("no", "private")
                                  or line.length < 400 or t.get("bridge") not in (None, "no")):
            continue
        ow = t.get("oneway")
        if ow is None and (t.get("junction") in ("roundabout", "circular") or base == "motorway"):
            ow = "yes"
        ids = list(e["nodes"])
        if ow == "-1":
            ids.reverse(); pts.reverse(); ow = "yes"
            line = LineString(pts)
        layer = number(t, "layer")
        if layer == 0 and t.get("bridge") not in (None, "no"):
            layer = 1
        if layer == 0 and t.get("tunnel") not in (None, "no"):
            layer = -1
        nm = t.get("name", "")
        en, mr = places.RENAME.get(nm, (nm, t.get("name:mr", "")))
        if line.length > 1:
            ways.append(dict(ids=ids, pts=pts, cls=CLASS[base], link=link, ow=ow == "yes", layer=layer, lanes=number(t, "lanes"), name=en, mr=mr,
                             line=line, concrete=t.get("surface", "").startswith("concrete"), built=False,
                             hw=CLASS[base] == 0 and not link and "NH48" in t.get("ref", "")))
    log("ways", len(ways))

    # A river bridge, a short hump over a side road or a short underpass stays and simply crosses at street
    # level. A long flyover over a main road is a second level: a deck you drive up onto, over the roads below.
    # A long underpass under a main road is left out.
    tree = STRtree([w["line"] for w in ways])
    dropped, deck, joins, crossings, wet = set(), set(), collections.defaultdict(list), {}, set()
    for i, w in enumerate(ways):
        if w["layer"] == 0:
            continue
        mine = set(w["pts"])
        over_water = water.intersects(w["line"]) or "Bridge" in w["name"] or "Pul" in w["name"]
        if over_water:
            wet.add(i)
        found, big = [], False
        for j in tree.query(w["line"], predicate="intersects"):
            j = int(j)
            o = ways[j]
            if j == i or o["layer"] == w["layer"]:
                continue
            shared = [Point(p) for p in o["pts"] if p in mine]
            x = w["line"].intersection(o["line"])
            at = [x] if x.geom_type == "Point" else list(getattr(x, "geoms", [x]))
            at = [p for p in at if p.geom_type == "Point" and all(p.distance(s) > 2 for s in shared)]
            found += [(j, p) for p in at]
            big = big or (bool(at) and o["cls"] <= 3)
        crossings[i] = found
        if found and big and not over_water and w["line"].length > 1500 and w["cls"] <= 3:
            (deck if w["layer"] > 0 else dropped).add(i)
    # the short raised pieces that join one deck to the next, or a ramp to its deck, belong to it too
    grow = True
    while grow:
        grow = False
        ends = {n for i in deck for n in ways[i]["ids"]}
        for i, w in enumerate(ways):
            if w["layer"] > 0 and i not in deck and i not in wet and (w["ids"][0] in ends or w["ids"][-1] in ends):
                deck.add(i); grow = True
    for i, found in crossings.items():
        if i in deck or i in dropped:
            continue
        for j, p in found:
            if j in deck or j in dropped:
                continue
            key = f"x{i}-{j}-{p.x:.0f}"
            joins[i].append((key, (p.x, p.y))); joins[j].append((key, (p.x, p.y)))
    for i, js in joins.items():
        w = ways[i]
        for key, p in js:
            d = w["line"].project(Point(p))
            k = next((k for k in range(1, len(w["pts"])) if w["line"].project(Point(w["pts"][k])) >= d), len(w["pts"]) - 1)
            w["ids"].insert(k, key); w["pts"].insert(k, p)
            w["line"] = LineString(w["pts"])
    wounds = set()
    for i in dropped:
        wounds.add(ways[i]["ids"][0]); wounds.add(ways[i]["ids"][-1])
    log("flyover decks:", len(deck), "| long underpasses left out:", len(dropped), "| level crossings made:", sum(map(len, joins.values())) // 2)
    log("   ", sorted({ways[i]["name"] or "?" for i in deck}))
    # A deck touches the ground only at its two feet: a junction halfway along it is a mapping slip.
    on_ground = {n for i, w in enumerate(ways) if i not in deck and i not in dropped for n in w["ids"]}
    for i in deck:
        w = ways[i]
        w["deck"] = True
        w["ids"] = [w["ids"][0]] + [("cut", i, k) if n in on_ground else n for k, n in enumerate(w["ids"][1:-1], 1)] + [w["ids"][-1]]
    keep = [w for i, w in enumerate(ways) if i not in dropped]

    # Ramps that led only to a dropped flyover are stubs now: prune them back to the last real junction.
    changed = True
    while changed:
        changed = False
        deg = collections.Counter(n for w in keep for n in w["ids"])
        nxt = []
        for w in keep:
            a, b = w["ids"][0], w["ids"][-1]
            stub = (a in wounds and deg[a] == 1) or (b in wounds and deg[b] == 1)
            if stub and (w["ow"] or w["link"]) and w["cls"] <= 3 and not w.get("deck"):
                wounds.add(a); wounds.add(b); changed = True
            else:
                nxt.append(w)
        keep = nxt
    log("road ways kept", len(keep))

    use = collections.Counter(n for w in keep for n in w["ids"])
    for w in keep:
        use[w["ids"][0]] += 1; use[w["ids"][-1]] += 1
    node_id, node_xy, border = {}, [], set()

    def nid(key, p):
        if key not in node_id:
            node_id[key] = len(node_xy)
            node_xy.append(p)
        return node_id[key]

    edges, seen = [], set()
    for wi, w in enumerate(keep):
        run_ids, run_pts, parts = [w["ids"][0]], [w["pts"][0]], []
        for n, p in zip(w["ids"][1:], w["pts"][1:]):
            run_ids.append(n); run_pts.append(p)
            if use[n] > 1:
                parts.append((run_ids, run_pts)); run_ids, run_pts = [n], [p]
        if len(run_ids) > 1:
            parts.append((run_ids, run_pts))
        for ids, pts in parts:
            ln = LineString(pts)
            if ln.length < 1:
                continue
            segs = [ln] if BOUNDS.contains(ln) else lines(ln.intersection(BOUNDS))
            for k, seg in enumerate(segs):
                c = list(seg.coords)
                a = ids[0] if c[0] == pts[0] else ("b", wi, ids[0], k, 0)
                b = ids[-1] if c[-1] == pts[-1] else ("b", wi, ids[-1], k, 1)
                if a == b and len(c) < 4:
                    continue
                na, nb = nid(a, c[0]), nid(b, c[-1])
                if isinstance(a, tuple): border.add(na)
                if isinstance(b, tuple): border.add(nb)
                key = (min(na, nb), max(na, nb), round(seg.length))
                if key in seen:
                    continue
                seen.add(key)
                edges.append(dict(i=len(edges), a=na, b=nb, line=seg.simplify(1.5), cls=w["cls"], ow=w["ow"], lanes=w["lanes"], link=w["link"],
                                  name=w["name"], mr=w["mr"], concrete=w["concrete"] and w["cls"] < 6, zebra=[], stops=[], med=None, hw=w["hw"],
                                  deck=w.get("deck", False)))
    log("graph:", len(node_xy), "nodes", len(edges), "edges", round(sum(e["line"].length for e in edges) / PX / 1000), "km")
    deck_heights(edges)
    return edges, node_xy, border


RAMP = 1100.0          # px from a deck's foot to its full height (FLYOVER_H)


def deck_heights(edges):
    """How far each end of every deck piece is from the ground, along the road (da, db, in px)."""
    dk = [e for e in edges if e["deck"]]
    ground = {n for e in edges if not e["deck"] for n in (e["a"], e["b"])}
    adj = collections.defaultdict(list)
    for e in dk:
        adj[e["a"]].append((e["b"], e["line"].length)); adj[e["b"]].append((e["a"], e["line"].length))
    far = {n: 0.0 for n in adj if n in ground}
    todo = [(0.0, n) for n in far]
    heapq.heapify(todo)
    while todo:
        d, n = heapq.heappop(todo)
        if d > far.get(n, 1e9):
            continue
        for m, L in adj[n]:
            if d + L < far.get(m, 1e9):
                far[m] = d + L
                heapq.heappush(todo, (d + L, m))
    for e in dk:
        e["da"], e["db"] = round(far.get(e["a"], 1e6)), round(far.get(e["b"], 1e6))
    log("deck pieces", len(dk), round(sum(e["line"].length for e in dk) / PX / 1000, 1), "km,", sum(1 for e in dk if e["da"] >= 1e6 and e["db"] >= 1e6), "never touch the ground")


def lift(e, s):
    """How high a deck piece is at distance s along it, 0 (ground) to 1 (full height)."""
    return max(0.0, min(1.0, min(e["da"] + s, e["db"] + e["line"].length - s) / RAMP))


def deck_walls(edges):
    """The parapets along the decks (solid to whoever is up there), and the low part of each ramp with the
    pillars' footprints left to tiles (solid to whoever is down below). Lines of at most ~200 px."""
    dk = [e for e in edges if e["deck"]]
    if not dk:
        return [], []
    gr = [e for e in edges if not e["deck"]]
    dtree, gtree = STRtree([e["line"] for e in dk]), STRtree([e["line"] for e in gr])
    body = unary_union([e["line"].buffer(e["w"] / 2 + 1.5, cap_style=2) for e in dk])
    up, down = [], []
    for ring in lines(body.boundary):
        L = ring.length
        n = max(1, int(L / 20))
        run_u, run_d = [], []
        for k in range(n + 1):
            p = ring.interpolate(L * k / n)
            e = dk[int(dtree.nearest(p))]
            h = lift(e, e["line"].project(p))
            under_road = any(gr[int(j)]["line"].distance(p) < gr[int(j)]["w"] / 2 + 3 for j in gtree.query(p, predicate="dwithin", distance=200))
            # the parapets run from the foot itself (only the mouth of the ramp is open), so nobody on a ramp can
            # slide across onto the one beside it
            for run, keep, out in ((run_u, h > 0.004, up), (run_d, 0.08 <= h < 0.55 and not under_road, down)):
                if keep:
                    run.append((p.x, p.y))
                    if len(run) >= 10:
                        out.append(run[:]); del run[:-1]
                else:
                    if len(run) >= 2:
                        out.append(run[:])
                    del run[:]
        for run, out in ((run_u, up), (run_d, down)):
            if len(run) >= 2:
                out.append(run)
    log("deck walls", len(up), "pieces up top,", len(down), "below")
    return up, down


def read_buildings(areas, points):
    """[(outline, tags, hint, seed, traced from a photo?)] and the hints: what a building is used for."""
    use_of = {"hospital": "hospital", "clinic": "hospital", "school": "school", "kindergarten": "school", "college": "civic", "university": "civic",
              "townhall": "civic", "courthouse": "civic", "library": "civic", "theatre": "civic", "cinema": "mall"}

    def hint_of(t):
        if t.get("amenity") == "place_of_worship":
            return t.get("religion", "hindu")
        if t.get("amenity") in use_of:
            return use_of[t["amenity"]]
        if t.get("shop") in ("mall", "department_store"):
            return "mall"
        if "office" in t or t.get("landuse") == "commercial":
            return "office"
        return ""

    blds = []
    for e in load("buildings.json"):
        t = e["tags"]
        if t["building"] in ("roof", "bridge", "no", "ruins") or t.get("layer", "0").startswith("-"):
            continue
        for k, p in enumerate(el_polys(e)):
            p = Polygon(p.exterior).simplify(3)
            if p.is_valid and p.area > 900 and p.intersects(BOUNDS):
                blds.append([p, t, hint_of(t), abs(e["id"]) * 8 + k, False])
    mapped = len(blds)
    tree = STRtree([b[0] for b in blds])
    traced = []
    for k, r in enumerate(load("footprints.json")):
        p = Polygon([xy(r[i], r[i + 1]) for i in range(1, len(r), 2)])
        if not p.is_valid:
            p = max(polys(p.buffer(0)), key=lambda q: q.area, default=None)
        if p is None or p.area < 1200 or not BOUNDS.contains(p):
            continue
        traced.append((k, p))
    hits = tree.query([p for _, p in traced], predicate="intersects")
    cover = collections.defaultdict(float)
    for a, b in zip(*hits):
        cover[int(a)] += traced[int(a)][1].intersection(blds[int(b)][0]).area
    for n, (k, p) in enumerate(traced):
        if cover[n] < 0.12 * p.area:
            blds.append([p.simplify(3), {"building": "yes"}, "", 10 ** 12 + k, True])
        elif cover[n] < 0.9 * p.area:
            # a block traced in one piece, with only some of its houses on the map: keep the rest of it
            rest = p.difference(unary_union([blds[int(j)][0] for j in tree.query(p, predicate="intersects")]).buffer(7, join_style=2))
            for m, q in enumerate(polys(rest.buffer(-13, join_style=2).buffer(13, join_style=2).intersection(rest))):
                if q.area > 2600:
                    blds.append([q.simplify(3), {"building": "yes"}, "", 2 * 10 ** 12 + k * 64 + m % 64, True])
    log("buildings: on the map", mapped, "+ traced from photos", len(blds) - mapped)

    # What is a place used for? Look up named points, and campuses drawn as areas.
    tree = STRtree([b[0] for b in blds])
    for p in points:
        h = hint_of(p["tags"])
        if h and h != "office":
            for j in tree.query(Point(xy(*p["at"])), predicate="intersects"):
                b = blds[int(j)]
                if not b[2] and not (h == "hospital" and b[0].area > 90000) and not (h == "civic" and b[0].area < 8000):
                    b[2] = h
    for e in areas:
        h = hint_of(e["tags"])
        if not h:
            continue
        for q in el_polys(e):
            if q.area > 4e7:
                continue
            for j in tree.query(q, predicate="contains"):
                b = blds[int(j)]
                if not b[2] and b[0].area > (2500 if h not in ("hindu", "muslim", "christian", "sikh", "jain", "buddhist") else 400):
                    b[2] = h
    return [tuple(b) for b in blds]


def set_widths(edges, blds):
    mapped = [b[0] for b in blds if not b[4]]
    btree = STRtree(mapped)
    pts, own = [], []
    for e in edges:
        s = samples(e["line"])
        pts += s
        own += [e["i"]] * len(s)
    far = np.full(len(pts), 160.0)
    (a, _), d = btree.query_nearest(pts, max_distance=160, return_distance=True, all_matches=False)
    far[a] = d
    gaps = collections.defaultdict(list)
    for i, d in zip(own, far):
        gaps[i].append(d)
    for e in edges:
        c = e["cls"]
        if e["lanes"] and c <= 3:
            n = e["lanes"]
            w = max(n * 3.5 + 1.5, MIN_W[c]) if e["ow"] else max(n * 3.6 + 1.5, WIDTH_TW[c] - 1.5)
            w = min(w, 18.0)
        else:
            w = WIDTH_OW[c] if e["ow"] else WIDTH_TW[c]
        if e["link"]:
            w = min(w, 7.0)
        d = sorted(gaps[e["i"]])
        cl = d[int(len(d) * 0.3)] / PX
        if e["deck"]:
            e["w"], e["fp"] = w * PX, 0.0        # up on a deck the buildings are below you; no footpath
            continue
        w = max(MIN_W[c], min(w, 2 * cl - 1.2))
        e["w"] = w * PX
        e["fp"] = max(1.3 if c <= 3 else 0.6, min(FOOT[c], cl - w / 2)) * PX if c < 6 else 0.0

    # Two carriageways of one road run side by side: shrink them so a divider fits between.
    ones = [e for e in edges if e["cls"] <= 3 and e["ow"]]
    tree = STRtree([e["line"] for e in ones])
    for e in ones:
        near = [ones[int(j)] for j in tree.query(e["line"], predicate="dwithin", distance=160)]
        near = [o for o in near if o is not e and not {o["a"], o["b"]} & {e["a"], e["b"]} and o["deck"] == e["deck"]]
        if not near:
            continue
        found = []
        for p in samples(e["line"]):
            s = e["line"].project(p)
            q = e["line"].interpolate(min(s + 20, e["line"].length)); r = e["line"].interpolate(max(s - 20, 0))
            ux, uy = q.x - r.x, q.y - r.y
            L = math.hypot(ux, uy) or 1
            best = None
            for o in near:
                d = o["line"].distance(p)
                if 25 < d < 160 and (best is None or d < best[0]):
                    so = o["line"].project(p)
                    a = o["line"].interpolate(min(so + 20, o["line"].length)); b = o["line"].interpolate(max(so - 20, 0)); m = o["line"].interpolate(so)
                    vx, vy = a.x - b.x, a.y - b.y
                    K = math.hypot(vx, vy) or 1
                    if abs(ux * vx + uy * vy) / (L * K) > 0.94:
                        best = (d, 1 if ux * (m.y - p.y) - uy * (m.x - p.x) > 0 else -1)
            if best:
                found.append(best)
        if found:
            found.sort()
            g, side = found[len(found) // 3]
            e["w"] = max(55.0, min(e["w"], g - 12))
            e["fp"] = min(e["fp"], 18)
            if len(found) >= 2 and found[-1][0] - found[0][0] < 60:
                e["med"] = (side, g)
    log("widths done")


def mark_traffic(edges, node_xy, border):
    """The part of the network you can drive round and round, one-ways respected; traffic uses only that."""
    adj, radj = collections.defaultdict(list), collections.defaultdict(list)
    for e in edges:
        if e["cls"] == 6:
            continue
        a, b = (-1 if n in border else n for n in (e["a"], e["b"]))
        adj[a].append(b); radj[b].append(a)
        if not e["ow"]:
            adj[b].append(a); radj[a].append(b)

    def reach(g, s):
        out, st = {s}, [s]
        while st:
            for v in g[st.pop()]:
                if v not in out:
                    out.add(v); st.append(v)
        return out

    s0 = xy(18.5157, 73.8563)
    cand = sorted(adj, key=lambda n: math.dist(node_xy[n], s0) if n >= 0 else 1e9)[:6]
    best = max((reach(adj, s) & reach(radj, s) for s in cand + [-1]), key=len)
    for e in edges:
        a, b = (-1 if n in border else n for n in (e["a"], e["b"]))
        e["t"] = e["cls"] < 6 and a in best and b in best
    log("traffic network:", len(best), "nodes,", sum(e["t"] for e in edges), "of", len(edges), "edges,",
        round(sum(e["line"].length for e in edges if e["t"]) / PX / 1000), "km")


def find_signals(edges, node_xy, points, deg):
    sig = [xy(*p["at"]) for p in points if "traffic_signals" in p["tags"].get("highway", "") + p["tags"].get("crossing", "")]
    sig += [xy(la, lo) for la, lo in places.EXTRA_SIGNALS]
    clusters = []
    for s in sig:
        for c in clusters:
            if any(math.dist(s, q) < 420 for q in c):
                c.append(s)
                break
        else:
            clusters.append([s])
    at_node = collections.defaultdict(list)
    for e in edges:
        at_node[e["a"]].append(e); at_node[e["b"]].append(e)
    ntree = STRtree([Point(p) for p in node_xy])
    out = []
    for c in clusters:
        cx, cy = sum(p[0] for p in c) / len(c), sum(p[1] for p in c) / len(c)
        nset = {int(n) for n in ntree.query(Point(cx, cy).buffer(330), predicate="intersects") if deg[int(n)] >= 3}
        appr, base, done = [], None, set()
        for n in nset:
            for e in at_node[n]:
                if e["i"] in done or not e["t"] or e["cls"] > 3:
                    continue
                done.add(e["i"])
                for rev in (0, 1):
                    if rev and e["ow"]:
                        continue
                    a, b = (e["b"], e["a"]) if rev else (e["a"], e["b"])
                    if b in nset and a not in nset and e["line"].length > 150:
                        back = max(46, max(x["w"] for x in at_node[b]) / 2 + 22)
                        s = back if rev else e["line"].length - back
                        x, y, ux, uy = tiles.Path(e["line"]).at(s)
                        half = e["w"] / 2
                        o = 0 if e["ow"] else half / 2 * (1 if rev else -1)          # across the side these vehicles keep to
                        e["stops"].append((s, o, (half if e["ow"] else half / 2) - 2))
                        if rev:
                            ux, uy = -ux, -uy
                        ang = math.atan2(uy, ux)
                        if base is None:
                            base = ang
                        grp = 0 if abs(math.cos(ang - base)) > 0.707 else 1
                        appr.append([e["i"], rev, round(s), grp, round(x + uy * (half + 6)), round(y - ux * (half + 6))])
        if len({a[3] for a in appr}) == 2:
            out.append([round(cx), round(cy), appr])
    log("signal junctions", len(out))
    return out


# --- overhead lines ---------------------------------------------------------------------------------


def chain(ws):
    """Join ways end to end into long lines."""
    ws = [list(w) for w in ws]
    ends = collections.defaultdict(list)
    for i, w in enumerate(ws):
        ends[w[0]].append(i); ends[w[-1]].append(i)
    used, out = set(), []
    for i in range(len(ws)):
        if i in used:
            continue
        used.add(i)
        line = ws[i]
        for _ in range(2):
            while True:
                nxt = [j for j in ends[line[-1]] if j not in used]
                if len(nxt) != 1:
                    break
                used.add(nxt[0])
                w = ws[nxt[0]]
                line = line + (w[1:] if w[0] == line[-1] else w[::-1][1:])
            line = line[::-1]
        out.append(line)
    return out


def deck(pts, top, ramp):
    """Evenly spaced points along a line, each (x, y, normal x, normal y, height, distance)."""
    ln = LineString(pts).simplify(2)
    if ln.length < 200:
        return []
    n = max(2, int(ln.length / 90) + 1)
    p = [ln.interpolate(ln.length * k / (n - 1)) for k in range(n)]
    out = []
    for k in range(n):
        a, b = p[max(0, k - 1)], p[min(n - 1, k + 1)]
        L = math.hypot(b.x - a.x, b.y - a.y) or 1
        s = ln.length * k / (n - 1)
        h = top if ramp <= 0 else top * min(1.0, s / ramp, (ln.length - s) / ramp)
        out.append((p[k].x, p[k].y, -(b.y - a.y) / L, (b.x - a.x) / L, h, s))
    return out


def deck_points(e):
    """Points along a deck piece, each (x, y, normal x, normal y, height, distance), about every 60 px."""
    ln = e["line"]
    n = max(2, int(ln.length / 60) + 1)
    out = []
    for k in range(n):
        s = ln.length * k / (n - 1)
        a, b = ln.interpolate(max(0, s - 15)), ln.interpolate(min(ln.length, s + 15))
        p = ln.interpolate(s)
        L = math.hypot(b.x - a.x, b.y - a.y) or 1
        out.append((p.x, p.y, -(b.y - a.y) / L, (b.x - a.x) / L, round(tiles.FLYOVER_H * lift(e, s), 1), s))
    return out


def overhead(edges, areas, points):
    """(deck pieces, pillars, metro lines for the trains)"""
    pieces, pillars, trains = [], [], []
    for e in edges:
        if not e["deck"]:
            continue
        d = deck_points(e)
        pieces += [(1, round(e["w"] / 2 + 3, 1), a + b) for a, b in zip(d, d[1:])]
        pillars += [(x, y, ny, -nx, h - 4, 9) for k, (x, y, nx, ny, h, s) in enumerate(d) if k % 4 == 2 and h > 34]
    log("flyover decks", len(pieces))
    tracks = []
    for e in areas:
        t = e["tags"]
        if (t.get("railway") in ("subway", "light_rail") or t.get("construction") in ("subway", "light_rail")) and "geom" in e \
                and t.get("service") not in ("yard", "siding", "spur", "crossover") and t.get("tunnel") in (None, "no") and number(t, "layer") >= 0:
            tracks.append([tuple(xy(*p)) for p in e["geom"]])
    done = []
    for pts in sorted(chain(tracks), key=lambda p: -LineString(p).length):
        ln = LineString(pts)
        if ln.length < 2500:
            continue
        # the two tracks are drawn as separate lines a few metres apart: one deck carries both
        rest = ln
        for o in done:
            rest = rest.difference(o.buffer(130))
        for part in lines(shapely.line_merge(rest) if rest.geom_type != "LineString" else rest):
            if part.length < 1500:
                continue
            d = deck(list(part.coords), tiles.METRO_H, 0)
            pieces += [(0, 46, a + b) for a, b in zip(d, d[1:])]
            pillars += [(x, y, ny, -nx, h - 4, 10) for k, (x, y, nx, ny, h, s) in enumerate(d) if k % 3 == 1]
            if part.length > 12000:
                trains.append([round(v, 1) for p in d for v in (p[0], p[1])])
            log("   metro viaduct", round(part.length / 10000, 1), "km")
            for p in points:
                if p["tags"].get("railway") == "station":
                    q = Point(xy(*p["at"]))
                    if part.distance(q) < 260:
                        s = part.project(q)
                        lo, hi = max(0, s - 620), min(part.length, s + 620)
                        roof = deck([(c.x, c.y) for c in (part.interpolate(lo + (hi - lo) * k / 12) for k in range(13))], tiles.METRO_H + 26, 0)
                        pieces += [(2, 92, a + b) for a, b in zip(roof, roof[1:])]
        done.append(ln)
    return pieces, pillars, trains


# --- what else is on the ground --------------------------------------------------------------------


def read_areas(areas, water):
    out = {k: [] for k in ("green", "lawn", "scrub", "wood", "farm", "mud", "paved", "pitch", "court", "pool", "parking", "ballast", "runway", "sand", "homes")}
    no_build, rails = [], []
    kinds = {
        "leisure": dict(park="green", garden="green", playground="green", common="green", dog_park="green", nature_reserve="scrub", golf_course="lawn",
                        horse_riding="lawn", pitch="pitch", stadium="pitch", track="pitch", sports_centre="pitch", swimming_pool="pool", marina="paved"),
        "landuse": dict(grass="green", recreation_ground="green", cemetery="green", village_green="green", greenery="green", plant_nursery="green",
                        flowerbed="green", forest="wood", farmland="farm", orchard="farm", meadow="scrub", farmyard="farm", vineyard="farm", construction="mud", brownfield="mud",
                        quarry="mud", landfill="mud", greenfield="scrub", commercial="paved", retail="paved", industrial="paved", residential="homes"),
        "natural": dict(scrub="scrub", heath="scrub", bare_rock="scrub", grassland="scrub", wood="wood", sand="sand", beach="sand"),
        "amenity": dict(parking="parking", bus_station="parking", fuel="parking", motorcycle_parking="parking", marketplace="paved"),
        "aeroway": dict(apron="runway", helipad="runway", runway="runway", taxiway="runway"), "golf": dict(bunker="sand"),
        "railway": dict(platform="paved", station="paved"),
    }
    keep_clear = ("green", "lawn", "farm", "pitch", "court", "pool", "parking", "runway", "wood", "mud", "sand", "scrub")
    for e in areas:
        t = e["tags"]
        if t.get("railway") == "rail" and "geom" in e:
            for l in lines(LineString([xy(*g) for g in e["geom"]]).intersection(BOUNDS)):
                rails.append(l)
                no_build.append(l.buffer(70))
            continue
        if t.get("aeroway") in ("runway", "taxiway") and "geom" in e and (e["geom"][0] != e["geom"][-1]):
            g = LineString([xy(*g) for g in e["geom"]]).buffer(230 if t["aeroway"] == "runway" else 95, cap_style=2)
            out["runway"].append(g); no_build.append(g.buffer(300))
            continue
        for key, table in kinds.items():
            k = table.get(t.get(key))
            if not k:
                continue
            ps = [p.intersection(BOUNDS) for p in el_polys(e)]
            ps = [q for p in ps for q in polys(p)]
            if k == "pitch" and t.get("sport") in ("tennis", "basketball", "badminton", "volleyball", "netball"):
                k = "court"
            if t.get("landuse") == "railway":
                k = "ballast"
            out[k] += ps
            if k in keep_clear:
                no_build += ps
            break
        else:
            if t.get("landuse") == "railway":
                ps = [q for p in el_polys(e) for q in polys(p.intersection(BOUNDS))]
                out["ballast"] += ps; no_build += ps
            elif t.get("landuse") == "military" or t.get("amenity") in ("college", "school", "university", "prison") or t.get("aeroway") == "aerodrome":
                no_build += [q for p in el_polys(e) for q in polys(p.intersection(BOUNDS))]
    out["water"] = polys(water)
    log("ground areas", {k: len(v) for k, v in out.items()}, "rails", len(rails))
    return out, no_build, rails


def walls(areas, points, edges):
    """Things with a curtain wall: Shaniwar Wada with its bastions and gates, and Yerwada jail."""
    etree = STRtree([e["line"] for e in edges])

    def clear(p):
        hit = etree.query(p, predicate="dwithin", distance=120)
        return p.difference(unary_union([edges[int(i)]["line"].buffer(edges[int(i)]["w"] / 2 + min(edges[int(i)]["fp"], 10), quad_segs=3) for i in hit])) if len(hit) else p

    out, swallow = [], []
    spot = Point(xy(18.5194, 73.8553))
    forts = [p for e in areas if e["tags"].get("historic") in ("fort", "castle") or "Shaniwar" in e["tags"].get("name", "") for p in el_polys(e)]
    forts = [p for p in forts if p.distance(spot) < 900 and p.area > 400000]
    jobs = []
    if forts:
        gates = [Point(xy(*p["at"])) for p in points if p["tags"].get("historic") == "city_gate"]
        jobs.append((max(forts, key=lambda p: p.area), 45, [g for g in gates if g.distance(forts[0]) < 300], 58))
    for e in areas:
        if e["tags"].get("amenity") == "prison":
            ps = el_polys(e)
            if ps and ps[0].area > 2e6:
                jobs.append((max(ps, key=lambda p: p.area), 22, [], 0))
    for fp, thick, gates, tower in jobs:
        fp = max(polys(clear(fp)), key=lambda q: q.area)
        ring = fp.difference(fp.buffer(-thick, join_style=2))
        for g in gates:
            ring = ring.difference(fp.exterior.interpolate(fp.exterior.project(g)).buffer(62))
        parts = polys(ring)
        if tower:
            spots = [(c, tower) for c in list(fp.simplify(60).exterior.coords)[:-1]]
            for g in gates:                        # a pair of bastions either side of each gate
                d = fp.exterior.project(g)
                for o in (-78, 78):
                    q = fp.exterior.interpolate((d + o) % fp.exterior.length)
                    spots.append(((q.x, q.y), 40))
            for c, r in spots:
                parts += polys(clear(Point(c).buffer(r, quad_segs=3)))
        for q in polys(unary_union(parts)):
            a, b, c, d = q.bounds
            mid = (a + c) / 2
            for half in ((box(a, b, mid, d), box(mid, b, c, d)) if q.interiors else (box(a, b, c, d),)):   # no holes allowed: cut a ring in two
                out += [(Polygon(r.exterior), tiles.STONE, 3) for r in polys(q.intersection(half)) if r.area > 900]
        if tower:
            swallow.append(fp)
    log("walls", len(out), "pieces")
    return out, swallow


def coaches(rails, points, edges):
    """Rows of railway coaches standing near the big stations."""
    etree = STRtree([e["line"] for e in edges])
    rtree = STRtree(rails)
    out = []
    for la, lo, reach in places.YARDS:
        c = Point(xy(la, lo))
        taken = []
        for i in rtree.query(c, predicate="dwithin", distance=reach):
            l = rails[int(i)]
            rnd = random.Random(int(i))
            if l.length < 900 or rnd.random() < 0.45:
                continue
            p = tiles.Path(l)
            d = rnd.uniform(60, 400)
            while d + 240 < l.length:
                x, y, ux, uy = p.at(d + 118)
                q = tiles.quad(x, y, ux, uy, 115, 15)
                if c.distance(q) < reach and not len(etree.query(q, predicate="dwithin", distance=90)) and all(q.distance(o) > 4 for o in taken):
                    out.append((q, tiles.COACH, 1)); taken.append(q)
                d += 242
    log("railway coaches", len(out))
    return out


# --- names -------------------------------------------------------------------------------------------


def is_marathi(s):
    return any("ऀ" <= c <= "ॿ" for c in s)


def read_labels(areas, points, landmarks, edges):
    """Names to show in the streets, the interesting ones first where they would crowd each other."""
    food = ("restaurant", "cafe", "fast_food", "food_court", "ice_cream", "bar", "pub")
    table = [("amenity", food, 1, 5), ("amenity", ("hospital",), 2, 7), ("amenity", ("clinic", "pharmacy", "doctors"), 2, 2), ("amenity", ("school", "college", "university", "library"), 3, 6),
             ("amenity", ("place_of_worship",), 4, 6), ("amenity", ("cinema", "theatre", "arts_centre"), 8, 8), ("amenity", ("bank",), 9, 1),
             ("amenity", ("police", "fire_station", "post_office", "townhall", "courthouse"), 12, 6), ("amenity", ("fuel",), 13, 4), ("amenity", ("marketplace",), 7, 7),
             ("tourism", ("hotel", "guest_house"), 6, 5), ("tourism", ("museum", "attraction", "gallery", "viewpoint", "zoo"), 14, 8), ("historic", None, 14, 8),
             ("shop", ("mall", "department_store", "supermarket"), 7, 7), ("shop", None, 7, 3), ("office", None, 5, 4), ("leisure", ("park", "garden", "stadium", "sports_centre", "golf_course"), 11, 6),
             ("railway", ("station",), 15, 9), ("landuse", ("commercial", "industrial", "retail"), 5, 5), ("healthcare", None, 2, 2), ("building", ("commercial", "office", "retail"), 5, 4),
             ("building", None, 10, 2), ("natural", ("peak", "hill"), 14, 6)]
    found = []
    for e in load("buildings.json") + areas + points:
        t = e["tags"]
        name = t.get("name", "").strip()
        # doctors' and lawyers' own nameplates are people, not places: leave them out
        if not 2 < len(name) <= 34 or t.get("boundary") or t.get("highway") or name.lower().startswith(("dr.", "dr ", "adv", "डॉ", "mr", "ca ", "home", "my ")):
            continue
        for key, vals, kind, rank in table:
            if key in t and (vals is None or t[key] in vals):
                if "at" in e:
                    x, y = xy(*e["at"])
                else:
                    ps = el_polys(e)
                    if not ps:
                        break
                    c = max(ps, key=lambda p: p.area)
                    if c.area > 3e7:
                        break
                    q = c.representative_point() if not c.contains(c.centroid) else c.centroid
                    x, y = q.x, q.y
                mr = t.get("name:mr", "")
                if not is_marathi(name):
                    name = name.title() if name.isupper() and len(name) > 6 else name
                found.append((x, y, kind, name, mr if is_marathi(mr) and mr != name else "", rank + (1 if mr else 0)))
                break
    found.sort(key=lambda f: (-f[5], f[3]))
    grid = collections.defaultdict(list)
    for l in landmarks:
        grid[(int(l[2] // 300), int(l[3] // 300))].append((l[2], l[3], 260))
    etree = STRtree([e["line"] for e in edges if e["cls"] <= 5])
    out = []
    for x, y, kind, name, mr, rank in found:
        if not (40 < x < W - 40 and 40 < y < H - 40) or not len(etree.query(Point(x, y), predicate="dwithin", distance=650)):
            continue
        g = (int(x // 300), int(y // 300))
        need = 150 if rank >= 5 else 210
        if any(math.hypot(a - x, b - y) < max(need, r) for i in (-1, 0, 1) for j in (-1, 0, 1) for a, b, r in grid[(g[0] + i, g[1] + j)]):
            continue
        grid[g].append((x, y, 0))
        out.append((x, y, kind, name, mr))
    log("names for the streets", len(out), "of", len(found), collections.Counter(f[2] for f in out).most_common())
    return out


def signboards(edges, labels, centre):
    """Puneri patya: the city's famously rude notices, on walls beside the lanes."""
    rnd = random.Random(99)
    out = []
    pick = [e for e in edges if e["t"] and 2 <= e["cls"] <= 5 and e["line"].length > 350]
    rnd.shuffle(pick)
    grid = collections.defaultdict(list)
    bags = {}
    for e in pick:
        x, y, ux, uy = tiles.Path(e["line"]).at(e["line"].length * rnd.uniform(0.3, 0.7))
        zone = centre(x, y)[3]
        odds = {tiles.PETH: 0.6, tiles.CAMP: 0.25, tiles.FLATS: 0.3, tiles.BUNGALOW: 0.3, tiles.TOWERS: 0.2, tiles.OFFICE: 0.35, tiles.WILD: 0.0}.get(zone, 0.15)
        gap = {tiles.PETH: 900}.get(zone, 2200)
        g = (int(x // 2400), int(y // 2400))
        if rnd.random() > odds or any(math.hypot(a - x, b - y) < gap for i in (-1, 0, 1) for j in (-1, 0, 1) for a, b in grid[(g[0] + i, g[1] + j)]):
            continue
        grid[g].append((x, y))
        kind = "office" if zone == tiles.OFFICE else "any"
        if not bags.get(kind):
            bags[kind] = list(places.PATYA_OFFICE if kind == "office" else places.PATYA)
            rnd.shuffle(bags[kind])
        side = rnd.choice((-1, 1))
        o = side * (e["w"] / 2 + e["fp"] + 24)
        out.append((x - uy * o, y + ux * o, 16, bags[kind].pop(), ""))
    log("rude signboards", len(out))
    return out


# --- routes, for the list of runs ---------------------------------------------------------------------


def gantries(edges):
    """Green signs over the highway: every 1.8 km or so, the far city it leads to and the next two places on it."""
    hw = [e for e in edges if e["hw"] and e["ow"]]
    starts = collections.defaultdict(list)
    for e in hw:
        starts[e["a"]].append(e)
    nxt = {e["i"]: max(starts[e["b"]], key=lambda f: f["line"].length) if starts[e["b"]] else None for e in hw}
    has_prev = {f["i"] for f in nxt.values() if f}
    areas = [(n, mr, *xy(la, lo)) for n, mr, la, lo, _, _ in places.AREAS]
    out = []
    for first in hw:
        if first["i"] in has_prev:
            continue
        chain, seen, e = [], set(), first
        while e and e["i"] not in seen:
            seen.add(e["i"]); chain.append(e); e = nxt[e["i"]]
        line = LineString([c for e in chain for c in e["line"].coords])
        if line.length < 3000:
            continue
        s = 6000.0
        while s < line.length - 1500:
            x, y, ux, uy = tiles.Path(line).at(s)
            ahead = shapely.ops.substring(line, s, min(line.length, s + 60000))
            far = shapely.ops.substring(line, s, min(line.length, s + 30000))
            end = far.coords[-1]
            city = ("मुंबई", "Mumbai") if end[1] < y else ("सातारा", "Satara")
            near = []
            for n, mr, ax, ay in areas:
                q = Point(ax, ay)
                if ahead.distance(q) < 13000:
                    d = ahead.project(q)
                    if d > 2500:
                        near.append((d, n, mr))
            near.sort()
            rows = [[city[0], city[1], ""]] + [[mr, n, f"{d / 10000:.1f} km"] for d, n, mr in near[:2]]
            e = min(chain, key=lambda e: e["line"].distance(Point(x, y)))
            out.append([round(x), round(y), round(ux, 3), round(uy, 3), round(e["w"] / 2 + 22), rows])
            s += 18000
    log("gantries", len(out))
    return out


def route_km(edges, n_nodes, start, goal):
    """Length of the quickest legal way; the same sums as City._solve in the game."""
    import heapq
    speed = [125.0, 125.0, 118.0, 100.0, 62.0, 48.0, 30.0]
    into = route_km.__dict__.setdefault("into", collections.defaultdict(list))
    if not into:
        for e in edges:
            if e["t"]:
                into[e["b"]].append((e["a"], e))
                if not e["ow"]:
                    into[e["a"]].append((e["b"], e))
    ge, ga = goal
    g = edges[ge]
    cost = {g["a"]: ga / speed[g["cls"]]}
    dist = {g["a"]: ga}
    heap = [(cost[g["a"]], g["a"])]
    if not g["ow"]:
        cost[g["b"]] = (g["line"].length - ga) / speed[g["cls"]]; dist[g["b"]] = g["line"].length - ga
        heap.append((cost[g["b"]], g["b"]))
    heapq.heapify(heap)
    while heap:
        c, n = heapq.heappop(heap)
        if c > cost[n] + 1e-6:
            continue
        for m, e in into[n]:
            k = c + e["line"].length / speed[e["cls"]] + 0.6
            if k < cost.get(m, 1e18):
                cost[m] = k; dist[m] = dist[n] + e["line"].length
                heapq.heappush(heap, (k, m))
    s, sa = start
    e = edges[s]
    if s == ge and ga >= sa:
        return (ga - sa) / 10000.0
    opts = [(cost.get(e["b"], 1e18), dist.get(e["b"], 0) + e["line"].length - sa)]
    if not e["ow"]:
        opts.append((cost.get(e["a"], 1e18), dist.get(e["a"], 0) + sa))
    c, d = min(opts)
    return d / 10000.0 if c < 1e17 else -1


def paint_map(edges, ground, rails, metro, heights=None):
    """The city map in two sizes, as PNG pictures packed into one file: an overview and detailed tiles."""
    relief = None
    if heights is not None:
        gy, gx = np.gradient(heights.astype(np.float64), terrain.HCELL / PX)
        n = np.dstack([-gx * 2.5, -gy * 2.5, np.ones_like(gx)])
        n /= np.linalg.norm(n, axis=2, keepdims=True)
        sun = np.array([-0.55, -0.55, 0.63]) / np.linalg.norm([-0.55, -0.55, 0.63])
        relief = Image.fromarray(np.clip((n @ sun) / sun[2] * 128, 0, 255).astype(np.uint8))

    def draw(scale, ss, parts, lanes):
        im = Image.new("RGB", (math.ceil(W / scale) * ss, math.ceil(H / scale) * ss), (44, 48, 46))
        dr = ImageDraw.Draw(im)
        sc = lambda c: [(x / scale * ss, y / scale * ss) for x, y in c]
        for key, col in (("farm", (50, 56, 46)), ("scrub", (52, 62, 48)), ("wood", (44, 66, 48)), ("green", (46, 74, 50)), ("lawn", (50, 82, 52)), ("runway", (70, 72, 76)), ("water", (46, 92, 116))):
            for g in ground[key]:
                if g.area > (scale * 1.5) ** 2:
                    dr.polygon(sc(g.exterior.coords), fill=col)
        for l in rails:
            dr.line(sc(l.coords), fill=(86, 74, 70), width=ss)
        for lo, hi, col, wd in parts:
            for e in edges:
                if lo <= e["cls"] < hi and (lanes or e["cls"] < 4):
                    dr.line(sc(e["line"].coords), fill=col, width=wd, joint="curve")
        for e in edges:
            if e["hw"]:
                dr.line(sc(e["line"].coords), fill=(226, 150, 72), width=parts[-1][3] + ss, joint="curve")
        for pts in metro:
            dr.line([(x / scale * ss, y / scale * ss) for x, y in zip(pts[::2], pts[1::2])], fill=(150, 104, 196), width=ss)
        im = im.resize((im.width // ss, im.height // ss), Image.LANCZOS)
        if relief is not None:
            # hills: lighter on the slopes facing the sun, darker on the far side
            sh = np.asarray(relief.resize(im.size, Image.BILINEAR), np.float32)[..., None] / 128.0
            im = Image.fromarray(np.clip(np.asarray(im, np.float32) * (0.62 + 0.38 * sh), 0, 255).astype(np.uint8))
        return im

    def png(im):
        b = io.BytesIO()
        im.save(b, "PNG", optimize=True)
        return b.getvalue()
    Image.MAX_IMAGE_PIXELS = None
    wide = draw(100.0, 2, ((4, 5, (80, 85, 80), 1), (3, 4, (126, 128, 119), 2), (2, 3, (164, 160, 142), 3), (0, 2, (206, 198, 168), 4)), True)
    near = draw(40.0, 2, ((5, 7, (88, 93, 88), 1), (4, 5, (110, 115, 109), 2), (3, 4, (146, 148, 137), 3), (0, 3, (198, 192, 168), 5)), True)
    S = 512
    nx, ny = math.ceil(near.width / S), math.ceil(near.height / S)
    blobs = [png(wide)]
    for j in range(ny):
        for i in range(nx):
            t = Image.new("RGB", (S, S), (21, 20, 26))
            t.paste(near.crop((i * S, j * S, min(near.width, (i + 1) * S), min(near.height, (j + 1) * S))), (0, 0))
            blobs.append(png(t.quantize(64)))
    with open(os.path.join(OUT, "map.bin"), "wb") as f:
        f.write(struct.pack("<6i", 100, 40, S, nx, ny, len(blobs)))
        off = 24 + 8 * len(blobs)
        for b in blobs:
            f.write(struct.pack("<2i", off, len(b)))
            off += len(b)
        for b in blobs:
            f.write(b)
    wide.save(os.path.join(sys.argv[1], "overview.png"))
    log("map.bin", round(off / 1e6, 1), "MB,", wide.size, "overview,", nx * ny, "tiles")


def write_roads(edges, node_xy, centre):
    n = len(node_xy)
    paths = [tiles.Path(e["line"]) for e in edges]
    first = np.cumsum([0] + [len(p.c) for p in paths])
    out_l, all_l = [[] for _ in range(n)], [[] for _ in range(n)]
    for e in edges:
        all_l[e["a"]].append(e["i"] * 2); all_l[e["b"]].append(e["i"] * 2 + 1)
        out_l[e["a"]].append(e["i"] * 2)
        if not e["ow"]:
            out_l[e["b"]].append(e["i"] * 2 + 1)
    CELL = 500.0
    gw, gh = math.ceil(W / CELL), math.ceil(H / CELL)
    cells = collections.defaultdict(list)
    for e, p in zip(edges, paths):
        mine = set()
        k = int(p.length / 180) + 1
        for j in range(k + 1):
            x, y, _, _ = p.at(p.length * j / k)
            for ox in (-95, 95):
                for oy in (-95, 95):
                    mine.add((int((x + ox) // CELL), int((y + oy) // CELL)))
        for c in mine:
            if 0 <= c[0] < gw and 0 <= c[1] < gh:
                cells[c[1] * gw + c[0]].append(e["i"])
    grid_l = [cells.get(i, []) for i in range(gw * gh)]
    zw, zh = math.ceil(W / CH), math.ceil(H / CH)
    zone = bytes(centre(x * CH + CH / 2, y * CH + CH / 2)[3] for y in range(zh) for x in range(zw))
    flat = lambda ls: np.asarray([v for l in ls for v in l], "<i4").tobytes()
    start = lambda ls: np.cumsum([0] + [len(l) for l in ls]).astype("<i4").tobytes()
    i4 = lambda key: np.asarray([e[key] for e in edges], "<i4").tobytes()
    f4 = lambda v: np.asarray(v, "<f4").tobytes()
    with open(os.path.join(OUT, "roads.bin"), "wb") as f:
        f.write(struct.pack("<4s10i", b"TCR2", n, len(edges), int(first[-1]), sum(map(len, out_l)), sum(map(len, all_l)), gw, gh, sum(map(len, grid_l)), zw, zh))
        f.write(f4(node_xy)); f.write(i4("a")); f.write(i4("b")); f.write(i4("cls"))
        f.write(bytes(int(e["ow"]) for e in edges)); f.write(bytes(int(e["t"]) for e in edges))
        f.write(f4([round(e["w"]) for e in edges])); f.write(f4([round(e["fp"]) for e in edges])); f.write(i4("nm"))
        f.write(f4([p.length for p in paths])); f.write(first.astype("<i4").tobytes())
        f.write(f4([c for p in paths for c in p.c])); f.write(f4([d for p in paths for d in p.d]))
        f.write(start(out_l)); f.write(flat(out_l)); f.write(start(all_l)); f.write(flat(all_l)); f.write(start(grid_l)); f.write(flat(grid_l))
        f.write(zone)
    log("roads.bin", round(os.path.getsize(os.path.join(OUT, "roads.bin")) / 1e6, 1), "MB")


def main():
    work = sys.argv[1]
    only = [float(v) for v in sys.argv[2].split(",")] if len(sys.argv) > 2 else None
    os.makedirs(work, exist_ok=True)
    centres = []                             # neighbourhoods as (x, y, weight, zone, number)
    for k, (name, mr, la, lo, zone, size) in enumerate(places.AREAS):
        centres.append((*xy(la, lo), 1.0 / size ** 2, tiles.ZONES.index(zone), k))
    arr = np.asarray([c[:3] for c in centres])

    def centre(x, y):
        return centres[int(np.argmin(((arr[:, 0] - x) ** 2 + (arr[:, 1] - y) ** 2) * arr[:, 2]))]

    heights, _ = terrain.build(work)
    areas, points = load("areas.json"), load("points.json")
    water = read_water(areas)
    log("water", round(water.area / PX / PX / 10000), "hectares")
    edges, node_xy, border = read_roads(water)
    blds = read_buildings(areas, points)
    set_widths(edges, blds)
    mark_traffic(edges, node_xy, border)
    deg = collections.Counter()
    for e in edges:
        deg[e["a"]] += 1; deg[e["b"]] += 1
    signals = find_signals(edges, node_xy, points, deg)
    ground, no_build, rails = read_areas(areas, water)
    on_ground = [e for e in edges if not e["deck"]]     # everything drawn on the ground belongs to these
    fixed, swallow = walls(areas, points, on_ground)
    fixed += coaches(rails, points, on_ground)
    no_build += swallow
    decks, pillars, metro = overhead(edges, areas, points)
    walls_up, walls_down = deck_walls(edges)
    if swallow:
        blds = [b for b in blds if not any(s.contains(b[0].centroid) for s in swallow)]

    # crossings, bus stops and other single points that belong to a road
    etree = STRtree([e["line"] for e in on_ground])
    props, trees = [], []
    for p in points:
        t = p["tags"]
        q = Point(xy(*p["at"]))
        if not BOUNDS.contains(q):
            continue
        if t.get("natural") == "tree":
            trees.append((q.x, q.y, p["id"]))
        elif t.get("highway") == "bus_stop":
            e = on_ground[int(etree.nearest(q))]
            if e["line"].distance(q) < 200:
                x, y, ux, uy = tiles.Path(e["line"]).at(e["line"].project(q))
                side = 1 if (q.x - x) * -uy + (q.y - y) * ux > 0 else -1
                o = side * (e["w"] / 2 + max(e["fp"] * 0.6, 9))
                props.append((x - uy * o, y + ux * o, math.atan2(uy, ux), 3))
        elif "crossing" in t.get("highway", ""):
            for j in etree.query(q, predicate="dwithin", distance=3):
                e = on_ground[int(j)]
                if e["cls"] <= 4:
                    e["zebra"].append(round(e["line"].project(q)))
                    break

    # names
    big = [e for e in on_ground if e["t"] and e["cls"] <= 3]
    big_tree = STRtree([e["line"] for e in big])
    some = [e for e in on_ground if e["t"] and e["cls"] <= 4]
    some_tree = STRtree([e["line"] for e in some])

    def kerb(la, lo, pool, tree):
        q = Point(xy(la, lo))
        e = pool[int(tree.nearest(q))]
        return e["i"], round(min(max(e["line"].project(q), 30), max(30, e["line"].length - 30))), round(e["line"].distance(q) / PX)

    landmarks, go = [], []
    for name, mr, la, lo, area in places.LANDMARKS:
        x, y = xy(la, lo)
        landmarks.append([name, mr, round(x), round(y), area])
        i, s, off = kerb(la, lo, some, some_tree)
        go.append([name, mr, area, i, s, round(x), round(y)])
        if off > 250:
            print("    far from a road:", name, off, "m")
    labels = read_labels(areas, points, landmarks, on_ground) + signboards(on_ground, [], centre)
    runs = []
    for n, mr, a, la, lo, b, lb, lob, note in places.RUNS:
        s, g = kerb(la, lo, big, big_tree), kerb(lb, lob, big, big_tree)
        km = route_km(edges, len(node_xy), s[:2], g[:2])
        runs.append([n, mr, a, b, note, *s[:2], *g[:2], round(km, 2)])
        print(f"    run: {n}: {a} ({edges[s[0]]['name']}) to {b} ({edges[g[0]]['name']}), {km:.1f} km")
        assert km > 0, n
    used = collections.Counter(centre(*l[2:4])[4] for l in landmarks)
    names, name_ix = [], {}
    for e in edges:
        k = (e["name"], e["mr"])
        if k not in name_ix:
            name_ix[k] = len(names); names.append(list(k))
        e["nm"] = name_ix[k]
        e["ja"], e["jb"] = 60 if deg[e["a"]] > 2 else 0, 60 if deg[e["b"]] > 2 else 0
    city = dict(w=round(W), h=round(H), chunk=CH, floor=FLOOR, geo=[LAT_TOP, LON_L, KY, KX], border=sorted(border), names=names, signals=signals,
                zebra={e["i"]: e["zebra"] for e in edges if e["zebra"]}, landmarks=landmarks, places=go, runs=runs, metro=metro,
                suburbs=[[n, mr, *map(round, xy(la, lo)), size] for n, mr, la, lo, _, size in places.AREAS],
                stops=[s for s in stops.real_stops(points, xy) if 0 <= s[2] <= W and 0 <= s[3] <= H],
                highway=[e["i"] for e in edges if e["hw"]], gantries=gantries(edges),
                deck={e["i"]: [e["da"], e["db"]] for e in edges if e["deck"]}, ramp=RAMP, deck_top=tiles.FLYOVER_H)
    with open(os.path.join(OUT, "city.json"), "w", encoding="utf8") as f:
        json.dump(city, f, ensure_ascii=False, separators=(",", ":"))
    log("city.json", round(os.path.getsize(os.path.join(OUT, "city.json")) / 1e6, 1), "MB")
    write_roads(edges, node_xy, centre)
    paint_map(edges, ground, rails, metro, heights)

    # --- sort everything into tiles ---
    nx, ny = math.ceil(W / CH), math.ceil(H / CH)
    tw, th = math.ceil(nx / TILE), math.ceil(ny / TILE)
    b_tree = STRtree([b[0] for b in blds])
    a_tree = {k: STRtree(v) for k, v in ground.items() if v}
    n_tree, r_tree = STRtree(no_build), STRtree(rails)
    big_shapes = {}

    def clipped(geoms, tree, area):
        out = []
        for i in tree.query(area, predicate="intersects"):
            g = geoms[int(i)]
            out += polys(g.intersection(area)) if g.area > 2e6 else [g]
        return out

    def bucket(items, pos):
        out = collections.defaultdict(list)
        for it in items:
            x, y = pos(it)
            for i in {int((x - MARGIN) // (TILE * CH)), int((x + MARGIN) // (TILE * CH))}:
                for j in {int((y - MARGIN) // (TILE * CH)), int((y + MARGIN) // (TILE * CH))}:
                    out[(i, j)].append(it)
        return out
    by = dict(trees=bucket(trees, lambda t: t[:2]), props=bucket(props, lambda t: t[:2]), labels=bucket(labels, lambda t: t[:2]),
              walls_up=bucket(walls_up, lambda l: l[0]), walls_down=bucket(walls_down, lambda l: l[0]),
              decks=bucket(decks, lambda d: d[2][:2]), pillars=bucket(pillars, lambda d: d[:2]), fixed=bucket(fixed, lambda d: (d[0].centroid.x, d[0].centroid.y)))
    jobs = []
    for ty in range(th):
        for tx in range(tw):
            area = box(tx * TILE * CH - MARGIN, ty * TILE * CH - MARGIN, (tx + 1) * TILE * CH + MARGIN, (ty + 1) * TILE * CH + MARGIN)
            if only:
                q = [*xy(only[1], only[0]), *xy(only[3], only[2])]
                if not area.intersects(box(min(q[0], q[2]), min(q[1], q[3]), max(q[0], q[2]), max(q[1], q[3]))):
                    continue
            wide = area.buffer(900, join_style=2)
            mid = area.centroid
            near = sorted(centres, key=lambda a: math.hypot(a[0] - mid.x, a[1] - mid.y) * math.sqrt(a[2]))
            T = dict(at=(tx, ty), w=W, h=H, untraced_west_of=xy(18.55, 73.735)[0], centres=near[:14], cover=os.path.join(work, "cover.npy"),
                     edges=[on_ground[int(i)] for i in etree.query(wide, predicate="intersects")],
                     buildings=[blds[int(i)] for i in b_tree.query(area, predicate="intersects")],
                     areas={k: clipped(ground[k], a_tree[k], area) if k in a_tree else [] for k in ground},
                     no_build=clipped(no_build, n_tree, area),
                     rails=[l for i in r_tree.query(area, predicate="intersects") for l in lines(rails[int(i)].intersection(area))],
                     **{k: v[(tx, ty)] for k, v in by.items()})
            path = os.path.join(work, f"tile_{tx}_{ty}.pkl")
            with open(path, "wb") as f:
                pickle.dump(T, f, protocol=5)
            jobs.append(path)
    log("tiles to build", len(jobs))
    index = np.zeros((ny, nx, 6), dtype="<i4")
    totals = collections.Counter()
    off = 0
    # written beside the old one and swapped in at the end, so a failed build leaves the game working
    part = os.path.join(OUT, "squares.bin.part")
    with open(part, "wb") as f, multiprocessing.Pool(min(18, os.cpu_count() or 4), maxtasksperchild=12) as pool:
        f.write(struct.pack("<4s2i", b"TCS2", nx, ny))
        f.write(index.tobytes())
        for k, (blocks, stats) in enumerate(pool.imap_unordered(tiles.build, jobs)):
            totals.update(stats)
            for cx, cy, nv, ni, z, raw, text in blocks:
                index[cy, cx] = (off, len(z), nv, ni, len(text), raw)
                f.write(z); f.write(text)
                off += len(z) + len(text)
            if k % 60 == 0:
                log("  tile", k, "of", len(jobs))
        f.seek(12)
        f.write(index.tobytes())
    log("squares", round(off / 1e6, 1), "MB", dict(totals))
    # then into one small file per 800 m block, with an index in squares.bin (split_squares.py says why)
    import split_squares
    split_squares.split(part, OUT)


if __name__ == "__main__":
    main()
