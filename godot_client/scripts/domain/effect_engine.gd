## 效果执行器：把 effect_table 里的 op 列表作用到对局状态上。
##
## 所有效果入口只有 execute_ops()，因此「法术 / 战吼 / 亡语 / 武器 / 英雄技能」
## 共用同一套伤害、召唤、死亡结算，不会出现某类效果漏了圣盾或亡语的情况。
class_name EffectEngine
extends RefCounted

var state: BattleState
var rng: Rng
var _depth: int = 0

const MAX_DEPTH := 12


func _init(battle_state: BattleState, rng_ref: Rng) -> void:
	state = battle_state
	rng = rng_ref


func execute_ops(ops: Array, caster_id: String, ctx: Dictionary = {}) -> void:
	if ops.is_empty():
		return
	if _depth >= MAX_DEPTH:
		push_warning("效果链过深，已截断（可能是亡语互召）")
		return
	_depth += 1
	for op in ops:
		if state.is_ended():
			break
		_execute_op(op, caster_id, ctx)
	_depth -= 1


func _execute_op(op: Dictionary, caster_id: String, ctx: Dictionary) -> void:
	var caster := state.player(caster_id)
	if caster == null:
		return
	var enemy := state.opponent_of(caster_id)
	var kind := str(op.get("op", "noop"))
	var target := str(ctx.get("target", ""))

	match kind:
		"noop":
			pass

		# ── 伤害 ────────────────────────────────────────────
		"damage_minion", "damage":
			var uid := target if target != "" else _pick_enemy_minion(enemy)
			if uid != "":
				damage_minion(uid, enemy, int(op.get("n", 0)) + caster.spell_power * _spell_scale(ctx))
		"damage_draw":
			if target != "":
				var before := enemy.find_in_board(target) != null
				damage_minion(target, enemy, int(op.get("n", 0)))
				var after := state.player(enemy.id).find_in_board(target)
				if before and after == null:
					_draw(caster, 1)
		"damage_aoe":
			var amount := int(op.get("n", 0)) + caster.spell_power * _spell_scale(ctx)
			for c in enemy.board.duplicate():
				damage_minion(c.uid, enemy, amount)
		"damage_random_enemy_minion":
			var uid2 := _pick_enemy_minion(enemy)
			if uid2 == "":
				_damage_hero(enemy, int(op.get("n", 0)))
			else:
				damage_minion(uid2, enemy, int(op.get("n", 0)) + caster.spell_power * _spell_scale(ctx))
		"damage_enemy_hero":
			_damage_hero(enemy, int(op.get("n", 0)) + caster.spell_power * _spell_scale(ctx))

		# ── 治疗 ────────────────────────────────────────────
		"heal_self":
			_heal_hero(caster, int(op.get("n", 0)))
		"heal_target":
			if target.begins_with("hero_"):
				_heal_hero(caster, int(op.get("n", 0)))
			elif target != "":
				var m := caster.find_in_board(target)
				if m != null:
					_heal_minion(caster, m, int(op.get("n", 0)))
		"heal_all_friendly":
			_heal_hero(caster, int(op.get("n", 0)))
			for c in caster.board:
				_heal_minion(caster, c, int(op.get("n", 0)))

		# ── 资源 ────────────────────────────────────────────
		"draw":
			_draw(caster, int(op.get("n", 1)))
		"gain_armor":
			caster.armor += int(op.get("n", 0))
			state.emit({"type": "armor", "player": caster.id, "amount": int(op.get("n", 0))})
		"gain_mana_crystal":
			caster.max_mana = mini(caster.max_mana + 1, BattleRules.MAX_MANA)
			caster.mana = mini(caster.mana + 1, BattleRules.MAX_MANA)
		"hand_cost":
			for c in caster.hand:
				if bool(op.get("spells_only", false)) and not c.is_spell():
					continue
				c.cost = clampi(c.cost + int(op.get("n", 0)), 0, 10)
		"spell_power":
			caster.spell_power += int(op.get("n", 0))
		"draw_discard":
			if caster.deck.size() >= 2:
				_draw(caster, 2)
				if not caster.hand.is_empty():
					var idx := rng.next_int(caster.hand.size())
					var dropped: CardData = caster.hand.pop_at(idx)
					state.emit({"type": "discard", "player": caster.id, "uid": dropped.uid})
		"draw_buff_if_minion":
			var drawn := 0
			for i in int(op.get("n", 1)):
				var c := caster.draw_one()
				if c == null:
					break
				drawn += 1
				state.emit({"type": "draw", "player": caster.id, "uid": c.uid})
				if c.is_minion():
					c.buff(int(op.get("atk", 0)), int(op.get("hp", 0)))
			if drawn > 0:
				state.emit({"type": "info", "text": "draw %d" % drawn})

		# ── 增益 ────────────────────────────────────────────
		"self_buff":
			if not caster.board.is_empty():
				var me: CardData = caster.board[caster.board.size() - 1]
				me.buff(int(op.get("atk", 0)), int(op.get("hp", 0)))
				state.emit({"type": "buff", "player": caster.id, "uid": me.uid})
		"buff_minion":
			var uid3 := _resolve_target_minion(caster, enemy, target, str(op.get("side", Enums.SIDE_SELF)))
			var minion := state.player(caster.id).find_in_board(uid3)
			var owner := caster
			if minion == null:
				minion = enemy.find_in_board(uid3)
				owner = enemy
			if minion != null:
				minion.buff(int(op.get("atk", 0)), int(op.get("hp", 0)),
						Enums.keywords_from_keys(op.get("keywords", [])))
				state.emit({"type": "buff", "player": owner.id, "uid": minion.uid})
				if minion.is_dead():
					kill_minion(owner, minion)
		"buff_all":
			var side := str(op.get("side", Enums.SIDE_SELF))
			for owner in _sides(caster_id, side):
				# 复制一份：负增益会把随从打死，直接迭代原数组会漏删
				for c in owner.board.duplicate():
					c.buff(int(op.get("atk", 0)), int(op.get("hp", 0)),
							Enums.keywords_from_keys(op.get("keywords", [])))
					state.emit({"type": "buff", "player": owner.id, "uid": c.uid})
					if c.is_dead():
						kill_minion(owner, c)
		"buff_strongest":
			var side2 := str(op.get("side", Enums.SIDE_SELF))
			for owner in _sides(caster_id, side2):
				var best := owner.strongest_minion()
				if best != null:
					best.buff(int(op.get("atk", 0)), int(op.get("hp", 0)),
							Enums.keywords_from_keys(op.get("keywords", [])))
					state.emit({"type": "buff", "player": owner.id, "uid": best.uid})
		"adjust_random_enemy":
			var victim_uid := _pick_enemy_minion(enemy)
			if victim_uid != "":
				var victim := enemy.find_in_board(victim_uid)
				if victim != null:
					victim.buff(int(op.get("atk", 0)), int(op.get("hp", 0)))
					state.emit({"type": "buff", "player": enemy.id, "uid": victim.uid})
					if victim.is_dead():
						kill_minion(enemy, victim)
		"set_all_stats":
			var side3 := str(op.get("side", Enums.SIDE_ALL))
			for owner in _sides(caster_id, side3):
				for c in owner.board:
					c.attack = int(op.get("atk", 0))
					c.health = int(op.get("hp", 0))
					c.max_health = int(op.get("hp", 0))
					state.emit({"type": "buff", "player": owner.id, "uid": c.uid})
		"set_target_attack":
			var uid4 := _resolve_target_minion(caster, enemy, target, Enums.SIDE_ENEMY)
			var m4 := enemy.find_in_board(uid4)
			if m4 != null:
				m4.attack = int(op.get("n", 0))
				state.emit({"type": "buff", "player": enemy.id, "uid": m4.uid})
		"swap_stats":
			var uid5 := _resolve_target_minion(caster, enemy, target, Enums.SIDE_ENEMY)
			var m5 := enemy.find_in_board(uid5)
			if m5 != null:
				var a := m5.attack
				m5.attack = m5.health
				m5.health = a
				m5.max_health = maxi(m5.max_health, m5.health)
				state.emit({"type": "buff", "player": enemy.id, "uid": m5.uid})
				if m5.is_dead():
					kill_minion(enemy, m5)
		"buff_weapon":
			if caster.weapon != null:
				caster.weapon.attack += int(op.get("n", 0))
				state.emit({"type": "weapon", "player": caster.id})

		# ── 控制 / 消灭 ─────────────────────────────────────
		"silence_freeze":
			var uid6 := _resolve_target_minion(caster, enemy, target, Enums.SIDE_ENEMY)
			var m6 := enemy.find_in_board(uid6)
			if m6 != null:
				m6.keywords = 0
				m6.is_dormant = true
				state.emit({"type": "silence", "player": enemy.id, "uid": m6.uid})
		"silence_freeze_random_enemy":
			var uid7 := _pick_enemy_minion(enemy)
			if uid7 != "":
				_execute_op({"op": "silence_freeze"}, caster_id, {"target": uid7})
		"silence_all":
			var side4 := str(op.get("side", Enums.SIDE_ENEMY))
			for owner in _sides(caster_id, side4):
				for c in owner.board:
					c.keywords = 0
					state.emit({"type": "silence", "player": owner.id, "uid": c.uid})
		"silence_random_enemy":
			var uid8 := _pick_enemy_minion(enemy)
			var m8 := enemy.find_in_board(uid8)
			if m8 != null:
				m8.keywords = 0
				state.emit({"type": "silence", "player": enemy.id, "uid": m8.uid})
		"freeze_all":
			for owner in _sides(caster_id, str(op.get("side", Enums.SIDE_ALL))):
				for c in owner.board:
					c.is_dormant = true
					state.emit({"type": "freeze", "player": owner.id, "uid": c.uid})
		"destroy_target":
			var uid9 := _resolve_target_minion(caster, enemy, target, Enums.SIDE_ENEMY)
			var m9 := enemy.find_in_board(uid9)
			if m9 != null:
				kill_minion(enemy, m9)
		"destroy_all":
			var side5 := str(op.get("side", Enums.SIDE_ENEMY))
			var cond := str(op.get("cond", ""))
			for owner in _sides(caster_id, side5):
				for c in owner.board.duplicate():
					if _match_cond(c, cond):
						kill_minion(owner, c)
		"destroy_random":
			var pool: Array[CardData] = []
			var owner2 := enemy
			if str(op.get("side", Enums.SIDE_ENEMY)) == Enums.SIDE_SELF:
				owner2 = caster
			for c in owner2.board:
				if _match_cond(c, str(op.get("cond", ""))):
					pool.append(c)
			if not pool.is_empty():
				kill_minion(owner2, rng.pick(pool))
		"destroy_highest":
			var owner3 := enemy
			var best3: CardData = null
			for c in owner3.board:
				if best3 == null or c.attack > best3.attack:
					best3 = c
			if best3 != null:
				kill_minion(owner3, best3)
		"destroy_if_attack_at_most":
			var uid10 := _resolve_target_minion(caster, enemy, target, Enums.SIDE_ENEMY)
			var m10 := enemy.find_in_board(uid10)
			if m10 != null and m10.attack <= int(op.get("n", 0)):
				kill_minion(enemy, m10)
		"adjacent_destroy":
			if target != "":
				var idx := enemy.board_index(target)
				if idx >= 0:
					var neighbors: Array[String] = []
					if idx > 0:
						neighbors.append(enemy.board[idx - 1].uid)
					if idx < enemy.board.size() - 1:
						neighbors.append(enemy.board[idx + 1].uid)
					var doomed: CardData = enemy.board[idx]
					kill_minion(enemy, doomed)
					for nu in neighbors:
						var nb := enemy.find_in_board(nu)
						if nb != null:
							damage_minion(nb.uid, enemy, 2)
		"betray":
			if target != "":
				var traitor := enemy.find_in_board(target)
				if traitor != null:
					traitor.has_attacked_this_turn = true
					if caster.board.is_empty():
						if caster.hero_immune_turns <= 0:
							_damage_hero(caster, traitor.attack)
					else:
						var victim: CardData = rng.pick(caster.board)
						damage_minion(victim.uid, caster, traitor.attack)
		"return_to_hand":
			var uid11 := _resolve_target_minion(caster, enemy, target, Enums.SIDE_ENEMY)
			var m11 := enemy.find_in_board(uid11)
			if m11 != null and enemy.hand.size() < BattleRules.MAX_HAND:
				enemy.remove_from_board(uid11)
				var bounced := m11.clone()
				bounced.uid = state.next_uid(m11.base_id)
				bounced.keywords = 0
				bounced.is_dormant = false
				bounced.has_attacked_this_turn = false
				enemy.hand.append(bounced)
				state.emit({"type": "return", "player": enemy.id, "uid": bounced.uid})
		"hero_immune":
			caster.hero_immune_turns = int(op.get("n", 1))
			state.emit({"type": "immune", "player": caster.id})
		"protect_role":
			if target.begins_with("hero_") or target == "":
				caster.hero_immune_turns = 1
				state.emit({"type": "immune", "player": caster.id})
			else:
				var prot := caster.find_in_board(target)
				if prot != null:
					prot.add_keywords(Enums.DIVINE_SHIELD)
					state.emit({"type": "buff", "player": caster.id, "uid": prot.uid})
		"pending_death":
			if caster.board.is_empty():
				return
			var ids: Array[String] = []
			for c in caster.board:
				c.buff(2, 2)
				ids.append(c.uid)
				state.emit({"type": "buff", "player": caster.id, "uid": c.uid})
			caster.pending_death_uids = ids
			state.emit({"type": "info", "text": "pending_death"})

		# ── 特殊 ────────────────────────────────────────────
		"summon":
			var template_key := str(op.get("card", ""))
			var tmpl: Dictionary = EffectTable.TEMPLATES.get(template_key, {})
			if tmpl.is_empty():
				return
			for i in int(op.get("n", 1)):
				if caster.is_board_full():
					break
				var summoned := CardData.new()
				summoned.base_id = template_key
				summoned.uid = state.next_uid(template_key)
				summoned.name = str(tmpl.get("name", template_key))
				summoned.type = Enums.MINION
				summoned.cost = 0
				summoned.attack = int(tmpl.get("attack", 1))
				summoned.health = int(tmpl.get("health", 1))
				summoned.max_health = summoned.health
				summoned.keywords = Enums.keywords_from_keys(tmpl.get("keywords", []))
				summoned.owner = caster.hero.class_id if caster.hero != null else "neutral"
				summoned.rarity = Enums.COMMON
				summoned.is_dormant = not summoned.has(Enums.CHARGE)
				caster.board.append(summoned)
				state.emit({"type": "summon", "player": caster.id, "uid": summoned.uid,
						"card": template_key})
		"random_five_element":
			for i in int(op.get("n", 1)):
				var pool_ops := [
					[{"op": "damage_random_enemy_minion", "n": 2}],
					[{"op": "heal_self", "n": 2}],
					[{"op": "draw", "n": 1}],
					[{"op": "gain_armor", "n": 2}],
					[{"op": "adjust_random_enemy", "atk": -1}],
				]
				execute_ops(rng.pick(pool_ops), caster_id, {})
		"discover":
			_open_discover(caster_id, str(op.get("pool", "all")), int(op.get("n", 1)))
		_:
			push_warning("未实现的效果 op: %s" % kind)


