## 卡牌视图：一整套牌面绘制（框、费用宝石、立绘位、描述、攻防、关键词）。
##
## 全部走 _draw()，因为战场同时会有 7+7 张随从 + 10 张手牌，节点树方案
## 光 Label 就上百个，滚动与动画都会抖。绘制版一次 paint 解决，且缩放不糊。
class_name CardView
extends Control

signal clicked(uid: String)

# 手牌 / 预览卡改为更接近原图的瘦高比例（0.62）。
# 原来是 126:178 = 0.71，比原图 0.67 宽，导致 2:3 插画只能占一半宽度、
# 两侧各空 25%。高瘦之后插画能占 60% 以上，观感明显改善。
const SIZE_HAND := Vector2(126, 203)
const SIZE_BOARD := Vector2(100, 132)
const SIZE_PREVIEW := Vector2(170, 274)
const SIZE_SMALL := Vector2(84, 112)
## 卡面统一比例（高 / 宽）。外部需要按宽度反推高度、或按高度反推宽度时
## 一律用它，不要再手写 1.41 / 1.61 这类数字——改了一次没跟上就是压扁+遮挡。
const ASPECT := 274.0 / 170.0

var card: CardData = null
var view_mode: String = "hand"      # hand / board / preview / small
var playable: bool = true
var selected: bool = false
## 整卡压暗（换牌页标记「将被换掉」），与 selected 金边叠加：遮罩在下、金边在上
var dimmed: bool = false
var targetable: bool = false
## 未拥有的卡：整卡压暗 + 锁链，明确「看得到但用不了」
var locked: bool = false
## 右下角状态角标："" / "owned" / "trial"
var badge: String = ""
var show_desc: bool = true
var mana_available: int = -1        # >=0 时费用宝石按可用法力变色

var _hover: bool = false
var _tween: Tween = null

static var _sb_cache: StyleBoxFlat = null
static var _sb_metal: StyleBoxFlat = null
static var _sb_band: StyleBoxFlat = null
static var _sb_plate: StyleBoxFlat = null
static var _sb_glow: StyleBoxFlat = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(_on_enter)
	mouse_exited.connect(_on_exit)
	focus_mode = Control.FOCUS_NONE
	set_meta("uid", "")


func setup(c: CardData, mode: String = "hand", desc: bool = true) -> void:
	card = c
	view_mode = mode
	show_desc = desc
	match mode:
		"board":
			custom_minimum_size = SIZE_BOARD
		"preview":
			custom_minimum_size = SIZE_PREVIEW
		"small":
			custom_minimum_size = SIZE_SMALL
		_:
			custom_minimum_size = SIZE_HAND
	size = custom_minimum_size
	pivot_offset = size * 0.5
	if c != null:
		set_meta("uid", c.uid)
	queue_redraw()


## 指定绘制尺寸（保持 126:178 比例的手牌 / 100:132 的随从比例由调用方决定）。
## _draw() 统一以 size.x/126 作为缩放因子，所以改 size 即可整套等比缩放。
func resize_to(sz: Vector2) -> void:
	custom_minimum_size = sz
	size = sz
	pivot_offset = sz * 0.5
	queue_redraw()


func refresh(c: CardData = null) -> void:
	if c != null:
		card = c
	queue_redraw()


func _on_enter() -> void:
	_hover = true
	if view_mode != "board":
		_scale_to(1.06)
	queue_redraw()


func _on_exit() -> void:
	_hover = false
	_scale_to(1.0)
	queue_redraw()


func _scale_to(target: float) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "scale", Vector2.ONE * target, 0.12)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


var _pressed := false

## 按下即触发改为「按下有反馈、抬起才生效」：
##  1) 原实现在 mouse-down 就 emit，手指划过卡面或想拖动时会直接打出去；
##  2) 手机上也没有 hover，按下期间完全没视觉反馈，点了像没点中。
## 现在按下缩到 96%，抬起时若指针仍在卡面内才触发。
func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if event.pressed:
		_pressed = true
		if view_mode != "board":
			_scale_to(0.96)
		accept_event()
	elif _pressed:
		_pressed = false
		var inside := Rect2(Vector2.ZERO, size).has_point(event.position)
		if view_mode != "board":
			_scale_to(1.06 if _hover else 1.0)
		if inside and card != null:
			Audio.play_sfx("click", 0.05)
			clicked.emit(card.uid)
		accept_event()


## 立绘矩形：收藏格（small）铺满整卡，手牌留出描述区，详情以图为主。
## 抽成静态函数是为了让无头测试能断言几何，不用真的渲染。
# 卡面插画原尺寸 341×512。所有插画框都按这个比例定高，
# 这样 contain 绘制时既不会裁掉画面，也不会在上下留出大片底色。
const ART_ASPECT := 341.0 / 512.0

