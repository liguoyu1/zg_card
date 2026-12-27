## 对局引擎：回合流程、出牌、攻击、英雄技能、胜负判定。
##
## 只做规则，不碰界面。所有结果都通过 BattleState.events 抛出，
## 界面读事件播动画，因此同一份引擎既能跑单机 AI，也能被联机服务端复用。
class_name BattleEngine
extends RefCounted

var state: BattleState
var rng: Rng
var effects: EffectEngine


func create_match(p1_hero: HeroData, p2_hero: HeroData,
		p1_deck: Array[CardData], p2_deck: Array[CardData], seed_value: int = 0) -> void:
	var actual_seed := seed_value
	if actual_seed == 0:
		actual_seed = int(Time.get_unix_time_from_system() * 1000.0) & 0x7FFFFFFF
	state = BattleState.new()
	state.seed_value = actual_seed
	rng = Rng.new(actual_seed)
	effects = EffectEngine.new(state, rng)

	state.player1 = _make_player("p1", p1_hero, p1_deck)
	state.player2 = _make_player("p2", p2_hero, p2_deck)
	state.active_id = "p1"
	state.phase = Enums.PHASE_MULLIGAN
	state.turn_number = 0

	_draw_silent(state.player1, BattleRules.INITIAL_HAND)
	_draw_silent(state.player2, BattleRules.INITIAL_HAND)
	state.emit({"type": "match_start", "seed": actual_seed})


func _make_player(pid: String, hero: HeroData, deck_cards: Array[CardData]) -> PlayerState:
	var p := PlayerState.create(pid, hero)
	p.health = hero.health if hero != null else BattleRules.INITIAL_HEALTH
	p.max_mana = 0
	p.mana = 0
	var shuffled := rng.shuffled(deck_cards)
	for c in shuffled:
		var copy: CardData = c.clone()
		copy.uid = state.next_uid(copy.base_id)
		copy.keywords = c.keywords
		copy.has_attacked_this_turn = false
		copy.is_dormant = false
		copy.used_first_windfury_attack = false
		p.deck.append(copy)
	return p


func _draw_silent(owner: PlayerState, count: int) -> void:
	for i in count:
		owner.draw_one()


# ── 换牌（起手）────────────────────────────────────────────

func mulligan_replace(pid: String, uids: Array) -> void:
	if state.phase != Enums.PHASE_MULLIGAN:
		return
	var p := state.player(pid)
	if p == null:
		return
	# 联机实测 P0：空换牌也必须零副作用。旧实现即使 uids 为空仍执行 rng.shuffled(p.deck)，
	# 主机开局会为 p1/p2 各调一次 mulligan_replace([])，客机不调 → 双方 RNG 序列从第 1 回合起分叉；
	# 初始手牌相同所以前期只点结束回合时看不出，之后抽到的牌/uid 不同，一方打出抽到的牌在另一方
	# 重放时找不到 uid → 场面/手牌/血量不同步。空列表直接返回，两边 RNG 永远一致。
	if uids.is_empty():
		return
	var keep: Array[CardData] = []
	for c in p.hand:
		if uids.has(c.uid):
			p.deck.append(c)
		else:
			keep.append(c)
	p.hand = keep
	# 把换掉的牌洗回去，再补同样数量
	p.deck = rng.shuffled(p.deck)
	_draw_silent(p, uids.size())
	state.emit({"type": "mulligan", "player": pid, "count": uids.size()})


func start_battle() -> void:
	if state.phase != Enums.PHASE_MULLIGAN:
		return
	state.phase = Enums.PHASE_PLAYING
	start_turn(state.player1.id)


# ── 回合 ───────────────────────────────────────────────────

func start_turn(pid: String) -> void:
	if state.is_ended():
		return
	var p := state.player(pid)
	if p == null:
		return
	state.active_id = pid
	state.turn_number += 1
	p.hero_power_used = false

	# 重置随从：攻击次数、风怒、休眠
	for c in p.board:
		c.has_attacked_this_turn = false
		c.used_first_windfury_attack = false
		c.is_dormant = false

	# 破釜沉舟：上回合标记的随从直接移除（不触发亡语）
	if not p.pending_death_uids.is_empty():
		for uid in p.pending_death_uids:
			var doomed := p.remove_from_board(uid)
			if doomed != null:
				state.emit({"type": "death", "player": pid, "uid": uid,
						"name": doomed.name, "base_id": doomed.base_id, "silent": true})
		p.pending_death_uids.clear()

	if p.weapon != null:
		p.weapon.has_attacked_this_turn = false

	p.max_mana = mini(p.max_mana + 1, BattleRules.MAX_MANA)
	p.mana = p.max_mana
	p.hero_immune_turns = maxi(0, p.hero_immune_turns - 1)

	state.emit({"type": "turn_start", "player": pid, "turn": state.turn_number})

	if state.turn_number > 1:
		var card := p.draw_one()
		if card != null:
			state.emit({"type": "draw", "player": pid, "uid": card.uid})
		else:
			state.emit({"type": "fatigue", "player": pid, "amount": p.fatigue})
	check_end()


