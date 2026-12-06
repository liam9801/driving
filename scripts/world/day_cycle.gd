class_name DayCycle
extends Node3D
## Melbourne light: a clear southern-hemisphere day with a deep blue sky, a
## compact sun disc, soft long shadows and a thin golden hour, then a night lit
## by sodium lamps and the bay.
##
## Haze is depth fog with a height term rather than one global exponential
## fog, so walls a few streets away keep their colour and contrast instead of
## washing pink, and a cool sky-fill light lifts the shaded side of buildings.

signal phase_changed(name: String)

## 15:30: high sun, blue sky, the light the bay actually gets on a clear day.
@export var hours: float = 15.5
@export var auto_advance: bool = true
@export var minutes_per_real_second: float = 0.6

var sun: DirectionalLight3D
var moon: DirectionalLight3D
var fill: DirectionalLight3D
var env: WorldEnvironment
var _phase: String = ""

const SKY_TOP_DAY := Color(0.07, 0.20, 0.53)
const SKY_TOP_NIGHT := Color(0.008, 0.013, 0.036)
const HORIZON_DAY := Color(0.60, 0.73, 0.87)
const HORIZON_NIGHT := Color(0.035, 0.048, 0.085)
const HORIZON_GOLD := Color(0.95, 0.66, 0.42)
const SUN_WHITE := Color(1.0, 0.97, 0.93)
const SUN_GOLD := Color(1.0, 0.70, 0.42)
const FOG_DAY := Color(0.64, 0.72, 0.80)
const FOG_GOLD := Color(0.84, 0.70, 0.56)
const FOG_NIGHT := Color(0.03, 0.042, 0.07)


func setup() -> void:
	if sun == null:
		sun = DirectionalLight3D.new()
		sun.name = "Sun"
		sun.shadow_enabled = true
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_max_distance = 420.0
		sun.directional_shadow_split_1 = 0.06
		sun.directional_shadow_split_2 = 0.17
		sun.directional_shadow_split_3 = 0.42
		sun.directional_shadow_blend_splits = true
		sun.shadow_bias = 0.03
		sun.shadow_normal_bias = 1.4
		sun.shadow_opacity = 0.94
		# The sun is half a degree across; a slightly wider source gives the
		# soft, long-shadowed edges real afternoon light has.
		sun.light_angular_distance = 1.1
		add_child(sun)
	if fill == null:
		# Cool skylight bounced off the bay, from the side away from the sun.
		# This is what stops shaded facades reading as flat black slabs.
		fill = DirectionalLight3D.new()
		fill.name = "SkyFill"
		fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		fill.shadow_enabled = false
		fill.light_color = Color(0.70, 0.80, 1.0)
		fill.light_energy = 0.30
		fill.light_specular = 0.15
		add_child(fill)
	if moon == null:
		moon = DirectionalLight3D.new()
		moon.name = "MoonFill"
		moon.light_energy = 0.0
		moon.shadow_enabled = false
		moon.light_color = Color(0.55, 0.66, 0.92)
		add_child(moon)
	if env == null:
		env = WorldEnvironment.new()
		env.name = "Environment"
		var e := Environment.new()
		e.background_mode = Environment.BG_SKY
		var sky := Sky.new()
		# 128 px radiance updated a face per frame: soft, believable reflections
		# on paint and glass without rebuilding a 256 px cubemap every frame.
		sky.radiance_size = Sky.RADIANCE_SIZE_128
		sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
		var mat := ProceduralSkyMaterial.new()
		mat.sky_top_color = SKY_TOP_DAY
		mat.sky_horizon_color = HORIZON_DAY
		mat.sky_curve = 0.10
		mat.sky_energy_multiplier = 1.0
		mat.ground_horizon_color = Color(0.36, 0.38, 0.40)
		mat.ground_bottom_color = Color(0.10, 0.11, 0.12)
		mat.ground_curve = 0.02
		# A compact sun disc with a tight glow, not a 30 degree smear.
		mat.sun_angle_max = 7.0
		mat.sun_curve = 0.055
		mat.use_debanding = true
		sky.sky_material = mat
		e.sky = sky
		e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		e.ambient_light_sky_contribution = 1.0
		e.ambient_light_energy = 0.95
		e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		e.tonemap_mode = Environment.TONE_MAPPER_ACES
		e.tonemap_exposure = 1.0
		# A white point near 1.6 keeps skies blue and bricks red; the old 6.0
		# compressed everything into grey-pink haze.
		e.tonemap_white = 1.6
		e.glow_enabled = true
		e.glow_intensity = 0.22
		e.glow_strength = 0.9
		e.glow_bloom = 0.02
		e.glow_hdr_threshold = 1.25
		e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
		e.fog_enabled = true
		e.fog_mode = Environment.FOG_MODE_DEPTH
		e.fog_light_color = FOG_DAY
		e.fog_light_energy = 0.9
		e.fog_sun_scatter = 0.14
		e.fog_density = 0.0
		e.fog_depth_begin = 90.0
		e.fog_depth_end = 2400.0
		e.fog_depth_curve = 1.3
		e.fog_aerial_perspective = 0.35
		e.fog_sky_affect = 0.06
		e.fog_height = 6.0
		e.fog_height_density = 0.004
		e.ssao_enabled = false
		e.adjustment_enabled = true
		e.adjustment_brightness = 1.0
		e.adjustment_contrast = 1.06
		e.adjustment_saturation = 1.04
		env.environment = e
		add_child(env)
	apply_time()


