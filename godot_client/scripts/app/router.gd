## 场景路由（Autoload: Router）。
##
## 换屏方式：**层叠淡变**，不重建 SceneTree。
##   change_scene_to_file 会先释放旧场景再实例化新场景，中间那几百毫秒（场景加载 +
##   每屏 _ready 里程序化搭 UI、解析卡牌数据）屏幕上什么都没有——玩家看到的就是
##   「黑屏一闪」。现在新屏先挂到常驻宿主上（旧屏继续渲染），等它 _ready 与布局做完，
##   再让两屏交叉淡变，旧屏最后才释放，所以全程都有画面。
##
## 另两件事照旧：
##   1. 屏幕之间的 payload 传递（比如选好英雄后把 id 交给对战场景）
##   2. 统一的转场时长与输入闸门，Web 与移动端观感一致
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
## 常驻的屏幕宿主：所有屏都是它的子节点，换屏只换子节点，不动 root 的场景
var _host: Control = null
## 当前显示的那一屏
var _screen: Control = null
var _busy := false
## _busy 的起始时刻：转场协程一旦异常中断，界面会整片点不动，用看门狗兜底
var _busy_at := 0


func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 128
	add_child(_layer)
	_veil = ColorRect.new()
	# 只做一层很淡的压暗当转场信号，不再遮成纯黑——遮黑就是玩家嘴里的「黑屏」
	_veil.color = Color(0.02, 0.03, 0.05, 0.0)
	_veil.mouse_filter = Control.MOUSE_FILTER_STOP
	_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_veil.visible = false
	_layer.add_child(_veil)
	_make_host()


## 宿主挂在自己的 CanvasLayer 里（layer 98）：
##   - 层级靠 CanvasLayer 决定，和节点入树先后无关，所以它永远压得住启动场景；
##   - 98 低于 ScreenBase 的浮层（100）、转场遮罩（128）、广告（200），
##     屏内的弹窗/toast 仍然在自己屏的上面。
## 早先直接 root.add_child(host) 的做法在树没就绪时会被 Godot 拒掉，而且层级
## 还要赌启动场景先加载后加载，换成 CanvasLayer 就没有这个问题。
const SCREEN_LAYER := 98

func _make_host() -> void:
	var layer := CanvasLayer.new()
	layer.name = "ScreenLayer"
	layer.layer = SCREEN_LAYER
	add_child(layer)
	_host = Control.new()
	_host.name = "ScreenHost"
	_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_host)
	# 刘海/挖孔/底部手势条：整块屏幕内容统一内缩一次，
	# 各屏内部不用再各自算一遍安全区（也避免漏算某一屏被摄像头盖住）。
	_apply_safe()
	if get_viewport() != null and not get_viewport().size_changed.is_connected(_apply_safe):
		get_viewport().size_changed.connect(_apply_safe)


## 宿主保持满屏：背景、立绘、战场画面必须铺到屏幕最边上，否则挖孔那一侧会留下
## 一整条黑/灰带子（真机上一眼就是个 bug）。真正要避让摄像头的只有界面内容 ——
## 由各屏的边距（ScreenBase / 战斗页）和导航栏各自按 Layout.insets() 内缩。
func _apply_safe() -> void:
	if _host != null:
		_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		if Layout.has_signal("insets_changed"):
			Layout.refresh_insets()


## 当前屏节点（调试截图巡览之类需要「对当前屏调用方法」时用）
func screen_node() -> Control:
	return _screen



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
	_veil.visible = true
	_veil.color.a = 0.0

	var packed := load(path) as PackedScene
	if packed == null:
		push_error("场景载入失败 %s" % path)
		_end_transition()
		return
	# 关键顺序：先把新屏实例化挂到旧屏之上（这一步同步跑完新屏 _ready 的全部构建），
	# 旧屏在整个构建期间都还在画，屏幕上不会有空帧。
	var fresh := packed.instantiate() as Control
	if fresh == null:
		push_error("场景根节点不是 Control %s" % path)
		_end_transition()
		return
	fresh.modulate.a = 0.0
	_host.add_child(fresh)

	var old: Control = _screen
	if old == null:
		# 首次换屏：启动场景（开屏）就是那张"旧屏"，让它一起参与淡出，
		# 否则它被直接摘掉时会露出下面的空背景，又是一次黑闪。
		var cur := get_tree().current_scene
		if cur != null and cur != _host and cur is Control:
			old = cur as Control
	_screen = fresh

	await get_tree().process_frame
	await get_tree().process_frame

	# 设置里关掉「界面动效」：不做淡变直接换。这时旧屏已经在下面撑住画面，
	# 新屏就绪后一帧顶上去，也不会黑。
	if not bool(SaveData.get_setting("motion", true)):
		fresh.modulate.a = 1.0
		_drop_old(old)
		_end_transition()
		scene_changed.emit(screen)
		return

	# 转场不再只是「淡一下」：新屏从 98% 微距推近到位、旧屏同时轻轻退远淡出，
	# 屏幕像翻过一页（触屏上淡变太快容易被当成掉帧，位移+缩放的层次才有"换页"的手感）。
	fresh.pivot_offset = fresh.size * 0.5
	fresh.scale = Vector2(0.982, 0.982)
	if old != null and is_instance_valid(old):
		old.pivot_offset = old.size * 0.5
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(fresh, "modulate:a", 1.0, UI.MOTION_ENTER) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(fresh, "scale", Vector2.ONE, UI.MOTION_ENTER * 1.15) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_veil, "color:a", 0.14, UI.MOTION_PAGE * 0.35)
	if old != null and is_instance_valid(old):
		tw.tween_property(old, "modulate:a", 0.0, UI.MOTION_PAGE * 0.6) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(old, "scale", Vector2(1.012, 1.012), UI.MOTION_PAGE * 0.6) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.chain().tween_property(_veil, "color:a", 0.0, UI.MOTION_ENTER * 0.7)
	await tw.finished

	_drop_old(old)
	_end_transition()
	scene_changed.emit(screen)


## 释放旧屏。摘启动场景之前先把 current_scene 清掉：宿主挂在 CanvasLayer 下，
## 不是 root 的直接子节点，直接把它赋给 current_scene 会被引擎拒掉，
## 这个异常会让后面的 _end_transition() 不执行、遮罩永远留在屏幕上吃点击
## ——真机上表现就是「进主页后点什么都没反应」。
func _drop_old(old: Control) -> void:
	if old == null or not is_instance_valid(old):
		return
	if get_tree().current_scene == old:
		get_tree().current_scene = null
	old.queue_free()


func _end_transition() -> void:
	_veil.visible = false
	_veil.color.a = 0.0
	_busy = false


## 兜底：遮罩本来就该在 _end_transition 里收掉。万一哪天转场协程中途出错，
## 这层会一直盖着全屏吃点击（真机表现：界面还活着但点什么都没反应）。
## 只要 _busy 已经放行、遮罩却还亮着，就直接收掉。
func _process(_dt: float) -> void:
	if _veil != null and _veil.visible and not _busy:
		if Time.get_ticks_msec() - _busy_at > 1200:
			_veil.visible = false
			_veil.color.a = 0.0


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