# ── 基础结算 ───────────────────────────────────────────────

## 对随从造成伤害（圣盾只挡一次，毒不在此处理）
func damage_minion(uid: String, owner: PlayerState, amount: int) -> void:
	if amount <= 0:
		return
	var minion := owner.find_in_board(uid)
	if minion == null:
		return
	if minion.has(Enums.DIVINE_SHIELD):
		minion.remove_keywords(Enums.DIVINE_SHIELD)
		state.emit({"type": "shield", "player": owner.id, "uid": uid})
		return
	minion.take_damage(amount)
	state.emit({"type": "damage", "player": owner.id, "uid": uid, "amount": amount})
	if minion.is_dead():
		kill_minion(owner, minion)


func _damage_hero(owner: PlayerState, amount: int) -> void:
	if amount <= 0:
		return
	if owner.hero_immune_turns > 0:
		state.emit({"type": "immune_block", "player": owner.id})
		return
	var real := owner.take_hero_damage(amount)
	state.emit({"type": "hero_damage", "player": owner.id, "amount": real})
	if owner.is_dead():
		state.emit({"type": "hero_dead", "player": owner.id})


func _heal_hero(owner: PlayerState, amount: int) -> void:
	var healed := owner.heal_hero(amount, BattleRules.HEAL_CAP)
	if healed > 0:
		state.emit({"type": "heal", "player": owner.id, "amount": healed})


