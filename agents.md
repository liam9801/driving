# Project: Port Melbourne Realistic Driving & Customisation Sim (Godot 4.7 / Xogot iPadOS)

## Engine & Platform Rules
- Target **Godot 4.7** running on **Xogot (iPadOS)**.
- Use **strictly typed GDScript only** (`class_name`, explicit parameter and return types). Never use C#, `.NET`, or native C++ GDExtensions.
- Strict size budget: keep total size of all `.gd`, `.tscn`, `.tres`, and `.gdshader` files under **150 KB** so it stays well within Xogot's 200 KB free-tier limit. Build 3D buildings, roads, and UI panels cleanly via GDScript rather than large verbose `.tscn` scenes.
- Support both **touch controls** (steering, throttle, brake/handbrake, camera toggle, map button) and keyboard/controller input.

## Scope & Quality Rules (Through Thursday)
- Focus strictly on **Port Melbourne, VIC (3207)** first: real street network (e.g., Bay St, Beach St, Williamstown Rd, Station Pier/Princes Pier area, industrial/residential blocks), accurate building footprints and house styles (terraces, semis, townhouses, coastal/industrial warehouses) placed at real relative coordinates, and real street addresses/landmarks.
- Do **not** expand outside Port Melbourne until the Port Melbourne core map, address map UI, car physics, and auto shop customisation reach high quality and stability.
- Every iteration must leave the project runnable with zero broken `res://` paths, valid `uid://` headers, and progressive quality improvements (better road lanes/kerbs, building detail, suspension/grip feel, and UI polish).

## Folder Structure
- `res://scenes/main/` — Main game world (`port_melbourne_world.tscn`)
- `res://scripts/core/` — Map builder, address/GPS system, car physics, auto shop customisation, quality/config manager
- `res://scripts/data/` — Compact Port Melbourne roads, buildings, addresses, auto shops, and car/part definitions
- `res://ui/` — Minimap / full-screen address map, car HUD, and auto shop customisation menu