## 把卡名压进可用宽度。
##
## 原来是直接把名字丢给 draw_string 并限宽 —— Godot 会**从中间硬切**，
## 于是 "Yan Death Warrior" 变成 "Yan Death War"，玩家看不出这是哪张卡，
## 也看不出它被截断了。
##
## 这里的顺序是：
##   1. 放得下 → 原样返回（多数短卡名走这条，零成本）
##   2. 放不下 → 逐步缩小字号（最多缩到 9px，再小就不可读了）
##   3. 缩到下限还放不下 → 按可用宽度截断并补省略号，
##      让「这里还有字」这件事对玩家是明确的
static func _fit_card_name(font: Font, text: String, max_w: float, size: int) -> String:
	if max_w <= 0.0 or text.is_empty():
		return text
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= max_w:
		return text
	# 先缩字号，最多缩到 9（再小中文笔画会糊）
	var s := size
	while s > 9:
		s -= 1
		if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x <= max_w:
			return text
	# 仍放不下：逐字回退找到能放下的长度，补省略号
	var ell := "…"
	var avail := max_w - font.get_string_size(ell, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x
	if avail <= 0.0:
		return ell
	for n in range(text.length() - 1, 0, -1):
		var head := text.substr(0, n)
		if font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x <= avail:
			# 英文尽量不把单词切两半：回退到最后一个空格
			var sp := head.rfind(" ")
			if sp > 0 and n - sp <= 12 and head.length() - sp < 12:
				head = head.substr(0, sp)
			return head.strip_edges() + ell
	return ell

## 卡名那一段实际要占多高：基线 18*s 起算，再加字高与下方那道金线。
## 以前 art_rect 里写死 25*s，而卡名按 13*s 的字号画到 18*s+name+1.5*s，
## 小卡（宽 132 时 s≈1.05）算下来 32.6 > 25，插画直接盖住卡名——
## 卡牌库预览那种「字压在立绘上」就是这么来的。两处必须共用同一个算法。
static func _name_band(mode: String, sz: Vector2) -> Dictionary:
	var s := sz.x / 126.0
	# 卡名是玩家分辨卡牌的第一依据，不能为了塞进去就压到看不清：
	# 原来最小 8px（板上卡）在 720p 上只有 8 个像素高，中文笔画会糊成一团，
	# 英文则被硬切成 "Yan Death War" 这种半截词 —— 玩家根本认不出是哪张卡。
	# 现在下限抬到 11（缩略）/12（手牌），并配合下面按宽度自动缩字 + 省略号。
	var name_size := clampi(int(13 * s), 12, 18)
	if mode == "board" or mode == "small":
		name_size = clampi(int(11 * s), 11, 14)
	var baseline := 18 * s + name_size * 0.35
	var rule_y := 18 * s + name_size + 1.5 * s
	return {"s": s, "name_size": name_size, "baseline": baseline,
			"rule_y": rule_y, "top": rule_y + 3.0 * s}

static func art_rect(mode: String, desc: bool, sz: Vector2) -> Rect2:
	var w := sz.x
	var h := sz.y
	var s := w / 126.0
	if mode == "small":
		return Rect2(2 * s, 2 * s, w - 4 * s, h - 4 * s)
	var top := float(_name_band(mode, sz)["top"])
	if mode == "board":
		# 场上随从：同样铺满卡宽（旧实现按比例收窄，小牌上人物只剩半张脸）
		var avail_h := h - top - 22 * s
		return Rect2(4 * s, top, w - 8 * s, maxf(avail_h, 1.0))
	# 手牌 / 预览：先按原图比例定高，但不允许窄到失去画面——
	# 卡宽 128 时 2:3 只能占 50% 宽，两侧各空 25%，整张卡看着像中间
	# 夹了一张小邮票。折中：插画至少占 78% 卡宽，多出来的高度靠
	# 上下各裁一点（见 _draw 的 cover 分支），并且优先保住画面顶部。
	# 手牌 / 预览：插画框严格按原图 2:3，在剩余空间内取最大。
	# 必须先把「名字 / 描述 / 攻防」的位置扣掉再给插画，
	# 否则插画会一路吃到卡底，把描述和攻防数字全挤没。
	var stat_r := clampf(11.0 * s, 9.0, 15.0)
	var stats_h := stat_r * 2.0 + 5.0 * s
	var fs := clampf(11.5 * s, 10.0, 15.0)
	if mode == "board" or mode == "small":
		fs = clampf(10.5 * s, 9.5, 13.0)
	# 卡面窄到 110 以下时，描述那行字实际读不出来，却会把插画挤成一条缝
	# （83 宽的老手牌布局里，插画只剩 48×72 —— 这就是「卡图看不见」的根因）。
	# 窄卡优先保插画：描述位直接还给画面，文字信息交给点击后的详情/预览。
	var want_desc := desc and w >= 110.0
	var desc_h := (2.0 * fs * 1.4 + 3.0 * s) if want_desc else 0.0
	var bottom_reserve := 5.0 * s + desc_h + stats_h + 3.0 * s
	var avail := Rect2(7 * s, top, w - 14 * s, maxf(h - top - bottom_reserve, 1.0))
	# 2026-12-27：**不再按原图比例往内收窄**。
	# 卡面比 1.61，原图比 1.50 —— 一旦按高度反推宽度，插画就只剩卡宽的 60%，
	# 两侧各空 20% 底色，视觉上就是「一张小图浮在卡中间」（用户说的「图太小、偏右」）。
	# 成品卡牌（炉石）的插画是**铺满整卡宽、上下裁切**的：宽度吃满，人物更近、更清楚。
	# 这里返回铺满宽度的框，绘制侧会走 cover 分支（等比放大 + 顶对齐裁下沿）。
	return Rect2(4 * s, top, w - 8 * s, avail.size.y)


## 在给定区域内放一个符合原图比例的矩形（居中、取最大）。
## 宽高同时受限于容器时以更紧的那一边为准，保证不裁切、不留多余空白。
static func _fit_aspect(box: Rect2) -> Rect2:
	# 按宽度铺满时需要的理论高度
	var h_at_full_w := box.size.x / ART_ASPECT
	if h_at_full_w <= box.size.y:
		# 高度够用：整宽、等比高度
		return Rect2(box.position.x, box.position.y, box.size.x, h_at_full_w)
	# 高度不够：以高度为准反推宽度，并在水平方向居中
	var ww := box.size.y * ART_ASPECT
	return Rect2(box.position.x + (box.size.x - ww) * 0.5, box.position.y, ww, box.size.y)


## 卡面版式：把「名字 / 插画 / 描述 / 攻防」四段的高度一次算清。
## 关键规则是**描述优先拿够行数、插画吃剩余高度**——之前插画固定占 52%，
## 卡一变小描述就只剩 1 行，长描述直接被截断（换牌页 5 张并排最明显）。
func layout_box() -> Dictionary:
	var w := size.x
	var h := size.y
	var s := w / 126.0
	var stat_r := clampf(11.0 * s, 9.0, 15.0)
	var has_stats := card != null and (card.is_minion() or card.type == Enums.WEAPON)
	var stats_h := (stat_r * 2.0 + 5.0 * s) if has_stats else 4.0 * s
	var art := art_rect(view_mode, show_desc, size)
	var fs := clampf(11.5 * s, 10.0, 15.0)
	var lines := 3
	# 与 art_rect 保持同一判据：窄卡不画描述，插画吃满剩余高度。
	if card != null and show_desc and view_mode != "board" and view_mode != "small" and w >= 110.0:
		var text := Locale.card_desc(card)
		var per_line := maxi(1, int((w - 16.0 * s) / (fs * 1.02)))
		var est := int(ceil(float(text.length()) / float(max(per_line, 1))))
		lines = clampi(maxi(est, 1), 1, 5)
		var need_h := lines * fs * 1.4 + 3.0 * s
		# 描述优先：先把描述要的高度扣掉，剩下的才给插画。
		# 插画仍按原图 2:3 定尺寸（宽高一起收），绝不为塞满而拉扁或裁切。
		var avail := h - art.position.y - stats_h - need_h - 4.0 * s
		art = Rect2(art.position.x, art.position.y, art.size.x, maxf(avail, 1.0))
	var desc_y := art.end.y + 5.0 * s
	var desc_h := h - desc_y - stats_h - 3.0 * s
	return {"s": s, "art": art, "desc_y": desc_y, "desc_h": desc_h,
			"fs": fs, "lines": lines, "stat_r": stat_r}


func _draw() -> void:
	if card == null:
		return
	var w := size.x
	var h := size.y
	var s := w / 126.0
	var font := UI.ui_font()

	var rarity_col := Enums.rarity_color(card.rarity)
	var frame_border := rarity_col if card.is_minion() or card.is_spell() else UI.GOLD_DIM
	if card.has(Enums.TAUNT) and view_mode == "board":
		frame_border = Color("#b8a06a")

	# 底框
	var bg := UI.CARD_BG
	if card.type == Enums.SPELL:
		bg = Color("#2a3952")
	elif card.type == Enums.WEAPON:
		bg = Color("#3b3328")
	if _sb_cache == null:
		_sb_cache = StyleBoxFlat.new()
		_sb_cache.anti_aliasing = true
	_sb_cache.bg_color = bg
	_sb_cache.set_corner_radius_all(int(UI.R_LG * s))
	# 外层近黑压边：牌和背景之间要有一道"厚边"，否则像一张贴图
	_sb_cache.set_border_width_all(maxi(2, int(3.4 * s)))
	_sb_cache.border_color = Color(0.09, 0.06, 0.035, 0.95)
	_sb_cache.shadow_color = Color(0, 0, 0, 0.5)
	_sb_cache.shadow_size = maxi(3, int(8 * s))
	_sb_cache.shadow_offset = Vector2(0, 3.0 * s)
	draw_style_box(_sb_cache, Rect2(Vector2.ZERO, size))

	# 中层金属线（稀有度色）：紧跟在外压边内侧，形成双线压铸框
	if _sb_metal == null:
		_sb_metal = StyleBoxFlat.new()
		_sb_metal.anti_aliasing = true
		_sb_metal.draw_center = false
	var mro := maxi(1, int(1.7 * s))
	var min2 := 3.2 * s
	var metal_rect := Rect2(Vector2(min2, min2), size - Vector2(min2, min2) * 2.0)
	# 铸造带：金属线内侧再压一圈同色系暗面，边框才有「厚度」，否则只是一根描边线
	if _sb_band == null:
		_sb_band = StyleBoxFlat.new()
		_sb_band.anti_aliasing = true
		_sb_band.draw_center = false
	_sb_band.set_corner_radius_all(maxi(1, int(UI.R_LG * s) - 2))
	_sb_band.set_border_width_all(maxi(1, int(2.4 * s)))
	_sb_band.border_color = Color(frame_border.darkened(0.3), 0.32)
	draw_style_box(_sb_band, metal_rect)
	_sb_metal.set_corner_radius_all(maxi(1, int(UI.R_LG * s) - 2))
	_sb_metal.set_border_width_all(mro)
	_sb_metal.border_color = frame_border
	draw_style_box(_sb_metal, metal_rect)

	# 牌面层次：顶部受光 + 内发丝亮线 + 底沿暗边 + 四角包铜角
	draw_rect(Rect2(Vector2(min2 + mro, min2 + mro), Vector2(w - (min2 + mro) * 2.0, h * 0.32)),
			Color(1, 0.98, 0.92, 0.045))
	var ih := min2 + mro + 1.6 * s
	draw_rect(Rect2(Vector2(ih, ih), Vector2(w - ih * 2.0, h - ih * 2.0)),
			Color(frame_border.lightened(0.25), 0.30), false, maxf(1.0, 0.9 * s))
	# 斜面：左边/上边亮，右边/下边暗（光从左上打）
	var bev := Color(1, 0.96, 0.86, 0.10)
	draw_line(Vector2(min2 + mro * 2.0, min2 + mro * 1.6 + 1.0),
			Vector2(w - min2 - mro * 2.0, min2 + mro * 1.6 + 1.0), bev, maxf(1.0, 0.8 * s), true)
	draw_line(Vector2(min2 + 2.0, min2 + mro * 2.0),
			Vector2(min2 + 2.0, h - min2 - mro * 2.0), Color(1, 0.96, 0.86, 0.07),
			maxf(1.0, 0.8 * s), true)
	_draw_frame_corners(s, Color(UI.GOLD_BRIGHT, 0.8))

	# 立绘位：优先用 Flutter 版同一张 webp 立绘，缺图才回落学派底色
	# 不看描述的场合（收藏格 small、场上牌 board）立绘吃满整张牌：
	# 之前 small 也套用「上 40% 插画 + 下 60% 描述区」的版式，而描述又被关掉了，
	# 结果就是图上只露一半、下面一整片空底板。
	var full_art := view_mode == "small"
	var box := layout_box()
	var art: Rect2 = box.art
	var tint := UI.class_color(card.owner)
	tint.a = 0.85
	draw_rect(art, tint.darkened(0.55))
	var tex := Database.card_texture(card.base_id)
	if tex != null:
		var tex_size := tex.get_size()
		if full_art:
			# 收藏格：整张插画完整显示（contain）。卡图是 341×512 的竖图，
			# 塞进 84×112 只差 8px 宽，左右补底色比裁掉原图里的竖排题字划算。
			var sc := minf(art.size.x / tex_size.x, art.size.y / tex_size.y)
			var dw := tex_size.x * sc
			var dh := tex_size.y * sc
			var dst := Rect2(art.position + (art.size - Vector2(dw, dh)) * 0.5, Vector2(dw, dh))
			draw_texture_rect(tex, dst, false, Color(1, 1, 1, 1))
		else:
			# 只做等比缩放，绝不非等比拉伸。
			# 高度够就 contain（整张可见）；高度不够才 cover，且只裁下沿，
			# 保住画面顶部的人物头部——原来居中裁会把头和脚一起切掉。
			# 底衬：把立绘按「铺满」非等比画一层压极暗的副本，
			# 等比图两侧就不会露出两条纯色竖带（手牌/详情里最扎眼的就是这两条木色边）。
			draw_texture_rect(tex, art, false, Color(0.35, 0.30, 0.24, 0.55))
			var sc2 := minf(art.size.x / tex_size.x, art.size.y / tex_size.y)
			if sc2 * tex_size.y <= art.size.y + 0.5:
				var fw := tex_size.x * sc2
				var fh := tex_size.y * sc2
				var fdst := Rect2(art.position + (art.size - Vector2(fw, fh)) * 0.5,
						Vector2(fw, fh))
				draw_texture_rect(tex, fdst, false, Color(1, 1, 1, 1))
			else:
				var sc3 := maxf(art.size.x / tex_size.x, art.size.y / tex_size.y)
				var src_w := art.size.x / sc3
				var src_h := art.size.y / sc3
				# 顶部对齐：留 0 顶部偏移，往下裁
				var src := Rect2((tex_size.x - src_w) * 0.5, 0.0, src_w, src_h)
				draw_texture_rect_region(tex, art, src, Color(1, 1, 1, 1))
		# 插画下沿渐隐：单个顶点渐变多边形（片元级插值），不再 6 段 draw_rect 硬切
		var fade_h := art.size.y * (0.20 if full_art else 0.32)
		var fx0 := art.position.x
		var fx1 := art.end.x
		var fy0 := art.end.y - fade_h
		var fy1 := art.end.y
		draw_polygon(
				PackedVector2Array([Vector2(fx0, fy0), Vector2(fx1, fy0), Vector2(fx1, fy1), Vector2(fx0, fy1)]),
				PackedColorArray([Color(bg, 0.0), Color(bg, 0.0), Color(bg, 1.0), Color(bg, 1.0)]))
	# 插画窗做成内凹：上/左一道暗沿、下/右一道亮沿，插画像是镶进牌框里而不是贴上去的
	var edge_w := maxf(1.0, 1.4 * s)
	var art_rect := Rect2(art.position, art.size)
	draw_line(art_rect.position, art_rect.position + Vector2(art_rect.size.x, 0),
			Color(0, 0, 0, 0.45), edge_w, true)
	draw_line(art_rect.position, art_rect.position + Vector2(0, art_rect.size.y),
			Color(0, 0, 0, 0.38), edge_w, true)
	draw_line(art_rect.position + Vector2(0, art_rect.size.y),
			art_rect.end, Color(frame_border.lightened(0.2), 0.16), edge_w, true)
	draw_line(art_rect.position + Vector2(art_rect.size.x, 0),
			art_rect.end, Color(frame_border.lightened(0.2), 0.14), edge_w, true)
	if tex == null and card.type == Enums.SPELL:
		# 法术：中央菱形符印
		var c := art.get_center()
		var r := art.size.y * 0.26
		var pts := PackedVector2Array([
			c + Vector2(0, -r), c + Vector2(r * 0.72, 0),
			c + Vector2(0, r), c + Vector2(-r * 0.72, 0)])
		draw_colored_polygon(pts, Color(tint.lightened(0.45), 0.55))
	elif tex == null and card.type == Enums.WEAPON:
		var c2 := art.get_center()
		draw_line(c2 + Vector2(-art.size.x * 0.28, art.size.y * 0.22),
				c2 + Vector2(art.size.x * 0.28, -art.size.y * 0.22),
				Color(tint.lightened(0.6), 0.75), maxi(2, int(3 * s)))
		draw_line(c2 + Vector2(-art.size.x * 0.1, art.size.y * 0.3),
				c2 + Vector2(art.size.x * 0.06, art.size.y * 0.12),
				UI.GOLD_DIM, maxi(2, int(2 * s)))
	elif tex == null:
		var glyph := card.name.substr(0, 1)
		var gs := int(46 * s)
		draw_string(font, art.position + Vector2(0, art.size.y * 0.62 + gs * 0.32),
				glyph, HORIZONTAL_ALIGNMENT_CENTER, art.size.x, gs,
				Color(1, 1, 1, 0.28))

	# 费用宝石
	var gem_r := 13.0 * s
	var gem_center := Vector2(gem_r + 2 * s, gem_r + 2 * s)
	var gem_col := UI.GOLD
	if mana_available >= 0 and card.cost > mana_available:
		gem_col = UI.DANGER
	draw_circle(gem_center + Vector2(0, 1.2 * s), gem_r + 1.2 * s, Color(0, 0, 0, 0.42))
	draw_circle(gem_center, gem_r, gem_col)
	draw_arc(gem_center, gem_r - 1.2 * s, 0, TAU, 24,
			Color(UI.GOLD_BRIGHT, 0.65), maxi(1, int(0.9 * s)), true)
	draw_arc(gem_center, gem_r, 0, TAU, 24, Color(0, 0, 0, 0.45), maxi(1, int(s)), true)
	draw_string(font, gem_center + Vector2(-gem_r, gem_r * 0.42), str(card.cost),
			HORIZONTAL_ALIGNMENT_CENTER, gem_r * 2.0, int(15 * s), Color("#1c1409"))

	# 稀有度菱形：右上角小宝石，白/蓝/紫/橙对齐炉石心智。
	# 此前稀有度只存在于详情页文字里，卡面完全没有收集价值信号。
	_rarity_draw(s, card.rarity)

	# 名字（字高与基线统一由 _name_band 决定，插画起点用的是同一份数据）
	var band := _name_band(view_mode, size)
	var name_size := int(band["name_size"])
	var name_y := float(band["baseline"])
	if full_art:
		name_y = h - 9 * s
		name_size = maxi(11, name_size)
	# 卡名可用宽度 = 卡宽 − 左上费用圆 − 右侧攻防圈。
	#
	# 之前只扣了费用圆和内边距，算出来卡名区右端在 122，而攻防圈左缘在 101，
	# 两者重叠 21px：长一点的卡名（Armored Warrior）末端正好被攻防圆盖住，
	# 看起来像「名字被砍了一刀」。现在把攻防圈占位一并扣掉。
	var stat_reserve := 0.0
	if card.is_minion() or card.type == Enums.WEAPON:
		stat_reserve = 2.0 * clampf(11.0 * s, 9.0, 15.0) + 3.0 * s
	# 两侧各留 3*s 呼吸位，否则卡名会紧贴费用圆/攻防圆，看着像挤在一起
	var name_w := w - gem_r * 2 - 8 * s - stat_reserve - 6.0 * s
	# preview 模式（卡牌详情侧栏）不在卡面上画卡名：
	# 面板顶部已有完整标题，卡面再画一遍只会重复，
	# 而且 110~170 宽的卡面必然把「Yan Death Warrior」截成「Yan Death」，
	# 看起来像渲染错误。这里让卡面只负责插画与数值。
	# 刻字区：卡名与描述坐在一块略深的凹面上（只靠明度差，不描边）。
	# 之前名字和描述直接浮在同一片底色上，整张牌缺层次，读起来像一张印刷海报。
	if not full_art and view_mode != "board" and show_desc and view_mode != "preview":
		var plate_top := float(band["rule_y"]) + 1.5 * s
		var plate_h := h - plate_top - 3.0 * s
		if plate_h > 8.0 * s:
			if _sb_plate == null:
				_sb_plate = StyleBoxFlat.new()
				_sb_plate.anti_aliasing = true
			_sb_plate.bg_color = Color(bg.darkened(0.34), 0.62)
			_sb_plate.set_corner_radius_all(maxi(1, int(UI.R_SM * s)))
			_sb_plate.set_corner_radius_all(maxi(1, int(3 * s)))
			_sb_plate.set_border_width_all(0)
			draw_style_box(_sb_plate, Rect2(Vector2(4.5 * s, plate_top),
					Vector2(w - 9.0 * s, plate_h)))
			# 凹面上沿一条极淡亮线（受光线），不是框，只是让凹面有边
			draw_line(Vector2(7 * s, plate_top + 0.8 * s),
					Vector2(w - 7 * s, plate_top + 0.8 * s),
					Color(1, 0.95, 0.85, 0.08), maxf(1.0, s), true)

	if view_mode != "preview":
		var name_text := _fit_card_name(font, Locale.card_name(card), name_w, name_size)
		draw_string(font, Vector2(gem_r * 2 + 6 * s, name_y),
				name_text, HORIZONTAL_ALIGNMENT_CENTER,
				name_w, name_size, UI.TEXT)

	# 名字与插画之间一道极细金线：原来是硬切，看着像两张图拼起来的
	if not full_art and view_mode != "board":
		var ly := float(band["rule_y"])
		draw_line(Vector2(gem_r * 2 + 6 * s, ly), Vector2(w - 8 * s, ly),
				Color(UI.GOLD, 0.22), maxf(1.0, s))

	# 描述：高度与行数都取自 layout_box，保证不压到攻防圈
	if show_desc and view_mode != "board":
		var desc_y: float = box.desc_y
		var desc_h: float = box.desc_h
		var fs: float = box.fs
		if desc_h > 10.0:
			# 不可出的牌也要读得清规则（不可出态由下方 0.18 轻压暗表达，文字本身保持高对比）
			var desc_color := UI.TEXT_DIM
			# 行数按「实际放得下的高度」再收一次：layout 给的 lines 在小卡上
			# 可能比剩余空间高，多行文本会压过攻防圈甚至溢出卡框。
			var fits := int((desc_h) / (fs * 1.4))
			draw_multiline_string(font, Vector2(7 * s, desc_y + fs),
					Locale.card_desc(card), HORIZONTAL_ALIGNMENT_CENTER,
					w - 14 * s, int(fs), maxi(1, mini(int(box.lines), fits)), desc_color)

	# 关键词小标：挪到卡底栏（攻防圈之间），不再压在插画上挡画面。
	# 注意顺序：chip 底是近乎不透明的黑块，且与攻防圈同处卡底栏，
	# 必须画在攻防圈之前，否则会把徽章连同数字一起盖掉，只剩一圈白边。
	if (view_mode == "hand" or view_mode == "preview") and s > 0.7:
		_draw_keyword_chips(s, font)

	# 攻击 / 生命
	if card.is_minion() or card.type == Enums.WEAPON:
		var badge_r: float = box.stat_r
		var y := h - badge_r - 3 * s
		_draw_stat(font, Vector2(badge_r + 3 * s, y), badge_r, str(card.attack), UI.GOLD, s)
		var hp_col := UI.BLOOD
		var hp_text := str(card.health)
		if card.max_health > 0 and card.health < card.max_health:
			hp_text = "%d/%d" % [card.health, card.max_health]
		_draw_stat(font, Vector2(w - badge_r - 3 * s, y), badge_r, hp_text, hp_col, s)

	# 换牌页「这张会被换掉」的压暗：画在状态叠层之前，金边才不会被一起压暗
	if dimmed:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.06, 0.44))

	# 状态叠层：组合态而非互斥（C-07），选中金边 + 可目标玉角标同时可见
	if targetable:
		draw_style_box(_glow_style(UI.JADE_BRIGHT, 2.6), Rect2(Vector2.ZERO, size))
		_draw_target_reticle(s)
	if selected:
		draw_style_box(_glow_style(UI.GOLD_BRIGHT, 3.2), Rect2(Vector2.ZERO, size))
		draw_rect(Rect2(2 * s, 2 * s, w - 4 * s, 3.2 * s), Color(UI.GOLD_BRIGHT, 0.9))
	elif _hover and not targetable:
		draw_style_box(_glow_style(Color(1, 1, 1, 0.42), 1.6), Rect2(Vector2.ZERO, size))

	if not playable and view_mode == "hand":
		# 轻度压暗（0.18）提示「现在出不了」，不再盖一层 45% 黑罩把卡名/描述压糊
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.06, 0.18))
	if card.is_dormant and view_mode == "board":
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.08, 0.35))

	if locked:
		_draw_lock(s)
	if badge != "":
		_draw_badge(s, font)