func _heal_minion(owner: PlayerState, minion: CardData, amount: int) -> void:
	if minion.max_health <= 0:
		return
	var before := minion.health
	minion.health = mini(minion.health + amount, minion.max_health)
	if minion.health != before:
		state.emit({"type": "heal_minion", "player": owner.id, "uid": minion.uid,
				"amount": minion.health - before})


## 随从死亡：移除 → 亡语（递归受 MAX_DEPTH 保护）
func kill_minion(owner: PlayerState, minion: CardData) -> void:
	if owner.find_in_board(minion.uid) == null:
		return
	owner.remove_from_board(minion.uid)
	state.emit({"type": "death", "player": owner.id, "uid": minion.uid,
			"name": minion.name, "base_id": minion.base_id})
	var ops := EffectTable.deathrattle_ops(EffectTable.base_id(minion.base_id))
	if not ops.is_empty() and minion.has(Enums.DEATHRATTLE):
		# 亡语按亡语持有者视角结算：改行动方，结算完再切回
		var prev := state.active_id
		state.active_id = owner.id
		execute_ops(ops, owner.id, {})
		state.active_id = prev


func _draw(owner: PlayerState, count: int) -> void:
	for i in count:
		var card := owner.draw_one()
		if card != null:
			state.emit({"type": "draw", "player": owner.id, "uid": card.uid})
		else:
			state.emit({"type": "fatigue", "player": owner.id, "amount": owner.fatigue})


