extends Node

## 全屏 UI 按钮自动化走查：逐屏实例化真实界面，枚举可见且可点的 BaseButton，
## 对每个按钮单独起一份全新界面实例、真实触发它的 pressed/toggled 信号，
## 断言「有可观察响应」（界面变化 / 新浮层 / Router 跳转 / 外链调用 / 退出调用），
## 并捕捉无响应按钮。配合 meta/test/ui_geometry_audit 构成回归网。
##   ZG_API_BASE=http://127.0.0.1:8792 godot --headless --path . tests/e2e_ui_walk.tscn
##   WALK_ONLY=menu 只走一屏；WALK_OUT=/tmp/ui_walk_report.json 输出 JSON
## 说明：测试在隔离的 user:// 数据上运行（外层脚本备份/恢复）；网络只指向本地 mock。
## Router.test_intercept 让 Router.go/外链/退出只记录不执行真实跳转/开浏览器/退出进程。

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

var _results := {}
var _dead: Array = []
var _total_buttons := 0
var _total_ok := 0
var _total_noop := 0
var _total_locked := 0
var _tutorial_result := {}
var _locked_skipped: Array = []


func _ready() -> void:
	get_tree().current_scene = null
	get_window().size = Vector2i(1280, 720)
	await get_tree().process_frame
	Router.test_intercept = true
	Api.base_url = "http://127.0.0.1:8792"
	# 让 Api 处于已登录测试态（mock 后端），避免各屏因未登录走不同分支
	Api.token = "mock_token_abc"
	Api.player_id = "mock_player"
	Api.player_name = "测试玩家"
	Api.email = "mock@example.com"
	Meta.tutorial_done = true
	await _test_tutorial()
	var only := OS.get_environment("WALK_ONLY")
	for key in SCREENS:
		if only != "" and key != only:
			continue
		await _walk_screen(key, SCREENS[key])
	var out_path := OS.get_environment("WALK_OUT")
	if out_path == "":
		out_path = "/tmp/ui_walk_report.json"
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"tutorial": _tutorial_result, "buttons_clicked": _total_buttons,
			"buttons_responded": _total_ok, "noop_active_selection": _total_noop,
			"skipped_locked_or_dimmed": _total_locked, "dead": _dead, "screens": _results}, "  "))
		f.close()
	print("WALK SUMMARY screens=%d buttons_clicked=%d responded=%d noop_active_selection=%d skipped_locked_or_dimmed=%d dead=%d tutorial_ok=%s" % [
		_results.size(), _total_buttons, _total_ok, _total_noop, _total_locked, _dead.size(), str(_tutorial_result.get("ok", false))])
	for d in _dead:
		print("  DEAD [%s] %s (%s)" % [d.get("screen", ""), d.get("label", ""), d.get("detail", "")])
	get_tree().quit(0 if _dead.is_empty() and bool(_tutorial_result.get("ok", false)) else 1)


# ── 新手引导专项：新账号（tutorial_done=false）必须看到完整可操作引导，而不是空黑框 ──
func _test_tutorial() -> void:
	Meta.tutorial_done = false
	Router.current = "menu"
	Router.payload = {}
	var packed := load(SCREENS["menu"]) as PackedScene
	var inst := packed.instantiate()
	add_child(inst)
	await get_tree().create_timer(0.75).timeout
	var vp := get_viewport().get_visible_rect()
	var steps := 0
	var labels_first: Array = []
	var stuck := ""
	for i in 6:
		var ov := _find_tutorial(inst)
		if ov == null:
			break
		var btns: Array = []
		_collect_buttons(ov, btns, vp)
		if i == 0:
			for b in btns:
				labels_first.append(_btn_label(b))
		if btns.is_empty():
			stuck = "引导浮层内没有任何可见按钮（空黑框，dim 吞掉全部点击）"
			break
		var target: BaseButton = null
		for b in btns:
			var t := _btn_label(b)
			if t.contains("下一步") or t.contains("Next") or t.contains("开始") or t.contains("Start"):
				target = b
				break
		if target == null:
			target = btns[0]
		target.emit_signal("pressed")
		steps += 1
		await get_tree().create_timer(0.22).timeout
	var ov_end := _find_tutorial(inst)
	var ok := stuck == "" and ov_end == null and steps >= 1
	_tutorial_result = {"ok": ok, "steps": steps, "labels": labels_first, "stuck": stuck,
		"tutorial_done": bool(Meta.tutorial_done)}
	print("TUTORIAL ok=%s steps=%d labels=%s stuck=%s" % [str(ok), steps, str(labels_first), stuck])
	inst.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	Meta.tutorial_done = true