## 锁链覆盖：压暗整卡，中间一把挂锁，斜向两道锁链穿过卡面。
func _draw_lock(s: float) -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.07, 0.10, 0.38))
	var steel := Color(0.74, 0.77, 0.82, 0.92)
	var lw := maxf(1.6, 2.1 * s)
	var cx := w * 0.5
	var cy := h * 0.53

	# 两道斜向锁链（先画链，锁压在最上层）。
	# 原来每道只有 5 个环、间距约 1/4 卡宽，环又画得小，实际观感是几颗
	# 散落的白圈，既不像链子，又把卡面插画挡得看不清。现在环数按卡宽
	# 自适应、环环相扣（间距≈环长），链身更细更淡，只做"不可用"的暗示。
	var chain_col := Color(steel.r, steel.g, steel.b, 0.62)
	var chain_lw := maxf(1.2, 1.4 * s)
	# 链条收在卡面中上部：底栏是名字和攻防数字，被链子横穿就全糊了。
	var top_y := h * 0.10
	var span_y := h * 0.46
	for k in 2:
		var dir := 1.0 if k == 0 else -1.0
		var rx := 5.0 * s
		var ry := 2.6 * s
		var span := w * 0.96
		# 环长 ≈ 2*rx*0.9，让它首尾相接
		var steps := maxi(7, int(span / (rx * 1.8)))
		var start := Vector2(cx - dir * span * 0.5, top_y)
		for i in range(steps):
			var f := float(i) / float(maxi(steps - 1, 1))
			var p := start + Vector2(dir * span * f, span_y * f)
			draw_polyline(_ellipse(p, rx, ry, dir * 0.72, 12), chain_col, chain_lw, true)

	# 锁体
	var body_w := 24.0 * s
	var body_h := 19.0 * s
	draw_arc(Vector2(cx, cy - body_h * 0.62), 8.2 * s, PI, TAU, 20, steel, lw, true)
	var body := Rect2(cx - body_w * 0.5, cy - body_h * 0.3, body_w, body_h)
	draw_rect(body, Color(0.07, 0.09, 0.12, 0.96))
	draw_rect(body, steel, false, lw)
	# 钥匙孔
	draw_circle(Vector2(cx, cy + body_h * 0.16), 2.3 * s, steel)
	draw_line(Vector2(cx, cy + body_h * 0.16), Vector2(cx, cy + body_h * 0.5), steel, lw)


