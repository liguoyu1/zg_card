extends Node

## 结算页视觉探针（纯 UI，不写存档/账本）：分别渲染胜利/失败画面并截帧。
## 用法：godot --path . --resolution 1280x720 --position -20000,-20000 tests/result_view_probe.tscn
## 输出 /tmp/result_victory_<w>.png / /tmp/result_defeat_<w>.png

var _screen: Node = null

func _ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	Router.current = "battle"
	Router.payload = {"online": false, "no_mulligan": true}
	_screen = (load("res://scenes/battle.tscn") as PackedScene).instantiate()
	add_child(_screen)
	await get_tree().create_timer(1.5).timeout
	var vp := get_viewport().get_visible_rect().size
	var tag := "%dx%d" % [int(vp.x), int(vp.y)]
	var me = _screen.get("engine").state.player(str(_screen.get("_my_pid")))
	var hero_id := str(me.hero.id) if me != null and me.hero != null else "H_B001"
	# 找一张有立绘的稀有随从当奖励卡
	var card_base := ""
	for c in Database.all_cards():
		if c.is_minion() and c.rarity == Enums.RARE:
			card_base = c.base_id
			break
	print("[result_probe] viewport=", tag, " hero=", hero_id, " card=", card_base)

	var win_lines: Array[String] = ["+ 新卡牌入收藏", "对战奖励已计入"]
	_screen.call("_build_result_view", true, false, win_lines, card_base, 121, 12, hero_id)
	await get_tree().create_timer(1.3).timeout
	await _shot("victory_%s" % tag)
	_free_result()

	var lose_lines: Array[String] = ["失败保底：+20 金币（待入账）", "下一局再战"]
	_screen.call("_build_result_view", false, false, lose_lines, "", 0, -9, hero_id)
	await get_tree().create_timer(1.1).timeout
	await _shot("defeat_%s" % tag)
	_free_result()
	get_tree().quit(0)


func _free_result() -> void:
	for c in _screen.get_children():
		if c is Control and (c as Control).z_index == 60:
			c.queue_free()
	await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("/tmp/result_%s.png" % name)
		print("[result_probe] shot ", name)
