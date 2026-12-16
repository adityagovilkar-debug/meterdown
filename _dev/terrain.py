"""The lie of the land, for the game: heights for hills and slopes, and what covers the ground.

    data/terrain.bin   TCH1, columns, rows, cell size in pixels, then heights in metres (float32), one per grid
                       point, row by row; point (i, j) is at (i * cell, j * cell)
    data/cover.bin     TCC1, columns, rows, cell size, then zlib-packed bytes, one per 10 m cell:
                       0 nothing known, 1 trees, 2 scrub, 3 grass, 4 crops, 5 built-up, 6 bare, 7 water, 8 wetland
    WORK/cover.npy     the same cover grid, for tiles.py (trees)

From cache/dem.npz and cache/landcover.npz (fetch_terrain.py). The height model measures the tops of roofs and
trees, so built-up and wooded ground is first pressed down to the ground between them, then everything is smoothed.
Run on its own:  python terrain.py WORK_FOLDER
"""
import math, os, struct, sys, zlib
import numpy as np
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
CACHE = os.path.join(HERE, "cache")
OUT = os.path.join(HERE, "..", "data")
LAT_TOP, LAT_BOT, LON_L, LON_R = 18.6150, 18.4780, 73.6750, 73.9750      # as in build_city.py
PX = 10.0
KX = 111320.0 * math.cos(math.radians((LAT_TOP + LAT_BOT) / 2)) * PX
KY = 110650.0 * PX
W, H = (LON_R - LON_L) * KX, (LAT_TOP - LAT_BOT) * KY
HCELL = 200.0          # heights every 20 m
CCELL = 100.0          # cover every 10 m
CODES = {10: 1, 20: 2, 30: 3, 40: 4, 50: 5, 60: 6, 80: 7, 90: 8, 95: 8}


def _source_index(src, xs, ys):
    """Rows and columns in a source grid for game points."""
    lon = LON_L + xs / KX
    lat = LAT_TOP - ys / KY
    col = (lon - float(src["lon0"])) / float(src["dlon"]) - 0.5
    row = (lat - float(src["lat0"])) / float(src["dlat"]) - 0.5
    return row, col


def cover_grid():
    src = np.load(os.path.join(CACHE, "landcover.npz"))
    nx, ny = math.ceil(W / CCELL), math.ceil(H / CCELL)
    xs, ys = np.meshgrid((np.arange(nx) + 0.5) * CCELL, (np.arange(ny) + 0.5) * CCELL)
    row, col = _source_index(src, xs, ys)
    raw = src["data"][np.clip(np.rint(row).astype(int), 0, src["data"].shape[0] - 1), np.clip(np.rint(col).astype(int), 0, src["data"].shape[1] - 1)]
    lut = np.zeros(256, np.uint8)
    for k, v in CODES.items():
        lut[k] = v
    return lut[raw]


def height_grid():
    src = np.load(os.path.join(CACHE, "dem.npz"))
    h = src["data"].astype(np.float64)
    # Roofs and tree tops stand on the ground: press down the built-up and wooded parts with a 150 m opening
    # (the lowest nearby, then the highest of those), which leaves hills, far wider than that, alone.
    lc = np.load(os.path.join(CACHE, "landcover.npz"))
    r, c = _source_index(lc, *np.meshgrid(((np.arange(h.shape[1]) + 0.5) * float(src["dlon"]) + float(src["lon0"]) - LON_L) * KX,
                                          (LAT_TOP - ((np.arange(h.shape[0]) + 0.5) * float(src["dlat"]) + float(src["lat0"]))) * KY))
    cov = lc["data"][np.clip(np.rint(r).astype(int), 0, lc["data"].shape[0] - 1), np.clip(np.rint(c).astype(int), 0, lc["data"].shape[1] - 1)]
    tall = ndimage.uniform_filter(np.isin(cov, (10, 50)).astype(np.float64), 3)
    opened = ndimage.grey_opening(h, size=(5, 5))
    h = h * (1 - tall) + opened * tall
    h = ndimage.gaussian_filter(h, 1.1)
    nx, ny = math.ceil(W / HCELL) + 1, math.ceil(H / HCELL) + 1
    xs, ys = np.meshgrid(np.arange(nx) * HCELL, np.arange(ny) * HCELL)
    row, col = _source_index(src, xs, ys)
    return ndimage.map_coordinates(h, [row, col], order=3, mode="nearest").astype(np.float32)


def build(work):
    hg = height_grid()
    with open(os.path.join(OUT, "terrain.bin"), "wb") as f:
        f.write(struct.pack("<4s2if", b"TCH1", hg.shape[1], hg.shape[0], HCELL))
        f.write(hg.astype("<f4").tobytes())
    cg = cover_grid()
    with open(os.path.join(OUT, "cover.bin"), "wb") as f:
        f.write(struct.pack("<4s2if", b"TCC1", cg.shape[1], cg.shape[0], CCELL))
        f.write(zlib.compress(cg.tobytes(), 9))
    np.save(os.path.join(work, "cover.npy"), cg)
    print(f"    terrain: heights {hg.shape[1]}x{hg.shape[0]}, {hg.min():.0f} to {hg.max():.0f} m; cover {cg.shape[1]}x{cg.shape[0]}")
    return hg, cg


if __name__ == "__main__":
    os.makedirs(sys.argv[1], exist_ok=True)
    build(sys.argv[1])
