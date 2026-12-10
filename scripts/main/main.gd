extends Node3D
## Entry point: builds Port Melbourne, spawns the car, traffic and UI, then owns
## the top-level game loop (driving input, GPS waypoint, auto shops, day cycle).

const WAYPOINT_COLOR := Color(0.2, 0.85, 1.0)
const NameLabelsScript := preload("res://scripts/world/name_labels.gd")

var world: WorldBuilder
var vehicle: VehicleController
var traffic: TrafficManager
var tram: Tram
var street_life: StreetLife
var day: DayCycle
var hud: GameHUD
var address_map: AddressMapUI
var autoshop_ui: AutoShopUI
var touch_controls: TouchControls
var loading: LoadingOverlay

var _waypoint_node: Node3D
var _waypoint_label: Label3D
var _guide_node: Node3D
var _labels
var _place_timer: float = 0.0
var _route_mesh: MeshInstance3D
var _shop_open: bool = false
var _shop_cooldown: float = 0.0
var _active_shop: Dictionary = {}
var _top_speed: float = 0.0
var _elapsed: float = 0.0
var _nav_path: PackedVector3Array = PackedVector3Array()
var _nav_names: PackedStringArray = PackedStringArray()
var _nav_timer: float = 0.0
var _nav_arrived: bool = false


func _ready() -> void:
	_setup_environment()
	loading = LoadingOverlay.new()
	loading.name = "Loading"
	_ui_layer().add_child(loading)
	await get_tree().process_frame

	world = WorldBuilder.new()
	world.name = "PortMelbourne"
	_node("World").add_child(world)
	world.progress_changed.connect(_on_world_progress)
	await world.build()

	_spawn_vehicle()
	_spawn_traffic()
	_spawn_life()
	_build_ui()
	_build_waypoint_visuals()
	_labels = NameLabelsScript.new()
	_labels.name = "NameLabels"
	_node("World").add_child(_labels)
	_connect_signals()
	loading.finish()
	print("[Main] Port Melbourne online — %d shops, %d lanes" % [
		world.shops.size(), world.graph.lanes.size()])
	if "--smoke-test" in OS.get_cmdline_user_args() or "--smoke-test" in OS.get_cmdline_args():
		_smoke_test()


func _node(path: String) -> Node3D:
	var found := get_node_or_null(path)
	if found is Node3D:
		return found as Node3D
	var created := Node3D.new()
	created.name = path
	add_child(created)
	return created


func _ui_layer() -> CanvasLayer:
	var layer: CanvasLayer = get_node_or_null("UI") as CanvasLayer
	if layer != null:
		return layer
	layer = CanvasLayer.new()
	layer.name = "UI"
	add_child(layer)
	return layer


func _setup_environment() -> void:
	day = DayCycle.new()
	day.name = "DayCycle"
	_node("Lighting").add_child(day)
	day.setup()
	day.set_hours(GameState.day_time)


func _spawn_vehicle() -> void:
	var anchor: Transform3D = world.spawn_anchor
	vehicle = VehicleController.new()
	vehicle.name = "PlayerCar"
	_node("Vehicle").add_child(vehicle)
	GameState.tuning.car_id = GameState.spec_id
	vehicle.setup(GameState.spec_id, anchor)
	vehicle.tuning = GameState.tuning
	vehicle.apply_tuning(GameState.tuning)
	vehicle.use_internal_input = false
	vehicle.respawn(anchor.origin, anchor.basis.get_euler().y)
	if vehicle.camera_rig != null and vehicle.camera_rig.cam != null:
		vehicle.camera_rig.cam.current = true
	vehicle.speed_changed.connect(_on_speed_changed)
	vehicle.impact.connect(_on_impact)


func _spawn_traffic() -> void:
	traffic = TrafficManager.new()
	traffic.name = "AmbientTraffic"
	_node("Traffic").add_child(traffic)
	traffic.setup(world.graph, 46)


