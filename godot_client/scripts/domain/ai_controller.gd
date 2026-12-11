## 单机 AI：一步一步出牌。
##
## 拆成 step() 而不是「一回合一次跑完」，因为界面需要在每个动作之间插动画与
## 停顿；测试里则循环 step() 就能跑完整局（tests/test_battle.gd 的 AI 对轰）。
class_name AiController
extends RefCounted

## 与源端 `AIDifficulty` 四档一一对应：simple / normal / hard / abyss。
## 四档的差别来自源端 `ai_brain.dart` 真正消费的三个参数，这里同样落到决策上：
##   mistakeChance  看错价值的概率（出牌噪声、攻击手滑）
##   seesLethal     能不能看出斩杀
##   tradesWell     会不会算随从交换（不会算就「打脸 or 随机一个随从」瞎选）
##   plansAhead     明显亏本的交换做不做（宁可不打，留随从）
enum Difficulty { EASY, NORMAL, HARD, ABYSS }

## 下标与 Difficulty 一一对应
const MISTAKE := [0.45, 0.22, 0.08, 0.0]
const SEES_LETHAL := [false, true, true, true]
const TRADES_WELL := [false, false, true, true]
const PLANS_AHEAD := [false, false, true, true]

var engine: BattleEngine
var difficulty: int = Difficulty.NORMAL
var _rng: Rng


func _init(battle_engine: BattleEngine, diff: int = Difficulty.NORMAL) -> void:
	engine = battle_engine
	difficulty = diff
	_rng = battle_engine.rng


## 执行一个动作。返回 false 表示这一回合没别的事可做了。
func step(pid: String) -> bool:
	if not engine.is_my_turn(pid):
		return false
	if engine.state.has_discover():
		engine.effects.auto_pick_discover()
		return true
	# 顺序对齐源 _aiPlayCards → _aiAttack：先出完牌、再用英雄技能、最后攻击。
	# 技能放在攻击前，才能像源一样让当回合的增益作用到随从身上。
	if _try_play_one(pid):
		return true
	if _try_hero_power(pid):
		return true
	if _try_attack_one(pid):
		return true
	return false


## 同步跑完整个回合（供测试 / 无界面推演）
func take_turn(pid: String) -> void:
	var guard := 0
	while guard < 60 and engine.is_my_turn(pid):
		guard += 1
		if not step(pid):
			break
	if engine.is_my_turn(pid):
		engine.end_turn(pid)


func _try_play_one(pid: String) -> bool:
	var me := engine.state.player(pid)
	var best: CardData = null
	var best_score := -999.0
	for c in me.hand:
		if not engine.can_play(pid, c):
			continue
		var score := _score_card(c, me, engine.state.opponent_of(pid))
		# 低档位「看错」卡的价值：噪声随 mistakeChance 缩放（源端同公式）
		var mistake := _mistake_chance()
		if mistake > 0.0:
			score += (_rng.next_float() - 0.5) * 8.0 * mistake
		if score > best_score:
			best_score = score
			best = c
	if best == null or best_score < -1.0:
		return false
	var target := ""
	var kind := EffectTable.spell_target_kind(best.base_id)
	if kind != "none":
		target = engine.effects.auto_target(kind, pid)
	if not engine.play_card(pid, best.uid, target):
		return false
	var guard := 0
	while engine.state.has_discover() and guard < 6:
		guard += 1
		engine.effects.auto_pick_discover()
	return true


func _score_card(card: CardData, me: PlayerState, enemy: PlayerState) -> float:
	if card.is_minion():
		var score := float(card.attack + card.health) * 1.2 - float(card.cost) * 0.6
		if card.has(Enums.TAUNT):
			score += 1.5
		if card.has(Enums.CHARGE):
			score += 2.0
		if card.has(Enums.DIVINE_SHIELD):
			score += 2.0
		if card.has(Enums.DEATHRATTLE) or card.has(Enums.BATTLECRY):
			score += 1.0
		if me.is_board_full():
			return -10.0
		return score

	if card.is_weapon():
		var score_w := float(card.attack) * 1.5 + float(card.health) * 0.8 - float(card.cost) * 0.4
		if me.weapon != null:
			score_w -= 1.0
		return score_w

	var useful := 0.0
	for op in EffectTable.spell_ops(card.base_id):
		match str(op.get("op", "")):
			"damage_aoe", "damage_random_enemy_minion", "damage_minion", "damage_enemy_hero", "damage_draw":
				if not enemy.board.is_empty() or enemy.health <= int(op.get("n", 0)):
					useful += 2.6
			"draw", "draw_discard", "draw_buff_if_minion":
				useful += 1.2 * int(op.get("n", 1))
			"heal_self", "heal_all_friendly":
				useful += 1.0 if me.health < 26 else -0.5
			"buff_minion", "buff_all", "buff_strongest", "self_buff":
				useful += 1.4 if not me.board.is_empty() else -3.0
			"summon":
				useful += 1.6 if not me.is_board_full() else -2.0
			"destroy_all", "destroy_target", "destroy_random", "destroy_highest", "adjacent_destroy":
				useful += 3.0 if not enemy.board.is_empty() else -3.0
			"silence_all", "silence_random_enemy", "silence_freeze", "freeze_all", "silence_freeze_random_enemy":
				useful += 1.2 if not enemy.board.is_empty() else -2.0
			_:
				useful += 0.8
	return useful - float(card.cost) * 0.35


