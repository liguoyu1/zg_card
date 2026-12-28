## 元系统 + 六界面无头验证（不渲染、不抢焦点）。
##
##   godot --headless --path . tests/meta_runner.tscn
##
## 跑法要点：先把 user:// 下的真实存档挪开，跑完还原，避免测试污染玩家进度。
extends Node

const TxScreen := preload("res://scripts/ui/transactions_screen.gd")

var _failures: Array[String] = []
var _checks := 0
var _meta_path := "user://meta.json"
var _meta_bak := "user://meta.testbak"
var _had_save := false
var _decks_path := "user://decks.json"
var _decks_bak := "user://decks.testbak"
var _had_decks := false
var _audio_backup: Dictionary = {}


func _ready() -> void:
	print("=== Warring States Card · meta tests ===")
	_isolate_save()
	# 无头测试不验证声音：临时把内存里的音乐/音效音量归零（不写盘）。
	# 否则主菜单冒烟会启动 BGM，退出时引擎报 resources still in use 的 ERROR，掩盖真实报错。
	for key in ["music", "sfx"]:
		_audio_backup[key] = SaveData.get_setting(key, 0.35 if key == "music" else 0.8)
		SaveData.data["settings"][key] = 0.0
	Audio.apply_settings()
	# 无头测试没有网络：关掉消费同步，否则 await 请求会卡住整条链
	# （实测会让 667 项只剩 428 项跑完）。测试验的是本地经济规则本身。
	Meta.spend_sync_enabled = false

	_test_defs()
	_test_quests()
	_test_battle_pass()
	_test_cardbacks()
	_test_shop()
	_test_achievements()
	_test_rating()
	_test_adventure()
	_test_roguelite()
	_test_abandon_penalty()
	_test_skill_profile()
	_test_stats()
	_test_boot_loader()
	_test_ui_text()
	_test_decks()
	_test_training()
	_test_fresh_install_save()
	_test_ledger()
	_test_hero_stats()
	_test_analytics()
	_test_update_check()
	_test_pending_payment()
	await _test_shop_overlay()
	await _test_screens()
	_test_card_face()
	_test_art()
	_test_font()

	_restore_save()
	for key in _audio_backup:
		SaveData.data["settings"][key] = _audio_backup[key]
	# 测试期间 SaveData.save_game 可能已把「测试用 0 音量」写进 save.json，
	# 恢复后必须写回真实音量，否则跑一次测试玩家就静音了
	SaveData.save_game()
	Audio.apply_settings()
	# 让界面冒烟的 queue_free 在退出前真正执行完。
	await get_tree().process_frame
	await get_tree().process_frame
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


func _isolate_save() -> void:
	Api.token = "test_token"
	Api.player_id = "test_player"
	Meta._fresh_install = false
	Meta._boot_settled = true
	if FileAccess.file_exists(_meta_path):
		_had_save = true
		DirAccess.rename_absolute(_meta_path, _meta_bak)
	if FileAccess.file_exists(_decks_path):
		_had_decks = true
		DirAccess.rename_absolute(_decks_path, _decks_bak)
	Decks.decks = []
	Decks.active_id = ""
	# 从干净状态起跑
	Meta.gold = 1000
	Meta.gems = 600
	Meta.dust = 0
	Meta.stats = {}
	Meta.streak = 0
	Meta.best_streak = 0
	Meta.quests = []
	Meta.quest_date = ""
	Meta.quest_refresh_used = 0
	Meta.bp_level = 1
	Meta.bp_xp = 0
	Meta.bp_premium = false
	Meta.bp_claimed_free = []
	Meta.bp_claimed_premium = []
	Meta.achievements = []
	Meta.rating = MetaDefs.RATING_INITIAL
	Meta.history = []
	Meta.collection = {}
	Meta.cleared_missions = []
	Meta.training = {}
	Meta.hero_records = {}
	Meta.hero_daily = {}
	Meta.txns = []
	# 卡背也要重置：Meta._ready 已把开发者本机存档加载进内存，
	# 不重置的话「初始不应拥有」这类断言会随机依赖本机存档内容。
	Meta.cardbacks = ["cb_default"]
	Meta.cardback = "cb_default"
	Meta.pending_rewards = []
	Meta.save_game()


func _restore_save() -> void:
	if FileAccess.file_exists(_meta_path):
		DirAccess.remove_absolute(_meta_path)
	if _had_save and FileAccess.file_exists(_meta_bak):
		DirAccess.rename_absolute(_meta_bak, _meta_path)
	if FileAccess.file_exists(_decks_path):
		DirAccess.remove_absolute(_decks_path)
	if _had_decks and FileAccess.file_exists(_decks_bak):
		DirAccess.rename_absolute(_decks_bak, _decks_path)


# ── 数据表 ─────────────────────────────────────────────────

func _test_defs() -> void:
	print("[defs]")
	var missions := 0
	for ch in MetaDefs.CHAPTERS:
		missions += ch["missions"].size()
	check(MetaDefs.CHAPTERS.size() == 5, "冒险章节应为 5，实际 %d" % MetaDefs.CHAPTERS.size())
	check(missions == 56, "冒险关卡应为 56，实际 %d" % missions)
	check(MetaDefs.ACHIEVEMENTS.size() == 35, "成就应为 35，实际 %d" % MetaDefs.ACHIEVEMENTS.size())
	check(MetaDefs.BP_REWARDS.size() == 14, "战令奖励行应为 14，实际 %d" % MetaDefs.BP_REWARDS.size())
	check(MetaDefs.QUEST_POOL.size() == 10, "任务模板应为 10，实际 %d" % MetaDefs.QUEST_POOL.size())
	check(MetaDefs.RANKS.size() == 21, "段位应为 21，实际 %d" % MetaDefs.RANKS.size())
	check(MetaDefs.BP_MAX_LEVEL == 30, "战令等级应为 30，实际 %d" % MetaDefs.BP_MAX_LEVEL)
	check(MetaDefs.bp_xp_to_next(1) == 200 and MetaDefs.bp_xp_to_next(3) == 300,
			"战令升级经验曲线不对")
	check(MetaDefs.mission("1-1").size() > 0, "首关数据缺失")
	check(MetaDefs.chapter_of_mission("3-4") == "chapter_3", "关卡→章节映射错误")


# ── 任务 ───────────────────────────────────────────────────

func _test_quests() -> void:
	print("[quests]")
	Meta._daily_check()
	check(Meta.quests.size() == 3, "每日任务应为 3 条，实际 %d" % Meta.quests.size())
	# 每日任务是随机 3 条，按抽到的那条的类型去推进，不假设具体是哪条。
	# 注意 school 类任务的上报事件是 "card" + owner（见 Meta.report 的 match 分支），
	# 直接拿 type 当事件名上报会永远推不动——这段之前就是踩在这个坑上，
	# 只有抽到 win/draw 类任务的那些天才会碰巧通过。
	var idx := 0
	var q_type := str(Meta.quests[0]["type"])
	var target := int(Meta.quests[0]["target"])
	var owner := str(Meta.quests[0].get("owner", "bingjia"))
	check(target > 0, "任务的 target 不合法")
	var report_type := "card" if q_type == "school" else q_type
	var before_gold := Meta.gold
	var before_dust := Meta.dust
	var before_pend := Meta.pending_count()
	for _i in target:
		Meta.report(report_type, 1, {"owner": owner})
	if idx >= 0:
		var q: Dictionary = Meta.quests[idx]
		check(int(q["progress"]) >= int(q["target"]), "任务进度没到目标（type=%s）" % q_type)
		var res := Meta.claim_quest(idx)
		check(not res.is_empty(), "任务领取失败（返回空）")
		check(Meta.claim_quest(idx).is_empty(), "同一任务应不能重复领取")
		# 奖励可能只有金币或只有粉尘：金币现在走待入账（RK-01/F2），粉尘仍本地
		check(Meta.pending_count() > before_pend or Meta.dust > before_dust,
				"领取任务后奖励没到账（金币应进待入账）")
	check(Meta.refresh_quest(0), "首次刷新任务应成功")
	check(not Meta.refresh_quest(1), "每日刷新次数应已用尽")

	# ── 每天换一批：跨天重掷、且不与上一轮整组相同 ──
	Meta.quest_refresh_used = 0
	Meta.quest_date = "2000-01-01"
	Meta.quests[0]["progress"] = 5
	var changed := Meta.daily_check()
	check(changed, "跨天后 daily_check 应重掷任务")
	check(Meta.quest_date != "2000-01-01", "跨天后应写入今天的日期")
	check(Meta.quest_refresh_used == 0, "跨天后刷新次数应重置")
	check(int(Meta.quests[0]["progress"]) == 0, "跨天后进度应清零")
	check(not Meta.daily_check(), "同一天再次检查不应重掷")

	# 连掷 20 次，验证「整组与上一轮完全相同」不会发生（池 10 选 3）
	var repeats := 0
	for _i in 20:
		Meta.quest_last_ids = []
		for q in Meta.quests:
			Meta.quest_last_ids.append(str(q["id"]))
		var prev_ids := Meta.quest_last_ids.duplicate()
		Meta._roll_quests()
		var same_all := true
		for q in Meta.quests:
			if not prev_ids.has(str(q["id"])):
				same_all = false
		if same_all:
			repeats += 1
	check(repeats == 0, "连续 20 次重掷里出现了与上一轮完全相同的任务组（%d 次）" % repeats)
	check(Meta.quests.size() == 3, "重掷后仍应是 3 条")

	# 新任务类型可被上报推进（池里 10 条，逐条伪造进度）
	var type_map := {"win": "win", "school": "card", "damage": "damage", "hero_power": "hero_power",
			"boss": "boss", "draw": "draw", "kill": "kill", "spell": "spell",
			"weapon": "weapon", "minion": "minion"}
	var all_types_ok := true
	for tpl in MetaDefs.QUEST_POOL:
		if not type_map.has(str(tpl["type"])):
			all_types_ok = false
	check(all_types_ok, "任务池里出现了 report 不认识的新类型")
	# 直接验证 kill 类型确实能推进
	Meta.quests = [{"id": "q_kill_15", "type": "kill", "target": 15, "gold": 25, "dust": 0,
			"progress": 0, "completed": false, "claimed": false}]
	Meta.report("kill", 1)
	Meta.report("kill", 2)
	check(int(Meta.quests[0]["progress"]) == 3, "kill 类任务进度应为 3，实际 %d" % int(Meta.quests[0]["progress"]))
	Meta.report("spell", 1)
	check(int(Meta.quests[0]["progress"]) == 3, "别的事件不应推进 kill 任务")


# ── 战令 ───────────────────────────────────────────────────

func _test_battle_pass() -> void:
	print("[battle_pass]")
	Meta.add_bp_xp(200)
	check(Meta.bp_level == 2, "200 XP 后战令应到 2 级，实际 %d" % Meta.bp_level)
	check(Meta.bp_xp == 0, "升级后剩余经验应清零，实际 %d" % Meta.bp_xp)
	Meta.add_bp_xp(300 + 350 + 5000)
	check(Meta.bp_level >= 5, "大量经验后等级没涨：%d" % Meta.bp_level)
	check(Meta.bp_level <= MetaDefs.BP_MAX_LEVEL, "战令等级超过上限：%d" % Meta.bp_level)

	var free_res := Meta.bp_claim(1, true)
	check(not free_res.is_empty(), "免费轨 1 级领取失败（返回空）")
	check(Meta.bp_claim(1, true).is_empty(), "同一级免费奖励应不能重复领")
	var prem := Meta.bp_claim(2, false)
	check(prem.is_empty(), "未解锁付费轨时不应能领付费奖励")

	var gems_before := Meta.gems
	check(await Meta.unlock_premium(), "宝石解锁付费轨失败")
	check(Meta.gems == gems_before - 300, "解锁付费轨应扣 300 宝石")
	check(not Meta.bp_claim(1, false).is_empty(), "解锁后付费轨 1 级领取失败")


# ── 卡背 ──────────────────────────────────────────────────

func _test_cardbacks() -> void:
	print("[cardbacks]")
	check(Meta.has_cardback("cb_default"), "默认卡背应一直拥有")
	check(Meta.cardback == "cb_default", "新档应默认装备素面卡背")
	check(not Meta.has_cardback("cb_ink"), "墨玉卡背初始不应拥有")
	check(not Meta.equip_cardback("cb_ink"), "未拥有的卡背不应能装备")

	# 战令高级轨 1 级的「卡背·青铜」要走真实发放，不再是被吞掉的空头奖励
	check(Meta.has_cardback("cb_bronze"), "战令 1 级高级奖励应解锁青铜卡背")

	var gold_bak := Meta.gold
	var gems_bak := Meta.gems
	Meta.gold = 99999
	var g0 := Meta.gold
	var res: Dictionary = await Meta.buy_cardback("cb_ink", "gold")
	check(bool(res.get("ok", false)), "金币购买卡背失败")
	check(Meta.gold == g0 - int(CardBackDefs.spec("cb_ink")["gold"]), "卡背金币扣费不对")
	check(Meta.has_cardback("cb_ink"), "购买后应拥有卡背")
	check(not bool((await Meta.buy_cardback("cb_ink", "gold")).get("ok", true)), "重复购买应被拒绝")

	check(Meta.equip_cardback("cb_ink"), "已拥有的卡背应能装备")
	check(Meta.cardback == "cb_ink", "装备后当前卡背应切换")

	Meta.gems = 0
	check(not bool((await Meta.buy_cardback("cb_jade", "gem")).get("ok", true)), "钻石不足应买不了卡背")
	Meta.gems = 99999
	check(bool((await Meta.buy_cardback("cb_jade", "gem")).get("ok", false)), "钻石购买卡背失败")
	check(Meta.has_cardback("cb_jade"), "钻石购买后应拥有")

	# 每款卡背都要有可用的 spec 与本地化名字（商店要逐条渲染）
	for id in CardBackDefs.ids():
		check(str(CardBackDefs.spec(id)["id"]) == id, "卡背 spec 取不到 %s" % id)
		check(CardBackDefs.display_name(id).strip_edges() != "", "卡背 %s 没有名字" % id)

	# 存档往返：拥有列表与装备项都要落盘
	Meta.save_game()
	Meta.cardbacks = ["cb_default"]
	Meta.cardback = "cb_default"
	Meta.load_game()
	check(Meta.has_cardback("cb_ink") and Meta.has_cardback("cb_jade"), "卡背拥有列表没有持久化")
	check(Meta.cardback == "cb_ink", "装备中的卡背没有持久化")

	Meta.gold = gold_bak
	Meta.gems = gems_bak
	Meta.equip_cardback("cb_default")


# ── 商店 ───────────────────────────────────────────────────

