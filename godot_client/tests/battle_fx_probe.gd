## 对局表现探针：无头跑一段真实对局，逼 AI 出手，检查特效/音效链路不报错。
##
##   godot --headless --path . tests/battle_fx_probe.tscn
##
## 关注点：_attack_lunge / _impact / _hit_flash / _death_burst / _turn_banner
## 全部是 tween 驱动的，一旦作用到已被 _refresh_all 释放的节点就会刷错，
## 这个探针就是用来抓那类错误的。
extends Node

const ROUNDS := 5


func _ready() -> void:
	get_tree().current_scene = null
	Router.payload = {"no_mulligan": true, "mode": "normal"}
	var scene: PackedScene = load(AppConfig.SCENE_BATTLE)
	var battle: Node = scene.instantiate()
	add_child(battle)
	await _wait(2.5)
	print("[fx] 开局完成 turn=%d my_turn=%s" % [_turn(battle), _my_turn(battle)])

	for i in ROUNDS:
		if _ended(battle):
			break
		var btn := _find_button(battle, "结束回合")
		if btn == null:
			print("[fx] 没找到结束回合按钮")
			break
		if btn.disabled:
			await _wait(1.0)
			continue
		btn.emit_signal("pressed")
		await _wait(3.2)
		print("[fx] 第 %d 轮结束 turn=%d 结束=%s 血量 我=%d 敌=%d" % [
				i + 1, _turn(battle), _ended(battle), _hp(battle, true), _hp(battle, false)])

	print("[fx] DONE turn=%d ended=%s" % [_turn(battle), _ended(battle)])
	get_tree().quit()


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _engine(b: Node) -> Object:
	return b.get("engine")


func _turn(b: Node) -> int:
	var e := _engine(b)
	if e == null:
		return -1
	return int(e.state.turn_number)


func _hp(b: Node, mine: bool) -> int:
	var e := _engine(b)
	if e == null:
		return -1
	var pid := str(b.get("_my_pid") if mine else b.get("_opp_pid"))
	var p: Object = e.state.player(pid)
	return int(p.get("health")) if p != null else -1


func _ended(b: Node) -> bool:
	var e := _engine(b)
	if e == null:
		return false
	return bool(e.state.is_ended())


func _my_turn(b: Node) -> bool:
	var e := _engine(b)
	if e == null:
		return false
	return bool(e.is_my_turn(str(b.get("_my_pid"))))


func _find_button(n: Node, text: String) -> Button:
	if n is Button and str(n.text).contains(text):
		return n
	for c in n.get_children():
		var r := _find_button(c, text)
		if r != null:
			return r
	return null