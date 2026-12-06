#!/usr/bin/env python3
"""Bake real Port Melbourne (VIC 3207) geometry into compact JSON for the Godot sim.

Data source: OpenStreetMap (ODbL). Overpass API supplies the street network,
building footprints with real address numbers, coastline, piers, parks and
landmark names. Everything is projected to local metres with north = -Z so the
result lands straight into Godot world space.

Usage:  python3 tools/fetch_osm_data.py
Output: data/port_melbourne_buildings.json
        data/port_melbourne_streets.json
        data/port_melbourne_landmarks.json
        data/port_melbourne_meta.json
"""
from __future__ import annotations

import json
import math
import os
import sys
import time
import urllib.parse
import urllib.request

# Port Melbourne 3207 plus a thin margin (Fishermans Bend / South Melbourne edge).
SOUTH, WEST, NORTH, EAST = -37.8560, 144.8900, -37.8100, 144.9460
LAT0 = (SOUTH + NORTH) / 2.0
LON0 = (WEST + EAST) / 2.0
M_PER_DEG_LAT = 110574.0
M_PER_DEG_LON = 111320.0 * math.cos(math.radians(LAT0))

ENDPOINTS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
]

QUERY = f"""
[out:json][timeout:300];
(
  way["highway"]({SOUTH},{WEST},{NORTH},{EAST});
  way["building"]({SOUTH},{WEST},{NORTH},{EAST});
  way["man_made"~"^(pier|breakwater|groyne)$"]({SOUTH},{WEST},{NORTH},{EAST});
  way["natural"~"^(coastline|water|beach|sand)$"]({SOUTH},{WEST},{NORTH},{EAST});
  way["leisure"~"^(pitch|park|garden|playground|sports_centre|marina)$"]({SOUTH},{WEST},{NORTH},{EAST});
  way["railway"~"^(rail|light_rail|tram)$"]({SOUTH},{WEST},{NORTH},{EAST});
  way["amenity"]["name"]({SOUTH},{WEST},{NORTH},{EAST});
  way["tourism"]["name"]({SOUTH},{WEST},{NORTH},{EAST});
  way["historic"]["name"]({SOUTH},{WEST},{NORTH},{EAST});
  way["shop"]["name"]({SOUTH},{WEST},{NORTH},{EAST});
  node["amenity"]["name"]({SOUTH},{WEST},{NORTH},{EAST});
  node["tourism"]["name"]({SOUTH},{WEST},{NORTH},{EAST});
);
out geom tags;
"""

HIGHWAY_KEEP = {
    "motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link",
    "secondary", "secondary_link", "tertiary", "tertiary_link", "residential",
    "unclassified", "living_street", "pedestrian", "service", "footway", "path",
    "cycleway", "steps", "track",
}


def to_xy(lat: float, lon: float) -> tuple[float, float]:
    """Equirectangular projection to metres. +x east, +z south (Godot friendly)."""
    x = (lon - LON0) * M_PER_DEG_LON
    z = -(lat - LAT0) * M_PER_DEG_LAT
    return round(x, 1), round(z, 1)


def fetch() -> dict:
    body = urllib.parse.urlencode({"data": QUERY}).encode()
    last = None
    for url in ENDPOINTS:
        for attempt in range(3):
            try:
                req = urllib.request.Request(
                    url,
                    data=body,
                    headers={
                        "User-Agent": "PortMelbourneGodotSim/1.0 (offline bake)",
                        "Accept": "application/json",
                    },
                )
                with urllib.request.urlopen(req, timeout=300) as resp:
                    raw = resp.read()
                sys.stderr.write(f"fetched {len(raw)/1e6:.1f} MB from {url}\n")
                return json.loads(raw)
            except Exception as exc:  # noqa: BLE001
                last = exc
                sys.stderr.write(f"{url} attempt {attempt+1} failed: {exc}\n")
                time.sleep(4 + attempt * 4)
    raise SystemExit(f"all Overpass endpoints failed: {last}")


def width_for(cls: str, tags: dict) -> float:
    lanes = tags.get("lanes")
    try:
        lanes_n = max(1, min(6, int(str(lanes).split(";")[0])))
    except (TypeError, ValueError):
        lanes_n = None
    if cls in ("footway", "path", "cycleway", "steps"):
        return 2.0 if cls != "cycleway" else 2.5
    if cls == "pedestrian":
        return 6.0
    if cls == "service":
        return 5.0
    if cls in ("motorway", "trunk", "primary"):
        return 3.4 * (lanes_n or 4)
    if cls == "secondary":
        return 3.3 * (lanes_n or 2) + 0.6
    if cls == "tertiary":
        return 3.2 * (lanes_n or 2)
    return 3.0 * (lanes_n or 2)


