## 手牌排布容器：斗地主式动态叠放（2026-12-27 第七轮）
##
## 演进：最早是 ScrollContainer + HBox，张数一多就把牌缩成 83×134（卡图看不见）；
## 上一版改成「牌不缩、放不下才重叠」，但在 1222px 宽的手牌带上 10 张 126 宽的牌
## 几何上根本放得下，所以永远不叠——用户要的是**斗地主那种一层压一层的叠放手感**，
## 不是「放不下才叠」。
##
## 现在按张数分档主动叠放（露出宽度随张数递减），并保留两个手感细节：
##   ① 选中/按下某张时，那张上浮 10% 牌高，**右侧的牌整体让开**，
##      像斗地主把牌抽出来看一眼；
##   ② 牌一侧始终露出「费用角标 + 名字」的那一条，叠着也认得出是哪张。
extends Control

## 牌与牌之间的最小间隙（并排不重叠时）
const GAP := 18.0
## 重叠下限：相邻牌至少露出 28% 宽度，再窄就只剩一条色带、认不出牌了
const MIN_REVEAL := 0.28
## 选中牌的上浮比例：用户要求「高出其他牌 10% 牌高左右」
const LIFT_RATIO := 0.10
## 抽出让位：选中某张后，它右边的牌整体右移这么多牌宽，露出被选中的整张
const DRAW_ASIDE := 0.34

var card_w: float = 126.0
var card_h: float = 203.0
## 当前被抬起（选中/悬停）的牌
var lifted: CardView = null
## 视觉居中补偿：手牌区右侧有左下角英雄块占位时，把整排往左推半个英雄块宽
var center_bias: float = 0.0

var _step := 0.0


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


## 张数 → 允许的单张露出比例上限。张数越多叠得越紧，但绝不小于 MIN_REVEAL。
func _reveal_cap(n: int) -> float:
	if n <= 4:
		return 1.0
	if n <= 6:
		return 0.80
	if n <= 9:
		return 0.62
	if n <= 12:
		return 0.45
	return 0.34


func layout_cards() -> void:
	var cards: Array[CardView] = []
	for c in get_children():
		if c is CardView and (c as CardView).visible:
			cards.append(c as CardView)
	var n := cards.size()
	if n == 0:
		return
	# 右端预留：用户要求手牌右侧至少空出一张牌宽（不贴到 HUD 按钮、也给抽出让位留余地）
	var reserve := card_w
	var avail := maxf(size.x - reserve, card_w + 1.0)

	# 目标步距：先按张数档位取「露出比例」，再用可用宽度收一次，最后托住下限
	var cap := _reveal_cap(n)
	var step := card_w * cap + (GAP if cap >= 1.0 else 0.0)
	if n > 1:
		var fit := (avail - card_w) / float(n - 1)
		if step > fit:
			step = fit
		step = maxf(step, card_w * MIN_REVEAL)
	_step = step

	var span := card_w + step * float(n - 1)
	var x0 := (avail - span) * 0.5
	if span > avail:
		# 张数太多、叠到下限仍放不下：从左边贴边排，向右吃掉预留（容器不裁剪）
		x0 = 0.0
	elif center_bias > 0.0:
		x0 -= minf(center_bias, x0)

	var y := (size.y - card_h) * 0.5
	var lift_off := card_h * LIFT_RATIO
	var lifted_i := -1
	if lifted != null:
		lifted_i = cards.find(lifted)
	var aside := card_w * DRAW_ASIDE if lifted_i >= 0 else 0.0

	for i in n:
		var cv := cards[i]
		var up := lift_off if i == lifted_i else 0.0
		# 让位：被选中那张右边的牌整体右移，把这张牌完整露出来
		var shift := aside if (lifted_i >= 0 and i > lifted_i) else 0.0
		cv.position = Vector2(x0 + step * float(i) + shift, y - up)
		cv.size = Vector2(card_w, card_h)
		cv.custom_minimum_size = Vector2(card_w, card_h)
		cv.pivot_offset = Vector2(card_w, card_h) * 0.5
		# 右侧牌压在左侧牌之上（斗地主同款），选中那张永远最上
		cv.z_index = 200 if i == lifted_i else i
		cv.queue_redraw()
