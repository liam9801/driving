# Port Melbourne 3207 — driving & customisation sim (Godot 4.7)

A full-detail, single-scene driving sandbox set in **Port Melbourne, VIC 3207**, built for
**Xogot on iPadOS** (Godot 4.7 Mobile renderer, typed GDScript only).

The world is generated at runtime from OpenStreetMap-derived data: **14,770 real building
footprints with real street numbers, 14,011 street ways, 5,976 traffic lanes, 2,098
intersections, the real coastline, the piers and reserves**, plus the streets east through
South Melbourne and around **Albert Park Lake to MSAC** so the GPS can actually route out
of the suburb.

## Run it

- **Xogot / Godot editor:** open the project folder and press Play. The main scene is
  `res://scenes/main/port_melbourne_world.tscn` (`run/main_scene` in `project.godot`).
- **Desktop:** `godot --path .` (4.7 or newer).
- First load bakes the 2048² address-map texture and generates the world in 500 m chunks
  behind a loading overlay. The full survey is large (≈5.8 M triangles), so give it a few
  tens of seconds on an iPad; districts beyond the fog are culled, and the outer suburbs
  are generated at a lighter level of detail.

### Controls

| Action | Touch | Keyboard | Controller |
| --- | --- | --- | --- |
| Steer | on-screen wheel | `A` / `D` | left stick X |
| Throttle / brake | pedals | `W` / `S` | RT / LT |
| Handbrake | handbrake button | `Space` | B |
| Camera (Chase → Hood → Interior) | camera button | `C` / `V` | Y |
| Map & directions | map button | `M` / `Tab` | Back |
| Lights | — | `L` | LB |
| Respawn | — | `R` | R3 |
| Indicators | — | `Q` / `.` | D-pad ↑ / ↓ |
| Workshop (when parked in a bay) | prompt button | `E` / `Enter` | Start |

## What's in it

**World** — terrain following the real shoreline, Albert Park Lake as water, asphalt with
lane markings and tram rails, kerbs, crossings, street name and speed signs (now using the
signposted OSM `maxspeed` where one is tagged), street lights, trees, pier bollards, and
buildings generated from real footprints: Victorian terrace rows with verandas and
ironwork, semi-detached houses, townhouses, Bay St shopfronts with awnings, waterfront
apartments with balconies, warehouses in the industrial south, and the South Melbourne /
Albert Park blocks on the way to MSAC. Frontages get gutters, fascia boards, downpipes,
party-wall strips, a string course between floors, window sills and lintels, and a meter
box by the door. Roofs carry ridge capping on the pitched ones, and solar arrays,
whirlybirds and TV aerials on the flat ones. Corners get tactile paving at the crossings
and a grated stormwater pit in the gutter, and the shopping streets have their yellow kerb
line.

**Street life** — cars parked at the kerb on the wider streets (with collision), cafe
tables, chairs, umbrellas and menu boards outside the Bay Street shops, benches, bike
racks, parking meters, bins, planters and bollards along the footpaths, manhole covers
in the asphalt, and **route 109**: a W-class tram on Bay Street under overhead poles,
contact and messenger wires, stopping at the shelter with its doors lit. Around the car,
60 pedestrians in four clothing variants walk the real footpath lines with swinging
legs, and 22 seagulls bank and flap over the suburb. It is all merged into the chunked
mesh batches, and the people and birds are MultiMeshes, so the life costs triangles
rather than draw calls.

**Light and surface** — a clear-sky afternoon: a compact sun disc, prefiltered sky
reflections, soft long shadows from a 1.1° sun, and a cool skylight fill from the opposite
side that lifts shaded walls. Haze is distance fog (from 90 m out) plus a thin ground layer
instead of one global exponential wash, so nearby brickwork keeps its colour. Buildings,
roads, paths, grass, roofs and timber carry tileable detail maps generated at start-up
(brick courses, render grain, roof ribs, grass mottle, timber grain) projected triplanar in
world space, each with a normal map derived from its own pattern so walls, roofs and paths
catch the low sun with real relief, over sRGB-correct vertex colours with per-face
variation, a grime gradient at the base, and lit windows that glow warm at dusk. Cars get clear-coated paint, tinted
glass you can see the cabin through, matte rubber, polished rims, a dark arch gap around
each wheel and unpainted-plastic bumpers on traffic.