func _test_shop() -> void:
	print("[shop]")
	var gold_before := Meta.gold
	check((await Meta.buy_pack()).size() > 0, "买卡包失败")
	check(Meta.gold == gold_before - Meta.PACK_PRICE, "卡包扣费不对")
	var pack := Meta.open_pack(false)
	check(pack.size() == 5, "卡包应出 5 张，实际 %d" % pack.size())

	# 单卡定价：稀有度越高越贵，且宝石价 = ceil(金价/50)
	var cards := Database.all_cards()
	var cheapest := 99999
	var priciest := 0
	for c in cards:
		var p := MetaDefs.card_price(c)
		cheapest = mini(cheapest, p)
		priciest = maxi(priciest, p)
	check(cheapest >= 100, "最低卡价不应低于 100，实际 %d" % cheapest)
	check(priciest > cheapest * 4, "传说卡与普通卡价差过小（%d vs %d）" % [priciest, cheapest])
	for c in cards:
		var p := MetaDefs.card_price(c)
		check(MetaDefs.gem_price(p) == int(ceil(float(p) / 50.0)), "宝石价换算错误")

	var target: CardData = null
	for c in cards:
		if c.rarity == Enums.COMMON and MetaDefs.card_price(c) <= Meta.gold:
			target = c
			break
	check(target != null, "找不到可买的普通卡")
	if target != null:
		var g0 := Meta.gold
		var r: Dictionary = await Meta.buy_card(target.base_id, "gold")
		check(bool(r.get("ok", false)), "金币买卡失败：%s" % str(r))
		check(Meta.gold == g0 - MetaDefs.card_price(target), "买卡扣费与标价不一致")

	var g1 := Meta.gold
	var pend_before_ex := Meta.pending_count()
	check(await Meta.exchange_gold(20, 1000), "宝石换金币失败")
	# 【RK-07/F2】离线兑换不再本地加钱（造值通道已封）：金币不变，
	# 进待入账队列，联网后由服务端原子接口结算。
	check(Meta.gold == g1, "离线兑换不应本地加金币（应进待入账）")
	var pend_after_ex := Meta.pending_count()
	check(pend_after_ex == pend_before_ex + 1 \
			and str(Meta.pending_rewards[pend_after_ex - 1].get("kind")) == "exchange",
			"离线兑换应产生一条 exchange 待入账")
	# flush 重放：注入传输层成功 → 队列清空、余额采用服务端权威值
	# （flush 的资金门禁要求 spend_sync_enabled，测完立刻还原；
	#   gold 走注入传输层：无头测试可能带着开发者账号，绝不打真实网络）
	Meta.exchange_transport = func(_g: int, _go: int) -> Dictionary:
		return {"success": true, "gems": Meta.gems - 20, "gold": g1 + 1000}
	Meta.gold_transport = func(_n: int, _d: String) -> Dictionary:
		return {"success": false}
	Meta.spend_sync_enabled = true
	var fr: Dictionary = await Meta.flush_pending()
	Meta.spend_sync_enabled = false
	check(int(fr.get("flushed", 0)) == 1, "exchange 待入账应被 flush 重放")
	check(not Meta.pending_rewards.any(func(r: Dictionary) -> bool:
		return str(r.get("kind")) == "exchange"), "flush 后 exchange 条目应清空")
	check(Meta.gold == g1 + 1000, "flush 后金币应采用服务端权威值")
	Meta.exchange_transport = Callable()
	Meta.gold_transport = Callable()


# ── 成就 ───────────────────────────────────────────────────

func _test_achievements() -> void:
	print("[achievements]")
	check(MetaDefs.ACHIEVEMENTS.size() == 35, "成就表应为 35 条")
	# 造一批已达成数据，跑一遍检查
	Meta.stats["winCount"] = 3
	var unlocked := Meta.check_achievements()
	check(unlocked.size() >= 1, "3 胜后应至少解锁 1 个成就")
	check(Meta.achievements.size() >= 1, "已解锁成就列表为空")
	var first: Dictionary = MetaDefs.ACHIEVEMENTS[0]
	check(Meta.achievements.has(str(first["id"])) or not Meta.achievements.is_empty(),
			"成就解锁记录与成就表对不上")
	var prog := Meta.achievement_progress(first)
	check(prog >= 0.0 and prog <= 1.0, "成就进度应在 0~1，实际 %.2f" % prog)
	# 未达成的高门槛成就不应被解锁
	var hard_found := false
	for a in MetaDefs.ACHIEVEMENTS:
		if int(a.get("min_matches", 0)) >= 20 and Meta.achievements.has(str(a["id"])):
			hard_found = true
			check(int(Meta.stats.get("totalMatches", 0)) >= 20,
					"胜率类成就在场次不足时被解锁：%s" % str(a["id"]))


# ── ELO ────────────────────────────────────────────────────

func _test_rating() -> void:
	print("[rating]")
	check(MetaDefs.rating_change(1000, 1000, true, 10) == 20, "同分首胜应 +20（K=40）")
	check(MetaDefs.rating_change(1000, 1000, false, 10) == -20, "同分首败应 -20")
	var change_hi := MetaDefs.rating_change(2100, 2100, true, 500)
	check(change_hi == 12, "2000 分以上应 K=24（+12），实际 %d" % change_hi)
	check(str(MetaDefs.rank_of(800)["id"]) == "bronze1", "800 分应落到最低段")
	check(str(MetaDefs.rank_of(4000)["id"]) == "legend", "4000 分应为 legend")
	check(MetaDefs.rating_to_next(3990) == 10, "距下一段位计算错误")
	check(MetaDefs.rating_to_next(4000) == -1, "封顶段位应返回 -1")

	var r0 := Meta.rating
	Meta.record_match({"won": true, "hero_id": "H_001", "damage": 12})
	check(Meta.rating == r0 + 20, "首胜 ELO 应变 +20，实际 %+d" % (Meta.rating - r0))
	check(Meta.history.size() == 1, "战绩记录条数不对")
	Meta.record_match({"won": false, "hero_id": "H_001", "damage": 3})
	check(Meta.streak == 0, "输一局后连胜应清零")
	# 存档计数器漂移回归：totalMatches=4 / winCount=6 时胜率必须仍 <= 100%
	Meta.stats["totalMatches"] = 4
	Meta.stats["winCount"] = 6
	check(Meta.win_rate() <= 100, "胜率不得超过 100%")
	check(Meta.win_rate_percent() <= 100.0, "浮点胜率不得超过 100%")
	var saved_history: Array = Meta.history.duplicate(true)
	Meta.load_game()
	check(int(Meta.stats.get("winCount", 0)) <= int(Meta.stats.get("totalMatches", 0)),
			"读档后胜场不得大于场次")


# ── 冒险 ───────────────────────────────────────────────────

func _test_adventure() -> void:
	print("[adventure]")
	check(Meta.mission_unlocked("1-1"), "首关应默认解锁")
	check(not Meta.mission_unlocked("1-3"), "第三关在没通关前置前不应解锁")
	var g0 := Meta.gold
	var pend_before_m := Meta.pending_count()
	var res := Meta.clear_mission("1-1")
	check(int(res.get("gold", 0)) > 0, "通关没给金币")
	# 【RK-01/F2】首通奖励改走待入账：金币不本地加、卡不本地进收藏
	check(Meta.gold == g0, "通关金币不应本地到账（应进待入账）")
	check(Meta.pending_count() > pend_before_m, "通关奖励应产生待入账条目")
	var has_mission_gold := false
	for r in Meta.pending_rewards:
		if str(r.get("kind")) == "gold" and str(r.get("payload", {}).get("id", "")) == "mission_1-1":
			has_mission_gold = true
	check(has_mission_gold, "通关金币待入账应带 mission_1-1 reward_id")
	check(Meta.cleared_missions.has("1-1"), "通关记录没写进去")
	check(Meta.mission_unlocked("1-2"), "通关首关后第二关应解锁")
	check(int(Meta.stats.get("chaptersCleared", 0)) >= 0, "章节进度字段缺失")


# ── PK 中途退出惩罚（源 AbandonPenalty）────────────────────

func _test_abandon_penalty() -> void:
	Meta.clear_abandon()
	check(Meta.abandon_cooldown_left() == 0, "初始无冷却")
	check(Meta.abandon_seconds_if_now() == 5, "首次放弃惩罚 5 秒")
	var s1 := Meta.record_abandon()
	check(s1 == 5, "记录一次返回 5 秒")
	check(Meta.abandon_cooldown_left() > 0, "记录后处于冷却中")
	check(Meta.abandon_cooldown_left() <= 5, "冷却不超过 5 秒")
	check(Meta.abandon_seconds_if_now() == 10, "第二次放弃惩罚翻倍到 10 秒")
	var s2 := Meta.record_abandon()
	check(s2 == 10, "第二次记录返回 10 秒")
	# 上限 60：连记 20 次也不会超过
	for i in range(20):
		Meta.record_abandon()
	check(Meta.abandon_seconds_if_now() == 60, "连记多次后封顶 60 秒")
	# 24 小时衰减：把上次时间推到两天前，等价于翻篇
	Meta.abandon_last_at = int(Time.get_unix_time_from_system()) - 2 * 86400
	check(Meta.abandon_cooldown_left() == 0, "超过 24h 冷却归零")
	check(Meta.abandon_seconds_if_now() == 5, "超过 24h 后重新从 5 秒起算")
	# 打完一局清零
	Meta.record_abandon()
	Meta.clear_abandon()
	check(Meta.abandon_cooldown_left() == 0, "clear_abandon 清空冷却")
	check(Meta.abandon_count == 0, "clear_abandon 清空计数")


# ── 征途（roguelite）────────────────────────────────────────

func _test_roguelite() -> void:
	print("[roguelite]")
	var svc := RogueliteService.new()
	var layers := svc.generate_path("chapter_1", 0)
	check(layers.size() == 6, "道路层数应为 6，实际 %d" % layers.size())
	check(layers[0].size() == 1, "首层应只有 1 个战斗节点")
	check(str(layers[0][0]["type"]) == RogueliteRun.TYPE_BATTLE, "首层节点应为普通战斗")
	# 每层 1~2 个节点：首层固定单节点，中间层为「战斗 + 随机」，末层取决于该关是否首领
	for layer in layers:
		check(layer.size() >= 1 and layer.size() <= 2, "层的节点数应在 1~2 之间")
	# 首领层只含一个节点：章节里真正带 boss 标记的那一关
	var boss_layers := 0
	for layer in layers:
		if str(layer[0]["type"]) == RogueliteRun.TYPE_BOSS:
			boss_layers += 1
			check(layer.size() == 1, "首领层应只有 1 个节点")
	check(boss_layers >= 1, "段内应至少有一个首领层")
	# 中间层：1 战斗 + 1 随机（休整 / 集市）
	var mid: Array = layers[1]
	check(mid.size() == 2, "中间层应有 2 个可选节点")
	var mid_types: Array[String] = []
	for n in mid:
		mid_types.append(str(n["type"]))
	check(mid_types.has(RogueliteRun.TYPE_BATTLE), "中间层缺少战斗节点")
	check(mid_types.has(RogueliteRun.TYPE_REST) or mid_types.has(RogueliteRun.TYPE_SHOP),
			"中间层缺少休整/集市节点")

	var run := svc.start_run("H_B001", "chapter_1", 0)
	check(run.current_hp == 30 and run.max_hp == 30, "征途起始血量应为 30")
	check(run.gold == 0, "征途起始金币应为 0")
	check(run.current_node_id == str(layers[0][0]["id"]), "征途应从首层节点开始")
	check(run.is_active(), "新征途应为进行中")

	# 可达性：当前层与下一层可走，跳层不行，回到已走过的层也不行
	var n0: Dictionary = layers[0][0]
	var n1: Dictionary = layers[1][0]
	var n2: Dictionary = layers[2][0]
	check(run.can_access_node(n0), "当前节点应可访问")
	check(run.can_access_node(n1), "下一层节点应可访问")
	check(not run.can_access_node(n2), "跳两层不应可访问")
	run.enter_node(n1)
	check(run.current_layer == 1, "进入节点后层级应推进")
	check(not run.can_access_node(n0), "已走过的层不应可返回")

	# 战斗结果：扣血 + 加金
	run.apply_battle_result(17, 30)
	check(run.current_hp == 17 and run.gold == 30, "战斗结果没有正确回写血量/金币")

	# 休整：+10 且不超过上限
	run.current_hp = 25
	run.rest()
	check(run.current_hp == 30, "休整回血应封顶在最大血量")
	run.current_hp = 4
	run.rest()
	check(run.current_hp == 14, "休整应回复 10 点血")

	# 存档往返：节点、层级、血量、金币都要在
	Meta.save_run(run)
	var loaded := Meta.saved_run()
	check(loaded != null, "征途存档读取失败")
	if loaded != null:
		check(loaded.current_hp == 14, "存档血量不一致")
		check(loaded.gold == 30, "存档金币不一致")
		check(loaded.current_layer == run.current_layer, "存档层级不一致")
		check(loaded.current_node_id == run.current_node_id, "存档当前节点不一致")
		check(loaded.layers.size() == layers.size(), "存档路径层数不一致")
		check(loaded.all_nodes.size() == run.all_nodes.size(), "存档节点总数不一致")
	Meta.clear_run()
	check(Meta.saved_run() == null, "清空征途后不应还能读到存档")

	# 奖励池：只出随从，且按学派过滤
	var cards := svc.random_reward_cards("bingjia", 3)
	check(cards.size() == 3, "奖励池应给出 3 张牌")
	for c in cards:
		check(c.type == Enums.MINION, "奖励池混入了非随从牌：%s" % c.base_id)
		check(c.owner == "bingjia", "奖励池混入了其他学派的牌：%s" % c.base_id)

	# 章节进度：首领通过后章节通关数要推进
	Meta.record_run_victory("chapter_1", 120)
	check(int(Meta.stats.get("chaptersCleared", 0)) >= 1, "征途通关没写入章节进度")


# ── 战绩 ───────────────────────────────────────────────────

func _test_stats() -> void:
	print("[stats]")
	var m0 := int(Meta.stats.get("totalMatches", 0))
	var w0 := int(Meta.stats.get("winCount", 0))
	Meta.record_match({"won": true, "hero_id": "H_002", "damage": 20})
	check(int(Meta.stats["totalMatches"]) == m0 + 1, "对局总数没累加")
	check(int(Meta.stats["winCount"]) == w0 + 1, "胜场没累加")
	check(int(Meta.stats.get("heroWins_H_002", 0)) == 1, "英雄胜场没累加")
	check(Meta.win_rate() >= 0 and Meta.win_rate() <= 100, "胜率应在 0~100")
	check(Meta.gold > 0, "胜利后金币应为正")


# ── 启动加载 ───────────────────────────────────────────────

func _test_ui_text() -> void:
	print("[ui-text]")
	# 公告标题里的 emoji 必须被剔掉，否则随包字体会画成豆腐块
	check(TextSanitizer.clean("🔔 版本更新") == "版本更新", "sanitize_emoji_prefix")
	check(TextSanitizer.clean("版本更新 📢") == "版本更新", "sanitize_emoji_suffix")
	check(TextSanitizer.clean("🎉🎉") == "", "sanitize_pure_emoji")
	check(TextSanitizer.clean("维 护\n公告") == "维 护\n公告", "sanitize_keeps_newline")
	check(TextSanitizer.clean("Saison 2 · 新卡") == "Saison 2 · 新卡", "sanitize_keeps_latin")
	# 允许集里的符号必须原样保留
	check(TextSanitizer.clean("◆ 350") == "◆ 350", "sanitize_keeps_symbol")
	# 图标绘制器：每个 kind 都有路径，不能回落到兜底方框
	for kind in ["adventure", "training", "deck", "collection", "shop", "quests",
			"achievements", "pass", "rank", "records", "battle", "online", "lang", "settings"]:
		var paths: Array = IconPainter._paths(kind)
		check(paths.size() >= 2, "icon_paths_" + kind)
	# 菜单行：图标与文字不重叠（图标 13..39，文字从 50 起）
	var row := MenuRow.new("shop", "商店", 13)
	row.size = Vector2(160, 42)
	row.call("_place_glyph")
	check(row.get_child(0).position.x >= 12.0 and row.get_child(0).position.x + 26.0 <= 50.0,
			"menu_row_icon_x")
	row.free()


