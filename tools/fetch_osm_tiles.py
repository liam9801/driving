#!/usr/bin/env python3
"""Resumable tiled Overpass fetcher for Port Melbourne (VIC 3207).

Overpass rejects single gigantic suburb-wide queries when its queue is busy, so
we tile the bounding box, cache each tile on disk and retry with exponential
backoff. Re-running the script resumes where it stopped.
"""
from __future__ import annotations

import json
import math
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

SOUTH, WEST, NORTH, EAST = -37.8560, 144.8900, -37.8100, 144.9460
LAT_STEP, LON_STEP = 0.0058, 0.0080
CACHE = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                     "data", "osm_cache")
ENDPOINTS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
    "https://overpass.osm.ch/api/interpreter",
]

QUERY = """[out:json][timeout:120];
(
  way["building"]({s},{w},{n},{e});
  way["highway"]({s},{w},{n},{e});
  way["man_made"~"^(pier|breakwater|groyne)$"]({s},{w},{n},{e});
  way["natural"~"^(coastline|water|beach|sand)$"]({s},{w},{n},{e});
  way["leisure"]({s},{w},{n},{e});
  way["railway"~"^(rail|light_rail|tram)$"]({s},{w},{n},{e});
  way["amenity"]["name"]({s},{w},{n},{e});
  way["tourism"]["name"]({s},{w},{n},{e});
  node["amenity"]["name"]({s},{w},{n},{e});
  node["tourism"]["name"]({s},{w},{n},{e});
);
out geom tags;"""


def log(msg: str) -> None:
    print(msg, flush=True)


def tiles() -> list[tuple[int, int, float, float, float, float]]:
    out = []
    lat = SOUTH
    iy = 0
    while lat < NORTH - 1e-9:
        lon = WEST
        ix = 0
        while lon < EAST - 1e-9:
            out.append((ix, iy, lat, lon, min(lat + LAT_STEP, NORTH),
                        min(lon + LON_STEP, EAST)))
            lon += LON_STEP
            ix += 1
        lat += LAT_STEP
        iy += 1
    return out


def fetch_one(s: float, w: float, n: float, e: float) -> dict | None:
    body = urllib.parse.urlencode(
        {"data": QUERY.format(s=f"{s:.4f}", w=f"{w:.4f}", n=f"{n:.4f}", e=f"{e:.4f}")}
    ).encode()
    for attempt in range(4):
        url = ENDPOINTS[attempt % len(ENDPOINTS)]
        try:
            req = urllib.request.Request(
                url, data=body,
                headers={"User-Agent": "PortMelbourneGodotSim/1.0 (offline bake)",
                         "Accept": "application/json"})
            with urllib.request.urlopen(req, timeout=110) as resp:
                raw = resp.read()
            data = json.loads(raw)
            if "elements" not in data:
                raise ValueError("no elements key")
            return data
        except (urllib.error.HTTPError, urllib.error.URLError, ValueError, TimeoutError) as exc:
            log(f"    retry {attempt + 1}: {type(exc).__name__} {exc}")
            time.sleep(3 + attempt * 6)
        except Exception as exc:  # noqa: BLE001
            log(f"    retry {attempt + 1}: {exc}")
            time.sleep(3 + attempt * 6)
    return None


def main() -> None:
    os.makedirs(CACHE, exist_ok=True)
    todo = tiles()
    done = failed = 0
    for ix, iy, s, w, n, e in todo:
        path = os.path.join(CACHE, f"tile_{ix:02d}_{iy:02d}.json")
        if os.path.exists(path) and os.path.getsize(path) > 64:
            done += 1
            continue
        log(f"tile {ix},{iy} ({s:.4f},{w:.4f})-({n:.4f},{e:.4f})")
        data = fetch_one(s, w, n, e)
        if data is None:
            failed += 1
            log("    FAILED")
            continue
        with open(path, "w", encoding="utf-8") as fh:
            json.dump(data, fh, separators=(",", ":"))
        done += 1
        log(f"    ok {len(data['elements'])} elements, {os.path.getsize(path)/1e6:.2f} MB")
        time.sleep(0.8)
    log(f"RESUME_STATE cached={done} failed={failed} total={len(todo)}")
    if failed:
        log("re-run to retry missing tiles")
        sys.exit(2)


if __name__ == "__main__":
    main()
