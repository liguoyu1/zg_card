## 按钮体检：逐屏实例化，检查每个可点控件是不是「真有功能」。
##
##   godot --headless --path . tests/button_audit.tscn            # 只查接线（快）
##   PRESS=1 godot --path . tests/button_audit.tscn              # 再逐个按一下看有没有反应
##   ONLY=shop godot --check-only ...
##
## 两件事：
##   ① 死按钮：Button 的 pressed（或 CardView 的 clicked）一条连接都没有；
##   ② 空按钮：接是接了，但按下去换屏/弹窗/数据/文案一个都没变（需要 PRESS=1）。
##
## 退出码非 0 表示发现问题，方便挂进 CI。press 阶段在网络/购买类按钮上也会点，
## 因此先把 user:// 存档挪开（跑完还原），不会污染真实进度。
extends Node

var _dead: Array[String] = []
var _inert: Array[String] = []
var _checked := 0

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
	"legal": "res://scenes/legal.tscn",
	"matchmaking": "res://scenes/matchmaking.tscn",
	"battle": "res://scenes/battle.tscn",
}

## 这些按下后只做「外部动作」（开浏览器/系统弹窗/刷新页面），游戏内没有可观察变化
const EXTERNAL_HINTS := ["download", "itch", "mirror", "appstore", "app store", "play",
		"google", "after_sales", "售后", "refund", "report", "在线客服", "support",
		"invite", "邀请", "copy", "复制", "legal", "隐私", "条款", "reportaproblem"]

var _meta_path := "user://meta.json"
var _meta_bak := "user://meta.audit.bak"
var _decks_path := "user://decks.json"
var _decks_bak := "user://decks.audit.bak"

func _ready() -> void:
	_isolate_saves()
	get_tree().current_scene = null
	get_window().size = Vector2i(1280, 720)
	await get_tree().process_frame

	var only := OS.get_environment("ONLY")
	var do_press := OS.get_environment("PRESS") != ""
	print("=== button audit (press=%s) ===" % do_press)
	for key in SCREENS:
		if only != "" and key != only:
			continue
		await _audit(key, SCREENS[key], do_press)

	print("---")
	print("checked=%d  dead=%d  inert=%d" % [_checked, _dead.size(), _inert.size()])
	for line in _dead:
		print("  ✗ DEAD  " + line)
	for line in _inert:
		print("  ? INERT " + line)
	_restore_saves()
	get_tree().quit(0 if _dead.is_empty() else 1)

func _audit(key: String, path: String, do_press: bool) -> void:
	Router.current = key
	if key == "battle":
		Router.payload = {"online": false}
	elif key == "matchmaking":
		Router.payload = {"hero": "H_B001"}
	var packed := load(path) as PackedScene
	if packed == null:
		_dead.append("%s 场景加载失败" % key)
		return
	var inst := packed.instantiate()
	add_child(inst)
	await get_tree().create_timer(0.9).timeout
	if key == "battle":
		inst.set("_pending_fill", true)
		inst.call("_probe_prepare")
		await get_tree().process_frame

	var targets: Array = []
	_collect(inst, targets)
	targets.sort_custom(func(a: Node, b: Node) -> bool:
		return _depth_of(a) > _depth_of(b))
	for t in targets:
		if not is_instance_valid(t) or not is_instance_valid(inst):
			break
		_checked += 1
		var label := _label_of(t)
		if _signal_count(t) == 0:
			_dead.append("%s · %s" % [key, label])
			continue
		if not do_press:
			continue
		# 已经是选中态的开关/筛选钮，再按一次本来就不该有变化
		if t is Button and (t as Button).toggle_mode and (t as Button).button_pressed:
			continue
		var before := _fingerprint(inst)
		_fire(t)
		await get_tree().create_timer(0.4).timeout
		if not is_instance_valid(inst):
			break
		if Router.current != key:
			# 这一按把整屏换掉了：剩下的按钮属于已经释放的场景，本屏到此为止
			break
		var after := _fingerprint(inst)
		if before == after and not _is_external(label):
			_inert.append("%s · %s" % [key, label])
	inst.queue_free()
	await get_tree().process_frame

# ── 收集 ───────────────────────────────────────────────────

