class_name RankAvatar
extends Control

## 段位头像框：段位不靠一行小字说明，而是画在头像外圈上——
## 青铜暖棕、白银冷银、黄金暖金、钻石冰蓝、传说赤金。玩家扫一眼边框就知道
## 对手什么水平；具体段位名、胜点、场次这些读数收进点头像弹出的资料卡里。
##
## 画法：深色圆底 + 两层金属线（亮边 + 暗边）+ 顶部一道弧面高光，做成徽章质感，
## 不是把一个 CircleShape 描个色那么简单。传说段额外加外发光与四枚尖角。

const TIER_ORDER := ["bronze", "silver", "gold", "diamond", "legend"]

var text := "Z"
var rank_id := ""
var glyph_px := 20
## 自选头像（可选）：玩家挑了英雄头像就画图，没挑才回落到名字首字。
## 图必须是预先裁好的圆形 PNG（assets/art/avatars/），这样运行时不用遮罩 shader。
var avatar_tex: Texture2D = null


static func tier_of(id: String) -> String:
	var low := id.to_lower()
	for t in TIER_ORDER:
		if low.begins_with(t):
			return t
	return "bronze"


## 主色：金属的高光面
static func tier_color(tier: String) -> Color:
	match tier:
		"silver":
			return Color("#dfe6ee")
		"gold":
			return Color("#eccb74")
		"diamond":
			return Color("#9fd0ea")
		"legend":
			return Color("#f2a94e")
		_:
			return Color("#c98a52")


## 暗部：同色相的深色，用来画内圈与金属厚度
static func tier_shadow(tier: String) -> Color:
	match tier:
		"silver":
			return Color("#6d7783")
		"gold":
			return Color("#8a6a24")
		"diamond":
			return Color("#3d6a86")
		"legend":
			return Color("#8c4a12")
		_:
			return Color("#6b4222")


static func tier_label_key(tier: String) -> String:
	return "rank.tier.%s" % tier


## 段位显示名：段位名（本地化）+ 罗马数字小段，例如 Silver III / 白银 III
static func rank_label(rank_id_in: String) -> String:
	var tier := tier_of(rank_id_in)
	var base := Locale.t(tier_label_key(tier), {}, tier.capitalize())
	var rest := rank_id_in.to_lower().substr(tier.length())
	if rest.is_empty():
		return base
	var roman := ["", "I", "II", "III", "IV", "V"]
	var idx := int(rest)
	if idx >= 0 and idx < roman.size() and idx > 0:
		return "%s %s" % [base, roman[idx]]
	return base


func setup(letter: String, rank: String, px: int = 20, tex: Texture2D = null) -> void:
	text = letter
	rank_id = rank
	glyph_px = px
	avatar_tex = tex
	queue_redraw()


func _draw() -> void:
	var px := minf(size.x, size.y)
	if px <= 2.0:
		return
	var c := Vector2(size.x * 0.5, size.y * 0.5)
	var r := px * 0.5
	var tier := tier_of(rank_id)
	var lit := tier_color(tier)
	var deep := tier_shadow(tier)

	# 传说：先铺一层外发光，边界糊开，看着像有光从背后透出来
	if tier == "legend":
		draw_circle(c, r, Color(lit.r, lit.g, lit.b, 0.10))
		draw_circle(c, r - 1.0, Color(lit.r, lit.g, lit.b, 0.16))

	# 头像底盘：偏黑的暖灰，保证任何背景图上首字都读得出来
	draw_circle(c, r - 2.5, Color(0.055, 0.048, 0.042, 0.92))

	var lw := maxf(2.4, px * 0.055)

	# 自选头像：预裁好的圆形 PNG 正好落在底盘圆内、金属外圈里侧，
	# 边缘被外圈两道弧线压住，看着像镶进框里而不是贴上去的。
	if avatar_tex != null:
		var ri := r - lw - 1.8
		draw_texture_rect(avatar_tex,
				Rect2(c - Vector2(ri, ri), Vector2(ri, ri) * 2.0), false)

	# 外圈：亮面 3px + 内圈暗面 1.4px，形成金属的双线厚度
	draw_arc(c, r - lw * 0.5, 0.0, TAU, 56, deep, lw + 1.2, true)
	draw_arc(c, r - lw * 0.5, 0.0, TAU, 56, lit, lw, true)
	draw_arc(c, r - lw - 1.2, 0.0, TAU, 56, Color(deep.r, deep.g, deep.b, 0.75), 1.2, true)

	# 顶部弧面高光：只画上面 70°，像光从左上打到金属圈上
	draw_arc(c, r - lw * 0.5, -PI * 0.86, -PI * 0.14, 24,
			Color(1, 1, 1, 0.30), maxf(1.0, lw * 0.42), true)

	# 四枚尖角：传说段才有，一眼把最高段和钻石分开
	if tier == "legend":
		for i in 4:
			var a := PI * 0.5 * float(i) - PI * 0.5
			var tip := c + Vector2(cos(a), sin(a)) * (r + 2.0)
			var l := c + Vector2(cos(a - 0.16), sin(a - 0.16)) * (r - 4.0)
			var rr := c + Vector2(cos(a + 0.16), sin(a + 0.16)) * (r - 4.0)
			draw_colored_polygon(PackedVector2Array([l, tip, rr]), lit)

	# 首字：只在没有自选头像时出现
	if avatar_tex != null:
		return
	var font := UI.title_font()
	var fs := clampi(glyph_px, 8, int(px * 0.62))
	var sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	draw_string(font, Vector2(c.x - sz.x * 0.5, c.y + font.get_ascent(fs) * 0.5 - fs * 0.06),
			text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, lit.lerp(Color.WHITE, 0.35))