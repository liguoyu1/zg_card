extends Node

## 临时布局探针：无头实例化界面，打印控件尺寸，用于排查「一片空白/挤成一团」。
## 用法：godot --headless --path . tests/layout_probe.tscn

const SCENES := {
	"menu": "res://scenes/main_menu.tscn",
	"settings": "res://scenes/settings.tscn",
	"account": "res://scenes/account.tscn",
	"rank": "res://scenes/rank.tscn",
	"shop": "res://scenes/shop.tscn",
	"battle": "res://scenes/battle.tscn",
	"adventure": "res://scenes/adventure.tscn",
	"achievements": "res://scenes/achievements.tscn",
	"deck_editor": "res://scenes/deck_editor.tscn",
	"collection": "res://scenes/collection.tscn",
	"hero_select": "res://scenes/hero_select.tscn",
	"quests": "res://scenes/quests.tscn",
	"battle_pass": "res://scenes/battle_pass.tscn",
	"boot": "res://scenes/boot.tscn",
}


func _ready() -> void:
	var size_env := OS.get_environment("PROBE_SIZE")
	var win := Vector2i(1280, 720)
	if size_env != "":
		var parts := size_env.split("x")
		win = Vector2i(int(parts[0]), int(parts[1]))
	get_window().size = win
	print("[probe] window=%s" % win)
	await get_tree().process_frame
	var only := OS.get_environment("PROBE_ONLY")
	for key in SCENES:
		if only != "" and key != only:
			continue
		if key == "menu":
			# 造三条对局记录，把「最近对局」卡片撑成真实高度，才能查出溢出
			Meta.history = [
				{"won": true, "hero": "sunbin", "damage": 12, "rating": 1030,
					"change": 12, "boss": false, "at": "2026-12-10 12:00:00"},
				{"won": false, "hero": "sunbin", "damage": 8, "rating": 1018,
					"change": -9, "boss": false, "at": "2026-12-10 11:40:00"},
				{"won": true, "hero": "sunbin", "damage": 15, "rating": 1027,
					"change": 11, "boss": true, "at": "2026-12-10 11:20:00"},
			]
		if key == "battle":
			# 造一局本地对战，并推进到双方都有场面的状态，检查上下镜像与溢出
			Router.payload = {"online": false}
		if key == "account":
			# 强制未登录态，检查登录/注册表单的排版
			Api.token = ""
			Api.player_id = ""
			Api.player_name = ""
		if key == "battle":
			Router.payload = {"online": false}
		if key == "adventure":
			# 默认看总览；PROBE_RUN=1 时造一条进行中的征途，检查路径图与状态条
			if OS.get_environment("PROBE_RUN") != "":
				var svc := RogueliteService.new()
				var run := svc.start_run("H_B001", "chapter_1", 0)
				run.enter_node(run.layers[1][0])
				run.current_hp = 17
				run.gold = 30
				run.fail_count = 1
				Meta.save_run(run)
			else:
				Meta.clear_run()
		# 让 ScreenBase 知道当前是哪个屏，主 Tab 的常驻导航才会按屏高亮
		Router.current = key
		var packed: PackedScene = load(SCENES[key])
		var inst := packed.instantiate()
		add_child(inst)
		await get_tree().process_frame
		await get_tree().process_frame
		if key == "achievements" and OS.get_environment("PROBE_TAB") != "":
			inst.set("_tab", int(OS.get_environment("PROBE_TAB")))
			inst.call("_refresh")
			await get_tree().process_frame
		if key == "battle":
			# 关掉换牌浮层，并把双方各放几张牌上场，检查战场行高与卡牌缩放
			for child in inst.get_children():
				if child.get_script() == null and child.get_child_count() > 0 and child is Control \
						and child.get_class() == "Control" and child.get_children().size() == 2:
					pass
			inst.set("_pending_fill", true)
			inst.call("_probe_prepare")
			await get_tree().process_frame
		if key == "menu" and OS.get_environment("PROBE_NEWS") != "":
			inst.call("debug_news")
			await get_tree().process_frame
			await get_tree().process_frame
		print("\n=== %s ===" % key)
		_walk(inst, 0)
		if OS.get_environment("PROBE_HIT") != "":
			var hp := OS.get_environment("PROBE_HIT").split(",")
			var pt := Vector2(float(hp[0]), float(hp[1]))
			_hit(inst, pt)
		inst.queue_free()
		await get_tree().process_frame
	get_tree().quit(0)


## 文案漏翻时的典型形态：aaa.bbb 全是小写、带点、没有空格
func _looks_like_key(text: String) -> bool:
	var t := text.strip_edges()
	if not t.contains(".") or t.contains(" "):
		return false
	for ch in t:
		if not (ch == "." or ch == "_" or (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9")):
			return false
	return true


func _walk(node: Node, depth: int) -> void:
	var max_depth := int(OS.get_environment("PROBE_DEPTH")) if OS.get_environment("PROBE_DEPTH") != "" else 7
	if depth > max_depth:
		return
	for child in node.get_children():
		if child is Control:
			var c := child as Control
			var text := ""
			if c is Label:
				text = (c as Label).text.substr(0, 42)
			elif c is Button:
				text = (c as Button).text.substr(0, 42)
			if text != "" and _looks_like_key(text):
				print("  !! 未翻译的键: ", text)
			print("%s%s %s pos=%s size=%s %s" % [
				"  ".repeat(depth), c.get_class(), c.name,
				str(c.position.round()), str(c.size.round()), text])
		_walk(child, depth + 1)


## 命中测试：打印所有包含该点的控件（由深到浅），用来查「这块东西是谁画的」
func _hit(node: Node, pt: Vector2) -> void:
	for child in node.get_children():
		if child is Control:
			var c := child as Control
			var r := c.get_global_rect()
			if r.has_point(pt):
				var text := ""
				if c is Label:
					text = (c as Label).text.substr(0, 30)
				elif c is Button:
					text = (c as Button).text.substr(0, 30)
				print("HIT %s %s pos=%s size=%s text=%s" % [c.get_class(),
					str(c.get_path()).replace(str(node.get_path()), ""), r.position, r.size, text])
		_hit(child, pt)