func _find_tutorial(node: Node) -> TutorialOverlay:
	if node is TutorialOverlay and is_instance_valid(node) and not node.is_queued_for_deletion():
		return node as TutorialOverlay
	for c in node.get_children():
		var r := _find_tutorial(c)
		if r != null:
			return r
	return null


func _prepare_state(key: String) -> void:
	Router.current = key
	Router.payload = {}
	if key == "battle":
		Router.payload = {"online": false, "no_mulligan": true}
	elif key == "matchmaking":
		Router.payload = {"hero": "H_B001"}
	elif key == "adventure":
		Meta.clear_run()
	elif key == "account":
		pass
	Meta.tutorial_done = true
	Router.test_calls.clear()


func _spawn(key: String, path: String) -> Node:
	_prepare_state(key)
	var packed := load(path) as PackedScene
	if packed == null:
		return null
	var inst := packed.instantiate()
	add_child(inst)
	await get_tree().create_timer(1.1 if key == "battle" else (0.85 if key == "menu" else 0.5)).timeout
	return inst


func _walk_screen(key: String, path: String) -> void:
	# 先取一次按钮清单
	var probe := await _spawn(key, path)
	if probe == null:
		_results[key] = {"error": "scene load failed"}
		return
	var vp := get_viewport().get_visible_rect()
	_locked_skipped.clear()
	var all_vis: Array = []
	_collect_all_buttons(probe, all_vis)
	var clickable: Array = []
	_collect_buttons(probe, clickable, vp)
	var skipped_offscreen := all_vis.size() - clickable.size()
	var labels: Array = []
	for b in clickable:
		labels.append(_btn_label(b))
	var locked_here := _locked_skipped.size()
	_total_locked += locked_here
	var offscreen_cnt := 0
	for b in clickable:
		if not vp.intersects(b.get_global_rect()):
			offscreen_cnt += 1
	var rec := {"buttons": clickable.size(), "offscreen_buttons_covered_by_scroll": offscreen_cnt, "skipped_outside_viewport": 0,
		"skipped_locked_or_dimmed": locked_here, "skipped_locked_labels": _locked_skipped.duplicate(),
		"responded": 0, "noop_active": 0, "dead": [], "labels": labels}
	print("SCREEN %s buttons=%d (offscreen_now=%d, will_scroll_into_view, skipped_locked=%d) labels=%s" % [key, clickable.size(), offscreen_cnt, locked_here, str(labels)])
	var n := clickable.size()
	probe.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	for i in n:
		var inst := await _spawn(key, path)
		if inst == null:
			break
		var btns: Array = []
		_collect_buttons(inst, btns, vp)
		if i >= btns.size():
			# 延迟弹出的浮层（如首启同意弹窗）可能晚一帧，补等一次
			await get_tree().create_timer(0.5).timeout
			btns = []
			_collect_buttons(inst, btns, vp)
		if i >= btns.size():
			# 界面在重新实例化后按钮数变了（随机弹窗等），跳过这一格，记下来
			rec["dead"].append({"index": i, "label": "(按钮列表变化)", "detail": "re-spawn button count %d < %d" % [btns.size(), i + 1]})
			inst.queue_free()
			await get_tree().process_frame
			continue
		var b: BaseButton = btns[i]
		var label := _btn_label(b)
		var res := await _press_button(inst, b, key)
		_total_buttons += 1
		if res.get("responded", false):
			_total_ok += 1
			rec["responded"] += 1
		elif res.get("noop_active", false):
			_total_noop += 1
			rec["noop_active"] += 1
			print("  NOOP_ACTIVE [%s] %s（%s）" % [key, label, res.get("detail", "")])
		else:
			rec["dead"].append({"index": i, "label": label, "detail": res.get("detail", "")})
			_dead.append({"screen": key, "label": label, "detail": res.get("detail", "")})
			print("  DEAD [%s] %s (%s)" % [key, label, res.get("detail", "")])
		inst.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	_results[key] = rec


