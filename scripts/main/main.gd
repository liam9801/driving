extends Node3D
## Entry point: builds Port Melbourne, spawns the car, traffic and UI, then owns
## the top-level game loop (driving input, GPS waypoint, auto shops, day cycle).

const WAYPOINT_COLOR := Color(0.2, 0.85, 1.0)

var world: WorldBuilder
var vehicle: VehicleController
var traffic: TrafficManager
var day: DayCycle
var hud: GameHUD
var address_map: AddressMapUI
var autoshop_ui: AutoShopUI
var touch_controls: TouchControls
var loading: LoadingOverlay

var _waypoint_node: Node3D
var _waypoint_label: Label3D
var _route_mesh: MeshInstance3D
var _shop_open: bool = false
var _active_shop: Dictionary = {}
var _top_speed: float = 0.0
var _elapsed: float = 0.0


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
	_build_ui()
	_build_waypoint_visuals()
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
	traffic.setup(world.graph, 26)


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
	var cone := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = 0.55
	mesh.height = 1.5
	mesh.radial_segments = 4
	cone.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = WAYPOINT_COLOR
	mat.emission_enabled = true
	mat.emission = WAYPOINT_COLOR
	mat.emission_energy_multiplier = 2.2
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cone.material_override = mat
	cone.rotation_degrees = Vector3(-90, 0, 0)
	_waypoint_node.add_child(cone)
	_waypoint_label = Label3D.new()
	_waypoint_label.font_size = 72
	_waypoint_label.pixel_size = 0.006
	_waypoint_label.modulate = Color(0.85, 0.98, 1)
	_waypoint_label.outline_size = 14
	_waypoint_label.outline_modulate = Color(0.02, 0.05, 0.08)
	_waypoint_label.position = Vector3(0, 1.3, 0)
	_waypoint_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_waypoint_node.add_child(_waypoint_label)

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
	if vehicle == null:
		return
	if not _shop_open and not GameInput.input_locked:
		vehicle.set_controls(GameInput.steer, GameInput.throttle, GameInput.brake, GameInput.handbrake)
	elif _shop_open:
		vehicle.set_controls(0.0, 0.0, 1.0, true)

	if GameState.has_waypoint and _waypoint_node != null:
		var car_pos := vehicle.global_position
		var target := GameState.waypoint
		_waypoint_node.global_position = car_pos + Vector3(0, 3.4, 0)
		var dir := target - car_pos
		dir.y = 0.0
		if dir.length_squared() > 0.01:
			_waypoint_node.rotation.y = atan2(-dir.x, -dir.z)
		var dist := Vector2(target.x, target.z).distance_to(Vector2(car_pos.x, car_pos.z))
		_waypoint_label.text = "%s\n%d m" % [GameState.waypoint_label, int(dist)]
		_waypoint_node.visible = true
	elif _waypoint_node != null:
		_waypoint_node.visible = false

	_top_speed = maxf(_top_speed, vehicle.get_speed_kmh())
	GameState.best_top_speed = maxf(GameState.best_top_speed, _top_speed)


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
	print("[SmokeTest] world stats: %s" % str(world.stats()))
	var bay := world.get_node_or_null("PORT_PHILLIP_BAY_PLACEHOLDER")
	if bay == null:
		for c in world.get_children():
			if c is MeshInstance3D and c.name == "PortPhillipBay":
				bay = c
	check.call(bay != null and (bay as MeshInstance3D).mesh != null, "bay water mesh built")
	check.call(vehicle != null and vehicle.is_inside_tree(), "player car spawned")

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

	check.call(traffic != null and traffic.active_vehicle_count() > 0, "ambient traffic running")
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
	hud.show_toast("Car reset to the nearest road")


func _on_waypoint_changed(position: Vector3, _label: String, has: bool) -> void:
	if not has:
		for child in _route_mesh.get_children():
			child.queue_free()
		return
	_draw_route(vehicle.global_position, position)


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
	if _shop_open or body != vehicle:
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