func _ellipse(center: Vector2, rx: float, ry: float, rot: float, seg: int = 14) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(seg + 1):
		var a := TAU * float(i) / float(seg)
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry).rotated(rot))
	return pts


## 状态角标：右下角一小条，颜色区分已拥有/试用。
## 试用徽章：卡左边缘一条竖向玉色细条（顶端一个三角收口）。
##
## 原来是一枚「Trial」文字块盖在右上角，正好压在稀有度菱形上——1280 宽下
## 六列卡每张右上角都糊成一团，玩家分不清那到底是稀有度还是试用标记。
## 挪到左边缘做「书签」式标记：不占任何内容位（费用在左上 22px 内、
## 稀有度在右上），形状也跟稀有度菱形完全区分开。
func _draw_badge(s: float, font: Font) -> void:
	# 已拥有不再打标：未拥有已有「暗化+锁链」负向标记，
	# 35 张卡每张盖一个绿 tag 是重复信号，只留试用徽章。
	if badge != "trial":
		return
	var col := Color(0.36, 0.68, 0.66)
	var bw := maxf(3.0, 3.4 * s)
	var top := maxf(4.0 * s, size.y * 0.26)
	var bottom := minf(size.y - 4.0 * s, size.y * 0.62)
	var r := Rect2(Vector2(2.0 * s, top), Vector2(bw, bottom - top))
	draw_rect(r, Color(col, 0.92))
	# 顶端三角收口：一眼看出这是"挂上去的书签"，不是卡框缺了一块
	var tri := PackedVector2Array([
		Vector2(r.position.x, top - 3.2 * s),
		Vector2(r.end.x, top - 3.2 * s),
		Vector2(r.position.x + r.size.x * 0.5, top)])
	draw_colored_polygon(tri, Color(col, 0.92))


