## 首启欢迎卡（源端 lib/presentation/widgets/tutorial_overlay.dart）。
##
## 源端现状：旧版 5 步强制「下一步」被收敛成**一屏**——「戰」字 + 标题 + 一段说明 +
## 一个开始按钮，点任意处或按钮即关闭，并把 tutorial_done 置位。文案只有三个键：
## tutorial.welcome / tutorial.welcome_desc / tutorial.start。
## 这里按同样的结构复刻：半透明遮罩 + 居中卡片 + 淡入上浮，点任意处关闭。
class_name TutorialOverlay
extends Control

signal closed

const FADE_IN := 0.42
const CARD_MAX_W := 380
## 源端羊皮纸色 #E8D5B7（正文用）
const PARCHMENT := Color("#e8d5b7")


## 未看过引导时调用：挂到当前屏上并淡入；已看过直接返回 null。
static func maybe_show(parent: Control) -> TutorialOverlay:
	if Meta.tutorial_done:
		return null
	var ov := TutorialOverlay.new()
	parent.add_child(ov)
	Analytics.track("tutorial_show", {})
	return ov


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 200
	_build()
	# 淡入 + 上浮（对齐源端 AnimationController 420ms easeOut）
	modulate.a = 0.0
	var card := get_node_or_null("Card") as Control
	if card != null:
		card.position.y += 14
	var t := create_tween()
	t.set_parallel(true)
	t.tween_property(self, "modulate:a", 1.0, FADE_IN)
	if card != null:
		t.tween_property(card, "position:y", card.position.y - 14, FADE_IN) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _build() -> void:
	# 遮罩：源端 Colors.black.withAlpha(184)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 184.0 / 255.0)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	# 点任意处关闭
	var hit := Button.new()
	hit.flat = true
	hit.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hit.focus_mode = Control.FOCUS_NONE
	hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	hit.pressed.connect(_close)
	add_child(hit)

	var wrap := CenterContainer.new()
	wrap.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wrap)

	var card := PanelContainer.new()
	card.name = "Card"
	card.custom_minimum_size = Vector2(CARD_MAX_W, 0)
	card.add_theme_stylebox_override("panel", _card_style())
	wrap.add_child(card)

	var box := UI.vbox(0)
	box.add_theme_constant_override("separation", 0)
	card.add_child(box)

	# 「戰」字
	var glyph := UI.label("戰", 40, Color(UI.GOLD.r, UI.GOLD.g, UI.GOLD.b, 210.0 / 255.0))
	glyph.add_theme_font_override("font", UI.title_font())
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(glyph)
	box.add_child(UI.vspace(14))

	var title := UI.label(Locale.t("tutorial.welcome", {}, "欢迎来到战国卡牌"), 19, PARCHMENT)
	title.add_theme_font_override("font", UI.title_font())
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	box.add_child(UI.vspace(10))

	var desc := UI.label(Locale.t("tutorial.welcome_desc", {}, ""), 13, UI.TEXT_DIM)
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(desc)
	box.add_child(UI.vspace(22))

	var start := UI.primary_button(Locale.t("tutorial.start", {}, "开始游戏"))
	start.custom_minimum_size = Vector2(0, 48)
	start.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	start.pressed.connect(_close)
	box.add_child(start)


## 源端卡片：上深褐到黑的竖向渐变 + 金色描边 + 大投影。
func _card_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("241611")
	sb.border_color = Color(UI.GOLD.r, UI.GOLD.g, UI.GOLD.b, 90.0 / 255.0)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(20)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 26
	sb.content_margin_bottom = 20
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_size = 40
	sb.shadow_offset = Vector2(0, 18)
	return sb


func _close() -> void:
	if not Meta.tutorial_done:
		Meta.tutorial_done = true
		Meta.save_game()
		Analytics.track("tutorial_done", {})
	closed.emit()
	queue_free()