## 无头自测：数据完整性 / 规则判定 / AI 自对弈 / 场景冒烟。
##
## 跑法（不打开窗口、不抢焦点）：
##   godot --headless --path . tests/test_runner.tscn
## 成功打印 ALL PASS 并以 0 退出，失败打印 FAIL 列表并以 1 退出。
extends Node

var _failures: Array[String] = []
var _checks := 0


func _ready() -> void:
	print("=== Warring States Card · headless tests ===")
	_test_data()
	_test_rules()
	_test_effects()
	_test_ai_selfplay()
	_test_ai_tiers()
	_test_determinism()
	await _test_screens()

	print("---")
	if _failures.is_empty():
		print("ALL PASS (%d checks)" % _checks)
		get_tree().quit(0)
	else:
		print("FAILED %d / %d" % [_failures.size(), _checks])
		for f in _failures:
			print("  ✗ " + f)
		get_tree().quit(1)


func check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(what)
		print("  ✗ " + what)


# ── 数据 ───────────────────────────────────────────────────

func _test_data() -> void:
	print("[data]")
	check(Database.is_ready(), "Database 未加载")
	var cards := Database.all_cards()
	var heroes := Database.all_heroes()
	check(cards.size() >= 190, "卡牌数量异常: %d" % cards.size())
	check(heroes.size() == 21, "英雄数量应为 21，实际 %d" % heroes.size())

	var known_ops := [
		"noop", "damage_minion", "damage", "damage_draw", "damage_aoe",
		"damage_random_enemy_minion", "damage_enemy_hero", "heal_self", "heal_target",
		"heal_all_friendly", "draw", "gain_armor", "gain_mana_crystal", "hand_cost",
		"spell_power", "draw_discard", "draw_buff_if_minion", "self_buff", "buff_minion",
		"buff_all", "buff_strongest", "adjust_random_enemy", "set_all_stats",
		"set_target_attack", "swap_stats", "buff_weapon", "silence_freeze",
		"silence_freeze_random_enemy", "silence_all", "silence_random_enemy", "freeze_all",
		"destroy_target", "destroy_all", "destroy_random", "destroy_highest",
		"destroy_if_attack_at_most", "adjacent_destroy", "betray", "return_to_hand",
		"hero_immune", "protect_role", "pending_death", "summon", "random_five_element",
		"discover",
	]

	var spells_missing := 0
	for c in cards:
		if c.type == Enums.SPELL and EffectTable.SPELLS.get(c.base_id, []).is_empty():
			spells_missing += 1
	check(spells_missing == 0, "有 %d 张法术没有效果" % spells_missing)

	for c in cards:
		var ops: Array = []
		ops.append_array(EffectTable.BATTLECRIES.get(c.base_id, []))
		ops.append_array(EffectTable.SPELLS.get(c.base_id, []))
		ops.append_array(EffectTable.DEATHRATTLES.get(c.base_id, []))
		ops.append_array(EffectTable.WEAPON_EQUIP.get(c.base_id, []))
		ops.append_array(EffectTable.WEAPON_RESONANCE.get(c.base_id, []))
		for op in ops:
			if not known_ops.has(str(op.get("op", ""))):
				check(false, "%s 使用了未知效果 %s" % [c.base_id, op.get("op", "")])

	var with_bc := 0
	for c in cards:
		if c.has(Enums.BATTLECRY):
			with_bc += 1
			if EffectTable.BATTLECRIES.get(c.base_id, []).is_empty():
				check(false, "%s 有战吼关键词但没有效果" % c.base_id)
	check(with_bc > 40, "战吼卡数量异常: %d" % with_bc)

	for cls in Database.class_ids():
		var deck := Database.preset_deck(cls)
		check(deck.size() == 30, "%s 预组卡组应 30 张，实际 %d" % [cls, deck.size()])


# ── 规则 ───────────────────────────────────────────────────

func _new_match(seed_value: int = 424242) -> BattleEngine:
	var engine := BattleEngine.new()
	var heroes := Database.all_heroes()
	var p1_hero: HeroData = null
	var p2_hero: HeroData = null
	for h in heroes:
		if h.class_id == "bingjia":
			p1_hero = h
		elif h.class_id == "fajia" and p2_hero == null:
			p2_hero = h
	engine.create_match(p1_hero, p2_hero,
			Database.preset_deck(p1_hero.class_id),
			Database.preset_deck(p2_hero.class_id), seed_value)
	engine.mulligan_replace("p1", [])
	engine.mulligan_replace("p2", [])
	engine.start_battle()
	return engine