func _try_attack_one(pid: String) -> bool:
	var me := engine.state.player(pid)
	var enemy := engine.state.opponent_of(pid)

	var attackers: Array[CardData] = []
	for c in me.board:
		if c.can_attack():
			attackers.append(c)

	if attackers.is_empty():
		if me.weapon != null and not me.weapon.has_attacked_this_turn:
			return engine.weapon_attack(pid)
		return false

	for attacker in attackers:
		# 斩杀判定：场上剩余攻击总和够就直接打脸（只有「看得懂」的档位会算）
		if _sees_lethal():
			var total := 0
			var started := false
			for c in me.board:
				if c == attacker:
					started = true
					total += c.attack
				elif started and c.can_attack():
					total += c.attack
			if total >= enemy.health + enemy.armor:
				return engine.attack(pid, attacker.uid, "hero")

		# 高档位可能主动放弃这次攻击（留随从），换下一个攻击者继续试
		var target := _pick_attack_target(me, enemy, attacker)
		if target == "":
			continue
		if engine.attack(pid, attacker.uid, target):
			return true
	return false


func _pick_attack_target(me: PlayerState, enemy: PlayerState, attacker: CardData) -> String:
	var taunts := enemy.taunts()
	if not taunts.is_empty():
		var weakest: CardData = taunts[0]
		for t in taunts:
			if t.weight() < weakest.weight():
				weakest = t
		return weakest.uid

	if enemy.board.is_empty():
		return "hero"

	# 不会算交换的档位（simple / normal）：在「打脸 / 随机一个随从」之间瞎选，
	# 与源端 `if (!skill.tradesWell) { 随机挑一个候选 }` 同一行为。
	if not _trades_well():
		var options: Array[String] = ["hero"]
		for c in enemy.board:
			options.append(c.uid)
		return options[_rng.next_int(options.size())]

	# 会算交换：按「白吃 / 平换 / 白送 / 谁都没死」给分，打脸作为基准分参与比较
	var targets: Array[String] = ["hero"]
	var scores: Array[float] = [float(attacker.attack)]
	for c in enemy.board:
		var i_kill := attacker.attack >= c.health or attacker.has(Enums.POISONOUS)
		var i_die := c.attack >= attacker.health
		var trade := float(c.weight())
		if i_die:
			trade -= float(attacker.weight())
		var s := -1.0
		if i_kill and not i_die:
			s = trade + 6.0
		elif i_kill and i_die:
			s = trade + 1.0
		elif i_die:
			s = -5.0
		if c.attack >= 4:
			s += 2.0
		targets.append(c.uid)
		scores.append(s)

	# 中低档手滑：算出最优之后仍有 mistakeChance 的概率选别的目标
	var best_i := 0
	for i in range(1, scores.size()):
		if scores[i] > scores[best_i]:
			best_i = i
	var mistake := _mistake_chance()
	if mistake > 0.0 and scores.size() > 1 and _rng.chance(mistake):
		var other := _rng.next_int(scores.size() - 1)
		best_i = other if other < best_i else other + 1

	# 高档位：明显亏本的交换宁可不打，把随从留在场上
	if _plans_ahead() and scores[best_i] < 0.0:
		return ""
	return targets[best_i]


func _mistake_chance() -> float:
	return float(MISTAKE[clampi(difficulty, 0, MISTAKE.size() - 1)])


func _sees_lethal() -> bool:
	return bool(SEES_LETHAL[clampi(difficulty, 0, SEES_LETHAL.size() - 1)])


func _trades_well() -> bool:
	return bool(TRADES_WELL[clampi(difficulty, 0, TRADES_WELL.size() - 1)])


func _plans_ahead() -> bool:
	return bool(PLANS_AHEAD[clampi(difficulty, 0, PLANS_AHEAD.size() - 1)])


func _try_hero_power(pid: String) -> bool:
	if not engine.can_use_hero_power(pid):
		return false
	var me := engine.state.player(pid)
	var target := ""
	if me.hero != null:
		match me.hero.skill:
			Enums.SKILL_BUFF:
				target = engine.effects.auto_target("friendly_minion", pid)
				if target == "":
					return false
			Enums.SKILL_CONTROL, Enums.SKILL_DEBUFF:
				target = engine.effects.auto_target("enemy_minion", pid)
				if target == "":
					return false
	return engine.use_hero_power(pid, target)


## AI 专用：给菜单预演 / 调试用，返回一句话描述当前局面
func describe(pid: String) -> String:
	var me := engine.state.player(pid)
	if me == null:
		return ""
	return "hp=%d mana=%d/%d hand=%d board=%d" % [
		me.health, me.mana, me.max_mana, me.hand.size(), me.board.size()]
