"""Download the height of the ground and what covers it, for the map's box only, into cache/.

    cache/dem.npz        heights in metres, Copernicus GLO-30 (about 30 m apart)
    cache/landcover.npz  ESA WorldCover 2021, one class every 10 m:
                         10 trees, 20 shrubs, 30 grass, 40 crops, 50 built-up, 60 bare, 80 water, 90 wetland

Both are open data on Amazon's servers and are read over the internet a block at a time, so only the part
round Pune comes down (a few MB). Needs rasterio:  python fetch_terrain.py

Credits (also in the README and on the title screen):
  Copernicus DEM GLO-30, © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018, provided under
  COPERNICUS by the European Union and ESA.
  ESA WorldCover 2021, © ESA WorldCover project, contains modified Copernicus Sentinel data (2021), CC BY 4.0.
"""
import os
import numpy as np
import rasterio
from rasterio.windows import from_bounds

HERE = os.path.dirname(os.path.abspath(__file__))
CACHE = os.path.join(HERE, "cache")
LAT_TOP, LAT_BOT, LON_L, LON_R = 18.6150, 18.4780, 73.6750, 73.9750      # as in build_city.py
PAD = 0.01                                                              # a little beyond, for smoothing
SOURCES = {
    "dem": "https://copernicus-dem-30m.s3.amazonaws.com/Copernicus_DSM_COG_10_N18_00_E073_00_DEM/Copernicus_DSM_COG_10_N18_00_E073_00_DEM.tif",
    "landcover": "https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/ESA_WorldCover_10m_2021_v200_N18E072_Map.tif",
}


def fetch(name, url):
    with rasterio.Env(GDAL_DISABLE_READDIR_ON_OPEN="EMPTY_DIR", CPL_VSIL_CURL_ALLOWED_EXTENSIONS=".tif", GDAL_HTTP_MAX_RETRY="3"):
        with rasterio.open("/vsicurl/" + url) as src:
            win = from_bounds(LON_L - PAD, LAT_BOT - PAD, LON_R + PAD, LAT_TOP + PAD, src.transform).round_offsets().round_lengths()
            a = src.read(1, window=win)
            t = src.window_transform(win)
    # top-left corner and the size of one cell, in degrees
    np.savez_compressed(os.path.join(CACHE, name + ".npz"), data=a, lon0=t.c, lat0=t.f, dlon=t.a, dlat=t.e)
    print(name, a.shape, a.dtype, "from", round(t.f, 4), round(t.c, 4))
    return a


if __name__ == "__main__":
    os.makedirs(CACHE, exist_ok=True)
    dem = fetch("dem", SOURCES["dem"])
    print("  heights", round(float(dem.min()), 1), "to", round(float(dem.max()), 1), "m")
    lc = fetch("landcover", SOURCES["landcover"])
    k, n = np.unique(lc, return_counts=True)
    print("  cover", {int(a): round(100 * b / lc.size, 1) for a, b in zip(k, n)}, "%")
