class_name SkidMarks
extends Node3D
## Ring-buffered tyre marks. One MultiMesh draws up to 600 quads laid flat on
## the road, fading out oldest-first, so drifting on an iPad costs one draw call.

const MAX_MARKS := 600
const MARK_LIFE := 14.0
const FADE_INTERVAL := 0.2

var _mm: MultiMesh
var _mmi: MultiMeshInstance3D
var _ages: PackedFloat32Array = PackedFloat32Array()
var _base_alpha: PackedFloat32Array = PackedFloat32Array()
var _cursor: int = 0
var _used: int = 0
var _fade_timer: float = 0.0
var _last_pos: Vector3 = Vector3.ZERO
var _has_last: bool = false


func _ready() -> void:
	if _mmi != null:
		return
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.orientation = PlaneMesh.FACE_Y
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.045, 0.045, 0.05, 0.55)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.disable_receive_shadows = true
	quad.material = mat

	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.mesh = quad
	_mm.instance_count = MAX_MARKS
	_mm.visible_instance_count = 0

	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "SkidMarkBuffer"
	_mmi.multimesh = _mm
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(_mmi)

	_ages.resize(MAX_MARKS)
	_base_alpha.resize(MAX_MARKS)
	for i in MAX_MARKS:
		_ages[i] = MARK_LIFE
		_base_alpha[i] = 0.0


## Lay one mark at `pos` (world space) on a surface with `normal`.
## `dir` is the direction of travel; pass it for correctly stretched marks.
func add_mark(pos: Vector3, normal: Vector3, width: float, alpha: float,
		dir: Vector3 = Vector3.ZERO) -> void:
	if _mm == null:
		return
	var travel := dir
	travel.y = 0.0
	if travel.length_squared() < 0.0001:
		if _has_last and (pos - _last_pos).length_squared() > 0.0001:
			travel = pos - _last_pos
			travel.y = 0.0
		else:
			travel = Vector3.FORWARD
	travel = travel.normalized()

	var up := normal.normalized()
	if up.length_squared() < 0.5:
		up = Vector3.UP
	var side := up.cross(travel).normalized()
	var fwd := side.cross(up).normalized()
	var basis := Basis(side, up, fwd)
	# Stretch along travel so fast slides leave long streaks.
	var length := clampf(width * 1.9, 0.25, 1.5)
	var xform := Transform3D(
		basis.scaled(Vector3(maxf(width, 0.06), 1.0, length)),
		pos + up * 0.018)
	_mm.set_instance_transform(_cursor, xform)
	_base_alpha[_cursor] = clampf(alpha, 0.05, 0.9)
	_ages[_cursor] = 0.0
	_mm.set_instance_color(_cursor, Color(1, 1, 1, _base_alpha[_cursor]))

	_cursor = (_cursor + 1) % MAX_MARKS
	_used = mini(_used + 1, MAX_MARKS)
	_mm.visible_instance_count = _used
	_last_pos = pos
	_has_last = true


func _process(delta: float) -> void:
	if _mm == null or _used == 0:
		return
	_fade_timer += delta
	var do_fade := _fade_timer >= FADE_INTERVAL
	if do_fade:
		_fade_timer = 0.0
	for i in _used:
		if _ages[i] >= MARK_LIFE:
			continue
		_ages[i] = minf(_ages[i] + delta, MARK_LIFE)
		if do_fade:
			var t: float = _ages[i] / MARK_LIFE
			var a: float = _base_alpha[i] * (1.0 - t * t)
			_mm.set_instance_color(i, Color(1, 1, 1, maxf(a, 0.0)))


func clear_marks() -> void:
	if _mm == null:
		return
	for i in MAX_MARKS:
		_ages[i] = MARK_LIFE
		_base_alpha[i] = 0.0
		_mm.set_instance_color(i, Color(1, 1, 1, 0.0))
	_mm.visible_instance_count = 0
	_used = 0
	_cursor = 0
	_has_last = false
