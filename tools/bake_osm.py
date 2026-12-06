#!/usr/bin/env python3
"""Bake cached OSM XML tiles into the compact JSON the Godot sim loads.

Outputs (data/):
  port_melbourne_streets.json    full street network with class + width
  port_melbourne_buildings.json  real footprints, real address numbers
  port_melbourne_landmarks.json  piers, parks, reserves, named places
  port_melbourne_coast.json      coastline + water + beaches (metres)
  port_melbourne_meta.json       provenance, bounds, counts

Coordinates are equirectangular metres about ORIGIN, +x east, +z south, which is
exactly Godot's world space (Y up).
"""
from __future__ import annotations

import glob
import json
import math
import os
import sys
import xml.etree.ElementTree as ET

# The survey window now reaches Albert Park and MSAC. The projection origin is
# pinned to the original Port Melbourne centre so every baked coordinate the
# world already uses stays exactly where it was.
SOUTH, WEST, NORTH, EAST = -37.8520, 144.8980, -37.8120, 144.9800
LAT0 = -37.8320
LON0 = 144.9210
M_LAT = 110574.0
M_LON = 111320.0 * math.cos(math.radians(LAT0))
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE = os.path.join(ROOT, "data", "osm_cache")
OUT = os.path.join(ROOT, "data")

KEEP_HIGHWAY = {
    "motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link",
    "secondary", "secondary_link", "tertiary", "tertiary_link", "residential",
    "unclassified", "living_street", "pedestrian", "service", "footway", "path",
    "cycleway", "steps", "track",
}


def xy(lat: float, lon: float) -> tuple[float, float]:
    return (round((lon - LON0) * M_LON, 1), round(-(lat - LAT0) * M_LAT, 1))


def simplify(pts: list[tuple[float, float]], tol: float) -> list[tuple[float, float]]:
    """Douglas–Peucker, keeps footprints light enough for an iPad."""
    if len(pts) < 4:
        return pts
    out = [pts[0]]
    for i in range(1, len(pts) - 1):
        px, py = pts[i]
        ox, oy = out[-1]
        if (px - ox) ** 2 + (py - oy) ** 2 >= tol * tol:
            out.append(pts[i])
    out.append(pts[-1])
    return out


def area_of(pts: list[tuple[float, float]]) -> float:
    s = 0.0
    for i in range(len(pts)):
        x1, y1 = pts[i - 1]
        x2, y2 = pts[i]
        s += x1 * y2 - x2 * y1
    return abs(s) * 0.5


def centroid(pts: list[tuple[float, float]]) -> tuple[float, float]:
    if not pts:
        return (0.0, 0.0)
    return (round(sum(p[0] for p in pts) / len(pts), 1),
            round(sum(p[1] for p in pts) / len(pts), 1))


def poly_centroid(pts: list[tuple[float, float]]) -> tuple[float, float]:
    """Area centroid: a park's middle is not the mean of its outline points."""
    a = 0.0
    cx = 0.0
    cz = 0.0
    for i in range(len(pts)):
        x1, z1 = pts[i - 1]
        x2, z2 = pts[i]
        cross = x1 * z2 - x2 * z1
        a += cross
        cx += (x1 + x2) * cross
        cz += (z1 + z2) * cross
    if abs(a) < 1e-6:
        return centroid(pts)
    a *= 0.5
    return (round(cx / (6.0 * a), 1), round(cz / (6.0 * a), 1))


# Every kind of open space the survey can see. Parks, ovals, playgrounds,
# gardens, cemeteries and bushland all keep their real outline.
GREEN_LEISURE = {
    "park": "park", "garden": "garden", "playground": "playground",
    "pitch": "pitch", "sports_centre": "sports", "nature_reserve": "nature",
    "dog_park": "park", "common": "park", "golf_course": "golf",
    "miniature_golf": "golf", "stadium": "stadium", "track": "track",
    "fitness_station": "park", "bandstand": "park", "bleachers": "park",
}
GREEN_LANDUSE = {
    "grass": "grass", "recreation_ground": "park", "village_green": "park",
    "cemetery": "cemetery", "forest": "forest", "meadow": "grass",
    "orchard": "grass", "allotments": "allotments", "farmland": "farmland",
}
GREEN_NATURAL = {
    "wood": "forest", "scrub": "scrub", "heath": "scrub",
    "grassland": "grass", "wetland": "wetland",
}


def green_kind(tags: dict) -> str | None:
    if tags.get("leisure") in GREEN_LEISURE:
        return GREEN_LEISURE[tags["leisure"]]
    if tags.get("landuse") in GREEN_LANDUSE:
        return GREEN_LANDUSE[tags["landuse"]]
    if tags.get("natural") in GREEN_NATURAL:
        return GREEN_NATURAL[tags["natural"]]
    return None


