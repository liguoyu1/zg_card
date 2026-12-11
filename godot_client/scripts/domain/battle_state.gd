## 一局对战的完整状态 + 事件流。
##
## 事件流（events）是 UI 与逻辑的唯一耦合点：引擎只往这里推「发生了什么」，
## 界面按顺序播动画。加新界面（观战、回放）不需要改引擎。
class_name BattleState
extends RefCounted

var player1: PlayerState = null
var player2: PlayerState = null

var turn_number: int = 0
var phase: int = Enums.PHASE_WAITING
var active_id: String = ""
var winner_id: String = ""
var is_draw: bool = false

var seed_value: int = 0
var id_seq: int = 0

# 「发现」三选一：待选卡（模板）、待选玩家、还需选几次
var discover_options: Array[CardData] = []
var discover_player_id: String = ""
var discover_remaining: int = 0
var discover_pool: String = "all"   # "all" | "spell"

var events: Array[Dictionary] = []


func player(pid: String) -> PlayerState:
	if player1 != null and player1.id == pid:
		return player1
	if player2 != null and player2.id == pid:
		return player2
	return null


func opponent_of(pid: String) -> PlayerState:
	if player1 != null and player1.id == pid:
		return player2
	return player1


func active_player() -> PlayerState:
	return player(active_id)


func opponent() -> PlayerState:
	return opponent_of(active_id)


func has_discover() -> bool:
	return not discover_options.is_empty()


func next_uid(base: String) -> String:
	id_seq += 1
	return "%s_%d" % [base, id_seq]


func emit(ev: Dictionary) -> void:
	events.append(ev)


func drain_events() -> Array[Dictionary]:
	var out := events.duplicate()
	events.clear()
	return out


func is_ended() -> bool:
	return phase == Enums.PHASE_ENDED