func _test_rules() -> void:
	print("[rules]")
	var engine := _new_match()
	var st := engine.state
	check(st.player1.hand.size() == 4, "起手应 4 张，实际 %d" % st.player1.hand.size())
	check(st.player1.deck.size() == 26, "牌库应 26 张，实际 %d" % st.player1.deck.size())
	check(st.player1.mana == 1, "第一回合 1 点法力，实际 %d" % st.player1.mana)

	# 放一张能出得起的随从
	var played := false
	# 放一张能出得起的随从（把法力放开，只验证出牌流程本身）
	st.player1.mana = 10
	for c in st.player1.hand:
		if c.is_minion():
			var mana_before := st.player1.mana
			played = engine.play_card("p1", c.uid, "")
			check(played, "可负担的随从应该能打出")
			check(st.player1.mana == mana_before - c.cost, "法力未正确扣除")
			check(st.player1.board.size() == 1, "随从未进场")
			check(st.player1.board[0].is_dormant, "非冲锋随从进场应休眠")
			break
	check(played, "起手没有随从，无法验证出牌")

	# 费用不足时不能出牌
	var engine0 := _new_match(5)
	var s0 := engine0.state
	var expensive: CardData = null
	for c in s0.player1.hand:
		if c.cost > s0.player1.mana:
			expensive = c
			break
	if expensive != null:
		check(not engine0.play_card("p1", expensive.uid, ""), "法力不足时不应允许出牌")

	# 场面上限
	var engine2 := _new_match(7)
	var st2 := engine2.state
	for i in 9:
		if st2.player1.board.size() >= BattleRules.MAX_BOARD:
			break
		var dummy := Database.make_card("N001")
		dummy.uid = st2.next_uid(dummy.base_id)
		st2.player1.board.append(dummy)
	check(st2.player1.board.size() == BattleRules.MAX_BOARD, "战场上限 7 未生效")

	# 嘲讽强制
	var engine3 := _new_match(99)
	var s3 := engine3.state
	var taunt := Database.make_card("B005")   # 楚锐卒 5/6 嘲讽
	taunt.uid = s3.next_uid(taunt.base_id)
	taunt.max_health = taunt.health
	taunt.is_dormant = false
	s3.player2.board.append(taunt)
	var plain := Database.make_card("N005")   # 剑客 2/2
	plain.uid = s3.next_uid(plain.base_id)
	plain.max_health = plain.health
	plain.is_dormant = false
	s3.player2.board.append(plain)
	var attacker := Database.make_card("B002")  # 冲锋 2/3
	attacker.uid = s3.next_uid(attacker.base_id)
	attacker.max_health = attacker.health
	attacker.keywords |= Enums.CHARGE
	s3.player1.board.append(attacker)
	s3.player1.mana = 10
	check(not engine3.attack("p1", attacker.uid, plain.uid), "有嘲讽时不能打其他随从")
	check(engine3.attack("p1", attacker.uid, taunt.uid), "应该能打嘲讽随从")

	# 圣盾
	var engine4 := _new_match(1234)
	var s4 := engine4.state
	var shielded := Database.make_card("N001")
	shielded.uid = s4.next_uid(shielded.base_id)
	shielded.max_health = shielded.health
	shielded.keywords |= Enums.DIVINE_SHIELD
	shielded.is_dormant = false
	s4.player2.board.append(shielded)
	var attacker4 := Database.make_card("B002")
	attacker4.uid = s4.next_uid(attacker4.base_id)
	attacker4.max_health = attacker4.health
	attacker4.keywords |= Enums.CHARGE
	s4.player1.board.append(attacker4)
	engine4.attack("p1", attacker4.uid, shielded.uid)
	check(shielded.health == shielded.max_health, "圣盾未抵消伤害")
	check(not shielded.has(Enums.DIVINE_SHIELD), "圣盾应被打破")

	# 亡语：燕死士 B004 死亡对敌方英雄 2 点
	var engine5 := _new_match(5150)
	var s5 := engine5.state
	var dying := Database.make_card("B004")
	dying.uid = s5.next_uid(dying.base_id)
	dying.max_health = dying.health
	dying.is_dormant = false
	s5.player2.board.append(dying)
	var hp_before := s5.player1.health
	engine5.effects.damage_minion(dying.uid, s5.player2, 99)
	check(s5.player1.health == hp_before - 2, "亡语未对敌方英雄造成 2 点伤害（%d → %d）" %
			[hp_before, s5.player1.health])

	# 英雄技能
	var engine6 := _new_match(31)
	var s6 := engine6.state
	s6.player1.mana = 5
	var armor_before := s6.player1.armor
	check(engine6.use_hero_power("p1", ""), "英雄技能应该可用")
	check(s6.player1.armor >= armor_before, "防御型技能应加护甲")
	check(not engine6.use_hero_power("p1", ""), "同一回合不能连用英雄技能")
	check(s6.player1.mana == 3, "英雄技能应消耗 2 点法力")


