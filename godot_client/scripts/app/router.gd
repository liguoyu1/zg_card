## 场景路由（Autoload: Router）。
##
## 比 change_scene_to_file 多两件事：
##   1. 屏幕之间的 payload 传递（比如选好英雄后把 id 交给对战场景）
##   2. 统一的转场遮罩（淡入淡出），Web 与移动端观感一致
extends Node

signal scene_changed(screen: String)

var payload: Dictionary = {}
## 自动化走查专用（正式运行永远为 false）：为 true 时 go() 只记录目标屏幕，不真切场景；
## open_external() 记录外链而不调用 OS.shell_open，避免自动化点按钮时打开浏览器/邮件。
var test_intercept: bool = false
var test_calls: Array = []
## 当前屏的键（menu/collection/... ），主 Tab 判断与导航高亮都用它
var current: String = "menu"

var _layer: CanvasLayer
var _veil: ColorRect
var _busy := false
## _busy 的起始时刻：转场协程一旦异常中断，界面会整片点不动，用看门狗兜底
var _busy_at := 0


func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 128
	add_child(_layer)
	_veil = ColorRect.new()
	_veil.color = Color(0.02, 0.03, 0.05, 0.0)
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_veil.visible = false
	_layer.add_child(_veil)


func open_external(url: String) -> bool:
	if test_intercept:
		test_calls.append({"action": "open_url", "url": url})
		return true
	return false


func go(screen: String, data: Dictionary = {}) -> void:
	if test_intercept:
		test_calls.append({"action": "go", "screen": screen, "data": data})
		payload = data
		return
	if _busy:
		# 超过 3 秒还认为在转场，说明上一次协程被打断，强制放行，否则全屏点击无响应
		if Time.get_ticks_msec() - _busy_at < 3000:
			return
		_busy = false
	var path := _path_for(screen)
	if path == "":
		push_error("未知屏幕: %s" % screen)
		return
	payload = data
	current = screen
	_busy = true
	_busy_at = Time.get_ticks_msec()
	await _fade(1.0, UI.MOTION_PAGE * 0.5)
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("切换场景失败 %s (%d)" % [path, err])
		_busy = false
		await _fade(0.0, UI.MOTION_ENTER * 0.5)
		return
	await get_tree().process_frame
	await get_tree().process_frame
	await _fade(0.0, UI.MOTION_ENTER)
	_busy = false
	scene_changed.emit(screen)


func _path_for(screen: String) -> String:
	match screen:
		"boot":
			return AppConfig.SCENE_BOOT
		"menu":
			return AppConfig.SCENE_MENU
		"hero_select":
			return AppConfig.SCENE_HERO_SELECT
		"matchmaking":
			return AppConfig.SCENE_MATCHMAKING
		"battle":
			return AppConfig.SCENE_BATTLE
		"collection":
			return AppConfig.SCENE_COLLECTION
		"settings":
			return AppConfig.SCENE_SETTINGS
		"account":
			return AppConfig.SCENE_ACCOUNT
		"shop":
			return AppConfig.SCENE_SHOP
		"quests":
			return AppConfig.SCENE_QUESTS
		"battle_pass":
			return AppConfig.SCENE_BATTLE_PASS
		"achievements":
			return AppConfig.SCENE_ACHIEVEMENTS
		"rank":
			return AppConfig.SCENE_RANK
		"adventure":
			return AppConfig.SCENE_ADVENTURE
		"deck_editor":
			return AppConfig.SCENE_DECK_EDITOR
		"training":
			return AppConfig.SCENE_TRAINING
		"basic_card":
			return AppConfig.SCENE_BASIC_CARD
		"hero_stats":
			return AppConfig.SCENE_HERO_STATS
		"hero_library":
			return AppConfig.SCENE_HERO_LIBRARY
		"legal", "terms", "privacy":
			return AppConfig.SCENE_LEGAL
		"transactions":
			return AppConfig.SCENE_TRANSACTIONS
		_:
			return ""


func _fade(alpha: float, seconds: float) -> void:
	# 设置里关掉「界面动效」：直接切，不闪一下黑幕（部分玩家会晕）
	if not bool(SaveData.get_setting("motion", true)):
		_veil.color.a = alpha
		_veil.visible = alpha > 0.001
		return
	_veil.visible = true
	var tween := UI.tween_in(self, 1)
	tween.tween_property(_veil, "color:a", alpha, seconds)
	await tween.finished
	if alpha <= 0.001:
		_veil.visible = false
