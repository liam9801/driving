class_name CarSpecs
extends RefCounted
## Factory data for the five customisable cars. Figures are realistic
## production numbers; the model builder reads the dimensions and the physics
## reads the drivetrain figures.

const ORDER: Array[String] = [
	"hatch_euro", "coupe_jdm", "sedan_aussie", "ute_twin_cab", "suv_lux",
]

const ALL: Dictionary = {
	"hatch_euro": {
		"name": "Euro Turbo Hot Hatch",
		"inspiration": "Golf R / i30 N class: 2.0 turbo four, all-wheel drive",
		"style": "hatch",
		"power_kw": 221.0, "torque_nm": 400.0, "mass_kg": 1475.0,
		"drive": "AWD", "gears": [3.55, 2.05, 1.39, 1.06, 0.86, 0.71],
		"final_drive": 3.9, "redline": 6800.0, "idle": 850.0,
		"top_speed_kmh": 250.0, "zero_to_100": 4.6,
		"length": 4.29, "width": 1.79, "height": 1.47, "wheelbase": 2.63,
		"track_front": 1.55, "track_rear": 1.52,
		"wheel_radius": 0.335, "tire_width": 235.0, "front_weight": 0.59,
		"cabin_start": -0.35, "cabin_end": 1.05, "hood_height": 0.98,
		"sill_height": 0.4, "roof_height": 1.44, "wheel_arch": 0.44,
		"has_bed": false, "body_color_hint": Color(0.05, 0.2, 0.62),
	},
	"coupe_jdm": {
		"name": "JDM Twin-Turbo Coupe",
		"inspiration": "A80/A90 Supra class: 3.0 twin-turbo straight six, rear drive",
		"style": "coupe",
		"power_kw": 285.0, "torque_nm": 500.0, "mass_kg": 1520.0,
		"drive": "RWD", "gears": [4.71, 3.14, 2.11, 1.67, 1.29, 1.0, 0.84, 0.67],
		"final_drive": 3.46, "redline": 7000.0, "idle": 800.0,
		"top_speed_kmh": 250.0, "zero_to_100": 4.3,
		"length": 4.38, "width": 1.87, "height": 1.29, "wheelbase": 2.47,
		"track_front": 1.6, "track_rear": 1.59,
		"wheel_radius": 0.34, "tire_width": 255.0, "front_weight": 0.53,
		"cabin_start": -0.55, "cabin_end": 0.75, "hood_height": 0.9,
		"sill_height": 0.35, "roof_height": 1.26, "wheel_arch": 0.46,
		"has_bed": false, "body_color_hint": Color(0.62, 0.06, 0.07),
	},
	"sedan_aussie": {
		"name": "Aussie V8 Performance Sedan",
		"inspiration": "VF Commodore SS / FGX XR8 class: 6.2 V8, rear drive",
		"style": "sedan",
		"power_kw": 304.0, "torque_nm": 570.0, "mass_kg": 1795.0,
		"drive": "RWD", "gears": [4.03, 2.36, 1.53, 1.15, 0.85, 0.67],
		"final_drive": 3.27, "redline": 6600.0, "idle": 650.0,
		"top_speed_kmh": 250.0, "zero_to_100": 4.9,
		"length": 4.96, "width": 1.9, "height": 1.47, "wheelbase": 2.92,
		"track_front": 1.59, "track_rear": 1.6,
		"wheel_radius": 0.34, "tire_width": 245.0, "front_weight": 0.53,
		"cabin_start": -0.6, "cabin_end": 1.2, "hood_height": 1.0,
		"sill_height": 0.4, "roof_height": 1.44, "wheel_arch": 0.44,
		"has_bed": false, "body_color_hint": Color(0.14, 0.15, 0.16),
	},
	"ute_twin_cab": {
		"name": "Twin-Cab 4x4 Ute",
		"inspiration": "Ranger / HiLux class: 2.0 twin-turbo diesel, selectable 4WD",
		"style": "ute",
		"power_kw": 154.0, "torque_nm": 500.0, "mass_kg": 2130.0,
		"drive": "4WD", "gears": [4.7, 3.13, 2.1, 1.67, 1.29, 1.0, 0.84, 0.67, 0.58, 0.5],
		"final_drive": 3.58, "redline": 5000.0, "idle": 700.0,
		"top_speed_kmh": 180.0, "zero_to_100": 9.0,
		"length": 5.33, "width": 1.86, "height": 1.81, "wheelbase": 3.09,
		"track_front": 1.57, "track_rear": 1.57,
		"wheel_radius": 0.385, "tire_width": 265.0, "front_weight": 0.57,
		"cabin_start": -0.55, "cabin_end": 1.35, "hood_height": 1.16,
		"sill_height": 0.55, "roof_height": 1.79, "wheel_arch": 0.52,
		"has_bed": true, "body_color_hint": Color(0.9, 0.91, 0.9),
	},
	"suv_lux": {
		"name": "Luxury Sports SUV",
		"inspiration": "Cayenne / X5 M class: 3.0 turbo V6, all-wheel drive",
		"style": "suv",
		"power_kw": 250.0, "torque_nm": 450.0, "mass_kg": 2050.0,
		"drive": "AWD", "gears": [5.25, 3.36, 2.17, 1.72, 1.32, 1.0, 0.82, 0.64],
		"final_drive": 3.7, "redline": 6600.0, "idle": 700.0,
		"top_speed_kmh": 245.0, "zero_to_100": 6.0,
		"length": 4.92, "width": 1.98, "height": 1.68, "wheelbase": 2.9,
		"track_front": 1.66, "track_rear": 1.67,
		"wheel_radius": 0.365, "tire_width": 275.0, "front_weight": 0.54,
		"cabin_start": -0.6, "cabin_end": 1.25, "hood_height": 1.1,
		"sill_height": 0.5, "roof_height": 1.66, "wheel_arch": 0.5,
		"has_bed": false, "body_color_hint": Color(0.3, 0.32, 0.34),
	},
}


static func get_spec(id: String) -> Dictionary:
	if ALL.has(id):
		return ALL[id]
	return ALL["hatch_euro"]


static func display_name(id: String) -> String:
	return str(get_spec(id).get("name", id))


static func spec_for_index(index: int) -> Dictionary:
	return get_spec(ORDER[clampi(index, 0, ORDER.size() - 1)])


static func drivetrain_mask(drive: String) -> Array[bool]:
	## Returns [front_driven, rear_driven]
	match drive:
		"FWD":
			return [true, false]
		"RWD":
			return [false, true]
		"4WD", "AWD":
			return [true, true]
		_:
			return [true, true]
