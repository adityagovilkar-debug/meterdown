"""Turn the OpenStreetMap extract in cache/ into the files the game loads:

    data/city.json    road graph, buildings, trees, props, signals, landmarks, runs
    data/ground.bin   the painted ground, triangulated, one compressed block per 100 m square
    data/minimap.png  the whole map at 4 m per pixel

Needs Python with shapely, numpy and pillow. 10 game pixels = 1 metre, y points south.
Run:  python build_city.py
"""
import collections, json, math, os, random, struct, time, zlib
import numpy as np
import shapely
from shapely import affinity
from shapely.geometry import LineString, MultiPolygon, Point, Polygon, box
from shapely.ops import unary_union
from shapely.strtree import STRtree
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "data")
LAT_TOP, LAT_BOT, LON_L, LON_R = 18.5400, 18.4920, 73.8300, 73.8820
PX = 10.0                       # pixels per metre
KX = 111320.0 * math.cos(math.radians((LAT_TOP + LAT_BOT) / 2)) * PX
KY = 110650.0 * PX
W, H = (LON_R - LON_L) * KX, (LAT_TOP - LAT_BOT) * KY
CH = 1000                       # chunk size in pixels
FLOOR = 18                      # drawn height of one floor, in pixels
rnd = random.Random(411)
BOUNDS = box(0, 0, W, H)
t0 = time.time()


def log(*a):
    print(f"[{time.time() - t0:6.1f}s]", *a, flush=True)


def xy(lat, lon):
    return ((lon - LON_L) * KX, (LAT_TOP - lat) * KY)


def load(name):
    return json.load(open(os.path.join(HERE, "cache", name), encoding="utf8"))["elements"]


def polys(g):
    if g is None or g.is_empty:
        return []
    if g.geom_type == "Polygon":
        return [g]
    return [p for p in getattr(g, "geoms", []) for p in polys(p)]


def lines(g):
    if g is None or g.is_empty:
        return []
    if g.geom_type in ("LineString", "LinearRing"):
        return [g]
    return [p for q in getattr(g, "geoms", []) for p in lines(q)]


def el_polys(e):
    """Polygon(s) of an OSM way or multipolygon relation."""
    if e["type"] == "way":
        g = e.get("geometry") or []
        if len(g) < 4 or g[0] != g[-1]:
            return []
        p = Polygon([xy(q["lat"], q["lon"]) for q in g])
        return polys(p if p.is_valid else p.buffer(0))
    rings = {"outer": [], "inner": []}
    for m in e.get("members", []):
        if m.get("geometry") and m.get("role") in rings:
            pts = [xy(q["lat"], q["lon"]) for q in m["geometry"] if q]
            if len(pts) >= 2:
                rings[m["role"]].append(LineString(pts))
    out = []
    for role in ("outer", "inner"):
        if rings[role]:
            out.append(unary_union(list(shapely.polygonize([unary_union(rings[role])]).geoms)))
        else:
            out.append(None)
    if out[0] is None:
        return []
    return polys(out[0].difference(out[1]) if out[1] is not None else out[0])


# --- 1. roads ---------------------------------------------------------------------------------

CLASS = {"trunk": 0, "primary": 1, "secondary": 2, "tertiary": 3, "residential": 4, "unclassified": 4,
         "living_street": 5, "service": 6}
WIDTH_OW = [9.5, 9.5, 8.5, 7.5, 5.6, 4.8, 4.0]       # metres, one-way / two-way defaults per class
WIDTH_TW = [14.0, 13.0, 12.0, 9.0, 6.4, 5.0, 4.0]
MIN_W = [7.5, 7.5, 7.0, 5.6, 4.4, 3.8, 3.2]
FOOT = [2.4, 2.4, 2.2, 1.8, 1.0, 0.6, 0.0]
RENAME = {
    "Gopal Krushna Gokhale Path": ("FC Road", "फर्ग्युसन रस्ता"),
    "Jangli Maharaj Path": ("JM Road", "जंगली महाराज रस्ता"),
    "Laxmi Path": ("Laxmi Road", "लक्ष्मी रस्ता"),
    "Lokmanya Tilak Marg": ("Tilak Road", "टिळक रस्ता"),
    "Lalbahadur Shashtri Marg": ("LBS Road", "लालबहादूर शास्त्री रस्ता"),
    "Mahatma Gandhi Marg": ("MG Road", "महात्मा गांधी रस्ता"),
    "Jagannath Shankarsheth Marg": ("Shankarsheth Road", "शंकरशेठ रस्ता"),
    "R. B. Kumthekar Marg": ("Kumthekar Road", "कुमठेकर रस्ता"),
    "Bhandarkar Path": ("Bhandarkar Road", "भांडारकर रस्ता"),
    "Jawaharlal Nehru Marg": ("Nehru Road", "नेहरू रस्ता"),
    "Ganesh Path": ("Ganesh Road", "गणेश रस्ता"),
    "Shivaji Road": ("Shivaji Road", "शिवाजी रस्ता"),
    "Satara Road": ("Satara Road", "सातारा रस्ता"),
}

raw = load("roads.json")
ways = []
for e in raw:
    t = e["tags"]
    hw = t["highway"]
    link = hw.endswith("_link")
    base = hw[:-5] if link else hw
    if base not in CLASS or "geometry" not in e or t.get("area") == "yes":
        continue
    if base == "service" and t.get("access") in ("no", "private") and t.get("bridge"):
        continue
    ow = t.get("oneway")
    if ow is None and t.get("junction") in ("roundabout", "circular"):
        ow = "yes"
    ids = list(e["nodes"])
    pts = [xy(g["lat"], g["lon"]) for g in e["geometry"]]
    if ow == "-1":
        ids.reverse(); pts.reverse(); ow = "yes"
    try:
        layer = int(t.get("layer", "0"))
    except ValueError:
        layer = 0
    if layer == 0 and t.get("bridge") not in (None, "no"):
        layer = 1
    if layer == 0 and t.get("tunnel") not in (None, "no"):
        layer = -1
    try:
        lanes = int(t.get("lanes", "0"))
    except ValueError:
        lanes = 0
    nm = t.get("name", "")
    en, mr = RENAME.get(nm, (nm, t.get("name:mr", "")))
    ways.append(dict(ids=ids, pts=pts, cls=CLASS[base], link=link, ow=ow == "yes", layer=layer, lanes=lanes,
                     name=en, mr=mr, line=LineString(pts) if len(pts) > 1 else None,
                     bridge=t.get("bridge") not in (None, "no")))
ways = [w for w in ways if w["line"] is not None and w["line"].length > 1]
log("ways", len(ways))