**Parks from their real outlines** — all 660 open spaces in the survey (parks, reserves,
ovals, gardens, playgrounds, golf courses, cemeteries, bushland; 662 baked polygons
including the Albert Park relation) are filled from their actual OSM boundary, not circles.
Ovals get AFL/cricket markings and posts, tennis courts their lines and net, soccer pitches
goals, bowls greens a centre line, tracks a running-track band. Playgrounds get swings,
slides and spring riders; parks get benches and 1,700 instanced plane trees that avoid
pitches and water. The address map fills the same polygons, so the green on the map is the
green you drive through.

**Which building is which** — the top-left card adds the name, street address and type of
the building you are actually beside (or the reserve you are standing in). Nothing floats
in the sky: names live on the HUD card and the map.

**GPS with directions** — the minimap and the full-screen map both draw the live on-road
route, and the HUD shows a GTA-style turn card: a drawn arrow, "Turn right onto Liardet
Street", and the distance to the corner. Destination markers stay on the map and in 3D, and
arriving at the pin clears the guidance with a toast.

**Destinations** — the map's default list starts with **139 Cruikshank St, Port Melbourne**
and **MSAC — Aughtie Dr, Albert Park**, plus the five workshops and the suburb's landmarks.
Search ("139 cruikshank", "msac", "station pier", "226 bay") reaches every street, house
number, reserve and pier.

**Address map** — `M` opens a 2048² map baked from the same data (streets, building
footprints, reserves, the lake, water, piers) with a live "you are here" marker, pinch/scroll
zoom, and tap-to-set a waypoint with an on-road route line.

**You cannot drive on the bay** — the ground slab runs under the water, so an invisible
collision wall follows every surveyed shoreline (and Albert Park Lake) and keeps the car on
land. The destination marker is a light column at the pin plus a small direction arrow over
the car, not a giant label in the sky. The car has independent springs and dampers, weight
transfer, progressive tyre grip and drift, skid marks, multi-gear automatic with a torque
curve and shift logic, headlights, brake/reverse lights and indicators. Three cameras.
Steering matches the car's own axis (left locks left), opening the map releases the
throttle, and workshop bays have a short re-entry cooldown after a respawn or exit.

**Traffic** — 46 ambient cars and utes follow the real lane graph, spawn on the lanes around
the player, obey per-intersection signal phases, keep distance from the car ahead and from
the player. Traffic lights are physics bodies: hit one and it topples.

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
scripts/main/main.gd                    build sequence, spawn, shops, route/turn guidance
scripts/data/port_melbourne_data.gd     dataset loader, address index, search, workshops
scripts/data/street_graph.gd            lane graph, intersections, routing
scripts/world/*.gd                      terrain, lake, roads, parks, buildings, furniture, landmarks
scripts/world/park_builder.gd           real park outlines, pitches, playgrounds, park trees
scripts/core/*.gd                       vehicle controller, camera rig, skid marks, traffic
scripts/cars/car_model_builder.gd       five multi-part car bodies
ui/*.gd                                 HUD, nav card, minimap, address map, workshop, touch
shaders/*.gdshader                      asphalt, water, car paint
data/*.json                             baked survey dataset (Albert Park / MSAC included)
data/map_preview.png                    exported address-map texture for eyeballing
tools/*.py                              OSM fetch + bake pipeline
tools/dump_map.gd                       headless map preview export
```

## Data

Street, building, address, coastline, lake and reserve geometry is derived from
**OpenStreetMap** (© OpenStreetMap contributors, **ODbL 1.0**). The baked JSON in `data/`
is a derivative database and is distributed under the same licence.

Regenerate with:

```bash
python3 tools/fetch_osm_api.py     # downloads 0.008° tiles into data/osm_cache (git-ignored)
python3 tools/bake_osm.py          # writes data/port_melbourne_*.json
godot --headless --path . --script res://tools/dump_map.gd   # optional map preview
```

## Self-test

```bash
godot --headless --path . -- --smoke-test
```

53 checks: world build, real data counts, 600+ baked open spaces, park surfaces and trees
built from real outlines, Albert Park's relation polygon, shoreline walls, building
identification line, tactile paving and kerb drains, bay water mesh, sun and sky-fill
lighting, distance fog, generated wall, grass and normal detail maps, kerbside parking,
cafe tables, tram poles and
wires, the route 109 tram on Bay Street and its movement, pedestrians and seagulls, five
workshops, car on its wheels, throttle → speed, left steering
actually turns left, map open releases the throttle, camera cycling, map open/search/
waypoint/route, workshop open/apply/close, routes to 139 Cruikshank St and MSAC,
turn-by-turn text and minimap route/next-turn marker, 46 traffic cars and a knocked-over
signal, HUD and minimap. Exits non-zero on failure.