func _open_discover(caster_id: String, pool_kind: String, count: int) -> void:
	var caster := state.player(caster_id)
	if caster == null or caster.hand.size() >= BattleRules.MAX_HAND:
		return
	var pool: Array[CardData] = []
	var db := _card_db()
	if db != null:
		pool = db.discover_pool(pool_kind)
	if pool.is_empty():
		return
	var options: Array[CardData] = []
	var guard := 0
	while options.size() < 3 and guard < pool.size() * 3:
		guard += 1
		var c: CardData = rng.pick(pool)
		var dup := false
		for o in options:
			if o.base_id == c.base_id:
				dup = true
				break
		if not dup:
			options.append(c)
	state.discover_options = options
	state.discover_player_id = caster_id
	state.discover_pool = pool_kind
	state.discover_remaining += count
	state.emit({"type": "discover", "player": caster_id})


## 选定一张发现候选（UI / AI 调用）
func pick_discover(card_base_id: String) -> void:
	var chosen: CardData = null
	for o in state.discover_options:
		if o.base_id == card_base_id:
			chosen = o
			break
	if chosen == null:
		return
	var caster := state.player(state.discover_player_id)
	if caster == null:
		return
	var copy := chosen.clone()
	copy.uid = state.next_uid(copy.base_id)
	caster.hand.append(copy)
	state.emit({"type": "discover_pick", "player": caster.id, "card": copy.base_id})
	state.discover_remaining -= 1
	state.discover_options.clear()
	if state.discover_remaining > 0:
		_open_discover(caster.id, state.discover_pool, 0)


