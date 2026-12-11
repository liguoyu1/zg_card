## 卡背绘制：全套矢量画法，26 宽也能读、160 宽也不糊。
## 只用 draw_* 接口，不加载任何贴图——卡背属于「程序化纹样」而不是美术素材。
class_name CardBackArt


static func draw(ci: CanvasItem, r: Rect2, id: String) -> void:
	var sp := CardBackDefs.spec(id)
	var s := maxf(r.size.x / 26.0, 0.55)
	var base := Color(str(sp["base"]))
	var deep := Color(str(sp["deep"]))
	var accent := Color(str(sp["accent"]))
	var pattern := str(sp["pattern"])

	# 外层深边 + 内层底色
	_box(ci, r, deep, 4.0 * s, Color(accent, 0.50), maxf(1.0, 1.0 * s))
	var inner := r.grow(-2.2 * s)
	_box(ci, inner, base, 3.0 * s, Color(accent, 0.22), maxf(0.8, 0.7 * s))

	# 上浅下深，模拟纸面/绢面受光
	for i in range(4):
		var t := float(i) / 4.0
		ci.draw_rect(Rect2(inner.position.x, inner.position.y + inner.size.y * t,
				inner.size.x, inner.size.y / 4.0 + 1.0), Color(deep, 0.09 + 0.10 * t))

	match pattern:
		"fret":
			_fret(ci, inner, s, accent)
		"grid":
			_grid(ci, inner, s, accent)
		"diag":
			_diag(ci, inner, s, accent)
		"ink":
			_ink(ci, inner, s, accent)
		"mount":
			_mount(ci, inner, s, accent)
		_:
			_cloud(ci, inner, s, accent)

	# 中央纹章：所有卡背统一，小尺寸下也能一眼认出是同一套设计语言
	var c := r.get_center()
	var rad := minf(r.size.x * 0.27, r.size.y * 0.20)
	ci.draw_circle(c, rad, Color(base.lightened(0.16), 0.6))
	ci.draw_arc(c, rad, 0, TAU, 24, Color(accent, 0.62), maxf(0.8, 0.9 * s), true)
	var dm := rad * 0.58
	ci.draw_colored_polygon(PackedVector2Array([
		c + Vector2(0, -dm), c + Vector2(dm * 0.72, 0),
		c + Vector2(0, dm), c + Vector2(-dm * 0.72, 0)]), Color(accent, 0.55))

	ci.draw_rect(inner.grow(-1.6 * s), Color(accent, 0.16), false, maxf(0.6, 0.6 * s))


static func _box(ci: CanvasItem, r: Rect2, bg: Color, radius: float,
		border: Color, bw: float) -> void:
	var sb := StyleBoxFlat.new()
	sb.anti_aliasing = true
	sb.bg_color = bg
	sb.set_corner_radius_all(int(radius))
	sb.set_border_width_all(int(maxf(1.0, bw)))
	sb.border_color = border
	ci.draw_style_box(sb, r)


## 云纹：三条正弦横纹
static func _cloud(ci: CanvasItem, r: Rect2, s: float, col: Color) -> void:
	for row in 3:
		var y := r.position.y + r.size.y * (0.26 + 0.23 * row)
		var pts := PackedVector2Array()
		var n := 14
		for i in range(n + 1):
			var t := float(i) / float(n)
			pts.append(Vector2(r.position.x + r.size.x * t,
					y + sin(t * TAU) * 1.5 * s))
		ci.draw_polyline(pts, Color(col, 0.14 + 0.05 * row), maxf(0.6, 0.7 * s), true)


## 回纹：四角 L 形折线
static func _fret(ci: CanvasItem, r: Rect2, s: float, col: Color) -> void:
	var m := 3.6 * s
	var seg := 4.2 * s
	var w := maxf(0.6, 0.9 * s)
	for cx in [0, 1]:
		for cy in [0, 1]:
			var x := r.position.x + (m if cx == 0 else r.size.x - m)
			var y := r.position.y + (m if cy == 0 else r.size.y - m)
			var dx := 1.0 if cx == 0 else -1.0
			var dy := 1.0 if cy == 0 else -1.0
			var a := Color(col, 0.32)
			ci.draw_line(Vector2(x, y + dy * seg), Vector2(x, y), a, w)
			ci.draw_line(Vector2(x, y), Vector2(x + dx * seg, y), a, w)
			ci.draw_line(Vector2(x + dx * seg, y), Vector2(x + dx * seg, y + dy * seg * 0.5), a, w)


## 方格：细网
static func _grid(ci: CanvasItem, r: Rect2, s: float, col: Color) -> void:
	var step := 5.0 * s
	var a := Color(col, 0.13)
	var w := maxf(0.5, 0.5 * s)
	var y := r.position.y + step
	while y < r.end.y - step * 0.5:
		ci.draw_line(Vector2(r.position.x + 2.0 * s, y), Vector2(r.end.x - 2.0 * s, y), a, w)
		y += step
	var x := r.position.x + step
	while x < r.end.x - step * 0.5:
		ci.draw_line(Vector2(x, r.position.y + 2.0 * s), Vector2(x, r.end.y - 2.0 * s), a, w)
		x += step


## 斜纹：单向 45°
static func _diag(ci: CanvasItem, r: Rect2, s: float, col: Color) -> void:
	var step := 4.5 * s
	var a := Color(col, 0.16)
	var w := maxf(0.5, 0.6 * s)
	var x := r.position.x - r.size.y
	while x < r.end.x:
		var p1 := Vector2(x, r.end.y)
		var p2 := Vector2(x + r.size.y, r.position.y)
		ci.draw_line(p1, p2, a, w)
		x += step


## 墨点：确定性伪随机，避免每帧重绘时闪动
static func _ink(ci: CanvasItem, r: Rect2, s: float, col: Color) -> void:
	for i in range(12):
		var fx := absf(fmod(sin(float(i) * 12.9898) * 43758.5453, 1.0))
		var fy := absf(fmod(sin(float(i) * 78.233) * 12345.6789, 1.0))
		var rr := (0.5 + 1.6 * fx) * s
		ci.draw_circle(Vector2(r.position.x + fx * r.size.x,
				r.position.y + fy * r.size.y), rr, Color(col, 0.09 + 0.06 * fy))


## 山形：三层叠峰，素绢款用
static func _mount(ci: CanvasItem, r: Rect2, s: float, col: Color) -> void:
	for row in 2:
		var y0 := r.position.y + r.size.y * (0.46 + 0.20 * row)
		var pts := PackedVector2Array()
		pts.append(Vector2(r.position.x + 1.5 * s, y0))
		var peaks := 3
		var step := (r.size.x - 3.0 * s) / float(peaks)
		for i in range(peaks):
			var px := r.position.x + 1.5 * s + step * (float(i) + 0.5)
			pts.append(Vector2(px, y0 - (7.0 + 2.0 * row) * s))
			pts.append(Vector2(r.position.x + 1.5 * s + step * float(i + 1), y0))
		ci.draw_polyline(pts, Color(col, 0.20 - 0.06 * row), maxf(0.6, 0.8 * s), true)