extends SceneTree
## Bakes the address-map texture and writes it to data/map_preview.png so the
## survey can be eyeballed without a GPU.
##
##   godot --headless --path . --script res://tools/dump_map.gd


func _initialize() -> void:
	PortMelbourneData.ensure_loaded()
	MapBake.bake()
	var img: Image = MapBake.last_image
	if img == null:
		push_error("map bake produced no image")
		quit(1)
		return
	var path := ProjectSettings.globalize_path("res://data/map_preview.png")
	var err := img.save_png(path)
	print("[MapDump] %dx%d -> %s (%s)" % [img.get_width(), img.get_height(), path, error_string(err)])
	quit(0 if err == OK else 1)
