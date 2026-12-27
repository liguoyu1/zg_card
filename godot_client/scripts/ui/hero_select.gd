## 英雄选择：按学派筛选 → 选英雄（2:3 立绘卡）→ 选难度 → 开战。
extends ScreenBase

const CARD_W := 196
const CARD_H := 294
const ART_HEROES := "res://assets/art/heroes/%s.webp"

var _class_filter: String = "all"
var _selected: HeroData = null
var _difficulty: int = 1
## 按玩家能力画像算出来的推荐档（AiMatcher.skillFor），只在 UI 上做标记
var _recommended: int = 0
var _grid: GridContainer = null
var _detail: VBoxContainer = null
## 固定在侧栏底部、不随详情滚动的操作区（开始对战 / PK）
var _footer: VBoxContainer = null
var _difficulty_row: HBoxContainer = null
var _start_btn: Button = null
var _deck_btn: Button = null


func _build() -> void:
	# 源端只有一种入口：选将页永远是「选一位主将然后开战」，没有单独的换将模式
	var head_text := Locale.t("hero_select.title", {}, "Select Hero")
	content.add_child(topbar(head_text))

	# 打开就默认选中一位（存档里上次用的主将优先），右侧详情不留空框
	if _selected == null:
		_selected = Database.hero(SaveData.last_hero())
		var fallback := Database.all_heroes()
		if _selected == null and not fallback.is_empty():
			_selected = fallback[0]

	_recommended = AiMatcher.skill_for(
			PlayerSkillProfile.from_stats(Meta.stats),
			int(Meta.stats.get("totalMatches", 0)))

	# 学派筛选：统一 filter_chip + 自适应折行（不再 9×96 一行溢出）
	var tabs := UI.auto_grid(88, 9, 8)
	var classes: Array[String] = ["all"]
	classes.append_array(Database.class_ids())
	for cid in classes:
		var label_text := Locale.t("hero_select.all", {}, "All") if cid == "all" else Locale.class_name_of(cid)
		var b := UI.filter_chip(label_text, cid == _class_filter, UI.class_color(cid))
		b.custom_minimum_size = Vector2(44, UI.touch_min_h(36))
		b.pressed.connect(func() -> void:
			_class_filter = cid
			_rebuild())
		tabs.add_child(b)
	content.add_child(tabs)

	# 出战卡组：不只显示用了哪套，还得能换——同一个英雄可能配了多套打法
	var deck_row := UI.hbox(10)
	var d := Decks.active_deck()
	var deck_text := Locale.t("hero_select.deck_preset", {}, "Preset deck")
	if not d.is_empty():
		deck_text = "%s · %s" % [str(d.get("name", "")),
				Locale.t("deck_editor.card_count", {"count": str(d.get("cards", []).size())},
						"%d/30" % d.get("cards", []).size())]
	var pick_btn := UI.button(Locale.t("hero_select.deck", {}, "Deck") + ": " + deck_text,
			UI.FS_SMALL)
	pick_btn.custom_minimum_size = Vector2(0, 38)
	pick_btn.pressed.connect(_pick_deck)
	_deck_btn = pick_btn
	deck_row.add_child(pick_btn)
	var deck_btn := UI.button(Locale.t("deck_editor.title", {}, "Deck Editor"), UI.FS_TINY)
	deck_btn.custom_minimum_size = Vector2(120, 38)
	deck_btn.pressed.connect(func() -> void: Router.go("deck_editor"))
	deck_row.add_child(deck_btn)
	content.add_child(deck_row)

	var narrow := get_viewport_rect().size.x < 760.0
	var body: BoxContainer
	if narrow:
		var page := ScrollContainer.new()
		page.size_flags_vertical = Control.SIZE_EXPAND_FILL
		page.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		page.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		content.add_child(page)
		body = UI.vbox(12)
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		page.add_child(body)
	else:
		body = UI.hbox(20)
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if narrow:
		# 上下排时详情/CTA 固定占底部，必须给英雄网格留最小高度，
		# 否则网格被压到 75px，下方卡牌与「开始对战」重叠不可点
			scroll.custom_minimum_size = Vector2(0, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_grid = GridContainer.new()
	_grid.columns = 2 if narrow else 4
	_grid.add_theme_constant_override("h_separation", 14)
	_grid.add_theme_constant_override("v_separation", 14)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_grid)
	body.add_child(scroll)

	var side := UI.panel(UI.SIDE, UI.R_LG, UI.LINE)
	# 1280 宽下「4 列英雄卡(826) + 间距 20 + 右栏 336 + 两侧边距」超出视口 12px，
	# 1360 以下右栏收到 316
	var side_w := 316 if get_viewport_rect().size.x < 1360.0 else 336
	side.custom_minimum_size = Vector2(0 if narrow else side_w, 0)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var side_v := UI.vbox(8)
	side.add_child(side_v)
	var side_scroll := ScrollContainer.new()
	side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# 明确给详情滚动区留出底部 CTA 高度，避免 1024×768 等中等高度下
	# VBox 把 side_scroll 撑到与 side 等高、导致 CTA 与难度行重叠。
	side_scroll.custom_minimum_size = Vector2(0, 0)
	side_scroll.clip_contents = true
	# 给详情滚动区留足底部 CTA 高度：CTA 不再以绝对定位压在难度行上，
	# 而是与详情共处 VBox，难度按钮永远可点、不再被「联机对战」遮挡。
	side_v.add_child(side_scroll)
	_detail = UI.vbox(10)
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side_scroll.add_child(_detail)
	_footer = UI.vbox(8)
	_footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side_v.add_child(_footer)
	# 难度行固定在底部 CTA 上方（不进详情滚动区）：
	# 这样无论视口高矮，难度按钮都不会被「开始对战 / 联机对战」压住。
	_difficulty_row = UI.hbox(6)
	_footer.add_child(_difficulty_row)
	body.add_child(side)
	# 窄屏 body 已挂进 page；宽屏 body 才直接挂 content
	if not narrow:
		content.add_child(body)

	# 骨架先行：首帧先画顶栏/筛选/卡组行，英雄网格下一帧再填。
	# 冷启动建 21 张卡（布局+解图）在低端机可能数百毫秒，
	# 同步填会让整页白屏；deferred 让玩家先看到页面框架。
	_grid.add_child(UI.label(Locale.t("common.loading", {}, "Loading…"),
			UI.FS_BODY, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	_fill_detail.call_deferred()
	_fill_heroes.call_deferred()



# ── 立绘卡 ────────────────────────────────────────────────

## 英雄立绘：优先取 heroes.json 里的映射，缺失时按 id 直读文件
func _hero_art(hero_id: String) -> Texture2D:
	var t := Database.hero_texture(hero_id)
	if t != null:
		return t
	var fallback := ART_HEROES % hero_id
	if ResourceLoader.exists(fallback):
		return ResourceLoader.load(fallback) as Texture2D
	return null


## 底部压暗渐变，保证白字压在立绘上也看得清
func _gradient_scrim(strength: float = 1.0) -> TextureRect:
	var g := Gradient.new()
	g.set_color(0, Color(0.02, 0.03, 0.05, 0.0))
	g.set_color(1, Color(0.02, 0.03, 0.05, 1.0 * strength))
	g.add_point(0.55, Color(0.02, 0.03, 0.05, 0.42 * strength))
	g.add_point(0.80, Color(0.02, 0.03, 0.05, 0.78 * strength))

	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0.5, 0.18)
	gt.fill_to = Vector2(0.5, 1.0)
	gt.width = 8
	gt.height = 128

	var r := TextureRect.new()
	r.texture = gt
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return r


func _fill_heroes() -> void:
	for child in _grid.get_children():
		# 必须立刻脱离树：queue_free 只标记，节点在本帧内还在树上接得到点击，
		# 而它的 lambda 捕获已被释放，点了就是「Lambda capture was freed」＋毫无反应
		_grid.remove_child(child)
		child.queue_free()
	# 已解锁的排前面：新号只有一位英雄，混在二十位灰卡里根本找不到（同源端）
	var open_list: Array = []
	var locked_list: Array = []
	for h in Database.all_heroes():
		if _class_filter != "all" and h.class_id != _class_filter:
			continue
		if Meta.hero_unlocked(h.id):
			open_list.append(h)
		else:
			locked_list.append(h)
	# 逐张往已在树中的 GridContainer 里 add_child，每张都会触发一次
	# 全容器重排（21 张 ≈ O(n²)），实测冷启动多花 ~270ms。
	# 先把网格摘出树，建完再挂回：布局只跑一次。
	var grid_parent := _grid.get_parent()
	var grid_idx := _grid.get_index()
	if grid_parent != null:
		grid_parent.remove_child(_grid)
	for h in open_list:
		_grid.add_child(_hero_card(h))
	for h in locked_list:
		_grid.add_child(_hero_card(h))
	if grid_parent != null:
		grid_parent.add_child(_grid)
		grid_parent.move_child(_grid, grid_idx)


## 锁形图标：现成图标集里没有，这里矢量画一个，不额外引资源
class LockGlyph extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(13, 16)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := Color(0.66, 0.68, 0.72, 0.9)
		var w := size.x
		var h := size.y
		draw_arc(Vector2(w * 0.5, h * 0.40), w * 0.26, PI, TAU, 18, c, 1.7, true)
		draw_rect(Rect2(w * 0.16, h * 0.42, w * 0.68, h * 0.54), c, true)


func _hero_card(h: HeroData) -> Control:
	var tint := UI.class_color(h.class_id)
	var unlocked := Meta.hero_unlocked(h.id)
	var selected := _selected != null and _selected.id == h.id
	var border := UI.GOLD if selected else Color(tint, 0.42)
	var border_w := 2

	var card := Button.new()
	UI.wire_click(card)
	card.custom_minimum_size = Vector2(CARD_W, CARD_H)
	# 桌面键盘可达：英雄卡恢复焦点；触屏保持 NONE 防误触焦点环
	card.focus_mode = Control.FOCUS_NONE if DisplayServer.is_touchscreen_available() \
			else Control.FOCUS_ALL
	card.clip_contents = true
	card.add_theme_stylebox_override("normal",
			UI.stylebox(UI.SUNKEN, UI.R_LG, border, border_w, 0))
	card.add_theme_stylebox_override("hover",
			UI.stylebox(UI.CARD_BG, UI.R_LG, Color(tint, 0.95), 2, 0))
	card.add_theme_stylebox_override("pressed",
			UI.stylebox(UI.SELECTED, UI.R_LG, UI.GOLD, 2, 0))
	# 焦点环：金色 2px，和按钮焦点环同一语言
	card.add_theme_stylebox_override("focus",
			UI.stylebox(Color(0, 0, 0, 0), UI.R_LG, UI.GOLD_BRIGHT, 3, 0))

	var art := _hero_art(h.id)
	if art != null:
		var pic := TextureRect.new()
		pic.texture = art
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		pic.offset_left = 2
		pic.offset_top = 2
		pic.offset_right = -2
		pic.offset_bottom = -2
		card.add_child(pic)
		card.add_child(_gradient_scrim())
	else:
		# 没图也不留空盒子：用学派色块兜底
		var fallback := ColorRect.new()
		fallback.color = Color(tint, 0.22)
		fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fallback.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		card.add_child(fallback)

	# 文字层压在立绘下方
	var box := UI.vbox(2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	box.anchor_top = 0.0
	box.offset_left = 12
	box.offset_right = -12
	box.offset_bottom = -10
	box.alignment = BoxContainer.ALIGNMENT_END

	var name_row := UI.hbox(5)
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	var name_label := UI.label(Locale.hero_name(h), UI.FS_H3, UI.TEXT)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.add_child(name_label)
	if not unlocked:
		# 名字旁挂一把小锁，和源端「未解锁」标记一致
		name_row.add_child(LockGlyph.new())
	box.add_child(name_row)

	var meta := UI.label(Locale.t("hero_select.class_and_kingdom",
			{"className": Locale.class_name_of(h.class_id), "kingdom": Locale.hero_kingdom(h)},
			"%s · %s" % [Locale.class_name_of(h.class_id), Locale.hero_kingdom(h)]),
			UI.FS_TINY, Color(UI.TEXT, 0.72))
	meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(meta)

	var power := UI.label(Locale.hero_power_name(h), UI.FS_TINY, UI.GOLD)
	power.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	power.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(power)
	card.add_child(box)

	# 顶部学派色条
	var band := ColorRect.new()
	band.color = tint
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	band.offset_bottom = 6
	band.offset_left = 2
	band.offset_right = -2
	card.add_child(band)

	if selected:
		var tick := UI.label("✦ " + Locale.t("hero_select.selected", {}, "Selected"),
				UI.FS_TINY, UI.GOLD)
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tick.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		tick.offset_left = -110
		tick.offset_top = 8
		tick.offset_right = -10
		tick.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		card.add_child(tick)

	# 未解锁的卡整体压暗，点击不给响应（源端 onTap 为 null）
	card.modulate.a = 1.0 if unlocked else 0.45
	card.pressed.connect(func() -> void:
		if not unlocked:
			return
		_selected = h
		_rebuild())
	return card


# ── 右侧详情 ──────────────────────────────────────────────

func _fill_detail() -> void:
	for child in _detail.get_children():
		_detail.remove_child(child)
		child.queue_free()

	if _selected == null:
		_detail.add_child(UI.label(Locale.t("hero_select.pick", {}, "Pick a hero"),
				UI.FS_BODY, UI.TEXT_DIM))
		return

	var h := _selected
	var tint := UI.class_color(h.class_id)

	# 大立绘：原图是 341×512 的竖图。原来固定 336 高又撑满宽度再 COVERED，
	# 面板越宽裁得越狠（420 宽时只剩 53% 画面，头和脚都被切掉）。
	# 改成 contain：整张立绘完整显示，两侧余白由底色补，底部渐变照旧压名字。
	var frame := Control.new()
	frame.custom_minimum_size = Vector2(0, 336)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.clip_contents = true
	_detail.add_child(frame)

	var art := _hero_art(h.id)
	if art != null:
		var pic := TextureRect.new()
		pic.texture = art
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		frame.add_child(pic)
	else:
		var block := ColorRect.new()
		block.color = Color(tint, 0.25)
		block.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		frame.add_child(block)
	frame.add_child(_gradient_scrim(1.0))

	var over := UI.vbox(0)
	over.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	over.offset_left = 14
	over.offset_right = -14
	over.offset_bottom = -10
	over.alignment = BoxContainer.ALIGNMENT_END
	over.add_child(UI.title(Locale.hero_name(h), UI.FS_H1, UI.TEXT))
	over.add_child(UI.label(Locale.t("hero_select.class_and_kingdom",
			{"className": Locale.class_name_of(h.class_id), "kingdom": Locale.hero_kingdom(h)},
			"%s · %s" % [Locale.class_name_of(h.class_id), Locale.hero_kingdom(h)]),
			UI.FS_SMALL, Color(UI.TEXT, 0.78)))
	frame.add_child(over)

	_detail.add_child(UI.hsep())
	_detail.add_child(UI.label(Locale.t("hero_select.hero_power", {}, "Hero Power"),
			UI.FS_TINY, UI.GOLD))
	_detail.add_child(UI.label(Locale.hero_power_name(h), UI.FS_H3, UI.GOLD))
	var pd := UI.label(Locale.hero_power_desc(h), UI.FS_SMALL, UI.TEXT)
	pd.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_child(pd)
	_detail.add_child(UI.label(Locale.t("game.hp", {}, "HP") + ": %d" % h.health,
			UI.FS_SMALL, UI.TEXT_DIM))
	_detail.add_child(UI.hsep())

	# 四档难度，与源端 AIDifficulty 一一对应（simple/normal/hard/abyss）
	var diff_names := [
		Locale.t("difficulty.easy", {}, "Easy"),
		Locale.t("difficulty.normal", {}, "Normal"),
		Locale.t("difficulty.hard", {}, "Hard"),
		Locale.t("difficulty.extreme", {}, "Extreme"),
	]
	if _difficulty_row != null:
		for ch in _difficulty_row.get_children():
			_difficulty_row.remove_child(ch)
			ch.queue_free()
		for i in diff_names.size():
			var b := UI.filter_chip(diff_names[i], i == _difficulty)
			b.custom_minimum_size = Vector2(44, UI.touch_min_h(34))
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.pressed.connect(func() -> void:
				_difficulty = i
				SaveData.set_setting("difficulty", i)
				_rebuild())
			_difficulty_row.add_child(b)
	# 推荐档标记：让玩家知道这是「按你的水平算出来的对手」，顺带解释难度为什么会变
	if _recommended >= 0 and _recommended < diff_names.size():
		var rec := UI.label("· " + Locale.t("difficulty.recommended", {}, "Recommended") +
				" · " + str(diff_names[_recommended]), UI.FS_TINY, UI.GOLD)
		_detail.add_child(rec)
	_fill_footer()


## 底部固定操作区：开始对战 + PK。选择变化时只重建这一块。
func _fill_footer() -> void:
	if _footer == null:
		return
	for child in _footer.get_children():
		if child == _difficulty_row:
			continue
		_footer.remove_child(child)
		child.queue_free()
	if _difficulty_row != null and _difficulty_row.get_parent() == _footer:
		_footer.move_child(_difficulty_row, 0)
	if _selected == null:
		return
	_start_btn = UI.primary_button(Locale.t("home.btn_battle", {}, "Battle"))
	_start_btn.custom_minimum_size = Vector2(0, 50)
	_start_btn.pressed.connect(_start_battle)
	_footer.add_child(_start_btn)

	# 联机入口：走正式后台匹配，3 秒没真人自动降级为 AI（不另开错误页）
	var pk_btn := UI.accent_button(Locale.t("home.btn_pk", {}, "Ranked Match / PvP"), "jade", UI.FS_BODY)
	pk_btn.custom_minimum_size = Vector2(0, 44)
	pk_btn.pressed.connect(_start_pk)
	_footer.add_child(pk_btn)

## 选完组后只改这一行文案，不重建整页
func _refresh_deck_btn() -> void:
	if _deck_btn == null:
		return
	var d := Decks.active_deck()
	var deck_text := Locale.t("hero_select.deck_preset", {}, "Preset deck")
	if not d.is_empty():
		deck_text = "%s · %d/%d" % [str(d.get("name", "")),
				(d.get("cards", []) as Array).size(), Decks.DECK_SIZE]
	_deck_btn.text = Locale.t("hero_select.deck", {}, "Deck") + ": " + deck_text


## 选出战卡组：只列当前英雄可用、且已凑满 30 张的组
func _pick_deck() -> void:
	var hero_id := _selected.id if _selected != null else SaveData.last_hero()
	var usable: Array = []
	for d in Decks.decks_for_hero(hero_id):
		if Decks.is_valid(d):
			usable.append(d)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.add_child(center)
	var panel := UI.panel(UI.PANEL, 14, UI.GOLD_DIM)
	panel.custom_minimum_size = Vector2(480, 0)
	center.add_child(panel)
	var box := UI.vbox(10)
	panel.add_child(box)
	box.add_child(UI.title(Locale.t("hero_select.pick_deck", {}, "Choose deck"), UI.FS_H3, UI.GOLD))

	if usable.is_empty():
		box.add_child(UI.label(Locale.t("hero_select.no_deck_for_hero", {},
				"No deck for this hero yet — using the preset"), UI.FS_SMALL, UI.TEXT_DIM))
	for d in usable:
		var did := str(d.get("id", ""))
		var label := "%s · %d/%d" % [str(d.get("name", "deck")),
				(d.get("cards", []) as Array).size(), Decks.DECK_SIZE]
		var b := UI.button(label, UI.FS_BODY)
		b.custom_minimum_size = Vector2(0, 38)
		b.pressed.connect(func() -> void:
			Decks.set_active(did)
			dim.queue_free()
			_refresh_deck_btn())
		box.add_child(b)

	var go := UI.button(Locale.t("deck_editor.title", {}, "Deck Editor"), UI.FS_TINY)
	go.custom_minimum_size = Vector2(0, 38)
	go.pressed.connect(func() -> void:
		dim.queue_free()
		Router.go("deck_editor"))
	box.add_child(go)
	var cancel := UI.ghost_button(Locale.t("common.cancel", {}, "Cancel"), UI.FS_SMALL)
	cancel.custom_minimum_size = Vector2(0, 38)
	cancel.pressed.connect(func() -> void: dim.queue_free())
	box.add_child(cancel)


func _start_battle() -> void:
	if _selected == null:
		return
	SaveData.remember_hero(_selected.id)
	# 登场台词：确认出战这一刻播，比在选将列表里悬停更有仪式感
	Audio.play_voice(_selected.id, "intro")
	# 第一局不给难度选项，直接按推荐档开局（少一次决策，先进牌桌）
	var diff := _difficulty
	if int(Meta.stats.get("totalMatches", 0)) == 0:
		diff = _recommended
	var data := {"hero": _selected.id, "difficulty": diff,
			"deck": str(Decks.active_deck().get("id", ""))}
	# 冒险关：把 mission / enemy_hero 透传进对战
	for key in ["mission", "enemy_hero"]:
		if Router.payload.has(key):
			data[key] = Router.payload[key]
	Analytics.track("battle_start", {
		"mode": "adventure" if data.has("mission") else "solo",
		"hero_id": _selected.id,
		"difficulty": diff,
	})
	Router.go("battle", data)


func _start_pk() -> void:
	if _selected == null:
		return
	SaveData.remember_hero(_selected.id)
	Router.go("matchmaking", {"hero": _selected.id})


func _rebuild() -> void:
	# 先让这一帧的输入派发走完，再拆页面：在 pressed 回调里同步 remove_child
	# 正在发信号的那个按钮，Godot 会报 "Lambda capture was freed" 并把这次点击吃掉
	await get_tree().process_frame
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()
	await get_tree().process_frame
	_build()
