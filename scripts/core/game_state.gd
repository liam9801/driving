extends Node
## Autoload: the player's car, its tuning, the GPS waypoint and the save slot.

signal tuning_changed(tuning: TuningConfig)
signal waypoint_changed(position: Vector3, label: String, has_waypoint: bool)
signal car_changed(spec_id: String)
signal toast(text: String)

const SAVE_PATH := "user://port_melbourne_save.cfg"

var tuning: TuningConfig
var spec_id: String = "hatch_euro"
var waypoint: Vector3 = Vector3.ZERO
var waypoint_label: String = ""
var has_waypoint: bool = false
## Mid-afternoon: high sun, blue sky. The day cycle advances from here.
var day_time: float = 15.5
var player_name: String = "Driver"
var best_top_speed: float = 0.0


func _ready() -> void:
	tuning = TuningConfig.new()
	load_game()


func set_spec(id: String) -> void:
	spec_id = id
	tuning.car_id = id
	car_changed.emit(id)
	save_game()


func apply_tuning(t: TuningConfig) -> void:
	tuning = t
	tuning.changed.emit()
	tuning_changed.emit(tuning)
	save_game()


func set_waypoint(position: Vector3, label: String) -> void:
	waypoint = position
	waypoint_label = label
	has_waypoint = true
	waypoint_changed.emit(waypoint, label, true)
	toast.emit("Waypoint set: %s" % label)


func clear_waypoint() -> void:
	has_waypoint = false
	waypoint_label = ""
	waypoint_changed.emit(Vector3.ZERO, "", false)


func save_game() -> void:
	var cfg := ConfigFile.new()
	for key in tuning.to_dict().keys():
		cfg.set_value("tuning", key, tuning.to_dict()[key])
	cfg.set_value("player", "spec_id", spec_id)
	cfg.set_value("player", "day_time", day_time)
	cfg.set_value("player", "best_top_speed", best_top_speed)
	cfg.save(SAVE_PATH)


func load_game() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	var data: Dictionary = {}
	for key in cfg.get_section_keys("tuning"):
		data[key] = cfg.get_value("tuning", key)
	if not data.is_empty():
		tuning.from_dict(data)
	spec_id = str(cfg.get_value("player", "spec_id", spec_id))
	day_time = float(cfg.get_value("player", "day_time", day_time))
	best_top_speed = float(cfg.get_value("player", "best_top_speed", 0.0))