func _spawn_life() -> void:
	tram = Tram.new()
	tram.name = "Route109Tram"
	_node("Traffic").add_child(tram)
	tram.setup(world)
	street_life = StreetLife.new()
	street_life.name = "StreetLife"
	_node("World").add_child(street_life)
	street_life.setup(world)


func _build_ui() -> void:
	autoshop_ui = AutoShopUI.new()
	_ui_layer().add_child(autoshop_ui)
	autoshop_ui.setup(vehicle, self)
	address_map = AddressMapUI.new()
	_ui_layer().add_child(address_map)
	address_map.setup(world.graph, vehicle)
	hud = GameHUD.new()
	_ui_layer().add_child(hud)
	hud.setup(vehicle, traffic)
	touch_controls = TouchControls.new()
	_ui_layer().add_child(touch_controls)
	touch_controls.setup(vehicle)


func _build_waypoint_visuals() -> void:
	_waypoint_node = Node3D.new()
	_waypoint_node.name = "WaypointMarker"
	_waypoint_node.visible = false
	add_child(_waypoint_node)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = WAYPOINT_COLOR
	mat.emission_enabled = true
	mat.emission = WAYPOINT_COLOR
	mat.emission_energy_multiplier = 2.2
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	# A light column on the destination itself, the way a mission marker reads.
	var beam := MeshInstance3D.new()
	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.5
	beam_mesh.bottom_radius = 0.5
	beam_mesh.height = 15.0
	beam_mesh.radial_segments = 10
	beam_mesh.cap_top = false
	beam_mesh.cap_bottom = false
	beam.mesh = beam_mesh
	var beam_mat := mat.duplicate() as StandardMaterial3D
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.albedo_color = Color(WAYPOINT_COLOR.r, WAYPOINT_COLOR.g, WAYPOINT_COLOR.b, 0.3)
	beam_mat.emission_energy_multiplier = 1.2
	beam.material_override = beam_mat
	beam.position = Vector3(0, 7.5, 0)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_waypoint_node.add_child(beam)

	var cone := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = 0.8
	mesh.height = 1.8
	mesh.radial_segments = 4
	cone.mesh = mesh
	cone.material_override = mat
	cone.rotation_degrees = Vector3(180, 0, 0)
	cone.position = Vector3(0, 15.4, 0)
	_waypoint_node.add_child(cone)

	_waypoint_label = Label3D.new()
	_waypoint_label.font_size = 30
	_waypoint_label.pixel_size = 0.01
	_waypoint_label.fixed_size = true
	_waypoint_label.modulate = Color(0.85, 0.98, 1)
	_waypoint_label.outline_size = 12
	_waypoint_label.outline_modulate = Color(0.02, 0.05, 0.08)
	_waypoint_label.position = Vector3(0, 17.4, 0)
	_waypoint_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_waypoint_node.add_child(_waypoint_label)

	# A small arrow over the car, so the giant destination label is not needed.
	_guide_node = Node3D.new()
	_guide_node.name = "GuideArrow"
	_guide_node.visible = false
	add_child(_guide_node)
	var guide := MeshInstance3D.new()
	var guide_mesh := CylinderMesh.new()
	guide_mesh.top_radius = 0.0
	guide_mesh.bottom_radius = 0.36
	guide_mesh.height = 1.0
	guide_mesh.radial_segments = 4
	guide.mesh = guide_mesh
	guide.material_override = mat
	guide.rotation_degrees = Vector3(-90, 0, 0)
	_guide_node.add_child(guide)

	_route_mesh = MeshInstance3D.new()
	_route_mesh.name = "RouteLine"
	add_child(_route_mesh)


