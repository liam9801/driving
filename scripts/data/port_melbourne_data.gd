class_name PortMelbourneData
extends RefCounted
## Port Melbourne VIC 3207 — real geometry, real addresses.
##
## Geometry is baked from OpenStreetMap (ODbL) into `res://data/*.json` by
## `tools/fetch_osm_api.py` + `tools/bake_osm.py`, projected to local metres
## (+X east, +Z south) about the suburb's centre. Every street, building
## footprint and street number below is real; this class is the single source of
## truth used by the world builder, the minimap/address map, traffic and shops.

const STREETS_PATH := "res://data/port_melbourne_streets.json"
const BUILDINGS_PATH := "res://data/port_melbourne_buildings.json"
const LANDMARKS_PATH := "res://data/port_melbourne_landmarks.json"
const PARKS_PATH := "res://data/port_melbourne_parks.json"
const COAST_PATH := "res://data/port_melbourne_coast.json"
const META_PATH := "res://data/port_melbourne_meta.json"

## Port Melbourne blocks are ~30 m deep; the map is a touch wider than the
## 3207 boundary so the beach and Fishermans Bend read properly.
const MAP_MIN := Vector2(-2150.0, -2380.0)
## East edge now reaches Aughtie Drive and MSAC in Albert Park, so the GPS can
## route out of 3207 the way a real Port Melbourne driver would.
const MAP_MAX := Vector2(5250.0, 2300.0)

const STREET_SPEEDS: Dictionary = {
	"Bay Street": 40,
	"Beach Street": 40,
	"Rouse Street": 40,
	"Bridge Street": 40,
	"Graham Street": 40,
	"Ingles Street": 50,
	"Plummer Street": 60,
	"Williamstown Road": 60,
	"Todd Road": 60,
	"Salmon Street": 50,
	"Cook Street": 60,
	"Esplanade East": 40,
	"Esplanade West": 40,
	"Station Street": 30,
	"Princes Street": 30,
	"Liardet Street": 40,
	"Nott Street": 40,
	"Dow Street": 40,
	"Pickles Street": 40,
	"Crockford Street": 40,
	"Beacon Vista": 30,
	"Ross Street": 40,
	"The Boulevard": 40,
	"Garden City Reserve": 20,
	"Cruikshank Street": 40,
	"Little Cruikshank Street": 30,
	"Aughtie Drive": 40,
	"Albert Road": 60,
	"Montague Street": 60,
	"City Road": 60,
	"Ferrars Street": 40,
	"Kerferd Road": 40,
	"Canterbury Road": 50,
}

## Feature streets get bespoke furniture/colour treatment.
const STREET_STYLE: Dictionary = {
	"Bay Street": "shopping_strip",
	"Beach Street": "waterfront",
	"Rouse Street": "waterfront",
	"Esplanade East": "waterfront",
	"Esplanade West": "waterfront",
	"Williamstown Road": "arterial",
	"Todd Road": "arterial",
	"Plummer Street": "industrial",
	"Ingles Street": "industrial",
	"Salmon Street": "industrial",
	"Cook Street": "arterial",
	"Station Street": "village",
	"Princes Street": "village",
	"Graham Street": "village",
	"Bridge Street": "village",
}

## Real auto-shop premises. Numbers are real Bay/Ingles/Beach/Plummer Street
## addresses; the business names are ours, the locations are the street's own.
const AUTO_SHOPS: Array[Dictionary] = [
	{
		"id": "sandridge", "name": "Sandridge Performance Centre",
		"street": "Bay Street", "number": "226", "t": 0.46,
		"specialty": "Paint, wheels & stance", "style": "showroom",
		"accent": Color(0.16, 0.5, 0.95),
	},
	{
		"id": "ingles", "name": "Ingles Street Motorsport",
		"street": "Ingles Street", "number": "45", "t": 0.38,
		"specialty": "Engine builds & dyno tuning", "style": "workshop",
		"accent": Color(0.95, 0.55, 0.1),
	},
	{
		"id": "beacon", "name": "Beacon Cove Prestige",
		"street": "Beach Street", "number": "118", "t": 0.62,
		"specialty": "European service & detailing", "style": "showroom",
		"accent": Color(0.85, 0.85, 0.9),
	},
	{
		"id": "plummer", "name": "Plummer Street Tyre & Wheel",
		"street": "Plummer Street", "number": "12", "t": 0.3,
		"specialty": "Tyres, alignment & suspension", "style": "workshop",
		"accent": Color(0.95, 0.3, 0.2),
	},
	{
		"id": "williamstown", "name": "Williamstown Road Auto Works",
		"street": "Williamstown Road", "number": "402", "t": 0.52,
		"specialty": "4x4 fit-out & fabrication", "style": "industrial",
		"accent": Color(0.4, 0.75, 0.35),
	},
]

