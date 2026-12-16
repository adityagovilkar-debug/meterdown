"""The second half of build_city.py: turns one square kilometre of the map into what the game loads.

Each tile is built on its own, in its own process, from a pickle written by build_city.py. Everything
random is seeded by what it belongs to (a road, a building, a grid cell), never by the order of work,
so two neighbouring tiles agree about whatever crosses the line between them.
"""
import bisect, collections, json, math, pickle, random, zlib
import numpy as np
import shapely
from shapely import affinity
from shapely.geometry import LineString, Point, Polygon, box
from shapely.ops import unary_union
from shapely.strtree import STRtree

PX = 10.0          # pixels per metre
CH = 1000          # a square the game loads, in pixels
TILE = 10          # squares along one side of a tile
MARGIN = 300       # how far beyond its edge a tile looks, in pixels
FLOOR = 18         # drawn height of one floor, in pixels
METRO_H, FLYOVER_H = 74, 50


def drawn_height(floors):
    """The same sum as Streets.drawn_height: storeys above the fifth are squeezed, so towers do not hide the street."""
    return FLOOR * min(floors, 5) + 10 * max(0, floors - 5)


# the order matters: City.Zone in scripts/city.gd lists the same names
ZONES = ["WILD", "PETH", "CAMP", "BUNGALOW", "FLATS", "TOWERS", "OFFICE", "VILLAGE", "BASTI", "CANTONMENT", "WORKS"]
WILD, PETH, CAMP, BUNGALOW, FLATS, TOWERS, OFFICE, VILLAGE, BASTI, CANTONMENT, WORKS = range(11)

M = dict(dust=0, paved=1, grass=2, pitch=3, water=4, foot=5, kerb=6, road=7, lane=8, paint=9, yellow=10, shadow=11, ballast=12,
         rail=13, hole=15, breaker=17, railing=18, yard=19, bank=20, sleeper=21, parking=22, patch=23, manhole=24, gutter=25,
         scrub=26, farm=27, mud=28, runway=29, lawn=30, pool=31, court=32, concrete=33, sand=34,
         garden=35, blocks=36, swept=37, slabs=38, edging=39, tiles=40, verge=41, highway=42, beam=43, jersey=44, line=45, jersey_top=47)

# building styles; scripts/streets.gd draws them
TERRACE, TILED, TIN, SHED, STONE, TEMPLE, CIVIC, SHOPS, GLASS, _PLAIN, APARTMENTS, MALL, MOSQUE, CHURCH, HOSPITAL, SCHOOL, COACH = range(17)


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


class Path:
    """A road's centre line with quick look-ups by distance."""

    def __init__(self, line):
        self.c = list(line.coords)
        self.d = [0.0]
        for a, b in zip(self.c, self.c[1:]):
            self.d.append(self.d[-1] + math.dist(a, b))
        self.length = self.d[-1]

    def at(self, s):
        k = min(max(bisect.bisect_right(self.d, s) - 1, 0), len(self.c) - 2)
        (ax, ay), (bx, by) = self.c[k], self.c[k + 1]
        L = (self.d[k + 1] - self.d[k]) or 1.0
        ux, uy = (bx - ax) / L, (by - ay) / L
        t = s - self.d[k]
        return ax + ux * t, ay + uy * t, ux, uy


def quad(cx, cy, ux, uy, half_len, half_w):
    nx, ny = -uy, ux
    return Polygon([(cx + ux * half_len * i + nx * half_w * j, cy + uy * half_len * i + ny * half_w * j)
                    for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1))])


# --- what does a building look like? --------------------------------------------------------------


def style_of(area, t, hint, zone, rnd):
    """(style, floors) from the map's own tags if it has any, or else from the neighbourhood."""
    kind, name = t.get("building", "yes"), t.get("name", "")
    try:
        lv = int(float(t.get("building:levels", "0")))
    except ValueError:
        lv = 0
    if lv == 0 and "height" in t:
        try:
            lv = int(float(t["height"].split()[0]) / 3.2)
        except ValueError:
            lv = 0
    pick = rnd.choice
    if kind == "coach":
        return COACH, 1
    if hint in ("muslim", "christian") and area < 2500:
        return (MOSQUE if hint == "muslim" else CHURCH), 2
    # a Shikshan Mandir is a school and a Rang Mandir is a theatre
    shrine = ("Mandir" in name or "Temple" in name) and not any(w in name for w in ("School", "Shiksh", "Vidya", "Rang", "Natya", "Kala", "College", "Dnyan", "Gyan"))
    if kind == "temple" or shrine or (hint in ("hindu", "jain", "sikh", "buddhist") and area < 900):
        return TEMPLE, 2
    if hint == "mall" or kind == "mall" or (kind == "retail" and area > 2500):
        return MALL, lv or 4
    if hint == "hospital" or kind == "hospital":
        return HOSPITAL, lv or (pick((4, 5, 6)) if area > 500 else 3)
    if hint == "school" or kind in ("school", "kindergarten"):
        return SCHOOL, lv or pick((2, 3, 4))
    if "Wada" in name or "Mandai" in name or hint == "civic" or kind in ("college", "civic", "public", "university", "government") or "Court" in name:
        return CIVIC, lv or pick((2, 3, 3))
    if kind in ("train_station", "warehouse", "industrial", "hangar", "transportation", "manufacture"):
        return SHED, lv or 2
    if kind in ("house", "bungalow", "detached") and area < 500:
        return (TILED if rnd.random() < 0.4 else TERRACE), lv or pick((1, 2, 2))
    r = rnd.random()
    office = kind in ("commercial", "office") or hint == "office"
    if office and (zone in (OFFICE, TOWERS) or area > 1500) and area > 350:
        return GLASS, lv or pick((5, 6, 7, 8, 9, 10))
    if office or kind in ("retail", "hotel"):
        return SHOPS, lv or pick((3, 4, 5, 6))
    if area < 35:
        return TIN, 1
    if lv >= 7:
        return APARTMENTS, lv
    if zone == PETH:
        if area < 420 and r < 0.42:
            return TILED, lv or pick((1, 2, 2, 3))
        if area < 130 and r < 0.6:
            return TIN, lv or pick((1, 1, 2))
        return TERRACE, lv or (pick((1, 2, 2, 3)) if area < 130 else pick((2, 3, 3, 4, 4)))
    if zone == CAMP:
        if r < 0.36:
            return TILED, lv or pick((1, 2, 2))
        if area < 130 and r < 0.6:
            return TIN, 1
        return (TERRACE if area < 900 else SHOPS), lv or pick((2, 2, 3, 4))
    if zone == BUNGALOW:
        if area < 380:
            return (TILED if r < 0.42 else TERRACE), lv or pick((1, 2, 2, 2))
        return (TERRACE if r < 0.75 else APARTMENTS), lv or pick((3, 4, 4, 5))
    if zone == TOWERS:
        if area < 130:
            return (TIN if r < 0.42 else TERRACE), lv or pick((1, 1, 2))
        if area < 300:
            return TERRACE, lv or pick((2, 3, 4))
        if r < 0.72:
            return APARTMENTS, lv or pick((6, 7, 7, 8, 9, 10, 11))
        return (TERRACE if r < 0.88 else SHOPS), lv or pick((3, 4, 5))
    if zone == OFFICE:
        if area < 160:
            return (TIN if r < 0.6 else TERRACE), lv or 1
        if area < 500:
            return TERRACE, lv or pick((2, 2, 3))
        return (GLASS if r < 0.8 else SHOPS), lv or pick((4, 5, 6, 7, 8, 9))
    if zone == VILLAGE:
        if area < 220:
            return (TIN if r < 0.42 else (TILED if r < 0.6 else TERRACE)), lv or pick((1, 1, 2))
        if area > 2500:
            return SHED, 2
        return TERRACE, lv or pick((2, 2, 3, 4))
    if zone == BASTI:
        if area < 170:
            return (TIN if r < 0.72 else TERRACE), lv or pick((1, 1, 1, 2))
        return TERRACE, lv or pick((2, 3, 4))
    if zone == CANTONMENT:
        if area > 2200:
            return SHED, 2
        return (TILED if r < 0.6 else TERRACE), lv or pick((1, 1, 2))
    if zone == WORKS:
        return (SHED if area > 300 else TIN), lv or pick((1, 2))
    if zone == FLATS:
        if area < 130:
            return (TIN if r < 0.32 else (TILED if r < 0.4 else TERRACE)), lv or pick((1, 2, 2))
        if area < 900:
            return TERRACE, lv or pick((3, 3, 4, 4, 5))
        if area > 4500:
            return SHED, 2
        return (APARTMENTS if r < 0.6 else (TERRACE if r < 0.85 else SHOPS)), lv or pick((4, 5, 5, 6, 7))
    if area > 3000:
        return SHED, 2
    return (TIN if r < 0.4 else TERRACE), lv or pick((1, 1, 2))


def shatter(p, rnd, size):
    """Satellite outlines run crowded houses together into one blob: cut it back into houses."""
    r = p.minimum_rotated_rectangle
    c = list(r.exterior.coords)
    if len(c) < 5:
        return [p]
    a, b, d = c[0], c[1], c[3]
    w, h = math.dist(a, b), math.dist(a, d)
    if w < 1 or h < 1:
        return [p]
    ux, uy, vx, vy = (b[0] - a[0]) / w, (b[1] - a[1]) / w, (d[0] - a[0]) / h, (d[1] - a[1]) / h

    def cuts(n):
        out = [0.0]
        while out[-1] < n:
            out.append(out[-1] + size * rnd.uniform(0.7, 1.35))
        out[-1] = n
        if len(out) > 2 and out[-1] - out[-2] < size * 0.5:
            out.pop(-2)
        return out
    out = []
    us, vs = cuts(w), cuts(h)
    for i in range(len(us) - 1):
        for j in range(len(vs) - 1):
            q = Polygon([(a[0] + ux * s + vx * t, a[1] + uy * s + vy * t)
                         for s, t in ((us[i], vs[j]), (us[i + 1], vs[j]), (us[i + 1], vs[j + 1]), (us[i], vs[j + 1]))])
            out += [k for k in polys(q.intersection(p)) if k.area > 1200]
    return out or [p]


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


# --- painting the ground --------------------------------------------------------------------------


def local(tree_, geoms, b):
    idx = tree_.query(b, predicate="intersects") if tree_ is not None else []
    return unary_union([geoms[i] for i in idx]) if len(idx) else None


def tri(mesh, g, mat, along=None):
    """Append geometry g as triangles; along(x, y) gives an extra per-corner number for striped materials."""
    V, I, seen_ = mesh
    for p in polys(g):
        if p.area < 0.5:
            continue
        for q in shapely.constrained_delaunay_triangles(p).geoms:
            for c in q.exterior.coords[:3]:
                x, y = round(c[0] * 8) / 8, round(c[1] * 8) / 8
                k = (x, y, mat)
                if k not in seen_ or along:
                    seen_[k] = len(V)
                    V.append((x, y, mat, along(c[0], c[1]) if along else 0.0))
                I.append(seen_[k])


def stroke(mesh, line, half, mat):
    """A thin line with running distance, for kerbs and rails."""
    V, I, _ = mesh
    c = list(line.coords)
    d = 0.0
    for (ax, ay), (bx, by) in zip(c, c[1:]):
        L = math.hypot(bx - ax, by - ay)
        if L < 0.3:
            continue
        nx, ny = -(by - ay) / L * half, (bx - ax) / L * half
        ex, ey = (bx - ax) / L * half * 0.4, (by - ay) / L * half * 0.4
        n = len(V)
        e = round(d + L, 1)
        V += [(round((ax + nx - ex) * 8) / 8, round((ay + ny - ey) * 8) / 8, mat, round(d, 1)),
              (round((bx + nx + ex) * 8) / 8, round((by + ny + ey) * 8) / 8, mat, e),
              (round((bx - nx + ex) * 8) / 8, round((by - ny + ey) * 8) / 8, mat, e),
              (round((ax - nx - ex) * 8) / 8, round((ay - ny - ey) * 8) / 8, mat, round(d, 1))]
        I += [n, n + 1, n + 2, n, n + 2, n + 3]
        d += L


