## 背景：水彩战场大图（assets/ui/bg_battlefield.webp）+ 压暗层 + 轻微暗角。
##
## 图是 MediaForge 生成的低饱和水彩战场，铺满整屏（cover 裁切）；上面压一层
## 竖向墨色渐变，保证浅色文字在小屏和大屏上都读得清。没有图时退回手绘墨团。
class_name Backdrop
extends Control

const BG_PATH := "res://assets/ui/bg_battlefield.webp"

var _blots: Array[Dictionary] = []
var _tex: Texture2D = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if ResourceLoader.exists(BG_PATH):
		var res := ResourceLoader.load(BG_PATH)
		if res is Texture2D:
			_tex = res as Texture2D
	if _tex == null:
		_build_blots()
		resized.connect(_build_blots)


func _build_blots() -> void:
	_blots.clear()
	var rng := Rng.new(20261209)
	var size := get_rect().size
	if size.x < 8.0:
		size = Vector2(1280, 720)
	for i in 9:
		_blots.append({
			"pos": Vector2(rng.next_float() * size.x, size.y * (0.15 + rng.next_float() * 0.9)),
			"r": size.x * (0.08 + rng.next_float() * 0.22),
			"a": 0.02 + rng.next_float() * 0.035,
		})
	queue_redraw()


func _draw() -> void:
	var size := get_rect().size
	if size.x < 8.0:
		return
	if _tex != null:
		_draw_cover(size)
	else:
		_draw_ink_fallback(size)
	_draw_scrim(size)


func _draw_cover(size: Vector2) -> void:
	var tex_size := _tex.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return
	var scale := maxf(size.x / tex_size.x, size.y / tex_size.y)
	var draw_size := tex_size * scale
	var offset := (size - draw_size) * 0.5
	# 轻微冷调：让生成图更接近墨色底，不抢前景文字
	draw_texture_rect(_tex, Rect2(offset, draw_size), false, Color(0.94, 0.96, 1.02, 1.0))


func _draw_ink_fallback(size: Vector2) -> void:
	var bands := 32
	for i in bands:
		var t := float(i) / float(bands)
		var c := UI.INK.lerp(UI.INK_2.lightened(0.18), t * 0.9)
		c.a = 1.0
		draw_rect(Rect2(0, size.y * t, size.x, size.y / bands + 1), c)
	for blot in _blots:
		draw_circle(blot["pos"], blot["r"], Color(0.45, 0.55, 0.75, float(blot["a"])))


## 竖向压暗：顶部深、中部略透（露出画面）、底部最深（手牌/按钮区）
func _draw_scrim(size: Vector2) -> void:
	var bands := 40
	for i in bands:
		var t := float(i) / float(bands)
		var a := lerpf(0.80, 0.42, t) if t < 0.5 else lerpf(0.42, 0.93, (t - 0.5) * 2.0)
		draw_rect(Rect2(0, size.y * t, size.x, size.y / bands + 1), Color(0.02, 0.03, 0.05, a))
	# 左右暗角
	var edge := size.x * 0.16
	for i in 12:
		var w := edge / 12.0
		var a := lerpf(0.34, 0.0, float(i) / 12.0)
		draw_rect(Rect2(w * i, 0, w, size.y), Color(0, 0, 0, a))
		draw_rect(Rect2(size.x - w * (i + 1), 0, w, size.y), Color(0, 0, 0, a))