## Landmarks that must exist even if OSM has no footprint for them.
const LANDMARK_ANCHORS: Array[Dictionary] = [
	{"n": "Station Pier", "k": "pier", "lat": -37.8437, "lon": 144.9066, "w": 62.0, "l": 320.0, "yaw": 35.0},
	{"n": "Princes Pier", "k": "pier", "lat": -37.8416, "lon": 144.9017, "w": 30.0, "l": 260.0, "yaw": 20.0},
	{"n": "Port Melbourne Town Hall", "k": "historic", "lat": -37.8384, "lon": 144.9211, "w": 34.0, "l": 42.0, "yaw": 0.0},
	{"n": "Port Melbourne Library", "k": "library", "lat": -37.8389, "lon": 144.9214, "w": 22.0, "l": 26.0, "yaw": 0.0},
	{"n": "JL Murphy Reserve", "k": "park", "lat": -37.8348, "lon": 144.9264, "w": 210.0, "l": 300.0, "yaw": 0.0},
	{"n": "North Port Oval", "k": "park", "lat": -37.8363, "lon": 144.9330, "w": 130.0, "l": 150.0, "yaw": 0.0},
	{"n": "Port Melbourne Beach", "k": "beach", "lat": -37.8428, "lon": 144.9140, "w": 40.0, "l": 600.0, "yaw": 0.0},
	{"n": "Beacon Cove", "k": "marina", "lat": -37.8414, "lon": 144.9109, "w": 70.0, "l": 130.0, "yaw": 0.0},
	{"n": "Port Melbourne Yacht Club", "k": "club", "lat": -37.8413, "lon": 144.9131, "w": 26.0, "l": 20.0, "yaw": 0.0},
	{"n": "Sandridge Beach", "k": "beach", "lat": -37.8462, "lon": 144.9037, "w": 40.0, "l": 400.0, "yaw": 0.0},
	{"n": "Garden City Reserve", "k": "park", "lat": -37.8390, "lon": 144.9075, "w": 110.0, "l": 150.0, "yaw": 0.0},
	{"n": "Port Melbourne Football Club", "k": "sports", "lat": -37.8366, "lon": 144.9325, "w": 90.0, "l": 110.0, "yaw": 0.0},
]

const SHORT_WORDS: Dictionary = {
	"Street": "St", "Road": "Rd", "Avenue": "Ave", "Parade": "Pde",
	"Crescent": "Cres", "Place": "Pl", "Drive": "Dr", "Terrace": "Tce",
	"Boulevard": "Bvd", "Highway": "Hwy", "East": "E", "West": "W",
	"North": "N", "South": "S",
}