func _connect_signals() -> void:
	GameInput.toggle_map.connect(_toggle_map)
	GameInput.toggle_camera.connect(_cycle_camera)
	GameInput.toggle_lights.connect(_toggle_lights)
	GameInput.reset_car.connect(_reset_car)
	GameInput.toggle_indicators.connect(_toggle_indicator)
	GameInput.toggle_help.connect(func() -> void: hud.toggle_help())
	GameState.waypoint_changed.connect(_on_waypoint_changed)
	GameState.toast.connect(func(text: String) -> void: hud.show_toast(text))
	GameState.tuning_changed.connect(_on_tuning_changed)
	for shop in world.shops:
		var trig: Area3D = shop.get("trigger")
		if trig != null:
			trig.body_entered.connect(_on_shop_trigger.bind(shop))


func _process(delta: float) -> void:
	_elapsed += delta
	_shop_cooldown = maxf(0.0, _shop_cooldown - delta)
	if vehicle == null:
		return
	if _shop_open:
		vehicle.set_controls(0.0, 0.0, 1.0, true)
	elif GameInput.input_locked:
		# The map, a menu or a load must not leave the last throttle pinned.
		vehicle.set_controls(0.0, 0.0, 0.0, false)
	else:
		vehicle.set_controls(GameInput.steer, GameInput.throttle, GameInput.brake, GameInput.handbrake)

	if GameState.has_waypoint and _waypoint_node != null:
		var car_pos := vehicle.global_position
		var target := GameState.waypoint
		_waypoint_node.global_position = Vector3(target.x, 0.0, target.z)
		_waypoint_label.text = GameState.waypoint_label
		_waypoint_node.visible = true
		if _guide_node != null:
			var dir := target - car_pos
			dir.y = 0.0
			_guide_node.global_position = car_pos + Vector3(0, 2.6, 0)
			_guide_node.visible = dir.length() > 26.0
			if dir.length_squared() > 1.0:
				_guide_node.look_at(Vector3(target.x, _guide_node.global_position.y, target.z),
					Vector3.UP)
	elif _waypoint_node != null:
		_waypoint_node.visible = false
		if _guide_node != null:
			_guide_node.visible = false

	if _labels != null:
		_labels.refresh(vehicle.global_position, delta)
	if street_life != null:
		street_life.refresh(vehicle.global_position, delta)
	if tram != null:
		tram.advance(delta)
	_update_place(delta)
	_update_navigation(delta)
	_top_speed = maxf(_top_speed, vehicle.get_speed_kmh())
	GameState.best_top_speed = maxf(GameState.best_top_speed, _top_speed)


func _park_kind_label(kind: String) -> String:
	match kind:
		"pitch", "stadium", "sports", "track":
			return "Sports ground"
		"garden":
			return "Garden"
		"playground":
			return "Playground"
		"golf":
			return "Golf course"
		"cemetery":
			return "Cemetery"
		"forest", "scrub", "nature", "wetland":
			return "Bushland"
		_:
			return "Reserve"


## "139 Cruikshank St · Terrace" (or the reserve you are inside) in the top-left
## card, refreshed a few times a second.
func _update_place(delta: float) -> void:
	if hud == null:
		return
	_place_timer -= delta
	if _place_timer > 0.0:
		return
	_place_timer = 0.35
	var p := Vector2(vehicle.global_position.x, vehicle.global_position.z)
	var park := PortMelbourneData.park_at(p)
	if not park.is_empty():
		var kind := _park_kind_label(str(park["kind"]))
		var name := str(park["name"])
		hud.set_place(("%s · %s" % [name, kind]) if not name.is_empty() else kind)
		return
	var near := PortMelbourneData.nearby_buildings(p, 45.0, 1)
	if near.is_empty():
		hud.set_place("")
		return
	var b: Dictionary = near[0]
	var parts := PackedStringArray()
	var nm := str(b.get("name", ""))
	var address := PortMelbourneData.building_address(b)
	if not nm.is_empty():
		parts.append(nm)
	if not address.is_empty():
		parts.append(address)
	parts.append(PortMelbourneData.building_type_label(b))
	hud.set_place(" · ".join(parts))