def assemble_rings(way_ids: list[str], ways: dict, nodes: dict) -> list[list[tuple[float, float]]]:
    """Join a multipolygon's outer member ways into closed lat/lon rings."""
    segs: list[list[tuple[float, float]]] = []
    for wid in way_ids:
        w = ways.get(wid)
        if not w:
            continue
        refs = [r for r in w["refs"] if r in nodes]
        if len(refs) >= 2:
            segs.append([nodes[r] for r in refs])
    rings: list[list[tuple[float, float]]] = []
    while segs:
        cur = segs.pop(0)
        joined = True
        while joined:
            joined = False
            for i, s in enumerate(segs):
                if s[0] == cur[-1]:
                    cur = cur + s[1:]
                elif s[-1] == cur[-1]:
                    cur = cur + s[::-1][1:]
                elif s[-1] == cur[0]:
                    cur = s[:-1] + cur
                elif s[0] == cur[0]:
                    cur = s[::-1][:-1] + cur
                else:
                    continue
                segs.pop(i)
                joined = True
                break
        if len(cur) >= 4 and cur[0] == cur[-1]:
            rings.append(cur)
    return rings


def width_for(cls: str, tags: dict) -> float:
    lanes = tags.get("lanes")
    try:
        n = max(1, min(6, int(str(lanes).split(";")[0])))
    except (TypeError, ValueError):
        n = None
    if cls in ("footway", "path", "steps"):
        return 2.0
    if cls == "cycleway":
        return 2.6
    if cls == "pedestrian":
        return 6.0
    if cls == "service":
        return 5.0
    if cls in ("motorway", "trunk", "primary"):
        return 3.45 * (n or 4)
    if cls == "secondary":
        return 3.3 * (n or 2) + 0.8
    if cls == "tertiary":
        return 3.2 * (n or 2)
    return 3.0 * (n or 2)


