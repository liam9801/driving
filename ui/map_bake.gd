class_name MapBake
extends RefCounted
## Rasterises the whole suburb into one texture at boot: bay, beaches, reserves,
## every street and every building footprint. The minimap and the full-screen
## address map both draw that single texture, so panning stays smooth on an iPad.

## 2048 keeps street names and blocks legible now the survey reaches Albert Park.
const RES := 2048
const MARGIN := 8

static var _texture: ImageTexture = null
static var last_image: Image = null
static var _scale: float = 1.0
static var _offset: Vector2 = Vector2.ZERO

const C_LAND := Color(0.086, 0.117, 0.145)
const C_WATER := Color(0.055, 0.145, 0.196)
const C_DEEP := Color(0.043, 0.117, 0.165)
const C_BEACH := Color(0.33, 0.31, 0.24)
const C_PARK := Color(0.11, 0.2, 0.13)
const C_BUILD := Color(0.16, 0.2, 0.24)
const C_BUILD_COMM := Color(0.23, 0.21, 0.16)
const C_BUILD_APT := Color(0.19, 0.235, 0.28)
const C_BUILD_IND := Color(0.2, 0.22, 0.235)
const C_PIER := Color(0.28, 0.31, 0.33)


static func texture() -> ImageTexture:
	if _texture == null:
		bake()
	return _texture


static func world_to_px(p: Vector2) -> Vector2:
	var bmin := PortMelbourneData.MAP_MIN
	return (p - bmin) * _scale + _offset


static func px_to_world(p: Vector2) -> Vector2:
	var bmin := PortMelbourneData.MAP_MIN
	return (p - _offset) / _scale + bmin


static func bake() -> ImageTexture:
	var span := PortMelbourneData.MAP_MAX - PortMelbourneData.MAP_MIN
	var usable := float(RES - MARGIN * 2)
	_scale = usable / maxf(span.x, span.y)
	_offset = Vector2(
		(float(RES) - span.x * _scale) * 0.5,
		(float(RES) - span.y * _scale) * 0.5)

	var img := Image.create(RES, RES, false, Image.FORMAT_RGBA8)
	img.fill(C_LAND)

	# The bay: everything south of the surveyed coastline.
	var coast := PackedVector2Array()
	var coast_lines := PortMelbourneData.coast_lines()
	if not coast_lines.is_empty():
		coast = coast_lines[0]
	var samples := PackedFloat32Array()
	samples.resize(RES)
	for px in RES:
		var world := px_to_world(Vector2(float(px), 0.0))
		samples[px] = _coast_z(coast, world.x)
	for px in RES:
		var world := px_to_world(Vector2(float(px), 0.0))
		var z_edge: float = samples[px]
		var row := int(world_to_px(Vector2(world.x, z_edge)).y)
		row = clampi(row, 0, RES - 1)
		img.fill_rect(Rect2i(px, row, 1, RES - row), C_WATER)
		img.fill_rect(Rect2i(px, row, 1, 1), C_BEACH)
		if row + 2 < RES:
			img.fill_rect(Rect2i(px, row + 1, 1, 2), C_DEEP)

	# Every reserve, oval, garden and patch of bushland, filled from its real
	# outline (this now includes the multipolygon parks such as Albert Park).
	for park in PortMelbourneData.parks():
		var poly: PackedVector2Array = park["poly"]
		if poly.size() < 3:
			continue
		var col := C_PARK
		match str(park["kind"]):
			"pitch", "stadium", "sports", "track":
				col = Color(0.14, 0.26, 0.15)
			"forest", "scrub", "wetland":
				col = Color(0.09, 0.16, 0.11)
			"cemetery":
				col = Color(0.12, 0.17, 0.13)
			"playground":
				col = Color(0.2, 0.24, 0.16)
		_fill_polygon(img, poly, col)
	# Inland water on top of the parks (Albert Park Lake sits inside the park).
	for wp in PortMelbourneData.water_polygons():
		if str(wp.get("kind", "")) != "water":
			continue
		var wpoly: PackedVector2Array = wp["poly"]
		if wpoly.size() >= 3:
			_fill_polygon(img, wpoly, C_WATER)

	for lm in PortMelbourneData.landmarks():
		if str(lm["kind"]) == "pier" or str(lm["kind"]) == "breakwater":
			var pts: PackedVector2Array = lm["poly"]
			for i in range(pts.size() - 1):
				_line(img, world_to_px(pts[i]), world_to_px(pts[i + 1]), C_PIER, 3)

	# Buildings, filled from their real footprints and tinted by type.
	for b in PortMelbourneData.buildings():
		var style: String = b["style"]
		var col := C_BUILD
		match style:
			"shop", "tower":
				col = C_BUILD_COMM
			"apartment":
				col = C_BUILD_APT
			"warehouse", "outbuilding":
				col = C_BUILD_IND
		_fill_polygon(img, b["poly"] as PackedVector2Array, col)

	# Streets on top.
	for s in PortMelbourneData.streets():
		var kind: String = s["kind"]
		if kind in ["footway", "path", "steps", "cycleway", "track"]:
			continue
		var pts: PackedVector2Array = s["pts"]
		var col := Color(0.34, 0.38, 0.42)
		var w := 1
		match kind:
			"motorway", "trunk":
				col = Color(0.42, 0.44, 0.46)
				w = 3
			"primary":
				col = Color(0.46, 0.48, 0.5)
				w = 3
			"secondary":
				col = Color(0.42, 0.45, 0.48)
				w = 2
			"tertiary":
				col = Color(0.38, 0.41, 0.45)
				w = 2
			"service":
				col = Color(0.24, 0.27, 0.3)
				w = 1
			_:
				col = Color(0.34, 0.38, 0.42)
				w = 1
		if s["name"] == "Bay Street":
			col = Color(0.62, 0.6, 0.48)
			w = 3
		for i in range(pts.size() - 1):
			_line(img, world_to_px(pts[i]), world_to_px(pts[i + 1]), col, w)

	# Auto shops as bright markers.
	for shop in PortMelbourneData.auto_shops():
		var c2: Vector2 = world_to_px(shop["pos"] as Vector2)
		var accent: Color = shop["accent"]
		img.fill_rect(Rect2i(int(c2.x) - 4, int(c2.y) - 4, 9, 9), accent)

	last_image = img
	_texture = ImageTexture.create_from_image(img)
	return _texture


