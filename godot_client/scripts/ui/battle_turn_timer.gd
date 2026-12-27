extends Control
## 回合倒计时「特效型」计时器（2026-12-27 第五轮）
##
## 用户否掉了前两版：先是小数字，再是横贯整屏的粗金进度条——"太丑"。
## 这里换成商业卡牌 HUD 的常见形态，全部用代码自绘，不引入贴图：
##
##   ① 左侧环形沙漏：剩余时间沿圆环顺时针消耗，末端是一颗会呼吸的光点；
##   ② 环内大号秒数（描边，去底后仍读得清）；
##   ③ 右侧一条极细的流光引线：两个光块沿中线向同一方向流动，
##      表达"时间在流逝"，而不是一根实心的进度横杠；
##   ④ 最后 5 秒：环与流光转红，外圈扩散脉冲，数字呼吸。
##
## 只负责画，不认识对局规则；外部每帧调 set_state(left, budget, active)。

const RING_W := 4.5
const EDGE_PAD := 2.0
## 环可以画得比控件高：midline 行高 60，环直径 66 上下各溢出 3px 到行间缝隙里，
## 不去挤战场/手牌的高度（行高一动，手牌就没空间了）。
const MAX_R := 33.0
const FLOW_BLOCK := 12
const FLOW_STEP := 3.0

var motion_ok := true

var _left := 0.0
var _budget := 1.0
var _active := false
var _t := 0.0
var _pulse := 0.0
var _label: Label = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)
	_label = UI.label("", 31, UI.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_constant_override("outline_size", 5)
	_label.add_theme_color_override("font_color", UI.GOLD)
	_label.add_theme_color_override("font_outline_color", Color(0.03, 0.05, 0.07, 0.9))
	add_child(_label)
	_relayout()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_relayout()


func _relayout() -> void:
	if _label == null:
		return
	var r := _ring_radius()
	var w := 66.0
	_label.position = Vector2(r + EDGE_PAD - w * 0.5, 0.0)
	_label.size = Vector2(w, size.y)


func _ring_radius() -> float:
	return minf(size.y * 0.5 - EDGE_PAD, MAX_R)


func _ring_center() -> Vector2:
	return Vector2(_ring_radius() + EDGE_PAD, size.y * 0.5)


## 外部唯一入口：剩余秒数 / 本回合总秒数 / 是否轮到我方。
func set_state(left: float, budget: float, active: bool = true) -> void:
	_active = active
	_left = maxf(left, 0.0)
	_budget = maxf(budget, 1.0)
	if _label != null:
		var txt := ""
		if active and _left > 0.0:
			txt = "%ds" % int(ceil(_left))
		if _label.text != txt:
			_label.text = txt
		_label.add_theme_color_override("font_color", _tone())
		if not active or _left > 5.0:
			_label.modulate.a = 1.0
	queue_redraw()


func clear() -> void:
	set_state(0.0, 1.0, false)


func _tone() -> Color:
	if _left <= 5.0:
		return UI.BLOOD
	if _left <= 10.0:
		return Color("#f3bd52")
	return UI.GOLD


func _process(delta: float) -> void:
	if not motion_ok:
		queue_redraw()
		return
	_t += delta
	if _t > 600.0:
		_t -= 600.0
	_pulse += delta * 6.2
	if _active and _left > 0.0 and _left <= 5.0 and _label != null:
		_label.modulate.a = 0.55 + 0.45 * absf(sin(_pulse))
	queue_redraw()


func _draw() -> void:
	if size.y < 8.0:
		return
	var c := _ring_center()
	var r := _ring_radius()
	var tone := _tone()
	var ratio := 1.0
	if _active and _budget > 0.0:
		ratio = clampf(_left / _budget, 0.0, 1.0)

	# 环底：极淡的白，只负责暗示"这里有一圈表盘"
	draw_arc(c, r, 0.0, TAU, 64, Color(tone, 0.13 if _active else 0.07), RING_W, true)
	# 外发光：让圆环有一点"点燃"的体积，而不是一根纯几何的线
	if _active:
		draw_arc(c, r + 1.5, 0.0, TAU, 64, Color(tone, 0.10 + 0.05 * sin(_pulse * 0.4)), RING_W + 2.0, true)

	if _active and ratio > 0.0005:
		var a0 := -PI * 0.5
		var a1 := a0 + TAU * ratio
		# 主弧
		draw_arc(c, r, a0, a1, 64, tone, RING_W, true)
		# 末端光点 + 呼吸光晕（只有"现在还在走"的端点才亮）
		var tip := c + Vector2(cos(a1), sin(a1)) * r
		draw_circle(tip, RING_W + 1.2, tone)
		var halo := 0.22 + 0.18 * (0.5 + 0.5 * sin(_pulse * 0.55))
		draw_circle(tip, 10.5, Color(tone, halo * 0.55))
		# 起点缺口只在已经走动时出现；满环时画缺口会被看成"环没画完"
		if ratio < 0.995:
			draw_arc(c, r, a0 - 0.10, a0, 16, Color(0.04, 0.06, 0.09, 0.55), RING_W + 1.0, true)

	# 最后 5 秒：向外的扩散脉冲，像引信烧到指尖
	if _active and _left <= 5.0 and _left > 0.0 and motion_ok:
		var k := fmod(_pulse * 0.9, TAU) / TAU
		draw_arc(c, r + 2.0 + 9.0 * k, 0.0, TAU, 48, Color(UI.BLOOD, 0.40 * (1.0 - k)), 2.0, true)

	_draw_flow(c, r, tone)


## 右侧流光引线：底是一条几乎看不见的细线，上面两个光块同向流动。
## 这样"长"是拉长的方向感，而不是一根实心横杠的重量。
func _draw_flow(c: Vector2, r: float, tone: Color) -> void:
	var x0 := c.x + r + 14.0
	var x1 := size.x - 6.0
	var span := x1 - x0
	if span < 40.0:
		return
	var y := size.y * 0.5

	# 底线：两端渐隐
	var seg := 40
	for i in seg:
		var t0 := float(i) / float(seg)
		var t1 := float(i + 1) / float(seg)
		var a := 0.20 * (1.0 - absf(t0 * 2.0 - 1.0))
		var rail := tone if _active else Color(1, 1, 1, 1)
		draw_line(Vector2(lerpf(x0, x1, t0), y), Vector2(lerpf(x0, x1, t1), y),
				Color(rail, a), 1.2)

	# 刻度：10 个小点，让这条线读起来像"刻度尺"而不是进度条
	for i in range(1, 10):
		var tx := lerpf(x0, x1, float(i) / 10.0)
		draw_circle(Vector2(tx, y), 1.4, Color(tone if _active else Color(1, 1, 1, 1), 0.20))

	# 流动光块：两个，相位错开半个周期
	var speed := 0.34 if _active else 0.12
	var col := tone if _active else Color(1, 1, 1, 0.6)
	for k in 2:
		var ph := fmod(_t * speed + float(k) * 0.5, 1.0)
		var cx := lerpf(x0, x1, ph)
		for i in range(-FLOW_BLOCK, FLOW_BLOCK + 1):
			var px := cx + float(i) * FLOW_STEP
			if px < x0 or px > x1:
				continue
			var d := float(i) * FLOW_STEP
			var a := 0.95 * exp(-d * d / 900.0)
			if not _active:
				a *= 0.45
			draw_line(Vector2(px, y), Vector2(minf(px + FLOW_STEP, x1), y), Color(col, a), 2.4)
