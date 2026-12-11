extends Node

## 收藏页详情面板探针（无头）：选中一张卡后打印侧栏与卡面尺寸，
## 用来确认「卡面完整可见」不是靠肉眼猜——卡面底边必须落在面板可视高度内。
## 用法：PROBE_SIZE=430x560 godot --headless --path . tests/collection_detail_probe.tscn

func _ready() -> void:
	var size_env := OS.get_environment("PROBE_SIZE")
	if size_env != "":
		var parts := size_env.split("x")
		get_window().size = Vector2i(int(parts[0]), int(parts[1]))
	await get_tree().process_frame

	var screen: Node = load("res://scenes/collection.tscn").instantiate()
	add_child(screen)
	await get_tree().process_frame
	await get_tree().process_frame

	var cards: Array = Database.all_cards()
	if cards.is_empty():
		print("[probe] 没有卡牌数据")
		get_tree().quit()
		return

	var owned := Decks.owned_ids()
	var pick = cards[0]
	for c in cards:
		if owned.has(c.base_id):
			pick = c
			break

	screen._selected = pick
	screen._fill_detail()
	await get_tree().process_frame
	await get_tree().process_frame

	var side: Control = screen._side
	var pv: Control = screen._preview
	var vp: Vector2 = get_viewport().get_visible_rect().size
	print("[probe] viewport = %s" % vp)
	if side != null and is_instance_valid(side):
		print("[probe] side panel: pos=%s size=%s" % [side.position, side.size])
	if pv != null and is_instance_valid(pv):
		var ratio := pv.size.y / maxf(1.0, pv.size.x)
		var bottom := pv.position.y + pv.size.y
		print("[probe] card preview: pos=%s size=%s ratio=%.3f" % [pv.position, pv.size, ratio])
		print("[probe] card bottom = %.1f  panel h = %.1f  -> %s" % [
			bottom, side.size.y, "OK（完整可见）" if bottom <= side.size.y + 1.0 else "溢出（会被裁）"])
		print("[probe] card fits width = %s" % str(pv.size.x <= side.size.x))
	get_tree().quit()