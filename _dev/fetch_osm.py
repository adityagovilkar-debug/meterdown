"""Fetch the map data of Pune that build_city.py needs, into cache/. Nothing here runs in the game.

  OpenStreetMap: the ready-made western India extract from Geofabrik (about 225 MB), cut down to the
  area of the game. Roads, buildings, land use, water, rail, metro, named places.
  Microsoft Global ML Building Footprints: outlines traced from satellite photos, for the buildings
  OpenStreetMap does not have yet.
  Both are under the Open Database License.

Needs Python with osmium (pip install osmium). Usage: python fetch_osm.py WORK_FOLDER
WORK_FOLDER keeps the big raw downloads; it can be deleted afterwards. Files already there are reused."""
import csv, gzip, io, json, math, os, sys, time, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
CACHE = os.path.join(HERE, "cache")
os.makedirs(CACHE, exist_ok=True)
LAT_TOP, LAT_BOT, LON_L, LON_R = 18.6150, 18.4780, 73.6750, 73.9750
PAD = 0.004
PBF = "https://download.geofabrik.de/asia/india/western-zone-latest.osm.pbf"
LINKS = "https://minedbuildings.z5.web.core.windows.net/global-buildings/dataset-links.csv"
HEAD = {"User-Agent": "hobby-map-builder/2.0"}
t0 = time.time()


def log(*a):
    print(f"[{time.time() - t0:6.1f}s]", *a, flush=True)


def download(url, path):
    if os.path.exists(path):
        log(os.path.basename(path), "already here")
        return
    with urllib.request.urlopen(urllib.request.Request(url, headers=HEAD), timeout=120) as r, open(path + ".part", "wb") as f:
        while True:
            b = r.read(1 << 20)
            if not b:
                break
            f.write(b)
    os.replace(path + ".part", path)
    log(os.path.basename(path), round(os.path.getsize(path) / 1e6, 1), "MB")


def save(name, data):
    with open(os.path.join(CACHE, name), "w", encoding="utf8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
    log(name, len(data), "items", round(os.path.getsize(os.path.join(CACHE, name)) / 1e6, 1), "MB")


def inside(la, lo, pad=PAD):
    return LAT_BOT - pad <= la <= LAT_TOP + pad and LON_L - pad <= lo <= LON_R + pad


AREA_KEYS = ("natural", "leisure", "landuse", "amenity", "historic", "aeroway", "waterway")
PLACE_KEYS = ("amenity", "tourism", "historic", "shop", "office", "leisure", "building", "healthcare", "aeroway",
              "railway", "place", "natural", "landuse", "man_made", "public_transport")


def read_osm(pbf):
    """Four lists of plain dictionaries: roads, buildings, areas, points. Every shape is [[lat, lon], …]."""
    import osmium
    want_rel = {}                     # relation id -> (tags, [(way id, role)])
    member = set()
    for r in osmium.FileProcessor(pbf, osmium.osm.RELATION):
        t = dict(r.tags)
        if t.get("type") != "multipolygon" or not any(k in t for k in AREA_KEYS + ("building",)):
            continue
        ms = [(m.ref, m.role) for m in r.members if m.type == "w"]
        want_rel[r.id] = (t, ms)
        member.update(i for i, _ in ms)
    log("relations to look at", len(want_rel))
    roads, buildings, areas, points, shape = [], [], [], [], {}
    fp = osmium.FileProcessor(pbf, osmium.osm.NODE | osmium.osm.WAY).with_locations().with_filter(osmium.filter.EmptyTagFilter().enable_for(osmium.osm.NODE))
    for o in fp:
        if o.is_node():
            la, lo = o.location.lat, o.location.lon
            if inside(la, lo):
                points.append({"id": o.id, "tags": dict(o.tags), "at": [la, lo]})
            continue
        ns = o.nodes
        if not len(ns):
            continue
        hit = False
        for n in (ns[0], ns[len(ns) // 2], ns[-1]):
            if n.location.valid() and inside(n.location.lat, n.location.lon):
                hit = True
                break
        tags = dict(o.tags)
        big = any(k in tags for k in ("highway", "railway", "waterway", "natural", "landuse"))
        if not hit and not big and o.id not in member:
            continue
        g = [[round(n.location.lat, 7), round(n.location.lon, 7)] for n in ns if n.location.valid()]
        if not hit and not any(inside(*p) for p in g):
            if o.id in member and g and abs(g[0][0] - 18.55) < 0.5 and abs(g[0][1] - 73.83) < 0.5:
                shape[o.id] = g
            continue
        if o.id in member:
            shape[o.id] = g
        e = {"id": o.id, "tags": tags, "geom": g}
        if "highway" in tags:
            e["nodes"] = [n.ref for n in ns if n.location.valid()]
            roads.append(e)
        elif "building" in tags:
            buildings.append(e)
        elif any(k in tags for k in AREA_KEYS + ("railway", "tourism", "office", "shop", "man_made")):
            areas.append(e)
    log("ways read; member shapes", len(shape))
    for rid, (t, ms) in want_rel.items():
        parts = [(role, shape[i]) for i, role in ms if i in shape]
        if parts and any(inside(*p) for _, g in parts for p in g):
            (buildings if "building" in t else areas).append({"id": -rid, "tags": t, "parts": parts})
    return roads, buildings, areas, points


def quadkey(lat, lon, z):
    n = 1 << z
    x = int((lon + 180) / 360 * n)
    y = int((1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n)
    return "".join(str(((x >> i) & 1) | (((y >> i) & 1) << 1)) for i in range(z - 1, -1, -1))


def footprints(work):
    download(LINKS, os.path.join(work, "dataset-links.csv"))
    want = {quadkey(la, lo, 9) for la in (LAT_TOP, LAT_BOT) for lo in (LON_L, (LON_L + LON_R) / 2, LON_R)}
    with open(os.path.join(work, "dataset-links.csv"), encoding="utf8") as f:
        rows = [r for r in csv.DictReader(f) if r["Location"] == "India" and r["QuadKey"].zfill(9) in want]
    log("footprint files", [(r["QuadKey"], r["Size"]) for r in rows])
    out = []
    for r in rows:
        path = os.path.join(work, f"footprints-{r['QuadKey']}.csv.gz")
        download(r["Url"], path)
        with gzip.open(path, "rt", encoding="utf8") as f:
            for line in f:
                g = json.loads(line)
                c = g["geometry"]["coordinates"][0]
                if inside(c[0][1], c[0][0], 0):
                    out.append([round(g["properties"].get("height", -1), 1)] + [round(v, 6) for p in c[:-1] for v in (p[1], p[0])])
    return out


if __name__ == "__main__":
    work = sys.argv[1]
    os.makedirs(work, exist_ok=True)
    pbf = os.path.join(work, "western-zone.osm.pbf")
    download(PBF, pbf)
    for name, data in zip(("roads.json", "buildings.json", "areas.json", "points.json"), read_osm(pbf)):
        save(name, data)
    save("footprints.json", footprints(work))