## Dev/CI self-test (run with `--smoke-test`): drives, cycles cameras, opens the
## address map, drops a waypoint and opens a workshop, then reports failures.
func _smoke_test() -> void:
	var checks: Array[String] = []
	var failures: Array[String] = []
	var check := func(ok: bool, what: String) -> void:
		checks.append(what)
		if not ok:
			failures.append(what)

	await get_tree().process_frame
	check.call(world != null and world.graph.lanes.size() > 400, "street graph has lanes")
	check.call(PortMelbourneData.buildings().size() > 4000, "4000+ real building footprints")
	check.call(PortMelbourneData.addresses().size() > 2000, "address index populated")
	check.call(world.shops.size() == 5, "five auto shops placed")
	check.call(PortMelbourneData.parks().size() > 500, "600+ real open spaces baked")
	check.call(world.park_count > 400, "park surfaces built from real outlines")
	check.call(world.park_trees > 300, "park trees planted")
	check.call(world.shore_walls > 200, "shoreline walls keep the car out of the bay")
	var albert := false
	for park in PortMelbourneData.parks():
		if str(park["name"]) == "Albert Park":
			albert = true
			break
	check.call(albert, "Albert Park relation outline present")
	check.call(_labels != null and _labels.visible_count() > 0, "name labels above nearby places")
	check.call(hud != null and not hud._place_label.text.is_empty(), "building identification line")
	print("[SmokeTest] world stats: %s" % str(world.stats()))
	var bay := world.get_node_or_null("PORT_PHILLIP_BAY_PLACEHOLDER")
	if bay == null:
		for c in world.get_children():
			if c is MeshInstance3D and c.name == "PortPhillipBay":
				bay = c
	check.call(bay != null and (bay as MeshInstance3D).mesh != null, "bay water mesh built")
	check.call(vehicle != null and vehicle.is_inside_tree(), "player car spawned")

	# --- Lighting, haze and surface detail -----------------------------------
	var env_e: Environment = null
	if day != null and day.env != null:
		env_e = day.env.environment
	check.call(day != null and day.sun != null and day.sun.light_energy > 0.2, "sun lights the scene")
	check.call(day != null and day.fill != null and day.fill.light_energy > 0.0,
		"sky fill light lifts shaded walls")
	check.call(env_e != null and env_e.fog_mode == Environment.FOG_MODE_DEPTH
		and env_e.fog_depth_end > 800.0, "haze is distance fog, not a global wash")
	var brick_mat = world.materials.get("brick")
	check.call(brick_mat is StandardMaterial3D
		and (brick_mat as StandardMaterial3D).albedo_texture != null,
		"walls carry generated brick detail")
	var grass_mat = world.materials.get("grass")
	check.call(grass_mat is StandardMaterial3D
		and (grass_mat as StandardMaterial3D).albedo_texture != null,
		"grass and park surfaces carry ground detail")

	for i in 8:
		await get_tree().physics_frame
	check.call(vehicle.wheel_contact >= 2, "wheels on the ground")
	# Drive through the same path a player uses: GameInput feeds main._process.
	GameInput.touch_throttle = 1.0
	for i in 90:
		await get_tree().physics_frame
	var reached: float = vehicle.get_speed_kmh()
	print("[SmokeTest] speed after throttle: %.1f km/h at %s" % [reached, vehicle.global_position])
	check.call(reached > 12.0, "throttle produces speed")
	GameInput.touch_throttle = 0.0
	GameInput.touch_brake = 1.0
	for i in 45:
		await get_tree().physics_frame
	GameInput.touch_brake = 0.0

	# Steering: left input must lock the wheels left and actually turn left.
	var yaw0: float = vehicle.global_rotation.y
	GameInput.touch_throttle = 0.45
	GameInput.touch_steer = 1.0
	for i in 40:
		await get_tree().physics_frame
	check.call(vehicle.steer_input > 0.4, "left input steers the wheels left")
	var turned := wrapf(vehicle.global_rotation.y - yaw0, -PI, PI)
	print("[SmokeTest] steering yaw delta %.3f rad (steer %.2f speed %.1f)" % [
		turned, vehicle.steer_input, vehicle.get_speed_kmh()])
	check.call(turned > 0.02, "left steering turns the car left")
	GameInput.touch_throttle = 0.0
	GameInput.touch_steer = 0.0

	# Holding throttle while the map is open must not pin the car.
	vehicle.set_controls(0.0, 1.0, 0.0, false)
	GameInput.input_locked = true
	for i in 4:
		await get_tree().physics_frame
	check.call(vehicle.throttle_input < 0.05, "opening the map releases the throttle")
	GameInput.input_locked = false
	GameInput.reset_touch()

	var mode := vehicle.cycle_camera()
	check.call(mode >= 0 and not vehicle.camera_mode_name().is_empty(), "camera cycles")

	address_map.toggle()
	await get_tree().process_frame
	check.call(address_map.visible, "address map opens")
	var hits := PortMelbourneData.search("226 bay")
	check.call(not hits.is_empty(), "search finds Bay Street addresses")
	address_map._selected = hits[0]
	address_map._set_waypoint_from_selection()
	await get_tree().process_frame
	check.call(GameState.has_waypoint, "waypoint set from map")
	check.call(_route_mesh.get_child_count() > 0, "3D route line built")
	address_map.close()
	check.call(not address_map.visible, "address map closes")

	var shop: Dictionary = world.shops[0]
	_open_shop(shop)
	await get_tree().process_frame
	check.call(autoshop_ui.visible, "workshop UI opens")
	check.call(vehicle.freeze, "car frozen in the workshop")
	autoshop_ui._set_tab(1)
	autoshop_ui._tuning.paint_color = Color(0.8, 0.2, 0.1)
	autoshop_ui._apply_now()
	await get_tree().process_frame
	check.call(autoshop_ui._stats.text.length() > 10, "spec panel updates")
	autoshop_ui.close()
	await get_tree().process_frame
	check.call(not _shop_open and not vehicle.freeze, "workshop closes and car releases")

	# --- GPS destinations: 139 Cruikshank St and MSAC ----------------------
	var cruik_hit: Dictionary = {}
	for hit in PortMelbourneData.search("139 cruikshank", 8):
		if str(hit.get("house", "")) == "139" and str(hit.get("street", "")) == "Cruikshank Street":
			cruik_hit = hit
	check.call(not cruik_hit.is_empty(), "139 Cruikshank St is in the address index")
	if not cruik_hit.is_empty():
		var cp: Vector2 = cruik_hit["pos"]
		GameState.set_waypoint(Vector3(cp.x, 0.0, cp.y), "139 Cruikshank St")
		await get_tree().process_frame
		await get_tree().process_frame
		print("[SmokeTest] Cruikshank route %.0f m in %d points, instruction '%s'" % [
			world.graph.route_distance(_nav_path), _nav_path.size(), hud.nav_text.text])
		check.call(_nav_path.size() > 6, "route to 139 Cruikshank St")
		check.call(world.graph.route_distance(_nav_path) > 300.0, "Cruikshank route has real length")
		check.call(not hud.nav_text.text.is_empty(), "turn-by-turn instruction shown")
		check.call(hud.minimap.route.size() > 6, "minimap draws the GPS route")
		check.call(hud.minimap.has_next_turn, "minimap marks the next turn")

	var msac_hit: Dictionary = {}
	for lm in PortMelbourneData.landmarks():
		if str(lm["name"]) == "Melbourne Sports and Aquatic Centre":
			msac_hit = lm
			break
	check.call(not msac_hit.is_empty(), "MSAC landmark in the survey")
	if not msac_hit.is_empty():
		var mp: Vector2 = msac_hit["pos"]
		GameState.set_waypoint(Vector3(mp.x, 0.0, mp.y), "MSAC")
		await get_tree().process_frame
		await get_tree().process_frame
		var msac_len := world.graph.route_distance(_nav_path)
		print("[SmokeTest] MSAC route %.0f m in %d points, instruction '%s'" % [
			msac_len, _nav_path.size(), hud.nav_text.text])
		check.call(_nav_path.size() > 10, "route to MSAC exists")
		check.call(msac_len > 1200.0, "MSAC route leaves Port Melbourne")
	GameState.clear_waypoint()
	await get_tree().process_frame

	check.call(traffic != null and traffic.active_vehicle_count() > 30, "dense ambient traffic running")
	check.call(traffic.signals.size() > 0, "traffic signals placed")
	if not traffic.signals.is_empty():
		var light: TrafficLight = traffic.signals[0]
		var before := light.global_transform.basis
		light.knock_over(Vector3(1.0, 0.0, 0.0), 9000.0)
		for i in 40:
			await get_tree().physics_frame
		var moved := before.z.distance_to(light.global_transform.basis.z) > 0.05
		check.call(light.is_down or moved, "traffic light can be knocked over")
	check.call(hud != null and hud.minimap != null, "HUD + minimap built")

	# --- Street life and the small details ---------------------------------
	check.call(world.parked_cars > 200, "cars parked along the kerbs")
	check.call(world.cafe_tables > 20, "cafe tables and umbrellas on Bay Street")
	check.call(world.tram_poles > 40, "overhead wires carried on Bay Street poles")
	check.call(tram != null and tram.route_length > 500.0, "route 109 tram runs on Bay Street")
	var tram_before := 0.0
	if tram != null:
		tram_before = tram.progress()
	for i in 45:
		await get_tree().physics_frame
	check.call(tram != null and absf(tram.progress() - tram_before) > 0.4,
		"tram moves along the street")
	check.call(street_life != null and street_life.pedestrian_count() >= 30,
		"pedestrians on the footpaths")
	check.call(street_life != null and street_life.gull_count() >= 12,
		"seagulls over the suburb")

	print("[SmokeTest] %d checks, %d failures" % [checks.size(), failures.size()])
	for f in failures:
		push_error("[SmokeTest] FAILED: %s" % f)
	print("[SmokeTest] %s" % ("PASS" if failures.is_empty() else "FAIL"))
	get_tree().quit(0 if failures.is_empty() else 1)


