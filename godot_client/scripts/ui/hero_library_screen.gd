## 英雄库（卡牌库 → 英雄库）
##
## 用户 2026-12-27：英雄级的信息（职阶 / 血量 / 英雄技能 / 生平）应该有一处
## 专门看的地方，而不是堆在首页上。首页只留 2–3 个抠图人像当门面。
##
## 这里用同一批透明底立绘（assets/art/heroes_cut/）铺成网格：
## 一屏看完 21 位英雄，点开看完整卡面详情；对局统计仍在「成就 → Stats」。
extends ScreenBase

## 每格人像高度（宽高按立绘真实比例反算，不裁人物）
const CARD_ART_H := 190.0
## 网格列数：宽屏 4 列，竖屏 2 列
const COLS_WIDE := 5
const COLS_NARROW := 2

var _grid: GridContainer = null
var _scroll: ScrollContainer = null


func _init() -> void:
	wants_banner = true


func _build() -> void:
	content.add_child(topbar(Locale.t("hero_library.title", {}, "Hero Library"), "collection"))

	# 一行说明就够：这里是什么、统计在哪。数量直接并进这一行，不再单占一行。
	var hint_row := UI.hbox(10)
	var hint := UI.label(Locale.t("hero_library.hint", {},
			"Every commander in the roster. Stats live in Achievements."),
			UI.FS_SMALL, UI.TEXT_DIM)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.clip_text = true
	hint_row.add_child(hint)
	hint_row.add_child(UI.label("%d" % Database.all_heroes().size(), UI.FS_SMALL, UI.GOLD_DIM))
	content.add_child(hint_row)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	content.add_child(_scroll)

	_grid = GridContainer.new()
	_grid.columns = COLS_NARROW if narrow() else COLS_WIDE
	_grid.add_theme_constant_override("h_separation", 14)
	_grid.add_theme_constant_override("v_separation", 22)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_grid)

	for h in Database.all_heroes():
		_grid.add_child(_hero_cell(h))

	get_viewport().size_changed.connect(_relayout)
	_relayout.call_deferred()


func _relayout() -> void:
	if _grid != null:
		_grid.columns = COLS_NARROW if narrow() else COLS_WIDE


## 一格：透明立绘 + 名字 + 职阶 · 王国 + 英雄技能名。整格可点开详情。
func _hero_cell(h: HeroData) -> Control:
	var cell := UI.bare(0)
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 每格固定高：人像高 + 三行文字。不固定的话，人像高的那格会把整行撑高，
	# 同一行的名字就会高低错开、下一行还会被下沿切成半截。
	cell.custom_minimum_size = Vector2(0, CARD_ART_H + 62)
	cell.mouse_filter = Control.MOUSE_FILTER_STOP
	cell.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var col := UI.vbox(4)
	cell.add_child(col)

	# 立绘：高度固定，宽度按贴图比例来（立绘已裁到人物本身，不会被裁脸）
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex := Database.hero_cut_texture(h.id)
	var ar := 341.0 / 512.0
	if tex != null and tex.get_height() > 0:
		ar = float(tex.get_width()) / float(tex.get_height())
	var art_h := CARD_ART_H
	var art_w := art_h * ar
	holder.custom_minimum_size = Vector2(roundf(art_w), roundf(art_h))
	holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(holder)

	var art := TextureRect.new()
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.texture = tex
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(art)

	var class_color := UI.class_color(h.class_id)
	var name_l := UI.label(Locale.hero_name(h), UI.FS_BODY, UI.TEXT)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(name_l)

	var sub := UI.label("%s · %s" % [Locale.class_name_of(h.class_id), Locale.hero_kingdom(h)],
			UI.FS_TINY, Color(class_color.lightened(0.25), 0.9))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sub)


	cell.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_show_hero(h))
	return cell


## 详情：立绘 + 职阶 / 血量 / 英雄技能 / 生平。一个人看全，不跳页。
func _show_hero(h: HeroData) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 112
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.86)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(dim)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			layer.queue_free())

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.framed_style(UI.PANEL, 24))
	panel.custom_minimum_size = Vector2(620, 0)
	center.add_child(panel)

	var row := UI.hbox(20)
	panel.add_child(row)

	var art_h := 300.0
	var tex := Database.hero_cut_texture(h.id)
	var ar := 341.0 / 512.0
	if tex != null and tex.get_height() > 0:
		ar = float(tex.get_width()) / float(tex.get_height())
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(roundf(art_h * ar), roundf(art_h))
	holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(holder)
	var art := TextureRect.new()
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.texture = tex
	holder.add_child(art)

	var col := UI.vbox(6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	col.add_child(UI.title(Locale.hero_name(h), UI.FS_H2, UI.TEXT))
	col.add_child(UI.label("%s · %s" % [Locale.class_name_of(h.class_id),
			Locale.hero_kingdom(h)], UI.FS_SMALL, UI.TEXT_DIM))
	col.add_child(UI.label(Locale.t("hero_stats.health", {}, "Health") + "  %d" % h.health,
			UI.FS_SMALL, UI.BLOOD))
	col.add_child(UI.hsep(1, UI.HAIRLINE))
	col.add_child(UI.label(Locale.t("hero_select.hero_power", {}, "Hero Power"),
			UI.FS_TINY, UI.GOLD))
	col.add_child(UI.title(Locale.hero_power_name(h), UI.FS_H3, UI.GOLD))
	var desc := UI.multiline_label(Locale.hero_power_desc(h), UI.FS_SMALL, UI.TEXT)
	desc.custom_minimum_size = Vector2(300, 0)
	col.add_child(desc)

	var flavor := TextSanitizer.clean(Locale.t("hero.%s.flavor" % h.id, {}, h.flavor))
	if flavor != "":
		var quote := UI.multiline_label("“" + flavor + "”", UI.FS_SMALL, UI.TEXT_DIM)
		quote.custom_minimum_size = Vector2(300, 0)
		col.add_child(quote)

	var close_row := UI.hbox(0)
	close_row.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(UI.vspace(4))
	var close := UI.ghost_button(Locale.t("common.close", {}, "Close"))
	close.pressed.connect(func() -> void: layer.queue_free())
	close_row.add_child(close)
	col.add_child(close_row)
