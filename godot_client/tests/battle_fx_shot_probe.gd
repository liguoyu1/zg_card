extends Node

## 战斗表现层定点探针（离线离屏）：直接触发事件并截帧，验证
## 英雄技能 / 武器攻击 / 法术出牌 的视觉特效确实落在画面上。
## 用法：
##   DSH_START_SCREEN="" godot --path . --resolution 1280x720 --position -20000,-20000 \
##       tests/battle_fx_probe.tscn
## 输出 /tmp/battle_fx_*.png

var _screen: Node = null

func _ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	Router.current = "battle"
	Router.payload = {"online": false, "no_mulligan": true}
	var packed := load("res://scenes/battle.tscn") as PackedScene
	_screen = packed.instantiate()
	add_child(_screen)
	# 等准备层结束、手牌就位
	await get_tree().create_timer(1.6).timeout
	var fx: Control = _screen.get("_fx_layer")
	print("[fxprobe] fx_layer ok=", fx != null, " size=", fx.size if fx != null else Vector2.ZERO)
	var my_pid := str(_screen.get("_my_pid"))
	_screen.call("_refresh_all")

	# 1) 英雄技能：触发事件 → 等 0.08 / 0.30 秒各截一帧
	var before := fx.get_child_count()
	_screen.call("_handle_event", {"type": "hero_power", "player": my_pid, "name": "围魏救赵"})
	await get_tree().process_frame
	await get_tree().create_timer(0.08).timeout
	await _shot("power_080")
	await get_tree().create_timer(0.22).timeout
	await _shot("power_300")
	print("[fxprobe] hero_power fx added=", fx.get_child_count() - before)
	await get_tree().create_timer(1.0).timeout

	# 2) 武器攻击英雄
	before = fx.get_child_count()
	_screen.call("_handle_event", {"type": "attack", "player": my_pid, "attacker": "weapon", "target": "hero"})
	await get_tree().process_frame
	await get_tree().create_timer(0.06).timeout
	await _shot("weapon_060")
	await get_tree().create_timer(0.08).timeout
	await _shot("weapon_140")
	print("[fxprobe] weapon fx added=", fx.get_child_count() - before)
	await get_tree().create_timer(1.0).timeout

	# 3) 阴阳家法术：直接走 _play_card_fx（取一张真实的阴阳家法术做模板）
	var yy := ""
	for c in Database.all_cards():
		if c.owner == "yinyangjia" and c.is_spell():
			yy = c.base_id
			break
	print("[fxprobe] yinyang spell=", yy)
	if yy != "":
		_screen.call("_play_card_fx", {"player": my_pid, "uid": "", "card": yy})
		await get_tree().create_timer(0.20).timeout
		await _shot("yin_200")
		await get_tree().create_timer(0.22).timeout
		await _shot("yin_420")
		await get_tree().create_timer(0.28).timeout
		await _shot("yin_700")
	# 4) 普通学派法术对比
	var other := ""
	for c in Database.all_cards():
		if c.owner != "yinyangjia" and c.is_spell():
			other = c.base_id
			break
	if other != "":
		await get_tree().create_timer(0.6).timeout
		_screen.call("_play_card_fx", {"player": my_pid, "uid": "", "card": other})
		await get_tree().create_timer(0.30).timeout
		await _shot("spell_other_300")
	get_tree().quit(0)


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("/tmp/battle_fx_%s.png" % name)
		print("[fxprobe] shot ", name, " ", img.get_size())
