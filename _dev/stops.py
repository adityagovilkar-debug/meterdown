"""Real tea stalls, vada pav stalls and public toilets from the map, for the stops beside the road.

build_city.py calls real_stops() and stores the result in data/city.json as "stops": [kind, name, x, y],
kind 0 tea, 1 vada pav, 2 urinal. The game snaps each to its road and fills the gaps with its own.
Run on its own to update data/city.json without rebuilding the city:  python stops.py
"""
import json, math, os, re

HERE = os.path.dirname(os.path.abspath(__file__))
TEA = re.compile(r"amrut ?tulya|amrit ?tulya|\btea\b|\bchai\b|\bchaha\b|\bcha\b|चहा|अमृततुल्य|चाय(?!न)|yewale|irani", re.I)
VADA = re.compile(r"vada ?pa[vw]|wada ?pa[vw]|vadapav|wadapav|wade ?wal|vade ?wal|वडापाव|वडा पाव|वडेवाले", re.I)
NOT = re.compile(r"hospital|clinic|centre for|center for|quarters|school|college|stem cell|psycholog|museum", re.I)


def real_stops(points, xy):
    out = []
    for p in points:
        t = p["tags"]
        name = t.get("name:mr") or t.get("name") or t.get("name:en") or ""
        words = " ".join([t.get("name", ""), t.get("name:en", ""), t.get("name:mr", ""), t.get("cuisine", "")])
        kind = None
        if t.get("amenity") == "toilets":
            kind = 2
        elif NOT.search(words):
            continue
        elif TEA.search(words) and t.get("amenity", "cafe") in ("cafe", "fast_food", "restaurant"):
            kind = 0
        elif VADA.search(words) and t.get("amenity", "fast_food") in ("fast_food", "restaurant", "cafe"):
            kind = 1
        if kind is None:
            continue
        x, y = xy(*p["at"])
        if len(name) > 28:
            name = name[:28].rsplit(" ", 1)[0]
        out.append([kind, name, round(x), round(y)])
    return out


if __name__ == "__main__":
    import build_city
    points = json.load(open(os.path.join(HERE, "cache", "points.json"), encoding="utf8"))
    path = os.path.join(HERE, "..", "data", "city.json")
    city = json.load(open(path, encoding="utf8"))
    city["stops"] = [s for s in real_stops(points, build_city.xy) if 0 <= s[2] <= build_city.W and 0 <= s[3] <= build_city.H]
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf8") as f:
        json.dump(city, f, ensure_ascii=False, separators=(",", ":"))
    os.replace(tmp, path)
    print(len(city["stops"]), "real stops:", [sum(1 for s in city["stops"] if s[0] == k) for k in range(3)])