func end_turn(pid: String) -> void:
	if state.is_ended() or state.active_id != pid:
		return
	if state.has_discover():
		return
	var other := state.opponent_of(pid)
	state.emit({"type": "turn_end", "player": pid})
	start_turn(other.id)


func is_my_turn(pid: String) -> bool:
	return state.active_id == pid and state.phase == Enums.PHASE_PLAYING and not state.is_ended()


# ── 出牌 ───────────────────────────────────────────────────

func can_play(pid: String, card: CardData) -> bool:
	if not is_my_turn(pid):
		return false
	if state.has_discover():
		return false
	var p := state.player(pid)
	if p == null or card == null:
		return false
	if not BattleRules.can_play_card(state, p, card):
		return false
	if card.is_spell():
		if not _spell_condition_met(card, p):
			return false
		var kind := EffectTable.spell_target_kind(card.base_id)
		if kind != "none" and valid_targets(pid, card).is_empty():
			return false
	return true


func play_card(pid: String, hand_uid: String, target_uid: String = "") -> bool:
	if not is_my_turn(pid) or state.has_discover():
		return false
	var p := state.player(pid)
	var card := p.find_in_hand(hand_uid)
	if not can_play(pid, card):
		return false

	var kind := EffectTable.spell_target_kind(card.base_id)
	if card.is_spell() and kind != "none" and not valid_targets(pid, card).has(target_uid):
		target_uid = effects.auto_target(kind, pid)

	p.mana -= card.cost
	p.remove_from_hand(hand_uid)
	state.emit({"type": "play", "player": pid, "uid": hand_uid,
			"card": card.base_id, "name": card.name})

	if card.is_minion():
		var played: CardData = card.clone()
		played.uid = state.next_uid(card.base_id)
		played.max_health = played.health
		played.is_dormant = not played.has(Enums.CHARGE)
		played.has_attacked_this_turn = false
		played.used_first_windfury_attack = false
		p.board.append(played)
		state.emit({"type": "minion_enter", "player": pid, "uid": played.uid,
				"card": card.base_id})
		if card.has(Enums.BATTLECRY):
			var bc_ops := EffectTable.battlecry_ops(card.base_id)
			effects.execute_ops(bc_ops, pid,
					{"target": target_uid, "source_kind": "battlecry", "source": card})
	elif card.is_weapon():
		var weapon: CardData = card.clone()
		weapon.uid = state.next_uid(card.base_id)
		p.weapon = weapon
		state.emit({"type": "weapon", "player": pid, "card": card.base_id})
		if card.has(Enums.BATTLECRY):
			effects.execute_ops(EffectTable.battlecry_ops(card.base_id), pid,
					{"target": target_uid, "source_kind": "battlecry", "source": card})
		else:
			effects.execute_ops(EffectTable.weapon_equip_ops(card.base_id), pid,
					{"target": target_uid, "source_kind": "weapon", "source": card})
		# 学派共振：英雄与武器同门
		if p.hero != null and p.hero.class_id != "neutral" and p.hero.class_id == card.owner:
			effects.execute_ops(EffectTable.weapon_resonance_ops(card.base_id), pid,
					{"source_kind": "weapon"})
			state.emit({"type": "resonance", "player": pid, "card": card.base_id})
	else:
		effects.execute_ops(EffectTable.spell_ops(card.base_id), pid,
				{"target": target_uid, "source_kind": "spell", "source": card})

	_check_combos(pid)
	check_end()
	return true


func _check_combos(pid: String) -> void:
	var p := state.player(pid)
	if p == null:
		return
	var hand_ids: Array[String] = []
	for c in p.hand:
		hand_ids.append(c.base_id)
	for recipe in EffectTable.COMBOS:
		var cards: Array = recipe["cards"]
		var all_in := true
		for cid in cards:
			if not hand_ids.has(cid):
				all_in = false
				break
		if not all_in:
			continue
		state.emit({"type": "combo", "player": pid, "name": str(recipe.get("name", ""))})
		effects.execute_ops(recipe["ops"], pid, {"source_kind": "combo"})


# ── 攻击 ───────────────────────────────────────────────────