func _on_world_progress(fraction: float, label: String) -> void:
	if loading != null:
		loading.set_progress(fraction, label)


func _on_speed_changed(kmh: float, _gear: int, _rpm: float) -> void:
	if hud != null:
		hud.on_speed(kmh)


func _on_impact(strength: float) -> void:
	if hud != null:
		hud.flash_impact(clampf(strength / 14.0, 0.0, 1.0))
	if vehicle != null and vehicle.camera_rig != null:
		vehicle.camera_rig.add_shake(clampf(strength / 10.0, 0.0, 1.0))


func _toggle_map() -> void:
	if _shop_open:
		return
	address_map.toggle()


func _cycle_camera() -> void:
	if _shop_open:
		return
	vehicle.cycle_camera()
	hud.show_toast("Camera: %s" % vehicle.camera_mode_name())


func _toggle_lights() -> void:
	if vehicle == null:
		return
	vehicle.toggle_headlights()
	hud.show_toast("Headlights %s" % ("on" if vehicle.headlights_on else "off"))


func _toggle_indicator(dir: int) -> void:
	if vehicle == null:
		return
	vehicle.set_indicator(0 if vehicle.indicator == dir else dir)


func _reset_car() -> void:
	if vehicle == null or _shop_open:
		return
	var here := vehicle.global_position
	var snapped := PortMelbourneData.nearest_street_point(Vector2(here.x, here.z))
	vehicle.respawn(Vector3(snapped.x, 0.4, snapped.y), vehicle.global_rotation.y)
	_shop_cooldown = 1.5
	hud.show_toast("Car reset to the nearest road")