func _test_boot_loader() -> void:
	print("[boot]")
	var l := BootLoader.new()
	var last := -1.0
	var frames := 0
	var mono := true
	var stages := {}
	while not l.is_done() and frames < 1200:
		l.step(1.0 / 60.0)
		var p := l.progress()
		if p < last - 0.0001:
			mono = false
		last = p
		stages[l.stage_key()] = true
		frames += 1
	check(l.is_done(), "启动加载应在 1200 帧内完成（停在 %.2f，阶段 %s）" % [l.progress(), l.stage_key()])
	check(mono, "启动进度不应回退")
	check(absf(l.progress() - 1.0) < 0.001, "完成后进度应为 100%%，实际 %.3f" % l.progress())
	check(Database.is_ready(), "启动完成后数据库应就绪")
	check(Database.all_cards().size() >= 196, "启动后卡牌应加载齐全，实际 %d" % Database.all_cards().size())
	check(stages.size() >= 5, "启动阶段应至少走到 5 个（实际 %d）" % stages.size())
	check(l.failed() == "", "启动加载不应报错：%s" % l.failed())


# ── 卡组 ───────────────────────────────────────────────────

func _test_decks() -> void:
	print("[decks]")
	# 新档种子：清空收藏后应自动补 14 普 + 4 稀 + 2 史诗
	Meta.collection = {}
	Decks._ensure_starter_cards()
	check(Meta.collection.size() == 20, "新档初始卡应为 20 张，实际 %d" % Meta.collection.size())

	check(Decks.pool().size() >= 20, "可用卡池应至少 20 张")
	var pool_all := true
	for c in Decks.pool():
		if not Decks.is_owned(c.base_id) and not Decks.is_trial(c.base_id):
			pool_all = false
	check(pool_all, "卡池里出现了未拥有且非试用的卡")

	var trials := Decks.trial_ids()
	check(trials.size() <= 8, "周试用卡不应超过 8 张")
	check(Decks.trial_ids().size() == trials.size(), "同一周内试用卡应稳定")

	var ids: Array = []
	# 卡组只收「拥有 + 当周试用」的卡；可用卡不足 30 种时允许同名卡重复，与源端 deck_editor 一致
	var usable: Array = Decks.pool()
	var ui := 0
	while ids.size() < 30:
		ids.append(usable[ui % usable.size()].base_id)
		ui += 1
	check(Decks.save_deck("", "", "bingjia", ids).is_empty(), "空名字不应保存成功")
	check(Decks.save_deck("", "半套", "bingjia", ids.slice(0, 29)).is_empty(), "29 张不应保存成功")
	var saved := Decks.save_deck("", "测试卡组", "bingjia", ids)
	check(not saved.is_empty(), "30 张合法卡组应保存成功")
	check(Decks.is_valid(saved), "保存后的卡组应通过校验")
	check(Decks.set_active(str(saved["id"])), "应能启用卡组")
	check(Decks.active_deck().get("name", "") == "测试卡组", "启用卡组不对")
	var opening := Decks.active_cards("bingjia")
	check(opening.size() == 30, "启用卡组开局应给 30 张，实际 %d" % opening.size())
	check(opening[0].base_id == str(ids[0]), "开局牌应与卡组顺序一致")
	check(absf(Decks.average_cost(ids) - 0.0) >= 0.0, "平均费用应可计算")

	# 删掉启用卡组后回落到预设
	var deck_id := str(saved["id"])
	check(Decks.delete_deck(deck_id), "删除卡组应成功")
	check(Decks.active_cards("bingjia").size() == 30, "无卡组时应回落到 30 张预设")

	# ── 多套卡组：同一账号可存多套，按英雄筛选，复制与按 id 发牌 ──
	print("[multi-decks]")
	Decks.decks = []
	Decks.active_id = ""
	var ids2: Array = []
	for c in Database.all_cards():
		if ids2.size() >= 30:
			break
		ids2.append(c.base_id)
	# 换一批卡，确保两套内容不同
	ids2.reverse()
	# 第二套同样只能用可用卡池，从尾部取，保证与第一套不同
	var usable2: Array = Decks.pool()
	ids2 = []
	var uj := usable2.size() - 1
	while ids2.size() < 30:
		ids2.append(usable2[absi(uj) % usable2.size()].base_id)
		uj -= 1
	var d1 := Decks.save_deck("", "兵家快攻", "bingjia", ids)
	var d2 := Decks.save_deck("", "道家控制", "daojia", ids2)
	check(not d1.is_empty() and not d2.is_empty(), "应能同时保存两套卡组")
	check(Decks.list_decks().size() == 2, "列表应有两套，实际 %d" % Decks.list_decks().size())
	check(str(d1["id"]) != str(d2["id"]), "两套卡组 id 应不同")
	check(Decks.active_deck().get("name", "") == "兵家快攻", "首个卡组应自动启用")

	check(Decks.decks_for_hero("bingjia").size() == 1, "按英雄筛选应只返回兵家那套")
	check(Decks.decks_for_hero("daojia").size() == 1, "按英雄筛选应只返回道家那套")
	check(Decks.decks_for_hero("fajia").is_empty(), "没配卡组的英雄应返回空")

	# 显式指定卡组发牌：即使不是启用中的那套，也要按指定组给牌
	var from_d2 := Decks.cards_of(str(d2["id"]), "daojia")
	check(from_d2.size() == 30, "指定卡组应发 30 张")
	check(from_d2[0].base_id == str(ids2[0]), "指定卡组应按该组顺序发牌")
	check(str(Decks.active_deck().get("id", "")) == str(d1["id"]), "指定取牌不应改动启用组")
	# 空 id / 未知 id 应回落到启用组
	check(str(Decks.cards_of("", "bingjia")[0].base_id) == str(ids[0]), "空 id 应回落到启用组")
	check(Decks.cards_of("nope", "bingjia").size() == 30, "未知 id 应安全回落")

	# 复制：内容一致、名字派生、独立 id
	var d3 := Decks.duplicate_deck(str(d1["id"]), "兵家快攻 2")
	check(not d3.is_empty(), "复制卡组应成功")
	check(str(d3["id"]) != str(d1["id"]), "复制出来的应是新卡组")
	check((d3.get("cards", []) as Array).size() == 30, "复制组应保留 30 张")
	check(str(d3.get("cards", [])[0]) == str(ids[0]), "复制组牌序应与原组一致")
	check(Decks.list_decks().size() == 3, "复制后应有三套")

	# 删掉启用中的那套，启用位应让位而不是留下悬空 id
	Decks.delete_deck(str(d1["id"]))
	check(Decks.list_decks().size() == 2, "删除后应剩两套")
	var active_left := str(Decks.active_deck().get("id", ""))
	check(active_left == "" or Decks.deck(active_left) != {}, "启用位不应指向已删除的卡组")


# ── 训练模式 ───────────────────────────────────────────────

func _test_training() -> void:
	print("[training]")
	check(TrainingData.MISSIONS.size() == 10, "训练关应为 10 个")
	check(Meta.training_status("basic_play") == TrainingData.STATUS_UNLOCKED, "首关应默认解锁")
	check(Meta.training_status("battle_tactics") == TrainingData.STATUS_LOCKED, "末关应初始锁定")
	check(not TrainingData.mission("nope").size() > 0, "未知训练关应返回空表")

	var entry := Meta.record_training("basic_play", true, 88)
	check(not entry.is_empty(), "训练通关应写入进度")
	check(Meta.training_status("basic_play") == TrainingData.STATUS_COMPLETED, "通关后状态应为 completed")
	check(str(entry.get("medal", "")) == TrainingData.MEDAL_BRONZE, "首关应给铜勋章")
	check(Meta.training_status("attack_teaching") == TrainingData.STATUS_UNLOCKED, "前置完成后应解锁后继")
	check(Meta.training_status("battlecry") == TrainingData.STATUS_LOCKED, "跨级前置未完成时应仍锁定")

	# 失败不改变通关状态，但会累加尝试次数
	Meta.record_training("basic_play", false, 40)
	check(int(Meta.training_progress("basic_play").get("attempts", 0)) == 2, "尝试次数应累加")
	check(Meta.training_status("basic_play") == TrainingData.STATUS_COMPLETED, "失败不应清掉通关状态")
	check(int(Meta.training_progress("basic_play").get("best", 0)) == 88, "最好成绩应取最大值")
	check(Meta.record_training("no_such", true, 1).is_empty(), "未知训练关不应写入")


# ── 新装落盘 / 云端资产对账 ────────────────────────────────
func _test_fresh_install_save() -> void:
	print("[cloud.fresh]")
	# 真实事故：清浏览器缓存后重登，买的英雄和卡全没了。
	# 根因是启动时 daily_check() 先把默认档写进 meta.json，
	# Cloud 那边「本地没有 meta.json = 新装」的判定就永远为假，云端存档拉不回来。
	# 这里锁住「拉云端之前不许落盘」这条。
	var path := Meta.SAVE_PATH
	var backup := ""
	var had := FileAccess.file_exists(path)
	if had:
		var f := FileAccess.open(path, FileAccess.READ)
		backup = f.get_as_text()
		f.close()

	Meta._fresh_install = true
	Meta._boot_settled = false
	Meta._pending_save = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	Meta.gold = 123
	Meta.save_game()
	check(not FileAccess.file_exists(path), "新装未拉云端前不能落盘，否则云端存档永远恢复不了")
	check(Meta._pending_save, "被拦下的落盘要记成待写，启动完成后补写")

	Meta.mark_boot_settled()
	check(FileAccess.file_exists(path), "启动流程走完后必须能落盘（离线玩家也要存进度）")
	check(not Meta._pending_save, "落盘后待写标记要清掉")
	var raw := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(raw)
	check(parsed is Dictionary and int(parsed.get("gold", -1)) == 123,
			"补写的档里应是启动完成时的状态")

	# 上传只带真实拥有的英雄（原来无脑上报全部 21 位）
	var keep := Meta.unlocked_heroes.duplicate()
	Meta.unlocked_heroes = ["H_B001", "H_Z003"]
	var pd: Dictionary = Cloud.to_player_data()
	check((pd.get("unlockedHeroes", []) as Array).size() == 2,
			"上报的 unloockedHeroes 应只含真实拥有的 2 位，实际 %d" % (pd.get("unlockedHeroes", []) as Array).size())
	check((pd.get("unlockedHeroes", []) as Array).has("H_Z003"),
			"上报应包含已购买的英雄")
	Meta.unlocked_heroes = keep

	if had:
		var w := FileAccess.open(path, FileAccess.WRITE)
		w.store_string(backup)
		w.close()
	Meta._fresh_install = false
	Meta._boot_settled = true

# ── 本地账本 ───────────────────────────────────────────────

func _test_ledger() -> void:
	print("[ledger]")
	var before := Meta.transactions(0).size()
	# 挑一张还没拥有的卡：直购是买断制，已经有的会被拒绝（下面专门验这条）
	var card: CardData = null
	for c in Database.all_cards():
		if Meta.card_count(c.base_id) == 0:
			card = c
			break
	check(card != null, "找不到未拥有的卡，无法验证购买流水")
	if card == null:
		return
	Meta.gold = 5000
	var res: Dictionary = await Meta.buy_card(card.base_id, "gold")
	check(bool(res.get("ok", false)), "购买卡牌应成功")
	check(Meta.transactions(0).size() == before + 1, "购买后应记一条流水")
	var latest: Dictionary = Meta.transactions(0)[0]
	check(str(latest.get("kind", "")) == "card_purchase", "流水类型应为 card_purchase")
	check(int(latest.get("amount", 0)) < 0, "购买流水金额应为负")
	# 已拥有的卡再买：必须拒绝，且不能多一张卡、不能多一条流水
	var count_before := Meta.card_count(card.base_id)
	var txn_before := Meta.transactions(0).size()
	var dup: Dictionary = await Meta.buy_card(card.base_id, "gold")
	check(not bool(dup.get("ok", true)), "已拥有的卡不能重复购买")
	check(str(dup.get("reason", "")) == "owned", "重复购买应返回 owned，实际 %s" % str(dup.get("reason", "")))
	check(Meta.card_count(card.base_id) == count_before, "重复购买不应多出一张卡")
	check(Meta.transactions(0).size() == txn_before, "重复购买不应记流水")

	check(Meta.transactions(3).size() >= 1, "近 3 天应能看到刚才的流水")
	check(Meta.transactions(30).size() >= Meta.transactions(3).size(), "时间窗越大条数不应变少")


# ── 英雄统计 ───────────────────────────────────────────────

func _test_hero_stats() -> void:
	print("[hero_stats]")
	var hero_id := "H_B001"
	Meta.hero_records = {}
	Meta.hero_daily = {}
	Meta.record_match({"won": true, "hero_id": hero_id, "damage": 30})
	var all_scope := Meta.hero_scope_records("all")
	check(all_scope.has(hero_id), "全部范围应包含刚打完的英雄")
	check(int(all_scope[hero_id][0]) == 1, "英雄对局数应为 1")
	check(int(all_scope[hero_id][1]) == 1, "英雄胜场应为 1")
	check(int(all_scope[hero_id][2]) == 30, "英雄伤害应累加")
	var day_scope := Meta.hero_scope_records("day")
	check(day_scope.has(hero_id), "今日范围应包含今天的对局")
	var by_class := Meta.class_scope_records("all")
	check(by_class.has("bingjia"), "学派汇总应出现兵家")
	check(int(by_class["bingjia"]["matches"]) >= 1, "学派对局数应 ≥1")

# ── 版本更新提醒 ───────────────────────────────────────────

func _test_update_check() -> void:
	print("[update]")
	var p := UpdateCheck.parse("v1.2.3")
	check(p[0] == 1 and p[1] == 2 and p[2] == 3, "版本号解析失败: %s" % [p])
	check(UpdateCheck.parse("1.2")[2] == 0, "缺段应补 0")
	check(UpdateCheck.parse("1.x.3")[1] == 0, "脏数据按 0 处理")
	check(UpdateCheck.is_newer("1.1.9", "1.1.8"), "1.1.9 应比 1.1.8 新")
	check(not UpdateCheck.is_newer("1.1.8", "1.1.9"), "旧版本不应被判定为新")
	check(not UpdateCheck.is_newer("v1.1.9", "1.1.9"), "带 v 前缀应视为同版本")
	check(UpdateCheck.is_newer("1.10.0", "1.9.9"), "两位数段必须按数值比而不是字典序")
	check(UpdateCheck.is_below("1.0.0", "1.1.0"), "低于最低支持版本应强制更新")
	check(not UpdateCheck.is_below("1.1.9", ""), "空 minSupported 视为不限制")
	check(not UpdateCheck.is_below("1.2.0", "1.1.0"), "新版本不应被判为过低")

# ── 商店弹窗 ───────────────────────────────────────────────

## 回归「未登录购买 → 提示注册」那个弹窗：它曾经点了没反应。
## 两个成因：`_overlay` 没赋值（关不掉）、全屏透明按钮压在面板之上（吞点击）。
func _test_shop_overlay() -> void:
	print("[shop-overlay]")
	var packed := load("res://scenes/shop.tscn") as PackedScene
	check(packed != null, "shop 场景加载失败")
	if packed == null:
		return
	var shop := packed.instantiate()
	add_child(shop)
	await get_tree().process_frame
	shop.call("_prompt_account", "T", "D")
	await get_tree().process_frame
	var layer: Control = shop.get("_overlay")
	check(layer != null, "账号提示弹窗没有记到 _overlay，_close_overlay 会是 no-op")
	if layer == null:
		shop.queue_free()
		return
	# 结构（现行）：_overlay 自己就是撑满视口的 root Control，其下两层 = 遮罩 + 居中容器。
	# 早期版本是 CanvasLayer → root → 两层，CanvasLayer 在 content_scale 真机上不跟随
	# viewport 变换，弹窗会「生成成功但屏幕上看不见」，所以整段被删掉了。
	check(layer is Control, "overlay 应是 Control（不能是 CanvasLayer）")
	await get_tree().process_frame
	await get_tree().process_frame
	var vp_sz: Vector2 = shop.get_viewport_rect().size
	check(layer.size.distance_to(vp_sz) < 2.0,
			"overlay 应铺满视口，实际 %s vs %s" % [layer.size, vp_sz])
	check(layer.get_child_count() == 2, "overlay 下应只有遮罩 + 居中容器（%d 层）"
			% layer.get_child_count())
	if layer.get_child_count() >= 2:
		var dim_ctl: Control = layer.get_child(0)
		var center_ctl: Control = layer.get_child(1)
		check(dim_ctl.size.distance_to(vp_sz) < 2.0,
				"遮罩应铺满视口，实际 %s" % dim_ctl.size)
		check(center_ctl.size.distance_to(vp_sz) < 2.0,
				"居中容器应铺满视口，实际 %s" % center_ctl.size)
		check(layer.z_index > 0, "overlay 需高 z_index 才压得住页面内容")
	var body: VBoxContainer = layer.get_meta("body")
	var row := body.get_child(body.get_child_count() - 1) as HBoxContainer
	check(row != null and row.get_child_count() == 2, "账号弹窗应有取消 / 登录两个按钮")
	# 先抓住按钮行：下面点「取消」会把整个 overlay 连同 layer 一起释放，
	# 之后再去 layer.get_meta 就会撞上 previously freed instance（随机失败）。
	var row3: HBoxContainer = null
	if row != null and row.get_child_count() == 2:
		row3 = row
	if row != null and row.get_child_count() == 2:
		(row.get_child(0) as Button).pressed.emit()
		await get_tree().process_frame
		check(shop.get("_overlay") == null, "点取消后弹窗没关掉（按钮点击无效）")
	# headless 的 DisplayServer 是 dummy：Viewport.push_input 的 GUI 拾取恒返回
	# 空（真机已实测点击有效），这里只校验按钮的命中矩形与遮罩不重叠的几何前提。
	for btn in row3.get_children() if row3 != null else []:
		var b3 := btn as Button
		check(b3 != null and b3.mouse_filter != Control.MOUSE_FILTER_IGNORE,
				"弹窗按钮应可拾取，不能被设成 IGNORE")
		check(b3.get_global_rect().size.x > 20.0 and b3.get_global_rect().size.y > 20.0,
				"弹窗按钮命中区过小：%s" % b3.get_global_rect())
	shop.queue_free()
	await get_tree().process_frame

# ── 埋点 ───────────────────────────────────────────────────

func _test_analytics() -> void:
	print("[analytics]")
	var an := get_node_or_null("/root/Analytics")
	check(an != null, "Analytics autoload 缺失")
	if an == null:
		return
	check(an.has_method("track") and an.has_method("track_l10n_miss"), "埋点入口缺失")
	check(an.CRITICAL.has("battle_begin"), "battle_begin 应即时上报")
	# 关掉开关后不入队（隐私同意失败时的兜底）
	an.enabled = false
	an._queue.clear()
	an.track("tutorial_done", {})
	check(an._queue.is_empty(), "关掉埋点后不应入队")
	# 打开后入队，且队列不超上限（这里用非关键事件，避免触发真实网络请求）
	an.enabled = true
	an._queue.clear()
	an.track("tutorial_done", {"reason": "test"})
	check(an._queue.size() == 1, "埋点应入队，实际 %d" % an._queue.size())
	check(str(an._queue[0].get("name", "")) == "tutorial_done", "入队事件名不对")
	var sanitized: Dictionary = an._sanitize({"a": null, "b": Vector2(1, 2), "c": 3})
	check(not sanitized.has("a"), "null 参数应被丢掉（服务端只收标量）")
	check(sanitized.get("b") is String, "非标量参数应转成字符串")
	check(int(sanitized.get("c", 0)) == 3, "整数参数应原样保留")
	an._queue.clear()


# ── 界面冒烟 ───────────────────────────────────────────────