# ── 效果 ───────────────────────────────────────────────────

func _test_effects() -> void:
	print("[effects]")
	# 法术带目标：围魏救赵 B013 给友方随从嘲讽
	var engine := _new_match(777)
	var st := engine.state
	var m := Database.make_card("N001")
	m.uid = st.next_uid(m.base_id)
	m.max_health = m.health
	m.is_dormant = false
	st.player1.board.append(m)

	var spell := Database.make_card("B013")
	spell.uid = st.next_uid(spell.base_id)
	st.player1.hand.append(spell)
	st.player1.mana = 10
	check(engine.valid_targets("p1", spell).has(m.uid), "友方随从应可作为目标")
	check(engine.play_card("p1", spell.uid, m.uid), "带目标的法术应能打出")
	check(m.has(Enums.TAUNT), "法术未给随从嘲讽")

	# 战吼：斥候 N002 抽一张
	var engine2 := _new_match(2024)
	var s2 := engine2.state
	s2.player1.mana = 10
	var scout := s2.player1.hand.filter(func(c: CardData) -> bool: return c.base_id == "N002")
	if scout.is_empty():
		scout = [Database.make_card("N002")]
		scout[0].uid = s2.next_uid("N002")
		s2.player1.hand.append(scout[0])
	var hand_before: int = s2.player1.hand.size() - 1
	engine2.play_card("p1", scout[0].uid, "")
	check(s2.player1.hand.size() == hand_before + 1, "战吼抽牌未生效（%d → %d）" %
			[hand_before, s2.player1.hand.size()])

	# 发现：观星者 D003
	var engine3 := _new_match(8181)
	var s3 := engine3.state
	var disc := Database.make_card("D003")
	disc.uid = s3.next_uid("D003")
	s3.player1.hand.append(disc)
	s3.player1.mana = 10
	engine3.play_card("p1", disc.uid, "")
	check(s3.has_discover(), "发现类战吼未生成候选")
	if s3.has_discover():
		check(s3.discover_options.size() >= 1, "发现候选为空")
		engine3.auto_resolve_discover()
		check(not s3.has_discover(), "自动选择后仍停留在发现状态")

	# 武器：吴钩 BW001 佩戴带战吼伤害
	var engine4 := _new_match(4040)
	var s4 := engine4.state
	var weapon := Database.make_card("BW001")
	weapon.uid = s4.next_uid("BW001")
	s4.player1.hand.append(weapon)
	s4.player1.mana = 10
	var enemy_board_before := s4.player2.board.size()
	engine4.play_card("p1", weapon.uid, "")
	check(s4.player1.weapon != null, "武器未装备")
	check(s4.player1.weapon.base_id == "BW001", "武器种类不对")
	check(s4.player2.board.size() <= enemy_board_before, "武器战吼不应增加敌方随从")


# ── AI 自对弈 ──────────────────────────────────────────────

