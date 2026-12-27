## 线条图标：所有入口图标都现画，不用位图。
##
## 起因是 1024 的水彩小图缩到 22px 后全糊成色块（用户看到的"方块/水滴/竖条"），
## 改成 24×24 网格上的矢量描边：任意 DPI 都锐利，颜色跟着主题走，
## 也省掉十几张 webp 的加载与解码。
class_name IconPainter
extends RefCounted

const BOX := 24.0


## 入口名 → 绘制名。数据表里沿用了旧的位图名（i_battlepass / i_transactions 等），
## 不归一化就会落到默认分支，画成一个方框（用户看到的"乱码图标"）。
static func kind_of(name: String) -> String:
	var k := name.trim_prefix("i_")
	match k:
		"battlepass", "battle_pass", "passbook":
			return "pass"
		"transactions", "transaction", "history", "record", "ledger":
			return "records"
		"cards", "card_library", "library":
			return "collection"
		"leaderboard", "ranking", "ladder":
			return "rank"
		"gear", "preferences":
			return "settings"
	return k


## 在 rect 内居中画一个图标；color 是线色
static func draw_icon(ci: CanvasItem, kind: String, rect: Rect2, color: Color, width: float = 1.7) -> void:
	var s: float = minf(rect.size.x, rect.size.y)
	if s <= 1.0:
		return
	var origin: Vector2 = rect.position + (rect.size - Vector2(s, s)) * 0.5
	var k: float = s / BOX
	var pts := _paths(kind_of(kind))

	# 局部 0..24 坐标 → 屏幕坐标
	var to_world := func(q: Vector2) -> Vector2:
		return origin + q * k

	for entry in pts:
		var cmd: String = entry[0]
		var data: Array = entry[1]
		match cmd:
			"l":
				ci.draw_line(to_world.call(data[0]), to_world.call(data[1]), color, width, true)
			"p":
				var pa := PackedVector2Array()
				for q in data:
					pa.append(to_world.call(q))
				ci.draw_polyline(pa, color, width, true)
			"c":
				# 圆：data = [圆心, 半径, 起始角, 结束角, 段数]
				ci.draw_arc(to_world.call(data[0]), float(data[1]) * k,
						float(data[2]), float(data[3]), int(data[4]), color, width, true)
			"d":
				# 实心圆点：data = [圆心, 半径]
				ci.draw_circle(to_world.call(data[0]), float(data[1]) * k, color)
			"r":
				# 矩形：data = [左上, 尺寸]
				var tl: Vector2 = to_world.call(data[0])
				ci.draw_rect(Rect2(tl, Vector2(data[1]) * k), color, false, width)


