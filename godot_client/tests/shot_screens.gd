## 离屏截图巡览：把每个界面渲染成 png，用来肉眼验收版式 / 文案 / 图标。
##
##   SHOT_DIR=/tmp/ws_shots godot --display-driver headless --rendering-driver vulkan \
##     --path . tests/shot_screens.tscn
##
## 可选：PROBE_SIZE=1280x720（默认）、PROBE_ONLY=shop（只跑一屏）
## 全程不开窗口、不抢焦点；跑完在 SHOT_DIR 下每屏一张 <key>.png。
extends Node

const SCREENS := {
	"menu": "res://scenes/main_menu.tscn",
	"shop": "res://scenes/shop.tscn",
	"collection": "res://scenes/collection.tscn",
	"deck_editor": "res://scenes/deck_editor.tscn",
	"hero_select": "res://scenes/hero_select.tscn",
	"rank": "res://scenes/rank.tscn",
	"achievements": "res://scenes/achievements.tscn",
	"adventure": "res://scenes/adventure.tscn",
	"quests": "res://scenes/quests.tscn",
	"battle_pass": "res://scenes/battle_pass.tscn",
	"training": "res://scenes/training.tscn",
	"transactions": "res://scenes/transactions.tscn",
	"account": "res://scenes/account.tscn",
	"settings": "res://scenes/settings.tscn",
	"basic_card": "res://scenes/basic_card.tscn",
	"hero_stats": "res://scenes/hero_stats.tscn",
	"hero_library": "res://scenes/hero_library.tscn",
	"legal": "res://scenes/legal.tscn",
	"battle": "res://scenes/battle.tscn",
}

func _ready() -> void:
	get_tree().current_scene = null
	var size := Vector2(1280, 720)
	var size_env := OS.get_environment("PROBE_SIZE")
	if size_env.contains("x"):
		var parts := size_env.split("x")
		size = Vector2(float(parts[0]), float(parts[1]))
	get_window().size = Vector2i(size)
	await get_tree().process_frame

	var out_dir := OS.get_environment("SHOT_DIR")
	if out_dir == "":
		out_dir = "/tmp/ws_shots"
	DirAccess.make_dir_recursive_absolute(out_dir)
	var only := OS.get_environment("PROBE_ONLY")
	# PROBE_LANG=en / ja / de：验证 11 语言文案，出图时不用真机改系统语言
	var lang_env := OS.get_environment("PROBE_LANG")
	if lang_env != "":
		Locale.set_locale(lang_env)

	# 首页要看真实内容：塞几条对局记录，否则「最近对局」是空的看不出排版
	Meta.history = [
		{"won": true, "hero": "H_B001", "damage": 12, "rating": 1030,
			"change": 12, "boss": false, "at": "2026-12-10 12:00:00"},
		{"won": false, "hero": "H_B001", "damage": 8, "rating": 1018,
			"change": -9, "boss": false, "at": "2026-12-10 11:40:00"},
		{"won": true, "hero": "H_B001", "damage": 15, "rating": 1027,
			"change": 11, "boss": true, "at": "2026-12-10 11:20:00"},
	]
	# 新手引导会盖住首页；想看引导就 SHOW_TUTORIAL=1
	Meta.tutorial_done = OS.get_environment("SHOW_TUTORIAL") == ""

	for key in SCREENS:
		if only != "" and key != only:
			continue
		Router.current = key
		if key == "battle":
			Router.payload = {"online": false}
		elif key == "adventure":
			Meta.clear_run()
		elif key == "account":
			# 未登录态：看登录/注册表单
			Api.token = ""
			Api.player_id = ""
			Api.player_name = ""
		var packed: PackedScene = load(SCREENS[key]) as PackedScene
		if packed == null:
			print("[shot] 场景加载失败: %s" % SCREENS[key])
			continue
		var inst := packed.instantiate()
		add_child(inst)
		await _wait(1.1)
		if key == "collection" and OS.get_environment("PROBE_SELECT") != "":
			# 点一张牌看右侧预览面板：不选卡时面板只有一行提示，
			# 卡面比例/遮挡问题只有选上卡才看得出来
			var want := OS.get_environment("PROBE_SELECT")
			for cv in _find_cards(inst):
				if cv.card != null and String(cv.card.base_id) == want:
					inst.set("_selected", cv.card)
					inst.call("_fill_detail")
					break
			await _wait(0.6)
		if key == "shop" and OS.get_environment("PROBE_LOGIN") != "":
			# 未登录购买的账号提示弹窗
			Api.token = ""
			Api.player_id = ""
			inst.call("_prompt_account", Locale.t("shop.need_login_title", {}, "Sign-in required"),
					Locale.t("shop.need_login_desc", {}, "Sign in or register before buying"))
			await _wait(0.3)
		if key == "battle":
			# 关掉换牌浮层，双方各铺几张牌，才看得出战场行高与卡面缩放
			inst.set("_pending_fill", true)
			inst.call("_probe_prepare")
			await _wait(0.4)
		if key == "menu" and OS.get_environment("PROBE_NEWS") != "":
			inst.call("debug_news")
			await _wait(0.2)
		if key == "menu" and OS.get_environment("PROBE_UPDATE") != "":
			UpdateCheck._show(inst, "1.1.8", "1.1.9", false,
					{"ios": "https://example.com", "android": "https://example.com"})
			await _wait(0.3)
		# PROBE_SCROLL=<px>：长页面（商店/卡牌库）下半屏要单独看一眼，
		# 否则英雄区、卡牌区这些折叠在视口外的内容永远拍不到。
		var scroll_px := int(OS.get_environment("PROBE_SCROLL"))
		if scroll_px > 0:
			for sc in _find_scrolls(inst):
				sc.scroll_vertical = scroll_px
			await _wait(0.35)
		await _save(out_dir.path_join(key + ".png"))
		inst.queue_free()
		await get_tree().process_frame

	print("[shot] done -> %s" % out_dir)
	get_tree().quit(0)

func _save(path: String) -> void:
	for i in range(3):
		await get_tree().process_frame
	RenderingServer.force_draw(true)
	await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(path)
	print("[shot] %s %s err=%d" % [path, img.get_size(), err])

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _find_scrolls(node: Node, out: Array = []) -> Array:
	for child in node.get_children():
		if child is ScrollContainer:
			out.append(child)
		_find_scrolls(child, out)
	return out

## 收集页面里所有 CardView（网格里的小卡）
func _find_cards(node, out=[]) -> Array:
	if node is CardView:
		out.append(node)
	for ch in node.get_children():
		_find_cards(ch, out)
	return out
