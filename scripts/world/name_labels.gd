class_name NameLabels
extends Node3D
## Floating name tags for the world you are driving through: shops, halls,
## apartments, warehouses and reserves get a small label above the roof so you
## can tell which building is which from the driver's seat.

const POOL := 16
const BUILDING_RADIUS := 120.0
const BUILDING_LABELS := 7
const PARK_RADIUS := 280.0
const PARK_LABELS := 3
const PLACE_RADIUS := 320.0
const PLACE_LABELS := 2

const NOTABLE_STYLES: Array[String] = ["shop", "tower", "apartment", "warehouse", "civic"]
const PLACE_KINDS: Array[String] = ["pier", "station", "library", "club", "sports",
	"ferry_terminal", "historic", "tourism", "school", "museum"]

var _labels: Array[Label3D] = []
var _used: int = 0
var _timer: float = 0.0


func _ready() -> void:
	for i in POOL:
		var label := Label3D.new()
		# Constant screen size: a name tag, not a wall of text 3 m from the lens.
		label.fixed_size = true
		label.font_size = 26
		label.pixel_size = 0.01
		label.outline_size = 9
		label.outline_modulate = Color(0.01, 0.03, 0.05, 0.92)
		label.modulate = Color(0.96, 0.98, 1.0)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.visible = false
		label.text = ""
		add_child(label)
		_labels.append(label)


func visible_count() -> int:
	return _used


## Once or twice a second is plenty: the labels must not swim while driving.
func refresh(pos: Vector3, delta: float) -> void:
	_timer -= delta
	if _timer > 0.0 and _used > 0:
		return
	_timer = 0.28
	_used = 0
	var eye := Vector2(pos.x, pos.z)
	var placed: Array[Vector2] = []
	_place_buildings(eye, placed)
	_place_parks(eye, placed)
	_place_landmarks(eye, placed)
	for i in _labels.size():
		_labels[i].visible = i < _used


func _take(at: Vector3, head: String, sub: String, dist: float, radius: float) -> void:
	if _used >= _labels.size():
		return
	var label := _labels[_used]
	label.text = head if sub.is_empty() else "%s\n%s" % [head, sub]
	label.position = at
	label.modulate.a = clampf(1.35 - dist / radius, 0.3, 1.0)
	label.visible = true
	_used += 1


func _free_spot(p: Vector2, placed: Array[Vector2], spacing: float) -> bool:
	for q in placed:
		if q.distance_squared_to(p) < spacing * spacing:
			return false
	return true


func _place_buildings(eye: Vector2, placed: Array[Vector2]) -> void:
	var near := PortMelbourneData.nearby_buildings(eye, BUILDING_RADIUS, 64)
	var count := 0
	for b in near:
		if count >= BUILDING_LABELS:
			break
		var name := str(b.get("name", ""))
		var style := str(b.get("style", ""))
		if name.is_empty() and style not in NOTABLE_STYLES:
			continue
		var c: Vector2 = b["centroid"]
		if not _free_spot(c, placed, 16.0):
			continue
		var address := PortMelbourneData.building_address(b)
		var kind := PortMelbourneData.building_type_label(b)
		var head := name if not name.is_empty() else address
		if head.is_empty():
			head = kind
		var sub := address if not name.is_empty() and not address.is_empty() else kind
		var height := float(b.get("height", 6.0))
		_take(Vector3(c.x, height + 2.2, c.y), head, sub, float(b["dist"]), BUILDING_RADIUS)
		placed.append(c)
		count += 1


func _place_parks(eye: Vector2, placed: Array[Vector2]) -> void:
	var candidates: Array[Dictionary] = []
	for park in PortMelbourneData.parks():
		if str(park["name"]).is_empty():
			continue
		if str(park["kind"]) in ["grass", "scrub", "forest", "wetland"]:
			continue
		var c: Vector2 = park["centroid"]
		var d := c.distance_to(eye)
		if d > PARK_RADIUS:
			continue
		var copy: Dictionary = park.duplicate()
		copy["dist"] = d
		candidates.append(copy)
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist"]) < float(b["dist"]))
	var count := 0
	for park in candidates:
		if count >= PARK_LABELS:
			break
		var c: Vector2 = park["centroid"]
		if not _free_spot(c, placed, 22.0):
			continue
		var kind := str(park["kind"])
		var sub := "Reserve"
		match kind:
			"pitch", "stadium", "sports":
				sub = "Sports ground"
			"garden":
				sub = "Garden"
			"playground":
				sub = "Playground"
			"golf":
				sub = "Golf course"
			"cemetery":
				sub = "Cemetery"
			"forest", "scrub", "nature":
				sub = "Bushland"
		_take(Vector3(c.x, 4.2, c.y), str(park["name"]), sub, float(park["dist"]), PARK_RADIUS)
		placed.append(c)
		count += 1


func _place_landmarks(eye: Vector2, placed: Array[Vector2]) -> void:
	var candidates: Array[Dictionary] = []
	for lm in PortMelbourneData.landmarks():
		if str(lm["kind"]) not in PLACE_KINDS:
			continue
		var name := str(lm["name"])
		if name.is_empty():
			continue
		var p: Vector2 = lm["pos"]
		var d := p.distance_to(eye)
		if d > PLACE_RADIUS:
			continue
		var copy: Dictionary = lm.duplicate()
		copy["dist"] = d
		candidates.append(copy)
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist"]) < float(b["dist"]))
	var count := 0
	for lm in candidates:
		if count >= PLACE_LABELS:
			break
		var p: Vector2 = lm["pos"]
		if not _free_spot(p, placed, 24.0):
			continue
		_take(Vector3(p.x, 7.0, p.y), str(lm["name"]), "", float(lm["dist"]), PLACE_RADIUS)
		placed.append(p)
		count += 1