func _on_waypoint_changed(position: Vector3, _label: String, has: bool) -> void:
	_nav_path = PackedVector3Array()
	_nav_timer = 0.0
	_nav_arrived = false
	if not has:
		for child in _route_mesh.get_children():
			child.queue_free()
		if hud != null:
			hud.clear_navigation()
		return
	_draw_route(vehicle.global_position, position)


## Turn-by-turn guidance: rebuilds the real street route every couple of
## seconds, finds the next corner on it and feeds the HUD/minimap, the way a
## dashboard GPS would.
func _update_navigation(delta: float) -> void:
	if vehicle == null or hud == null:
		return
	if not GameState.has_waypoint:
		if not _nav_path.is_empty():
			_nav_path = PackedVector3Array()
			hud.clear_navigation()
		_nav_arrived = false
		return
	_nav_timer -= delta
	if _nav_path.size() < 2 or _nav_timer <= 0.0:
		_nav_timer = 2.5
		var legs := world.graph.route_legs(vehicle.global_position, GameState.waypoint)
		_nav_path = legs["points"] as PackedVector3Array
		_nav_names = legs["names"] as PackedStringArray
		hud.set_route(_nav_path)
	if _nav_path.size() < 2:
		return

	var car := vehicle.global_position
	var best_i := 1
	var best_d := 1e20
	for i in range(1, _nav_path.size() - 1):
		var dx := _nav_path[i].x - car.x
		var dz := _nav_path[i].z - car.z
		var d := dx * dx + dz * dz
		if d < best_d:
			best_d = d
			best_i = i

	# Carry the last named street across unnamed service ways, so the guidance
	# talks about real streets instead of guesses.
	var seg_names := PackedStringArray()
	var running := ""
	for i in _nav_names.size():
		var n: String = _nav_names[i]
		if n.is_empty():
			seg_names.append(running)
		else:
			running = n
			seg_names.append(n)

	# Next corner: the first place the route moves onto a different named
	# street. A dogleg inside Bay Street is not a turn instruction.
	var turn_i := -1
	var turn_dir := 0
	var turn_street := ""
	for i in range(best_i, _nav_path.size() - 2):
		if i + 1 >= seg_names.size():
			break
		var n0: String = seg_names[i]
		var n1: String = seg_names[i + 1]
		if n1.is_empty() or n1 == n0:
			continue
		var a := _nav_path[i]
		var b := _nav_path[i + 1]
		var c := _nav_path[i + 2]
		var d0 := Vector2(b.x - a.x, b.z - a.z)
		var d1 := Vector2(c.x - b.x, c.z - b.z)
		if d0.length() < 3.0 or d1.length() < 3.0:
			continue
		if absf(d0.angle_to(d1)) < deg_to_rad(24.0):
			continue
		turn_i = i + 1
		turn_street = n1
		# In map space (x east, y south) a positive cross is a right turn.
		turn_dir = 1 if d0.cross(d1) > 0.0 else -1
		break

	var remaining := Vector2(GameState.waypoint.x - car.x, GameState.waypoint.z - car.z).length()
	var instruction := ""
	var shown_dist := remaining
	var turn_pos := Vector2.ZERO
	if turn_i >= 0:
		var cursor := Vector2(car.x, car.z)
		var acc := 0.0
		for i in range(best_i, turn_i + 1):
			var p := _nav_path[i]
			acc += cursor.distance_to(Vector2(p.x, p.z))
			cursor = Vector2(p.x, p.z)
		shown_dist = acc
		var street := turn_street if not turn_street.is_empty() else "the next street"
		var word := "right" if turn_dir > 0 else "left"
		instruction = "Turn %s onto %s" % [word, street]
		if shown_dist < 18.0:
			instruction = "Turn %s now onto %s" % [word, street]
		var tp := _nav_path[turn_i]
		turn_pos = Vector2(tp.x, tp.z)
	else:
		var street2 := ""
		if best_i < seg_names.size():
			street2 = seg_names[best_i]
		if street2.is_empty():
			street2 = PortMelbourneData.street_name_at(Vector2(car.x, car.z))
		if street2.is_empty() or street2 == "Port Melbourne":
			street2 = "the road"
		instruction = "Continue on %s" % street2

	if remaining < 25.0:
		instruction = "You have arrived at %s" % GameState.waypoint_label
		shown_dist = remaining
		turn_dir = 0
		turn_pos = Vector2(GameState.waypoint.x, GameState.waypoint.z)
		if not _nav_arrived:
			_nav_arrived = true
			GameState.toast.emit("Arrived: %s" % GameState.waypoint_label)
	hud.set_navigation(instruction, shown_dist, turn_dir, turn_pos)


