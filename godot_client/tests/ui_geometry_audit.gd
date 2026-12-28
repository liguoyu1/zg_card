## 运行时 UI 几何体检：逐屏实例化，检查按钮/文本是否出屏、被裁、折叠覆盖、互相遮挡。
##
##   godot --headless --path . tests/ui_geometry_audit.tscn
##   PROBE_SIZE=390x844 godot --headless --path . tests/ui_geometry_audit.tscn
##   PROBE_ONLY=menu|shop|... 只跑一屏
##   PROBE_JSON=/tmp/ui_geo.json 落 JSON 报告
##
## 判定口径（逻辑 px，窗口 = 视口）：
##   offscreen : 控件 rect 超出视口（滚动容器内仅标「折叠在滚动区外」，不算 bug）
##   clipped   : 文本绘制宽度/高度 > 控件尺寸且无自动换行/省略
##   covered   : 按钮中心命中到别的控件（不是它自己/它的子节点）
##   overlap   : 同级可见按钮 rect 相交超过 25%
##   undersized: 可见 Button 宽/高 < 44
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
	"legal": "res://scenes/legal.tscn",
	"matchmaking": "res://scenes/matchmaking.tscn",
	"battle": "res://scenes/battle.tscn",
}

const INTERACTIVE_MIN := 44.0

var _report := {}
var _by_screen := {}

func _ready() -> void:
	get_tree().current_scene = null
	var size := Vector2(1280, 720)
	var size_env := OS.get_environment("PROBE_SIZE")
	if size_env.contains("x"):
		var parts := size_env.split("x")
		size = Vector2(float(parts[0]), float(parts[1]))
	get_window().size = Vector2i(size)
	await get_tree().process_frame
	var only := OS.get_environment("PROBE_ONLY")
	var totals := {"buttons": 0, "texts": 0, "offscreen": 0, "clipped": 0, "covered": 0, "overlap": 0, "undersized": 0, "folded": 0}
	for key in SCREENS:
		if only != "" and key != only:
			continue
		var issues := await _audit(key, SCREENS[key], size)
		_by_screen[key] = issues
		for k in totals:
			totals[k] += int(issues.get("totals", {}).get(k, 0))
	_report = {"window": [size.x, size.y], "visible_rect": [get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y], "totals": totals, "screens": _by_screen}
	var path := OS.get_environment("PROBE_JSON")
	if path != "":
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(_report, "  "))
			f.close()
	print("GEO SUMMARY " + JSON.stringify(totals))
	for key in _by_screen:
		var d: Dictionary = _by_screen[key]
		var bad := int(d.get("issue_count", 0))
		if bad > 0:
			print("  %s: issues=%d total=%s" % [key, bad, JSON.stringify(d.get("totals", {}))])
			for it in d.get("issues", []):
				print("    [%s] %s" % [it.get("type", ""), it.get("detail", "")])
	get_tree().quit(0)

func _audit(key: String, path: String, win: Vector2) -> Dictionary:
	Router.current = key
	if key == "battle":
		Router.payload = {"online": false}
	elif key == "matchmaking":
		Router.payload = {"hero": "H_B001"}
	elif key == "account":
		Api.token = ""
		Api.player_id = ""
		Api.player_name = ""
	elif key == "adventure":
		if OS.get_environment("PROBE_RUN") == "1":
			var svc := RogueliteService.new()
			Meta.save_run(svc.start_run("H_B001", "chapter_1", 0))
		else:
			Meta.clear_run()
	if key == "menu":
		Meta.tutorial_done = true
	var packed := load(path) as PackedScene
	if packed == null:
		return {"totals": {}, "issues": [], "issue_count": 0}
	var inst := packed.instantiate()
	add_child(inst)
	await get_tree().create_timer(0.65).timeout
	if key == "battle":
		inst.set("_pending_fill", true)
		inst.call("_probe_prepare")
		# 清掉换牌提示浮层，测真实对局页面
		await get_tree().process_frame
		var prep = inst.get("_prep_layer")
		if prep != null:
			prep.queue_free()
		await get_tree().process_frame
		inst.call("_layout_rows")
		await get_tree().process_frame
	var res := _scan(inst, get_viewport().get_visible_rect().size, key)
	inst.queue_free()
	await get_tree().process_frame
	return res

func _clipped_out(c: Control, root: Node, pt: Vector2) -> bool:
	var p := c.get_parent()
	while p != null and p != root:
		if p is ScrollContainer and not (p as ScrollContainer).get_global_rect().has_point(pt):
			return true
		p = p.get_parent()
	return false

func _visible(c: Control) -> bool:
	return c.is_visible_in_tree() and c.modulate.a > 0.01 and c.size.x > 0.5 and c.size.y > 0.5

func _label(c: Control) -> String:
	var t := ""
	if c is Button:
		t = (c as Button).text.strip_edges()
	elif c is Label:
		t = (c as Label).text.strip_edges()
	if t == "":
		t = c.name
	return t.substr(0, 36).replace("\n", " ")

func _in_scroll(c: Control, root: Node) -> bool:
	var p := c.get_parent()
	while p != null and p != root:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false