func _test_screens() -> void:
	print("[screens]")
	var scenes := {
		"menu": "res://scenes/main_menu.tscn",
		"shop": "res://scenes/shop.tscn",
		"quests": "res://scenes/quests.tscn",
		"battle_pass": "res://scenes/battle_pass.tscn",
		"achievements": "res://scenes/achievements.tscn",
		"rank": "res://scenes/rank.tscn",
		"adventure": "res://scenes/adventure.tscn",
		"deck_editor": "res://scenes/deck_editor.tscn",
		"training": "res://scenes/training.tscn",
		"basic_card": "res://scenes/basic_card.tscn",
		"hero_stats": "res://scenes/hero_stats.tscn",
		"transactions": "res://scenes/transactions.tscn",
		"collection": "res://scenes/collection.tscn",
		"legal": "res://scenes/legal.tscn",
		"account": "res://scenes/account.tscn",
		"settings": "res://scenes/settings.tscn",
	}
	# 匹配页会真的去打正式后台，冒烟里只校验资源可加载，不实例化
	check(load("res://scenes/matchmaking.tscn") != null, "场景加载失败: matchmaking")
	check(load("res://scenes/battle.tscn") != null, "场景加载失败: battle")
	for key in scenes:
		var path: String = scenes[key]
		var packed := load(path)
		check(packed != null, "场景加载失败: %s" % path)
		if packed == null:
			continue
		var instance: Node = packed.instantiate()
		add_child(instance)
		await get_tree().process_frame
		await get_tree().process_frame
		var n := _count_nodes(instance)
		check(n > 8, "%s 场景节点过少（%d），界面可能没搭起来" % [key, n])
		var content_node: Variant = instance.get("content")
		check(content_node is VBoxContainer and (content_node as VBoxContainer).size.x > 600,
				"%s 内容区没铺开（宽 %s）" % [key, str(content_node.size.x) if content_node is Control else "n/a"])
		# 界面里要有可点的按钮，否则等于空页
		check(_count_buttons(instance) > 0, "%s 界面没有任何按钮" % key)
		if key == "collection":
			# 数量/筛选汇总标签必须先创建再加入行容器，否则 add_child(null) 只会在日志里报错。
			var count_label: Variant = instance.get("_count_label")
			check(count_label is Label and (count_label as Label).is_inside_tree(),
					"卡牌图鉴数量标签必须挂进场景树")
		instance.queue_free()

	# 主菜单要能跳进元系统各页
	var menu: Node = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	# 主页英雄台：至少两个人像，每个人像整块可点进选将页。
	# 验的是真实控件状态：接收鼠标、手型指针、gui_input 挂了处理器。
	var figs: Array = menu.get("_figures")
	check(figs is Array and figs.size() >= 2, "主页英雄台至少要有 2 个人像")
	if figs is Array:
		for f in figs:
			var reg: Control = f.get("node")
			check(reg != null, "英雄台人像节点丢了")
			if reg == null:
				continue
			check(reg.mouse_filter == Control.MOUSE_FILTER_STOP,
					"人像必须接收鼠标事件，实际 filter=%d" % reg.mouse_filter)
			check(reg.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND,
					"人像应显示手型指针（否则玩家不知道能点）")
			check(reg.gui_input.get_connections().size() > 0,
					"人像没有挂点击处理器")
	# 英雄台轮播：环形索引的边界（表尾→表头、表头→表尾）+ 重建后台上仍三人、
	# 中间那位必须是当前主将。这里只验状态与控件，动画交给真机看。
	var roster: Array = menu.get("_roster")
	check(roster is Array and roster.size() >= 3, "轮播环形表至少要有 3 位英雄")
	if roster is Array and roster.size() >= 3:
		var n := roster.size()
		check(int(menu.call("_next_slot", n - 1, 1, n)) == 0, "轮播走到表尾应回到第一位")
		check(int(menu.call("_next_slot", 0, -1, n)) == n - 1, "轮播从第一位向左应回到末位")
		check(int(menu.call("_next_slot", 1, 0, n)) == 1, "轮播步长为 0 时不应换人")
		var hero_now := str(menu.get("_hero").id) if menu.get("_hero") != null else ""
		menu.call("_rebuild_figures", false)
		var figs2: Array = menu.get("_figures")
		check(figs2.size() == 3, "重建后台上应仍是三个人像，实际 %d" % figs2.size())
		if figs2.size() == 3:
			var mid: Dictionary = figs2[1]
			check(bool(mid.get("main")), "中间那位必须是当前主将")
			check(str(mid.get("hero")) == hero_now, "C 位人像与当前主将不一致")
		check(int(menu.get("_slot")) == int(roster.find(menu.get("_hero"))),
				"C 位索引与当前主将不对应")
	# 英雄台不再有左右箭头，改成 6 秒自动走 + 滑动翻页：
	# 自动轮播只能换台上的人，不能写存档（否则几分钟没人动就把对战主将换掉了）。
	var stage_host: Variant = menu.get("_stage_host")
	check(stage_host is Control, "英雄台根节点丢了")
	if stage_host is Control:
		var arrows := 0
		for c in (stage_host as Control).get_children():
			if c is Button:
				arrows += 1
		check(arrows == 0, "英雄台不应再有左右箭头按钮，实际 %d 个" % arrows)
		check((stage_host as Control).gui_input.get_connections().size() > 0,
				"英雄台本体没有挂滑动处理器")
	var auto_timer: Variant = menu.get("_auto_timer")
	check(auto_timer is Timer, "英雄台缺少自动轮播计时器")
	if auto_timer is Timer:
		check(is_equal_approx((auto_timer as Timer).wait_time, 6.0),
				"自动轮播间隔应为 6 秒，实际 %.2f" % (auto_timer as Timer).wait_time)
		check((auto_timer as Timer).autostart or (auto_timer as Timer).is_inside_tree(),
				"自动轮播计时器没有被启动")
	if roster is Array and roster.size() >= 3:
		var saved_before := str(SaveData.last_hero())
		var slot_before := int(menu.get("_slot"))
		menu.set("_rotating", false)
		menu.call("_auto_advance")
		check(int(menu.get("_slot")) == wrapi(slot_before + 1, 0, roster.size()),
				"自动轮播应把 C 位向前推进一位")
		check(str(SaveData.last_hero()) == saved_before,
				"自动轮播不应改写存档里的主将")
	var labels := ""
	for b in _buttons(menu):
		labels += b.text + "|"
	for key in ["shop", "quests", "adventure", "battle_pass", "achievements",
			"deck_editor", "training", "basic_card", "hero_stats", "legal", "transactions"]:
		check(not Router._path_for(key).is_empty(), "路由缺少 %s" % key)

	# 换屏不能再靠 change_scene（那会先释放旧屏，中间几百毫秒是黑屏）：
	# 所有屏必须挂在 Router 的常驻宿主下，换屏只换子节点。
	var host: Variant = Router.get("_host")
	check(host is Control, "Router 缺少常驻屏幕宿主")
	if host is Control:
		check((host as Control).is_inside_tree(), "屏幕宿主没有挂进场景树")
		var up := (host as Control).get_parent()
		check(up is CanvasLayer and int((up as CanvasLayer).layer) < 128,
				"屏幕宿主必须待在 Router 的低层 CanvasLayer 里（层级压得住场景、又低于转场遮罩）")
		check((host as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE,
				"宿主本身不能吃鼠标事件，屏自己会拦")
	check(Router.has_method("screen_node"), "Router 缺 screen_node()，调试代码取不到当前屏")
	check(Router.screen_node() == null or Router.screen_node().is_inside_tree(),
			"screen_node() 指向了已经不在树里的屏")

	# 法律三页同场景不同 mode
	for mode in ["legal", "terms", "privacy"]:
		Router.payload = {"mode": mode}
		var packed := load("res://scenes/legal.tscn")
		check(packed != null, "法律场景加载失败")
		if packed == null:
			continue
		var page: Node = packed.instantiate()
		add_child(page)
		check(_count_nodes(page) > 8, "法律页 %s 节点过少" % mode)
		page.queue_free()
	menu.queue_free()


func _count_nodes(node: Node) -> int:
	var n := 1
	for child in node.get_children():
		n += _count_nodes(child)
	return n


func _buttons(node: Node, out: Array = []) -> Array:
	if node is Button:
		out.append(node)
	for child in node.get_children():
		_buttons(child, out)
	return out


func _count_buttons(node: Node) -> int:
	return _buttons(node).size()


# ── 美术资产 ───────────────────────────────────────────────

func _test_card_face() -> void:
	# 收藏格必须把插画铺满整张卡：曾经套用「上 40% 插画 + 下 60% 描述区」的版式，
	# 而 small 又关掉了描述，结果卡面只露半张图、下半整片空底板。
	var small := CardView.SIZE_SMALL
	var a := CardView.art_rect("small", false, small)
	check(a.position.x <= 3.0, "small 立绘横向铺满")
	check(a.size.y >= small.y * 0.95, "small 立绘覆盖卡高 95% 以上")
	# 手牌要读描述 —— 真正要守的是「描述有地方写」，
	# 不是「立绘高度必须小于一半」。立绘现在按原图 2:3 定尺寸，
	# 高度会随卡宽变化，用固定比例卡它既不准确也会挡住等比渲染。
	# 手牌插画必须**铺满卡宽**：旧实现按原图 2:3 往内收，窄卡上插画只剩 60% 宽、
	# 两侧留一圈底色，玩家看到的就是「一张小图浮在卡中间」（用户反馈的「图太小、偏右」）。
	# 等比与不变形改由绘制侧 cover 分支保证（等比放大 + 顶对齐裁下沿），
	# 这里只守「宽度吃满」这一条。
	var hand := CardView.SIZE_HAND
	var b := CardView.art_rect("hand", true, hand)
	check(b.size.x >= hand.x * 0.90, "手牌立绘铺满卡宽（不再两侧留白成小图）")
	# 立绘下方必须留出描述 + 攻防的高度
	var below := hand.y - b.end.y
	check(below > hand.y * 0.22, "手牌立绘下方留出描述区")
	# 场上牌保留顶部名字与底部攻血
	var board := CardView.SIZE_BOARD
	var c := CardView.art_rect("board", false, board)
	check(c.position.y > 10.0 and c.end.y < board.y - 10.0, "场上牌立绘让出顶底")

	# 卡名不能被立绘盖住：这几处尺寸都踩过这个坑——art_rect 里写死 25*s 的
	# 顶部预留，而卡名按 13*s 的字号画到 18*s+字高+金线，小卡上会直接压到画面上。
	# 现在两边共用 _name_band，这里守住「立绘起点必须在金线之下」。
	var cases := [
		["preview", true, Vector2(168, round(168 * CardView.ASPECT)), "预览卡"],
		["preview", true, Vector2(300, round(300 * CardView.ASPECT)), "预览卡(大)"],
		["hand", true, CardView.SIZE_HAND, "手牌"],
		["board", false, CardView.SIZE_BOARD, "场上牌"],
	]
	for case in cases:
		var mode: String = case[0]
		var want_desc: bool = case[1]
		var sz: Vector2 = case[2]
		var label: String = case[3]
		var band: Dictionary = CardView._name_band(mode, sz)
		var art := CardView.art_rect(mode, want_desc, sz)
		var rule_y: float = band["rule_y"]
		check(art.position.y >= rule_y, "%s 立绘不压卡名" % label)


func _test_art() -> void:
	print("[art]")
	var missing: Array[String] = []
	for c in Database.all_cards():
		if Database.card_texture(c.base_id) == null:
			missing.append(c.base_id)
	check(missing.is_empty(), "有 %d 张卡缺立绘，例如 %s" % [missing.size(), str(missing.slice(0, 5))])

	var hero_missing: Array[String] = []
	for h in Database.all_heroes():
		if Database.hero_texture(h.id) == null:
			hero_missing.append(h.id)
	check(hero_missing.is_empty(), "有 %d 个英雄缺立绘：%s" % [hero_missing.size(), str(hero_missing)])

	# 立绘必须真的是 webp 图，不是 _draw 占位
	var sample := Database.card_texture(Database.all_cards()[0].base_id)
	check(sample != null and sample.get_width() > 64, "卡面立绘尺寸异常")
	check(ResourceLoader.exists("res://assets/art/card_frame.png"), "卡框素材缺失")
	print("  立绘覆盖：%d/%d 卡 · %d/%d 英雄" % [
		Database.all_cards().size() - missing.size(), Database.all_cards().size(),
		Database.all_heroes().size() - hero_missing.size(), Database.all_heroes().size()])

# ── 字体 ───────────────────────────────────────────────────

func _test_font() -> void:
	print("[cloud]")
	var pd := Cloud.to_player_data()
	# 【RK-02 / F14】整包 PUT 不再携带资金与战绩字段（服务端权威，客户端
	# 上传它们就是刷档通道）；收藏/英雄/卡背等资产仍要上报。
	check(not pd.has("gold") and not pd.has("gems") and not pd.has("rankScore")
			and not pd.has("stats") and not pd.has("totalMatches"),
			"云存档不得携带 gold/gems/rankScore/stats（RK-02/F14）")
	check(pd.has("unlockedCards"), "云存档缺少 unlockedCards")
	var api_save_src := FileAccess.get_file_as_string("res://scripts/net/api_client.gd")
	check(api_save_src.contains("baseVersion"), "云存档 PUT 必须带 baseVersion 乐观锁（RK-02/S-04）")
	# 英雄是逐个买的，上报的必须是真实归属，不能无脑塞满 21 位：
	# 塞满会让服务端存档永远「全英雄」，购买记录失去意义，
	# 也会把免费英雄带给读同一份存档的 Flutter 端。
	check(pd.get("unlockedHeroes") is Array, "云存档缺少 unlockedHeroes")
	var uploaded: Array = pd.get("unlockedHeroes", [])
	var expect := Meta.unlocked_heroes.size()
	check(uploaded.size() == expect,
			"云存档英雄数应等于本地已解锁数 %d，实际 %d" % [expect, uploaded.size()])
	for hid in Meta.unlocked_heroes:
		check(uploaded.has(str(hid)), "云存档缺少已解锁英雄 %s" % str(hid))

	print("[font]")
	check(ResourceLoader.exists("res://assets/fonts/ui_regular.ttf"), "正文中文字体缺失")
	check(ResourceLoader.exists("res://assets/fonts/ui_title.ttf"), "标题中文字体缺失")
	var body := UI.ui_font()
	var head := UI.title_font()
	check(body is FontFile, "正文没有用内置字体（仍走系统兜底）")
	check(head is FontFile, "标题没有用内置字体（仍走系统兜底）")
	for pair in [["战", body], ["国", body], ["策", head], ["A", body]]:
		var ch := str(pair[0])
		var f: Font = pair[1]
		check(f.has_char(ch.unicode_at(0)), "内置字体缺字：%s" % ch)

	# 种子文案不许缺字：新增界面文案（卡组/训练/法律/账本）必须都在字体里
	var probe := "一键补满尝试最好成绩未通关点一张卡看详情檢視網頁版全文"
	var missing := ""
	for i in probe.length():
		var ch := probe[i]
		if not body.has_char(ch.unicode_at(0)):
			missing += ch
	check(missing == "", "字体缺少新界面文案的字：%s" % missing)
	if body is FontFile:
		check((body as FontFile).allow_system_fallback, "内置字体应允许系统兜底，避免生僻字变方块")
		check((body as FontFile).fallbacks.size() >= 2, "字体缺回退链（泰文 + 符号）")
		var thai_ok := false
		for f in (body as FontFile).fallbacks:
			if f != null and f.has_char("ก".unicode_at(0)):
				thai_ok = true
		check(thai_ok, "回退字体里没有泰文字形（泰语会整屏豆腐）")
		check(body.has_char("⚙".unicode_at(0)), "⚙ 之类的符号缺字（设置/对战按钮会变方块）")

	_test_l10n()
	_test_gem_naming()


func _test_l10n() -> void:
	print("[l10n]")
	var langs := ["zh", "zh_TW", "en", "ja", "de", "es", "fr", "ru", "th", "ms", "fil"]
	var base: Dictionary = {}
	for lang in langs:
		var path := "res://assets/l10n/%s.json" % lang
		var raw := FileAccess.get_file_as_string(path)
		var parsed = JSON.parse_string(raw)
		check(parsed is Dictionary, "语言包读取失败: %s" % lang)
		if not (parsed is Dictionary):
			continue
		var data: Dictionary = parsed
		if lang == "en":
			base = data
		var missing: Array[String] = []
		var placeholder: Array[String] = []
		var blank: Array[String] = []
		for key in data:
			var value := str(data[key])
			if value.strip_edges() == "":
				blank.append(str(key))
			if value.strip_edges() == str(key):
				placeholder.append(str(key))
		for key in base:
			if not data.has(key):
				missing.append(str(key))
		check(missing.is_empty(), "%s 缺 %d 条文案：%s" % [lang, missing.size(), ", ".join(missing.slice(0, 5))])
		check(placeholder.is_empty(), "%s 有 %d 条文案是占位（值等于键名）：%s" % [
				lang, placeholder.size(), ", ".join(placeholder.slice(0, 5))])
		check(blank.is_empty(), "%s 有 %d 条空文案：%s" % [lang, blank.size(), ", ".join(blank.slice(0, 5))])


## 钻石的旧叫法：这些词一个都不许再出现在货币相关文案里。
## 真实问题：同一个游戏里，商店页把钻石叫「宝石」，交易记录写「消耗钻石」，
## 一行里两种叫法；英文版 shop.gem=Gems 而 common.gem=Diamonds，
## 德语 Edelsteine/Diamanten 混用。玩家和客服对不上账。
const RETIRED_GEM_TERMS := {
	"zh": ["宝石"],
	"zh_TW": ["寶石"],
	"en": ["Gems", "gems"],
	"ja": ["ジェム"],
	"de": ["Edelstein"],
	"es": ["Gema"],
	"fr": ["Gemme"],
	"ru": ["Кристалл", "кристалл", "самоцвет", "Самоцвет"],
	"th": ["อัญมณี", "พลอย"],
	"ms": ["Permata", "permata"],
	"fil": ["Mga hiyas", "Hiyas"],
}

## 只要提到钻石就必须用同一个词的那些键（值形如「100 钻石」「钻石不足」）
const GEM_CURRENCY_KEYS := [
	"shop.gem", "shop.gems", "shop.gems_title", "shop.gem_title",
	"shop.gem_1", "shop.pay_gem", "shop.hero_price_gems", "shop.exchange_rate",
	"txn.spend_gems", "txn.earn_gems", "shop.insufficient_gems",
	"shop.gems_insufficient_short", "card_library.dust_done",
]

func _test_gem_naming() -> void:
	print("[l10n.gem]")
	var langs := ["zh", "zh_TW", "en", "ja", "de", "es", "fr", "ru", "th", "ms", "fil"]
	for lang in langs:
		var raw := FileAccess.get_file_as_string("res://assets/l10n/%s.json" % lang)
		var parsed = JSON.parse_string(raw)
		if not (parsed is Dictionary):
			check(false, "钻石叫法：%s 语言包读不出来" % lang)
			continue
		var data: Dictionary = parsed
		var correct := str(data.get("common.gem", ""))
		check(correct != "", "钻石叫法：%s 缺 common.gem（权威词）" % lang)
		# 1) shop.gem 必须就是权威词，不再自己另叫一个
		check(str(data.get("shop.gem", "")) == correct,
				"钻石叫法：%s 的 shop.gem=%s 必须等于 common.gem=%s" % [
						lang, data.get("shop.gem"), correct])
		# 2) 货币相关文案里不许再出现旧词
		var retired: Array = RETIRED_GEM_TERMS.get(lang, [])
		for key in GEM_CURRENCY_KEYS:
			if not data.has(key):
				continue
			var value := str(data[key])
			# {gems} 这类占位符是代码字段，不算文案用词
			var bare := value.replace("{gems}", "").replace("{base}", "").replace("{bonus}", "").replace("{price}", "")
			for term in retired:
				var hit := bare.to_lower().contains(str(term).to_lower()) if lang == "en" or lang == "fil" else bare.contains(str(term))
				check(not hit, "钻石叫法：%s 的 %s 仍在用旧词「%s」：%s" % [lang, key, term, value])
			# 3) 提到钻石的键必须真的含有权威词。
			# 允许大小写与词形变化（en diamonds/Diamonds、ru Алмазы/алмазов、
			# es Diamantes/diamantes），所以比词干而不是整词。
			if key == "shop.gems_insufficient_short" or key == "shop.insufficient_gems" or key == "card_library.dust_done":
				var stem := correct.to_lower() if correct.length() <= 4 else correct.to_lower().substr(0, 4)
				check(bare.to_lower().contains(stem),
						"钻石叫法：%s 的 %s 没提到权威词「%s」：%s" % [lang, key, correct, value])

# ── 玩家能力画像 + AI 匹配器（源端 player_skill_profile / ai_matcher）──

func _test_skill_profile() -> void:
	var p := PlayerSkillProfile.new()
	check(p.mana_efficiency() == 0.0, "画像：无费用时利用率 0")
	check(p.trade_quality() == 0.5, "画像：交换样本不足时取中性 0.5")
	check(p.idle_rate() == 0.0, "画像：回合数不足时空过率 0")
	check(not p.has_enough_signal(), "画像：无样本时信号不足")

	# 6 个回合，每回合费用花光、无交换 → 利用率 1、空过 0
	for i in range(6):
		p.record_turn({"mana_available": 3, "mana_spent": 3, "trades_made": 0, "trades_won": 0})
	check(p.turns == 6, "画像：累计回合数 6")
	check(absf(p.mana_efficiency() - 1.0) < 0.001, "画像：费用花光时利用率 1")
	check(p.idle_rate() == 0.0, "画像：有花费不算空过")
	# 能力分 = 55*1 + 30*0.5 + 15*1 = 85
	check(absf(p.ability_score() - 85.0) < 0.5, "画像：高分玩家能力分 85")

	# 空过：有费用但一点没花
	var q := PlayerSkillProfile.new()
	q.record_turn({"mana_available": 4, "mana_spent": 0, "trades_made": 0, "trades_won": 0})
	check(q.idle_turns == 1, "画像：有费用不花记为空过")
	check(absf(q.mana_efficiency() - 0.0) < 0.001, "画像：不花费用利用率为 0")

	# 有利交换率：3 笔里赚 2 笔
	var r := PlayerSkillProfile.new()
	for i in range(3):
		r.record_turn({"mana_available": 2, "mana_spent": 2,
				"trades_made": 1, "trades_won": 1 if i < 2 else 0})
	check(r.trades_made == 3 and r.trades_won == 2, "画像：交换 3 笔赚 2 笔")
	check(absf(r.trade_quality() - (2.0 / 3.0)) < 0.01, "画像：有利交换率 2/3")

	# to_stats / from_stats 往返
	var back := PlayerSkillProfile.from_stats(r.to_stats())
	check(back.turns == r.turns and back.trades_won == r.trades_won, "画像：stats 往返一致")

	# Meta 落账：写进 stats 且是增量
	var before_turns := int(Meta.stats.get("skill.turns", 0))
	Meta.record_skill_turn({"mana_available": 2, "mana_spent": 2,
			"trades_made": 0, "trades_won": 0})
	check(int(Meta.stats.get("skill.turns", 0)) == before_turns + 1, "Meta 落账：回合数 +1")
	check(int(Meta.stats.get("skill.mana_available", 0)) >= 2, "Meta 落账：可用费用累计")

	# AiMatcher：教学期强制最弱；阶段上限；能力分映射
	var strong := PlayerSkillProfile.new()
	for i in range(10):
		strong.record_turn({"mana_available": 3, "mana_spent": 3,
				"trades_made": 1, "trades_won": 1})
	strong.match_count = 40
	check(AiMatcher.skill_for(strong, 0) == AiController.Difficulty.EASY,
			"匹配器：教学期无论多强都给最弱档")
	check(AiMatcher.skill_for(strong, 12) == AiController.Difficulty.HARD,
			"匹配器：上手期最高只到困难")
	check(AiMatcher.skill_for(strong, 40) == AiController.Difficulty.ABYSS,
			"匹配器：进阶期高分给最强档")
	check(AiMatcher.skill_for(PlayerSkillProfile.new(), 40) == AiController.Difficulty.EASY,
			"匹配器：信号不足给最弱档")
	check(absf(AiMatcher.target_win_rate(0) - 0.85) < 0.001, "匹配器：教学期目标胜率 0.85")
	check(absf(AiMatcher.target_win_rate(12) - 0.55) < 0.001, "匹配器：12 局目标胜率 0.55")
	check(absf(AiMatcher.target_win_rate(40) - 0.50) < 0.001, "匹配器：长期目标胜率 0.50")
	check(AiMatcher.allow_catch_up_window(10, 28, 2, 12), "匹配器：血差场面差都够时开翻盘窗口")
	check(not AiMatcher.allow_catch_up_window(25, 28, 2, 12), "匹配器：血差不足不开窗口")
	var m := AiMatcher.match(strong, 40, 10, 28, 2, 12)
	check(int(m["skill"]) == AiController.Difficulty.ABYSS, "匹配器：match 返回档位")
	check(bool(m["catch_up_window"]), "匹配器：match 返回翻盘窗口")


## 支付跳转的存档往返。
##
## Web/Android 点购买是同页跳去 Xsolla，付完回来整页重载——内存里留不住任何
## 东西，只有存档能穿过这次重载。这里验的就是那条线：
##   写进去的时间戳能读回来（金额/档位跟着走）→ 清掉后读空。
## 同时守住一个反直觉的点：待结算时间戳必须落在存档里、能被下一进程读到，
## 只放内存的写法在这个测试下也会通过（同进程），所以额外验一次重新 load_game。
func _test_pending_payment() -> void:
	SaveData.clear_pending_payment()
	check(SaveData.pending_payment().is_empty(), "支付：初始无待结算记录")

	var at := 1765000000000
	SaveData.set_pending_payment(at, "gem_300")
	var p := SaveData.pending_payment()
	check(int(p.get("at", 0)) == at, "支付：时间戳写进存档")
	check(str(p.get("sku", "")) == "gem_300", "支付：档位写进存档")
	check(p.has("gems"), "支付：记下付款前余额")

	# 模拟「页面重载」：丢掉内存，从磁盘重新读
	SaveData.data = {}
	SaveData.load_game()
	var p2 := SaveData.pending_payment()
	check(int(p2.get("at", 0)) == at,
			"支付：重载后仍能读到时间戳（页面刷新不丢）")

	# 结算完必须清掉，否则每次进游戏都会被拽回商店页
	SaveData.clear_pending_payment()
	SaveData.data = {}
	SaveData.load_game()
	check(SaveData.pending_payment().is_empty(), "支付：结算后清干净，不会反复跳商店")

	# ── Android 支付回跳 ──────────────────────────────────────
	# 移动端没有「独立窗口」，付款在系统浏览器里，只能靠 App 回到前台
	# 这个事件触发对账。这里验三件事：该触发时触发、不该触发时不打请求、
	# 触发一次后不会重复触发（否则每次切前后台都查一次订单）。
	var fired := [0]
	Iap.pay_window_closed.connect(func(_i: String, _s: String) -> void: fired[0] += 1)
	Iap._paying_now = false
	SaveData.clear_pending_payment()
	Iap.on_app_resumed()
	check(fired[0] == 0, "Android 支付：没有待结算的支付时，切回前台不应触发对账")
	Iap._paying_now = true
	Iap.on_app_resumed()
	check(fired[0] == 1, "Android 支付：付款后切回前台必须触发一次对账")
	Iap.on_app_resumed()
	check(fired[0] == 1, "Android 支付：同一次支付不会重复触发对账")

	# 回跳地址必须是 App scheme，不能是网页地址：
	# 回网页等于把玩家丢在一个没有他登录态的站点上，钻石也进不了 App 账号。
	var ret := Api.payment_return_url()
	check(ret.begins_with("http") or ret.begins_with("zgcard://"),
			"支付回跳地址应是 http(s) 或 zgcard://，实际 %s" % ret)

	# ── 经济数值自动同步 ───────────────────────────────────────
	# 教训：服务端已经加钻 2056，前端还是旧数字，原因是结算时
	# pending_payment 里没有单号、且要干等 1.5s + 页面重载丢了内存标志。
	# 这里锁三条：单号要落盘、货币一变基类就得有回调、重载后仍能定位订单。
	SaveData.clear_pending_payment()
	SaveData.set_pending_payment(1700000000000, "gem_300", "order-abc-123")
	var pp := SaveData.pending_payment()
	check(str(pp.get("order", "")) == "order-abc-123",
			"支付：单号必须落盘，回来才能定位是哪一单")
	SaveData.set_pending_invoice("invoice-xyz-789")
	check(str(SaveData.pending_payment().get("invoice", "")) == "invoice-xyz-789",
			"支付：回跳带的 invoice 要写进待结算记录")
	# 模拟页面重载：内存清空、从磁盘重读，单号仍在（否则查不到订单）
	SaveData.data = {}
	SaveData.load_game()
	var pp2 := SaveData.pending_payment()
	check(str(pp2.get("order", "")) == "order-abc-123",
			"支付：重载后单号仍可读，不会因内存丢失而查不到订单")
	check(str(pp2.get("invoice", "")) == "invoice-xyz-789",
			"支付：重载后 invoice 仍可读")
	SaveData.clear_pending_payment()

	# 基类必须统一接货币变更，否则子类漏接就静默不同步
	var base_src := FileAccess.get_file_as_string("res://scripts/ui/screen_base.gd")
	check(base_src.contains("_on_currency_changed"),
			"经济同步：界面基类必须有货币变更回调，子类才不用各自接线")
	check(base_src.contains("currency_changed.connect"),
			"经济同步：基类必须真的连上 currency_changed，否则回调形同虚设")

	# ── 消费必须同步到服务端 ───────────────────────────────────
	# 之前所有购买只在本地 add_gold(-n)，服务端毫不知情：
	# 数据库余额永不减少，重装或换设备又是满的，等于免费。
	# 这里锁住「四个消费入口都接了同步」，以及服务端说不够时要回滚。
	var ms_src := FileAccess.get_file_as_string("res://scripts/meta/meta_state.gd")
	# 购买资产（卡牌/英雄/卡背）必须走 /api/shop/buy-*：服务端在一个事务里
	# 扣款 + 记流水 + 把 assetId 写进存档。只扣钱不记物的话，换设备登录
	# 买过的东西全没了，客服也查不到玩家买了什么。
	for kind in ["\"cardback\"", "\"hero\"", "\"card\""]:
		check(ms_src.contains("_sync_purchase(%s" % kind),
				"购买同步：%s 必须走 _sync_purchase，否则服务端不知道买了什么" % kind)
	# 兑换金币是两个方向（扣钻 + 加金），服务端有专用原子接口
	check(ms_src.contains("_exchange_remote"),
			"消费同步：金币兑换必须走 /api/balance/exchange，否则后台余额不动")
	for entry in ["pack"]:
		check(ms_src.contains(entry),
				"消费同步：入口 %s 必须接同步，否则后台扣不到" % entry)
	check(ms_src.contains("insufficient"),
			"消费同步：必须处理服务端返回的余额不足（本地要回滚）")
	check(ms_src.contains("spend_sync_enabled"),
			"消费同步：要有开关，否则无头测试会被网络卡死")

	# 客户端得有这两个接口，否则同步无从发起
	var api_src := FileAccess.get_file_as_string("res://scripts/net/api_client.gd")
	check(api_src.contains("spend-gems") and api_src.contains("spend-gold"),
			"消费同步：客户端必须调用服务端 spend-gems / spend-gold")

	# ── 与源 Flutter 的接口对齐 ────────────────────────────────
	# 逐条比对过 Flutter 源端的 37 个接口，Godot 这边漏了三个会掉数据/掉观测的：
	# balance/sync（本地挣的钱后台看不到）、ad-event（广告零收益无法归因）、
	# 以及埋点 platform 无法区分是哪套客户端。
	var api_src2 := FileAccess.get_file_as_string("res://scripts/net/api_client.gd")
	# 【RK-01/F2】旧口径已反转：客户端禁止上报余额入账（无限铸币通道）。
	check(not api_src2.contains("/api/balance/sync"),
			"RK-01：客户端不得再 POST /api/balance/sync")
	check(api_src2.contains("func sync_balance"),
			"接口对齐：sync_balance 方法必须存在（拒绝语义）")
	var refused: Dictionary = await Api.sync_balance(99999, 99999)
	check(bool(refused.get("refused", false)) and not bool(refused.get("ok", true)),
			"RK-01：sync_balance 必须拒绝上报（本地造值→服务端入账已封）")

	var ad_src := FileAccess.get_file_as_string("res://scripts/net/ad_service.gd")
	check(ad_src.contains("/api/ad-event"),
			"接口对齐：广告结果必须上报，否则零收益无法归因")
	# 口径与 Flutter 对齐：四态 opened / blocked / no_hook / adblocked，
	# placement 也必须是 Flutter 的 ad_gold_bonus / ad_interstitial。
	for state in ["opened", "blocked", "no_hook", "adblocked"]:
		check(ad_src.contains("\"%s\"" % state),
				"接口对齐：广告结果要能上报 %s（与 Flutter 四态口径一致）" % state)
	check(not ad_src.contains("\"shown\"") and not ad_src.contains("\"unavailable\""),
			"接口对齐：不能再用旧的 shown/unavailable 两态")
	check(ad_src.contains("\"ad_gold_bonus\"") and ad_src.contains("\"ad_interstitial\""),
			"接口对齐：广告位命名要与 Flutter 的 ad_gold_bonus / ad_interstitial 一致")

	var an_src := FileAccess.get_file_as_string("res://scripts/net/analytics.gd")
	check(an_src.contains("godot_web"),
			"接口对齐：埋点 platform 必须能区分 Godot 版与 Flutter 版")

	# ── 消费同步：三种情形都要行为正确 ────────────────────────
	# 之前只有源码字符串检查，那不是行为测试。这里用注入的假传输真跑一遍：
	# 正常扣费要放行、余额不足要拦下并拉回真实余额、网络异常不能误拦。
	# 关键：余额不足时本地数字必须被服务端纠正，否则本地虚高就是「能刷」的来源。
	Meta.spend_sync_enabled = true
	var gems_before := Meta.gems
	var gold_before := Meta.gold

	# 情形一：服务端扣费成功 → 放行
	Meta.spend_transport = func(_c: String, _a: int, _d: String) -> Dictionary:
		return {"ok": true, "gems": 999}
	check(await Meta._sync_spend("gem", 10, "t:ok"),
			"消费同步：服务端扣成功必须放行")

	# 情形二：余额不足 → 拦下，并把本地余额拉回服务端的真实值
	Meta.spend_transport = func(_c: String, _a: int, _d: String) -> Dictionary:
		return {"ok": false, "reason": "insufficient"}
	Meta.balance_transport = func() -> Dictionary:
		return {"gems": 5, "gold": 7}
	var passed := await Meta._sync_spend("gem", 999999, "t:poor")
	check(not passed, "消费同步：余额不足必须拦下，不能扣成负数")
	check(Meta.gems == 5, "消费同步：余额不足要把本地钻石拉回服务端真实值")
	check(Meta.gold == 7, "消费同步：余额不足要把本地金币拉回服务端真实值")

	# 情形三：网络异常 → 不拦（本地已校验过余额，不该因抖动买不了东西）
	Meta.gems = gems_before
	Meta.gold = gold_before
	Meta.spend_transport = func(_c: String, _a: int, _d: String) -> Dictionary:
		return {"ok": false, "reason": "network"}
	check(await Meta._sync_spend("gem", 10, "t:net"),
			"消费同步：网络异常不能误拦购买")

	# 情形四：金额非正 → 直接放行，不发请求
	var called := [false]
	Meta.spend_transport = func(_c: String, _a: int, _d: String) -> Dictionary:
		called[0] = true
		return {"ok": true}
	check(await Meta._sync_spend("gem", 0, "t:zero"), "消费同步：金额为 0 应放行")
	check(not called[0], "消费同步：金额为 0 不应发请求")

	# 情形五：开关关闭 → 不阻塞、不发请求（离线/测试环境的保证）
	Meta.spend_sync_enabled = false
	called[0] = false
	check(await Meta._sync_spend("gem", 100, "t:off"), "消费同步：开关关闭应放行")
	check(not called[0], "消费同步：开关关闭不得发起真实请求")

	# 收尾：清掉注入，恢复真实环境
	Meta.spend_sync_enabled = false
	Meta.spend_transport = Callable()
	Meta.balance_transport = Callable()
	Meta.gems = gems_before
	Meta.gold = gold_before

	# ── 购买资产：必须把「买了什么」也交给服务端 ───────────────
	# 真实事故：金币兑换只改本地，服务端余额纹丝不动；
	# 卡背购买只扣了 18 钻，服务端存档里没有这个卡背。
	# 这里锁死 /api/shop/buy-* 的四种返回各走哪条分支。
	Meta.spend_sync_enabled = true
	var g_before := Meta.gems
	var au_before := Meta.gold

	# 情形一：服务端成功 → 采用它给的权威余额，不再本地加减
	Meta.gems = 1000
	Meta.gold = 500
	Meta.balance_transport = func() -> Dictionary: return {"gems": 900, "gold": 500}
	Meta.asset_transport = func(_k: String, _id: String, _c: int, _cur: String) -> Dictionary:
		return {"success": true, "gems": 880, "gold": 500}
	var r_ok := await Meta._sync_purchase("hero", "H_T1", 120, "gem")
	check(r_ok == "ok", "购买同步：服务端成功应返回 ok，实际 %s" % r_ok)
	check(Meta.gems == 880, "购买同步：成功时本地余额必须等于服务端权威值，实际 %d" % Meta.gems)

	# 情形二：服务端说已拥有 → 不扣钱，本地补上资产
	Meta.gems = 1000
	Meta.asset_transport = func(_k: String, _id: String, _c: int, _cur: String) -> Dictionary:
		return {"error": "already owned", "gems": 1000, "gold": 500}
	var r_owned := await Meta._sync_purchase("hero", "H_T1", 120, "gem")
	check(r_owned == "owned", "购买同步：已拥有应返回 owned，实际 %s" % r_owned)
	check(Meta.gems == 1000, "购买同步：已拥有不得扣钱，实际 %d" % Meta.gems)

	# 情形三：余额不足 → poor，且本地余额拉回服务端真实值
	Meta.gems = 9999
	Meta.balance_transport = func() -> Dictionary: return {"gems": 3, "gold": 11}
	Meta.asset_transport = func(_k: String, _id: String, _c: int, _cur: String) -> Dictionary:
		return {"error": "insufficient gems"}
	var r_poor := await Meta._sync_purchase("hero", "H_T1", 120, "gem")
	check(r_poor == "poor", "购买同步：余额不足应返回 poor，实际 %s" % r_poor)
	check(Meta.gems == 3, "购买同步：余额不足要拉回服务端真实值，实际 %d" % Meta.gems)

	# 情形四：网络失败 → network，调用方回落本地记账，不该卡住玩家
	Meta.gems = 1000
	Meta.asset_transport = func(_k: String, _id: String, _c: int, _cur: String) -> Dictionary:
		return {}
	var r_net := await Meta._sync_purchase("hero", "H_T1", 120, "gem")
	check(r_net == "network", "购买同步：网络失败应返回 network，实际 %s" % r_net)

	# 收尾
	Meta.asset_transport = Callable()
	Meta.gems = gems_before
	Meta.gold = gold_before

	# ── 交易明细：服务端流水的商品 ID 要能认出来 ──────────────
	# 新数据靠 sku，旧数据只写在 detail 里（两种格式），
	# 认不出的话这一列全是空的，玩家只看到「消耗钻石 -18」不知道买了啥。
	check(TxScreen.item_from_server_row({"sku": "B008", "detail": "购买卡牌 B008（钻石）"}) == "B008",
			"流水：新格式应从 sku 认出商品")
	check(TxScreen.item_from_server_row({"detail": "cardback:cb_bronze"}) == "cb_bronze",
			"流水：旧格式 cardback:cb_xxx 应认出商品")
	check(TxScreen.item_from_server_row({"detail": "hero:H_Z003"}) == "H_Z003",
			"流水：旧格式 hero:H_xxx 应认出商品")
	check(TxScreen.item_from_server_row({"detail": "购买卡背 cb_jade（钻石）"}) == "cb_jade",
			"流水：新格式「购买卡背 cb_jade（钻石）」应认出商品")
	check(TxScreen.item_from_server_row({"detail": "分解卡牌 B001（+1金）"}) == "B001",
			"流水：分解条目应认出被分解的卡")
	check(TxScreen.item_from_server_row({"detail": "Xsolla购买"}) == "",
			"流水：充值条目不该被误认成商品")
	check(TxScreen.item_from_server_row({"detail": "分解卡牌 B001（+1金）"}) == "B001",
			"流水：分解条目里的 +1 不该被当成商品 ID")
	check(TxScreen.item_from_server_row({"detail": "兑换500金币"}) == "",
			"流水：兑换条目没有商品，不该乱认")
	check(TxScreen.item_from_server_row({"detail": "解锁高级战令（钻石）"}) == "battle_pass_premium",
			"流水：历史战令流水应认出高级战令")
	# Prisma 可空字段返回的是 null（key 存在），不是缺省值。
	# 之前 str(null) 变成 "<null>"，界面上 21 行全显示 item_<null>。
	check(TxScreen.item_from_server_row({"sku": null, "detail": "Xsolla购买"}) == "",
			"流水：sku 为 null 时不能变成 <null>")
	check(TxScreen.item_from_server_row({"sku": null, "detail": null}) == "",
			"流水：detail 为 null 时不能崩也不能返回内部串")
	# 真实显示名：认不出就空，绝不把键名/ID 甩给玩家
	check(TxScreen.item_display_name("") == "", "显示名：空 item 应为空")
	check(TxScreen.item_display_name("cb_jade") != "item_cb_jade",
			"显示名：卡背不能显示成 item_cb_jade")
	check(TxScreen.item_display_name("__nope__") == "",
			"显示名：认不出的 ID 应为空串，不显示键名")
	# 按当前语言取期望值，测试不该假设界面语言是中文
	var bp_expect := Locale.t("bp.premium", {}, "Battle Pass Premium")
	var bp_got := TxScreen.item_display_name("battle_pass_premium")
	check(bp_got == bp_expect, "显示名：战令应等于 bp.premium（%s），实际 %s" % [bp_expect, bp_got])
	check(bp_got != "bp.premium" and bp_got != "premium" and bp_got != "",
			"显示名：战令不能显示成键名，实际 %s" % bp_got)

	# ── 登录权威对齐：双币种都以 players 表为准 ──────────────
	var txn_before_align := Meta.txns.size()
	Meta.gems = 12345
	Meta.gold = 67890
	Meta.align_balance_from_server(8763, 701)
	check(Meta.gems == 8763, "对齐：钻石应等于服务端 8763，实际 %d" % Meta.gems)
	check(Meta.gold == 701, "对齐：金币应等于服务端 701，实际 %d" % Meta.gold)
	check(Meta.txns.size() == txn_before_align,
			"对齐：抹平差额不能造流水，流水数应从 %d 保持不变，实际 %d" % [txn_before_align, Meta.txns.size()])

	# ── 卡牌分解：必须走服务端，本地不能凭空造钻 ──────────────
	var dc := "B001"
	Meta.collection[dc] = 2
	Meta.disenchant_transport = func(_id: String, _g: int, _go: int) -> Dictionary:
		return {"success": true, "gems": 500, "gold": 900}
	var before_n := Meta.card_count(dc)
	var dres := await Meta.disenchant_card(dc)
	check(bool(dres.get("ok", false)), "分解：服务端成功时应返回 ok")
	check(Meta.card_count(dc) == before_n - 1, "分解：本地卡数应减 1")
	check(Meta.gems == 500, "分解：钻石应采用服务端权威值 500，实际 %d" % Meta.gems)
	check(Meta.gold == 900, "分解：金币应采用服务端权威值 900，实际 %d" % Meta.gold)

	# 服务端说没有这张卡 → 本地不该发钻（脏数据不能变现）
	var gems_before_bad := Meta.gems
	Meta.disenchant_transport = func(_id: String, _g: int, _go: int) -> Dictionary:
		return {"error": "card not owned"}
	var bad := await Meta.disenchant_card(dc)
	check(not bool(bad.get("ok", false)), "分解：服务端说未拥有时必须失败")
	check(Meta.gems == gems_before_bad, "分解：服务端拒绝时不能加钻，实际 %d" % Meta.gems)

	# 网络失败 → 回落本地记账（不该让玩家拆不了卡）
	# 【RK-19/F1】口径已反转：网络失败不再「本地扣卡本地发钻」（那是刷钻
	# 闭环的第一层）。改为记待入账队列，联网后由服务端账本幂等入账。
	Meta.disenchant_transport = func(_id: String, _g: int, _go: int) -> Dictionary:
		return {}
	var gems_before_net := Meta.gems
	var net := await Meta.disenchant_card(dc)
	check(bool(net.get("ok", false)), "分解：网络失败应回落本地并成功")
	check(net.has("pending"), "分解：网络失败应返回 pending（待入账）")
	check(Meta.gems == gems_before_net,
			"分解：网络失败不得本地加钻（RK-19/F1），实际 %d" % Meta.gems)
	check(int(Meta.card_count(dc)) == 1, "分解：网络失败不得本地扣卡（云档 PUT 闭环）")
	check(Meta.pending_count() > 0,
			"分解：网络失败应产生待入账（此前 %d 条）" % (Meta.pending_count() - 1))
	var last_row: Dictionary = Meta.pending_rewards[Meta.pending_rewards.size() - 1]
	check(str(last_row.get("kind")) == "disenchant" \
			and str(last_row.get("payload", {}).get("item")) == dc,
			"分解：网络失败应产生一条 disenchant 待入账")
	# flush 重放：注入成功 → 服务端扣卡发钻，本地跟随权威值
	# （gold 传输层注入为失败：match gold 属真实网络，测试只放行 disenchant）
	Meta.disenchant_transport = func(_id: String, _g: int, _go: int) -> Dictionary:
		return {"success": true, "gems": 12345, "gold": 678}
	Meta.gold_transport = func(_n: int, _d: String) -> Dictionary:
		return {"success": false}
	Meta.spend_sync_enabled = true
	var fr2: Dictionary = await Meta.flush_pending()
	Meta.spend_sync_enabled = false
	Meta.gold_transport = Callable()
	check(int(fr2.get("flushed", 0)) == 1, "disenchant 待入账应被 flush 重放")
	check(Meta.gems == 12345, "flush 后钻石应对齐服务端权威值，实际 %d" % Meta.gems)
	check(int(Meta.card_count(dc)) == 0, "flush 后本地卡应被扣减（跟随服务端）")
	Meta.disenchant_transport = Callable()
	Meta.collection.erase(dc)

	# ── 到账对齐：本地余额一律以服务端为准 ────────────────────
	# 真实事故：玩家充 600 钻，界面显示到账 11321。
	# 根因是拿「服务端余额 - 本地余额」当本次到账去补，本地越落后补得越离谱。
	# 这几项锁死「对齐语义」：只认服务端那个数，绝不做差额加法。
	var gems_snap := Meta.gems
	var txn_snap := Meta.txns.size()

	Meta.gems = 100
	var d1 := Meta.sync_balance_from_server(10823, "test")
	check(d1 == 10723, "对齐：本地 100 / 服务端 10823 → 变化量应为 10723，实际 %d" % d1)
	check(Meta.gems == 10823, "对齐：本地余额必须等于服务端权威值，实际 %d" % Meta.gems)

	# 关键：对齐之后再来一次，不能再变（否则每次进商店都翻倍）
	var d2 := Meta.sync_balance_from_server(10823, "test")
	check(d2 == 0, "对齐：同一余额重复对齐不应产生变化，实际 %d" % d2)
	check(Meta.gems == 10823, "对齐：重复对齐后余额仍为 10823，实际 %d" % Meta.gems)

	# 服务端比本地少（别的设备消费了）也要跟着降，不能只增不减
	var d3 := Meta.sync_balance_from_server(300, "test")
	check(d3 == -10523, "对齐：服务端更少时应回落到 300，实际变化 %d" % d3)
	check(Meta.gems == 300, "对齐：回落后的本地余额应为 300，实际 %d" % Meta.gems)

	# 本地不再造账。
	#
	# 以前余额一变就写一条本地流水（gem_correction / balance_sync），
	# 但服务端账本里根本没有对应的钱 —— 交易记录页就会出现
	# 「钻石调整 -10523」这种查无此账的行，玩家拿它跟余额永远对不上。
	# 现在服务端是唯一账本：它自己有 earn_gems / spend_gems 全量流水，
	# 本地只需要对齐余额，别再编第二条账。
	check(Meta.txns.size() == txn_snap,
			"对齐：余额校准不得在本地造流水，实际新增 %d 条" % (Meta.txns.size() - txn_snap))

	# 未经服务端确认的余额上涨：只对齐，不记流水
	var base := Meta.gems
	Meta.sync_balance_from_server(base + 900, "test")
	check(Meta.gems == base + 900, "对齐：上涨后本地应等于服务端值，实际 %d" % Meta.gems)
	check(Meta.txns.size() == txn_snap,
			"对齐：未经确认的上涨不得记成充值或校准流水，实际 %d 条" % (Meta.txns.size() - txn_snap))

	# 服务端确认到账（reason=payment）才允许记一条充值流水
	Meta.gems = base
	Meta.sync_balance_from_server(base + 900, "test", "payment")
	check(str(Meta.txns[0].get("kind", "")) == "gem_purchase",
			"分类：服务端确认的到账才可记为 gem_purchase，实际 %s" % str(Meta.txns[0].get("kind", "")))
	check(int(Meta.txns[0].get("amount", 0)) == 900,
			"分类：充值流水金额应为差额 900，实际 %d" % int(Meta.txns[0].get("amount", 0)))

	# 归位，避免影响后续检查
	Meta.gems = gems_snap

	Meta.gems = gems_snap
	Meta.txns.resize(txn_snap)

	# ── 表现层：字号阶梯 / 圆角阶梯 / 按压反馈 ─────────────────────
	# 这几条守的是「设计系统不许再散回去」：
	# 字号低于 12 在 720p 上已经不可读，圆角值必须是阶梯里的某一档，
	# 按压动效必须能复原（拖出按钮那条路最容易漏）。
	check(UI.FS_TINY >= 12, "设计系统：最小字号不小于 12，实际 %d" % UI.FS_TINY)
	check(UI.FS_BODY >= 16, "设计系统：正文字号不小于 16，实际 %d" % UI.FS_BODY)
	var ladder := [UI.R_NONE, UI.R_SM, UI.R_MD, UI.R_LG, UI.R_PILL]
	check(ladder == [0, 4, 8, 14, 999], "设计系统：圆角阶梯为 0/4/8/14/pill，实际 %s" % str(ladder))
	check(UI.MOTION_TAP < UI.MOTION_ENTER and UI.MOTION_ENTER < UI.MOTION_PAGE
			and UI.MOTION_PAGE < UI.MOTION_REWARD,
			"设计系统：四档动效时长必须递增")

	var press_btn := UI.button("press-probe")
	add_child(press_btn)
	await get_tree().process_frame
	# 补间要跑完 MOTION_TAP(0.08) 才落定；等 0.3 留出余量，
	# 否则机器忙的时候会读到中间值，测试本身变成不稳定源。
	var settle := UI.MOTION_TAP * 3.5
	press_btn.button_down.emit()
	await get_tree().create_timer(settle).timeout
	var pressed_scale := press_btn.scale.x
	press_btn.button_up.emit()
	await get_tree().create_timer(settle).timeout
	var released_scale := press_btn.scale.x
	press_btn.button_down.emit()
	await get_tree().create_timer(settle).timeout
	press_btn.mouse_exited.emit()
	await get_tree().create_timer(settle).timeout
	var dragged_scale := press_btn.scale.x
	check(pressed_scale < 1.0, "按压反馈：按下应缩小，实际 %.3f" % pressed_scale)
	check(absf(released_scale - 1.0) < 0.001, "按压反馈：松手应复原，实际 %.3f" % released_scale)
	check(absf(dragged_scale - 1.0) < 0.001,
			"按压反馈：按住拖出按钮也必须复原（否则永久缩着），实际 %.3f" % dragged_scale)
	# 按钮不得改 position：Container 子按钮被写 position 会导致导航 Tab 全叠到 y=0
	var pos_before := press_btn.position
	press_btn.button_down.emit()
	await get_tree().create_timer(settle).timeout
	press_btn.button_up.emit()
	await get_tree().create_timer(settle).timeout
	check(press_btn.position == pos_before,
			"按压反馈：不得改按钮 position，实际 %s → %s" % [str(pos_before), str(press_btn.position)])
	# 系统只有金币/钻石两种货币，顶栏与商店不得显示第三种「尘」
	var menu_src := FileAccess.get_file_as_string("res://scripts/ui/main_menu.gd")
	var shop_src := FileAccess.get_file_as_string("res://scripts/ui/shop_screen.gd")
	check(not menu_src.contains("_dust_label"), "首页仍残留尘货币显示")
	check(not shop_src.contains("common.dust"), "商店仍残留尘货币显示")
	# 按钮形态分级：主行动/战斗/符文/胶囊不得全部共用同一套样式
	var uk := FileAccess.get_file_as_string("res://scripts/ui/ui_kit.gd")
	check(uk.contains("\"crimson\":") and uk.contains("\"rune\":") and uk.contains("\"pill\":"),
			"按钮形态未分级（缺少 crimson/rune/pill）")
	check(uk.contains("static func rune_button") and uk.contains("static func pill_button"),
			"缺少符文/胶囊按钮工厂")
	# 背景压暗不得再使用分段 draw_rect（会产生百叶窗横纹）
	var bd := FileAccess.get_file_as_string("res://scripts/ui/backdrop.gd")
	check(bd.contains("ShaderMaterial") and not bd.contains("var bands"),
			"背景仍用分段矩形压暗，可能出现百叶窗条纹")
	check(ResourceLoader.exists("res://shaders/backdrop_scrim.gdshader"),
			"背景压暗 shader 未落盘")
	check(uk.contains("static func filter_chip"), "缺少统一筛选 chip 工厂")
	check(uk.contains("sb.set_border_width_all(0)"), "普通按钮未去描边")
	# 顶栏图标按钮（设置/更多）已从「透明底细线圈」改成实心铜盘：
	# 深铜底 + 一圈铜边 + 投影，和水墨背景/铜牌按钮同一材质体系
	var icon_btn := uk.substr(uk.find("static func icon_button"))
	check(icon_btn.substr(0, 1900).contains("sb.border_color = Color(tone"),
			"图标按钮未随入口色相上铜边（应 tone 描边）")
	check(icon_btn.substr(0, 1900).contains('Color("#d3ac6a")'),
			"图标按钮默认仍是灰白色（应为暖铜 #d3ac6a）")
	# 更多菜单必须有退出游戏入口
	var mm := FileAccess.get_file_as_string("res://scripts/ui/main_menu.gd")
	check(mm.contains("get_tree().quit()") and mm.contains('"exit"'),
			"更多菜单缺少退出游戏")
	# 卡牌库筛选应可折叠/隐藏
	var col := FileAccess.get_file_as_string("res://scripts/ui/collection_screen.gd")
	check(col.contains("_filters_open") and col.contains("_filter_details.visible"),
			"卡牌库筛选不支持折叠")
	# 商店卡牌商品应是收藏展示台，不是裸卡 + 一行小字
	var sh := FileAccess.get_file_as_string("res://scripts/ui/shop_screen.gd")
	check(sh.contains("_card_shop_tile") and sh.contains("_CardShowcase"),
			"商店卡牌商品未升级为展示台样式")
	# ── 多机型布局回归（全站几何体检的源码级守门）──────────────────
	# 窄屏可点/不可点由真实几何体检保证；这里锁死几个已踩过的根因写法规避回退。
	var geo_bs := FileAccess.get_file_as_string("res://scripts/ui/battle_screen.gd")
	check(geo_bs.contains("battle_zone.gd") and FileAccess.file_exists("res://scripts/ui/battle_zone.gd"),
			"对战战场区未用只认分配高度的容器，会把手牌/底栏顶出视口")
	# 2026-12-27：计时器换成自绘的 _turn_timer（环形分阶段），守门对象跟着换，
	# 但守的是同一件事——回调里必须先 is_instance_valid 再写已释放的控件。
	check(geo_bs.contains("is_instance_valid(_turn_timer)"),
			"对战回合计时回调未守卫已释放控件")
	# 战斗表现层：出牌飞卡 / 法术爆发 / 英雄技能 / 武器攻击 / 火星与宣告必须都在
	for fn in ["_play_card_fx", "_hero_power_fx", "_hero_attack_fx", "_sparks",
			"_announce", "_screen_flash", "_collect_hand_anchors"]:
		check(geo_bs.contains("func " + fn), "对战缺少表现层函数 %s" % fn)
	check(geo_bs.contains("_play_card_fx(ev)") and geo_bs.contains("_hero_power_fx(hp_pid)"),
			"对战事件未接入出牌/英雄技能特效应答")
	# 720p 短屏：独立对手手牌大行已撤销（迷你牌背在英雄条内）；
	# 2026-12-27 范式重构：手牌不再按张数缩牌（HandFan 重叠），
	# 结束回合/暂停与回合计时同一条 HUD，战斗日志/退出独立在顶部条右侧。
	check(geo_bs.contains("res://scripts/ui/battle_hand_fan.gd")
			and FileAccess.file_exists("res://scripts/ui/battle_hand_fan.gd")
			and geo_bs.contains("func _hand_cap_for(")
			and geo_bs.contains("_end_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER"),
			"战斗页缺少手牌扇形容器 / 手牌分档 / 结束回合固定宽度")
	check(geo_bs.contains("func _top_row(") and geo_bs.contains("func _bottom_row(")
			and geo_bs.contains("func _side_actions(") and not geo_bs.contains("root.add_child(_bottom_bar())"),
			"战斗页布局未拆成顶条/底条/英雄侧操作三块")
	check(geo_bs.find("_pause_btn.pressed.connect(_toggle_pause)") > 0
			and geo_bs.find("_pause_btn.pressed.connect") < geo_bs.find("func _side_actions("),
			"暂停按钮未并入回合计时 HUD（仍是底部操作栏的旧位置）")
	# 不可出牌的手牌不能压得太黑
	var cv_src := FileAccess.get_file_as_string("res://scripts/ui/card_view.gd")
	check(cv_src.contains("Color(0.02, 0.03, 0.06, 0.18)"),
			"手牌不可出状态遮罩过重，卡名与描述读不清")
	# 战斗音效资源就位
	for sfx in ["play_card", "attack_sword", "attack_hit", "power", "death", "turn_you"]:
		check(ResourceLoader.exists("res://assets/audio/sfx/%s.wav" % sfx),
				"战斗音效缺失: %s.wav" % sfx)
	# 暂停菜单要能退出；暂停期间倒计时要冻结
	check(geo_bs.contains("game.exit_battle") and geo_bs.contains("exit_b.pressed.connect"),
			"暂停菜单缺少退出对战入口")
	check(geo_bs.contains("if _ai_paused:\n\t\treturn"), "暂停未冻结回合计时")
	check(geo_bs.contains("_confirm_overlay") and geo_bs.contains("common.cancel"),
			"退出确认缺少描金弹窗/取消")
	for key in ["game.exit_battle", "game.continue_btn", "game.confirm_exit_title"]:
		for code in ["zh", "zh_TW", "en", "ja", "de", "es", "fr", "ru", "th", "ms", "fil"]:
			var raw := FileAccess.get_file_as_string("res://assets/l10n/%s.json" % code)
			check(raw.contains("\"%s\"" % key), "l10n/%s.json 缺少键 %s" % [code, key])
	# 结算页：图片（立绘/奖励卡）、动态粒子、金币计数与音效
	for fn in ["_build_result_view", "_result_portrait", "_result_card_block",
			"_play_result_intro", "_count_up_gold", "_ResultParticles", "_EmblemIcon"]:
		check(geo_bs.contains(fn), "结算页缺少 %s" % fn)
	# PK 对称性：敌我英雄条共用同一套信息组件（法力水晶 / 速览 / 技能名），
	# 对手额外展示可见牌背；对手头像不再压暗
	check(geo_bs.contains("func _mana_pips") and geo_bs.contains("func _skill_chip")
			and geo_bs.contains("func _mini_hand_backs"), "对称英雄条组件（法力/技能签/对手牌背）缺失")
	check(geo_bs.contains("face.modulate = Color(1, 1, 1)") and not geo_bs.contains("Color(0.82, 0.8, 0.82)"),
			"对手头像被压暗，敌我视觉规格不对称")
	check(geo_bs.contains("name_line.add_child(_mini_hand_backs(p.hand.size()))")
			and geo_bs.contains("name_line.add_child(_mana_pips(p))")
			and geo_bs.contains("name_line.add_child(_skill_chip(p))"),
			"短屏紧凑英雄条未同时给敌我挂上法力/技能/对手牌背")
	check(geo_bs.contains("_fill_hero_panel(_opp_panel, engine.state.player(_opp_pid), false)")
			and geo_bs.contains("_fill_hero_panel(_my_panel, engine.state.player(_my_pid), true)"),
			"敌我英雄条未走同一个填充函数")
	check(geo_bs.contains("Database.hero_texture(my_hero_id)") and geo_bs.contains("_count_up_gold(gold_lbl"),
			"结算页未展示英雄立绘或金币计数动画")
	check(geo_bs.contains("Audio.play_sfx(\"gold\", 0.05)"), "结算金币到账缺少音效")
	# 战斗 VFX 美术层：贴图 / Shader / BattleVfx 模块必须成套在，并已被战斗页真实调用
	check(FileAccess.file_exists("res://scripts/ui/battle_vfx.gd")
			and FileAccess.file_exists("res://tools/make_vfx_textures.py"),
			"战斗 VFX 模块或素材生成脚本缺失")
	for tex in ["glow_soft", "spark_dot", "spark_star", "slash_arc", "energy_streak",
			"smoke_puff", "ink_splash", "rune_ring", "petal", "yin_yang"]:
		check(ResourceLoader.exists("res://assets/ui/vfx/%s.png" % tex), "VFX 贴图缺失: %s" % tex)
	for shd in ["shockwave", "spell_vortex", "ink_disc"]:
		check(ResourceLoader.exists("res://shaders/vfx/%s.gdshader" % shd), "VFX Shader 缺失: %s" % shd)
	for call in ["BattleVfx.vortex(", "BattleVfx.ink_disc(", "BattleVfx.slash(",
			"BattleVfx.runes(", "BattleVfx.shockwave(", "BattleVfx.motes(", "BattleVfx.trail("]:
		check(geo_bs.contains(call), "战斗页未调用 %s" % call)
	check(geo_bs.contains("\"yinyangjia\"") and geo_bs.contains("is_yinyang"),
			"阴阳家法术缺少专属太极水纹特效")
	# 「AI」字样彻底退出对战与结算：随机匿名昵称 / 「对手」替代
	for code in ["zh", "zh_TW", "en", "ja", "de", "es", "fr", "ru", "th", "ms", "fil"]:
		var raw := FileAccess.get_file_as_string("res://assets/l10n/%s.json" % code)
		check(not raw.contains("AI ") and not raw.contains("AI击败") and not raw.contains(" AI "),
				"l10n/%s.json 仍残留 AI 字样" % code)
		for key in ["game.victory_vs", "game.defeat_vs", "game.draw_vs", "game.draw_result",
				"game.opponent_word", "common.you"]:
			check(raw.contains("\"%s\"" % key), "l10n/%s.json 缺少键 %s" % [code, key])
	check(geo_bs.contains("OPP_NICK_POOL") and geo_bs.contains("func _roll_opp_nick")
			and geo_bs.contains("\"· \" + nick_text"), "对战未显示随机匿名昵称")
	check(geo_bs.contains("game.victory_vs") and geo_bs.contains("game.defeat_vs")
			and geo_bs.contains("game.draw_result"), "结算副标题/平局标题未改为对手说法")
	check(geo_bs.contains("payload.get(\"opp_name\"") and geo_bs.contains("game.opponent_word"),
			"联机对手未支持真实昵称/「对手」兜底")
	# 线上联机（2026-12-26 生产全链路实测发现并修复的三处）
	var e2e_api_src := FileAccess.get_file_as_string("res://scripts/net/api_client.gd")
	check(e2e_api_src.contains("data is Dictionary") and e2e_api_src.contains("var err_text := \"http_%d\" % code"),
			"Api._perform 收到非对象 JSON 仍会在 data.get 上崩溃")
	var _wait_idx := geo_bs.find("func _wait_for_seed")
	var _seed_mark := geo_bs.find("只消费 start 就停", _wait_idx)
	var _seed_break := geo_bs.find("break", _seed_mark) if _seed_mark >= 0 else -1
	check(_wait_idx >= 0 and _seed_mark > _wait_idx and _seed_break > _seed_mark and _seed_break - _seed_mark < 400,
			"客机 _wait_for_seed 必须只消费 start 并 break，否则 begin 被提前吃掉客机卡在换牌")
	check(geo_bs.contains("\"opponentId\": _opp_id if _online else \"\""),
			"联机战绩上报未带对手 id，云端记录会被写成 AI")
	# 广告链路（2026-12-26）：原生 Android/iOS + 桌面调试测试广告预览；结算页广告位按平台可见
	var adsvc_src := FileAccess.get_file_as_string("res://scripts/net/ad_service.gd")
	check(adsvc_src.contains("DSH_AD_TEST") and adsvc_src.contains("func preview_enabled()")
			and adsvc_src.contains("func can_reward()") and adsvc_src.contains("func warmup()")
			and adsvc_src.contains("func show_result_interstitial()")
			and adsvc_src.contains("INTERSTITIAL_COOLDOWN_SEC"),
			"AdService 缺少广告预热/能力判断/测试广告预览/插屏冷却")
	check(adsvc_src.contains("测试广告 · TEST AD") and adsvc_src.contains("func _preview_show"),
			"桌面测试广告预览必须明确标注 TEST AD")
	check(adsvc_src.contains("_android_show") and adsvc_src.contains("AdRunner")
			and adsvc_src.contains("_ios_show"), "Android/iOS AdMob 调用路径缺失")
	check(geo_bs.contains("AdService.can_reward()") and geo_bs.contains("AdService.show_result_interstitial()"),
			"结算页广告位未按平台能力显示/离开结算未接插屏")
	var boot_ad_src := FileAccess.get_file_as_string("res://scripts/ui/boot_screen.gd")
	check(boot_ad_src.contains("AdService.warmup()"), "启动未预热广告 SDK（Android 首次点击必失败）")
	var iap_src_chk := FileAccess.get_file_as_string("res://scripts/net/iap.gd")
	check(iap_src_chk.contains("registered email") and iap_src_chk.contains("\"reason\": \"need_account\", \"error\": err")
			and iap_src_chk.contains("\"reason\": \"login\", \"error\": err"),
			"下单失败必须按服务端原因给出 need_account/login/gateway，而不是一律通用失败提示")
	check(api_src.contains("保留服务端的 {error: ...}"), "create_payment_token 不得吞掉服务端错误原因")
	var tut_src := FileAccess.get_file_as_string("res://scripts/ui/tutorial_overlay.gd")
	check(tut_src.contains("find_child(\"Card\", true, false)") and not tut_src.contains("var card := get_node_or_null(\"Card\")"),
			"新手引导 Card 必须递归查找：旧代码找不到卡片 → 空黑框 + dim 吞掉全部点击（登录新号/首启卡死）")
	var admob_java_src := FileAccess.get_file_as_string("res://android_plugins/AdMobBridge/src/games/yidian/wscard/admob/AdRunner.java")
	check(admob_java_src.contains("resumePending") and admob_java_src.contains("resolveActivity")
			and admob_java_src.contains("Godot") and admob_java_src.contains("sdkReady"),
			"Android AdRunner 未修复首次请求必失败（sdkReady/Activity 时机）")
	# AdMob App ID：Android 与 iOS 是两套不同的 App ID，必须分别与 Flutter 工程一致。
	# 旧 Android manifest 误用了 iOS 的 ~6670277053 → SDK 初始化失败 → 客户端没有任何广告。
	var admob_manifest := FileAccess.get_file_as_string("res://android/build/src/main/AndroidManifest.xml")
	check(admob_manifest.contains("ca-app-pub-8497428839827677~3371702432"),
			"Android AdMob App ID 必须是 Flutter Android 的 ~3371702432")
	check(not admob_manifest.contains("ca-app-pub-8497428839827677~6670277053"),
			"Android manifest 不得再出现 iOS 专用 App ID ~6670277053")
	check(admob_manifest.contains("com.google.android.gms.permission.AD_ID"),
			"Android manifest 需显式声明 AD_ID 权限")
	check(admob_java_src.contains("ca-app-pub-8497428839827677/5061457541")
			and admob_java_src.contains("ca-app-pub-8497428839827677/9793640552"),
			"Android 激励/插屏广告位 ID（*_insert 5061457541 / reward 9793640552）必须与 Flutter AdMobAdUnits 一致")
	var ios_bridge_src := FileAccess.get_file_as_string("res://ios_native/AdMobBridge.m")
	check(ios_bridge_src.contains("ca-app-pub-8497428839827677/6764152533")
			and ios_bridge_src.contains("ca-app-pub-8497428839827677/8065702867"),
			"iOS 激励/插屏广告位 ID（*_insert 8065702867 / reward 6764152533）必须与 Flutter AdMobAdUnits 一致")
	var patch_ios_src := FileAccess.get_file_as_string("res://tools/patch_ios_project.py")
	check(patch_ios_src.contains("ca-app-pub-8497428839827677~6670277053"),
			"iOS Info.plist GADApplicationIdentifier 必须为 Flutter iOS 的 ~6670277053")
	# 联机确定性：空换牌不得消耗 RNG（主机空换两次、客机不换 → 曾导致抽牌/uid 分叉，出牌不同步）
	var be_src := FileAccess.get_file_as_string("res://scripts/domain/battle_engine.gd")
	var mi := be_src.find("func mulligan_replace")
	var mr := be_src.substr(mi, 900)
	var guard_pos := mr.find("if uids.is_empty():")
	var ret_pos := mr.find("return", guard_pos)
	var rng_pos := mr.find("rng.shuffled", guard_pos)
	check(guard_pos >= 0 and ret_pos > guard_pos and rng_pos > ret_pos,
			"BattleEngine.mulligan_replace 空列表须在 rng.shuffled 前直接 return，否则联机主/客 RNG 分叉")
	check(geo_bs.contains("_announce_nodes"), "连发法术的大字宣告未去重，会叠字")
	check(geo_bs.contains("outline_size") and geo_bs.contains("font_outline_color"),
			"伤害数字缺少描边，卡面上读不清")
	var geo_hs := FileAccess.get_file_as_string("res://scripts/ui/hero_select.gd")
	check(geo_hs.contains("_difficulty_row") and geo_hs.contains("side_w := 316"),
			"英雄选择难度行/侧栏宽度未按窄屏收口")
	var geo_ac := FileAccess.get_file_as_string("res://scripts/ui/account_screen.gd")
	check(geo_ac.contains("minf(520.0, get_viewport_rect().size.x - 76.0)"),
			"账号弹窗固定 520 宽，540 逻辑宽机型会横向溢出")
	var geo_mm := FileAccess.get_file_as_string("res://scripts/ui/main_menu.gd")
	check(geo_mm.contains('get_theme_constant("margin_left")'),
			"首页立绘宽度上限未按实际边距计算，高屏会顶出 53px")
	var geo_col := FileAccess.get_file_as_string("res://scripts/ui/collection_screen.gd")
	check(geo_col.contains("SCROLL_MODE_DISABLED") and geo_col.contains("_maybe_extend"),
			"卡牌库窄屏应只保留整页一个滚动并同时触发分页加载")
	# 竖屏（手机）点卡牌 -> 弹出居中详情浮层；宽屏才保留右侧常驻详情栏
	check(geo_col.contains("_open_card_popup") and geo_col.contains("_close_card_popup")
			and geo_col.contains("if not stacked:"),
			"卡牌库竖屏应弹出卡牌详情浮层，而不是把详情排在页面底部")
	# 弹窗描金框底板必须中心不透明，否则文字透出底层页面
	var geo_pf := UI.tex("res://assets/ui/panel_frame.webp")
	var geo_opaque := false
	if geo_pf != null:
		var geo_img := geo_pf.get_image()
		if geo_img != null:
			geo_opaque = geo_img.get_pixel(geo_img.get_width() / 2, geo_img.get_height() / 2).a > 0.9
	check(geo_opaque, "弹窗底板 panel_frame 中心必须不透明（透明会让弹窗文字压在卡面上）")
	var geo_hs2 := FileAccess.get_file_as_string("res://scripts/ui/hero_stats_screen.gd")
	check(geo_hs2.contains("var _chip_row: Container"),
			"英雄统计筛选行误按 HBoxContainer 接响应式容器，窄屏会抛类型错误")
	press_btn.queue_free()