func _draw_stat(font: Font, center: Vector2, r: float, text: String, col: Color, s: float) -> void:
	draw_circle(center + Vector2(0, 1.4 * s), r + 1.0 * s, Color(0, 0, 0, 0.34))
	draw_circle(center, r, Color("#202b3b"))
	draw_arc(center, r, 0, TAU, 20, col, maxi(1, int(2.0 * s)), true)
	draw_arc(center, maxf(1.0, r - 1.8 * s), 0, TAU, 20,
			Color(col, 0.28), maxi(1, int(0.8 * s)), true)
	var fs := int(13 * s)
	if text.length() > 2:
		fs = int(9 * s)
	draw_string(font, center + Vector2(-r, fs * 0.42 + 0.5 * s), text,
			HORIZONTAL_ALIGNMENT_CENTER, r * 2, fs, col)


## 四角包铜角：只在 9-slice 角区，不污染卡面内容
func _draw_frame_corners(s: float, col: Color) -> void:
	var w := size.x
	var h := size.y
	var arm := 9.0 * s
	var inset := 4.0 * s
	var lw := maxf(1.0, 1.4 * s)
	for sx in [1.0, -1.0]:
		for sy in [1.0, -1.0]:
			var x := inset if sx > 0 else w - inset
			var y := inset if sy > 0 else h - inset
			draw_line(Vector2(x, y + sy * arm), Vector2(x, y), col, lw, true)
			draw_line(Vector2(x, y), Vector2(x + sx * arm, y), col, lw, true)
			# 角上压一颗铜铆钉：炉石那种牌框的角都不是尖的
			var rr := maxf(1.4, 2.2 * s)
			draw_circle(Vector2(x, y), rr * 1.8, Color(0.07, 0.05, 0.03, 0.9))
			draw_circle(Vector2(x, y), rr, Color(UI.GOLD_DIM, 0.85))
			draw_circle(Vector2(x - rr * 0.22, y - rr * 0.22), rr * 0.3,
					Color(1, 0.95, 0.82, 0.55))


