## 换牌页卡面探针：确认 5 张牌在给定视口下的实际尺寸与位置，
## 以及卡面版式（描述区）是否还溢出到攻防圈上。
##
##   PROBE_SIZE=1280x720 godot --headless --path . tests/mulligan_probe.tscn
extends Node


func _ready() -> void:
	get_tree().current_scene = null
	var vp_env := OS.get_environment("PROBE_SIZE")
	var size := Vector2(1280, 720)
	if vp_env.contains("x"):
		var parts := vp_env.split("x")
		size = Vector2(float(parts[0]), float(parts[1]))
	get_window().size = Vector2i(size)
	await get_tree().process_frame

	Router.payload = {"mode": "normal"}
	var scene: PackedScene = load(AppConfig.SCENE_BATTLE)
	var battle: Node = scene.instantiate()
	add_child(battle)
	await _wait(1.6)

	print("[mulligan] viewport=%s battle_size=%s" % [
			get_viewport().get_visible_rect().size, battle.size])
	var cards: Array = []
	_collect(battle, cards)
	print("[mulligan] cards=%d" % cards.size())
	var vp := get_viewport().get_visible_rect().size
	for c in cards:
		var cv := c as CardView
		var r: Rect2 = cv.get_global_rect()
		var s := cv.size.x / 126.0
		var box: Dictionary = cv.layout_box()
		var art: Rect2 = box.art
		print("[card] size=%.0fx%.0f rect=%s s=%.2f art_h=%.0f desc_h=%.0f fs=%.1f lines=%d chars=%d over_viewport=%s" % [
				cv.size.x, cv.size.y, r, s, art.size.y, float(box.desc_h), float(box.fs),
				int(box.lines), Locale.card_desc(cv.card).length(),
				"YES" if r.end.y > vp.y + 1.0 else "no"])
	get_tree().quit()


func _collect(n: Node, out: Array) -> void:
	if n is CardView:
		out.append(n)
	for c in n.get_children():
		_collect(c, out)


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout