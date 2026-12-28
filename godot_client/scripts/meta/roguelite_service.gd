## Roguelite 服务——路径生成 + 征途生命周期，与 Flutter `roguelite_service.dart` 同规则。
##
## 规则（照抄源实现，不要自行"优化"）：
##   • 每章分 2 段，每段 6 个任务 = 5 普通关 + 1 首领关（段 0 取 0..5，段 1 取 5..11）
##   • 第 1 层与最后 1 层只有战斗节点；中间层固定 1 个战斗节点 + 1 个随机节点（休息 / 商店各 50%）
##   • 起始血量 30，失败上限 3 次，商店单价 10 金币，休息回 10 血
##   • 战斗奖励从「同学派随从」里随机 3 张三选一；商店从全卡池随机 3 张
class_name RogueliteService
extends RefCounted

## 奇遇节点直接给的金币
const EVENT_GOLD := 25
const SHOP_PRICE := 10
const REST_HEAL := 10
const START_HP := 30
const MAX_FAILS := 3

var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


## 生成征途路径：返回 Array[Array[Dictionary]]
##
## 拓扑结构（一层只走一条，同层其它节点变成「已错过」）：
##   · 首层：单场战斗
##   · 中间层：两选一 —— 主线战斗 vs（支线战斗 / 休整 / 集市），随机；
##     少量层只给单场战斗（独木桥），让「能选」和「不能选」在同一张图上看得出区别
##   · 末层：单场首领战，前置指向上一层全部节点
## 每个节点都带 parents（上一层可选入口），UI 靠它画连线并判断能不能进。
## 生成一段征途的路线拓扑。
##
## 密度按成熟 roguelite 的节奏来（Slay the Spire 那种）：
##   起点单点 → 「两条战斗路」与「两种补给」交替 → 首领前再给一次补给 → 首领
## 每层只能挑一个点，所以战斗层是「打哪一关」，补给层是「补血还是花钱/换卡」。
## 节点数大约是关卡数的两倍，一屏横向排开才有真正的地图感。
func generate_path(chapter_id: String, segment: int) -> Array:
	var layers: Array = []
	var ch := MetaDefs.chapter(chapter_id)
	if ch.is_empty():
		return layers
	var missions: Array = ch["missions"]
	var start_idx := 0 if segment == 0 else 5

	# 本段主线（跳过标记为首领的那一关，首领单独收尾）
	var queue: Array = []
	for i in 6:
		var idx := start_idx + i
		if idx >= missions.size():
			break
		var mm: Array = missions[idx]
		if mm.size() > 6 and bool(mm[6]):
			continue
		queue.append(mm)
	if queue.is_empty():
		return layers

	# 首领：本段里带 boss 标记的关卡
	var boss: Array = []
	for i in range(start_idx, missions.size()):
		var bm: Array = missions[i]
		if bm.size() > 6 and bool(bm[6]):
			boss = bm
			break

	# 支线池：本段之外的非首领关卡，用来做第二条战斗路
	var side_pool: Array = []
	for i in missions.size():
		if i >= start_idx and i < start_idx + 6:
			continue
		var sm: Array = missions[i]
		if sm.size() > 6 and bool(sm[6]):
			continue
		side_pool.append(sm)
	side_pool.shuffle()

	var node_no := 0
	var supply_kinds := [RogueliteRun.TYPE_REST, RogueliteRun.TYPE_SHOP, RogueliteRun.TYPE_EVENT]
	var supply_i := 0

	# 起点：一个单点战斗
	var first: Array = queue.pop_front()
	layers.append([_node(node_no, RogueliteRun.TYPE_BATTLE, str(first[0]),
			"adventure.mission.%s.name" % str(first[0]),
			"adventure.mission.%s.desc" % str(first[0]), 0, [])])
	node_no += 1

	var battle_turn := true
	while not queue.is_empty() or battle_turn:
		var layer_idx := layers.size()
		var nodes: Array = []
		if battle_turn:
			if queue.is_empty():
				break
			var m1: Array = queue.pop_front()
			nodes.append(_node(node_no, RogueliteRun.TYPE_BATTLE, str(m1[0]),
					"adventure.mission.%s.name" % str(m1[0]),
					"adventure.mission.%s.desc" % str(m1[0]), layer_idx, []))
			node_no += 1
			# 第二条路：优先支线关卡，没有就用下一关主线，保证真的是「二选一」
			var second: Array = []
			var side := false
			if not side_pool.is_empty():
				second = side_pool.pop_front()
				side = true
			elif not queue.is_empty():
				second = queue.pop_front()
			if not second.is_empty():
				nodes.append(_node(node_no, RogueliteRun.TYPE_BATTLE, str(second[0]),
						"adventure.mission.%s.name" % str(second[0]),
						"adventure.mission.%s.desc" % str(second[0]), layer_idx, [], side))
				node_no += 1
		else:
			# 两种补给并排：补血 / 集市 / 奇遇轮着来
			for k in 2:
				var t := str(supply_kinds[(supply_i + k) % supply_kinds.size()])
				nodes.append(_supply(node_no, t, layer_idx))
				node_no += 1
			supply_i += 2
		layers.append(nodes)
		battle_turn = not battle_turn

	# 首领前再给一层补给，让玩家有机会补血再打 boss
	if not layers.is_empty():
		var pre: Array = []
		for k in 2:
			var t := str(supply_kinds[(supply_i + k) % supply_kinds.size()])
			pre.append(_supply(node_no, t, layers.size()))
			node_no += 1
		layers.append(pre)

	if not boss.is_empty():
		layers.append([_node(node_no, RogueliteRun.TYPE_BOSS, str(boss[0]),
				"adventure.mission.%s.name" % str(boss[0]),
				"adventure.mission.%s.desc" % str(boss[0]), layers.size(), [])])

	_link_parents(layers)
	return layers


