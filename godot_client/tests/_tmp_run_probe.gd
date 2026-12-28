extends Node
## 临时探针：打印冒险页（征途视图 / 英雄选择）里所有可点控件的逻辑矩形，
## 真机上 adb tap 需要精确坐标，靠眼睛估会点空。

func _ready() -> void:
	get_tree().current_scene = null
	get_window().size = Vector2i(1600, 720)
	await get_tree().process_frame
	Router.current = "adventure"
	var inst = (load("res://scenes/adventure.tscn") as PackedScene).instantiate()
	add_child(inst)
	await get_tree().create_timer(0.6).timeout
	var which := OS.get_environment("PROBE_WHAT")
	if which == "pick":
		inst._pick_hero_for_run()
	else:
		if Meta.saved_run() == null:
			var svc := RogueliteService.new()
			Meta.save_run(svc.start_run("H_B001", "chapter_1", 0))
			inst._run = Meta.saved_run()
			inst._refresh()
	await get_tree().create_timer(0.5).timeout
	for c in _walk(inst):
		if c is Button:
			print("PROBE btn '", c.text, "' rect=", c.get_global_rect())
		elif c is LevelCard:
			print("PROBE card id=", c.id, " state=", c.state, " rect=", c.get_global_rect())
	if OS.get_environment("PROBE_DUMP") == "1":
		var run = Meta.saved_run()
		if run != null:
			for i in run.layers.size():
				var names: Array = []
				for n in run.layers[i]:
					names.append("%s/%s" % [n.get("id", ""), n.get("type", "")])
				print("PROBE layer", i, " -> ", names, " parents=",
						run.layers[i][0].get("parents", []))
	get_tree().quit(0)


func _walk(n: Node) -> Array:
	var out: Array = [n]
	for c in n.get_children():
		out.append_array(_walk(c))
	return out