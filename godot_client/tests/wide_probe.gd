extends Node

## 找出把页面撑出视口的控件：列出「右/下沿超出视口」的可见控件及其最小尺寸，
## 用来定位是哪一层的最小宽/高把整页顶出屏幕。
##
## 用法：
##   PROBE_KEY=account PROBE_SCENE=res://scenes/account.tscn \
##   PROBE_W=540 PROBE_H=960 godot --headless --path . tests/wide_probe.tscn

func _ready() -> void:
	var w := int(OS.get_environment("PROBE_W"))
	var h := int(OS.get_environment("PROBE_H"))
	var win := get_window()
	win.content_scale_size = Vector2i(w, h)
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	win.size = Vector2i(w, h)
	var key := OS.get_environment("PROBE_KEY")
	Router.current = key
	if key == "account":
		Api.token = ""
		Api.player_id = ""
		Api.player_name = ""
	var inst := (load(OS.get_environment("PROBE_SCENE")) as PackedScene).instantiate()
	add_child(inst)
	for i in 8:
		await get_tree().process_frame
	var vp := get_viewport().get_visible_rect().size
	print("[wide_probe] %s viewport=%s" % [key, str(Vector2i(vp))])
	_walk(inst, 0, vp)
	inst.queue_free()
	await get_tree().process_frame
	get_tree().quit(0)


func _walk(n: Node, depth: int, vp: Vector2) -> void:
	for c in n.get_children():
		if c is Control:
			var ctl := c as Control
			if ctl.is_visible_in_tree():
				var m := ctl.get_combined_minimum_size()
				var r := ctl.get_global_rect()
				var list_all := int(OS.get_environment("PROBE_MIN"))
				var hit := (r.end.x > vp.x + 1.0 or r.end.y > vp.y + 1.0) and m.x > 60.0
				if list_all > 0:
					hit = m.x >= float(list_all) or m.y >= float(OS.get_environment("PROBE_MIN_H"))
				if hit:
					var text := ""
					if ctl is Label or ctl is Button:
						text = ctl.text.substr(0, 24)
					print("%s%s min=%s rect=%s/%s %s" % ["  ".repeat(depth), ctl.get_class(),
							str(Vector2i(m)), str(Vector2i(r.position.round())),
							str(Vector2i(r.size.round())), text])
		_walk(c, depth + 1, vp)