def thin(items, spacing):
    """From [(x, y, size, rank, …)] keep those that no better-ranked neighbour crowds out."""
    cell = 70
    grid = collections.defaultdict(list)
    for it in items:
        grid[(int(it[0] // cell), int(it[1] // cell))].append(it)
    out = []
    for it in items:
        x, y, r, rank = it[:4]
        gx, gy = int(x // cell), int(y // cell)
        ok = True
        for i in (gx - 1, gx, gx + 1):
            for j in (gy - 1, gy, gy + 1):
                for o in grid.get((i, j), ()):
                    if o[3] > rank and math.hypot(o[0] - x, o[1] - y) < (r + o[2]) * spacing:
                        ok = False
                        break
                if not ok:
                    break
            if not ok:
                break
        if ok:
            out.append(it)
    return out


TREE_MIX = {   # 0 rain tree, 1 neem, 2 gulmohar, 3 banyan, 4 palm, 5 jacaranda
    WILD: (1, 1, 1, 0, 3), PETH: (0, 1, 2, 3), CAMP: (0, 0, 3, 2, 1), BUNGALOW: (0, 0, 3, 3, 5, 2, 4), FLATS: (0, 1, 2, 2, 5, 0),
    TOWERS: (4, 4, 1, 2, 5, 0), OFFICE: (4, 4, 4, 1, 5), VILLAGE: (1, 1, 3, 2), BASTI: (1, 1, 2), CANTONMENT: (3, 3, 0, 0, 2), WORKS: (1, 1, 0)}
TREE_P = {WILD: 0.18, PETH: 0.12, CAMP: 0.26, BUNGALOW: 0.55, FLATS: 0.30, TOWERS: 0.20, OFFICE: 0.24, VILLAGE: 0.24, BASTI: 0.08,
          CANTONMENT: 0.42, WORKS: 0.08}


# What stands about in the yards, by neighbourhood. Kinds 15 and up are drawn by Art.prop: 15 shrub, 16 flower
# bed, 17 washing line, 18 bricks, 19 haystack, 20 cot, 21 cricket pitch, 22 tulsi, 23 water drums, 24 playground,
# 25 rangoli, 26 carrom, 27 banana plants, 28 market stall, 29 mandap, 30 planter, 31 dung cakes, 32 covered car,
# 33 tractor, 34 bench.
YARD = {
    WILD: (0.10, (15, 15, 15, 18, 27)),
    PETH: (0.42, (22, 25, 25, 26, 17, 17, 0, 0, 15, 23, 18, 16, 34, 28)),
    CAMP: (0.36, (15, 16, 0, 0, 32, 17, 34, 28, 15, 12)),
    BUNGALOW: (0.60, (15, 15, 16, 16, 27, 27, 22, 32, 17, 15, 34, 25)),
    FLATS: (0.50, (0, 0, 0, 15, 15, 16, 32, 8, 24, 17, 21, 34, 27, 22, 23)),
    TOWERS: (0.42, (8, 8, 32, 15, 15, 16, 24, 18, 11, 0, 30, 34)),
    OFFICE: (0.40, (30, 30, 30, 15, 15, 16, 0, 0, 8, 34)),
    VILLAGE: (0.46, (19, 19, 20, 31, 31, 22, 27, 33, 15, 15, 17, 18, 25, 23)),
    BASTI: (0.50, (23, 23, 17, 17, 20, 25, 21, 0, 14, 18, 28)),
    CANTONMENT: (0.26, (15, 15, 16, 34, 30, 15)),
    WORKS: (0.34, (18, 18, 11, 23, 15, 0, 33, 14))}
YARD_ROOM = {15: 8, 16: 13, 17: 18, 18: 10, 19: 16, 20: 11, 21: 50, 22: 6, 23: 9, 24: 26, 25: 8, 26: 13, 27: 10, 28: 14, 29: 48, 30: 9, 31: 14, 32: 24, 33: 22, 34: 10,
             0: 10, 8: 24, 11: 13, 12: 18, 14: 9}


def build(path):
    with open(path, "rb") as f:
        T = pickle.load(f)
    tx, ty = T["at"]
    x0, y0 = tx * TILE * CH, ty * TILE * CH
    x1, y1 = min(x0 + TILE * CH, T["w"]), min(y0 + TILE * CH, T["h"])
    rx0, ry0, rx1, ry1 = x0 - MARGIN, y0 - MARGIN, x1 + MARGIN, y1 + MARGIN
    areas_at = T["centres"]
    cov = np.load(T["cover"]) if T.get("cover") else None

    def cover_at(x, y):
        """What covers the ground here, from the satellite land cover: 1 trees, 2 scrub, 3 grass, 4 crops, 5 built, 6 bare."""
        if cov is None:
            return 0
        j, i = int(y // 100), int(x // 100)
        return int(cov[j, i]) if 0 <= j < cov.shape[0] and 0 <= i < cov.shape[1] else 0

    def zone_of(x, y):
        return min(areas_at, key=lambda a: ((a[0] - x) ** 2 + (a[1] - y) ** 2) * a[2])[3]

    def in_region(x, y, pad=0):
        return rx0 - pad <= x <= rx1 + pad and ry0 - pad <= y <= ry1 + pad and 20 < x < T["w"] - 20 and 20 < y < T["h"] - 20

    E = T["edges"]
    for e in E:
        e["path"] = Path(e["line"])
    road_shapes = [e["line"].buffer(e["w"] / 2, quad_segs=5) for e in E]
    foot_shapes = [e["line"].buffer(e["w"] / 2 + e["fp"], quad_segs=5) for e in E]
    keep_out = [e["line"].buffer(e["w"] / 2 + min(e["fp"], 10), quad_segs=3) for e in E]
    ktree, rtree, etree = STRtree(keep_out), STRtree(road_shapes), STRtree([e["line"] for e in E])
    A = T["areas"]
    water = unary_union(A["water"]) if A["water"] else Polygon()
    stats = collections.Counter()

    # --- buildings --------------------------------------------------------------------------------
    solids = []          # (polygon, style, floors, look)

    def mine(q):
        c = q.centroid
        return int(x0 <= c.x < x1 and y0 <= c.y < y1)

    def clear_of_roads(p):
        hit = ktree.query(p, predicate="intersects") if len(E) else []
        return p.difference(unary_union([keep_out[i] for i in hit])) if len(hit) else p

    def far_from_roads(p):
        return not len(E) or len(etree.query(p, predicate="dwithin", distance=1300)) == 0

    for p, t, hint, seed, traced in T["buildings"]:
        if far_from_roads(p):
            continue
        rnd = random.Random(seed)
        c = p.centroid
        zone = zone_of(c.x, c.y)
        parts = [p]
        if traced and p.area > 60000 and zone in (PETH, BASTI, VILLAGE, CAMP, FLATS):
            parts = shatter(p, rnd, 95 if zone in (BASTI, PETH) else 130)
        elif traced and p.area > 30000 and zone in (PETH, BASTI):
            parts = shatter(p, rnd, 90)
        for part in parts:
            for q in polys(clear_of_roads(part)):
                q = Polygon(q.exterior).simplify(3)
                if q.area < 1400 or not q.is_valid or q.buffer(-9).is_empty or water.contains(q.centroid):
                    continue
                s, f = style_of(q.area / PX / PX, t, hint, zone, rnd)
                solids.append((q, s, max(1, min(f, 12)), rnd.randint(0, 999)))
                stats["traced" if traced else "mapped"] += mine(q)
    for p, s, f in T["fixed"]:
        solids.append((p, s, f, 7))

    # Sheds and back rooms the map does not have, only in the thick of the old city and the bastis, where
    # neither source can tell one roof from the next. Hinjewadi has no photo-traced outlines at all, so a
    # few more there.
    def_tree = STRtree([s[0] for s in solids]) if solids else None
    no_build = T["no_build"]
    nb_tree = STRtree(no_build) if no_build else None
    chance = {PETH: 0.40, CAMP: 0.12, BASTI: 0.40, VILLAGE: 0.03, FLATS: 0.012, BUNGALOW: 0.006, TOWERS: 0.004, OFFICE: 0.002,
              CANTONMENT: 0.003, WORKS: 0.01, WILD: 0.002}
    untraced = T["untraced_west_of"]
    reach = {PETH: 900, CAMP: 700, BASTI: 900}
    cand = []
    S = 62
    for gx in range(int(rx0 // S) - 1, int(rx1 // S) + 2):
        for gy in range(int(ry0 // S) - 1, int(ry1 // S) + 2):
            rnd = random.Random(gx * 92821 + gy * 68917 + 17)
            x, y = gx * S + rnd.uniform(-26, 26), gy * S + rnd.uniform(-26, 26)
            if not in_region(x, y, 60) or not len(E):
                continue
            zone = zone_of(x, y)
            if rnd.random() > chance[zone] * (3 if x < untraced else 1):
                continue
            pt = Point(x, y)
            if nb_tree is not None and len(nb_tree.query(pt, predicate="intersects")):
                continue
            j = int(etree.nearest(pt))
            d = E[j]["line"].distance(pt)
            if d > reach.get(zone, 420) or (not water.is_empty and water.distance(pt) < 140):
                continue
            _, _, ux, uy = E[j]["path"].at(E[j]["line"].project(pt))
            ang = math.degrees(math.atan2(uy, ux))
            for sz in ((rnd.uniform(62, 120), rnd.uniform(52, 90)), (rnd.uniform(40, 62), rnd.uniform(34, 52))):
                b = affinity.rotate(box(x - sz[0] / 2, y - sz[1] / 2, x + sz[0] / 2, y + sz[1] / 2), ang)
                if len(ktree.query(b, predicate="intersects")) or (def_tree is not None and len(def_tree.query(b, predicate="dwithin", distance=9))):
                    continue
                r = rnd.random()
                st = TIN if r < (0.7 if zone == BASTI else 0.40) else (TILED if r < (0.68 if zone == PETH else 0.48) else TERRACE)
                cand.append((b, st, rnd.choice((1, 1, 2, 2, 3) if zone in (PETH, CAMP) else (1, 1, 2)), rnd.randint(0, 999), rnd.random()))
                break
    if cand:
        ct = STRtree([c[0] for c in cand])
        for k, c in enumerate(cand):
            if all(int(j) == k or cand[int(j)][4] < c[4] for j in ct.query(c[0], predicate="dwithin", distance=9)):
                solids.append(c[:4])
                stats["invented"] += mine(c[0])

    cut = []
    for q, s, f, look in solids:
        a0, b0, a1, b1 = q.bounds
        if max(a1 - a0, b1 - b0) > 700:
            for i in range(int(a0 // 600), int(a1 // 600) + 1):
                for j in range(int(b0 // 600), int(b1 // 600) + 1):
                    cut += [(Polygon(r.exterior), s, f, look) for r in polys(q.intersection(box(i * 600, j * 600, i * 600 + 600, j * 600 + 600)))
                            if r.area > 900]
        else:
            cut.append((q, s, f, look))
    solids = cut
    sol_tree = STRtree([s[0] for s in solids]) if solids else None
    all_foot = unary_union(foot_shapes) if foot_shapes else Polygon()
    water_solid = water.difference(all_foot.buffer(2)).buffer(0).simplify(3) if not water.is_empty else water

    def built(x, y, r):
        return sol_tree is not None and len(sol_tree.query(Point(x, y), predicate="dwithin", distance=r)) > 0

    def on_road(x, y, gap, skip=None, below=9):
        return len(E) and any(E[int(i)] is not skip and E[int(i)]["cls"] < below for i in rtree.query(Point(x, y), predicate="dwithin", distance=gap))

    def free(x, y, r, road_gap=0):
        return in_region(x, y) and not built(x, y, r) and not (road_gap and on_road(x, y, road_gap)) \
            and (water.is_empty or water.distance(Point(x, y)) >= r)

    # --- trees ------------------------------------------------------------------------------------
    trees = []
    for x, y, seed in T["trees"]:
        rnd = random.Random(seed)
        if free(x, y, 6, 3):
            trees.append((x, y, rnd.uniform(24, 44), 2 + rnd.random(), rnd.choice(TREE_MIX[zone_of(x, y)])))
    for e in E:
        if e["cls"] > 4:
            continue
        rnd = random.Random(e["i"] * 7919 + 5)
        step = {0: 150, 1: 130, 2: 130, 3: 130, 4: 200}[e["cls"]]
        d = rnd.uniform(20, step)
        while d < e["path"].length - 40:
            x, y, ux, uy = e["path"].at(d)
            for side in (-1, 1):
                go, size, mix, rank = rnd.random() < 0.55, rnd.uniform(22, 42), rnd.random(), 1 + rnd.random()
                if not go:
                    continue
                off = side * (e["w"] / 2 + max(9, e["fp"] * 0.75))
                a, b = x - uy * off, y + ux * off
                if not in_region(a, b):
                    continue
                zone = zone_of(a, b)
                if zone == PETH and e["cls"] > 2 or zone == BASTI:
                    continue
                if zone in (TOWERS, OFFICE):
                    size *= 0.75
                elif zone in (BUNGALOW, CANTONMENT):
                    size *= 1.15
                if free(a, b, 5, 5):
                    m = TREE_MIX[zone]
                    trees.append((a, b, size, rank, m[int(mix * len(m))]))
            d += step * rnd.uniform(0.6, 1.5)
    parks, woods = A["green"] + A["lawn"], A["wood"]
    ptree = STRtree(parks) if parks else None
    wtree = STRtree(woods) if woods else None
    bare = A["farm"] + A["runway"] + A["pitch"] + A["court"] + A["mud"]
    btree = STRtree(bare) if bare else None
    S = 95
    for gx in range(int(rx0 // S) - 1, int(rx1 // S) + 2):
        for gy in range(int(ry0 // S) - 1, int(ry1 // S) + 2):
            rnd = random.Random(gx * 51787 + gy * 37199 + 3)
            x, y = gx * S + rnd.uniform(-40, 40), gy * S + rnd.uniform(-40, 40)
            roll, size, mix, rank = rnd.random(), rnd.uniform(24, 46), rnd.random(), rnd.random()
            if roll > 0.8 or not in_region(x, y) or not len(E):
                continue
            pt = Point(x, y)
            cv = cover_at(x, y)
            if cv != 1 and len(etree.query(pt, predicate="dwithin", distance=1100)) == 0:
                continue
            zone = zone_of(x, y)
            p = TREE_P[zone]
            if wtree is not None and len(wtree.query(pt, predicate="intersects")):
                p = 0.75
            elif ptree is not None and len(ptree.query(pt, predicate="intersects")):
                p = 0.5
            elif btree is not None and len(btree.query(pt, predicate="intersects")):
                p = 0.02
            elif cv == 1:                       # the satellite sees trees here
                p = max(p, 0.6)
            elif cv in (3, 4, 6):               # grass, crops, bare ground
                p = min(p, 0.04)
            elif cv == 2:                       # scrub: a thorn tree here and there
                p = min(max(p, 0.08), 0.14)
            if roll < p and free(x, y, 14, 22):
                m = TREE_MIX[zone]
                trees.append((x, y, size, rank, m[int(mix * len(m))]))
    trees = thin(trees, 0.7)

    # --- things along the roads -------------------------------------------------------------------
    # props: 0 parked scooter, 1 handcart, 2 tea stall, 3 bus stop, 4 parked rickshaw, 5 bin, 6 transformer, 7 hedge,
    #        8 parked car, 9 police barricade, 10 cone, 11 sand heap, 12 snack van, 13 flower seller, 14 rubbish
    props, marks = [], []                 # marks: (polygon, material, stripe origin or None)
    guard, edge_lines = [], []            # the highway: crash barriers (line, material) and solid white edge lines
    potholes, breakers = [], []
    tall = []                             # [kind, x, y, direction x, direction y, size, look]
    for e in E:
        path, c, w, L = e["path"], e["cls"], e["w"], e["path"].length
        bx = e["line"].bounds
        if bx[2] < rx0 - 40 or bx[0] > rx1 + 40 or bx[3] < ry0 - 40 or bx[1] > ry1 + 40:
            continue
        rnd = random.Random(e["i"] * 6151 + 411)
        near_a, near_b = e["ja"], e["jb"]
        mx, my, _, _ = path.at(L / 2)
        zone = zone_of(mx, my)
        if e.get("hw") and L > 60:
            # steel crash barrier on the outside, a concrete wall down the middle, open where other roads join
            d0, d1 = (150 if near_a else 0), (150 if near_b else 0)
            if L - d0 - d1 > 30:
                seg = shapely.ops.substring(e["line"], d0, L - d1)
                med = e["med"][0] if e["med"] else 0
                for side in (-1, 1):
                    for l in lines(seg.offset_curve(side * (w / 2 + 5))):
                        guard.append((l, M["jersey"] if side == med else M["beam"]))
            for side in (-1, 1):
                edge_lines += lines(e["line"].offset_curve(side * (w / 2 - 4)))
        if c <= 3 and L > near_a + near_b + 60:
            if e["ow"]:
                n = max(1, round(w / 34))
                offs = [w * (k / n - 0.5) for k in range(1, n)]
            else:
                offs = [0.0]
            d = near_a + 10
            while d < L - near_b - 30:
                x, y, ux, uy = path.at(d + 12)
                if in_region(x, y, 60):
                    for o in offs:
                        marks.append((quad(x - uy * o, y + ux * o, ux, uy, 13, 0.8), M["paint"], None))
                d += 62
        # worn patches, manholes, potholes
        d = rnd.uniform(20, 300)
        bad = {VILLAGE: 0.8, BASTI: 0.8, WILD: 0.9, OFFICE: 1.5, TOWERS: 1.2}.get(zone, 1.0)
        while d < L - 20:
            x, y, ux, uy = path.at(d)
            o, r = rnd.uniform(-0.4, 0.4) * w, rnd.random()
            a, b, s = rnd.uniform(10, 34), rnd.uniform(5, 13), rnd.uniform(4, 9.5)
            wob = [rnd.uniform(0.65, 1.2) for _ in range(9)]
            px, py = x - uy * o, y + ux * o
            if in_region(px, py, 40) and not e["concrete"]:
                if r < 0.45:
                    marks.append((quad(px, py, ux, uy, a, b), M["patch"], None))
                elif r < 0.62:
                    marks.append((Point(px, py).buffer(3.4, quad_segs=3), M["manhole"], None))
                elif r < (0.8 if c < 3 else 0.98):
                    pts = [(px + math.cos(k / 9 * math.tau) * s * wob[k], py + math.sin(k / 9 * math.tau) * s * wob[k] * 0.85) for k in range(9)]
                    marks.append((Polygon(pts).buffer(0), M["hole"], None))
                    potholes.append((px, py, s))
            d += rnd.uniform(60, 420) * bad
        if c in (3, 4) and L > 700:
            d = rnd.uniform(200, 450)
            while d < L - 200:
                x, y, ux, uy = path.at(d)
                if in_region(x, y, 60):
                    marks.append((quad(x, y, ux, uy, 4.5, w / 2 - 1), M["breaker"], (x, y, ux, uy)))
                    breakers.append((x, y, ux, uy, w / 2))
                d += rnd.uniform(900, 2000)
        # hedges down the divider
        if e["med"] and c <= 2:
            side, gap = e["med"]
            room = gap - w
            if room > 13:
                d = near_a + 60
                while d < L - near_b - 60:
                    x, y, ux, uy = path.at(d)
                    o = side * gap / 2
                    a, b = x - uy * o, y + ux * o
                    if in_region(a, b) and rnd.random() < 0.8 and not on_road(a, b, 4):
                        props.append((7, a, b, math.atan2(uy, ux)))
                    d += rnd.uniform(19, 30)
        # parked scooters in rows, half on the footpath, and everything else that lives at the kerb
        if c <= 5 and L > 160:
            d = near_a + rnd.uniform(20, 160)
            dens = {PETH: 1.0, CAMP: 1.0, BASTI: 0.8, WILD: 0.06, CANTONMENT: 0.15, BUNGALOW: 0.35, OFFICE: 0.35, TOWERS: 0.4, WORKS: 0.3}.get(zone, 0.6)
            if e.get("hw"):
                dens = 0.0                 # nobody parks behind a crash barrier
            while d < L - near_b - 70:
                roll = rnd.random()
                side = rnd.choice((-1, 1))
                k, lean, kind, pick = rnd.randint(3, 9), rnd.uniform(-0.3, 0.3), rnd.random(), rnd.random()
                x, y, ux, uy = path.at(d)
                here = in_region(x, y, 120)
                if roll < dens * (0.75 if c in (2, 3) else 0.5):
                    cars = kind < {BUNGALOW: 0.6, TOWERS: 0.45, OFFICE: 0.4, FLATS: 0.25, CAMP: 0.25, CANTONMENT: 0.5}.get(zone, 0.07)
                    step = 46 if cars else 9
                    for m in range(min(k, 4) if cars else k):
                        dd = d + m * step
                        if dd > L - near_b - 40 or not here:
                            break
                        x, y, ux, uy = path.at(dd)
                        o = side * (w / 2 + (max(e["fp"], 9) + 1 if cars else min(e["fp"], 8) - 2))
                        sx, sy = x - uy * o, y + ux * o
                        if in_region(sx, sy) and not built(sx, sy, 12 if cars else 5) and not on_road(sx, sy, 8 if cars else 0.1, e, 6 if cars else 5):
                            props.append((8 if cars else 0, sx, sy, math.atan2(uy, ux) + (0.0 if cars else side * math.pi / 2 + lean)))
                    d += k * step if not cars else min(k, 4) * step
                elif roll < dens * (0.75 if c in (2, 3) else 0.5) + (1 - dens * 0.6) * 0.16 * min(1.0, dens * 2):
                    o = side * (w / 2 + min(e["fp"], 12) - 1)
                    sx, sy = x - uy * o, y + ux * o
                    if here and in_region(sx, sy) and not built(sx, sy, 10) and not on_road(sx, sy, 0.1, e, 6):
                        mix = (1, 1, 2, 4, 5, 13, 12, 12, 2, 14) if zone in (PETH, CAMP, FLATS, VILLAGE) else (2, 4, 5, 5, 12, 12, 1, 6)
                        props.append((mix[int(pick * len(mix))], sx, sy, math.atan2(uy, ux)))
                d += rnd.uniform(60, 260)
        # lamps, hoardings, cables and bunting overhead
        if c <= 2 and L > 300:
            d = near_a + 60
            while d < L - near_b - 40:
                x, y, ux, uy = path.at(d)
                side = -1
                o = side * (w / 2 + 4)
                a, b = x - uy * o, y + ux * o
                if x0 <= a < x1 and y0 <= b < y1 and not on_road(a, b, 1, e) and not built(a, b, 3):
                    tall.append([3, a, b, uy * -side * -1, -ux * -side * -1, 17, 0])
                d += 310
            d = near_a + rnd.uniform(150, 900)
            while d < L - near_b - 100:
                x, y, ux, uy = path.at(d)
                side, look = rnd.choice((-1, 1)), rnd.randint(0, 9)
                o = side * (w / 2 + e["fp"] + 10)
                a, b = x - uy * o, y + ux * o
                if zone != WILD and x0 <= a < x1 and y0 <= b < y1 and not built(a, b, 22) and not on_road(a, b, 6):
                    tall.append([2, a, b, ux, uy, 34, look])
                d += rnd.uniform(700, 2200)
        if c in (3, 4, 5) and zone in (PETH, BASTI, VILLAGE, CAMP) and L > 260:
            d = near_a + rnd.uniform(60, 400)
            while d < L - near_b - 60:
                x, y, ux, uy = path.at(d)
                look = rnd.randint(0, 9)
                if x0 <= x < x1 and y0 <= y < y1:
                    tall.append([4, x, y, -uy, ux, w / 2 + e["fp"] + 6, look])
                d += rnd.uniform(180, 900)
        for z in e["zebra"]:
            x, y, ux, uy = path.at(z)
            if in_region(x, y, 60):
                k = -w / 2 + 5
                while k < w / 2 - 3:
                    marks.append((quad(x - uy * k, y + ux * k, ux, uy, 14, 2.4), M["paint"], None))
                    k += 10
        for s, o, half in e["stops"]:
            x, y, ux, uy = path.at(s)
            marks.append((quad(x - uy * o, y + ux * o, ux, uy, 2, half), M["paint"], None))
            if rnd.random() < 0.4:
                oo = math.copysign(w / 2 + 2, o if o else -1)
                a, b = x - uy * oo, y + ux * oo
                if in_region(a, b) and not built(a, b, 8) and not on_road(a, b, 0.1, e):
                    props.append((9, a, b, math.atan2(uy, ux) + math.pi / 2))
    for x, y, ang, kind in T["props"]:
        if in_region(x, y) and not built(x, y, 8):
            props.append((kind, x, y, ang))
    for k, p in enumerate(A["parking"]):
        if p.area < 4000:
            continue
        c0 = p.centroid
        rnd = random.Random(int(c0.x) * 31 + int(c0.y))
        r = list(p.minimum_rotated_rectangle.exterior.coords)
        if len(r) < 5:
            continue
        ang = math.atan2(r[1][1] - r[0][1], r[1][0] - r[0][0])
        ux, uy = math.cos(ang), math.sin(ang)
        span = int(min(900, max(math.dist(r[0], r[1]), math.dist(r[1], r[2]))) / 2)
        bikes = rnd.random() < 0.4
        n = 0
        for a in range(-span, span, 13 if bikes else 23):
            for b in range(-span, span, 64 if bikes else 92):
                if n > 70:
                    break
                x, y = c0.x + ux * a - uy * b, c0.y + uy * a + ux * b
                if rnd.random() < 0.62 and in_region(x, y) and p.contains(Point(x, y)) and not on_road(x, y, 12) and not built(x, y, 12):
                    props.append((0 if bikes else 8, x, y, ang + math.pi / 2 + rnd.uniform(-0.06, 0.06)))
                    n += 1
    for p in A["mud"]:
        if p.area < 12000:
            continue
        c0 = p.representative_point()
        rnd = random.Random(int(c0.x) * 17 + int(c0.y))
        if p.area > 90000 and x0 <= c0.x < x1 and y0 <= c0.y < y1 and not built(c0.x, c0.y, 10) and not on_road(c0.x, c0.y, 30):
            a = rnd.uniform(0, math.tau)
            tall.append([1, c0.x, c0.y, math.cos(a), math.sin(a), 130, rnd.randint(0, 9)])
        a0, b0, a1, b1 = p.bounds
        for _ in range(min(14, int(p.area / 20000) + 2)):
            x, y = rnd.uniform(a0, a1), rnd.uniform(b0, b1)
            if in_region(x, y) and p.contains(Point(x, y)) and not on_road(x, y, 14) and not built(x, y, 12):
                props.append((rnd.choice((10, 10, 11, 11, 9)), x, y, rnd.uniform(0, 3)))

    # Stalls in rows on the market squares of the old city.
    flat = [p for n in ("court", "runway", "pool", "mud", "ballast", "parking", "farm") for p in A[n]] + [l.buffer(34) for l in T["rails"]]
    flat_tree = STRtree(flat) if flat else None
    foot_now = STRtree(foot_shapes) if foot_shapes else None
    busy = []

    def roomy(x, y, r):
        pt = Point(x, y)
        if not in_region(x, y) or built(x, y, r) or (not water.is_empty and water.distance(pt) < r + 20):
            return False
        if foot_now is not None and len(foot_now.query(pt, predicate="dwithin", distance=r)):
            return False
        return flat_tree is None or not len(flat_tree.query(pt, predicate="dwithin", distance=r * 0.5))

    for p in A["paved"]:
        c0 = p.centroid
        if p.area < 30000 or p.area > 2500000 or zone_of(c0.x, c0.y) not in (PETH, CAMP):
            continue
        r = list(p.minimum_rotated_rectangle.exterior.coords)
        ang = math.atan2(r[1][1] - r[0][1], r[1][0] - r[0][0])
        ux, uy = math.cos(ang), math.sin(ang)
        n = 0
        for a in range(-560, 560, 30):
            for b in range(-560, 560, 62):
                x, y = c0.x + ux * a - uy * b, c0.y + uy * a + ux * b
                rnd = random.Random(int(x) * 13 + int(y) * 7)
                if rnd.random() < 0.7 and p.contains(Point(x, y)) and roomy(x, y, 13):
                    props.append((28, x, y, ang))
                    busy.append((x, y, 14, 9.0))
                    n += 1
    # Everything else that stands about between the houses.
    S = 64
    for gx in range(int(rx0 // S) - 1, int(rx1 // S) + 2):
        for gy in range(int(ry0 // S) - 1, int(ry1 // S) + 2):
            rnd = random.Random(gx * 40503 + gy * 30011 + 29)
            x, y = gx * S + rnd.uniform(-24, 24), gy * S + rnd.uniform(-24, 24)
            roll, pick, rank, turn = rnd.random(), rnd.random(), rnd.random(), rnd.random()
            if not in_region(x, y) or not len(E):
                continue
            pt = Point(x, y)
            if not len(etree.query(pt, predicate="dwithin", distance=520)):
                continue
            zone = zone_of(x, y)
            p, mix = YARD[zone]
            if ptree is not None and len(ptree.query(pt, predicate="intersects")):
                p, mix = 0.34, (15, 15, 16, 16, 34, 34, 24, 15)
            elif wtree is not None and len(wtree.query(pt, predicate="intersects")):
                p, mix = 0.2, (15,)
            if roll > p:
                continue
            kind = mix[int(pick * len(mix))]
            if kind == 21 and turn > 0.6 and zone != WILD:
                kind = 29
            r = YARD_ROOM[kind]
            if not roomy(x, y, r):
                kind = 25 if zone in (PETH, VILLAGE, BASTI) and turn < 0.3 else 15
                r = YARD_ROOM[kind]
                if not roomy(x, y, r):
                    continue
            busy.append((x, y, r, rank + (2 if r > 40 else 0), kind, math.atan2(*E[int(etree.nearest(pt))]["path"].at(0)[3:1:-1]) + (math.pi / 2 if turn < 0.4 else 0)))
    wide = [b for b in busy if b[2] > 40]
    busy = [b for b in busy if b[2] > 40 or all(math.hypot(b[0] - o[0], b[1] - o[1]) > o[2] + b[2] for o in wide)]
    for b in thin(busy, 1.0):
        if len(b) > 4:
            props.append((b[4], b[0], b[1], b[5]))
    busy = [b for b in busy if len(b) > 4 and b[4] in (24, 28, 29, 32, 33)]
    trees = [t for t in trees if all(math.hypot(t[0] - o[0], t[1] - o[1]) > o[2] * 0.8 for o in busy if abs(t[0] - o[0]) < 60 and abs(t[1] - o[1]) < 60)]

    # --- what runs overhead ------------------------------------------------------------------------
    decks = collections.defaultdict(list)
    deck_shadow = []
    for kind, half, seg in T["decks"]:      # seg: x, y, nx, ny, h, s at both ends
        a, b = seg[:6], seg[6:]
        h0, h1 = a[4], b[4]
        if max(h0, h1) > 14:
            q = Polygon([(a[0] + a[2] * half + h0 * 0.52, a[1] + a[3] * half + h0 * 0.40), (b[0] + b[2] * half + h1 * 0.52, b[1] + b[3] * half + h1 * 0.40),
                         (b[0] - b[2] * half + h1 * 0.52, b[1] - b[3] * half + h1 * 0.40), (a[0] - a[2] * half + h0 * 0.52, a[1] - a[3] * half + h0 * 0.40)])
            deck_shadow.append(q if q.is_valid else q.buffer(0.5))
        mx, my = (a[0] + b[0]) / 2, (a[1] + b[1]) / 2
        if x0 <= mx < x1 and y0 <= my < y1:
            k = (int(mx // CH), int(my // CH))
            ox, oy = k[0] * CH, k[1] * CH
            row = [kind, half]
            for p in (a, b):
                row += [round(p[0] - ox, 1), round(p[1] - oy, 1), round(p[2], 3), round(p[3], 3), round(p[4], 1), round(p[5])]
            decks[k] += row
    feet = []                                # pillars, solid to whoever is down below
    for x, y, ux, uy, h, half in T["pillars"]:
        if x0 <= x < x1 and y0 <= y < y1 and not built(x, y, 4):
            room = min([road_shapes[int(i)].distance(Point(x, y)) for i in rtree.query(Point(x, y), predicate="dwithin", distance=14)] or [14]) if len(E) else 14
            if room > 4:
                hs = round(min(room - 1, half))
                tall.append([0, x, y, ux, uy, hs, round(h)])
                vx, vy = -uy, ux
                feet.append(LineString([(x + (ux * a + vx * c) * hs, y + (uy * a + vy * c) * hs) for a, c in ((-1, -1), (1, -1), (1, 1), (-1, 1), (-1, -1))]))

    # --- the ground, square by square -----------------------------------------------------------------
    shadows = [sweep(p.simplify(6), drawn_height(f) * (0.8 if s == STONE else 1.0)) for p, s, f, _ in solids]
    shadows += [Point(x + r * 0.45, y + r * 0.4).buffer(r * 0.95, quad_segs=2) for x, y, r, _, _ in trees]
    # (a flyover casts its shadow in the game itself, as it is drawn: streets.gd, deck.gdshader)
    yards = [box(gx * CH, gy * CH, gx * CH + CH, gy * CH + CH) for gx in range(int(rx0 // CH), int(rx1 // CH) + 1) for gy in range(int(ry0 // CH), int(ry1 // CH) + 1)
             if zone_of(gx * CH + CH / 2, gy * CH + CH / 2) in (PETH, CAMP, BASTI)] if len(E) else []
    # Each building stands on its own plot: gardens round the bungalows, paving blocks under the flats, stone
    # slabs in the old city, swept earth in the villages.
    plots = collections.defaultdict(list)
    for p, s, f, look in solids:
        c = p.centroid
        if s in (TIN, STONE, COACH) and p.area < 3000:
            continue
        z = zone_of(c.x, c.y)
        shape = p.minimum_rotated_rectangle if p.area > 0.72 * p.minimum_rotated_rectangle.area else p
        ring = lambda d: shape.buffer(d, join_style=2)
        if s == TEMPLE:
            plots["tiles"].append(ring(40))
        elif z in (PETH, CAMP):
            plots["slabs"].append(ring(52))
        elif s in (GLASS, MALL):
            plots["garden"].append(ring(104)); plots["tiles" if look % 2 else "paved"].append(ring(58))
        elif z in (VILLAGE, WILD):
            plots["swept"].append(ring(44))
        elif z == BASTI:
            plots["slabs" if look % 2 else "swept"].append(ring(34))
        elif z in (BUNGALOW, CANTONMENT) and f <= 3:
            plots["garden"].append(ring(72)); plots["tiles" if look % 3 else "blocks"].append(ring(16))
        elif s in (APARTMENTS, HOSPITAL, SCHOOL, CIVIC) or (s == TERRACE and p.area > 9000):
            if look % 5 < 3:
                plots["garden"].append(ring(76))
            plots[("blocks", "paved", "tiles")[look % 3]].append(ring(46))
        elif s == SHED:
            plots["paved"].append(ring(40))
        else:
            plots["garden" if look % 4 == 0 else ("blocks" if look % 2 else "paved")].append(ring(34))
    by_class = lambda lo, hi, conc: [s for s, e in zip(road_shapes, E) if lo <= e["cls"] < hi and e["concrete"] == conc]
    layers = [
        ("yard", yards + A["homes"] + [e["line"].buffer(330) for e in E if e["cls"] <= 3]),
        ("verge", [e["line"].buffer(380) for e in E if e["cls"] <= 6 and zone_of(*e["path"].at(e["path"].length / 2)[:2]) in (CANTONMENT, BUNGALOW, OFFICE)]),
        ("farm", A["farm"]), ("scrub", A["scrub"] + A["wood"]), ("mud", A["mud"]), ("paved", A["paved"]),
        ("garden", plots["garden"]), ("swept", plots["swept"]), ("slabs", plots["slabs"]), ("paved", plots["paved"]), ("blocks", plots["blocks"]), ("tiles", plots["tiles"]),
        ("grass", A["green"]), ("lawn", A["lawn"]), ("sand", A["sand"]), ("pitch", A["pitch"]), ("court", A["court"]), ("parking", A["parking"]), ("runway", A["runway"]),
        ("ballast", A["ballast"] + [l.buffer(26, cap_style=2) for l in T["rails"]]),
        ("bank", [w.buffer(45) for w in A["water"]]), ("water", A["water"]), ("pool", A["pool"]),
        ("foot", foot_shapes), ("lane", by_class(4, 9, False)), ("road", by_class(0, 4, False)), ("concrete", by_class(0, 9, True)),
        ("highway", [s for s, e in zip(road_shapes, E) if e.get("hw")]),
    ]
    lay = [(M[n], g, STRtree(g)) for n, g in layers if g]
    mark_tree = STRtree([m[0] for m in marks]) if marks else None
    shadow_tree = STRtree(shadows) if shadows else None
    rail_u = T["rails"]
    rail_tree = STRtree(rail_u) if rail_u else None
    foot_tree = STRtree(foot_shapes) if foot_shapes else None
    wet_tree = STRtree(A["water"]) if A["water"] else None
    big_roads = (M["road"], M["lane"], M["concrete"], M["highway"])
    hw_shapes = [s for s, e in zip(road_shapes, E) if e.get("hw")]
    hw_tree = STRtree(hw_shapes) if hw_shapes else None
    guard_tree = STRtree([g[0] for g in guard]) if guard else None
    # walls of the decks: "u" up top (the parapets), and down below the low end of each ramp and the pillars
    solid_lines = {"u": [LineString(l) for l in T.get("walls_up", [])],
                   "g": [LineString(l) for l in T.get("walls_down", [])] + feet}
    solid_trees = {k: STRtree(v) for k, v in solid_lines.items() if v}
    line_tree = STRtree(edge_lines) if edge_lines else None
    main_shapes = [s for s, e in zip(road_shapes, E) if e["cls"] < 4]
    main_tree = STRtree(main_shapes) if main_shapes else None

    def ground(cx, cy):
        b = box(cx * CH, cy * CH, (cx + 1) * CH, (cy + 1) * CH)
        big = b.buffer(60, join_style=2)
        mesh = ([], [], {})
        road_u = None
        for mat, g, tr in lay:
            u = local(tr, g, big)
            if u is None:
                continue
            if mat in big_roads:
                road_u = u if road_u is None else unary_union([road_u, u])
            u = u.intersection(b)
            if mat in big_roads or mat == M["foot"]:
                u = u.simplify(0.7)
            tri(mesh, u, mat)
            if mat in (M["garden"], M["blocks"], M["tiles"]):
                # a low stone edging, the sort that never stopped a rickshaw
                for l in lines(unary_union(polys(local(tr, g, big))).simplify(1.0).boundary.intersection(b)):
                    stroke(mesh, l, 1.3, M["edging"])
            if mat == M["ballast"] and rail_tree is not None:
                for i in rail_tree.query(big, predicate="intersects"):
                    for s in lines(rail_u[i].intersection(b)):
                        stroke(mesh, s, 13, M["sleeper"])
                        for o in (-8, 8):
                            for q in lines(s.offset_curve(o)):
                                stroke(mesh, q, 1.1, M["rail"])
        if road_u is not None:
            if mark_tree is not None:
                for i in mark_tree.query(b, predicate="intersects"):
                    g, m, at = marks[int(i)]
                    if at:
                        x, y, ux, uy = at
                        tri(mesh, g.intersection(b), m, lambda X, Y: round((X - x) * -uy + (Y - y) * ux + 500, 1))
                    else:
                        tri(mesh, g.intersection(b), m)
            rim = road_u.simplify(0.7).boundary.intersection(b)
            main_u = local(main_tree, main_shapes, big)
            zone = main_u.buffer(1.6) if main_u is not None else Polygon()
            for l in lines(rim.difference(zone)):
                stroke(mesh, l, 1.1, M["gutter"])
            hw_u = local(hw_tree, hw_shapes, big)
            kerbs = rim.intersection(zone)
            if hw_u is not None:
                kerbs = kerbs.difference(hw_u.buffer(1.6))       # the highway has barriers instead
            for l in lines(kerbs):
                stroke(mesh, l, 1.5, M["kerb"])
            if line_tree is not None:
                for i in line_tree.query(b, predicate="intersects"):
                    for s in lines(edge_lines[int(i)].intersection(b)):
                        stroke(mesh, s, 0.9, M["line"])
        if guard_tree is not None:
            for i in guard_tree.query(b, predicate="intersects"):
                l, mat = guard[int(i)]
                for s in lines(l.intersection(b)):
                    # a raised thing: its shadow falls to the south-east, then the barrier, then (the wall) its top
                    stroke(mesh, affinity.translate(s, 1.6, 2.0), 3.6 if mat == M["jersey"] else 2.4, M["shadow"])
                    stroke(mesh, s, 3.0 if mat == M["jersey"] else 1.6, mat)
                    if mat == M["jersey"]:
                        stroke(mesh, s, 1.1, M["jersey_top"])
            wet = local(wet_tree, A["water"], big)
            foot_u = local(foot_tree, foot_shapes, big)
            if wet is not None and foot_u is not None:
                for l in lines(foot_u.boundary.intersection(wet).intersection(b)):
                    stroke(mesh, l, 2.2, M["railing"])
        sh = local(shadow_tree, shadows, b)
        if sh is not None:
            tri(mesh, sh.intersection(b).simplify(1.0), M["shadow"])
        return mesh

    # --- lists for the game, measured from each square's corner ---------------------------------------
    lists = collections.defaultdict(lambda: collections.defaultdict(list))

    def put(key, x, y, row):
        if x0 <= x < x1 and y0 <= y < y1:
            k = (int(x // CH), int(y // CH))
            lists[k][key] += row(k[0] * CH, k[1] * CH)

    for p, s, f, look in solids:
        c = p.centroid
        if not (x0 <= c.x < x1 and y0 <= c.y < y1):
            continue
        p = Polygon([(round(a), round(b)) for a, b in p.exterior.coords])     # whole pixels can cross a thin corner
        if not p.is_valid:
            p = max(polys(p.buffer(0)), key=lambda g: g.area, default=Polygon())
            p = Polygon([(round(a), round(b)) for a, b in p.exterior.coords]) if not p.is_empty else p
        if p.is_empty or not p.is_valid or p.area < 400:
            continue
        q = shapely.geometry.polygon.orient(p, 1.0)
        k = (int(c.x // CH), int(c.y // CH))
        lists[k]["b"].append([s, f, look] + [round(v) for a in q.exterior.coords[:-1] for v in (a[0] - k[0] * CH, a[1] - k[1] * CH)])
        stats["buildings"] += 1
    for x, y, r, _, kind in trees:
        put("t", x, y, lambda a, b: [round(x - a), round(y - b), round(r), kind])
        stats["trees"] += x0 <= x < x1 and y0 <= y < y1
    for k_, x, y, ang in props:
        put("p", x, y, lambda a, b: [k_, round(x - a), round(y - b), round(ang, 2)])
        stats["props"] += x0 <= x < x1 and y0 <= y < y1
    for x, y, s in potholes:
        put("h", x, y, lambda a, b: [round(x - a), round(y - b), round(s, 1)])
    for x, y, ux, uy, hw in breakers:
        put("k", x, y, lambda a, b: [round(x - a), round(y - b), round(ux, 3), round(uy, 3), round(hw)])
    for kind, x, y, ux, uy, size, look in tall:
        put("c", x, y, lambda a, b: [kind, round(x - a, 1), round(y - b, 1), round(ux, 3), round(uy, 3), round(size, 1), look])
        stats["tall"] += 1
    for k, row in decks.items():
        lists[k]["d"] = row
    for x, y, kind, name, sub in T["labels"]:
        if x0 <= x < x1 and y0 <= y < y1:
            k = (int(x // CH), int(y // CH))
            lists[k]["n"].append([round(x - k[0] * CH), round(y - k[1] * CH), kind, name] + ([sub] if sub else []))
            stats["labels"] += 1

    out = []
    for cy in range(int(y0 // CH), math.ceil(y1 / CH)):
        for cx in range(int(x0 // CH), math.ceil(x1 / CH)):
            b = box(cx * CH, cy * CH, (cx + 1) * CH, (cy + 1) * CH)
            if not water_solid.is_empty and water_solid.intersects(b):
                for p in polys(water_solid.intersection(b)):
                    for q in shapely.constrained_delaunay_triangles(p).geoms if p.interiors else [p]:
                        if q.area > 60:
                            lists[(cx, cy)]["w"].append([round(v) for a in q.exterior.coords[:-1] for v in (a[0] - cx * CH, a[1] - cy * CH)])
            if guard_tree is not None:
                # the barriers again, as lines the game makes solid
                for i in guard_tree.query(b, predicate="intersects"):
                    for s in lines(guard[int(i)][0].intersection(b)):
                        lists[(cx, cy)]["g"].append([round(v, 1) for a in s.coords for v in (a[0] - cx * CH, a[1] - cy * CH)])
            for key, tr in solid_trees.items():
                for i in tr.query(b, predicate="intersects"):
                    for s in lines(solid_lines[key][int(i)].intersection(b)):
                        lists[(cx, cy)][key].append([round(v, 1) for a in s.coords for v in (a[0] - cx * CH, a[1] - cy * CH)])
            V, I, _ = ground(cx, cy)
            a = np.asarray(V, dtype=np.float32).reshape(-1, 4)
            pos = a[:, :2] - np.float32((cx * CH, cy * CH))
            data = pos.astype("<f4").tobytes() + a[:, 2:].astype("<f4").tobytes() + np.asarray(I, dtype="<i4").tobytes()
            text = json.dumps(lists[(cx, cy)], ensure_ascii=False, separators=(",", ":")).encode("utf8") if (cx, cy) in lists else b""
            out.append((cx, cy, len(V), len(I), zlib.compress(data, 9), len(text), zlib.compress(text, 9) if text else b""))
    return out, dict(stats)