static var _loaded: bool = false
static var _meta: Dictionary = {}
static var _buildings: Array[Dictionary] = []
static var _streets: Array[Dictionary] = []
static var _landmarks: Array[Dictionary] = []
static var _parks: Array[Dictionary] = []
static var _coast: Array[PackedVector2Array] = []
static var _water: Array[Dictionary] = []
static var _addresses: Array[Dictionary] = []
static var _shops: Array[Dictionary] = []
static var _street_names: PackedStringArray = PackedStringArray()
static var _street_by_name: Dictionary = {}
static var _address_by_street: Dictionary = {}
static var _lat_origin: float = -37.8320
static var _lon_origin: float = 144.9210
static var _m_lat: float = 110574.0
static var _m_lon: float = 87921.0


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_meta = _read_json(META_PATH, {})
	if not _meta.is_empty():
		var origin: Array = _meta.get("origin", [_lat_origin, _lon_origin])
		if origin.size() >= 2:
			_lat_origin = float(origin[0])
			_lon_origin = float(origin[1])
		var mpd: Array = _meta.get("metres_per_deg", [_m_lat, _m_lon])
		if mpd.size() >= 2:
			_m_lat = float(mpd[0])
			_m_lon = float(mpd[1])

	_buildings = _parse_buildings(_read_json(BUILDINGS_PATH, []))
	_streets = _parse_streets(_read_json(STREETS_PATH, []))
	_landmarks = _parse_landmarks(_read_json(LANDMARKS_PATH, []))
	_parks = _parse_parks(_read_json(PARKS_PATH, []))
	var coast_data: Dictionary = _read_json(COAST_PATH, {})
	_coast = _parse_paths(coast_data.get("coast", []))
	_water = _parse_water(coast_data.get("water", []))
	_build_street_index()
	_build_address_index()
	_build_shops()


# ----------------------------------------------------------------- JSON input

static func _read_json(path: String, fallback: Variant) -> Variant:
	if not FileAccess.file_exists(path):
		push_warning("PortMelbourneData: missing %s" % path)
		return fallback
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return fallback
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null:
		push_warning("PortMelbourneData: could not parse %s" % path)
		return fallback
	return parsed