func attack(pid: String, attacker_uid: String, target_uid: String) -> bool:
	if not is_my_turn(pid):
		return false
	var me := state.player(pid)
	var enemy := state.opponent_of(pid)
	var attacker := me.find_in_board(attacker_uid)
	if attacker == null or not attacker.can_attack():
		return false

	# 嘲讽强制
	if BattleRules.must_attack_taunt(enemy):
		var t := enemy.find_in_board(target_uid)
		if t == null or not t.has(Enums.TAUNT):
			return false

	if target_uid == "hero":
		_attack_hero(me, enemy, attacker)
	else:
		var defender := enemy.find_in_board(target_uid)
		if defender == null:
			return false
		_attack_minion(me, enemy, attacker, defender)

	check_end()
	return true


func _attack_minion(me: PlayerState, enemy: PlayerState, attacker: CardData, defender: CardData) -> void:
	state.emit({"type": "attack", "player": me.id, "attacker": attacker.uid,
			"target": defender.uid})
	var dmg := BattleRules.resolve_combat(attacker, defender)

	# 圣盾先判定，再扣血
	if defender.has(Enums.DIVINE_SHIELD):
		defender.remove_keywords(Enums.DIVINE_SHIELD)
		state.emit({"type": "shield", "player": enemy.id, "uid": defender.uid})
	else:
		defender.take_damage(dmg["to_defender"])
		state.emit({"type": "damage", "player": enemy.id, "uid": defender.uid,
				"amount": dmg["to_defender"]})

	if attacker.has(Enums.DIVINE_SHIELD):
		attacker.remove_keywords(Enums.DIVINE_SHIELD)
		state.emit({"type": "shield", "player": me.id, "uid": attacker.uid})
	else:
		attacker.take_damage(dmg["to_attacker"])
		state.emit({"type": "damage", "player": me.id, "uid": attacker.uid,
				"amount": dmg["to_attacker"]})

	_mark_attacked(me, attacker)
	if attacker.has(Enums.LIFESTEAL) and dmg["to_defender"] > 0:
		me.heal_hero(dmg["to_defender"], BattleRules.HEAL_CAP)
		state.emit({"type": "heal", "player": me.id, "amount": dmg["to_defender"]})

	if defender.is_dead():
		effects.kill_minion(enemy, defender)
	if attacker.is_dead():
		effects.kill_minion(me, attacker)


func _attack_hero(me: PlayerState, enemy: PlayerState, attacker: CardData) -> void:
	if enemy.hero_immune_turns > 0:
		# 免疫只是免伤，这一刀仍然算打过了：否则 AI / 玩家会反复点同一个英雄
		state.emit({"type": "immune_block", "player": enemy.id})
		_mark_attacked(me, attacker)
		return
	state.emit({"type": "attack", "player": me.id, "attacker": attacker.uid, "target": "hero"})
	var dmg := attacker.attack
	enemy.take_hero_damage(dmg)
	state.emit({"type": "hero_damage", "player": enemy.id, "amount": dmg})
	if attacker.has(Enums.LIFESTEAL) and dmg > 0:
		me.heal_hero(dmg, BattleRules.HEAL_CAP)
		state.emit({"type": "heal", "player": me.id, "amount": dmg})
	_mark_attacked(me, attacker)


## 风怒：第一次攻击后不清攻击标记
func _mark_attacked(owner: PlayerState, attacker: CardData) -> void:
	if attacker.has(Enums.WINDFURY) and not attacker.used_first_windfury_attack:
		attacker.used_first_windfury_attack = true
	else:
		attacker.has_attacked_this_turn = true


## 英雄（武器）攻击敌方英雄
func weapon_attack(pid: String) -> bool:
	if not is_my_turn(pid):
		return false
	var me := state.player(pid)
	var enemy := state.opponent_of(pid)
	if me.weapon == null or me.weapon.attack <= 0:
		return false
	if me.weapon.has_attacked_this_turn:
		return false
	if BattleRules.must_attack_taunt(enemy):
		return false
	if enemy.hero_immune_turns > 0:
		return false

	enemy.take_hero_damage(me.weapon.attack)
	state.emit({"type": "attack", "player": pid, "attacker": "weapon", "target": "hero"})
	state.emit({"type": "hero_damage", "player": enemy.id, "amount": me.weapon.attack})

	me.weapon.health -= 1
	me.weapon.has_attacked_this_turn = true
	if me.weapon.health <= 0:
		var broken := me.weapon
		me.weapon = null
		state.emit({"type": "weapon_break", "player": pid, "card": broken.base_id})
		var wr := EffectTable.deathrattle_ops(broken.base_id)
		if not wr.is_empty():
			effects.execute_ops(wr, pid, {"source_kind": "deathrattle"})
	check_end()
	return true


# ── 英雄技能 ───────────────────────────────────────────────

func can_use_hero_power(pid: String) -> bool:
	if not is_my_turn(pid):
		return false
	var p := state.player(pid)
	if p == null or p.hero_power_used:
		return false
	return p.mana >= BattleRules.HERO_POWER_COST


func use_hero_power(pid: String, target_uid: String = "") -> bool:
	if not can_use_hero_power(pid):
		return false
	var p := state.player(pid)
	var enemy := state.opponent_of(pid)
	p.mana -= BattleRules.HERO_POWER_COST
	p.hero_power_used = true
	state.emit({"type": "hero_power", "player": pid,
			"name": p.hero.power_name if p.hero != null else ""})

	match (p.hero.skill if p.hero != null else Enums.SKILL_DEFENSIVE):
		Enums.SKILL_DEFENSIVE:
			p.armor += 2
			state.emit({"type": "armor", "player": pid, "amount": 2})
		Enums.SKILL_BUFF:
			var target := p.find_in_board(target_uid)
			if target == null:
				target = p.board[0] if not p.board.is_empty() else null
			if target != null:
				target.buff(1, 1)
				state.emit({"type": "buff", "player": pid, "uid": target.uid})
		Enums.SKILL_CONTROL:
			var t2 := enemy.find_in_board(target_uid)
			if t2 == null and not enemy.board.is_empty():
				t2 = enemy.board[0]
			if t2 != null:
				t2.keywords = 0
				state.emit({"type": "silence", "player": enemy.id, "uid": t2.uid})
		Enums.SKILL_SUMMON:
			effects.execute_ops([{"op": "summon", "card": "t_xiaojiguan", "n": 1}], pid,
					{"source_kind": "hero_power"})
		Enums.SKILL_RANDOM:
			if not enemy.board.is_empty():
				var victim: CardData = rng.pick(enemy.board)
				effects.damage_minion(victim.uid, enemy, rng.next_range(1, 2))
		Enums.SKILL_DRAW:
			var drawn := p.draw_one()
			if drawn != null:
				state.emit({"type": "draw", "player": pid, "uid": drawn.uid})
		Enums.SKILL_HEAL:
			p.heal_hero(2, BattleRules.HEAL_CAP)
			state.emit({"type": "heal", "player": pid, "amount": 2})
		Enums.SKILL_DEBUFF:
			var t3 := enemy.find_in_board(target_uid)
			if t3 == null and not enemy.board.is_empty():
				t3 = enemy.board[0]
			if t3 != null:
				effects.damage_minion(t3.uid, enemy, 1)
	check_end()
	return true


# ── 目标 / 条件 ────────────────────────────────────────────

func valid_targets(pid: String, card: CardData) -> Array[String]:
	var out: Array[String] = []
	var p := state.player(pid)
	var enemy := state.opponent_of(pid)
	if p == null or card == null:
		return out
	match EffectTable.spell_target_kind(card.base_id):
		"friendly_minion":
			for c in p.board:
				out.append(c.uid)
		"enemy_minion":
			for c in enemy.board:
				out.append(c.uid)
		"any_minion":
			for c in p.board:
				out.append(c.uid)
			for c in enemy.board:
				out.append(c.uid)
		"friendly_role":
			out.append("hero_" + p.id)
			for c in p.board:
				out.append(c.uid)
	return out


func _spell_condition_met(card: CardData, p: PlayerState) -> bool:
	var cond := str(EffectTable.SPELL_CONDITIONS.get(card.base_id, ""))
	match cond:
		"damaged_friendly_minion":
			for c in p.board:
				if c.max_health > 0 and c.health < c.max_health:
					return true
			return false
		_:
			return true


# ── 发现 ───────────────────────────────────────────────────

func pick_discover(card_base_id: String) -> void:
	effects.pick_discover(card_base_id)
	check_end()


func auto_resolve_discover() -> void:
	var guard := 0
	while state.has_discover() and guard < 10:
		guard += 1
		effects.auto_pick_discover()


# ── 胜负 ───────────────────────────────────────────────────

func check_end() -> void:
	if state.phase == Enums.PHASE_ENDED:
		return
	var dead1 := state.player1.is_dead()
	var dead2 := state.player2.is_dead()
	if not dead1 and not dead2:
		return
	state.phase = Enums.PHASE_ENDED
	if dead1 and dead2:
		state.is_draw = true
		state.winner_id = ""
	elif dead2:
		state.winner_id = state.player1.id
	else:
		state.winner_id = state.player2.id
	state.emit({"type": "game_end", "winner": state.winner_id, "draw": state.is_draw})
