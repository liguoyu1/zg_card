## 规则常量与纯判定函数（无副作用，可单独测）。
class_name BattleRules
extends RefCounted

const MAX_HAND := 10
const MAX_BOARD := 7
const INITIAL_HEALTH := 30
const INITIAL_HAND := 4
const MAX_MANA := 10
const HERO_POWER_COST := 2
const HEAL_CAP := 40          # 治疗上限：初始生命 + 10


static func can_play_card(state: BattleState, player: PlayerState, card: CardData) -> bool:
	if card == null:
		return false
	if card.cost > player.mana:
		return false
	if card.is_minion() and player.is_board_full():
		return false
	if card.is_weapon() and player.weapon != null:
		return true  # 允许换武器，旧武器直接弃掉
	return true


static func must_attack_taunt(opponent: PlayerState) -> bool:
	for c in opponent.board:
		if c.has(Enums.TAUNT):
			return true
	return false


## 近战互换伤害。攻击方带剧毒时，双方同归于尽。
static func resolve_combat(attacker: CardData, defender: CardData) -> Dictionary:
	var to_attacker := defender.attack
	var to_defender := attacker.attack
	if attacker.has(Enums.POISONOUS):
		to_attacker = maxi(to_attacker, attacker.health)
	return {"to_attacker": to_attacker, "to_defender": to_defender}


static func keyword_label(key: String) -> String:
	match key:
		"battlecry":
			return "BATTLECRY"
		"deathrattle":
			return "DEATHRATTLE"
		"charge":
			return "CHARGE"
		"taunt":
			return "TAUNT"
		"divine_shield":
			return "DIVINE"
		"poisonous":
			return "POISON"
		"windfury":
			return "WINDFURY"
		"lifesteal":
			return "LIFESTEAL"
		"stealth":
			return "STEALTH"
		"combo":
			return "COMBO"
		_:
			return key.to_upper()