func set_hours(h: float) -> void:
	hours = fposmod(h, 24.0)
	apply_time()


func advance(delta: float) -> void:
	hours = fposmod(hours + delta * minutes_per_real_second / 60.0, 24.0)


func _process(delta: float) -> void:
	if auto_advance:
		advance(delta)
		apply_time()


func apply_time() -> void:
	if sun == null or env == null:
		return
	var e := env.environment
	# Sunset about 20:00 and sunrise about 5:50 in Melbourne's summer, with the
	# sun topping out near 72 degrees between the south-east and south-west.
	var day_f: float = clampf((hours - 5.8) / 14.3, 0.0, 1.0)
	var elevation: float = sin(day_f * PI) * 72.0
	var strength: float = clampf(elevation / 42.0, 0.0, 1.0)
	var daylight: float = clampf(elevation / 12.0, 0.0, 1.0)
	var golden: float = clampf(1.0 - elevation / 11.0, 0.0, 1.0)
	var night: float = clampf(1.0 - elevation / 3.0, 0.0, 1.0)
	var azimuth: float = lerpf(96.0, 264.0, day_f)

	sun.rotation_degrees = Vector3(-clampf(elevation, 1.2, 88.0), azimuth, 0.0)
	sun.light_energy = lerpf(0.0, 2.55, pow(strength, 0.85))
	sun.light_color = SUN_WHITE.lerp(SUN_GOLD, golden * 0.9)
	sun.light_angular_distance = lerpf(1.5, 0.6, strength)
	sun.shadow_enabled = elevation > 1.0

	fill.rotation_degrees = Vector3(-26.0, azimuth + 168.0, 0.0)
	fill.light_energy = lerpf(0.04, 0.34, strength)

	moon.light_energy = night * 0.20
	moon.rotation_degrees = Vector3(-44, 138, 0)

	e.ambient_light_energy = lerpf(0.16, 1.0, clampf(elevation / 22.0, 0.0, 1.0))
	e.background_energy_multiplier = lerpf(0.28, 1.0, clampf(elevation / 14.0, 0.0, 1.0))
	e.tonemap_exposure = lerpf(1.35, 0.96, strength)

	# Ground-level haze only: distance haze starts at 90 m and stays thin, so
	# the street you are driving down is never tinted.
	e.fog_light_color = FOG_NIGHT.lerp(FOG_DAY, clampf(elevation / 16.0, 0.0, 1.0))
	e.fog_light_color = e.fog_light_color.lerp(FOG_GOLD, golden * 0.35)
	e.fog_light_energy = lerpf(0.6, 0.95, strength)
	e.fog_depth_begin = lerpf(35.0, 90.0, strength)
	e.fog_depth_end = lerpf(950.0, 2600.0, strength)
	e.fog_depth_curve = lerpf(1.7, 1.25, strength)
	e.fog_height_density = lerpf(0.020, 0.004, strength)
	e.fog_sun_scatter = lerpf(0.05, 0.16, strength)

	var sky_mat: ProceduralSkyMaterial = null
	if e.sky != null and e.sky.sky_material is ProceduralSkyMaterial:
		sky_mat = e.sky.sky_material as ProceduralSkyMaterial
	if sky_mat != null:
		sky_mat.sky_top_color = SKY_TOP_NIGHT.lerp(SKY_TOP_DAY, pow(clampf(elevation / 16.0, 0.0, 1.0), 0.65))
		sky_mat.sky_horizon_color = HORIZON_NIGHT.lerp(HORIZON_DAY, clampf(elevation / 12.0, 0.0, 1.0))
		sky_mat.sky_horizon_color = sky_mat.sky_horizon_color.lerp(HORIZON_GOLD, golden * 0.55)
		sky_mat.ground_horizon_color = sky_mat.sky_horizon_color.darkened(0.62)
		sky_mat.ground_bottom_color = Color(0.026, 0.028, 0.034).lerp(
			Color(0.15, 0.16, 0.17), clampf(elevation / 20.0, 0.0, 1.0))
		sky_mat.sky_energy_multiplier = lerpf(0.5, 1.0, strength)
		sky_mat.sun_angle_max = lerpf(12.0, 7.0, strength)

	var label := "Night"
	if hours >= 5.0 and hours < 8.0:
		label = "Dawn"
	elif hours >= 8.0 and hours < 16.5:
		label = "Afternoon"
	elif hours >= 16.5 and hours < 20.0:
		label = "Golden hour"
	elif hours >= 20.0 or hours < 5.0:
		label = "Night"
	if label != _phase:
		_phase = label
		phase_changed.emit(label)