func auto_pick_discover() -> String:
	if state.discover_options.is_empty():
		return ""
	var pick: CardData = rng.pick(state.discover_options)
	pick_discover(pick.base_id)
	return pick.base_id


# ── 目标解析 ───────────────────────────────────────────────

## 需要的目标没给时，按「最优」自动选一个（AI 与无目标结算共用）
func auto_target(kind: String, caster_id: String) -> String:
	var caster := state.player(caster_id)
	if caster == null:
		return ""
	var enemy := state.opponent_of(caster_id)
	match kind:
		"friendly_minion":
			var b := caster.strongest_minion()
			return b.uid if b != null else ""
		"enemy_minion":
			var e := enemy.strongest_minion()
			return e.uid if e != null else ""
		"any_minion":
			var mine := caster.strongest_minion()
			var theirs := enemy.strongest_minion()
			if mine == null:
				return theirs.uid if theirs != null else ""
			if theirs == null:
				return mine.uid
			return mine.uid if mine.weight() >= theirs.weight() else theirs.uid
		"friendly_role":
			if caster.hero != null and caster.hero.health > BattleRules.INITIAL_HEALTH:
				return "hero_" + caster.id
			var f := caster.strongest_minion()
			if f != null:
				return f.uid
			return "hero_" + caster.id
		_:
			return ""