def main() -> None:
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out_dir = os.path.join(root, "data")
    os.makedirs(out_dir, exist_ok=True)
    payload = fetch()
    elements = payload.get("elements", [])

    buildings = []
    streets = []
    landmarks = []
    coast = []
    water = []
    for el in elements:
        tags = el.get("tags", {}) or {}
        if el.get("type") != "way":
            continue
        geom = el.get("geometry") or []
        pts = [to_xy(p["lat"], p["lon"]) for p in geom if "lat" in p]
        if len(pts) < 2:
            continue
        name = tags.get("name", "")
        hw = tags.get("highway")
        bld = tags.get("building")

        if bld and len(pts) >= 3:
            area = abs(sum(pts[i][0] * pts[i - 1][1] - pts[i - 1][0] * pts[i][1]
                           for i in range(len(pts)))) * 0.5
            if area < 12.0:  # skip sheds/garages too small to read
                continue
            buildings.append({
                "n": name,
                "hn": tags.get("addr:housenumber", ""),
                "st": tags.get("addr:street", ""),
                "b": bld,
                "lv": tags.get("building:levels", ""),
                "p": pts,
            })
            continue

        if hw in HIGHWAY_KEEP:
            streets.append({
                "n": name,
                "c": hw,
                "w": round(width_for(hw, tags), 1),
                "o": tags.get("oneway", ""),
                "p": pts,
                "max": tags.get("maxspeed", ""),
                "br": tags.get("bridge", ""),
                "tn": tags.get("tunnel", ""),
            })
            continue

        if tags.get("man_made") in ("pier", "breakwater", "groyne"):
            landmarks.append({"k": tags["man_made"], "n": name, "p": pts})
            continue
        if tags.get("natural") == "coastline":
            coast.append(pts)
            continue
        if tags.get("natural") in ("water", "beach", "sand"):
            water.append({"k": tags["natural"], "n": name, "p": pts})
            continue
        if tags.get("leisure") or name:
            kind = (tags.get("leisure") or tags.get("amenity") or tags.get("tourism")
                    or tags.get("historic") or tags.get("shop") or tags.get("railway") or "place")
            sheet = tags.get("sport", "")
            landmarks.append({"k": str(kind), "n": name, "p": pts, "sport": sheet})

    # Landmark nodes (named pubs, clubs, stations...) carry a single point.
    for el in elements:
        if el.get("type") != "node":
            continue
        tags = el.get("tags", {}) or {}
        if not el.get("lat"):
            continue
        pt = [to_xy(el["lat"], el["lon"])]
        kind = (tags.get("amenity") or tags.get("tourism") or tags.get("historic")
                or tags.get("shop") or tags.get("railway") or "place")
        landmarks.append({"k": str(kind), "n": tags.get("name", ""), "p": pt})

    streets = [s for s in streets if s["n"] or s["c"] in ("primary", "secondary", "tertiary")]
    buildings = [b for b in buildings if len(b["p"]) >= 3]

    meta = {
        "source": "OpenStreetMap contributors (ODbL 1.0)",
        "bbox": [SOUTH, WEST, NORTH, EAST],
        "origin": [LAT0, LON0],
        "metres_per_deg": [M_PER_DEG_LAT, M_PER_DEG_LON],
        "counts": {
            "buildings": len(buildings),
            "streets": len(streets),
            "landmarks": len(landmarks),
            "coastline": len(coast),
        },
    }
    for fname, data in (
        ("port_melbourne_buildings.json", buildings),
        ("port_melbourne_streets.json", streets),
        ("port_melbourne_landmarks.json", landmarks),
        ("port_melbourne_coast.json", {"coast": coast, "water": water}),
        ("port_melbourne_meta.json", meta),
    ):
        path = os.path.join(out_dir, fname)
        with open(path, "w", encoding="utf-8") as fh:
            json.dump(data, fh, separators=(",", ":"), ensure_ascii=False)
        sys.stderr.write(f"{fname}: {os.path.getsize(path)/1e6:.2f} MB\n")
    print(json.dumps(meta["counts"], indent=2))


if __name__ == "__main__":
    main()
