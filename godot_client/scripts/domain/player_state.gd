## 一方玩家的对局状态（手牌 / 牌库 / 战场 / 武器 / 资源）。
class_name PlayerState
extends RefCounted

var id: String = ""
var hero: HeroData = null
var health: int = 30
var armor: int = 0
var mana: int = 0
var max_mana: int = 0
var spell_power: int = 0
var fatigue: int = 0

var hand: Array[CardData] = []
var deck: Array[CardData] = []
var board: Array[CardData] = []
var weapon: CardData = null

var hero_immune_turns: int = 0
var hero_power_used: bool = false
var pending_death_uids: Array[String] = []


static func create(pid: String, hero_data: HeroData) -> PlayerState:
	var p := PlayerState.new()
	p.id = pid
	p.hero = hero_data
	p.health = hero_data.health if hero_data != null else 30
	p.mana = 1
	p.max_mana = 1
	return p


func is_dead() -> bool:
	return health <= 0


func is_board_full() -> bool:
	return board.size() >= BattleRules.MAX_BOARD


func hand_card(index: int) -> CardData:
	if index < 0 or index >= hand.size():
		return null
	return hand[index]


func find_in_hand(uid: String) -> CardData:
	for c in hand:
		if c.uid == uid:
			return c
	return null


func find_in_board(uid: String) -> CardData:
	for c in board:
		if c.uid == uid:
			return c
	return null


func board_index(uid: String) -> int:
	for i in board.size():
		if board[i].uid == uid:
			return i
	return -1


func remove_from_hand(uid: String) -> CardData:
	for i in hand.size():
		if hand[i].uid == uid:
			return hand.pop_at(i)
	return null


func remove_from_board(uid: String) -> CardData:
	var idx := board_index(uid)
	if idx < 0:
		return null
	return board.pop_at(idx)


## 抽一张牌；牌库空则吃疲劳伤害。返回抽到的牌（或 null）。
func draw_one() -> CardData:
	if deck.is_empty():
		fatigue += 1
		take_hero_damage(fatigue, true)
		return null
	var card: CardData = deck.pop_front()
	if hand.size() < BattleRules.MAX_HAND:
		hand.append(card)
		return card
	return null


## 英雄受伤：护甲先吸收，再扣血。ignore_armor 用于疲劳等「真实伤害」。
func take_hero_damage(amount: int, ignore_armor: bool = false) -> int:
	if amount <= 0:
		return 0
	var left := amount
	if not ignore_armor and armor > 0:
		var absorbed := mini(armor, left)
		armor -= absorbed
		left -= absorbed
	if left > 0:
		health -= left
	return left


func heal_hero(amount: int, cap: int) -> int:
	var before := health
	health = mini(health + amount, cap)
	return health - before


func strongest_minion() -> CardData:
	if board.is_empty():
		return null
	var best: CardData = board[0]
	for c in board:
		if c.weight() > best.weight():
			best = c
	return best


func taunts() -> Array[CardData]:
	var out: Array[CardData] = []
	for c in board:
		if c.has(Enums.TAUNT):
			out.append(c)
	return out
