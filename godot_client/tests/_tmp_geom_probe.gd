extends Node
## 一次性几何探针：打印战斗页关键节点的全局矩形，用来定位「英雄块不贴左下角」的原因。
func _ready() -> void:
	get_window().size = Vector2i(1600, 720)
	var inst: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(inst)
	await get_tree().create_timer(0.9).timeout
	inst.set("_pending_fill", true)
	inst.call("_probe_prepare")
	var prep = inst.get("_prep_layer")
	if prep != null and is_instance_valid(prep):
		prep.queue_free()
	inst.call("_refresh_all")
	inst.call("_layout_rows")
	await get_tree().process_frame
	inst.call("_layout_rows")
	await get_tree().create_timer(0.3).timeout
	var names := ["_opp_zone", "_my_zone", "_hand_scroll", "_hand_row", "_end_btn", "_countdown_label", "_fuse_bar"]
	for n in names:
		var c = inst.get(n)
		if c != null and is_instance_valid(c):
			var r: Rect2 = (c as Control).get_global_rect()
			print("[geo] %s  pos=(%.0f,%.0f) size=(%.0f,%.0f)" % [n, r.position.x, r.position.y, r.size.x, r.size.y])
	# 右下角英雄块：它在 _bottom_row 里
	var root := (inst.get("_opp_zone") as Control).get_parent() as VBoxContainer
	for c in root.get_children():
		var r2: Rect2 = (c as Control).get_global_rect()
		print("[row] %s  pos=(%.0f,%.0f) size=(%.0f,%.0f)" % [c.get_class() if c.name == "" else c.name, r2.position.x, r2.position.y, r2.size.x, r2.size.y])
	get_tree().quit()
