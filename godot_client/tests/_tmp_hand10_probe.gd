extends Node
## 一次性探针：满手 10 张 + 双方有随从 + 满法力，检查新布局的极限情况。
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
	var eng = inst.get("engine")
	var me = eng.state.player("p1")
	me.mana = 10
	me.max_mana = 10
	for i in 4:
		var played := false
		for c in me.hand:
			if c.is_minion() and eng.can_play("p1", c):
				played = eng.play_card("p1", c.uid)
				break
		if not played:
			break
	while me.hand.size() < 10:
		me.draw_one()
	inst.call("_refresh_all")
	inst.call("_layout_rows")
	await get_tree().process_frame
	inst.call("_layout_rows")
	await get_tree().create_timer(0.3).timeout
	RenderingServer.force_draw(true)
	await get_tree().process_frame
	var img0 := get_viewport().get_texture().get_image()
	if img0 != null:
		img0.save_png("/tmp/layout_v12/hand_unsel.png")
	# 等随从入场 tween（0.18s scale / 0.12s 淡入）跑完，否则截到半透明的幽灵牌
	# 模拟「选中手牌中第 5 张」：金边高亮 + 整张上浮 10% 牌高
	var fan = inst.get("_hand_row")
	if fan != null:
		var views := []
		for ch in fan.get_children():
			if ch is CardView and ch.visible:
				views.append(ch)
		if views.size() >= 5:
			var pick = views[4]
			pick.selected = true
			fan.call("set_lifted", pick)
	await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	RenderingServer.force_draw(true)
	await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("/tmp/layout_v12/hand_sel.png")
		print("[probe] saved 10hand")
	get_tree().quit()