func _test_ai_selfplay() -> void:
	print("[ai]")
	var games := 120
	var p1_wins := 0
	var p2_wins := 0
	var draws := 0
	var unfinished := 0
	var total_turns := 0
	var invariant_errors := 0

	for g in games:
		var engine := BattleEngine.new()
		var heroes := Database.all_heroes()
		var h1: HeroData = heroes[g % heroes.size()]
		var h2: HeroData = heroes[(g * 5 + 3) % heroes.size()]
		engine.create_match(h1, h2, Database.preset_deck(h1.class_id),
				Database.preset_deck(h2.class_id), 1000 + g)
		engine.mulligan_replace("p1", [])
		engine.mulligan_replace("p2", [])
		engine.start_battle()
		var ai1 := AiController.new(engine, AiController.Difficulty.HARD)
		var ai2 := AiController.new(engine, AiController.Difficulty.HARD)

		var guard := 0
		while not engine.state.is_ended() and guard < 400:
			guard += 1
			var active := engine.state.active_id
			var ai := ai1 if active == "p1" else ai2
			if not ai.step(active):
				engine.end_turn(active)
			if not _invariants_ok(engine.state):
				invariant_errors += 1
				break
		total_turns += engine.state.turn_number
		if not engine.state.is_ended():
			unfinished += 1
		elif engine.state.is_draw:
			draws += 1
		elif engine.state.winner_id == "p1":
			p1_wins += 1
		else:
			p2_wins += 1

	check(invariant_errors == 0, "对局中出现 %d 次状态不合法" % invariant_errors)
	check(unfinished == 0, "%d 局打不完（超过 400 步）" % unfinished)
	check(p1_wins + p2_wins + draws == games, "对局统计不完整")
	print("  AI 对轰 %d 局：p1 %d / p2 %d / 平 %d，平均 %.1f 回合" % [
		games, p1_wins, p2_wins, draws, float(total_turns) / float(games)])
	check(p1_wins > 0 and p2_wins > 0, "胜负完全一边倒，AI 可能有问题")


func _invariants_ok(st: BattleState) -> bool:
	for p in [st.player1, st.player2]:
		if p.hand.size() > BattleRules.MAX_HAND:
			push_error("手牌超限 %d" % p.hand.size())
			return false
		if p.board.size() > BattleRules.MAX_BOARD:
			push_error("场上随从超限 %d" % p.board.size())
			return false
		if p.mana < 0 or p.max_mana > BattleRules.MAX_MANA:
			push_error("法力异常 mana=%d max=%d" % [p.mana, p.max_mana])
			return false
		if p.health > BattleRules.HEAL_CAP:
			push_error("生命超过上限 %d" % p.health)
			return false
		var seen := {}
		for c in p.board + p.hand:
			if seen.has(c.uid):
				push_error("uid 重复 %s" % c.uid)
				return false
			seen[c.uid] = true
			if c.cost < 0:
				push_error("费用为负 %s" % c.base_id)
				return false
		for c in p.board:
			if c.health <= 0:
				push_error("场上留有死随从 %s" % c.base_id)
				return false
	return true


# ── AI 四档难度 ────────────────────────────────────────────

## 源端 `ai_brain.dart` 的三参数（mistakeChance / seesLethal / tradesWell）在这里
## 必须真的分档，否则「难度」只是界面上的一个名字。
func _test_ai_tiers() -> void:
	print("[ai-tiers]")
	check(AiController.MISTAKE.size() == 4, "难度档位应为 4 档")
	check(AiController.MISTAKE[0] > AiController.MISTAKE[1]
			and AiController.MISTAKE[1] > AiController.MISTAKE[2]
			and AiController.MISTAKE[2] > AiController.MISTAKE[3],
			"手滑率应逐档递减: %s" % [AiController.MISTAKE])
	check(AiController.SEES_LETHAL[0] == false and AiController.SEES_LETHAL[1] == true,
			"简单档不该看出斩杀，普通档应该")
	check(AiController.TRADES_WELL[1] == false and AiController.TRADES_WELL[2] == true,
			"普通档不算交换，困难档算")
	check(AiController.PLANS_AHEAD[3] == true, "极难档应会留随从")

	var engine := _new_match(9090)
	var st := engine.state
	# 局面：p2（AI）5/5，p1 3/3 —— 白吃，会算交换的档必须点掉这只随从
	var atk := Database.make_card("N001")
	atk.uid = st.next_uid(atk.base_id)
	atk.attack = 5
	atk.health = 5
	atk.max_health = 5
	atk.is_dormant = false
	st.player2.board.append(atk)
	var prey := Database.make_card("N002")
	prey.uid = st.next_uid(prey.base_id)
	prey.attack = 3
	prey.health = 3
	prey.max_health = 3
	prey.is_dormant = false
	st.player1.board.append(prey)

	# 极难档手滑率为 0，可以断言精确目标（困难档有 8% 概率选次优，不适合断言）
	var abyss := AiController.new(engine, AiController.Difficulty.ABYSS)
	check(abyss._pick_attack_target(st.player2, st.player1, atk) == prey.uid,
			"极难档应白吃 3/3（实际 %s）" % abyss._pick_attack_target(st.player2, st.player1, atk))

	# 斩杀：普通档看得懂「剩余攻击够就打脸」
	st.player1.health = 5
	var normal := AiController.new(engine, AiController.Difficulty.NORMAL)
	check(normal._sees_lethal(), "普通档应看到斩杀")
	var easy := AiController.new(engine, AiController.Difficulty.EASY)
	check(not easy._sees_lethal(), "简单档不应看到斩杀")