func _scan(root: Node, win: Vector2, key: String = "") -> Dictionary:
	var controls: Array[Control] = []
	_collect(root, controls)
	var buttons: Array[Control] = []
	var texts: Array[Control] = []
	var issues: Array = []
	var totals := {"buttons": 0, "texts": 0, "offscreen": 0, "clipped": 0, "covered": 0, "overlap": 0, "undersized": 0, "folded": 0}
	for c in controls:
		if not _visible(c):
			continue
		var r := c.get_global_rect()
		var is_btn := (c is Button or c is MenuRow or c is IconButton or c is CardView) \
				and not (c is IconButton and c.mouse_filter == Control.MOUSE_FILTER_IGNORE)
		var is_txt := c is Label or c is Button
		if is_btn:
			totals["buttons"] += 1
			buttons.append(c)
			if r.size.x < INTERACTIVE_MIN or r.size.y < INTERACTIVE_MIN:
				totals["undersized"] += 1
				issues.append({"type": "undersized", "detail": "%s [%s] size=%dx%d" % [_label(c), c.get_class(), int(r.size.x), int(r.size.y)]})
		if is_txt:
			totals["texts"] += 1
			texts.append(c)
		var out_left := maxf(0.0, -r.position.x)
		var out_top := maxf(0.0, -r.position.y)
		var out_right := maxf(0.0, r.end.x - win.x)
		var out_bottom := maxf(0.0, r.end.y - win.y)
		var out_amt := out_left + out_top + out_right + out_bottom
		if out_amt > 1.0:
			if _in_scroll(c, root):
				totals["folded"] += 1
			else:
				totals["offscreen"] += 1
				issues.append({"type": "offscreen", "detail": "%s [%s] pos=%s size=%s win=%s out=L%.0f T%.0f R%.0f B%.0f" % [_label(c), c.get_class(), str(Vector2i(r.position.round())), str(Vector2i(r.size.round())), str(Vector2i(win)), out_left, out_top, out_right, out_bottom]})
		if c is Label:
			var lb := c as Label
			var ts := lb.get_theme_font_size("font_size")
			var font := lb.get_theme_font("font")
			if font != null and ts > 0:
				var need_w := font.get_string_size(lb.text, lb.horizontal_alignment, -1, ts).x
				var wrap := lb.autowrap_mode != TextServer.AUTOWRAP_OFF
				var clip := lb.clip_text
				var over_w := need_w > r.size.x + 2.0
				var over_h := false
				if wrap:
					var lines := font.get_string_size(lb.text, lb.horizontal_alignment, int(r.size.x), ts).y
					over_h = lines > r.size.y + 4.0
				if over_w and not wrap and not clip:
					totals["clipped"] += 1
					issues.append({"type": "clipped", "detail": "%s need_w=%.0f rect_w=%.0f wrap=off clip=off" % [_label(c), need_w, r.size.x]})
				elif over_h and not clip:
					totals["clipped"] += 1
					issues.append({"type": "clipped", "detail": "%s wrapped_h=%.0f rect_h=%.0f" % [_label(c), font.get_string_size(lb.text, lb.horizontal_alignment, int(r.size.x), ts).y, r.size.y]})
	for b in buttons:
		var r := b.get_global_rect()
		var pt := r.position + r.size * 0.5
		if not Rect2(Vector2.ZERO, win).has_point(pt):
			continue
		# 被祖先滚动容器裁到可视区外的按钮当前本就不可点（滚到才出现），不算遮挡
		if _clipped_out(b, root, pt):
			continue
		var hc := _top_hit(root, pt, b)
		if hc != null:
			if OS.get_environment("PROBE_COVER") != "":
				print("   COVER ", key, " btn=", b.get_path(), " rect=", r, " hit=", hc.get_path(), " hitrect=", hc.get_global_rect())
			totals["covered"] += 1
			issues.append({"type": "covered", "detail": "%s [%s] center=%s hit=%s [%s] %s" % [
				_label(b), b.get_class(), str(pt.round()), _label(hc), hc.get_class(), str(Vector2i(hc.get_global_rect().position.round()))]})
	for i in range(buttons.size()):
		for j in range(i + 1, buttons.size()):
			var a := buttons[i]
			var b := buttons[j]
			if a.get_parent() != b.get_parent():
				continue
			var ra := a.get_global_rect()
			var rb := b.get_global_rect()
			var inter := ra.intersection(rb)
			if inter.get_area() <= 0:
				continue
			var small := minf(ra.get_area(), rb.get_area())
			if small > 0 and inter.get_area() / small > 0.25:
				totals["overlap"] += 1
				issues.append({"type": "overlap", "detail": "%s ∩ %s = %.0f%%" % [_label(a), _label(b), 100.0 * inter.get_area() / small]})
	return {"totals": totals, "issues": issues, "issue_count": issues.size()}

func _collect(node: Node, out: Array[Control]) -> void:
	for child in node.get_children():
		if child is Control:
			out.append(child as Control)
		_collect(child, out)

func _top_hit(node: Node, pt: Vector2, btn: Control) -> Control:
	var blocker: Control = null
	for child in node.get_children():
		if child is Control:
			var c := child as Control
			if _visible(c) and c.mouse_filter != Control.MOUSE_FILTER_IGNORE and c.get_global_rect().has_point(pt):
				if c == btn or btn.is_ancestor_of(c) or c.is_ancestor_of(btn):
					blocker = null
				else:
					blocker = c
		var sub := _top_hit(child, pt, btn)
		if sub != null:
			blocker = sub
	return blocker
