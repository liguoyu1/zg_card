extends Control
## 回合倒计时：分阶段「引信」计时器（2026-12-27 第六轮）
##
## 上一版是纯几何金环 + 白线，用户判定"动态效果和游戏整体不搭配，阶段也太少"。
## 这一版按战国水墨的调子重画，并把倒计时拆成 5 个阶段，每阶段有独立的
## 颜色、呼吸频率、流动速度、余烬量与脉冲表现：
##
##   阶 1（>75%）   铜金静燃   —— 环安静，末端一点火星，几乎不流动
##   阶 2（75~50%） 金转暖     —— 火星呼吸变快，轨道上出现慢速流光
##   阶 3（50~25%） 琥珀       —— 流光加快，环末端开始掉余烬
##   阶 4（25~13%） 朱红       —— 外圈脉冲扩散，刻度开始闪，数字轻微呼吸
##   阶 5（<13%）   血色       —— 脉冲急促、余烬变密、数字呼吸 + 环体震颤
##
## 每阶切换的瞬间打一次亮环（_flash 衰减），让"进入下一阶段"可被感知。
## 全部代码自绘，不依赖贴图；只负责画，不认识对局规则。

const RING_W := 4.5
const EDGE_PAD := 2.0
## 环可以画得比控件高：midline 行高 60，环直径 66 上下各溢出 3px 到行间缝隙里，
## 不去挤战场/手牌的高度（行高一动，手牌就没空间了）。
const MAX_R := 33.0
const FLOW_STEP := 3.0
const TICKS := 10

## 阶段基色：铜金 → 暖金 → 琥珀 → 朱红 → 血
const TONE := [
	Color("#d8b473"),
	Color("#e2a95c"),
	Color("#e0913f"),
	Color("#d96a3c"),
	Color("#e0574a"),
]
## 阶段阈值（剩余比例，从高到低）
const GATE := [0.75, 0.5, 0.25, 0.13]

var motion_ok := true

var _left := 0.0
var _budget := 1.0
var _active := false
var _stage := 1
var _flash := 0.0
var _t := 0.0
var _pulse := 0.0
var _label: Label = null
var _label_x := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)
	_label = UI.label("", 31, TONE[0], HORIZONTAL_ALIGNMENT_CENTER)
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_constant_override("outline_size", 5)
	_label.add_theme_color_override("font_outline_color", Color(0.03, 0.05, 0.07, 0.9))
	add_child(_label)
	_relayout()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_relayout()


func _relayout() -> void:
	if _label == null:
		return
	var w := 66.0
	_label_x = _ring_radius() + EDGE_PAD - w * 0.5
	_label.position = Vector2(_label_x, 0.0)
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
	var st := _stage_of(_ratio())
	if st != _stage:
		# 换阶段时打一次亮环，让"进入下一阶段"这件事被看见
		if active and _left > 0.0:
			_flash = 1.0
		_stage = st
	if _label != null:
		var txt := ""
		if active and _left > 0.0:
			txt = "%ds" % int(ceil(_left))
		if _label.text != txt:
			_label.text = txt
		_label.add_theme_color_override("font_color", _tone())
	queue_redraw()


func clear() -> void:
	_left = 0.0
	_active = false
	_stage = 1
	_flash = 0.0
	if _label != null:
		_label.text = ""
		_label.modulate.a = 1.0
		_label.position = Vector2(_label_x, 0.0)
	queue_redraw()


func _ratio() -> float:
	if not _active or _budget <= 0.0:
		return 1.0
	return clampf(_left / _budget, 0.0, 1.0)


func _stage_of(ratio: float) -> int:
	if not _active:
		return 1
	if ratio > GATE[0]:
		return 1
	if ratio > GATE[1]:
		return 2
	if ratio > GATE[2]:
		return 3
	if ratio > GATE[3]:
		return 4
	return 5


func _tone() -> Color:
	return TONE[clampi(_stage - 1, 0, TONE.size() - 1)]


## 各阶段的动效强度（0=静，1=最急）
func _heat() -> float:
	return float(_stage - 1) / 4.0


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash = maxf(_flash - delta * 2.2, 0.0)
	if not motion_ok:
		queue_redraw()
		return
	_t += delta
	if _t > 600.0:
		_t -= 600.0
	# 阶段越高，呼吸越快
	_pulse += delta * (2.4 + 5.2 * _heat())
	if _label != null:
		if _active and _stage >= 5 and _left > 0.0:
			# 最后一阶：数字呼吸 + 极轻的横向震颤
			_label.modulate.a = 0.62 + 0.38 * absf(sin(_pulse * 0.9))
			_label.position = Vector2(_label_x + sin(_pulse * 2.7) * 0.9, 0.0)
		elif _active and _stage == 4 and _left > 0.0:
			_label.modulate.a = 0.80 + 0.20 * absf(sin(_pulse * 0.7))
			_label.position = Vector2(_label_x, 0.0)
		else:
			_label.modulate.a = 1.0
			_label.position = Vector2(_label_x, 0.0)
	queue_redraw()