## 可目标角标：卡牌右上/下沿的玉色准星，和选中金边可同时出现
func _draw_target_reticle(s: float) -> void:
	var c := Vector2(size.x - 9 * s, size.y - 9 * s)
	var r := 3.4 * s
	draw_circle(c, r + 2.0 * s, Color(UI.JADE_BRIGHT, 0.22))
	draw_arc(c, r, 0.0, TAU, 16, UI.JADE_BRIGHT, maxf(1.0, 1.4 * s), true)
	draw_circle(c, 1.1 * s, UI.JADE_BRIGHT)


## 关键词小标画在卡底栏：左右两个攻防圈之间居中，横排不越界就逐个排。
func _draw_keyword_chips(s: float, font: Font) -> void:
	var keys := Enums.keyword_key_list(card.keywords)
	if keys.is_empty():
		return
	var badge_r := clampf(11.0 * s, 9.0, 15.0)
	var left_limit := badge_r * 2.0 + 7.0 * s
	var right_limit := size.x - badge_r * 2.0 - 7.0 * s
	var inner := right_limit - left_limit
	if inner < 20.0 * s:
		return
	var chip_h := 11.0 * s
	var gap := 3.0 * s
	var items: Array = []
	var total := 0.0
	for k in keys:
		var text := _keyword_glyph(k)
		if text == "":
			continue
		var cw := maxf(15.0 * s,
				font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(8.5 * s)).x + 7.0 * s)
		if total + cw > inner and not items.is_empty():
			break
		items.append({"k": k, "text": text, "w": cw})
		total += cw + gap
	if items.is_empty():
		return
	total -= gap
	var x := left_limit + (inner - total) * 0.5
	var y := size.y - badge_r * 2.0 - 1.0 * s
	for it in items:
		var cw: float = it.w
		var col := _keyword_color(it.k)
		var r := Rect2(x, y, cw, chip_h)
		draw_rect(r, Color(0.04, 0.05, 0.07, 0.9))
		draw_rect(r, Color(col, 0.85), false, maxf(1.0, 0.8 * s))
		draw_string(font, Vector2(r.position.x, r.position.y + chip_h * 0.76), it.text,
				HORIZONTAL_ALIGNMENT_CENTER, cw, int(8.5 * s), col)
		x += cw + gap


