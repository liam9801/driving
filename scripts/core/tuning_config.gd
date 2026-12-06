class_name TuningConfig
extends RefCounted
## Every choice a player can make in an auto shop, plus the performance model
## that turns taste into numbers (power, grip, ride height, top speed).

signal changed

const PAINT_GLOSS := 0
const PAINT_METALLIC := 1
const PAINT_PEARL := 2
const PAINT_SATIN := 3
const PAINT_MATTE := 4

const PAINT_TYPES: Array[String] = ["Gloss", "Metallic", "Pearl", "Satin", "Matte"]

const COMPOUND_STREET := 0
const COMPOUND_SPORT := 1
const COMPOUND_SEMI := 2
const COMPOUND_DRIFT := 3
const COMPOUNDS: Array[String] = ["Street", "Sport", "Semi-slick", "Drift"]

const WHEELS: Array[String] = [
	"5-spoke sport", "10-spoke mesh", "Twin 5-spoke", "Deep dish", "Split 6-spoke",
	"Beadlock off-road",
]
const EXHAUSTS: Array[String] = ["Stock single", "Dual tip", "Quad tip", "Side exit"]
const SPLITTERS: Array[String] = ["Stock", "Street lip", "Carbon track"]
const SKIRTS: Array[String] = ["Stock", "Sport skirts", "Carbon blades"]
const WINGS: Array[String] = ["Stock lip", "Ducktail", "GT wing", "Swans-neck race"]
const HOODS: Array[String] = ["Stock", "Power bulge", "Vented carbon"]
const STAGES: Array[String] = ["Stock", "Stage 1", "Stage 2", "Stage 3"]

## Preset swatches — manufacturer-style colours seen around Port Melbourne.
const SWATCHES: Array[Dictionary] = [
	{"n": "Racing Blue", "c": Color(0.05, 0.2, 0.62)},
	{"n": "Lapiz Blue", "c": Color(0.11, 0.3, 0.66)},
	{"n": "Resale Red", "c": Color(0.62, 0.06, 0.07)},
	{"n": "Lunar Silver", "c": Color(0.62, 0.65, 0.68)},
	{"n": "Storm Grey", "c": Color(0.3, 0.32, 0.34)},
	{"n": "Graphite", "c": Color(0.14, 0.15, 0.16)},
	{"n": "Pearl White", "c": Color(0.9, 0.91, 0.9)},
	{"n": "Sandstorm", "c": Color(0.66, 0.58, 0.43)},
	{"n": "Bayside Teal", "c": Color(0.05, 0.35, 0.35)},
	{"n": "Solar Orange", "c": Color(0.85, 0.32, 0.04)},
	{"n": "Highland Green", "c": Color(0.09, 0.26, 0.18)},
	{"n": "Midnight Purple", "c": Color(0.17, 0.1, 0.32)},
]

var car_id: String = "hatch_euro"
var paint_type: int = PAINT_METALLIC
var paint_color: Color = Color(0.05, 0.2, 0.62)
var roof_two_tone: bool = false
var roof_color: Color = Color(0.05, 0.055, 0.06)
var wheel_style: int = 0
var rim_diameter_in: float = 19.0
var tire_width_mm: float = 245.0
var camber_deg: float = -1.2
var caliper_color: Color = Color(0.82, 0.1, 0.08)
var ride_height: float = 0.0
var spring_rate: float = 1.0
var damping: float = 1.0
var front_splitter: int = 0
var side_skirts: int = 0
var rear_wing: int = 0
var hood_style: int = 0
var widebody: bool = false
var exhaust: int = 1
var engine_stage: int = 0
var boost_psi: float = 0.0
var final_drive: float = 1.0
var tire_compound: int = COMPOUND_SPORT
var plate_text: String = "PM-3207"


func duplicate_config() -> TuningConfig:
	var t := TuningConfig.new()
	t.copy_from(self)
	return t


func copy_from(other: TuningConfig) -> void:
	car_id = other.car_id
	paint_type = other.paint_type
	paint_color = other.paint_color
	roof_two_tone = other.roof_two_tone
	roof_color = other.roof_color
	wheel_style = other.wheel_style
	rim_diameter_in = other.rim_diameter_in
	tire_width_mm = other.tire_width_mm
	camber_deg = other.camber_deg
	caliper_color = other.caliper_color
	ride_height = other.ride_height
	spring_rate = other.spring_rate
	damping = other.damping
	front_splitter = other.front_splitter
	side_skirts = other.side_skirts
	rear_wing = other.rear_wing
	hood_style = other.hood_style
	widebody = other.widebody
	exhaust = other.exhaust
	engine_stage = other.engine_stage
	boost_psi = other.boost_psi
	final_drive = other.final_drive
	tire_compound = other.tire_compound
	plate_text = other.plate_text
	changed.emit()


# ---------------------------------------------------------------- performance

## Multiplier applied to the engine's factory kilowatts.
func power_multiplier() -> float:
	return 1.0 + float(engine_stage) * 0.17 + boost_psi * 0.0125


func torque_multiplier() -> float:
	return 1.0 + float(engine_stage) * 0.19 + boost_psi * 0.016