func _draw_route(from: Vector3, to: Vector3) -> void:
	if world == null or world.graph == null:
		return
	var path := world.graph.route(from, to)
	if path.size() < 2:
		return
	var kit := MeshKit.new()
	var pts := PackedVector3Array()
	for i in range(1, path.size() - 1):
		pts.append(Vector3(path[i].x, 0.14, path[i].z))
	if pts.size() < 2:
		pts.append(Vector3(path[0].x, 0.14, path[0].z))
		pts.append(Vector3(path[path.size() - 1].x, 0.14, path[path.size() - 1].z))
	kit.add_ribbon("route", pts, 1.1, Color(0.25, 0.85, 1.0))
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.9, 1.0, 0.55)
	mat.emission_enabled = true
	mat.emission = Color(0.25, 0.8, 1.0)
	mat.emission_energy_multiplier = 1.4
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for child in _route_mesh.get_children():
		child.queue_free()
	var holder := Node3D.new()
	holder.name = "RouteHolder"
	_route_mesh.add_child(holder)
	kit.commit(holder, {"route": mat}, false, "Route")


func _on_tuning_changed(tuning: TuningConfig) -> void:
	if vehicle != null:
		vehicle.apply_tuning(tuning)


func _on_shop_trigger(body: Node3D, shop: Dictionary) -> void:
	if _shop_open or _shop_cooldown > 0.0 or body != vehicle:
		return
	if vehicle.get_speed_kmh() > 34.0:
		return
	_open_shop(shop)


