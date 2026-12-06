#!/usr/bin/env python3
"""Fetch Port Melbourne geometry from the OpenStreetMap read API.

Overpass is capacity-limited and drops suburb-sized queries, so this uses
api.openstreetmap.org/api/0.6/map in 0.008 deg tiles (well inside the 50k node
limit), caches each raw response and resumes after interruption.

The east edge reaches Aughtie Drive and MSAC in Albert Park, so the GPS can
actually route there from Port Melbourne.

Usage: python3 tools/fetch_osm_api.py
"""
from __future__ import annotations

import os
import sys
import time
import urllib.error
import urllib.request

SOUTH, WEST, NORTH, EAST = -37.8520, 144.8980, -37.8120, 144.9800
STEP = 0.0080
CACHE = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                     "data", "osm_cache")
UA = "PortMelbourneGodotSim/1.0 (offline bake; +https://example.invalid)"


def log(m: str) -> None:
    print(m, flush=True)


def tiles() -> list[tuple[int, int, float, float, float, float]]:
    out = []
    iy = 0
    lat = SOUTH
    while lat < NORTH - 1e-9:
        ix = 0
        lon = WEST
        while lon < EAST - 1e-9:
            out.append((ix, iy, lat, lon, min(lat + STEP, NORTH), min(lon + STEP, EAST)))
            lon += STEP
            ix += 1
        lat += STEP
        iy += 1
    return out


def fetch(s: float, w: float, n: float, e: float) -> bytes | None:
    url = f"https://api.openstreetmap.org/api/0.6/map?bbox={w:.6f},{s:.6f},{e:.6f},{n:.6f}"
    for attempt in range(4):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=90) as resp:
                return resp.read()
        except urllib.error.HTTPError as exc:
            log(f"    http {exc.code} attempt {attempt + 1}")
            if exc.code == 429:
                time.sleep(15 + attempt * 15)
            else:
                time.sleep(3 + attempt * 5)
        except Exception as exc:  # noqa: BLE001
            log(f"    {type(exc).__name__} attempt {attempt + 1}: {exc}")
            time.sleep(3 + attempt * 5)
    return None


def main() -> None:
    os.makedirs(CACHE, exist_ok=True)
    todo = tiles()
    ok = fail = skip = 0
    for ix, iy, s, w, n, e in todo:
        path = os.path.join(CACHE, f"api_{ix:02d}_{iy:02d}.osm")
        if os.path.exists(path) and os.path.getsize(path) > 5000:
            skip += 1
            continue
        log(f"tile {ix},{iy}  {s:.4f},{w:.4f} .. {n:.4f},{e:.4f}")
        raw = fetch(s, w, n, e)
        if raw is None or len(raw) < 500:
            fail += 1
            log("    FAILED")
            continue
        with open(path, "wb") as fh:
            fh.write(raw)
        ok += 1
        log(f"    {len(raw)/1e6:.2f} MB")
        time.sleep(0.4)
    log(f"done new={ok} cached={skip} failed={fail} tiles={len(todo)}")
    if fail:
        sys.exit(2)


if __name__ == "__main__":
    main()
