# Port Melbourne 3207 — driving & customisation sim (Godot 4.7)

A full-detail, single-scene driving sandbox set in **Port Melbourne, VIC 3207**, built for
**Xogot on iPadOS** (Godot 4.7 Mobile renderer, typed GDScript only).

The whole suburb is generated at runtime from OpenStreetMap-derived data: **4,813 real
building footprints with real street numbers, 4,117 street ways, 2,028 traffic lanes,
568 intersections, the real coastline, piers and reserves**.

## Run it

- **Xogot / Godot editor:** open the project folder and press Play. The main scene is
  `res://scenes/main/port_melbourne_world.tscn` (`run/main_scene` in `project.godot`).
- **Desktop:** `godot --path .` (4.7 or newer).
- First load bakes the map texture and builds the world in 500 m chunks behind a loading
  overlay (about 3–6 s on an iPad, ~1.5 s on desktop).

### Controls

| Action | Touch | Keyboard | Controller |
| --- | --- | --- | --- |
| Steer | on-screen wheel | `A` / `D` | left stick X |
| Throttle / brake | pedals | `W` / `S` | RT / LT |
| Handbrake | handbrake button | `Space` | B |
| Camera (Chase → Hood → Interior) | camera button | `C` / `V` | Y |
| Map | map button | `M` / `Tab` | Back |
| Lights | — | `L` | LB |
| Respawn | — | `R` | R3 |
| Indicators | — | `Q` / `.` | D-pad ↑ / ↓ |
| Workshop (when parked in a bay) | prompt button | `E` / `Enter` | Start |

## What's in it

**World** — terrain following the real shoreline, asphalt with lane markings and tram
rails, kerbs, crossings, street name and speed signs, street lights, trees, Pier bollards,
and buildings generated from real footprints: Victorian terrace rows with verandas and
ironwork, semi-detached houses, modern townhouses, Bay St shopfronts with awnings,
waterfront apartments with balconies, and warehouse bays in the industrial south.

**Address map** — `M` opens a full-screen map baked from the same data (streets, building
footprints, reserves, water, piers) with a live "you are here" marker, search across every
street, address, landmark and workshop, and tap-to-set a 3D GPS waypoint with an on-road
route line and distance readout. A minimap sits in the HUD corner.

**Driving** — four-wheel raycast suspension with independent springs and dampers, weight
transfer, progressive tyre grip and drift, skid marks, multi-gear automatic with torque
curve and shift logic, headlights, brake/reverse lights and indicators. Three cameras.

**Traffic** — ambient cars and trucks follow the real lane graph, obey per-intersection
signal phases, keep distance from the car ahead and from the player. Traffic lights are
physics bodies: hit one and it topples.

**Workshops** — five shops at real addresses (Sandridge Performance Centre, 226 Bay St;
Ingles Street Motorsport, 45 Ingles St; Beacon Cove Prestige, 118 Beach St; Plummer Street
Tyre & Wheel, 12 Plummer St; Williamstown Road Auto Works, 402 Williamstown Rd). Drive into
a glowing bay to open the workshop: orbit/zoom the car in 3D and change body, paint
(gloss / metallic flake / pearl / satin / two-tone, RGB swatches), wheels (five spoke
styles, diameter, width, camber, caliper colour), suspension (ride height, spring rate,
damping), aero (splitter, skirts, wing, hood, widebody, exhaust tips) and performance
(engine stage, boost, gearing, tyre compound). Every change is applied to the 3D model and
to the physics tuning.

## Layout

```
scenes/main/port_melbourne_world.tscn   root scene (Lighting/World/Traffic/Vehicle/UI)
scripts/main/main.gd                    build sequence, spawn, shops, waypoints, input
scripts/data/port_melbourne_data.gd     dataset loader, address index, search, workshops
scripts/data/street_graph.gd            lane graph, intersections, routing
scripts/world/*.gd                      terrain, roads, buildings, furniture, landmarks
scripts/core/*.gd                       vehicle controller, camera rig, skid marks, traffic
scripts/cars/car_model_builder.gd       five multi-part car bodies
ui/*.gd                                 HUD, minimap, address map, workshop UI, touch input
shaders/*.gdshader                      asphalt, water, car paint
data/*.json                             baked Port Melbourne dataset
tools/*.py                              OSM fetch + bake pipeline
```

## Data

Street, building, address, coastline and reserve geometry is derived from
**OpenStreetMap** (© OpenStreetMap contributors, **ODbL 1.0**). The baked JSON in `data/`
is a derivative database and is distributed under the same licence.

Regenerate with:

```bash
python3 tools/fetch_osm_tiles.py   # downloads tiles into data/osm_cache (git-ignored)
python3 tools/bake_osm.py          # writes data/port_melbourne_*.json
```

## Self-test

```bash
godot --headless --path . -- --smoke-test
```

22 checks: world build, real data counts, bay water mesh, five workshops, car on its
wheels, throttle → speed, camera cycling, map open/search/waypoint/route, workshop
open/apply/close, traffic vehicles and a knocked-over signal, HUD and minimap. Exits
non-zero on failure.