## 每个图标的路径表，坐标基于 24×24
static func _paths(kind: String) -> Array:
	match kind:
		"home":
			# 屋顶 + 墙体 + 门
			return [
				["p", [Vector2(3, 11), Vector2(12, 4), Vector2(21, 11)]],
				["p", [Vector2(6, 11), Vector2(6, 20), Vector2(18, 20), Vector2(18, 11)]],
				["p", [Vector2(10, 20), Vector2(10, 15), Vector2(14, 15), Vector2(14, 20)]],
			]
		"adventure":
			return [
				["l", [Vector2(7, 4), Vector2(7, 20)]],
				["p", [Vector2(7, 5), Vector2(18, 5), Vector2(15, 9), Vector2(18, 13),
						Vector2(7, 13), Vector2(7, 5)]],
			]
		"training":
			return [
				["c", [Vector2(12, 12), 7.2, 0.0, TAU, 40]],
				["c", [Vector2(12, 12), 3.4, 0.0, TAU, 24]],
				["d", [Vector2(12, 12), 1.1]],
			]
		"deck":
			return [
				["p", [Vector2(4, 8), Vector2(13, 8), Vector2(13, 20), Vector2(4, 20), Vector2(4, 8)]],
				["l", [Vector2(16, 5), Vector2(20, 5)]],
				["l", [Vector2(16, 5), Vector2(16, 17)]],
				["l", [Vector2(16, 17), Vector2(9, 17)]],
				["l", [Vector2(7, 12), Vector2(10, 12)]],
			]
		"collection":
			return [
				["p", [Vector2(5, 4), Vector2(19, 4), Vector2(19, 20), Vector2(5, 20), Vector2(5, 4)]],
				["l", [Vector2(9, 4), Vector2(9, 20)]],
				["l", [Vector2(12, 9), Vector2(16, 9)]],
				["l", [Vector2(12, 13), Vector2(16, 13)]],
			]
		"shop":
			return [
				["p", [Vector2(8, 9), Vector2(9, 7), Vector2(15, 7), Vector2(16, 9),
						Vector2(19, 15), Vector2(17, 20), Vector2(7, 20), Vector2(5, 15),
						Vector2(8, 9)]],
				["l", [Vector2(9, 7), Vector2(10.5, 4)]],
				["l", [Vector2(15, 7), Vector2(13.5, 4)]],
				["l", [Vector2(10.5, 4), Vector2(13.5, 4)]],
			]
		"quests":
			return [
				["p", [Vector2(7, 6), Vector2(19, 6), Vector2(19, 18), Vector2(7, 18), Vector2(7, 6)]],
				["c", [Vector2(7, 6), 2.4, PI, TAU, 14]],
				["c", [Vector2(7, 18), 2.4, 0.0, PI, 14]],
				["l", [Vector2(11, 10), Vector2(16, 10)]],
				["l", [Vector2(11, 14), Vector2(16, 14)]],
			]
		"achievements":
			return [
				["p", [Vector2(8, 5), Vector2(16, 5), Vector2(15, 12), Vector2(9, 12), Vector2(8, 5)]],
				["c", [Vector2(7, 8), 2.4, PI * 0.5, PI * 1.5, 16]],
				["c", [Vector2(17, 8), 2.4, -PI * 0.5, PI * 0.5, 16]],
				["l", [Vector2(12, 12), Vector2(12, 16)]],
				["l", [Vector2(10, 16), Vector2(14, 16)]],
				["l", [Vector2(8, 20), Vector2(16, 20)]],
			]
		"pass":
			return [
				["p", [Vector2(4, 8), Vector2(20, 8), Vector2(20, 16), Vector2(4, 16), Vector2(4, 8)]],
				["l", [Vector2(9, 8), Vector2(9, 11)]],
				["l", [Vector2(9, 13), Vector2(9, 16)]],
				["l", [Vector2(12, 11), Vector2(17, 11)]],
				["l", [Vector2(12, 14), Vector2(15, 14)]],
			]
		"rank":
			return [
				["l", [Vector2(6, 20), Vector2(18, 20)]],
				["r", [Vector2(7, 13), Vector2(3, 7)]],
				["r", [Vector2(11, 9), Vector2(3, 11)]],
				["r", [Vector2(15, 15), Vector2(3, 5)]],
			]
		"records":
			return [
				["p", [Vector2(6, 4), Vector2(18, 4), Vector2(18, 19), Vector2(15, 17),
						Vector2(12, 19), Vector2(9, 17), Vector2(6, 19), Vector2(6, 4)]],
				["l", [Vector2(9, 9), Vector2(15, 9)]],
				["l", [Vector2(9, 13), Vector2(15, 13)]],
			]
		"battle":
			return [
				["l", [Vector2(5, 19), Vector2(17, 7)]],
				["l", [Vector2(19, 19), Vector2(7, 7)]],
				["l", [Vector2(17, 7), Vector2(14, 7)]],
				["l", [Vector2(7, 7), Vector2(10, 7)]],
				["l", [Vector2(5, 19), Vector2(5, 16)]],
				["l", [Vector2(19, 19), Vector2(19, 16)]],
			]
		"online":
			return [
				["c", [Vector2(8, 12), 3.2, 0.0, TAU, 20]],
				["c", [Vector2(16, 12), 3.2, 0.0, TAU, 20]],
				["l", [Vector2(11.4, 12), Vector2(12.6, 12)]],
			]
		"arrow_right":
			return [
				["l", [Vector2(6, 12), Vector2(17, 12)]],
				["p", [Vector2(13, 8), Vector2(17, 12), Vector2(13, 16)]],
			]
		"more":
			# 三点横排：与顶栏其他线条图标同线宽/同网格
			return [
				["d", [Vector2(5.5, 12), 1.85]],
				["d", [Vector2(12, 12), 1.85]],
				["d", [Vector2(18.5, 12), 1.85]],
			]
		"settings":
			var out: Array = [["c", [Vector2(12, 12), 4.4, 0.0, TAU, 24]]]
			for i in 8:
				var a := TAU * float(i) / 8.0
				out.append(["l", [Vector2(12, 12) + Vector2(cos(a), sin(a)) * 6.4,
						Vector2(12, 12) + Vector2(cos(a), sin(a)) * 8.6]])
			return out
		"lang":
			return [
				["c", [Vector2(12, 12), 7.4, 0.0, TAU, 32]],
				["l", [Vector2(4.6, 12), Vector2(19.4, 12)]],
				["c", [Vector2(12, 12), 7.4, -PI * 0.5, PI * 0.5, 20]],
				["c", [Vector2(12, 12), 7.4, PI * 0.5, PI * 1.5, 20]],
			]
		"sword":
			# 主行动「对战」：斜置长剑 + 十字护手
			return [
				["l", [Vector2(5, 19), Vector2(18, 6)]],
				["p", [Vector2(18, 6), Vector2(18, 10)]],
				["l", [Vector2(14, 6), Vector2(18, 6)]],
				["l", [Vector2(6, 13), Vector2(11, 18)]],
				["d", [Vector2(4.5, 19.5), 1.5]],
			]
		"link":
			# 联机 PK：两枚链环相扣
			return [
				["c", [Vector2(9, 12), 3.8, 0.0, TAU, 24]],
				["c", [Vector2(15, 12), 3.8, 0.0, TAU, 24]],
				["l", [Vector2(10.4, 12), Vector2(13.6, 12)]],
			]
		"close":
			return [
				["l", [Vector2(6, 6), Vector2(18, 18)]],
				["l", [Vector2(18, 6), Vector2(6, 18)]],
			]
		"check":
			return [
				["p", [Vector2(4, 12.5), Vector2(9.5, 18), Vector2(20, 6)]],
			]
		"bell":
			# 公告铃：钟身折线 + 底沿横线 + 钟舌
			return [
				["p", [Vector2(6, 16), Vector2(7, 13), Vector2(7, 10),
						Vector2(8, 7.5), Vector2(10, 5.5), Vector2(12, 5),
						Vector2(14, 5.5), Vector2(16, 7.5), Vector2(17, 10),
						Vector2(17, 13), Vector2(18, 16), Vector2(6, 16)]],
				["l", [Vector2(10, 19), Vector2(14, 19)]],
			]
		"coin":
			# 金币：双环 + 方孔。单环加方孔会被读成「@」，双环一眼就是铜钱
			return [
				["c", [Vector2(12, 12), 8.8, 0.0, TAU, 44]],
				["c", [Vector2(12, 12), 6.6, 0.0, TAU, 36]],
				["r", [Vector2(9.7, 9.7), Vector2(4.6, 4.6)]],
			]
		"gem":
			# 钻石：菱形宝石 + 腰线 + 两道冠部切面
			return [
				["p", [Vector2(12, 3.6), Vector2(19.6, 9.6), Vector2(12, 20.4),
						Vector2(4.4, 9.6), Vector2(12, 3.6)]],
				["l", [Vector2(4.4, 9.6), Vector2(19.6, 9.6)]],
				["l", [Vector2(12, 3.6), Vector2(8.8, 9.6)]],
				["l", [Vector2(12, 3.6), Vector2(15.2, 9.6)]],
				["l", [Vector2(8.8, 9.6), Vector2(12, 20.4)]],
				["l", [Vector2(15.2, 9.6), Vector2(12, 20.4)]],
			]
		"plus":
			return [
				["l", [Vector2(12, 5), Vector2(12, 19)]],
				["l", [Vector2(5, 12), Vector2(19, 12)]],
			]
		"back":
			return [
				["p", [Vector2(14, 5), Vector2(7, 12), Vector2(14, 19)]],
			]
		"lock":
			return [
				["r", [Vector2(6, 11), Vector2(12, 9)]],
				["c", [Vector2(12, 10.5), 3.2, PI, TAU, 18]],
				["d", [Vector2(12, 15), 1.0]],
			]
		"gift":
			return [
				["r", [Vector2(5, 10), Vector2(14, 10)]],
				["l", [Vector2(4, 7), Vector2(20, 7)]],
				["l", [Vector2(12, 7), Vector2(12, 20)]],
				["c", [Vector2(9, 5), 2.0, PI, TAU, 14]],
				["c", [Vector2(15, 5), 2.0, PI, TAU, 14]],
			]
		"exit":
			# 门框 + 向外箭头：通用「退出应用」语义
			return [
				["l", [Vector2(10, 4), Vector2(5, 4), Vector2(5, 20), Vector2(10, 20)]],
				["l", [Vector2(11, 12), Vector2(20, 12)]],
				["l", [Vector2(16, 8), Vector2(20, 12)]],
				["l", [Vector2(16, 16), Vector2(20, 12)]],
			]
		_:
			# 未知名字不画方框（方框会被误读成乱码），留空由调用方给文字兜底
			return []
