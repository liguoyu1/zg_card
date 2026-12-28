## 英雄统计（/progress/hero-stats）
##
## Flutter 版这一页读服务端 /api/hero-stats（全平台数据）。本工程不依赖服务端，
## 因此用本地战绩等价实现：Meta 按「英雄 × 天」记对局/胜场/伤害，
## 页面同样给 全部 / 今日 / 本周 / 本月 四个范围，先按学派汇总再逐英雄铺开。
extends ScreenBase

const SCOPES := [
	["all", "hero_stats.scope_all", "All"],
	["day", "hero_stats.scope_day", "Today"],
	["week", "hero_stats.scope_week", "This week"],
	["month", "hero_stats.scope_month", "This month"],
]

var _scope: String = "all"
var _chip_row: Container
var _list_box: VBoxContainer


func _build() -> void:
	content.add_child(topbar(Locale.t("hero_stats.title", {}, "Hero Stats"), "menu"))

	_chip_row = UI.responsive_row(8)
	for s in SCOPES:
		var key: String = s[0]
		var b := UI.filter_chip(Locale.t(s[1], {}, s[2]), _scope == key)
		b.custom_minimum_size = Vector2(0, UI.touch_min_h(36))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void:
			_scope = key
			_rebuild())
		_chip_row.add_child(b)
	content.add_child(_chip_row)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_box = UI.vbox(4)
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list_box)
	content.add_child(scroll)

	_fill()


func _fill() -> void:
	# 先用本地战绩把页面画出来，再去请求服务端补全。
	# 原来直接 await 服务端：断网/未登录时要等请求超时才渲染，
	# 这段时间整页是空白的（截图审计里就是一片空）。
	_render_local()
	_fill_remote()


func _fill_remote() -> void:
	# 服务端全服统计（与 Flutter 版同一数据源 /api/hero-stats）。
	# 请求失败或没数据就保留上面已经渲染好的本地内容。
	if not Api.has_account():
		return
	var remote: Dictionary = await Api.hero_stats(_scope)
	if not is_inside_tree():
		return
	var r_heroes = remote.get("heroes", [])
	var r_classes = remote.get("classes", [])
	if r_heroes is Array and not (r_heroes as Array).is_empty():
		for child in _list_box.get_children():
			child.queue_free()
		_render_remote(r_classes, r_heroes)