func _open_shop(shop: Dictionary) -> void:
	_shop_open = true
	_active_shop = shop
	GameInput.input_locked = true
	GameInput.reset_touch()
	vehicle.freeze_car(true)
	var bay: Transform3D = shop.get("bay_transform", vehicle.global_transform)
	vehicle.global_transform = Transform3D(bay.basis, bay.origin + Vector3(0, 0.2, 0))
	hud.set_driving_ui_visible(false)
	autoshop_ui.open(shop)


func close_shop() -> void:
	if not _shop_open:
		return
	_shop_open = false
	var exit_xf: Transform3D = _active_shop.get("exit_transform", vehicle.global_transform)
	vehicle.global_transform = Transform3D(exit_xf.basis, exit_xf.origin + Vector3(0, 0.4, 0))
	vehicle.freeze_car(false)
	GameInput.input_locked = false
	_shop_cooldown = 2.0
	hud.set_driving_ui_visible(true)
	_active_shop = {}


func set_day_phase(phase_name: String) -> void:
	match phase_name:
		"afternoon":
			day.set_hours(14.0)
		"golden":
			day.set_hours(18.4)
		"night":
			day.set_hours(21.5)
		"day":
			day.set_hours(11.0)
	GameState.day_time = day.hours
	hud.show_toast("Time: %s" % phase_name.capitalize())


func teleport_to(pos: Vector3) -> void:
	if vehicle == null:
		return
	var snapped := PortMelbourneData.nearest_street_point(Vector2(pos.x, pos.z))
	vehicle.respawn(Vector3(snapped.x, 0.5, snapped.y), vehicle.global_rotation.y)
	hud.show_toast("Travelled to %d, %d" % [int(snapped.x), int(snapped.y)])