# Everything in the game is on one level. Flyovers and underpasses that cross another road are dropped;
# river bridges stay, and simply meet the riverbed road below them as a level crossing.
main = [w for w in ways if w["cls"] < 6]
tree = STRtree([w["line"] for w in main])
dropped = set()
joins = collections.defaultdict(list)
for i, w in enumerate(main):
    if w["layer"] == 0:
        continue
    mine = {p: True for p in w["pts"]}
    is_bridge = w["layer"] > 0 and ("Bridge" in w["name"] or "Pul" in w["name"])
    for j in tree.query(w["line"], predicate="intersects"):
        o = main[int(j)]
        if j == i or j in dropped or o["layer"] == w["layer"]:
            continue
        shared = [Point(p) for p in o["pts"] if p in mine]
        x = w["line"].intersection(o["line"])
        pts = [x] if x.geom_type == "Point" else list(getattr(x, "geoms", [x]))
        pts = [p for p in pts if p.geom_type == "Point" and all(p.distance(s) > 2 for s in shared)]
        if pts and is_bridge:
            for p in pts:
                key = f"x{i}-{j}-{p.x:.0f}"
                joins[i].append((key, (p.x, p.y))); joins[int(j)].append((key, (p.x, p.y)))
        elif pts:
            dropped.add(i)
            break
for i, js in joins.items():
    w = main[i]
    for key, p in js:
        d = w["line"].project(Point(p))
        k = next((k for k in range(1, len(w["pts"])) if w["line"].project(Point(w["pts"][k])) >= d), len(w["pts"]) - 1)
        w["ids"].insert(k, key); w["pts"].insert(k, p)
        w["line"] = LineString(w["pts"])
wounds = set()
for i in dropped:
    wounds.add(main[i]["ids"][0]); wounds.add(main[i]["ids"][-1])
log("grade-separated ways dropped:", len(dropped), sorted({main[i]["name"] or "?" for i in dropped}))
keep = [w for i, w in enumerate(main) if i not in dropped]

# Ramps that led only to a dropped flyover are now stubs: prune them back to the last real junction.
changed = True
while changed:
    changed = False
    deg = collections.Counter()
    for w in keep:
        for n in w["ids"]:
            deg[n] += 1
        deg[w["ids"][0]] += 0
    nxt = []
    for w in keep:
        a, b = w["ids"][0], w["ids"][-1]
        stub = (a in wounds and deg[a] == 1) or (b in wounds and deg[b] == 1)
        if stub and (w["ow"] or w["link"]) and w["cls"] <= 3:
            wounds.add(a); wounds.add(b); changed = True
        else:
            nxt.append(w)
    keep = nxt
service = [w for w in ways if w["cls"] == 6 and w["layer"] == 0 and w["line"].length > 250]
log("road ways kept", len(keep), "+ service", len(service))

# Split at shared nodes into graph edges.
use = collections.Counter()
for w in keep:
    for n in w["ids"]:
        use[n] += 1
    use[w["ids"][0]] += 1; use[w["ids"][-1]] += 1
node_id, node_xy, border = {}, [], set()


def nid(key, p):
    if key not in node_id:
        node_id[key] = len(node_xy)
        node_xy.append(p)
    return node_id[key]


edges = []
seen = set()
for wi, w in enumerate(keep):
    run_ids, run_pts = [w["ids"][0]], [w["pts"][0]]
    parts = []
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
        for k, seg in enumerate(lines(ln.intersection(BOUNDS))):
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
            edges.append(dict(a=na, b=nb, line=seg.simplify(1.5), cls=w["cls"], ow=w["ow"], lanes=w["lanes"],
                              link=w["link"], name=w["name"], mr=w["mr"], bridge=w["bridge"]))
log("graph:", len(node_xy), "nodes", len(edges), "edges")

# --- 2. how wide is each road really? ------------------------------------------------------------

blds = []
for e in load("buildings.json"):
    t = e["tags"]
    if t["building"] in ("roof", "bridge") or t.get("layer", "0").startswith("-"):
        continue
    for p in el_polys(e):
        p = Polygon(p.exterior).simplify(3)
        if p.is_valid and p.area > 900 and p.intersects(BOUNDS):
            blds.append((p, t))
log("buildings", len(blds))
btree = STRtree([b[0] for b in blds])


def samples(line, step=100, skip=80):
    n = line.length
    if n <= 2 * skip:
        return [line.interpolate(n / 2)]
    k = max(1, int((n - 2 * skip) / step))
    return [line.interpolate(skip + (n - 2 * skip) * i / k) for i in range(k + 1)]


def clearance(line):
    d = []
    for p in samples(line):
        near = btree.query_nearest(p, max_distance=160)
        d.append(min([blds[i][0].distance(p) for i in near] or [160]))
    d.sort()
    return d[int(len(d) * 0.3)] / PX


for e in edges:
    c = e["cls"]
    if e["lanes"] and e["cls"] <= 3:
        n = e["lanes"]
        w = max(n * 3.5 + 1.5, MIN_W[c]) if e["ow"] else max(n * 3.6 + 1.5, WIDTH_TW[c] - 1.5)
    else:
        w = WIDTH_OW[c] if e["ow"] else WIDTH_TW[c]
    if e["link"]:
        w = min(w, 7.0)
    cl = clearance(e["line"])
    w = max(MIN_W[c], min(w, 2 * cl - 1.2))
    e["w"] = w * PX
    e["fp"] = max(1.3 if c <= 3 else 0.6, min(FOOT[c], cl - w / 2)) * PX