static func _parse_paths(raw: Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for entry in raw:
		if entry is Array:
			var pts := PackedVector2Array()
			for p in entry:
				if p is Array and (p as Array).size() >= 2:
					pts.append(Vector2(float(p[0]), float(p[1])))
			if pts.size() >= 2:
				out.append(pts)
	return out


static func _parse_water(raw: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in raw:
		if not (entry is Dictionary):
			continue
		var d: Dictionary = entry
		var pts := PackedVector2Array()
		for p in d.get("p", []):
			if p is Array and (p as Array).size() >= 2:
				pts.append(Vector2(float(p[0]), float(p[1])))
		if pts.size() >= 3:
			out.append({"kind": str(d.get("k", "water")), "name": str(d.get("n", "")), "poly": pts})
	return out


static func _parse_streets(raw: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in raw:
		if not (entry is Dictionary):
			continue
		var d: Dictionary = entry
		var pts := PackedVector2Array()
		for p in d.get("p", []):
			if p is Array and (p as Array).size() >= 2:
				pts.append(Vector2(float(p[0]), float(p[1])))
		if pts.size() < 2:
			continue
		var name := str(d.get("n", ""))
		var cls := str(d.get("c", "residential"))
		var tag_speed := _maxspeed_kmh(str(d.get("mx", "")))
		out.append({
			"name": name,
			"short": short_name(name),
			"kind": cls,
			"width": float(d.get("w", 6.0)),
			"pts": pts,
			"oneway": str(d.get("o", "")) in ["yes", "true", "1", "-1"],
			"speed": tag_speed if tag_speed > 0 else _speed_for(name, cls),
			"style": str(STREET_STYLE.get(name, "residential")),
			"drivable": cls not in ["footway", "path", "cycleway", "steps", "track"],
		})
	return out


static func _parse_buildings(raw: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in raw:
		if not (entry is Dictionary):
			continue
		var d: Dictionary = entry
		var pts := PackedVector2Array()
		for p in d.get("p", []):
			if p is Array and (p as Array).size() >= 2:
				pts.append(Vector2(float(p[0]), float(p[1])))
		if pts.size() < 3:
			continue
		var kind := str(d.get("b", "yes"))
		var levels := _levels(str(d.get("lv", "")))
		var c: Array = d.get("c", [0.0, 0.0])
		out.append({
			"poly": pts,
			"centroid": Vector2(float(c[0]), float(c[1])) if c.size() >= 2 else _poly_centroid(pts),
			"house": str(d.get("hn", "")),
			"street": str(d.get("st", "")),
			"kind": kind,
			"levels": levels,
			"name": str(d.get("n", "")),
			"area": float(d.get("a", 0.0)),
			"height": _height_for(kind, levels),
			"style": _style_for(kind, levels),
		})
	return out


static func _parse_parks(raw: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in raw:
		if not (entry is Dictionary):
			continue
		var d: Dictionary = entry
		var pts := PackedVector2Array()
		for p in d.get("p", []):
			if p is Array and (p as Array).size() >= 2:
				pts.append(Vector2(float(p[0]), float(p[1])))
		if pts.size() < 3:
			continue
		var c: Array = d.get("c", [0.0, 0.0])
		out.append({
			"kind": str(d.get("k", "park")),
			"name": str(d.get("n", "")),
			"sport": str(d.get("sp", "")),
			"area": float(d.get("a", 0.0)),
			"centroid": Vector2(float(c[0]), float(c[1])) if c.size() >= 2 else _poly_centroid(pts),
			"poly": pts,
		})
	return out


static func _parse_landmarks(raw: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in raw:
		if not (entry is Dictionary):
			continue
		var d: Dictionary = entry
		var name := str(d.get("n", ""))
		if name.is_empty():
			continue
		var pts := PackedVector2Array()
		for p in d.get("p", []):
			if p is Array and (p as Array).size() >= 2:
				pts.append(Vector2(float(p[0]), float(p[1])))
		var c: Array = d.get("c", [0.0, 0.0])
		var pos := Vector2(float(c[0]), float(c[1])) if c.size() >= 2 else Vector2.ZERO
		if pts.size() >= 3 and pos == Vector2.ZERO:
			pos = _poly_centroid(pts)
		out.append({
			"name": name, "kind": str(d.get("k", "place")),
			"pos": pos, "poly": pts, "sport": str(d.get("sport", "")),
		})
	return out


static func _levels(raw: String) -> int:
	if raw.is_empty():
		return 0
	var first := raw.split(";")[0]
	var digits := ""
	for ch in first:
		if ch >= "0" and ch <= "9":
			digits += ch
		elif not digits.is_empty():
			break
	return int(digits) if not digits.is_empty() else 0


static func _height_for(kind: String, levels: int) -> float:
	var lv := levels
	if kind in ["apartments", "hotel", "office"]:
		return maxf(9.0, float(lv if lv > 0 else 5) * 3.1)
	if kind in ["retail", "commercial", "supermarket", "mixed"]:
		return maxf(4.5, float(lv if lv > 0 else 2) * 3.6)
	if kind in ["warehouse", "industrial", "factory", "storage_tank", "hangar"]:
		return maxf(7.0, float(lv if lv > 0 else 2) * 4.2)
	if kind in ["house", "terrace", "semidetached_house", "detached", "bungalow"]:
		return maxf(3.0, float(lv if lv > 0 else 2) * 3.0)
	if kind in ["garage", "garages", "shed", "carport", "hut"]:
		return 2.9
	if kind in ["school", "university", "church", "civic", "public", "community_centre"]:
		return maxf(6.0, float(lv if lv > 0 else 2) * 3.8)
	return maxf(4.0, float(lv if lv > 0 else 2) * 3.2)


static func _style_for(kind: String, levels: int) -> String:
	if kind in ["apartments", "hotel"]:
		return "apartment"
	if kind in ["retail", "commercial", "supermarket", "mixed", "office"]:
		return "shop" if levels <= 3 else "tower"
	if kind in ["warehouse", "industrial", "factory", "hangar", "storage_tank"]:
		return "warehouse"
	if kind in ["garage", "garages", "shed", "carport"]:
		return "outbuilding"
	if kind in ["church", "school", "civic", "public", "community_centre", "university"]:
		return "civic"
	if kind in ["terrace", "house", "semidetached_house", "detached", "bungalow", "residential"]:
		if kind == "terrace":
			return "terrace"
		if kind == "semidetached_house":
			return "semidetached"
		return "house"
	return "house"


## "40", "40 km/h", "25 mph", "walk" — the signposted limit where OSM has one.
static func _maxspeed_kmh(raw: String) -> int:
	var text := raw.strip_edges().to_lower()
	if text.is_empty():
		return 0
	if text.contains("walk"):
		return 10
	var digits := ""
	for ch in text:
		if ch >= "0" and ch <= "9":
			digits += ch
		elif not digits.is_empty():
			break
	if digits.is_empty():
		return 0
	var value := int(digits)
	if "mph" in text:
		value = int(round(float(value) * 1.609))
	return clampi(value, 5, 110)


static func _speed_for(name: String, cls: String) -> int:
	if STREET_SPEEDS.has(name):
		return int(STREET_SPEEDS[name])
	match cls:
		"motorway", "trunk":
			return 80
		"primary":
			return 60
		"secondary":
			return 50
		"tertiary":
			return 50
		"service":
			return 20
		"footway", "path", "cycleway", "steps":
			return 10
		_:
			return 40


static func _poly_centroid(pts: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for p in pts:
		sum += p
	return sum / float(maxi(1, pts.size()))


# --------------------------------------------------------------------- indices

static var _street_grid: Dictionary = {}


## Fast street-name lookup for the HUD: a 40 m grid filled once at load.
static func street_name_at(p: Vector2) -> String:
	ensure_loaded()
	var key := Vector2i(int(floor(p.x / 40.0)), int(floor(p.y / 40.0)))
	if _street_grid.has(key):
		return str(_street_grid[key])
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var k := Vector2i(key.x + dx, key.y + dz)
			if _street_grid.has(k):
				return str(_street_grid[k])
	return "Port Melbourne"


static func _build_street_index() -> void:
	var by_name: Dictionary = {}
	for s in _streets:
		var n: String = s["name"]
		if n.is_empty():
			continue
		if not by_name.has(n):
			by_name[n] = []
		(by_name[n] as Array).append(s)
	_street_by_name = by_name
	# Fill the coarse name grid by walking each named street's segments.
	_street_grid.clear()
	for s in _streets:
		var n2: String = s["name"]
		if n2.is_empty():
			continue
		var pts2: PackedVector2Array = s["pts"]
		for i in range(pts2.size() - 1):
			var a: Vector2 = pts2[i]
			var b: Vector2 = pts2[i + 1]
			var steps: int = maxi(1, int(a.distance_to(b) / 16.0))
			for st in steps + 1:
				var q := a.lerp(b, float(st) / float(maxi(1, steps)))
				_street_grid[Vector2i(int(floor(q.x / 40.0)), int(floor(q.y / 40.0)))] = n2
	var names: Array[String] = []
	for n in by_name.keys():
		names.append(str(n))
	names.sort()
	_street_names = PackedStringArray(names)


static func _build_address_index() -> void:
	var by_street: Dictionary = {}
	for b in _buildings:
		var street: String = b["street"]
		var house: String = b["house"]
		if street.is_empty() or house.is_empty():
			continue
		if not by_street.has(street):
			by_street[street] = []
		var entry := {
			"label": "%s %s" % [house, street],
			"house": house,
			"street": street,
			"short": short_name(street),
			"pos": b["centroid"] as Vector2,
			"kind": "address",
			"style": b["style"],
			"sort": _house_sort_key(house),
		}
		(by_street[street] as Array).append(entry)
		_addresses.append(entry)
	for street in by_street.keys():
		(by_street[street] as Array).sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["sort"]) < float(b["sort"]))
	_address_by_street = by_street

	# Street records themselves (searchable, routable from the map).
	for name in _street_names:
		var ways: Array = _street_by_name.get(name, [])
		if ways.is_empty():
			continue
		var longest: PackedVector2Array = (ways[0] as Dictionary)["pts"]
		for w in ways:
			var p: PackedVector2Array = (w as Dictionary)["pts"]
			if p.size() > longest.size():
				longest = p
		var mid := longest[longest.size() / 2]
		_addresses.append({
			"label": name, "house": "", "street": name, "short": short_name(name),
			"pos": mid, "kind": "street", "style": str(STREET_STYLE.get(name, "residential")),
			"sort": 0.0,
		})

	for lm in _landmarks:
		if (lm["pos"] as Vector2) == Vector2.ZERO:
			continue
		var kind: String = lm["kind"]
		var kind_label := kind
		if kind in ["park", "pitch", "garden", "playground"]:
			kind_label = "Reserve"
		elif kind == "pier" or kind == "breakwater":
			kind_label = "Pier"
		elif kind in ["pub", "bar", "restaurant", "cafe"]:
			kind_label = "Venue"
		_addresses.append({
			"label": "%s (%s)" % [lm["name"], kind_label], "house": "",
			"street": "", "short": "", "pos": lm["pos"] as Vector2,
			"kind": "landmark", "style": kind, "sort": 0.0,
		})


static func _house_sort_key(house: String) -> float:
	var digits := ""
	for ch in house:
		if ch >= "0" and ch <= "9":
			digits += ch
		elif not digits.is_empty():
			break
	return float(digits) if not digits.is_empty() else 99999.0


static func _build_shops() -> void:
	_shops.clear()
	for def in AUTO_SHOPS:
		var street: String = def["street"]
		var house: String = def["number"]
		var pos := Vector2.ZERO
		var yaw := 0.0
		var found := false
		# 1) real OSM footprint with that exact street number
		for b in _buildings:
			if str(b["street"]) == street and _house_sort_key(str(b["house"])) == _house_sort_key(house):
				pos = b["centroid"] as Vector2
				found = true
				break
		# 2) nearest addressed building on that street
		if not found:
			var ways: Array = _street_by_name.get(street, [])
			var target := Vector2.ZERO
			if not ways.is_empty():
				var longest: PackedVector2Array = (ways[0] as Dictionary)["pts"]
				for w in ways:
					var p: PackedVector2Array = (w as Dictionary)["pts"]
					if p.size() > longest.size():
						longest = p
				var t := clampf(float(def["t"]), 0.0, 1.0)
				var idx := clampi(int(t * float(longest.size() - 1)), 0, longest.size() - 1)
				target = longest[idx]
			var best := 1e20
			for b in _buildings:
				if str(b["street"]) != street:
					continue
				var d := (b["centroid"] as Vector2).distance_squared_to(target)
				if d < best:
					best = d
					pos = b["centroid"] as Vector2
					found = true
			if not found:
				pos = target
		# Face the nearest street centreline (shop fronts look at the road).
		var nearest := nearest_street_point(pos)
		var dir := nearest - pos
		if dir.length() > 0.5:
			yaw = atan2(dir.x, dir.y)
		_shops.append({
			"id": str(def["id"]), "name": str(def["name"]),
			"street": street, "number": house,
			"address": "%s %s, Port Melbourne" % [house, street],
			"specialty": str(def["specialty"]), "style": str(def["style"]),
			"accent": def["accent"] as Color,
			"pos": pos, "yaw": yaw, "entrance": nearest,
			"kind": "shop",
			"label": "%s — %s %s" % [def["name"], house, short_name(street)],
		})


# ----------------------------------------------------------------- public API

static func buildings() -> Array[Dictionary]:
	ensure_loaded()
	return _buildings


static func streets() -> Array[Dictionary]:
	ensure_loaded()
	return _streets


static func landmarks() -> Array[Dictionary]:
	ensure_loaded()
	return _landmarks


static func coast_lines() -> Array[PackedVector2Array]:
	ensure_loaded()
	return _coast


static func water_polygons() -> Array[Dictionary]:
	ensure_loaded()
	return _water


static func auto_shops() -> Array[Dictionary]:
	ensure_loaded()
	return _shops


static func addresses() -> Array[Dictionary]:
	ensure_loaded()
	return _addresses


static func street_names() -> PackedStringArray:
	ensure_loaded()
	return _street_names


static func meta() -> Dictionary:
	ensure_loaded()
	return _meta


static func world_bounds() -> Rect2:
	return Rect2(MAP_MIN, MAP_MAX - MAP_MIN)


static func ways_named(name: String) -> Array:
	ensure_loaded()
	return _street_by_name.get(name, [])


static func addresses_on_street(name: String) -> Array:
	ensure_loaded()
	return _address_by_street.get(name, [])


static func short_name(full: String) -> String:
	var out := full
	for word in SHORT_WORDS.keys():
		out = out.replace(str(word) + " ", str(SHORT_WORDS[word]) + " ")
		if out.ends_with(str(word)):
			out = out.substr(0, out.length() - str(word).length()) + str(SHORT_WORDS[word])
	return out


static func speed_limit(name: String, kind: String) -> int:
	return _speed_for(name, kind)


static func to_world(lat: float, lon: float) -> Vector2:
	ensure_loaded()
	return Vector2((lon - _lon_origin) * _m_lon, -(lat - _lat_origin) * _m_lat)


## Nearest point on any street centreline (used for shop frontages and GPS).
## 40 m bucket index of the street network. Every house asks which street it is
## on, and with 14k ways a brute-force scan made the building pass take minutes.
static var _seg_a: PackedVector2Array = PackedVector2Array()
static var _seg_b: PackedVector2Array = PackedVector2Array()
static var _seg_cells: Dictionary = {}


static func _ensure_segment_index() -> void:
	if not _seg_cells.is_empty():
		return
	for s in _streets:
		var pts: PackedVector2Array = s["pts"]
		for i in range(pts.size() - 1):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var idx := _seg_a.size()
			_seg_a.append(a)
			_seg_b.append(b)
			var steps: int = maxi(1, int(a.distance_to(b) / 24.0))
			var last := Vector2i(2147483647, 2147483647)
			for k in range(steps + 1):
				var q := a.lerp(b, float(k) / float(steps))
				var key := Vector2i(int(floor(q.x / 40.0)), int(floor(q.y / 40.0)))
				if key == last:
					continue
				last = key
				var arr: PackedInt32Array = _seg_cells.get(key, PackedInt32Array())
				arr.append(idx)
				_seg_cells[key] = arr


static func nearest_street_point(p: Vector2) -> Vector2:
	ensure_loaded()
	_ensure_segment_index()
	if _seg_cells.is_empty():
		return p
	var best := p
	var best_d := 1e20
	var cx := int(floor(p.x / 40.0))
	var cy := int(floor(p.y / 40.0))
	for ring in 6:
		for dx in range(-ring, ring + 1):
			for dy in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) != ring:
					continue
				var arr: PackedInt32Array = _seg_cells.get(Vector2i(cx + dx, cy + dy), PackedInt32Array())
				for idx in arr:
					var q := Geometry2D.get_closest_point_to_segment(p, _seg_a[idx], _seg_b[idx])
					var d := p.distance_squared_to(q)
					if d < best_d:
						best_d = d
						best = q
		if ring >= 1 and best_d < 1e19 and best_d <= float(ring * 40) * float(ring * 40):
			break
	return best


## Street centreline merged into one fashion-agnostic polyline, for map drawing.
static func street_polylines(only_named: bool = true) -> Array[Dictionary]:
	ensure_loaded()
	var out: Array[Dictionary] = []
	for s in _streets:
		var name: String = s["name"]
		if only_named and name.is_empty():
			continue
		var kind: String = s["kind"]
		if kind in ["footway", "path", "steps", "cycleway", "track"]:
			continue
		out.append({"name": name, "kind": kind, "pts": s["pts"], "width": s["width"]})
	return out


## Search the address/street/landmark/shop index. Returns best matches first.
static func search(query: String, max_results: int = 40) -> Array[Dictionary]:
	ensure_loaded()
	var q := query.strip_edges().to_lower()
	if q.is_empty():
		return []
	# "226 bay" → number first, street after; also plain street names.
	var q_compact := q.replace(" street", " st").replace(" road", " rd") \
		.replace(" avenue", " ave").replace(" parade", " pde")
	var scored: Array[Dictionary] = []
	for entry in _addresses:
		var label: String = str(entry["label"]).to_lower()
		var short_label: String = (str(entry["house"]) + " " + str(entry["short"])).strip_edges().to_lower()
		var score := -1.0
		if label == q or short_label == q:
			score = 100.0
		elif label.begins_with(q) or short_label.begins_with(q):
			score = 80.0
		elif q in label or q in short_label:
			score = 55.0
		elif q_compact in label.replace(" street", " st"):
			score = 50.0
		else:
			# token match on a street name
			var street_l: String = str(entry["street"]).to_lower()
			if not street_l.is_empty() and (q in street_l or q in str(entry["short"]).to_lower()):
				score = 40.0
		if score < 0.0:
			continue
		match str(entry["kind"]):
			"street":
				score += 12.0
			"shop":
				score += 20.0
			"landmark":
				score += 6.0
		var copy: Dictionary = entry.duplicate()
		copy["score"] = score
		copy["distance"] = 0.0
		scored.append(copy)
	for shop in _shops:
		var lbl: String = str(shop["label"]).to_lower()
		if q in lbl or q in str(shop["address"]).to_lower():
			var c: Dictionary = shop.duplicate()
			c["label"] = "%s — %s" % [shop["name"], shop["address"]]
			c["score"] = 90.0 if lbl.begins_with(q) else 70.0
			scored.append(c)
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if is_equal_approx(float(a["score"]), float(b["score"])):
			return str(a["label"]) < str(b["label"])
		return float(a["score"]) > float(b["score"]))
	if scored.size() > max_results:
		scored.resize(max_results)
	return scored


## Map-specific: towns/landmarks for the full-screen map labels.
static func map_landmarks() -> Array[Dictionary]:
	ensure_loaded()
	var out: Array[Dictionary] = []
	for lm in _landmarks:
		var kind: String = lm["kind"]
		if kind in ["park", "pitch", "pier", "breakwater", "marina", "beach", "historic",
				"library", "club", "sports", "ferry_terminal", "station"]:
			out.append(lm)
	return out


# ----------------------------------------------------------- identification

static func parks() -> Array[Dictionary]:
	ensure_loaded()
	return _parks


## Open space under a point, for the HUD's "where am I" line.
static func park_at(p: Vector2) -> Dictionary:
	ensure_loaded()
	for park in _parks:
		var c: Vector2 = park["centroid"]
		if c.distance_squared_to(p) > 250000.0:
			continue
		var poly: PackedVector2Array = park["poly"]
		if Geometry2D.is_point_in_polygon(p, poly):
			return park
	return {}


static func building_type_label(b: Dictionary) -> String:
	match str(b.get("style", "")):
		"shop":
			return "Shops"
		"tower":
			return "Offices"
		"apartment":
			return "Apartments"
		"warehouse":
			return "Warehouse"
		"civic":
			return "Civic building"
		"outbuilding":
			return "Outbuilding"
		"terrace":
			return "Terrace"
		"semidetached":
			return "Semi-detached"
		_:
			return "House"


static func building_address(b: Dictionary) -> String:
	var street := short_name(str(b.get("street", "")))
	var house := str(b.get("house", ""))
	if street.is_empty():
		return ""
	if house.is_empty():
		return street
	return "%s %s" % [house, street]


## Nearest buildings, closest first. Budgeted by radius so a 4 Hz HUD update is
## a single pass over the 14.7k footprints.
static func nearby_buildings(p: Vector2, radius: float, limit: int = 6) -> Array[Dictionary]:
	ensure_loaded()
	var r2 := radius * radius
	var found: Array[Dictionary] = []
	for b in _buildings:
		var c: Vector2 = b["centroid"]
		var d := c.distance_squared_to(p)
		if d > r2:
			continue
		var copy: Dictionary = b.duplicate()
		copy["dist"] = sqrt(d)
		found.append(copy)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist"]) < float(b["dist"]))
	if found.size() > limit:
		found.resize(limit)
	return found
