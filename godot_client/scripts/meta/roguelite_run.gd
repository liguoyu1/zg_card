## 征途状态（Roguelite Run）——与 Flutter `lib/domain/models/roguelite_run.dart` 同构。
##
## 一个「征途」是一次从章节入口走到 Boss 的连续流程：途中在分叉处选战斗 / 休息 / 商店，
## 血量在节点之间延续，失败三次才逼玩家选择结束或复活。
##
## 节点用 Dictionary 表示，键固定为 id / type / mission_id / title / desc / layer，
## 好处是存档可以直接 JSON.stringify，不必再写一遍序列化代码。
class_name RogueliteRun
extends RefCounted

const TYPE_BATTLE := "battle"
const TYPE_BOSS := "boss"
const TYPE_REST := "rest"
const TYPE_SHOP := "shop"
const TYPE_EVENT := "event"

const RESULT_ACTIVE := "active"
const RESULT_WON := "won"
const RESULT_LOST := "lost"

var hero_id: String = ""
var chapter_id: String = ""
var segment: int = 0
var current_hp: int = 30
var max_hp: int = 30
var gold: int = 0
var current_layer: int = 0
var current_node_id: String = ""
## 每层只能走一个节点：layer -> node_id。走通的那条路会在拓扑图上保持金色，
## 同层另一个节点变「已错过」。老存档没有这个字段，读档时按 current_node_id 反推。
var chosen: Dictionary = {}
var all_nodes: Array = []
var layers: Array = []
var temp_deck: Array = []
var result: String = RESULT_ACTIVE
var fail_count: int = 0
var max_fails: int = 3


func is_active() -> bool:
	return result == RESULT_ACTIVE


func current_node() -> Dictionary:
	for n in all_nodes:
		if str(n["id"]) == current_node_id:
			return n
	return {}


## 拓扑规则：一层只走一条。能进的节点必须
##   ① 在下一层（layer == current_layer + 1），或当前层还没做选择；
##   ② 它的前置节点里包含你已经走过的那一个（parents 为空视为无条件）。
func can_access_node(n: Dictionary) -> bool:
	if not is_active():
		return false
	var layer := int(n["layer"])
	if is_resolved(layer):
		return false
	if layer != current_layer and layer != current_layer + 1:
		return false
	var parents: Array = n.get("parents", [])
	if parents.is_empty():
		return true
	var prev := chosen_id(layer - 1)
	if prev == "":
		return true
	return parents.has(prev)


func is_resolved(layer: int) -> bool:
	return chosen.has(layer)


func chosen_id(layer: int) -> String:
	return str(chosen.get(layer, ""))


## 进入节点 = 做了选择：同层其它节点此后再也进不去
func resolve_node(n: Dictionary) -> void:
	var layer := int(n["layer"])
	if not chosen.has(layer):
		chosen[layer] = str(n["id"])


## 战败重打：把这一层的选择撤回，否则失败后连自己刚打的那一关都点不了
func unresolve(layer: int) -> void:
	chosen.erase(layer)


func enter_node(n: Dictionary) -> void:
	current_node_id = str(n["id"])
	resolve_node(n)
	if int(n["layer"]) > current_layer:
		current_layer = int(n["layer"])


func apply_battle_result(remaining_hp: int, gold_earned: int, new_cards: Array = []) -> void:
	current_hp = remaining_hp
	gold += gold_earned
	for c in new_cards:
		temp_deck.append(c)
	if current_hp <= 0:
		current_hp = 0
		# 血量归零不等于征途结束：还有复活的余地，交给页面判断失败次数
		if result == RESULT_ACTIVE:
			result = RESULT_ACTIVE


## 休息：回 10 点血，不超过上限
func rest() -> void:
	current_hp = clampi(current_hp + 10, 0, max_hp)


func is_last_layer() -> bool:
	if layers.is_empty():
		return false
	return current_layer >= layers.size() - 1


func to_dict() -> Dictionary:
	return {
		"hero_id": hero_id,
		"chapter_id": chapter_id,
		"segment": segment,
		"current_hp": current_hp,
		"max_hp": max_hp,
		"gold": gold,
		"current_layer": current_layer,
		"current_node_id": current_node_id,
		"chosen": chosen,
		"all_nodes": all_nodes,
		"layers": layers,
		"temp_deck": temp_deck,
		"result": result,
		"fail_count": fail_count,
		"max_fails": max_fails,
	}


static func from_dict(d: Dictionary) -> RogueliteRun:
	var r := RogueliteRun.new()
	r.hero_id = str(d.get("hero_id", ""))
	r.chapter_id = str(d.get("chapter_id", ""))
	r.segment = int(d.get("segment", 0))
	r.current_hp = int(d.get("current_hp", 30))
	r.max_hp = int(d.get("max_hp", 30))
	r.gold = int(d.get("gold", 0))
	r.current_layer = int(d.get("current_layer", 0))
	r.current_node_id = str(d.get("current_node_id", ""))
	var had_chosen := d.has("chosen")
	r.chosen = d.get("chosen", {})
	r.all_nodes = d.get("all_nodes", [])
	if not had_chosen:
		# 老存档没有「每层选了一条」这个概念：当前所在层记成当前节点，
		# 更早的层各记第一个节点，这样拓扑图上会连出一条完整的金色来路，
		# 而不是上面几层全是「未解锁」。注意必须在 all_nodes 赋值之后跑。
		for n in r.all_nodes:
			var nl := int(n.get("layer", 0))
			if nl > r.current_layer:
				continue
			if nl == r.current_layer and str(n.get("id", "")) != r.current_node_id:
				continue
			if not r.chosen.has(nl):
				r.chosen[nl] = str(n.get("id", ""))
	r.layers = d.get("layers", [])
	r.temp_deck = d.get("temp_deck", [])
	r.result = str(d.get("result", RESULT_ACTIVE))
	r.fail_count = int(d.get("fail_count", 0))
	r.max_fails = int(d.get("max_fails", 3))
	return r