## 稀有度色阶与右上角菱形绘制
## 【A11Y-2】几何二次编码：菱形数量 = 稀有度档位（1~4），色盲也能区分。
## 之前只有颜色单一菱形——三套色并存且仅颜色编码，色盲不可分。
func _rarity_draw(s: float, rarity: int) -> void:
	var col := Enums.rarity_color(rarity)
	# 菱形收到 3.4s 并贴住右上内沿：旧版 4.5s 的四颗横排在 110 宽卡上
	# 会一路排到卡名上方，和试用徽章、插画挤在一起。
	var r := 3.4 * s
	var count := clampi(rarity + 1, 1, 4)
	var step := 2.0 * r + 1.6 * s
	var total_w := step * count
	var x0 := size.x - 4.0 * s - total_w + step * 0.5
	for i in count:
		var c := Vector2(x0 + i * step, 4.0 * s + r)
		var gem := col
		# 普通档本来发白，纯白菱形在暗色牌面上像个贴纸孔；压成石色
		if rarity == 0:
			gem = Color("#cfc4ad")
		# 铜托
		var pts2 := PackedVector2Array([c + Vector2(0, -r - 1.3 * s), c + Vector2(r + 1.3 * s, 0),
				c + Vector2(0, r + 1.3 * s), c + Vector2(-r - 1.3 * s, 0)])
		draw_colored_polygon(pts2, Color(0.10, 0.07, 0.04, 0.95))
		var rim := PackedVector2Array([pts2[0], pts2[1], pts2[2], pts2[3], pts2[0]])
		draw_polyline(rim, Color(UI.GOLD_DIM, 0.75), maxf(1.0, 1.0 * s), true)
		# 宝石本体
		var pts := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0),
				c + Vector2(0, r), c + Vector2(-r, 0)])
		draw_colored_polygon(pts, gem.darkened(0.18))
		# 左上切面高光：宝石才有体积，平涂色块看着像个色标
		var hi := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0),
				c + Vector2(0, r * 0.12), c + Vector2(-r * 0.55, 0)])
		draw_colored_polygon(hi, Color(gem.lightened(0.45), 0.55))