func _resolve_target_minion(caster: PlayerState, enemy: PlayerState, target: String, side: String) -> String:
	if target != "" and target != "hero_" + caster.id and not target.begins_with("hero_"):
		# 目标可能在任一侧
		if caster.find_in_board(target) != null or enemy.find_in_board(target) != null:
			return target
	if side == Enums.SIDE_ENEMY:
		return auto_target("enemy_minion", caster.id)
	return auto_target("friendly_minion", caster.id)


func _pick_enemy_minion(enemy: PlayerState) -> String:
	if enemy.board.is_empty():
		return ""
	return str(rng.pick(enemy.board).uid)


func _sides(caster_id: String, side: String) -> Array[PlayerState]:
	var out: Array[PlayerState] = []
	var caster := state.player(caster_id)
	var enemy := state.opponent_of(caster_id)
	match side:
		Enums.SIDE_SELF:
			out.append(caster)
		Enums.SIDE_ENEMY:
			out.append(enemy)
		_:
			out.append(caster)
			out.append(enemy)
	return out


func _match_cond(card: CardData, cond: String) -> bool:
	match cond:
		"":
			return true
		"attack_lt_5":
			return card.attack < 5
		"attack_le_2":
			return card.attack <= 2
		"attack_le_3":
			return card.attack <= 3
		"attack_odd":
			return card.attack % 2 == 1
		"cost_even":
			return card.cost % 2 == 0
		"legendary":
			return card.rarity == Enums.LEGENDARY
		_:
			return true


func _spell_scale(ctx: Dictionary) -> int:
	# 法术与战吼吃法术强度；亡语/武器佩戴不吃（避免死亡时反复叠加）
	var kind := str(ctx.get("source_kind", ""))
	return 1 if (kind == "spell" or kind == "battlecry") else 0


func _card_db() -> Node:
	var tree := Engine.get_main_loop()
	if tree is SceneTree:
		return (tree as SceneTree).root.get_node_or_null("Database")
	return null