func _draw() -> void:
	if size.y < 8.0:
		return
	var c := _ring_center()
	var r := _ring_radius()
	var tone := _tone()
	var heat := _heat()
	var ratio := _ratio()

	# 环底座：中性极淡的白，保证任何阶段都看得见"表盘"轮廓。
	# 上一版用同色底，5 秒时整圈几乎消失，读起来像"环没画完"。
	draw_arc(c, r, 0.0, TAU, 72, Color(1, 1, 1, 0.13 if _active else 0.07), RING_W, true)

	# 外圈细饰线：铜环的第二道，跟着阶段变亮、变呼吸
	var outer_a := 0.10 + 0.10 * heat + 0.05 * sin(_pulse * 0.5)
	draw_arc(c, r + 4.0, 0.0, TAU, 72, Color(tone, outer_a if _active else 0.05), 1.2, true)

	var jitter := Vector2.ZERO
	if _active and _stage >= 5:
		jitter = Vector2(sin(_pulse * 3.7), cos(_pulse * 4.3)) * 0.7
	var cc := c + jitter

	if _active and ratio > 0.0005:
		var a0 := -PI * 0.5
		var a1 := a0 + TAU * ratio
		draw_arc(cc, r, a0, a1, 72, tone, RING_W, true)
		# 末端火星：主点 + 沿弧回退的三颗渐隐火星（像引信头在烧）
		for i in 4:
			var back := float(i) * 0.055
			var ang := a1 - back
			var rad := RING_W * (1.0 - float(i) * 0.22)
			var a := 0.95 - float(i) * 0.24
			var p := cc + Vector2(cos(ang), sin(ang)) * r
			draw_circle(p, rad, Color(tone.lightened(0.12), a))
		# 火星光晕
		var tip := cc + Vector2(cos(a1), sin(a1)) * r
		var halo := 0.16 + 0.10 * heat + 0.10 * (0.5 + 0.5 * sin(_pulse))
		draw_circle(tip, 11.0 + 3.0 * heat, Color(tone, halo * 0.55))
		# 阶段切换的一次亮环
		if _flash > 0.0:
			draw_arc(cc, r, 0.0, TAU, 72, Color(tone.lightened(0.25), 0.42 * _flash), RING_W + 3.0, true)
		if ratio < 0.995:
			draw_arc(cc, r, a0 - 0.10, a0, 16, Color(0.04, 0.06, 0.09, 0.55), RING_W + 1.0, true)

	# 阶 4/5：向外扩散的脉冲圈，越高越急
	if _active and _stage >= 4 and _left > 0.0 and motion_ok:
		var waves := 1 if _stage == 4 else 2
		for w in waves:
			var k := fmod(_pulse * (0.55 + 0.35 * heat) + float(w) * 0.5, 1.0)
			draw_arc(cc, r + 2.0 + 11.0 * k, 0.0, TAU, 48,
					Color(tone, (0.34 - 0.10 * heat) * (1.0 - k)), 1.6, true)

	_draw_flow(cc, r, tone, heat)
	_draw_embers(cc, r, tone, heat)


## 右侧引线：刻度 + 流光 +（高阶段）火星余烬
func _draw_flow(c: Vector2, r: float, tone: Color, heat: float) -> void:
	var x0 := c.x + r + 14.0
	var x1 := size.x - 6.0
	var span := x1 - x0
	if span < 40.0:
		return
	var y := size.y * 0.5

	# 底线：两端渐隐，颜色跟阶段走
	var seg := 40
	for i in seg:
		var t0 := float(i) / float(seg)
		var t1 := float(i + 1) / float(seg)
		var a := (0.10 + 0.10 * heat) * (1.0 - absf(t0 * 2.0 - 1.0))
		draw_line(Vector2(lerpf(x0, x1, t0), y), Vector2(lerpf(x0, x1, t1), y),
				Color(tone, a if _active else 0.06), 1.2)

	# 刻度：短竖线，阶 4 起开始闪
	for i in range(1, TICKS):
		var tx := lerpf(x0, x1, float(i) / float(TICKS))
		var base := 0.16 + 0.12 * heat
		var flick := 0.0
		if _active and _stage >= 4:
			flick = 0.22 * maxf(0.0, sin(_pulse * 1.7 + float(i) * 1.3))
		var hh := 2.6 + 2.4 * heat
		draw_line(Vector2(tx, y - hh), Vector2(tx, y + hh),
				Color(tone, (base + flick) if _active else 0.10), 1.0)

	# 流光：阶 1 只在起点留一点微光，阶 5 拖尾最长最快
	if not _active:
		return
	var speed := 0.08 + 0.62 * heat
	var trail := 6.0 + 9.0 * heat
	var peak := 0.50 + 0.42 * heat
	var blocks := 1 if _stage == 1 else 2
	for k in blocks:
		var ph := fmod(_t * speed + float(k) * 0.5, 1.0)
		var cx := lerpf(x0, x1, ph)
		var n := int(trail)
		for i in range(-n, n + 1):
			var px := cx + float(i) * FLOW_STEP
			if px < x0 or px > x1:
				continue
			var d := float(i) * FLOW_STEP
			var a := peak * exp(-d * d / (110.0 + 260.0 * heat))
			draw_line(Vector2(px, y), Vector2(minf(px + FLOW_STEP, x1), y),
					Color(tone.lightened(0.18), a), 1.6 + 0.9 * heat)


## 余烬：阶 3 起从环末端与轨道上方飘起的小火星，纯数学绘制
func _draw_embers(c: Vector2, r: float, tone: Color, heat: float) -> void:
	if not _active or _stage < 3 or not motion_ok:
		return
	var count := 3 if _stage == 3 else (5 if _stage == 4 else 7)
	var rise := 16.0 + 14.0 * heat
	for i in count:
		var seed := float(i) * 1.618
		var life := fmod(_t * (0.35 + 0.25 * heat) + seed * 0.37, 1.0)
		var ang := -PI * 0.5 + TAU * _ratio() + seed * 0.9
		var rad := r + 2.0 + 10.0 * life
		var pos := c + Vector2(cos(ang), sin(ang)) * rad
		pos.y -= rise * life * 0.9
		pos.x += sin(_t * 1.6 + seed) * 3.0 * life
		var a := (1.0 - life) * (0.34 + 0.26 * heat)
		var size_px := 1.6 + 1.2 * (1.0 - life)
		draw_circle(pos, size_px, Color(Color("#ffd39a").lerp(tone, 0.35), a))