## 相邻层连线：每个节点连上一层的「就近」节点。
## 全连会织成一张面条图；只连相邻的，才看得出哪几条是并行的路。
func _link_parents(layers: Array) -> void:
	for li in range(1, layers.size()):
		var prev: Array = layers[li - 1]
		var cur: Array = layers[li]
		var p_count := prev.size()
		var c_count := cur.size()
		for j in c_count:
			var from := int(floor(float(j) * float(p_count) / float(c_count)))
			var to := int(ceil(float(j + 1) * float(p_count) / float(c_count))) - 1
			to = clampi(to, from, p_count - 1)
			var par: Array = []
			for k in range(from, to + 1):
				par.append(str(prev[k]["id"]))
			cur[j]["parents"] = par


func _supply(no: int, type: String, layer: int) -> Dictionary:
	var title_key := "roguelite.rest_title"
	var desc_key := "roguelite.rest_desc"
	match type:
		RogueliteRun.TYPE_SHOP:
			title_key = "roguelite.shop_title"
			desc_key = "roguelite.shop_desc"
		RogueliteRun.TYPE_EVENT:
			title_key = "roguelite.event_title"
			desc_key = "roguelite.event_desc"
	return _node(no, type, "%s_%d" % [type, no], title_key, desc_key, layer, [])


func _node(no: int, type: String, mission_id: String, title_key: String,
		desc_key: String, layer: int, parents: Array = [], side: bool = false) -> Dictionary:
	return {
		"id": "n%d" % no,
		"type": type,
		"mission_id": mission_id,
		"title": Locale.t(title_key, {}, mission_id),
		"desc": Locale.t(desc_key, {}, ""),
		"layer": layer,
		"parents": parents.duplicate(),
		"side": side,
	}


func start_run(hero_id: String, chapter_id: String, segment: int = 0) -> RogueliteRun:
	var run := RogueliteRun.new()
	run.hero_id = hero_id
	run.chapter_id = chapter_id
	run.segment = segment
	run.layers = generate_path(chapter_id, segment)
	var flat: Array = []
	for layer in run.layers:
		for n in layer:
			flat.append(n)
	run.all_nodes = flat
	run.current_node_id = str(flat[0]["id"]) if not flat.is_empty() else ""
	run.current_hp = START_HP
	run.max_hp = START_HP
	run.max_fails = MAX_FAILS
	return run


func next_layer_nodes(run: RogueliteRun) -> Array:
	var nxt := run.current_layer + 1
	if nxt >= run.layers.size():
		return []
	return run.layers[nxt]


## 奖励池：同学派随从；owner 为空则全池
func random_reward_cards(owner: String = "", count: int = 3) -> Array:
	var pool: Array = []
	for c in Database.all_cards():
		if c.type != Enums.MINION:
			continue
		if owner != "" and c.owner != owner:
			continue
		pool.append(c)
	if pool.is_empty():
		return []
	pool.shuffle()
	return pool.slice(0, mini(count, pool.size()))


## 把卡牌奖励并入牌组：先给每张牌一个唯一 uid，避免同名卡在牌库里 uid 冲突
static func deck_with_temp(base: Array, temp_ids: Array) -> Array:
	var out: Array = base.duplicate()
	for i in temp_ids.size():
		var c := Database.make_card(str(temp_ids[i]))
		if c == null:
			continue
		c.uid = "%s_t%d" % [c.base_id, i]
		out.append(c)
	return out