func _collect(node: Node, out: Array, depth: int = 0) -> void:
	for child in node.get_children():
		if child is CardView:
			# 卡牌走自己的 clicked 信号，不继承 Button。
			# preview 模式是详情面板里的展示用大卡，本来就不接收点击，
			# 收进来会误报成死按钮（曾出现 collection·card:B004）。
			var cv := child as CardView
			if not cv.card == null and cv.view_mode != "preview" and cv.is_visible_in_tree():
				out.append(cv)
		elif child is Button:
			var b := child as Button
			# 必须用 is_visible_in_tree：隐藏弹层里的按钮 visible 也是 true，
			# 收进来按了当然「没反应」，那是误报
			if not b.disabled and b.is_visible_in_tree() and b.modulate.a > 0.01:
				out.append(b)
		elif child is MenuRow or child is IconButton:
			if (child as Control).is_visible_in_tree():
				out.append(child)
		_collect(child, out, depth + 1)

func _depth_of(n: Node) -> int:
	var d := 0
	var p := n.get_parent()
	while p != null:
		d += 1
		p = p.get_parent()
	return d


func _signal_count(t: Node) -> int:
	if t is OptionButton:
		return (t as OptionButton).get_signal_connection_list("item_selected").size()
	var sig := "clicked" if t is CardView else "pressed"
	var n := 0
	for c in t.get_signal_connection_list(sig):
		n += 1
	return n

func _fire(t: Node) -> void:
	if t is CardView:
		(t as CardView).clicked.emit((t as CardView).card.uid)
	else:
		(t as Button).pressed.emit()

func _label_of(t: Node) -> String:
	if t is CardView:
		var cv := t as CardView
		return "card:%s" % (cv.card.base_id if cv.card != null else "?")
	var text := ""
	if t.has_method("get") and t.get("text") != null:
		text = str(t.get("text"))
	if text.strip_edges() == "":
		text = t.name
	return "%s[%s]" % [text.strip_edges(), t.get_class()]

func _is_external(label: String) -> bool:
	var low := label.to_lower()
	for hint in EXTERNAL_HINTS:
		if low.contains(hint):
			return true
	return false

## 按下前后可观察量的指纹：换屏 / 弹窗层数 / 文案 / 元数据
var _scan: Dictionary = {}

func _fingerprint(inst: Node) -> String:
	# 只看「此刻可见」的东西：隐藏的日志层/暂停层切出来时才会被算进指纹
	_scan = {"overlays": 0, "nodes": 0, "texts": PackedStringArray(), "cards": PackedStringArray()}
	_deep_scan(inst, 0)
	return "%s|%d|%d|%s|%s|%d|%d|%d|%d" % [Router.current, int(_scan["overlays"]),
			int(_scan["nodes"]), "".join(_scan["texts"]), ",".join(_scan["cards"]),
			Meta.gold, Meta.gems, Meta.rating, int(Meta.stats.get("totalMatches", 0))]

## 一次遍历取四样：叠层数 / 节点总数 / 可见文案 / 场上的卡牌 id
func _deep_scan(node: Node, depth: int) -> void:
	if depth > 8:
		return
	for child in node.get_children():
		_scan["nodes"] += 1
		if (child is CanvasLayer or child is Popup) and (child as Node).is_visible_in_tree():
			_scan["overlays"] += 1
		elif child is Label:
			if (child as Label).is_visible_in_tree():
				(_scan["texts"] as PackedStringArray).append((child as Label).text)
		elif child is Button:
			if (child as Button).is_visible_in_tree():
				(_scan["texts"] as PackedStringArray).append((child as Button).text)
		elif child is CardView:
			var cv := child as CardView
			if cv.card != null:
				(_scan["cards"] as PackedStringArray).append(cv.card.base_id)
		_deep_scan(child, depth + 1)

# ── 存档隔离 ───────────────────────────────────────────────

func _isolate_saves() -> void:
	if FileAccess.file_exists(_meta_path):
		DirAccess.rename_absolute(ProjectSettings.globalize_path(_meta_path),
				ProjectSettings.globalize_path(_meta_bak))
	if FileAccess.file_exists(_decks_path):
		DirAccess.rename_absolute(ProjectSettings.globalize_path(_decks_path),
				ProjectSettings.globalize_path(_decks_bak))

func _restore_saves() -> void:
	if FileAccess.file_exists(_meta_bak):
		DirAccess.rename_absolute(ProjectSettings.globalize_path(_meta_bak),
				ProjectSettings.globalize_path(_meta_path))
	if FileAccess.file_exists(_decks_bak):
		DirAccess.rename_absolute(ProjectSettings.globalize_path(_decks_bak),
				ProjectSettings.globalize_path(_decks_path))