## 关键词短徽：走 Locale 短键（中文一字徽「战嘲亡盾…」），缺 key 回落拉丁码。
## 之前直接返回 BC/TA 这类缩写，中文界面里突兀，且与详情页的中文关键词脱节。
func _keyword_glyph(k: String) -> String:
	var localized := Locale.t("game.kw_%s_short" % k, {}, "")
	if localized != "":
		return localized
	match k:
		"battlecry":
			return "BC"
		"deathrattle":
			return "DR"
		"charge":
			return "CH"
		"taunt":
			return "TA"
		"divine_shield":
			return "DS"
		"poisonous":
			return "PS"
		"windfury":
			return "WF"
		"lifesteal":
			return "LS"
		"stealth":
			return "ST"
		"inspire":
			return "IN"
		"combo":
			return "CB"
		_:
			return ""


func _keyword_color(k: String) -> Color:
	match k:
		"taunt":
			return Color("#b8a06a")
		"divine_shield":
			return Color("#d8c98a")
		"charge", "windfury":
			return Color("#c98b5a")
		"poisonous":
			return Color("#7fa36b")
		"stealth":
			return Color("#8a8fa8")
		_:
			return UI.TEXT_DIM


func _glow_style(col: Color, width: float) -> StyleBoxFlat:
	if _sb_glow == null:
		_sb_glow = StyleBoxFlat.new()
		_sb_glow.anti_aliasing = true
	_sb_glow.bg_color = Color(0, 0, 0, 0)
	_sb_glow.border_color = col
	_sb_glow.set_border_width_all(int(width))
	_sb_glow.set_corner_radius_all(int(size.x / 126.0 * 8))
	return _sb_glow
