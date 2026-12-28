extends Control

func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#151b23")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12
	row.offset_top = 40
	row.offset_bottom = -40
	add_child(row)
	var lefts := [19.0, 14.0, 9.0, 3.2, 1.4]
	for i in 5:
		var t: Control = load("res://scripts/ui/battle_turn_timer.gd").new()
		t.custom_minimum_size = Vector2(230, 60)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t.set("_t", 2.6 + float(i) * 0.8)
		t.set("_pulse", 1.2 + float(i) * 0.9)
		row.add_child(t)
		t.call("set_state", float(lefts[i]), 20.0, true)
		var l := UI.label("阶%d" % (i + 1), UI.FS_TINY, UI.TEXT_DIM)
		l.position = Vector2(12, 6)
		add_child(l)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png("/tmp/layout_v10/stages.png")
	get_tree().quit()