## Grip coefficient multiplier for tyres plus aero downforce from body parts.
func grip_scale() -> float:
	var base: float = [0.9, 1.0, 1.12, 0.82][clampi(tire_compound, 0, 3)]
	var width_bonus: float = clampf((tire_width_mm - 205.0) / 900.0, -0.03, 0.09)
	var aero: float = 0.0
	aero += float(rear_wing) * 0.012
	aero += float(front_splitter) * 0.006
	if widebody:
		aero += 0.02
	var rim_penalty: float = clampf((rim_diameter_in - 19.0) * 0.004, -0.01, 0.012)
	return base + width_bonus + aero - rim_penalty


## How easily the rear steps out (drift character).
func drift_bias() -> float:
	if tire_compound == COMPOUND_DRIFT:
		return 0.72
	return clampf(0.42 + float(engine_stage) * 0.05 + boost_psi * 0.006
		- float(rear_wing) * 0.02, 0.2, 0.95)


func top_speed_scale() -> float:
	return 1.0 + float(rear_wing) * -0.006 + float(front_splitter) * -0.002 \
		+ float(engine_stage) * 0.045 + boost_psi * 0.0035


## Coilover drop in metres (positive = lower).
func ride_offset_m() -> float:
	return clampf(ride_height, 0.0, 0.12)


func spring_multiplier() -> float:
	return clampf(spring_rate * (1.0 + float(engine_stage) * 0.03), 0.6, 2.2)


func damping_multiplier() -> float:
	return clampf(damping, 0.5, 2.0)


func wheel_radius_m() -> float:
	return rim_diameter_in * 0.0254 * 0.5 + 0.085


func summary_lines() -> PackedStringArray:
	var out := PackedStringArray()
	out.append("Paint: %s %s" % [PAINT_TYPES[clampi(paint_type, 0, 4)],
		paint_color.to_html(false)])
	out.append("Wheels: %s %.0f\" · %.0f mm · camber %.1f°" % [
		WHEELS[clampi(wheel_style, 0, WHEELS.size() - 1)], rim_diameter_in,
		tire_width_mm, camber_deg])
	out.append("Tyres: %s compound · grip ×%.2f" % [
		COMPOUNDS[clampi(tire_compound, 0, 3)], grip_scale()])
	out.append("Suspension: %s %.0f mm · springs ×%.2f" % [
		"lowered" if ride_height > 0.005 else "stock", ride_height * 1000.0,
		spring_multiplier()])
	out.append("Body: %s / %s / %s%s" % [
		SPLITTERS[clampi(front_splitter, 0, 2)], SKIRTS[clampi(side_skirts, 0, 2)],
		WINGS[clampi(rear_wing, 0, 3)], " · widebody" if widebody else ""])
	out.append("Engine: %s · %.0f psi · power ×%.2f" % [
		STAGES[clampi(engine_stage, 0, 3)], boost_psi, power_multiplier()])
	return out


func to_dict() -> Dictionary:
	return {
		"car_id": car_id, "paint_type": paint_type, "paint_color": paint_color,
		"roof_two_tone": roof_two_tone, "roof_color": roof_color,
		"wheel_style": wheel_style, "rim_diameter_in": rim_diameter_in,
		"tire_width_mm": tire_width_mm, "camber_deg": camber_deg,
		"caliper_color": caliper_color, "ride_height": ride_height,
		"spring_rate": spring_rate, "damping": damping,
		"front_splitter": front_splitter, "side_skirts": side_skirts,
		"rear_wing": rear_wing, "hood_style": hood_style, "widebody": widebody,
		"exhaust": exhaust, "engine_stage": engine_stage, "boost_psi": boost_psi,
		"final_drive": final_drive, "tire_compound": tire_compound,
		"plate_text": plate_text,
	}


func from_dict(d: Dictionary) -> void:
	car_id = str(d.get("car_id", car_id))
	paint_type = int(d.get("paint_type", paint_type))
	paint_color = d.get("paint_color", paint_color)
	roof_two_tone = bool(d.get("roof_two_tone", roof_two_tone))
	roof_color = d.get("roof_color", roof_color)
	wheel_style = int(d.get("wheel_style", wheel_style))
	rim_diameter_in = float(d.get("rim_diameter_in", rim_diameter_in))
	tire_width_mm = float(d.get("tire_width_mm", tire_width_mm))
	camber_deg = float(d.get("camber_deg", camber_deg))
	caliper_color = d.get("caliper_color", caliper_color)
	ride_height = float(d.get("ride_height", ride_height))
	spring_rate = float(d.get("spring_rate", spring_rate))
	damping = float(d.get("damping", damping))
	front_splitter = int(d.get("front_splitter", front_splitter))
	side_skirts = int(d.get("side_skirts", side_skirts))
	rear_wing = int(d.get("rear_wing", rear_wing))
	hood_style = int(d.get("hood_style", hood_style))
	widebody = bool(d.get("widebody", widebody))
	exhaust = int(d.get("exhaust", exhaust))
	engine_stage = int(d.get("engine_stage", engine_stage))
	boost_psi = float(d.get("boost_psi", boost_psi))
	final_drive = float(d.get("final_drive", final_drive))
	tire_compound = int(d.get("tire_compound", tire_compound))
	plate_text = str(d.get("plate_text", plate_text))
	changed.emit()