def main() -> None:
    nodes: dict[str, tuple[float, float]] = {}
    ways: dict[str, dict] = {}
    relations: list[dict] = []
    files = sorted(glob.glob(os.path.join(CACHE, "api_*.osm")))
    if not files:
        raise SystemExit("no cached tiles: run tools/fetch_osm_api.py")
    for path in files:
        try:
            tree = ET.parse(path)
        except ET.ParseError as exc:
            print(f"skip {os.path.basename(path)}: {exc}", file=sys.stderr)
            continue
        for el in tree.getroot():
            if el.tag == "node":
                nodes[el.get("id")] = (float(el.get("lat")), float(el.get("lon")))
            elif el.tag == "way":
                tags = {t.get("k"): t.get("v") for t in el.findall("tag")}
                refs = [nd.get("ref") for nd in el.findall("nd")]
                ways[el.get("id")] = {"tags": tags, "refs": refs}
            elif el.tag == "relation":
                tags = {t.get("k"): t.get("v") for t in el.findall("tag")}
                members = [(m.get("type"), m.get("ref"), m.get("role"))
                           for m in el.findall("member")]
                relations.append({"id": el.get("id"), "tags": tags, "members": members})

    buildings, streets, landmarks, coast, water, parks = [], [], [], [], [], []
    for wid, way in ways.items():
        tags = way["tags"]
        refs = [r for r in way["refs"] if r in nodes]
        if len(refs) < 2:
            continue
        pts = [xy(*nodes[r]) for r in refs]
        name = tags.get("name", "")
        hw = tags.get("highway")
        bld = tags.get("building")

        if bld and len(pts) >= 3:
            pts = simplify(pts, 0.45)
            if pts[0] == pts[-1] and len(pts) > 3:
                pts = pts[:-1]
            a = area_of(pts)
            if a < 28.0:
                continue
            cx, cz = centroid(pts)
            entry = {
                "id": wid, "b": bld, "a": round(a, 1), "c": [cx, cz],
                "hn": tags.get("addr:housenumber", ""),
                "st": tags.get("addr:street", ""),
                "lv": tags.get("building:levels", ""),
                "p": [[x, z] for x, z in pts],
            }
            if name:
                entry["n"] = name
            buildings.append(entry)
            continue

        if hw in KEEP_HIGHWAY:
            if tags.get("tunnel") in ("yes", "building_passage"):
                continue
            streets.append({
                "id": wid, "n": name, "c": hw,
                "w": round(width_for(hw, tags), 1),
                "o": tags.get("oneway", ""),
                "mx": tags.get("maxspeed", ""),
                "p": [[x, z] for x, z in pts],
            })
            continue

        kind = None
        if tags.get("man_made") in ("pier", "breakwater", "groyne"):
            kind = tags["man_made"]
        elif tags.get("natural") == "coastline":
            coast.append([[x, z] for x, z in pts])
            continue
        elif tags.get("natural") in ("water", "beach", "sand"):
            water.append({"k": tags["natural"], "n": name, "p": [[x, z] for x, z in pts]})
            continue
        elif tags.get("leisure") in ("park", "pitch", "garden", "playground", "marina", "sports_centre"):
            kind = "park"
        elif tags.get("amenity") and name:
            kind = tags["amenity"]
        elif tags.get("tourism") and name:
            kind = "tourism"
        elif tags.get("historic") and name:
            kind = "historic"
        elif tags.get("railway") in ("station", "halt"):
            kind = "station"

        if kind:
            # Landmarks are places you can search for, so they need a name. The
            # anonymous piers stay because the 3D pier builder needs their line.
            if not name and kind not in ("pier", "breakwater", "groyne"):
                continue
            cx, cz = centroid(pts)
            landmarks.append({
                "k": kind, "n": name or tags.get("description", kind),
                "c": [cx, cz], "p": [[x, z] for x, z in pts][:120],
                "sport": tags.get("sport", ""),
            })

        # Open space, kept separately so the 3D world can fill every real shape.
        gk = green_kind(tags)
        if gk:
            ring = simplify(pts, 0.6)
            if ring and ring[0] == ring[-1] and len(ring) > 3:
                ring = ring[:-1]
            if len(ring) >= 3:
                pa = area_of(ring)
                if pa >= 150.0:
                    pcx, pcz = poly_centroid(ring)
                    parks.append({
                        "id": wid, "k": gk, "n": name,
                        "sp": tags.get("sport", ""), "a": round(pa, 1),
                        "c": [pcx, pcz], "p": [[x, z] for x, z in ring][:180],
                    })

    # Multipolygon parks (Albert Park, the big ovals, lakeside reserves) only
    # exist as relations: join their outer ways into real rings.
    for rel in relations:
        tags = rel["tags"]
        gk = green_kind(tags)
        if not gk or tags.get("type") not in ("multipolygon", "boundary"):
            continue
        outers = [ref for (mt, ref, role) in rel["members"]
                  if mt == "way" and ref and role in ("outer", "")]
        for ring in assemble_rings(outers, ways, nodes):
            pts = simplify([xy(*p) for p in ring], 0.7)
            if len(pts) > 3 and pts[0] == pts[-1]:
                pts = pts[:-1]
            if len(pts) < 3:
                continue
            pa = area_of(pts)
            if pa < 150.0:
                continue
            pcx, pcz = poly_centroid(pts)
            parks.append({
                "id": rel["id"], "k": gk, "n": tags.get("name", ""),
                "sp": tags.get("sport", ""), "a": round(pa, 1),
                "c": [pcx, pcz], "p": [[x, z] for x, z in pts][:180],
            })

    # The same field can arrive as a tagged way and as a relation member.
    seen_parks: set = set()
    unique_parks: list[dict] = []
    for park in sorted(parks, key=lambda q: -q["a"]):
        key = (round(park["c"][0] / 6.0), round(park["c"][1] / 6.0), int(park["a"]))
        if key in seen_parks:
            continue
        seen_parks.add(key)
        unique_parks.append(park)
    parks = unique_parks

    # Named nodes (pubs, clubs, shops, ferry terminals).
    for path in files:
        try:
            tree = ET.parse(path)
        except ET.ParseError:
            continue
        for el in tree.getroot():
            if el.tag != "node":
                continue
            tags = {t.get("k"): t.get("v") for t in el.findall("tag")}
            if not tags.get("name"):
                continue
            kind = (tags.get("amenity") or tags.get("tourism") or tags.get("historic")
                    or tags.get("shop") or tags.get("public_transport") or "")
            if not kind:
                continue
            x, z = xy(float(el.get("lat")), float(el.get("lon")))
            landmarks.append({"k": str(kind), "n": tags["name"], "c": [x, z], "p": []})

    # Deduplicate by name+kind, keeping the biggest polygon.
    best: dict = {}
    for lm in landmarks:
        key: tuple = (lm["k"], lm["n"])
        if not lm["n"] or lm["n"] == lm["k"]:
            key = (lm["k"], lm["n"], round(lm["c"][0] / 20.0), round(lm["c"][1] / 20.0))
        if key not in best or len(lm["p"]) > len(best[key]["p"]):
            best[key] = lm
    landmarks = list(best.values())

    xs = [c[0] for b in buildings for c in [b["c"]]] or [0.0]
    zs = [c[1] for b in buildings for c in [b["c"]]] or [0.0]
    meta = {
        "source": "OpenStreetMap contributors, ODbL 1.0",
        "bbox": [SOUTH, WEST, NORTH, EAST],
        "origin": [LAT0, LON0],
        "metres_per_deg": [M_LAT, M_LON],
        "counts": {"buildings": len(buildings), "streets": len(streets),
                   "landmarks": len(landmarks), "coast": len(coast), "water": len(water),
                   "parks": len(parks)},
        "addresses": sum(1 for b in buildings if b["hn"] and b["st"]),
        "bounds": [min(xs), min(zs), max(xs), max(zs)],
    }
    payloads = {
        "port_melbourne_buildings.json": buildings,
        "port_melbourne_streets.json": streets,
        "port_melbourne_landmarks.json": landmarks,
        "port_melbourne_coast.json": {"coast": coast, "water": water},
        "port_melbourne_parks.json": parks,
        "port_melbourne_meta.json": meta,
    }
    for fname, data in payloads.items():
        p = os.path.join(OUT, fname)
        with open(p, "w", encoding="utf-8") as fh:
            json.dump(data, fh, separators=(",", ":"), ensure_ascii=False)
        print(f"{fname}: {os.path.getsize(p)/1e6:.2f} MB")
    print(json.dumps(meta["counts"], indent=2))
    print("addresses", meta["addresses"], "bounds", meta["bounds"])


if __name__ == "__main__":
    main()
