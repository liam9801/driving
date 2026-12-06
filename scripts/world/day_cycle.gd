class_name DayCycle
extends Node3D
## Melbourne light: a bright afternoon, a golden hour that throws long shadows
## down Bay Street, and a night with sodium-orange street lamps and a lit bay.

signal phase_changed(name: String)

@export var hours: float = 17.2
@export var auto_advance: bool = true
@export var minutes_per_real_second: float = 0.6

var sun: DirectionalLight3D
var moon: DirectionalLight3D
var env: WorldEnvironment
var _phase: String = ""


func setup() -> void:
	if sun == null:
		sun = DirectionalLight3D.new()
		sun.name = "Sun"
		sun.shadow_enabled = true
		sun.directional_shadow_max_distance = 260.0
		sun.directional_shadow_split_1 = 0.08
		sun.directional_shadow_split_2 = 0.2
		sun.directional_shadow_split_3 = 0.45
		sun.shadow_bias = 0.04
		add_child(sun)
	if moon == null:
		moon = DirectionalLight3D.new()
		moon.name = "MoonFill"
		moon.light_energy = 0.0
		moon.shadow_enabled = false
		add_child(moon)
	if env == null:
		env = WorldEnvironment.new()
		env.name = "Environment"
		var e := Environment.new()
		e.background_mode = Environment.BG_SKY
		var sky := Sky.new()
		var mat := ProceduralSkyMaterial.new()
		mat.sky_top_color = Color(0.28, 0.46, 0.72)
		mat.sky_horizon_color = Color(0.72, 0.8, 0.86)
		mat.ground_bottom_color = Color(0.24, 0.26, 0.28)
		mat.ground_horizon_color = Color(0.6, 0.66, 0.7)
		mat.sun_angle_max = 22.0
		mat.sun_curve = 0.12
		sky.sky_material = mat
		e.sky = sky
		e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		e.ambient_light_sky_contribution = 1.0
		e.ambient_light_energy = 1.0
		e.tonemap_mode = Environment.TONE_MAPPER_ACES
		e.tonemap_white = 6.0
		e.glow_enabled = true
		e.glow_intensity = 0.35
		e.glow_bloom = 0.05
		e.glow_hdr_threshold = 1.1
		e.fog_enabled = true
		e.fog_light_color = Color(0.66, 0.72, 0.78)
		e.fog_density = 0.0016
		e.fog_sky_affect = 0.35
		e.ssao_enabled = false
		e.adjustment_enabled = true
		e.adjustment_contrast = 1.04
		e.adjustment_saturation = 1.05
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
	var day_f: float = clampf((hours - 6.0) / 12.0, 0.0, 1.0)
	var elevation: float = sin(day_f * PI)
	var night: float = clampf(1.0 - elevation * 2.2, 0.0, 1.0)
	var golden: float = clampf(1.0 - absf(day_f - 0.78) * 5.5, 0.0, 1.0)
	var e := env.environment

	# Sun arcs east to west over the bay; the golden hour throws light down the
	# east-west streets, which is why Port Melbourne glows at 7 pm.
	var azimuth: float = lerpf(-70.0, 250.0, day_f)
	sun.rotation_degrees = Vector3(-lerpf(3.0, 82.0, elevation) * signf(1.0), azimuth, 0.0)
	sun.rotation_degrees.x = -clampf(elevation * 88.0 + 2.0, 2.0, 90.0)
	sun.light_energy = lerpf(0.0, 1.55, clampf(elevation * 2.4, 0.0, 1.0))
	sun.light_color = Color(1.0, 0.98, 0.95).lerp(Color(1.0, 0.72, 0.44), golden)
	sun.shadow_enabled = elevation > 0.02

	moon.light_energy = night * 0.22
	moon.rotation_degrees = Vector3(-48, 140, 0)
	moon.light_color = Color(0.62, 0.72, 0.95)

	e.ambient_light_energy = lerpf(0.34, 1.05, clampf(elevation * 1.8, 0.0, 1.0))
	e.background_energy_multiplier = lerpf(0.35, 1.0, clampf(elevation * 1.6, 0.0, 1.0))
	e.fog_light_color = Color(0.05, 0.07, 0.12).lerp(Color(0.72, 0.75, 0.78), clampf(elevation * 2.0, 0.0, 1.0))
	e.fog_light_color = e.fog_light_color.lerp(Color(0.9, 0.65, 0.42), golden * 0.5)
	e.fog_density = lerpf(0.0045, 0.0013, clampf(elevation * 2.0, 0.0, 1.0))

	var sky_mat: ProceduralSkyMaterial = null
	if e.sky != null and e.sky.sky_material is ProceduralSkyMaterial:
		sky_mat = e.sky.sky_material as ProceduralSkyMaterial
	if sky_mat != null:
		var top_day := Color(0.24, 0.44, 0.72)
		var top_night := Color(0.02, 0.035, 0.075)
		var horizon_day := Color(0.72, 0.82, 0.9)
		var horizon_night := Color(0.06, 0.08, 0.14)
		var horizon_gold := Color(0.95, 0.62, 0.38)
		sky_mat.sky_top_color = top_night.lerp(top_day, clampf(elevation * 1.8, 0.0, 1.0))
		var horizon := horizon_night.lerp(horizon_day, clampf(elevation * 2.0, 0.0, 1.0))
		sky_mat.sky_horizon_color = horizon.lerp(horizon_gold, golden * 0.75)
		sky_mat.ground_horizon_color = sky_mat.sky_horizon_color.darkened(0.45)
		sky_mat.ground_bottom_color = Color(0.03, 0.035, 0.05).lerp(Color(0.2, 0.22, 0.24), elevation)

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