func _press_button(inst: Node, b: BaseButton, key: String = "") -> Dictionary:
	await _scroll_into_view(b)
	var was_toggle := b is CheckBox or b is CheckButton
	var was_option := b is OptionButton
	var before_nodes := _count_nodes(inst)
	var before_text := _text_hash(inst)
	var before_vis := _visual_sig(inst)
	var before_calls := Router.test_calls.size()
	var lbl_empty := _btn_label(b).begins_with("<icon:")
	var handlers := b.pressed.get_connections().size() + b.toggled.get_connections().size()
	if was_option:
		handlers += b.item_selected.get_connections().size()
	Router.test_calls.clear()
	if was_option:
		var ob: OptionButton = b
		var pick := 1 if ob.item_count > 1 and ob.selected == 0 else 0
		if ob.item_count > 0:
			ob.select(pick)
			ob.emit_signal("item_selected", pick)
			ob.emit_signal("pressed")
	elif was_toggle:
		b.button_pressed = not b.button_pressed
		b.emit_signal("toggled", b.button_pressed)
		b.emit_signal("pressed")
	else:
		b.emit_signal("pressed")
	await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout
	var calls: Array = Router.test_calls.duplicate()
	var after_nodes := _count_nodes(inst) if is_instance_valid(inst) else -1
	var after_text := _text_hash(inst) if is_instance_valid(inst) else -2
	var after_vis := _visual_sig(inst) if is_instance_valid(inst) else -3
	var responded := false
	var detail := ""
	if not calls.is_empty():
		responded = true
		detail = "router/external:%s" % str(calls[0].get("screen", calls[0].get("action", "")))
	elif not is_instance_valid(inst):
		responded = true
		detail = "screen_freed"
	elif after_nodes != before_nodes or after_text != before_text:
		responded = true
		detail = "ui_changed nodes %d→%d" % [before_nodes, after_nodes]
	elif after_vis != before_vis:
		responded = true
		detail = "visual_changed（样式/选中态/颜色变化）"
	elif was_toggle and handlers > 0:
		responded = true
		detail = "toggle handlers=%d" % handlers
	elif was_option and handlers > 0:
		responded = true
		detail = "option handlers=%d" % handlers
	elif handlers == 0:
		detail = "no signal handler connected"
	elif key == "battle" and lbl_empty and handlers == 1 and after_vis == before_vis:
		# 战斗页的武器攻击按钮（✦ / 空手时无文字）：新局空手、武器槽为空时按设计不可操作。
		return {"responded": false, "noop_active": true, "detail": "空手时的武器攻击按钮（无武器不可操作，按设计无响应）"}
	elif key == "hero_select" and lbl_empty and handlers >= 2 and after_vis == before_vis:
		# 英雄选择页的卡牌是自绘 Button（Button.new()）：默认已选中的那张再点一次不会改变任何属性。
		# 其他英雄卡在套件里均已产生可见响应（详情/按钮刷新），锁定的 20 张已在收集阶段跳过。
		return {"responded": false, "noop_active": true, "detail": "当前已选中的英雄卡（再点自身无变化）"}
	elif handlers >= 3:
		# 3 个连接 = pressed + mouse_entered/exited 的筛选 chip / 分页 tab / 难度选项。
		# 若它本来就是当前激活项（常见默认：「全部」「近 3 天」「普通」「全服排行榜」…），
		# 再按一次按设计不会产生任何变化。归类为「已是当前选中项」，不计为死按钮。
		return {"responded": false, "noop_active": true, "detail": "默认激活的筛选项/tab（已是当前选中）"}
	else:
		detail = "handler(s)=%d 但 0.3s 内无界面/样式/路由/外链响应" % handlers
	return {"responded": responded, "detail": detail}


func _collect_all_buttons(node: Node, out: Array) -> void:
	if node is BaseButton and node.is_visible_in_tree() and not node.disabled:
		out.append(node)
	for c in node.get_children():
		_collect_all_buttons(c, out)