# ── 确定性 ─────────────────────────────────────────────────

func _test_determinism() -> void:
	print("[determinism]")
	check(_play_outcome(20261209) == _play_outcome(20261209), "同一 seed 结果不一致（联机同步会崩）")
	check(_play_outcome(20261209) != _play_outcome(20261210), "不同 seed 结果完全相同，随机源可能没生效")


func _play_outcome(seed_value: int) -> String:
	var engine := BattleEngine.new()
	var heroes := Database.all_heroes()
	var h1: HeroData = heroes[0]
	var h2: HeroData = heroes[1]
	engine.create_match(h1, h2, Database.preset_deck(h1.class_id),
			Database.preset_deck(h2.class_id), seed_value)
	engine.mulligan_replace("p1", [])
	engine.mulligan_replace("p2", [])
	engine.start_battle()
	var ai1 := AiController.new(engine, AiController.Difficulty.NORMAL)
	var ai2 := AiController.new(engine, AiController.Difficulty.NORMAL)
	var guard := 0
	while not engine.state.is_ended() and guard < 300:
		guard += 1
		var active := engine.state.active_id
		var ai := ai1 if active == "p1" else ai2
		if not ai.step(active):
			engine.end_turn(active)
	return "%s|%d|%d|%d" % [engine.state.winner_id, engine.state.turn_number,
			engine.state.player1.health, engine.state.player2.health]


# ── 场景冒烟 ───────────────────────────────────────────────

func _test_screens() -> void:
	print("[screens]")
	var scenes := {
		"boot": "res://scenes/boot.tscn",
		"menu": "res://scenes/main_menu.tscn",
		"hero_select": "res://scenes/hero_select.tscn",
		"collection": "res://scenes/collection.tscn",
		"settings": "res://scenes/settings.tscn",
	}
	for key in scenes:
		var path: String = scenes[key]
		var packed := load(path)
		check(packed != null, "场景加载失败: %s" % path)
		if packed == null:
			continue
		var instance: Node = packed.instantiate()
		add_child(instance)
		var count := _count_nodes(instance)
		check(count > 3, "%s 场景节点过少（%d），界面可能没搭起来" % [key, count])
		instance.queue_free()

	# 对战场景：需要 payload，单独挂载并检查关键节点
	Router.payload = {"hero": Database.all_heroes()[0].id, "difficulty": 1}
	var battle_scene: Node = load("res://scenes/battle.tscn").instantiate()
	add_child(battle_scene)
	battle_scene.set("_ai_busy", false)
	check(_count_nodes(battle_scene) > 10, "对战场景没搭起来")
	var engine: BattleEngine = battle_scene.get("engine")
	check(engine != null, "对战场景未创建引擎")
	if engine != null:
		check(engine.state.phase == Enums.PHASE_MULLIGAN, "对战应从换牌阶段开始")
		check(engine.state.player1.hand.size() == 4, "对战起手牌数不对")
	battle_scene.queue_free()


func _count_nodes(node: Node) -> int:
	var n := 1
	for child in node.get_children():
		n += _count_nodes(child)
	return n