# Two carriageways of one road run side by side: shrink them so a divider fits between.
etree = STRtree([e["line"] for e in edges])
for i, e in enumerate(edges):
    if e["cls"] > 3 or not e["ow"]:
        continue
    gaps = []
    for p in samples(e["line"]):
        s = e["line"].project(p)
        q = e["line"].interpolate(min(s + 20, e["line"].length)); r = e["line"].interpolate(max(s - 20, 0))
        ux, uy = q.x - r.x, q.y - r.y
        L = math.hypot(ux, uy) or 1
        best = None
        for j in etree.query(p.buffer(160)):
            o = edges[j]
            if j == i or o["cls"] > 3 or not o["ow"] or {o["a"], o["b"]} & {e["a"], e["b"]}:
                continue
            d = o["line"].distance(p)
            if 25 < d < 160:
                so = o["line"].project(p)
                a = o["line"].interpolate(min(so + 20, o["line"].length)); b = o["line"].interpolate(max(so - 20, 0))
                vx, vy = a.x - b.x, a.y - b.y
                M = math.hypot(vx, vy) or 1
                if abs(ux * vx + uy * vy) / (L * M) > 0.94:
                    best = d if best is None else min(best, d)
        if best:
            gaps.append(best)
    if gaps:
        gaps.sort()
        g = gaps[len(gaps) // 3]
        e["w"] = max(55.0, min(e["w"], g - 12))
        e["fp"] = min(e["fp"], 18)
log("widths done")

# The part of the network you can drive round and round (one-ways respected); traffic uses only that.
adj, radj = collections.defaultdict(list), collections.defaultdict(list)
for e in edges:
    a, b = e["a"], e["b"]
    a2 = -1 if a in border else a
    b2 = -1 if b in border else b
    adj[a2].append(b2); radj[b2].append(a2)
    if not e["ow"]:
        adj[b2].append(a2); radj[a2].append(b2)


def reach(g, s):
    out, st = {s}, [s]
    while st:
        for v in g[st.pop()]:
            if v not in out:
                out.add(v); st.append(v)
    return out


start = min(range(len(node_xy)), key=lambda n: math.dist(node_xy[n], xy(18.5157, 73.8563)))
best = set()
for s in [start, -1] + rnd.sample(range(len(node_xy)), 12):
    c = reach(adj, s) & reach(radj, s)
    if len(c) > len(best):
        best = c
for e in edges:
    a = -1 if e["a"] in border else e["a"]
    b = -1 if e["b"] in border else e["b"]
    e["t"] = a in best and b in best
log("traffic network:", len(best), "nodes,", sum(e["t"] for e in edges), "of", len(edges), "edges,",
    round(sum(e["line"].length for e in edges if e["t"]) / PX / 1000, 1), "km")

# --- 3. solid things: buildings, water, fort walls ---------------------------------------------------

road_shapes = [e["line"].buffer(e["w"] / 2, quad_segs=5) for e in edges]
foot_shapes = [e["line"].buffer(e["w"] / 2 + e["fp"], quad_segs=5) for e in edges]
keep_out = [e["line"].buffer(e["w"] / 2 + min(e["fp"], 10), quad_segs=3) for e in edges]
serv_shapes = [w["line"].intersection(BOUNDS).buffer(20, quad_segs=3) for w in service]
ktree, stree, rtree = STRtree(keep_out), STRtree(serv_shapes), STRtree(road_shapes)

areas = load("areas.json")
points = load("points.json")
worship = [Point(xy(p["lat"], p["lon"])) for p in points if p["tags"].get("amenity") == "place_of_worship"
           and p["tags"].get("religion", "hindu") == "hindu"]
wtree = STRtree(worship)

# style: 0 terrace, 1 tiled wada, 2 tin sheet, 3 big shed, 4 stone fort, 5 temple, 6 civic stone, 7 glass/commercial
OLD_CITY = Polygon([xy(*p) for p in ((18.5245, 73.8535), (18.5240, 73.8685), (18.5130, 73.8700), (18.5040, 73.8640),
                                     (18.5050, 73.8500), (18.5115, 73.8440), (18.5200, 73.8475))])
CAMP = Polygon([xy(*p) for p in ((18.5240, 73.8720), (18.5240, 73.8820), (18.5050, 73.8820), (18.5100, 73.8700))])


def style_of(p, t):
    kind, name = t["building"], t.get("name", "")
    area = p.area / PX / PX
    c = p.centroid
    try:
        lv = int(float(t.get("building:levels", "0")))
    except ValueError:
        lv = 0
    if kind == "temple" or "Mandir" in name or (area < 260 and len(wtree.query(p, predicate="intersects"))):
        return 5, 2
    if "Wada" in name or "Mandai" in name or kind in ("college", "civic", "public") or "Court" in name:
        return 6, lv or 2
    if kind in ("train_station", "warehouse", "industrial", "hangar", "transportation") or area > 3500:
        return 3, lv or 2
    if kind in ("commercial", "office", "retail", "hotel", "hospital") or lv >= 6:
        return 7, lv or rnd.randint(3, 7)
    if area < 35:
        return 2, 1
    old, camp = OLD_CITY.contains(c), CAMP.contains(c)
    r = rnd.random()
    if old and area < 420 and r < 0.42 or camp and r < 0.34 or r < 0.07:
        return 1, lv or rnd.choice((1, 2, 2, 3))
    if area < 130 and r < (0.62 if old or camp else 0.4):
        return 2, lv or rnd.choice((1, 1, 2))
    if area < 130:
        return 0, lv or rnd.choice((1, 2, 2, 3))
    if area < 420:
        return 0, lv or rnd.choice((2, 3, 3, 4, 5))
    return rnd.choice((0, 0, 7)), lv or rnd.choice((3, 4, 5, 5, 6))


water = []
for e in areas:
    if e["tags"].get("natural") == "water":
        water += el_polys(e)
    elif e["tags"].get("waterway") == "canal" and e["type"] == "way" and "tunnel" not in e["tags"]:
        water += polys(LineString([xy(g["lat"], g["lon"]) for g in e["geometry"]]).buffer(25, quad_segs=2))
water = unary_union([w.buffer(0) for w in water]).intersection(BOUNDS).simplify(4)
log("water area (ha)", round(water.area / PX / PX / 10000, 1))

solids = []          # (polygon, style, floors)
for p, t in blds:
    hit = ktree.query(p, predicate="intersects")
    if len(hit):
        p = p.difference(unary_union([keep_out[i] for i in hit]))
    hit = stree.query(p, predicate="intersects")
    if len(hit):
        p = p.difference(unary_union([serv_shapes[i] for i in hit]))
    for q in polys(p):
        q = Polygon(q.exterior).simplify(3)
        if q.area < 1400 or not q.is_valid or q.buffer(-9).is_empty or water.contains(q.centroid):
            continue
        s, f = style_of(q, t)
        solids.append((q, s, min(f, 9)))
fort = next(e for e in areas if e["tags"].get("historic") == "fort")
fp = el_polys(fort)[0]
fp = fp.difference(unary_union([keep_out[i] for i in ktree.query(fp, predicate="intersects")] or [Point(0, 0)]))
fp = max(polys(fp), key=lambda q: q.area)
solids = [s for s in solids if not fp.contains(s[0].centroid)]
# Shaniwar Wada: a curtain wall with bastions, and gaps where the gates are.
ring = fp.difference(fp.buffer(-45, join_style=2))
gates = [Point(xy(p["lat"], p["lon"])) for p in points if p["tags"].get("historic") == "city_gate"]
for g in gates:
    ring = ring.difference(fp.exterior.interpolate(fp.exterior.project(g)).buffer(62))
fort_parts = polys(ring)
corners = list(fp.simplify(60).exterior.coords)[:-1]
towers = [(c, 58) for c in corners]
for g in gates:                        # a pair of bastions on the wall line, either side of each gate
    rim_ = fp.exterior
    d = rim_.project(g)
    for o in (-78, 78):
        q = rim_.interpolate((d + o) % rim_.length)
        towers.append(((q.x, q.y), 40))
for c, r in towers:
    b = Point(c).buffer(r, quad_segs=3)
    b = b.difference(unary_union([keep_out[i] for i in ktree.query(b, predicate="intersects")] or [Point(0, 0)]))
    fort_parts += polys(b)
for q in polys(unary_union(fort_parts)):
    if q.interiors:                    # no holes allowed: cut the ring in two
        x0, y0, x1, y1 = q.bounds
        mid = (x0 + x1) / 2
        for half in (box(x0, y0, mid, y1), box(mid, y0, x1, y1)):
            solids += [(Polygon(r.exterior), 4, 3) for r in polys(q.intersection(half))]
    else:
        solids.append((q, 4, 3))

# Fill the gaps. Not every shed and back room is on the map, but in the city there are no empty plots:
# add small low buildings, square to the nearest road, wherever one fits.
no_build = [g for e in areas for g in (el_polys(e) if e["tags"].get("leisure") or e["tags"].get("landuse") in
            ("grass", "recreation_ground", "cemetery", "farmland", "railway", "military", "village_green")
            or e["tags"].get("natural") in ("water", "wood", "scrub") or e["tags"].get("railway") == "platform"
            or e["tags"].get("amenity") in ("parking", "bus_station", "fuel", "college", "school", "university") else [])]
no_build += [LineString([xy(g["lat"], g["lon"]) for g in e["geometry"]]).buffer(70) for e in areas
             if e["tags"].get("railway") == "rail" and e["type"] == "way"]
no_build.append(fp.buffer(60))
ntree2 = STRtree(no_build)
taken = collections.defaultdict(list)
for q, s, f in solids:
    x0, y0, x1, y1 = q.bounds
    for i in range(int(x0 // 200), int(x1 // 200) + 1):
        for j in range(int(y0 // 200), int(y1 // 200) + 1):
            taken[(i, j)].append(q)
added = 0
for gx in range(80, int(W) - 80, 62):
    for gy in range(80, int(H) - 80, 62):
        x, y = gx + rnd.uniform(-26, 26), gy + rnd.uniform(-26, 26)
        pt = Point(x, y)
        old = OLD_CITY.contains(pt) or CAMP.contains(pt)
        if rnd.random() > (0.95 if old else 0.5) or len(ntree2.query(pt, predicate="intersects")):
            continue
        j = etree.nearest(pt)
        d = edges[j]["line"].distance(pt)
        if d > (900 if old else 420) or water.distance(pt) < 140:
            continue
        l = edges[j]["line"]; s_ = l.project(pt)
        a = l.interpolate(max(0, s_ - 5)); b = l.interpolate(min(l.length, s_ + 5))
        ang = math.degrees(math.atan2(b.y - a.y, b.x - a.x))
        near_ = [q for q in taken[(int(x // 200), int(y // 200))]]
        for i in (-1, 0, 1):
            for k in (-1, 0, 1):
                if i or k: near_ += taken[(int(x // 200) + i, int(y // 200) + k)]
        for sz in ((rnd.uniform(62, 120), rnd.uniform(52, 90)), (rnd.uniform(40, 62), rnd.uniform(34, 52))):
            b = affinity.rotate(box(x - sz[0] / 2, y - sz[1] / 2, x + sz[0] / 2, y + sz[1] / 2), ang)
            if any(q.distance(b) < 9 for q in near_) or len(ktree.query(b, predicate="intersects")) or len(stree.query(b, predicate="intersects")):
                continue
            r = rnd.random()
            st = 2 if r < 0.40 else (1 if r < (0.68 if old else 0.48) else 0)
            solids.append((b, st, rnd.choice((1, 1, 2, 2, 3) if old else (1, 1, 2))))
            x0, y0, x1, y1 = b.bounds
            for i in range(int(x0 // 200), int(x1 // 200) + 1):
                for k in range(int(y0 // 200), int(y1 // 200) + 1):
                    taken[(i, k)].append(b)
            added += 1
            break
log("infill buildings", added)

# Long buildings are cut into chunk-sized pieces so they load with the ground around them.
cut = []
for q, s, f in solids:
    x0, y0, x1, y1 = q.bounds
    if max(x1 - x0, y1 - y0) > 700:
        for i in range(int(x0 // 600), int(x1 // 600) + 1):
            for j in range(int(y0 // 600), int(y1 // 600) + 1):
                cut += [(Polygon(r.exterior), s, f) for r in polys(q.intersection(box(i * 600, j * 600, i * 600 + 600, j * 600 + 600)))
                        if r.area > 900]
    else:
        cut.append((q, s, f))
solids = cut
log("solid buildings", len(solids), collections.Counter(s[1] for s in solids))
sol_tree = STRtree([s[0] for s in solids])
all_foot = unary_union(foot_shapes)
water_solid = water.difference(all_foot.buffer(2)).buffer(0).simplify(3)
log("road union done")

# --- 4. trees and street furniture --------------------------------------------------------------------


def free(x, y, r, road_gap=0):
    p = Point(x, y)
    if not (60 < x < W - 60 and 60 < y < H - 60):
        return False
    b = p.buffer(r, quad_segs=2)
    if len(sol_tree.query(b, predicate="intersects")) or water.distance(p) < r:
        return False
    return not any(road_shapes[i].distance(p) < road_gap for i in rtree.query(p.buffer(road_gap + 1)))


green, sport, ballast, parking, rail_lines = [], [], [], [], []
for e in areas:
    t = e["tags"]
    if t.get("leisure") in ("park", "garden", "playground") or t.get("landuse") in ("grass", "recreation_ground", "cemetery", "farmland", "village_green") \
            or t.get("natural") in ("wood", "scrub"):
        green += el_polys(e)
    elif t.get("leisure") in ("pitch", "stadium", "track", "sports_centre"):
        sport += el_polys(e)
    elif t.get("landuse") == "railway":
        ballast += el_polys(e)
    elif t.get("amenity") in ("parking", "bus_station", "fuel", "motorcycle_parking"):
        parking += el_polys(e)
    if t.get("railway") == "rail" and e["type"] == "way":
        rail_lines.append(LineString([xy(g["lat"], g["lon"]) for g in e["geometry"]]).intersection(BOUNDS))

trees = []
tgrid = collections.defaultdict(list)


def add_tree(x, y, r):
    k = (int(x // 60), int(y // 60))
    for i in (-1, 0, 1):
        for j in (-1, 0, 1):
            for (a, b, c) in tgrid[(k[0] + i, k[1] + j)]:
                if math.hypot(a - x, b - y) < (r + c) * 0.7:
                    return
    tgrid[k].append((x, y, r)); trees.append((x, y, r))


for p in points:
    if p["tags"].get("natural") == "tree":
        x, y = xy(p["lat"], p["lon"])
        if free(x, y, 6, 3):
            add_tree(x, y, rnd.uniform(24, 44))
for e in edges:
    if e["cls"] > 4 or OLD_CITY.contains(e["line"].centroid) and e["cls"] > 2:
        continue
    step = {0: 150, 1: 130, 2: 130, 3: 130, 4: 200}[e["cls"]]
    d = rnd.uniform(20, step)
    while d < e["line"].length - 40:
        a, b = e["line"].interpolate(d), e["line"].interpolate(d + 5)
        n = math.hypot(b.x - a.x, b.y - a.y) or 1
        for side in (-1, 1):
            if rnd.random() < 0.55:
                off = side * (e["w"] / 2 + max(9, e["fp"] * 0.75))
                x, y = a.x - (b.y - a.y) / n * off, a.y + (b.x - a.x) / n * off
                if free(x, y, 5, 5):
                    add_tree(x, y, rnd.uniform(22, 42))
        d += step * rnd.uniform(0.6, 1.5)
gtree = STRtree(green)
log("street trees", len(trees))
for gx in range(60, int(W) - 60, 95):
    for gy in range(60, int(H) - 60, 95):
        x, y = gx + rnd.uniform(-40, 40), gy + rnd.uniform(-40, 40)
        park = len(gtree.query(Point(x, y), predicate="intersects")) > 0
        if rnd.random() < (0.55 if park else 0.2) and free(x, y, 14, 22):
            add_tree(x, y, rnd.uniform(24, 46))
log("all trees", len(trees))

# props: 0 parked scooter, 1 handcart, 2 tea stall, 3 bus stop, 4 parked rickshaw, 5 bin, 6 transformer
props = []
mesh_marks = collections.defaultdict(list)       # material -> polygons drawn on top of the asphalt
potholes, breakers = [], []
deg = collections.Counter()
for e in edges:
    deg[e["a"]] += 1; deg[e["b"]] += 1


def at(line, d):
    a = line.interpolate(max(0, d - 3)); b = line.interpolate(min(line.length, d + 3)); c = line.interpolate(d)
    n = math.hypot(b.x - a.x, b.y - a.y) or 1
    return c.x, c.y, (b.x - a.x) / n, (b.y - a.y) / n


def quad(cx, cy, ux, uy, half_len, half_w):
    nx, ny = -uy, ux
    return Polygon([(cx + ux * half_len * i + nx * half_w * j, cy + uy * half_len * i + ny * half_w * j)
                    for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1))])


ASPHALT_MARK, YELLOW, BREAKER, HOLE, PATCH, MANHOLE = 9, 10, 17, 15, 23, 24
for e in edges:
    ln, c, w = e["line"], e["cls"], e["w"]
    L = ln.length
    near_a = 60 if deg[e["a"]] > 2 else 0
    near_b = 60 if deg[e["b"]] > 2 else 0
    # lane paint
    if c <= 3 and L > near_a + near_b + 60:
        if e["ow"]:
            n = max(1, round(w / 34))
            offs = [w * (k / n - 0.5) for k in range(1, n)]
        else:
            offs = [0.0]
        d = near_a + 10
        while d < L - near_b - 30:
            x, y, ux, uy = at(ln, d + 12)
            for o in offs:
                mesh_marks[ASPHALT_MARK].append(quad(x - uy * o, y + ux * o, ux, uy, 13, 0.8))
            d += 62
    # worn patches, manholes, potholes
    d = rnd.uniform(20, 300)
    while d < L - 20:
        x, y, ux, uy = at(ln, d)
        o = rnd.uniform(-0.4, 0.4) * w
        r = rnd.random()
        px, py = x - uy * o, y + ux * o
        if r < 0.45:
            mesh_marks[PATCH].append(quad(px, py, ux, uy, rnd.uniform(10, 34), rnd.uniform(5, 13)))
        elif r < 0.62:
            mesh_marks[MANHOLE].append(Point(px, py).buffer(3.4, quad_segs=3))
        elif r < (0.8 if c < 3 else 0.98):
            s = rnd.uniform(4, 9.5)
            pts = [(px + math.cos(k / 9 * math.tau) * s * rnd.uniform(0.7, 1.25), py + math.sin(k / 9 * math.tau) * s * rnd.uniform(0.6, 1.0)) for k in range(9)]
            mesh_marks[HOLE].append(Polygon(pts).buffer(0))
            potholes.append((px, py, s))
        d += rnd.uniform(60, 420)
    # speed breakers on the smaller roads
    if c in (3, 4) and L > 700:
        d = rnd.uniform(200, 450)
        while d < L - 200:
            x, y, ux, uy = at(ln, d)
            mesh_marks[BREAKER].append((quad(x, y, ux, uy, 4.5, w / 2 - 1), ux, uy, x, y))
            breakers.append((x, y, ux, uy, w / 2))
            d += rnd.uniform(900, 2000)
    # parked scooters in rows, half on the footpath
    if c <= 5 and L > 160:
        d = near_a + rnd.uniform(20, 160)
        dens = 1.0 if OLD_CITY.contains(ln.centroid) or CAMP.contains(ln.centroid) else 0.55
        while d < L - near_b - 70:
            if rnd.random() < dens * (0.75 if c in (2, 3) else 0.5):
                side = rnd.choice((-1, 1))
                k = rnd.randint(3, 9)
                lean = rnd.uniform(-0.3, 0.3)
                for m in range(k):
                    dd = d + m * 9
                    if dd > L - near_b - 30:
                        break
                    x, y, ux, uy = at(ln, dd)
                    o = side * (w / 2 + min(e["fp"], 8) - 2)
                    sx, sy = x - uy * o, y + ux * o
                    if len(sol_tree.query(Point(sx, sy).buffer(5), predicate="intersects")) == 0 and \
                            not any(road_shapes[i].distance(Point(sx, sy)) < 0.1 and edges[i] is not e and edges[i]["cls"] < 5
                                    for i in rtree.query(Point(sx, sy))):
                        props.append((0, sx, sy, math.atan2(uy, ux) + side * math.pi / 2 + lean))
                d += k * 9
            elif rnd.random() < 0.22:
                side = rnd.choice((-1, 1))
                x, y, ux, uy = at(ln, d)
                o = side * (w / 2 + min(e["fp"], 12) - 1)
                sx, sy = x - uy * o, y + ux * o
                if len(sol_tree.query(Point(sx, sy).buffer(9), predicate="intersects")) == 0:
                    props.append((rnd.choice((1, 1, 2, 4, 5, 5, 6)), sx, sy, math.atan2(uy, ux)))
            d += rnd.uniform(60, 260)
for p in points:
    t = p["tags"]
    if t.get("highway") == "bus_stop":
        q = Point(xy(p["lat"], p["lon"]))
        j = etree.nearest(q)
        e = edges[j]
        if e["line"].distance(q) < 200 and BOUNDS.contains(q):
            x, y, ux, uy = at(e["line"], e["line"].project(q))
            side = 1 if (q.x - x) * -uy + (q.y - y) * ux > 0 else -1
            o = side * (e["w"] / 2 + max(e["fp"] * 0.6, 9))
            props.append((3, x - uy * o, y + ux * o, math.atan2(uy, ux)))
    if "crossing" in t.get("highway", ""):
        q = Point(xy(p["lat"], p["lon"]))
        for j in etree.query(q.buffer(4)):
            e = edges[j]
            if e["cls"] > 4 or e["line"].distance(q) > 3:
                continue
            x, y, ux, uy = at(e["line"], e["line"].project(q))
            k = -e["w"] / 2 + 5
            while k < e["w"] / 2 - 3:
                mesh_marks[ASPHALT_MARK].append(quad(x - uy * k, y + ux * k, ux, uy, 14, 2.4))
                k += 10
            e.setdefault("zebra", []).append(round(e["line"].project(q)))
            break
log("props", len(props), "potholes", len(potholes), "breakers", len(breakers))

# --- 5. traffic signals -------------------------------------------------------------------------------

sig = [xy(p["lat"], p["lon"]) for p in points if "traffic_signals" in p["tags"].get("highway", "")]
clusters = []
for s in sig:
    for c in clusters:
        if any(math.dist(s, q) < 420 for q in c):
            c.append(s); break
    else:
        clusters.append([s])
signals = []
ntree = STRtree([Point(p) for p in node_xy])
for c in clusters:
    cx, cy = sum(p[0] for p in c) / len(c), sum(p[1] for p in c) / len(c)
    inner = [n for n in ntree.query(Point(cx, cy).buffer(330), predicate="intersects") if deg[n] >= 3]
    if not inner:
        continue
    nset = set(int(n) for n in inner)
    appr, base = [], None
    for i, e in enumerate(edges):
        if not e["t"] or e["cls"] > 3:
            continue
        for rev in (0, 1):
            if rev and e["ow"]:
                continue
            a, b = (e["b"], e["a"]) if rev else (e["a"], e["b"])
            if b in nset and a not in nset and e["line"].length > 150:
                back = max(46, max(x["w"] for x in edges if b in (x["a"], x["b"])) / 2 + 22)
                s = back if rev else e["line"].length - back
                x, y, ux, uy = at(e["line"], s)
                if rev: ux, uy = -ux, -uy
                ang = math.atan2(uy, ux)
                if base is None: base = ang
                grp = 0 if abs(math.cos(ang - base)) > 0.707 else 1
                half = e["w"] / 2
                # stop line across the side these vehicles use (keep left)
                o = 0 if e["ow"] else half / 2
                mesh_marks[ASPHALT_MARK].append(quad(x + uy * o, y - ux * o, ux, uy, 2, (half if e["ow"] else half / 2) - 2))
                appr.append([i, rev, round(s), grp, round(x + uy * (half + 6)), round(y - ux * (half + 6))])
    if len({a[3] for a in appr}) == 2:
        signals.append([round(cx), round(cy), appr])
log("signal junctions", len(signals))

# --- 6. the ground, square by square --------------------------------------------------------------------

M = dict(dust=0, paved=1, grass=2, pitch=3, water=4, foot=5, kerb=6, road=7, lane=8, shadow=11, ballast=12, rail=13,
         railing=18, yard=19, bank=20, gutter=25, sleeper=21, parking=22)
OPTS = dict(quad_segs=3)


def sweep(p, h):
    """Shadow of a building of drawn height h: the outline dragged south-east."""
    dx, dy = h * 0.52, h * 0.40
    c = np.asarray(p.exterior.coords)
    sh = c + (dx, dy)
    parts = [p, Polygon(sh)]
    for k in range(len(c) - 1):
        q = Polygon([c[k], c[k + 1], sh[k + 1], sh[k]])
        if q.area > 1:
            parts.append(q if q.is_valid else q.buffer(0))
    return unary_union(parts)


shadows = [sweep(p.simplify(6), f * FLOOR * (1.0 if s != 4 else 0.8)) for p, s, f in solids]
shadows += [Point(x + r * 0.45, y + r * 0.4).buffer(r * 0.95, quad_segs=2) for x, y, r in trees]
log("shadows", len(shadows))
rail_u = [l for g in rail_lines for l in lines(g)]
layers = [
    ("yard", [OLD_CITY, CAMP] + [p for e in areas if e["tags"].get("landuse") == "residential" for p in el_polys(e)]
             + [l.buffer(330) for l in (x["line"] for x in edges if x["cls"] <= 3)]),
    ("paved", [p for e in areas if e["tags"].get("landuse") in ("commercial", "retail", "industrial") for p in el_polys(e)]),
    ("grass", green), ("pitch", sport), ("parking", parking),
    ("ballast", ballast + [l.buffer(26, cap_style=2) for l in rail_u]),
    ("bank", polys(water.buffer(45))), ("water", polys(water)),
    ("foot", foot_shapes), ("lane", serv_shapes + [s for s, e in zip(road_shapes, edges) if e["cls"] >= 4]),
    ("road", [s for s, e in zip(road_shapes, edges) if e["cls"] < 4]),
]
lay = [(M[n], g, STRtree(g) if g else None) for n, g in layers]
mark_t = {m: ([x[0] if isinstance(x, tuple) else x for x in g], g) for m, g in mesh_marks.items()}
mark_t = {m: (g, raw_, STRtree(g)) for m, (g, raw_) in mark_t.items()}
shadow_tree = STRtree(shadows)
rail_tree = STRtree(rail_u)
footpath_tree = STRtree(foot_shapes)
water_parts = polys(water)
wp_tree = STRtree(water_parts)


def local(tree_, geoms, b):
    idx = tree_.query(b, predicate="intersects") if tree_ is not None else []
    return unary_union([geoms[i] for i in idx]) if len(idx) else None


def tri(mesh, g, mat, along=None):
    """Append geometry g as triangles; along(x, y) gives an extra per-vertex number for striped materials."""
    V, I, seen_ = mesh
    for p in polys(g):
        if p.area < 0.5:
            continue
        for q in shapely.constrained_delaunay_triangles(p).geoms:
            for c in q.exterior.coords[:3]:
                k = (round(c[0], 2), round(c[1], 2), mat)
                if k not in seen_ or along:
                    seen_[k] = len(V)
                    V.append((c[0], c[1], mat, along(c[0], c[1]) if along else 0.0))
                I.append(seen_[k])


def stroke(mesh, line, half, mat):
    """A thin line with running distance, for kerbs and rails."""
    V, I, _ = mesh
    c = np.asarray(line.coords)
    d = 0.0
    for k in range(len(c) - 1):
        ax, ay = c[k]; bx, by = c[k + 1]
        L = math.hypot(bx - ax, by - ay)
        if L < 0.3:
            continue
        nx, ny = -(by - ay) / L * half, (bx - ax) / L * half
        ex, ey = (bx - ax) / L * half * 0.4, (by - ay) / L * half * 0.4
        n = len(V)
        V += [(ax + nx - ex, ay + ny - ey, mat, d), (bx + nx + ex, by + ny + ey, mat, d + L),
              (bx - nx + ex, by - ny + ey, mat, d + L), (ax - nx - ex, ay - ny - ey, mat, d)]
        I += [n, n + 1, n + 2, n, n + 2, n + 3]
        d += L


def build_chunk(cx, cy):
    b = box(cx * CH, cy * CH, (cx + 1) * CH, (cy + 1) * CH)
    big = b.buffer(60, join_style=2)
    mesh = ([], [], {})
    road_u = main_u = None
    for mat, g, tr in lay:
        u = local(tr, g, big)
        if u is None:
            continue
        if mat in (M["road"], M["lane"]):
            road_u = u if road_u is None else unary_union([road_u, u])
            if mat == M["road"]:
                main_u = u
        u = u.intersection(b)
        if mat == M["road"] or mat == M["lane"] or mat == M["foot"]:
            u = u.simplify(0.7)
        tri(mesh, u, mat)
        if mat == M["ballast"]:
            for i in rail_tree.query(big, predicate="intersects"):
                l = rail_u[i].intersection(b)
                for s in lines(l):
                    stroke(mesh, s, 13, M["sleeper"])
                    for o in (-8, 8):
                        for q in lines(s.offset_curve(o)):
                            stroke(mesh, q, 1.1, M["rail"])
    if road_u is not None:
        wet = local(wp_tree, water_parts, big)
        foot_u = local(footpath_tree, foot_shapes, big)
        for m, (g, raw_, tr) in mark_t.items():
            for i in tr.query(b, predicate="intersects"):
                if m == BREAKER:
                    _, ux, uy, x, y = raw_[i]
                    tri(mesh, g[i].intersection(b), m, lambda X, Y: (X - x) * -uy + (Y - y) * ux + 500)
                else:
                    tri(mesh, g[i].intersection(b), m)
        rim = road_u.simplify(0.7).boundary.intersection(b)
        zone = main_u.buffer(1.6) if main_u is not None else Polygon()
        for l in lines(rim.difference(zone)):
            stroke(mesh, l, 1.1, M["gutter"])
        for l in lines(rim.intersection(zone)):
            stroke(mesh, l, 1.5, M["kerb"])
        if wet is not None and foot_u is not None:
            for l in lines(foot_u.boundary.intersection(wet).intersection(b)):
                stroke(mesh, l, 2.2, M["railing"])
    sh = local(shadow_tree, shadows, b)
    if sh is not None:
        tri(mesh, sh.intersection(b).simplify(1.0), M["shadow"])
    return mesh


nx, ny = math.ceil(W / CH), math.ceil(H / CH)
blobs, index = [], []
tot_v = 0
off = 0
for cy in range(ny):
    for cx in range(nx):
        V, I, _ = build_chunk(cx, cy)
        a = np.asarray(V, dtype=np.float32).reshape(-1, 4)
        pos = a[:, :2] - np.float32((cx * CH, cy * CH))
        data = pos.astype("<f4").tobytes() + a[:, 2:].astype("<f4").tobytes() + np.asarray(I, dtype="<i4").tobytes()
        z = zlib.compress(data, 9)
        index += [off, len(z), len(V), len(I)]
        blobs.append(z); off += len(z); tot_v += len(V)
    if cy % 10 == 0:
        log("ground row", cy, "of", ny)
with open(os.path.join(OUT, "ground.bin"), "wb") as f:
    f.write(struct.pack("<4sii", b"TCG1", nx, ny))
    f.write(np.asarray(index, dtype="<i4").tobytes())
    for z in blobs:
        f.write(z)
log("ground.bin", round(off / 1e6, 1), "MB,", tot_v, "vertices")

# --- 7. lists for the game ----------------------------------------------------------------------------


def flat(c, n=None):
    return [round(v) for p in (list(c) if n is None else list(c)[:n]) for v in p]


def by_chunk(items, pos):
    out = collections.defaultdict(list)
    for it in items:
        x, y = pos(it)
        out[f"{int(x // CH)},{int(y // CH)}"].append(it)
    return out


chunks = collections.defaultdict(lambda: {"b": [], "t": [], "p": [], "h": [], "k": [], "w": []})
for p, s, f in solids:
    p = Polygon([(round(x), round(y)) for x, y in p.exterior.coords])     # whole pixels can cross a thin corner
    if not p.is_valid:
        p = max(polys(p.buffer(0)), key=lambda g: g.area, default=Polygon())
        p = Polygon([(round(x), round(y)) for x, y in p.exterior.coords]) if not p.is_empty else p
    if p.is_empty or not p.is_valid or p.area < 400:
        continue
    q = shapely.geometry.polygon.orient(p, 1.0)
    c = q.centroid
    chunks[f"{int(c.x // CH)},{int(c.y // CH)}"]["b"].append([s, f, rnd.randint(0, 999)] + flat(q.exterior.coords[:-1]))
for x, y, r in trees:
    chunks[f"{int(x // CH)},{int(y // CH)}"]["t"] += [round(x), round(y), round(r), rnd.randint(0, 3)]
for k, x, y, a in props:
    if 0 < x < W and 0 < y < H:
        chunks[f"{int(x // CH)},{int(y // CH)}"]["p"] += [k, round(x), round(y), round(a, 2)]
for x, y, s in potholes:
    chunks[f"{int(x // CH)},{int(y // CH)}"]["h"] += [round(x), round(y), round(s, 1)]
for x, y, ux, uy, hw in breakers:
    chunks[f"{int(x // CH)},{int(y // CH)}"]["k"] += [round(x), round(y), round(ux, 3), round(uy, 3), round(hw)]
for cy in range(ny):
    for cx in range(nx):
        b = box(cx * CH, cy * CH, (cx + 1) * CH, (cy + 1) * CH)
        if water_solid.intersects(b):
            for p in polys(water_solid.intersection(b)):
                for q in shapely.constrained_delaunay_triangles(p).geoms if p.interiors else [p]:
                    if q.area > 60:
                        chunks[f"{cx},{cy}"]["w"].append(flat(q.exterior.coords[:-1]))

names, name_ix = [], {}
for e in edges:
    k = (e["name"], e["mr"])
    if k not in name_ix:
        name_ix[k] = len(names); names.append(list(k))
LAND = [
    ("Shaniwar Wada", "शनिवार वाडा", 18.51939, 73.85535), ("Lal Mahal", "लाल महाल", 18.5186, 73.8567),
    ("Kasba Ganpati", "कसबा गणपती", 18.51903, 73.85724), ("Dagdusheth Ganpati", "दगडूशेठ गणपती", 18.51639, 73.85608),
    ("Mandai", "महात्मा फुले मंडई", 18.51291, 73.8563), ("Tulshibaug", "तुळशीबाग", 18.51373, 73.8555),
    ("Vishrambaug Wada", "विश्रामबाग वाडा", 18.51383, 73.85335), ("City Post", "सिटी पोस्ट", 18.51548, 73.85672),
    ("Kelkar Museum", "केळकर संग्रहालय", 18.51076, 73.85451), ("Alka Talkies", "अलका टॉकीज", 18.51289, 73.84479),
    ("Cafe Good Luck", "कॅफे गुडलक", 18.5173, 73.84146), ("Vaishali", "वैशाली", 18.52085, 73.84122),
    ("Fergusson College", "फर्ग्युसन महाविद्यालय", 18.52407, 73.83883), ("Balgandharva", "बालगंधर्व रंगमंदिर", 18.52199, 73.84869),
    ("Sambhaji Udyan", "संभाजी उद्यान", 18.52056, 73.84713), ("Pataleshwar", "पाताळेश्वर", 18.52705, 73.85008),
    ("Omkareshwar", "ओंकारेश्वर", 18.51994, 73.8491), ("COEP", "सीओईपी", 18.5303, 73.8566),
    ("District Court", "जिल्हा न्यायालय", 18.52772, 73.85632), ("Pune Station", "पुणे स्टेशन", 18.52888, 73.87441),
    ("Sassoon Hospital", "ससून रुग्णालय", 18.52623, 73.87116), ("Vidhan Bhavan", "विधान भवन", 18.52544, 73.87954),
    ("Ohel David Synagogue", "लाल देऊळ", 18.51936, 73.8746), ("Swargate", "स्वारगेट", 18.50100, 73.85830),
    ("Sarasbaug", "सारसबाग", 18.50083, 73.85281), ("Parvati", "पर्वती", 18.4976, 73.84707),
    ("SP College", "स. प. महाविद्यालय", 18.50732, 73.84961), ("Garware College", "गरवारे महाविद्यालय", 18.51169, 73.83877),
    ("Nal Stop", "नळ स्टॉप", 18.50866, 73.8310), ("Appa Balwant Chowk", "अप्पा बळवंत चौक", 18.51646, 73.85386),
    ("Shivajinagar Station", "शिवाजीनगर स्टेशन", 18.53259, 73.85131), ("Narpatgiri Chowk", "नरपतगिरी चौक", 18.52267, 73.86747),
]
suburbs = [[p["tags"]["name"], p["tags"].get("name:mr", ""), *map(round, xy(p["lat"], p["lon"]))]
           for p in points if p["tags"].get("place") == "suburb"]
for s in suburbs:                       # two names are mistagged in the source
    s[1] = {"Guruwar Peth": "गुरुवार पेठ", "Shukrawar Peth": "शुक्रवार पेठ", "Mukund Nagar": "मुकुंदनगर"}.get(s[0], s[1])
RUNS = [
    ("First fare", "पहिली बोहनी", "Shaniwar Wada", 18.5200, 73.8547, "Mandai", 18.5131, 73.8568, "Short hop round the old city"),
    ("Peth to Swargate", "पेठ ते स्वारगेट", "Appa Balwant Chowk", 18.5164, 73.8538, "Swargate", 18.5012, 73.8581, "Down Shivaji Road, past Dagdusheth and Mandai"),
    ("College crowd", "कॉलेज कट्टा", "Cafe Good Luck", 18.5171, 73.8415, "Sancheti Chowk", 18.5301, 73.8518, "Up FC Road, past Vaishali and Fergusson"),
    ("Station by 9:40", "नऊ चाळीसची गाडी", "Deccan Gymkhana", 18.5160, 73.8414, "Pune Station", 18.5279, 73.8741, "Across the river, right through the city"),
    ("Camp cutting", "कॅम्प कटिंग", "Pune Station", 18.5277, 73.8735, "Swargate", 18.5012, 73.8581, "Camp lanes, then Shankarsheth Road"),
    ("End to end", "या टोकापासून त्या टोकापर्यंत", "Nal Stop", 18.5086, 73.8312, "Pune Station", 18.5279, 73.8741, "The long one. Bring nerve"),
]
runs = []
big_ix = [i for i, e in enumerate(edges) if e["t"] and e["cls"] <= 3]
big_tree = STRtree([edges[i]["line"] for i in big_ix])
for (n, mr, a, la, lo, b, lb, lob, note) in RUNS:
    ends = []
    for q in (Point(xy(la, lo)), Point(xy(lb, lob))):
        i = big_ix[big_tree.nearest(q)]
        e = edges[i]
        s = min(max(e["line"].project(q), 30), max(30, e["line"].length - 30))
        ends += [i, round(s)]
    runs.append([n, mr, a, b, note] + ends)
    print("   run:", n, "| from", edges[ends[0]]["name"], "| to", edges[ends[2]]["name"])

city = dict(
    w=round(W), h=round(H), chunk=CH, floor=FLOOR, nodes=flat(node_xy), border=sorted(border),
    edges=[[e["a"], e["b"], e["cls"], int(e["ow"]), round(e["w"]), round(e["fp"]), name_ix[(e["name"], e["mr"])], int(e["t"]),
            e.get("zebra", []), flat(e["line"].coords)] for e in edges],
    names=names, signals=signals, chunks={k: v for k, v in chunks.items()},
    landmarks=[[n, mr, *map(round, xy(la, lo))] for n, mr, la, lo in LAND], suburbs=suburbs, runs=runs)
with open(os.path.join(OUT, "city.json"), "w", encoding="utf8") as f:
    json.dump(city, f, ensure_ascii=False, separators=(",", ":"))
log("city.json", round(os.path.getsize(os.path.join(OUT, "city.json")) / 1e6, 1), "MB")

# --- 8. minimap -------------------------------------------------------------------------------------------

S = 40.0
SS = 3
im = Image.new("RGB", (int(W / S) * SS, int(H / S) * SS), (44, 48, 46))
dr = ImageDraw.Draw(im)
sc = lambda c: [(x / S * SS, y / S * SS) for x, y in c]
for g in green:
    dr.polygon(sc(g.exterior.coords), fill=(46, 72, 50))
for g in polys(water):
    dr.polygon(sc(g.exterior.coords), fill=(46, 92, 116))
for l in rail_u:
    dr.line(sc(l.coords), fill=(86, 74, 70), width=3)
for lo, hi, col, wd in ((5, 6, (74, 78, 74), 2), (4, 5, (84, 88, 84), 2), (3, 4, (128, 130, 120), 4), (0, 3, (198, 192, 168), 6)):
    for e in edges:
        if lo <= e["cls"] < hi:
            dr.line(sc(e["line"].coords), fill=col, width=wd, joint="curve")
im.resize((im.width // SS, im.height // SS), Image.LANCZOS).save(os.path.join(OUT, "minimap.png"))
log("done")