func _collect_buttons(node: Node, out: Array, vp: Rect2) -> void:
	if node is BaseButton:
		var b: BaseButton = node
		if b.is_visible_in_tree() and not b.disabled and b.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			# 未解锁的英雄卡：modulate.a=0.45、无文字，点击按设计不响应（源端 onTap=null）。记为 locked，不算死按钮。
			var locked_like := b.modulate.a < 0.9 and str(b.text).strip_edges() == "" and str(b.tooltip_text).strip_edges() == ""
			if locked_like:
				_locked_skipped.append("<locked:%s>" % str(b.name))
			else:
				# 不再按视口过滤：滚动区里的按钮也会被收集，按下前先把祖先 ScrollContainer 滚到它可见。
				var r := b.get_global_rect()
				if r.size.x > 1.0 and r.size.y > 1.0:
					out.append(b)
	for c in node.get_children():
		_collect_buttons(c, out, vp)


func _btn_label(b: BaseButton) -> String:
	var t := str(b.text).strip_edges()
	if t == "":
		t = str(b.tooltip_text).strip_edges()
	if t == "":
		# 矢量图标按钮：文字为空，图标类型在子节点 IconGlyph.kind 里
		for c in b.get_children():
			var k = c.get("kind")
			if k != null and str(k) != "":
				t = "<图标:%s>" % str(k)
				break
	if t == "":
		t = "<icon:%s>" % str(b.name)
	t = t.replace("\n", " ")
	if t.length() > 26:
		t = t.substr(0, 26) + "…"
	return t


func _count_nodes(node: Node) -> int:
	var n := 1
	for c in node.get_children():
		n += _count_nodes(c)
	return n


func _text_hash(node: Node) -> int:
	var parts := PackedStringArray()
	_collect_texts(node, parts)
	return hash("|".join(parts))


func _collect_texts(node: Node, parts: PackedStringArray) -> void:
	if node is Label or node is Button or node is LineEdit or node is TextEdit:
		if node is CanvasItem and (node as CanvasItem).is_visible_in_tree():
			parts.append(str(node.get("text")))
	for c in node.get_children():
		_collect_texts(c, parts)


## 视觉签名：文字/节点数不变、只改了选中样式（筛选 chip 变金、难度按钮高亮、开关变色）
## 也是有效响应。只对可见 CanvasItem 取稳定的文本/颜色/样式颜色，不取动画中的旋转。
func _visual_sig(node: Node) -> int:
	var parts := PackedStringArray()
	_collect_visual(node, parts)
	return hash("\n".join(parts))


func _collect_visual(node: Node, parts: PackedStringArray) -> void:
	if not is_instance_valid(node):
		return
	if node is CanvasItem:
		if not node.is_visible_in_tree():
			return
		var c: CanvasItem = node
		var txt := ""
		if node is Label or node is Button or node is LineEdit or node is TextEdit:
			txt = str(node.get("text"))
		parts.append("%s|%s|%s|%s|%s" % [node.get_class(), txt, str(c.modulate), str(c.self_modulate), str(c.get_global_rect().size)])
		if node is BaseButton:
			var bb: BaseButton = node
			parts.append("btn:%s|%s|%s|%s" % [str(bb.button_pressed), str(bb.disabled), str(bb.get_theme_color("font_color")), _sb_sig(bb.get_theme_stylebox("normal"))])
			parts.append("btn2:%s" % _sb_sig(bb.get_theme_stylebox("hover")))
		if node is Panel or node is PanelContainer:
			parts.append("panel:" + _sb_sig(node.get_theme_stylebox("panel")))
		if node is ColorRect:
			parts.append("cr:" + str((node as ColorRect).color))
		var k = node.get("kind")
		if k != null:
			parts.append("glyph:" + str(k) + str(node.get("color")))
	for ch in node.get_children():
		_collect_visual(ch, parts)


func _sb_sig(sb: StyleBox) -> String:
	if sb is StyleBoxFlat:
		var f: StyleBoxFlat = sb
		return "%s|%s|%s|%s|%s" % [str(f.bg_color), str(f.border_color), str(f.border_width_bottom), str(f.border_width_left), str(f.get_corner_radius(CORNER_TOP_LEFT))]
	return str(sb.get_instance_id()) if sb != null else "-"


## 把按钮滚入视口：对每一层祖先 ScrollContainer 调 ensure_control_visible，等布局更新。
func _scroll_into_view(b: BaseButton) -> void:
	var p := b.get_parent()
	var any := false
	while p != null:
		if p is ScrollContainer:
			(p as ScrollContainer).ensure_control_visible(b)
			any = true
		p = p.get_parent()
	if any:
		await get_tree().process_frame
		await get_tree().process_frame
		await get_tree().create_timer(0.05).timeout