func _render_local() -> void:
	for child in _list_box.get_children():
		child.queue_free()
	var per_hero := Meta.hero_scope_records(_scope)
	if per_hero.is_empty():
		_list_box.add_child(UI.vbox(6))
		_list_box.add_child(UI.label(Locale.t("hero_stats.empty", {}, "No matches yet"),
				UI.FS_BODY, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
		return

	# 学派汇总
	_list_box.add_child(UI.label(Locale.t("hero_stats.by_school", {}, "By school"),
			UI.FS_SMALL, UI.GOLD))
	var per_class := Meta.class_scope_records(_scope)
	var classes: Array = per_class.keys()
	classes.sort()
	for cls in classes:
		var rec: Dictionary = per_class[cls]
		var matches := int(rec["matches"])
		var rate := 0 if matches == 0 else int(round(float(rec["wins"]) * 100.0 / float(matches)))
		_list_box.add_child(_row(Locale.class_name_of(str(cls)), UI.class_color(str(cls)),
				"", "%d · %d%%" % [matches, rate], str(int(rec["damage"])), 18))

	_list_box.add_child(UI.vspace(6))
	_list_box.add_child(UI.label(Locale.t("hero_stats.by_hero", {}, "By hero"),
			UI.FS_SMALL, UI.GOLD))

	var ids: Array = per_hero.keys()
	ids.sort_custom(func(a: String, b: String) -> bool:
		return int(per_hero[a][0]) > int(per_hero[b][0]))
	for hid in ids:
		var rec: Array = per_hero[hid]
		var hero := Database.hero(str(hid))
		var matches := int(rec[0])
		var wins := int(rec[1])
		var rate := 0 if matches == 0 else int(round(float(wins) * 100.0 / float(matches)))
		var title := Locale.hero_name(hero) if hero != null else str(hid)
		var cls_color := UI.class_color(hero.class_id if hero != null else "neutral")
		_list_box.add_child(_row(title, cls_color, "%d/%d" % [wins, matches - wins],
				"%d%%" % rate, str(int(rec[2])), 15, str(hid)))


## 服务端 /api/hero-stats 的返回结构：
## classes:[{heroClass, matches, winRate, totalDamage}]
## heroes:[{heroId, heroClass, matches, wins, losses, winRate, totalDamage}]
func _render_remote(classes_in: Array, heroes_in: Array) -> void:
	_list_box.add_child(UI.label(Locale.t("hero_stats.by_school", {}, "By school"),
			UI.FS_SMALL, UI.GOLD))
	for c in classes_in:
		var cd: Dictionary = c
		var cls := str(cd.get("heroClass", ""))
		var matches := int(cd.get("matches", 0))
		var rate := int(round(float(cd.get("winRate", 0.0))))
		_list_box.add_child(_row(Locale.class_name_of(cls), UI.class_color(cls),
				"", "%d · %d%%" % [matches, rate], str(int(cd.get("totalDamage", 0))), 18))

	_list_box.add_child(UI.vspace(6))
	_list_box.add_child(UI.label(Locale.t("hero_stats.by_hero", {}, "By hero"),
			UI.FS_SMALL, UI.GOLD))
	var heroes: Array = (heroes_in as Array).duplicate()
	heroes.sort_custom(func(a, b) -> bool:
		return int(a.get("matches", 0)) > int(b.get("matches", 0)))
	for h in heroes:
		var hd: Dictionary = h
		var hid := str(hd.get("heroId", ""))
		var hero := Database.hero(hid)
		var title := Locale.hero_name(hero) if hero != null else hid
		var cls2 := str(hd.get("heroClass", ""))
		var cls_color := UI.class_color(hero.class_id if hero != null else cls2)
		var matches2 := int(hd.get("matches", 0))
		var wins := int(hd.get("wins", 0))
		var losses := int(hd.get("losses", matches2 - wins))
		var rate2 := int(round(float(hd.get("winRate", 0.0))))
		_list_box.add_child(_row(title, cls_color, "%d/%d" % [wins, losses],
				"%d%%" % rate2, str(int(hd.get("totalDamage", 0))), 15, hid))


func _row(title: String, tint: Color, wl: String, rate: String, damage: String, font_size: int,
		hero_id: String = "") -> Control:
	var panel := UI.panel(UI.SIDE, 8, UI.LINE)
	var h := UI.hbox(12)
	panel.add_child(h)

	# 英雄行带一张 2:3 立绘缩略图；学派汇总行没有具体英雄，就不留空位
	if hero_id != "":
		var thumb := TextureRect.new()
		var art := Database.hero_texture(hero_id)
		if art != null:
			thumb.texture = art
			thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			# 34x46 比原图 2:3 略宽，会裁掉左右各 5%；收到 31x46 正好贴合
			thumb.custom_minimum_size = Vector2(31, 46)
			thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_child(thumb)
		else:
			var block := ColorRect.new()
			block.color = Color(tint, 0.3)
			block.custom_minimum_size = Vector2(34, 46)
			h.add_child(block)
	var narrow_row := get_viewport_rect().size.x < 760.0
	var name_label := UI.label(title, font_size, UI.TEXT)
	name_label.custom_minimum_size = Vector2(0 if narrow_row else 220, 0)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL if narrow_row else Control.SIZE_SHRINK_BEGIN
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	h.add_child(name_label)

	var dot := ColorRect.new()
	dot.color = tint
	dot.custom_minimum_size = Vector2(4, 18)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(dot)

	if wl != "":
		var wl_label := UI.label(wl, UI.FS_TINY, UI.TEXT_DIM)
		wl_label.custom_minimum_size = Vector2(0 if narrow_row else 110, 0)
		h.add_child(wl_label)
	var rate_label := UI.label(rate, UI.FS_TINY, UI.TEXT_DIM)
	rate_label.custom_minimum_size = Vector2(64 if narrow_row else 90, 0)
	h.add_child(rate_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(spacer)
	h.add_child(UI.label(damage, UI.FS_SMALL, UI.GOLD, HORIZONTAL_ALIGNMENT_RIGHT))
	h.add_child(UI.label(Locale.t("hero_stats.damage", {}, "Damage"), UI.FS_TINY, UI.TEXT_DIM))
	return panel


func _rebuild() -> void:
	for child in content.get_children():
		child.queue_free()
	await get_tree().process_frame
	_build()