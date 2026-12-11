## Roguelite 服务——路径生成 + 征途生命周期，与 Flutter `roguelite_service.dart` 同规则。
##
## 规则（照抄源实现，不要自行"优化"）：
##   • 每章分 2 段，每段 6 个任务 = 5 普通关 + 1 首领关（段 0 取 0..5，段 1 取 5..11）
##   • 第 1 层与最后 1 层只有战斗节点；中间层固定 1 个战斗节点 + 1 个随机节点（休息 / 商店各 50%）
##   • 起始血量 30，失败上限 3 次，商店单价 10 金币，休息回 10 血
##   • 战斗奖励从「同学派随从」里随机 3 张三选一；商店从全卡池随机 3 张
class_name RogueliteService
extends RefCounted

const SHOP_PRICE := 10
const REST_HEAL := 10
const START_HP := 30
const MAX_FAILS := 3

var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


## 生成征途路径：返回 Array[Array[Dictionary]]
func generate_path(chapter_id: String, segment: int) -> Array:
	var layers: Array = []
	var ch := MetaDefs.chapter(chapter_id)
	if ch.is_empty():
		return layers
	var missions: Array = ch["missions"]
	var start_idx := 0 if segment == 0 else 5
	var picked: Array = []
	for i in 6:
		var idx := start_idx + i
		if idx < missions.size():
			picked.append(missions[idx])
	if picked.is_empty():
		return layers

	var node_no := 0
	for i in picked.size():
		var m: Array = picked[i]
		var mid := str(m[0])
		var is_boss := bool(m[6]) if m.size() > 6 else false
		var layer_nodes: Array = []
		if i == 0 or is_boss:
			layer_nodes.append(_node(node_no, RogueliteRun.TYPE_BOSS if is_boss else RogueliteRun.TYPE_BATTLE,
					mid, "adventure.mission.%s.name" % mid,
					"adventure.mission.%s.desc" % mid, layers.size()))
			node_no += 1
		else:
			layer_nodes.append(_node(node_no, RogueliteRun.TYPE_BATTLE, mid,
					"adventure.mission.%s.name" % mid,
					"adventure.mission.%s.desc" % mid, layers.size()))
			node_no += 1
			if _rng.randf() < 0.5:
				layer_nodes.append(_node(node_no, RogueliteRun.TYPE_REST, mid + "_rest",
						"roguelite.rest_title", "roguelite.rest_desc", layers.size()))
			else:
				layer_nodes.append(_node(node_no, RogueliteRun.TYPE_SHOP, mid + "_shop",
						"roguelite.shop_title", "roguelite.shop_desc", layers.size()))
			node_no += 1
		layers.append(layer_nodes)
	return layers


func _node(no: int, type: String, mission_id: String, title_key: String,
		desc_key: String, layer: int) -> Dictionary:
	return {
		"id": "n%d" % no,
		"type": type,
		"mission_id": mission_id,
		"title": Locale.t(title_key, {}, mission_id),
		"desc": Locale.t(desc_key, {}, ""),
		"layer": layer,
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