static func map_rect() -> Rect2:
	var span := PortMelbourneData.MAP_MAX - PortMelbourneData.MAP_MIN
	return Rect2(PortMelbourneData.MAP_MIN, span)


static func _coast_z(coast: PackedVector2Array, x: float) -> float:
	if coast.size() < 2:
		return PortMelbourneData.MAP_MAX.y
	if x <= coast[0].x:
		return coast[0].y
	for i in range(coast.size() - 1):
		if x <= coast[i + 1].x:
			var t: float = (x - coast[i].x) / maxf(0.001, coast[i + 1].x - coast[i].x)
			return lerpf(coast[i].y, coast[i + 1].y, t)
	return coast[coast.size() - 1].y


## Scanline polygon fill in map pixels (Image has no polygon fill primitive).
static func _fill_polygon(img: Image, poly: PackedVector2Array, colour: Color) -> void:
	if poly.size() < 3:
		return
	var pts := PackedVector2Array()
	for p in poly:
		pts.append(world_to_px(p))
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	for p in pts:
		lo.x = minf(lo.x, p.x)
		lo.y = minf(lo.y, p.y)
		hi.x = maxf(hi.x, p.x)
		hi.y = maxf(hi.y, p.y)
	if hi.x - lo.x < 1.0 or hi.y - lo.y < 1.0:
		img.set_pixel(clampi(int(round((lo.x + hi.x) * 0.5)), 0, RES - 1),
			clampi(int(round((lo.y + hi.y) * 0.5)), 0, RES - 1), colour)
		return
	var y0 := clampi(int(floor(lo.y)), 0, RES - 1)
	var y1 := clampi(int(ceil(hi.y)), 0, RES - 1)
	for y in range(y0, y1 + 1):
		var xs: Array[float] = []
		var yf := float(y) + 0.5
		for i in pts.size():
			var a := pts[i]
			var b := pts[(i + 1) % pts.size()]
			if (a.y <= yf and b.y > yf) or (b.y <= yf and a.y > yf):
				var t := (yf - a.y) / (b.y - a.y)
				xs.append(a.x + t * (b.x - a.x))
		if xs.size() < 2:
			continue
		xs.sort()
		var i2 := 0
		while i2 + 1 < xs.size():
			var xa := clampi(int(round(xs[i2])), 0, RES - 1)
			var xb := clampi(int(round(xs[i2 + 1])), 0, RES - 1)
			if xb > xa:
				img.fill_rect(Rect2i(xa, y, xb - xa, 1), colour)
			i2 += 2


static func _poly_rect(poly: PackedVector2Array) -> Rect2i:
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	for p in poly:
		lo.x = minf(lo.x, p.x)
		lo.y = minf(lo.y, p.y)
		hi.x = maxf(hi.x, p.x)
		hi.y = maxf(hi.y, p.y)
	var a := world_to_px(lo)
	var b := world_to_px(hi)
	return Rect2i(int(a.x), int(a.y), maxi(1, int(b.x - a.x)), maxi(1, int(b.y - a.y)))


static func _line(img: Image, a: Vector2, b: Vector2, colour: Color, thickness: int) -> void:
	var x0 := int(a.x)
	var y0 := int(a.y)
	var x1 := int(b.x)
	var y1 := int(b.y)
	var dx := absi(x1 - x0)
	var dy := absi(y1 - y0)
	if dx > 2000 or dy > 2000:
		return
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx - dy
	var steps := 0
	var max_steps := dx + dy + 2
	while steps < max_steps:
		steps += 1
		if x0 >= 0 and y0 >= 0 and x0 < RES and y0 < RES:
			img.set_pixel(x0, y0, colour)
			if thickness > 1:
				img.set_pixel(mini(x0 + 1, RES - 1), y0, colour)
			if thickness > 2:
				img.set_pixel(x0, mini(y0 + 1, RES - 1), colour)
		if x0 == x1 and y0 == y1:
			break
		var e2 := err * 2
		if e2 > -dy:
			err -= dy
			x0 += sx
		if e2 < dx:
			err += dx
			y0 += sy
