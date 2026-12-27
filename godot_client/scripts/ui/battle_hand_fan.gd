## 手牌扇形排布容器（对照炉石/ Marvel Snap 的手牌处理）。
##
## 旧实现把手牌塞进 ScrollContainer + HBox，张数一多就靠 `_hand_cap_for`
## 把牌从 126×203 压到 83×134 —— 牌一小，插画被挤成邮票、描述糊成一团，
## 这正是「卡图看不见」的根因。成熟卡牌的做法相反：**牌尺寸不缩**，
## 张数多时让相邻牌重叠（扇形），选中那张再抬起来。
##
## 这里只做几何：牌宽由外部给定（固定值），本容器按「总宽放不下就重叠」算出
## 每张的 x。高度由父级（底部行的可用高）决定，牌在纵向居中。
extends Control

## 牌与牌之间的最小间隙（不重叠时）
const GAP := 6.0
## 允许的最大重叠比例：再多就认不出牌面了，宁可让最外侧一张略微出界
const MAX_OVERLAP_RATIO := 0.62

var card_w: float = 126.0
var card_h: float = 203.0
## 当前被抬起（选中/悬停）的牌，排布时给它更高 z_index
var lifted: CardView = null

var _step := 0.0
## 视觉居中补偿：手牌区右侧有左下角英雄块占位时，把整排牌往左推半个英雄块宽，
## 让 4~6 张这种「铺得开」的手牌回到屏幕视觉中心；张数多到铺满时自动退回 0。
var center_bias: float = 0.0
## 选中牌的上浮比例：用户要求「高出其他牌 10% 牌高左右」，配合 CardView 的金边高亮，
## 一眼就能看出当前点的是哪一张。
const LIFT_RATIO := 0.10


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		layout_cards()


func set_card_size(w: float, h: float) -> void:
	card_w = w
	card_h = h
	layout_cards()


## 设置/取消被抬起的牌（选中态）。传 null 即全部落回基线。
func set_lifted(cv: CardView) -> void:
	if lifted == cv:
		return
	lifted = cv
	layout_cards()


## 逐张排 x：优先「不重叠铺开」，放不下才按比例收间距。
func layout_cards() -> void:
	var cards: Array[CardView] = []
	for c in get_children():
		if c is CardView and (c as CardView).visible:
			cards.append(c as CardView)
	var n := cards.size()
	if n == 0:
		return
	# 张数少时间距拉大（3 张时 18px），手感更舒展；张数多时收紧并允许重叠
	var gap := 18.0 if n <= 4 else (12.0 if n <= 6 else GAP)
	var avail := maxf(size.x, 1.0)
	var step := card_w + gap
	var total := card_w + step * float(n - 1)
	if total > avail and n > 1:
		step = (avail - card_w) / float(n - 1)
		# 重叠下限：相邻牌至少露出 38% 宽度，否则看不出是哪张
		var min_step := card_w * (1.0 - MAX_OVERLAP_RATIO)
		if step < min_step:
			step = min_step
	_step = step
	var span := card_w + step * float(n - 1)
	var x0 := (avail - span) * 0.5
	if span > avail:
		x0 = 0.0
	elif center_bias > 0.0:
		# 只补可用空间允许的偏移量，绝不把最左边一张推出容器
		x0 -= minf(center_bias, x0)
	var y := (size.y - card_h) * 0.5
	var lift_off := card_h * LIFT_RATIO
	for i in n:
		var cv := cards[i]
		# 选中那张整张上浮 10% 牌高（容器不裁剪，允许露出到手牌带上方）
		var up := lift_off if cv == lifted else 0.0
		cv.position = Vector2(x0 + step * float(i), y - up)
		cv.size = Vector2(card_w, card_h)
		cv.custom_minimum_size = Vector2(card_w, card_h)
		cv.pivot_offset = Vector2(card_w, card_h) * 0.5
		# 右侧牌压在左侧牌之上（炉石同款），选中那张永远最上
		cv.z_index = 200 if cv == lifted else i
		cv.queue_redraw()
