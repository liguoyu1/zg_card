## 元系统状态（Autoload: Meta）
##
## 金币/钻石/尘、每日任务、战令、成就、段位、收藏、冒险进度全在这里，落盘 user://meta.json。
## 数值口径与 Flutter 版一致：见 MetaDefs 顶部的注释。
##
## 对外只暴露「动作 + 信号」，界面不去翻内部字段，方便以后换成服务端权威数据。
extends Node

signal changed
signal currency_changed(gold: int, gems: int, dust: int)
signal quests_changed
signal battle_pass_changed
signal achievement_unlocked(id: String, gold: int)
signal toast(text: String)

const SAVE_PATH := "user://meta.json"

## 本地没有任何存档文件 = 真正的新装。
## 拉云端存档之前不许落盘：一旦提前写出默认档，Cloud 那边「本地没有 meta.json」
## 的判定就失效，云端存档永远拉不回来 —— 实测表现是清缓存重登后卡牌/英雄全空。
var _fresh_install := false
var _boot_settled := false
var _pending_save := false

var gold: int = ShopDefs.STARTER_GOLD
var gems: int = ShopDefs.STARTER_GEMS
var dust: int = 0
## 结算展示用：上一局 record_match 实际发到收藏的卡 id（纯展示管线，不改奖励规则）。
## 每局开头重置，败局/平局如实为空。
var last_match_reward_card: String = ""
## 上一局奖励金币的「待入账」数额（F1/F2 后金币走服务端账本，本地不直接加）。
## 结算页用它展示 +N 金，广告双倍以它为基数。
var last_match_pending_gold: int = 0
## 已解锁英雄（源端 unlockedHeroes，初始只送一位）
var unlocked_heroes: Array = ShopDefs.STARTER_HEROES.duplicate()

var stats: Dictionary = {}
var streak: int = 0
# PK 中途退出惩罚（源 AbandonPenalty）：连续第 n 次 → 5n 秒，上限 60 秒，24h 后清零
var abandon_count: int = 0
var abandon_last_at: int = 0
const ABANDON_STEP := 5
const ABANDON_MAX := 60
const ABANDON_DECAY_SEC := 86400
var best_streak: int = 0

var quests: Array = []
var quest_date: String = ""
var quest_refresh_used: int = 0
## 上一轮抽到的任务 id 集合：新一天重掷时避开，保证「每天不一样」
var quest_last_ids: Array = []

var bp_level: int = 1
var bp_xp: int = 0
var bp_premium: bool = false
var bp_claimed_free: Array = []
var bp_claimed_premium: Array = []

var achievements: Array = []
var level: int = 1
var rating: int = MetaDefs.RATING_INITIAL
var history: Array = []
var collection: Dictionary = {}
## 心愿单（源 Collection.favoriteCards）：只存 base_id，收藏页红心切换
## 上一次弹过「本周试用卡牌」的周序号；源端存档字段名 lastTrialWeek。
## -1 表示从没弹过，首次进主页就会看到这一周的 8 张试用卡
var last_trial_week: int = -1
var favorites: Array = []
## 卡背：已拥有的 id 列表 + 当前装备的那个（对手手牌用装备中的卡背）
var cardbacks: Array = ["cb_default"]
var cardback: String = "cb_default"
## 玩家头像：空串 = 用名字首字的默认章；否则是 hero id（H_B001…），
## 头像图取 assets/art/avatars/<立绘文件名>.png（由 21 张英雄立绘裁圆生成）。
## 头像跟着存档走，换设备登录同一账号时头像不会丢。
var avatar_hero: String = ""
## 首启新手引导是否已看过（源端 SharedPreferences 的 tutorial_done）
var tutorial_done: bool = false
var cleared_missions: Array = []

## 未完成的征途（进度的持久化载体）。空字典 = 当前没有进行中的征途。
## 因为征途期间血量跨节点延续，必须落盘，否则退出重进就等于白送一次满血。
var roguelite: Dictionary = {}
## 对战结束回传的征途结算，由冒险页消费后清空（等价 Flutter 的 Navigator.then 回调）。
var pending_run_result: Dictionary = {}

## 训练模式进度：id -> {status, best, attempts, medal, at}
var training: Dictionary = {}
## 英雄战绩：hero_id -> {m: 对局, w: 胜, d: 总伤害}
var hero_records: Dictionary = {}
## 按天分桶的英雄战绩："YYYY-MM-DD" -> {hero_id: [对局, 胜, 伤害]}，只留最近 120 天
var hero_daily: Dictionary = {}
## 本地交易流水（服务端账本不可用时的等价实现）：{kind, amount, currency, item, at}
var txns: Array = []

var _rng := Rng.new(20261210)


## ── 待入账队列（RK-19 / RK-01 / RK-04 / 终裁 F1+F2，客户端侧）────────
##
## 资金入账的唯一合法通道是服务端账本。客户端从此不再「本地先加、事后对账」：
## 一切奖励（对局金币/卡牌、分解、兑换、看广告金币）先进这里排队并展示
## 「待入账」，联网后 flush_pending() 重放给服务端幂等接口。
## 每条带稳定 reward_id，服务端/客户端两侧都据此去重（SEC-16）。
signal pending_changed

## {id, kind, payload, at, tries}；kind: gold / card / disenchant / exchange
var pending_rewards: Array = []
var _flushing_pending := false


## 入队。同 reward_id 已存在时直接返回（幂等，不重复入账）。
func queue_pending(kind: String, payload: Dictionary) -> String:
	var id := str(payload.get("id", ""))
	if id == "":
		id = "%s_%d" % [kind, int(Time.get_unix_time_from_system() * 1000.0)]
		payload["id"] = id
	for row in pending_rewards:
		if str(row.get("id", "")) == id:
			return id
	pending_rewards.append({
		"id": id, "kind": kind, "payload": payload,
		"at": int(Time.get_unix_time_from_system() * 1000.0), "tries": 0,
	})
	pending_changed.emit()
	save_game()
	return id


## 待入账数量（界面展示「待入账 N 项」用）。
func pending_count() -> int:
	return pending_rewards.size()


## flush 的 gold 传输层，测试可注入（默认走服务端 /api/balance/add-gold）。
## 与 disenchant_transport / exchange_transport 同一模式：无头测试绝不打真网。
var gold_transport: Callable = Callable()


## 联网时重放待入账奖励：
##   gold       → /api/balance/add-gold（服务端原子加钱 + 流水）
##   disenchant → /api/card/disenchant（服务端账本校验持有 + 幂等）
##   exchange   → /api/balance/exchange（原子扣钻加金 + balanceVersion 锁）
##   card       → 暂无服务端接口，留在队列（待服务端契约就绪后接入，F1）
func flush_pending() -> Dictionary:
	if _flushing_pending or pending_rewards.is_empty():
		return {"flushed": 0, "left": pending_rewards.size()}
	if not (spend_sync_enabled and Api.has_account()):
		return {"flushed": 0, "left": pending_rewards.size()}
	_flushing_pending = true
	var flushed := 0
	var keep: Array = []
	for row in pending_rewards:
		var done := false
		var payload: Dictionary = row.get("payload", {})
		match str(row.get("kind", "")):
			"gold":
				var r: Dictionary
				if gold_transport.is_valid():
					r = await gold_transport.call(int(payload.get("amount", 0)),
							"reward:%s" % str(row.get("id", "")))
				else:
					r = await Api.add_gold(int(payload.get("amount", 0)),
							"reward:%s" % str(row.get("id", "")))
				if bool(r.get("success", false)) and r.has("gold"):
					gold = int(r.get("gold", gold))
					currency_changed.emit(gold, gems, dust)
					done = true
			"disenchant":
				var r2: Dictionary = await _disenchant_remote(str(payload.get("item", "")),
						int(payload.get("gems", 0)), int(payload.get("gold", 0)),
						str(row.get("id", "")))
				if bool(r2.get("success", false)):
					# 服务端已扣卡发钻：本地扣减收藏 + 余额对齐服务端
					var bid := str(payload.get("item", ""))
					var left := card_count(bid) - 1
					if left > 0:
						collection[bid] = left
					else:
						collection.erase(bid)
					if r2.has("gems"):
						gems = int(r2.get("gems", gems))
					if r2.has("gold"):
						gold = int(r2.get("gold", gold))
					currency_changed.emit(gold, gems, dust)
					done = true
				elif str(r2.get("error", "")) == "card not owned":
					# 服务端说没这张卡：本地是脏数据，对齐服务端，条目收尾
					collection.erase(str(payload.get("item", "")))
					done = true
			"exchange":
				var r3: Dictionary = await _exchange_remote(
						int(payload.get("gems", 0)), int(payload.get("gold", 0)),
						str(row.get("id", "")))
				if bool(r3.get("success", false)):
					gems = int(r3.get("gems", gems))
					gold = int(r3.get("gold", gold))
					currency_changed.emit(gold, gems, dust)
					done = true
			"card":
				pass
			"pack":
				pass  # 免费包无服务端接口：保持 pending（F15 契约项）
		if done:
			flushed += 1
		else:
			row["tries"] = int(row.get("tries", 0)) + 1
			keep.append(row)
	pending_rewards = keep
	_flushing_pending = false
	if flushed > 0:
		_log_txn("pending_flush", flushed, "gold", "")
		pending_changed.emit()
		save_game()
	return {"flushed": flushed, "left": pending_rewards.size()}


func _ready() -> void:
	load_game()
	_daily_check()
	Locale.locale_changed.connect(func(_l: String) -> void: changed.emit())
	# 回到在线状态就把待入账重放给服务端（F2：恢复后服务端重放）。
	Api.online_changed.connect(func(now_online: bool) -> void:
		if now_online:
			flush_pending())
	# 启动时账号已在（token 还有效）也补一次 flush；无账号时静默跳过。
	flush_pending.call_deferred()


# ── 存档 ───────────────────────────────────────────────────

## 启动流程走完（已尝试拉云端存档）→ 允许落盘。
## 离线/后台不可达时也要调用，否则新装的玩家永远存不了进度。
func mark_boot_settled() -> void:
	_fresh_install = false
	_boot_settled = true
	if _pending_save:
		_pending_save = false
		save_game()


## 云端存档已经灌进内存 → 立刻可以落盘（这一份就是权威内容）
func mark_restored() -> void:
	_fresh_install = false
	_pending_save = false
	save_game()


## 战绩自洽修复：历史对局记录是逐局写的最权威明细，
## 而 winCount / totalMatches 计数器可能因多端云档写入或旧版本重复累加而漂移
## （实测存档出现 totalMatches=4、winCount=6 导致 150% 胜率）。
## 有 history 时以 history 重算；无 history 时至少保证 winCount <= totalMatches。
func _reconcile_match_stats() -> void:
	if history is Array and not history.is_empty():
		var total := 0
		var wins := 0
		for rec in history:
			if not (rec is Dictionary):
				continue
			total += 1
			if bool(rec.get("won", false)):
				wins += 1
		stats["totalMatches"] = maxi(int(stats.get("totalMatches", 0)), total)
		stats["winCount"] = wins
	else:
		var total := int(stats.get("totalMatches", 0))
		var wins := int(stats.get("winCount", 0))
		if wins > total:
			stats["winCount"] = total


func load_game() -> void:
	stats = {
		"winCount": 0, "totalMatches": 0, "totalDamage": 0, "totalGoldEarned": 0,
		"maxWinStreak": 0, "heroAnyWins": 0, "cardsCollected": 0, "chaptersCleared": 0,
	}
	if not FileAccess.file_exists(SAVE_PATH):
		_fresh_install = true
		_roll_quests()
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		_fresh_install = true
		_roll_quests()
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		_fresh_install = true
		_roll_quests()
		return
	var d: Dictionary = parsed
	gold = int(d.get("gold", gold))
	gems = int(d.get("gems", gems))
	dust = int(d.get("dust", dust))
	var uh: Variant = d.get("unlocked_heroes", null)
	if uh is Array and not (uh as Array).is_empty():
		unlocked_heroes = uh
	elif uh == null:
		# 老存档没有这个字段：按源端规则补上初始英雄，别让玩家一个英雄都没有
		unlocked_heroes = ShopDefs.STARTER_HEROES.duplicate()
	if d.get("stats", null) is Dictionary:
		for k in d["stats"]:
			stats[str(k)] = int(d["stats"][k])
	_reconcile_match_stats()
	streak = int(d.get("streak", 0))
	best_streak = int(d.get("best_streak", 0))
	quests = d.get("quests", [])
	quest_date = str(d.get("quest_date", ""))
	quest_refresh_used = int(d.get("quest_refresh_used", 0))
	quest_last_ids = d.get("quest_last_ids", [])
	bp_level = int(d.get("bp_level", 1))
	bp_xp = int(d.get("bp_xp", 0))
	bp_premium = bool(d.get("bp_premium", false))
	bp_claimed_free = d.get("bp_claimed_free", [])
	bp_claimed_premium = d.get("bp_claimed_premium", [])
	achievements = d.get("achievements", [])
	level = int(d.get("level", 1))
	abandon_count = int(d.get("abandon_count", 0))
	abandon_last_at = int(d.get("abandon_last_at", 0))
	rating = int(d.get("rating", MetaDefs.RATING_INITIAL))
	history = d.get("history", [])
	collection = d.get("collection", {})
	favorites = d.get("favorites", [])
	var cb: Variant = d.get("cardbacks", null)
	if cb is Array and not (cb as Array).is_empty():
		cardbacks = cb
	if not cardbacks.has("cb_default"):
		cardbacks.append("cb_default")
	cardback = str(d.get("cardback", "cb_default"))
	if not cardbacks.has(cardback):
		cardback = "cb_default"
	avatar_hero = str(d.get("avatar_hero", ""))
	cleared_missions = d.get("cleared_missions", [])
	roguelite = d.get("roguelite", {})
	training = d.get("training", {})
	hero_records = d.get("hero_records", {})
	hero_daily = d.get("hero_daily", {})
	txns = d.get("txns", [])
	last_trial_week = int(d.get("lastTrialWeek", last_trial_week))
	tutorial_done = bool(d.get("tutorial_done", false))
	var pr: Variant = d.get("pending_rewards", null)
	if pr is Array:
		var rows: Array = []
		for row in pr:
			if row is Dictionary and (row as Dictionary).has("id") \
					and (row as Dictionary).has("kind"):
				rows.append(row)
		pending_rewards = rows


## 清空本地存档，把内存里的进度恢复到「全新玩家」状态。
##
## 退出登录时必须调用：Api.logout() 只清了 token，存档里还留着上一个人的
## 金币、钻石、卡组和流水。换账号或退出后进商店，界面照样显示上一个人的
## 28600 金币 / 9956 钻石 —— 既是串号也是泄露。
##
## 做法：删掉 meta.json，再按脚本默认值逐字段重置。字段有三十多个且以后还会加，
## 所以不手写清单，而是实例化一份新脚本、把它的属性值拷回来 —— 新增字段自动覆盖。
func reset_local() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	# 静态 var 之外的所有属性都按声明时的初值恢复
	var fresh: Object = (get_script() as Script).new()
	if fresh != null:
		for prop in get_property_list():
			if not (int(prop.get("usage", 0)) & PROPERTY_USAGE_SCRIPT_VARIABLE):
				continue
			var name := str(prop.get("name", ""))
			if name == "" or name.begins_with("_"):
				continue
			set(name, fresh.get(name))
		fresh.free()
	_rng = Rng.new(20261210)
	_roll_quests()
	changed.emit()


func save_game() -> void:
	if _fresh_install and not _boot_settled:
		# 先把要落盘这件事记下来，等启动流程决定完（拉没拉到云端）再写
		_pending_save = true
		return
	var d := {
		"gold": gold, "gems": gems, "dust": dust, "stats": stats,
		"unlocked_heroes": unlocked_heroes,
		"streak": streak, "best_streak": best_streak,
		"quests": quests, "quest_date": quest_date, "quest_refresh_used": quest_refresh_used,
		"quest_last_ids": quest_last_ids,
		"bp_level": bp_level, "bp_xp": bp_xp, "bp_premium": bp_premium,
		"bp_claimed_free": bp_claimed_free, "bp_claimed_premium": bp_claimed_premium,
		"achievements": achievements, "rating": rating, "history": history, "level": level,
		"abandon_count": abandon_count, "abandon_last_at": abandon_last_at,
		"collection": collection, "favorites": favorites, "cleared_missions": cleared_missions,
		"cardbacks": cardbacks, "cardback": cardback,
		"avatar_hero": avatar_hero,
		"roguelite": roguelite,
		"training": training, "hero_records": hero_records,
		"hero_daily": hero_daily, "txns": txns,
		"lastTrialWeek": last_trial_week,
		"tutorial_done": tutorial_done,
		"pending_rewards": pending_rewards,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(d, "  "))
	f.close()


# ── 货币 ───────────────────────────────────────────────────

# ── 卡背 ───────────────────────────────────────────────────

func has_cardback(id: String) -> bool:
	return cardbacks.has(id)


func unlock_cardback(id: String) -> bool:
	if cardbacks.has(id):
		return false
	cardbacks.append(id)
	changed.emit()
	save_game()
	return true


func equip_cardback(id: String) -> bool:
	if not cardbacks.has(id):
		return false
	if cardback == id:
		return true
	cardback = id
	changed.emit()
	save_game()
	return true


## 换头像。传空串 = 回到默认的名首字章。unknown id 直接拒掉，
## 免得存档里留一个渲染不出来的头像 id，界面退化成一片空白。
func set_avatar_hero(hero_id: String) -> bool:
	if hero_id != "" and not _is_known_hero(hero_id):
		return false
	if avatar_hero == hero_id:
		return true
	avatar_hero = hero_id
	changed.emit()
	save_game()
	return true


func _is_known_hero(hero_id: String) -> bool:
	# Database 在启动早期可能还没加载完，宁可放过也不要把玩家选的头像丢掉
	if Database == null or Database._heroes.is_empty():
		return true
	return Database._heroes.has(hero_id)


## 金币 / 钻石购买：价格表在 CardBackDefs，免费默认款不可买
func buy_cardback(id: String, currency: String) -> Dictionary:
	if cardbacks.has(id):
		return {"ok": false, "reason": "owned"}
	var sp := CardBackDefs.spec(id)
	if str(sp["id"]) != id:
		return {"ok": false, "reason": "unknown"}
	var cost := int(sp["gems"]) if currency == "gem" else int(sp["gold"])
	if cost <= 0:
		return {"ok": false, "reason": "price"}
	if not can_afford(currency, cost):
		return {"ok": false, "reason": "poor", "cost": cost}
	# 服务端一次做完「扣款 + 记流水 + 把卡背写进存档」，本地只跟随结果。
	var st := await _sync_purchase("cardback", id, cost, "gem" if currency == "gem" else "gold")
	if st == "poor":
		return {"ok": false, "reason": "poor", "cost": cost}
	if st == "network":
		# 真断网（同步开着但服务端没记账）不能发货：以前本地先扣钱再发货，
		# 下次登录余额被服务端覆盖回去 —— 等于白拿。
		# spend_sync_enabled=false 是测试/离线模拟模式，没有服务端参与，
		# 仍按本地记账，否则无头测试里所有购买都会失败。
		if spend_sync_enabled:
			return {"ok": false, "reason": "network", "cost": cost}
		if currency == "gem":
			add_gems(-cost)
		else:
			add_gold(-cost, false)
	# st == "ok" 时余额已由服务端权威值覆盖；st == "owned" 表示服务端已记过
	unlock_cardback(id)
	_log_txn("cardback_purchase", -cost, currency, id)
	save_game()
	return {"ok": true, "cost": cost}


func add_gold(n: int, count_stat: bool = true) -> void:
	if n == 0:
		return
	gold = maxi(0, gold + n)
	if count_stat and n > 0:
		stats["totalGoldEarned"] = int(stats.get("totalGoldEarned", 0)) + n
	currency_changed.emit(gold, gems, dust)
	save_game()


func add_gems(n: int) -> void:
	gems = maxi(0, gems + n)
	currency_changed.emit(gold, gems, dust)
	save_game()


func add_dust(n: int) -> void:
	dust = maxi(0, dust + n)
	currency_changed.emit(gold, gems, dust)
	save_game()


# ── 卡牌分解（源卡库 card_library_screen._dust）────────────
#
# 源端规则很朴素：拥有的卡点「分解」就少一张，返 5 钻 + 1 金。
# 用在收藏页里清重复卡，是这套经济里玩家唯一能主动吐出货的出口。

const DISENCHANT_GEMS := 5
const DISENCHANT_GOLD := 1
## 【UX-9】失败保底金币（待入账）：结算页安慰行 + 下一步引导用
const CONSOLATION_GOLD := 15


func card_count(base_id: String) -> int:
	return int(collection.get(base_id, 0))


var disenchant_transport: Callable = Callable()


func disenchant_card(base_id: String) -> Dictionary:
	if card_count(base_id) <= 0:
		return {"ok": false, "reason": "not_owned"}
	var gems_gain := DISENCHANT_GEMS
	var gold_gain := DISENCHANT_GOLD
	var st := "network"
	if spend_sync_enabled and Api.has_account():
		var r: Dictionary = await _disenchant_remote(base_id, gems_gain, gold_gain)
		if bool(r.get("success", false)):
			if r.has("gems"):
				gems = int(r.get("gems", gems))
			if r.has("gold"):
				gold = int(r.get("gold", gold))
			st = "ok"
		elif str(r.get("error", "")) == "card not owned":
			# 服务端存档里没有这张卡：不该发钻。本地收藏保持原样
			# （对齐留给 flush / 云档对账，测试与离线流都不依赖它）。
			return {"ok": false, "reason": "not_owned"}
		else:
			# 网络/服务端失败：【RK-19/F1】不本地发钻、不本地扣卡——
			# 本地扣卡后云档 PUT 仍会让服务端按「拥有」付 5 钻（闭环没断）。
			# 记入待入账队列，联网后由服务端账本校验持有并幂等入账。
			queue_pending("disenchant", {"item": base_id, "gems": gems_gain,
					"gold": gold_gain, "id": "disenchant_%s_%d" % [base_id, card_count(base_id)]})
			return {"ok": true, "pending": true, "gems": gems_gain, "gold": gold_gain}
	if not (spend_sync_enabled and Api.has_account()):
		# 未登录 / 测试同步关闭：同样只能排队，不本地造钻（SEC-15）。
		queue_pending("disenchant", {"item": base_id, "gems": gems_gain,
				"gold": gold_gain, "id": "disenchant_%s_%d" % [base_id, card_count(base_id)]})
		return {"ok": true, "pending": true, "gems": gems_gain, "gold": gold_gain}
	var left := card_count(base_id) - 1
	if left > 0:
		collection[base_id] = left
	else:
		collection.erase(base_id)
	currency_changed.emit(gold, gems, dust)
	_log_txn("card_disenchant", gems_gain, "gem", base_id)
	save_game()
	return {"ok": true, "gems": gems_gain, "gold": gold_gain, "left": left}


func _disenchant_remote(base_id: String, gems_gain: int, gold_gain: int, reward_id: String = "") -> Dictionary:
	if disenchant_transport.is_valid():
		return await disenchant_transport.call(base_id, gems_gain, gold_gain)
	return await Api.disenchant_card(base_id, gems_gain, gold_gain, reward_id)


# ── 心愿单（源 Collection.favoriteCards）──────────────────

func is_favorite(base_id: String) -> bool:
	return favorites.has(base_id)


func toggle_favorite(base_id: String) -> bool:
	if favorites.has(base_id):
		favorites.erase(base_id)
	else:
		favorites.append(base_id)
	save_game()
	changed.emit()
	return favorites.has(base_id)


## 消费必须同步到服务端。
##
## 之前买东西只在本地 add_gold(-n)，服务端毫不知情：数据库余额永远不减，
## 重装或换设备又是满的 —— 等于免费。这里把「本地扣了多少」如实报给服务端，
## 并接受服务端的判决：它说不够就不够，本地要回滚。
##
## 返回 true 表示可以继续（已扣或无需扣）；false 表示余额不足，调用方直接返回失败。
##
## 未登录（游客/离线）时不拦：那本来就还没建服务端账号，拦了等于玩不了。
## 登录状态下才真正校验，这也是唯一有意义的场景。

## 消费同步开关。无头测试里关掉：那里没有网络，await 会把整条测试链卡住，
## 测试跑的是纯本地经济规则，本来也不需要服务端。运行时保持开启。
var spend_sync_enabled := true
## 最近一次服务端购买拒绝的原因（"invalid cost (min 320)" 之类）。
## 只用于把真实原因透出给 UI，不参与业务判定。
var last_purchase_error := ""

## 测试注入点：把「真正发请求」这一步抽出来，好让正常扣费/余额不足/网络异常
## 三种情形都能在无网环境里被验证。生产环境保持 null，走真实的 Api。
## 返回 {ok:true, gems/gold} 或 {ok:false, reason:"insufficient"|其他}。
var spend_transport: Callable = Callable()

func _spend_remote(currency: String, amount: int, detail: String) -> Dictionary:
	if spend_transport.is_valid():
		return await spend_transport.call(currency, amount, detail)
	# 别写成 await A if cond else await B —— 三元里嵌 await 求值顺序不可靠，
	# 实测会拿不到结果。显式分支最稳。
	if currency == "gold":
		return await Api.spend_gold(amount, detail)
	return await Api.spend_gems(amount, detail)

## 对账取余额（余额不足时用来拉回真实值）。同样可被测试注入。
var balance_transport: Callable = Callable()

func _fetch_balance() -> Dictionary:
	if balance_transport.is_valid():
		return await balance_transport.call()
	return await Api.balance()

## 商店购买的服务端同步：把「买了什么」和「花了多少钱」一起交给服务端。
##
## 以前这三条路径（卡牌/英雄/卡背）只调 _sync_spend，服务端只知道有人花了钱，
## 不知道买的是哪件东西 —— PlayerSave 里永远没有 unlockedCards/unlockedHeroes，
## 换个设备登录，买过的东西全没了，客服也查不到玩家到底买了啥。
##
## /api/shop/buy-* 是原子的：扣款、记流水、把 assetId 写进存档的
## unlocked* 数组，三件事在同一个事务里，返回服务端权威余额。
##
## 返回 {ok, unauthorized, poor, owned, network, gems, gold}：
##   ok=true     服务端已入账，本地直接采用它给的 gems/gold，不再自己加减
##   owned=true  服务端说这个资产已经买过（换设备/重复提交），本地补上即可、不再扣钱
##   poor=true   余额不足，调用方应按失败处理
##   network=true 网络失败，调用方回落本地记账，保持离线可玩
var asset_transport: Callable = Callable()


func _buy_asset_remote(kind: String, asset_id: String, cost: int, currency: String) -> Dictionary:
	if asset_transport.is_valid():
		return await asset_transport.call(kind, asset_id, cost, currency)
	if not Api.has_account():
		return {"network": true}
	return await Api.buy_asset(kind, asset_id, cost, currency)


## 统一处理服务端购买结果。成功时把本地余额对齐服务端，失败时按原因分类。
## 返回 "ok" | "owned" | "poor" | "rejected" | "network"。
## rejected = 服务端明确拒绝（价格越界、活动下线等），与真断网区分开：
## 以前一律归成 network，玩家的真实原因被「网络错误」掩盖，排查只能靠服务端日志。
func _sync_purchase(kind: String, asset_id: String, cost: int, currency: String) -> String:
	if not spend_sync_enabled:
		return "network"  # 测试环境：当作离线，走本地记账
	var r: Dictionary = await _buy_asset_remote(kind, asset_id, cost, currency)
	if bool(r.get("success", false)):
		if r.has("gems"):
			gems = int(r.get("gems", gems))
		if r.has("gold"):
			gold = int(r.get("gold", gold))
		currency_changed.emit(gold, gems, dust)
		return "ok"
	var err := str(r.get("error", ""))
	if err == "already owned":
		return "owned"
	if err.begins_with("insufficient"):
		# 服务端才是权威：本地余额虚高，拉回真实值
		var b := await _fetch_balance()
		if b.has("gems"):
			gems = int(b.get("gems", gems))
		if b.has("gold"):
			gold = int(b.get("gold", gold))
		currency_changed.emit(gold, gems, dust)
		save_game()
		return "poor"
	last_purchase_error = err
	# 有明确业务错误码：服务端收到了请求并作了判断，不是网络问题
	if err != "" and not bool(r.get("network", false)):
		return "rejected"
	return "network"


func _sync_spend(currency: String, amount: int, detail: String) -> bool:
	if amount <= 0:
		return true
	if not spend_sync_enabled:
		return true
	if not Api.has_account():
		return true
	var r := await _spend_remote(currency, amount, detail)
	if bool(r.get("ok", false)):
		return true
	if str(r.get("reason", "")) == "insufficient":
		# 服务端才是权威：把本地虚高的余额拉回真实值，并让这次购买失败
		var b := await _fetch_balance()
		if b.has("gems"):
			gems = int(b.get("gems", gems))
		if b.has("gold"):
			gold = int(b.get("gold", gold))
		currency_changed.emit(gold, gems, dust)
		save_game()
		return false
	# 网络类失败不拦购买：本地已经校验过余额，不该因为抖动让玩家买不了东西。
	# 欠账由下次同步（syncBalance）对齐。
	return true

func can_afford(currency: String, amount: int) -> bool:
	match currency:
		"gem":
			return gems >= amount
		"dust":
			return dust >= amount
		_:
			return gold >= amount


# ── 每日任务 ───────────────────────────────────────────────

func _today() -> String:
	var t := Time.get_date_dict_from_system()
	return "%04d-%02d-%02d" % [t["year"], t["month"], t["day"]]


## 跨天检查：换了日期就重掷任务并清零刷新次数。界面打开时也要主动调一次，
## 否则「隔天只打开任务页、不打一局」会看到昨天的任务。
func daily_check() -> bool:
	if quest_date == _today():
		return false
	_roll_quests()
	quest_refresh_used = 0
	quest_date = _today()
	save_game()
	return true


func _daily_check() -> void:
	daily_check()


## 抽 3 条：尽量和上一轮不重样，先整组重抽最多 8 次，实在撞了就逐条替换
func _roll_quests() -> void:
	var pool: Array = MetaDefs.QUEST_POOL.duplicate(true)
	var picks: Array = []
	var prev := {}
	for id in quest_last_ids:
		prev[str(id)] = true
	for attempt in 8:
		pool.shuffle()
		picks = []
		for i in mini(MetaDefs.DAILY_QUEST_COUNT, pool.size()):
			picks.append(pool[i])
		if prev.is_empty():
			break
		var same := picks.size() == prev.size()
		if same:
			for p in picks:
				if not prev.has(str(p["id"])):
					same = false
					break
		if not same:
			break
	if not prev.is_empty():
		# 仍然整组相同（池子太小时会发生）：逐条换成没出现过的
		var used := {}
		for p in picks:
			used[str(p["id"])] = true
		for i in picks.size():
			if not prev.has(str(picks[i]["id"])):
				continue
			for cand in MetaDefs.QUEST_POOL:
				if not used.has(str(cand["id"])):
					picks[i] = cand
					used[str(cand["id"])] = true
					break
	quests = []
	for p in picks:
		var q: Dictionary = p.duplicate(true)
		q["progress"] = 0
		q["completed"] = false
		q["claimed"] = false
		quests.append(q)
	quest_last_ids = []
	for q in quests:
		quest_last_ids.append(str(q["id"]))


func quest_title(q: Dictionary) -> String:
	return Locale.t("quest.%s.title" % q["id"], {}, str(q["id"]))


func quest_desc(q: Dictionary) -> String:
	return Locale.t("quest.%s.desc" % q["id"], {}, "")


func report(type: String, value: int = 1, extra: Dictionary = {}) -> void:
	_daily_check()
	var dirty := false
	for q in quests:
		if q["claimed"] or q["completed"]:
			continue
		var hit := 0
		match str(q["type"]):
			"win":
				if type == "win":
					hit = value
			"school":
				if type == "card":
					var owner := str(extra.get("owner", ""))
					var want := str(q.get("owner", "bingjia"))
					if owner == want:
						hit = value
			"damage":
				if type == "damage":
					hit = value
			"hero_power":
				if type == "hero_power":
					hit = value
			"boss":
				if type == "boss":
					hit = value
			"draw":
				if type == "draw":
					hit = value
			"kill":
				if type == "kill":
					hit = value
			"spell":
				if type == "spell":
					hit = value
			"weapon":
				if type == "weapon":
					hit = value
			"minion":
				if type == "minion":
					hit = value
		if hit > 0:
			q["progress"] = mini(int(q["progress"]) + hit, int(q["target"]))
			if int(q["progress"]) >= int(q["target"]):
				q["completed"] = true
			dirty = true
	if dirty:
		quests_changed.emit()
		save_game()


func claim_quest(index: int) -> Dictionary:
	if index < 0 or index >= quests.size():
		return {}
	var q: Dictionary = quests[index]
	if not bool(q["completed"]) or bool(q["claimed"]):
		return {}
	q["claimed"] = true
	# 【RK-01/F2 残余风险修复】任务金币与对局奖励同一待遇：不本地加钱，
	# 进待入账队列由服务端账本入账。reward_id 用任务 id（当日唯一）。
	queue_pending("gold", {"amount": int(q["gold"]),
			"id": "quest_%s_%s" % [str(q["id"]), str(quest_date)]})
	if int(q["dust"]) > 0:
		add_dust(int(q["dust"]))
	_log_txn("earn_gold", int(q["gold"]), "gold", str(q["id"]))
	quests_changed.emit()
	save_game()
	return {"gold": int(q["gold"]), "dust": int(q["dust"])}


func refresh_quest(index: int) -> bool:
	if quest_refresh_used >= MetaDefs.QUEST_REFRESH_PER_DAY:
		return false
	if index < 0 or index >= quests.size():
		return false
	var taken := {}
	for q in quests:
		taken[str(q["id"])] = true
	var pool := []
	for t in MetaDefs.QUEST_POOL:
		if not taken.has(str(t["id"])):
			pool.append(t)
	if pool.is_empty():
		return false
	pool.shuffle()
	var fresh: Dictionary = pool[0].duplicate(true)
	fresh["progress"] = 0
	fresh["completed"] = false
	fresh["claimed"] = false
	quests[index] = fresh
	quest_refresh_used += 1
	quests_changed.emit()
	save_game()
	return true


# ── 战令 ───────────────────────────────────────────────────

func bp_xp_to_next() -> int:
	return MetaDefs.bp_xp_to_next(bp_level)


func add_bp_xp(amount: int) -> void:
	if amount <= 0 or bp_level >= MetaDefs.BP_MAX_LEVEL:
		return
	var level_before := bp_level
	bp_xp += amount
	while bp_xp >= bp_xp_to_next() and bp_level < MetaDefs.BP_MAX_LEVEL:
		bp_xp -= bp_xp_to_next()
		bp_level += 1
	if bp_level > level_before:
		# 战令升级此前只有数字变化，没有听觉提示
		Audio.play_sfx("power", 0.03)
	if bp_level >= MetaDefs.BP_MAX_LEVEL:
		bp_xp = mini(bp_xp, bp_xp_to_next())
	battle_pass_changed.emit()
	save_game()


## 解锁高级战令。扣钻与 bpPremium 标记都由服务端事务完成，
## 本地只跟随结果 —— 以前只 add_gems(-n)，服务端既没扣钱也不知道
## 玩家买了通行证，重装后还能白嫖一次。
var premium_transport: Callable = Callable()


func unlock_premium() -> bool:
	if bp_premium:
		return false
	var cost := MetaDefs.BP_PREMIUM_GEMS
	if gems < cost:
		return false
	var st := "network"
	if spend_sync_enabled and Api.has_account():
		var r: Dictionary = await _premium_remote(cost)
		if bool(r.get("success", false)):
			if r.has("gems"):
				gems = int(r.get("gems", gems))
			st = "ok"
		elif str(r.get("error", "")) == "already owned":
			st = "ok"  # 服务端记过，本地补上标记、不再扣钱
		elif str(r.get("error", "")).begins_with("insufficient"):
			var b := await _fetch_balance()
			if b.has("gems"):
				gems = int(b.get("gems", gems))
			currency_changed.emit(gold, gems, dust)
			save_game()
			return false
	if st == "network":
		# 真断网时服务端没扣钱也没记 bpPremium，本地解锁等于白拿一次
		if spend_sync_enabled:
			return false
		add_gems(-cost)  # 测试/离线模拟：本地记账
	bp_premium = true
	battle_pass_changed.emit()
	changed.emit()
	save_game()
	return true


func _premium_remote(cost: int) -> Dictionary:
	if premium_transport.is_valid():
		return await premium_transport.call(cost)
	return await Api.unlock_premium(cost)


func bp_claim(level: int, free: bool) -> Dictionary:
	if bp_level < level:
		return {}
	var list := bp_claimed_free if free else bp_claimed_premium
	if not free and not bp_premium:
		return {}
	if list.has(level):
		return {}
	var reward := {}
	for r in MetaDefs.BP_REWARDS:
		if int(r["level"]) == level and bool(r["free"]) == free:
			reward = r
			break
	if reward.is_empty():
		return {}
	# 皮肤系统还没有：不能把「领到空气」记成已领，否则玩家花了 300 钻石拿到空奖
	if str(reward["type"]) == "skin":
		return {}
	list.append(level)
	_grant(reward)
	battle_pass_changed.emit()
	save_game()
	return reward


func _grant(reward: Dictionary) -> void:
	match str(reward["type"]):
		"gold":
			# 【RK-01/F2】战令金币同走待入账（reward_id 含级别与轨道，幂等）
			queue_pending("gold", {"amount": int(reward["amount"]),
					"id": "bp_%d_%s" % [int(reward.get("level", 0)),
					"free" if reward.get("free", false) else "prem"]})
		"pack":
			# 【RK-19 同源】免费战令卡包本地开包=往收藏里造卡（云档 PUT 后
			# 服务端按「拥有」付钻的闭环还在）。改为按包数排队待入账，
			# 服务端发卡接口就绪后重放（F15 契约项）。
			queue_pending("pack", {"amount": int(reward["amount"]),
					"id": "bp_pack_%d_%s" % [int(reward.get("level", 0)),
					"free" if reward.get("free", false) else "prem"]})
		"cardback":
			# 卡背现在有真实系统：直接解锁对应外观（战令是唯一非购买的获取途径）
			var bid := str(reward.get("back", ""))
			if bid != "":
				unlock_cardback(bid)
		_:
			pass


# ── 成就 ───────────────────────────────────────────────────

func stat_value(key: String) -> int:
	if key == "winRate":
		var total := int(stats.get("totalMatches", 0))
		if total <= 0:
			return 0
		return clampi(int(stats.get("winCount", 0)) * 100 / total, 0, 100)
	return int(stats.get(key, 0))


func check_achievements() -> Array:
	var unlocked := []
	for a in MetaDefs.ACHIEVEMENTS:
		var id := str(a["id"])
		if achievements.has(id):
			continue
		if int(a.get("min_matches", 0)) > 0 and int(stats.get("totalMatches", 0)) < int(a["min_matches"]):
			continue
		if stat_value(str(a["stat"])) >= int(a["target"]):
			achievements.append(id)
			unlocked.append(a)
			# 【RK-01/F2】成就金币走待入账（reward_id=成就 id，天然幂等）
			queue_pending("gold", {"amount": int(a["gold"]), "id": "achv_%s" % id})
			_log_txn("earn_gold", int(a["gold"]), "gold", id)
			achievement_unlocked.emit(id, int(a["gold"]))
	if not unlocked.is_empty():
		save_game()
	return unlocked


func achievement_progress(a: Dictionary) -> float:
	var v := stat_value(str(a["stat"]))
	return clampf(float(v) / maxf(1.0, float(a["target"])), 0.0, 1.0)


# ── PK 中途退出惩罚 ────────────────────────────────────────

func _abandon_effective_count() -> int:
	if abandon_count <= 0 or abandon_last_at <= 0:
		return 0
	if int(Time.get_unix_time_from_system()) - abandon_last_at > ABANDON_DECAY_SEC:
		return 0
	return abandon_count


func _abandon_seconds_for(n: int) -> int:
	return mini(ABANDON_MAX, ABANDON_STEP * n)


## 现在退出要等多少秒（退出确认弹窗里如实告知代价）
func abandon_seconds_if_now() -> int:
	return _abandon_seconds_for(_abandon_effective_count() + 1)


## 记一次中途退出，返回本次产生的冷却时长（秒）
func record_abandon() -> int:
	var n := _abandon_effective_count() + 1
	abandon_count = n
	abandon_last_at = int(Time.get_unix_time_from_system())
	save_game()
	return _abandon_seconds_for(n)


func abandon_cooldown_left() -> int:
	var n := _abandon_effective_count()
	if n <= 0:
		return 0
	return maxi(0, abandon_last_at + _abandon_seconds_for(n)
			- int(Time.get_unix_time_from_system()))


func clear_abandon() -> void:
	if abandon_count == 0 and abandon_last_at == 0:
		return
	abandon_count = 0
	abandon_last_at = 0
	save_game()


# ── 对局结算 ───────────────────────────────────────────────

## 返回本局新解锁的成就列表（源 _showAchievementUnlocks 用它在战斗里弹提示）
## 记录玩家这一回合的**决策质量**（不看输赢）。
##
## 增量写 stats（源端用 mergeStats 增量合并）：故意输球也不会让这些数字变好
## —— 费用没花完就是没花完，所以没法靠自残把 AI 调弱再刷奖励。
func record_skill_turn(obs: Dictionary) -> void:
	var p := PlayerSkillProfile.from_stats(stats)
	p.record_turn(obs)
	var d := p.to_stats()
	for k in d:
		stats[k] = int(d[k])


func record_match(result: Dictionary) -> Array:
	last_match_reward_card = ""
	# 本局「待入账」金币数（结算页展示 +N 金与广告双倍基数）。
	# F1/F2 后金币不直接进余额，这里记队列里刚排进去的数额。
	last_match_pending_gold = 0
	var won := bool(result.get("won", false))
	var hero_id := str(result.get("hero_id", ""))
	var damage := int(result.get("damage", 0))
	var boss := bool(result.get("boss", false))
	# 本局时长（秒）：成就页「最近对战」要显示，源实现同样按开局计时
	var duration := int(result.get("duration", 0))

	stats["totalMatches"] = int(stats.get("totalMatches", 0)) + 1
	# 能力画像的对局计数与总对局数同步：AiMatcher 用它判断教学期/上限档
	stats["skill.match_count"] = int(stats.get("skill.match_count", 0)) + 1
	stats["totalDamage"] = int(stats.get("totalDamage", 0)) + damage
	if won:
		stats["winCount"] = int(stats.get("winCount", 0)) + 1
		stats["heroAnyWins"] = int(stats.get("heroAnyWins", 0)) + 1
		stats["heroWins_%s" % hero_id] = int(stats.get("heroWins_%s" % hero_id, 0)) + 1
		streak += 1
		best_streak = maxi(best_streak, streak)
		stats["maxWinStreak"] = best_streak
		# 胜利奖励：【RK-19 / RK-04 / F1】本地不再直接发金币/卡牌——
		# 「本地造值→云档 PUT→服务端按拥有付钻」的刷钻闭环就是从这里起步的。
		# 奖励进待入账队列，联网后由服务端账本幂等入账；reward_id 用
		# totalMatches 序号，重开 App 也不变（SEC-16 幂等）。
		var reward_gold := 50 + _rng.next_int(51)
		var seq := int(stats.get("totalMatches", 0))
		queue_pending("gold", {"amount": reward_gold, "id": "match_gold_%d" % seq})
		last_match_pending_gold = reward_gold
		_log_txn("earn_gold_match", reward_gold, "gold", hero_id)
		# 随机一张普通随从卡
		var reward_card := _random_pack_card("common")
		last_match_reward_card = reward_card
		if reward_card != "":
			queue_pending("card", {"item": reward_card, "id": "match_card_%d" % seq})
	else:
		streak = 0
		# 【UX-9】失败不再零奖励：给一笔小额保底金币（待入账），安慰 + 下一步引导在结算页。
		var seq := int(stats.get("totalMatches", 0))
		queue_pending("gold", {"amount": CONSOLATION_GOLD, "id": "consolation_%d" % seq})
		last_match_pending_gold = CONSOLATION_GOLD

	var change := MetaDefs.rating_change(rating, rating, won, int(stats.get("totalMatches", 0)))
	rating = maxi(0, rating + change)

	history.push_front({
		"won": won, "hero": hero_id, "damage": damage,
		"rating": rating, "change": change, "boss": boss, "duration": duration,
		"at": Time.get_datetime_string_from_system(),
	})
	if history.size() > 30:
		history.resize(30)

	_bump_hero_record(hero_id, won, damage)

	report("win" if won else "loss", 1)
	if boss and won:
		report("boss", 1)
		add_bp_xp(MetaDefs.BP_XP_BOSS)
	elif won:
		add_bp_xp(MetaDefs.BP_XP_WIN)

	_refresh_collected_stat()
	var unlocked := check_achievements()
	changed.emit()
	save_game()
	return unlocked


func _chapters_cleared() -> int:
	# 与 Flutter 完全一致（adventure_screen.dart:55-64）：
	# chaptersCleared 只由「征途通关章节」按序号置位，和单关 cleared_missions 无关。
	# 之前这里从单关任务推算「整章全清」，和 record_run_victory 的按序号置位
	# 两套口径并存：打完第 1 章征途却因没清 56 个单关被判成 0，成就忽早忽晚。
	# stats 是唯一真相，这里不再自行重算。
	return clampi(int(stats.get("chaptersCleared", 0)), 0, MetaDefs.CHAPTERS.size())


func current_rank() -> Dictionary:
	return MetaDefs.rank_of(rating)


func rank_next_delta() -> int:
	return MetaDefs.rating_to_next(rating)


# ── 商店 ───────────────────────────────────────────────────

func _add_to_collection(base_id: String) -> void:
	collection[base_id] = int(collection.get(base_id, 0)) + 1


## 对外发卡（结算 / 广告双倍 / 战令奖励共用）：加一张并刷新统计
func grant_card(base_id: String) -> void:
	if base_id == "" or not Database.has_card(base_id):
		return
	_add_to_collection(base_id)
	_refresh_collected_stat()
	check_achievements()
	save_game()


func _refresh_collected_stat() -> void:
	stats["cardsCollected"] = collection.size()


func hero_unlocked(hero_id: String) -> bool:
	return unlocked_heroes.has(hero_id)


## 英雄直购：金币或钻石明码买断，不存在抽卡
func buy_hero(hero_id: String, currency: String = "gold") -> Dictionary:
	if hero_unlocked(hero_id):
		return {"ok": false, "reason": "owned"}
	if Database.hero(hero_id) == null:
		return {"ok": false, "reason": "hero"}
	var price := ShopDefs.hero_price(hero_id)
	var cost := price if currency == "gold" else ShopDefs.hero_gem_price(hero_id)
	if not can_afford(currency, cost):
		return {"ok": false, "reason": "poor", "cost": cost}
	var st := await _sync_purchase("hero", hero_id, cost, currency)
	if st == "poor":
		return {"ok": false, "reason": "poor", "cost": cost}
	if st == "owned":
		# 服务端存档里已经有这位英雄：本地补齐，既不扣钱也不记流水
		if not unlocked_heroes.has(hero_id):
			unlocked_heroes.append(hero_id)
		changed.emit()
		save_game()
		return {"ok": false, "reason": "owned"}
	if st == "rejected":
		return {"ok": false, "reason": "rejected", "cost": cost, "error": last_purchase_error}
	if st == "network":
		# 同上：真断网不发货；测试/离线模拟模式仍本地记账
		if spend_sync_enabled:
			return {"ok": false, "reason": "network", "cost": cost}
		if currency == "gem":
			add_gems(-cost)
		else:
			add_gold(-cost, false)
	unlocked_heroes.append(hero_id)
	_log_txn("hero_purchase", -cost, currency, hero_id)
	check_achievements()
	changed.emit()
	save_game()
	return {"ok": true, "cost": cost}


## 钻石到账（IAP / Xsolla 回调后或本地补发）
func grant_gems(n: int, channel: String = "") -> void:
	if n <= 0:
		return
	add_gems(n)
	_log_txn("gem_purchase", n, "gem", channel)
	changed.emit()
	save_game()


func buy_card(base_id: String, currency: String) -> Dictionary:
	var card := Database.make_card(base_id)
	if card == null:
		return {"ok": false, "reason": "card"}
	# 直购商店的卡是「买断一张」：已经有的不再卖。
	# 不挡的话服务端会回 already owned，而下面只看 poor/network 两个分支，
	# 会走到 _add_to_collection 再记一条金额为负的流水 —— 卡多一张、
	# 账上多一笔没扣过钱的支出。（卡包发重复卡不经过这里，不受影响。）
	if card_count(base_id) > 0:
		return {"ok": false, "reason": "owned"}
	var price := MetaDefs.card_price(card)
	var cost := price if currency == "gold" else MetaDefs.gem_price(price)
	if not can_afford(currency, cost):
		return {"ok": false, "reason": "poor", "cost": cost}
	var st := await _sync_purchase("card", base_id, cost, currency)
	if st == "poor":
		return {"ok": false, "reason": "poor", "cost": cost}
	if st == "owned":
		# 服务端存档里已经有这张卡：本地补齐，但既不扣钱也不记流水
		_add_to_collection(base_id)
		changed.emit()
		save_game()
		return {"ok": false, "reason": "owned"}
	if st == "rejected":
		return {"ok": false, "reason": "rejected", "cost": cost, "error": last_purchase_error}
	if st == "network":
		# 同上：真断网不发货；测试/离线模拟模式仍本地记账
		if spend_sync_enabled:
			return {"ok": false, "reason": "network", "cost": cost}
		if currency == "gem":
			add_gems(-cost)
		else:
			add_gold(-cost, false)
	_add_to_collection(base_id)
	_refresh_collected_stat()
	_log_txn("card_purchase", -cost, currency, base_id)
	check_achievements()
	changed.emit()
	save_game()
	return {"ok": true, "cost": cost, "card": card}


func _random_pack_card(force_rarity: String = "") -> String:
	var pool := Database.all_cards()
	var by_rarity := {}
	for c in pool:
		var key := MetaDefs._rarity_key(c.rarity)
		if not by_rarity.has(key):
			by_rarity[key] = []
		by_rarity[key].append(c.base_id)
	var rarity := force_rarity
	if rarity == "":
		var total := 0
		for k in MetaDefs.PACK_RARITY_WEIGHTS:
			total += int(MetaDefs.PACK_RARITY_WEIGHTS[k])
		var roll := _rng.next_int(total)
		for k in MetaDefs.PACK_RARITY_WEIGHTS:
			roll -= int(MetaDefs.PACK_RARITY_WEIGHTS[k])
			if roll < 0:
				rarity = k
				break
	var list: Array = by_rarity.get(rarity, [])
	if list.is_empty():
		list = by_rarity.get("common", [])
	if list.is_empty():
		return ""
	return str(list[_rng.next_int(list.size())])


func open_pack(count_stat: bool = true) -> Array:
	# 开包是唯一「抽出新卡」的动作，之前没有任何声音
	Audio.play_sfx("draw", 0.05)
	var out := []
	for i in MetaDefs.PACK_SIZE:
		var id := _random_pack_card()
		if id == "":
			continue
		out.append(id)
		_add_to_collection(id)
	_refresh_collected_stat()
	check_achievements()
	if count_stat:
		changed.emit()
		save_game()
	return out


const PACK_PRICE := 500


func buy_pack() -> Array:
	if gold < PACK_PRICE:
		return []
	if not await _sync_spend("gold", PACK_PRICE, "pack"):
		return []
	add_gold(-PACK_PRICE, false)
	_log_txn("card_purchase", -PACK_PRICE, "gold", "pack")
	return open_pack()


## 钻石换金币。
##
## 必须走服务端：这是真金白银换来的钻石在买东西，账必须落在服务端账本上。
## 之前这里只改本地 gems/gold，服务端一无所知 —— 玩家在网页版换了金币，
## 服务端余额还是原样，换台设备或重装就全没了，流水里也查不到。
##
## 服务端 /api/balance/exchange 是原子的：扣钻、加金、两条流水在一个事务里，
## 带 balanceVersion 乐观锁，并发重复提交只有一次能成功。
##
## 只有「没登录」和「网络失败」才回落本地：前者本来就没有服务端账户，
## 后者不该因为网络抖动让玩家换不了，欠账由下次对账（_fetch_balance）拉平。
func exchange_gold(gems_cost: int, gold_gain: int) -> bool:
	if gems_cost <= 0 or gold_gain <= 0:
		return false
	if gems < gems_cost:
		return false
	if Api.has_account() and spend_sync_enabled:
		var r: Dictionary = await _exchange_remote(gems_cost, gold_gain)
		if bool(r.get("success", false)):
			# 服务端给了权威余额，直接采用，不做本地加减，避免两边算出不同结果
			gems = int(r.get("gems", gems - gems_cost))
			gold = int(r.get("gold", gold + gold_gain))
			_log_txn("exchange", gold_gain, "gold", str(gems_cost))
			currency_changed.emit(gold, gems, dust)
			changed.emit()
			save_game()
			return true
		if str(r.get("error", "")) == "insufficient gems":
			# 服务端说钻不够：本地余额是虚高的，拉回真实值并让这次兑换失败
			var b := await _fetch_balance()
			if b.has("gems"):
				gems = int(b.get("gems", gems))
			if b.has("gold"):
				gold = int(b.get("gold", gold))
			currency_changed.emit(gold, gems, dust)
			save_game()
			return false
	# 未登录 / 网络失败：【RK-07/F2】不再「本地扣钻本地发金」——那是本地造值。
	# 记入待入账队列，联网后由服务端原子接口结算（余额校验 + 乐观锁）。
	queue_pending("exchange", {"gems": gems_cost, "gold": gold_gain,
			"id": "exchange_%d_%d" % [gems_cost, int(Time.get_unix_time_from_system() * 1000.0)]})
	return true


## 兑换请求的传输层，测试可注入。
var exchange_transport: Callable = Callable()


func _exchange_remote(gems_cost: int, gold_gain: int, reward_id: String = "") -> Dictionary:
	if exchange_transport.is_valid():
		return await exchange_transport.call(gems_cost, gold_gain)
	return await Api.exchange(gems_cost, gold_gain, reward_id)


# ── 冒险 ───────────────────────────────────────────────────

func mission_unlocked(mission_id: String) -> bool:
	var m := MetaDefs.mission(mission_id)
	if m.is_empty():
		return false
	var pre := str(m[3])
	if pre == "":
		return true
	return cleared_missions.has(pre)


func clear_mission(mission_id: String) -> Dictionary:
	var m := MetaDefs.mission(mission_id)
	if m.is_empty():
		return {}
	# 首通才发关卡奖励。
	# 以前每次通关都发：56 关累计 6330 金 + 59 张卡可以无限循环刷，
	# 把冒险变成刷钱机器（Flutter 版干脆从不发关卡奖励，只在训练页当文案）。
	# 这里保留「有意义的奖励」，但限首通一次。
	var first_clear := not cleared_missions.has(mission_id)
	if first_clear:
		cleared_missions.append(mission_id)
		# 【RK-01/F2】关卡首通奖励（金币 + 卡）同走待入账：
		# 卡不本地进收藏——否则云档 PUT 后服务端按「拥有」付钻的闭环还在。
		queue_pending("gold", {"amount": int(m[4]), "id": "mission_%s" % mission_id})
		_log_txn("earn_gold", int(m[4]), "gold", mission_id)
		for cid in m[5]:
			queue_pending("card", {"item": str(cid), "id": "mission_card_%s_%s" % [mission_id, str(cid)]})
	_refresh_collected_stat()
	check_achievements()
	changed.emit()
	save_game()
	return {"gold": int(m[4]), "cards": m[5], "boss": bool(m[6])}


# ── 征途（roguelite）存档 ─────────────────────────────────

## 读取进行中的征途；没有就返回 null（对应 Flutter SaveManager.loadRogueliteRun）
func saved_run() -> RogueliteRun:
	if roguelite.is_empty():
		return null
	var run := RogueliteRun.from_dict(roguelite)
	if run.all_nodes.is_empty():
		return null
	return run


func save_run(run: RogueliteRun) -> void:
	if run == null:
		roguelite = {}
	else:
		roguelite = run.to_dict()
	save_game()


func clear_run() -> void:
	roguelite = {}
	save_game()


## 首领关通过：推进章节通关数、累计征途金币
func record_run_victory(chapter_id: String, run_gold: int) -> void:
	var idx := -1
	for i in MetaDefs.CHAPTERS.size():
		if str(MetaDefs.CHAPTERS[i]["id"]) == chapter_id:
			idx = i
			break
	if idx >= 0 and idx + 1 > int(stats.get("chaptersCleared", 0)):
		stats["chaptersCleared"] = idx + 1
	stats["totalGoldEarned"] = int(stats.get("totalGoldEarned", 0)) + run_gold
	check_achievements()
	changed.emit()
	save_game()


# ── 训练模式 ───────────────────────────────────────────────

func training_progress(training_id: String) -> Dictionary:
	if training.has(training_id):
		return training[training_id]
	return {"status": "", "best": 0, "attempts": 0, "medal": "", "at": ""}


## 关卡状态：已完成 / 可玩（前置已过）/ 锁定
func training_status(training_id: String) -> String:
	var m := TrainingData.mission(training_id)
	if m.is_empty():
		return TrainingData.STATUS_LOCKED
	if str(training_progress(training_id).get("status", "")) == TrainingData.STATUS_COMPLETED:
		return TrainingData.STATUS_COMPLETED
	var pre := str(m["prereq"])
	if pre == "":
		return TrainingData.STATUS_UNLOCKED
	if str(training_progress(pre).get("status", "")) == TrainingData.STATUS_COMPLETED:
		return TrainingData.STATUS_UNLOCKED
	return TrainingData.STATUS_LOCKED


func training_unlocked(training_id: String) -> bool:
	return training_status(training_id) != TrainingData.STATUS_LOCKED


## 训练关打完（含失败）：记录尝试次数与最好成绩，通关给勋章
func record_training(training_id: String, won: bool, score: int) -> Dictionary:
	var m := TrainingData.mission(training_id)
	if m.is_empty():
		return {}
	var cur := training_progress(training_id)
	var best := maxi(int(cur.get("best", 0)), score)
	var medal := str(cur.get("medal", ""))
	var status := str(cur.get("status", TrainingData.STATUS_UNLOCKED))
	if won:
		status = TrainingData.STATUS_COMPLETED
		medal = str(m["medal"])
	var entry := {
		"status": status,
		"best": best,
		"attempts": int(cur.get("attempts", 0)) + 1,
		"medal": medal,
		"at": Time.get_datetime_string_from_system(),
	}
	training[training_id] = entry
	if won:
		_log_txn("earn_gold", 0, "gold", training_id)
	changed.emit()
	save_game()
	return entry


# ── 本地账本（交易记录页）──────────────────────────────────

## 对外记一笔流水（签到、外部奖励等界面侧来源）
func log_txn(kind: String, amount: int, currency: String, item: String = "") -> void:
	_log_txn(kind, amount, currency, item)


func _log_txn(kind: String, amount: int, currency: String, item: String = "") -> void:
	txns.push_front({
		"kind": kind, "amount": amount, "currency": currency,
		"item": item, "at": Time.get_datetime_string_from_system(),
	})
	if txns.size() > 200:
		txns.resize(200)


## 把本地余额对齐到服务端权威值。
##
## 余额的真相只有服务端那一个数。本地存档可能是旧设备、清过缓存、
## 或测试期间被补贴过，和服务端差很远。之前各处用「服务端 - 本地」当本次到账，
## 一补就把整份历史余额算成这次充值（玩家看到「充 600 到账 11321」）。
##
## 返回实际变化量（可为负），调用方据此决定提示文案。
## reason="payment" 只在**服务端确认这笔充值已入账**（payment_recent.credited 为真）
## 时传：那样 delta 才是真的到账数量，记成「钻石充值」名正言顺。
##
## 其余情况（换设备、清缓存、测试补贴导致本地余额落后）必须记成「余额校准」。
## 曾经一律记 gem_purchase，结果是玩家点 600 钻石没到账，界面却跳出
## 「钻石充值 +320」——320 只是本地余额与服务端的陈年差额，被误显示成充值金额，
## 既误导玩家也让对账查不出真相。
func sync_balance_from_server(
	server_gems: int, channel: String = "xsolla", reason: String = "sync"
) -> int:
	var delta := server_gems - gems
	if delta == 0:
		return 0
	gems = server_gems
	# 只在「服务端确认到账」时记一条充值流水，其余情况一律不造账。
	#
	# 以前 delta<0 会写 "gem_correction"、其他情况写 "balance_sync"，
	# 这两类都是本地凭空编的条目：服务端账本里根本没有对应的钱，
	# 交易记录页就会出现「钻石调整 -1000」这种查无此账的行，
	# 玩家拿它对余额永远对不上。差额本身已经通过上面 gems = server_gems 抹平了。
	if reason == "payment" and delta > 0:
		_log_txn("gem_purchase", delta, "gem", channel)
	changed.emit()
	save_game()
	return delta


## 登录成功后用服务端账本（players 表）对齐本地双币种余额。
##
## 为什么必须有这一步：本地余额平时是「本地改 + 顺带报服务端」，
## 一旦某条路径漏报、网络抖一下、或者换台设备，两边就永久分叉；
## 而 Cloud.restore_if_fresh() 只在本地没有 meta.json 时才拉云端，
## 老玩家永远拿不到服务端的权威值。实测沙盒号 players 表
## gold=701 / gems=8763，而 playerSave 存档里是 gold=2575 / gems=8574。
##
## players 表是所有消费、充值、流水的唯一账本，所以以它为准；
## 只抹平余额，不造任何本地流水（差额不是一笔真实交易）。
func align_balance_from_server(server_gems: int, server_gold: int) -> void:
	gems = maxi(0, server_gems)
	gold = maxi(0, server_gold)
	currency_changed.emit(gold, gems, dust)
	save_game()

## 交易记录：days = 0 表示全部历史
func transactions(days: int = 0) -> Array:
	if days <= 0:
		return txns.duplicate()
	var cutoff := Time.get_unix_time_from_system() - float(days) * 86400.0
	var out := []
	for t in txns:
		var at := str(t.get("at", ""))
		if at == "":
			continue
		var stamp := Time.get_unix_time_from_datetime_string(at)
		if float(stamp) >= cutoff:
			out.append(t)
	return out


# ── 英雄战绩（英雄统计页）──────────────────────────────────

func _bump_hero_record(hero_id: String, won: bool, damage: int) -> void:
	if hero_id == "":
		return
	var today := _today()
	if not hero_daily.has(today):
		hero_daily[today] = {}
	# 只留最近 120 天的分桶，避免存档无限膨胀
	if hero_daily.size() > 120:
		var dates: Array = hero_daily.keys()
		dates.sort()
		for i in dates.size() - 120:
			hero_daily.erase(dates[i])
	_merge_hero_bucket(hero_records, hero_id, won, damage)
	_merge_hero_bucket(hero_daily[today], hero_id, won, damage)


func _merge_hero_bucket(bucket: Dictionary, hero_id: String, won: bool, damage: int) -> void:
	var rec: Array = bucket.get(hero_id, [0, 0, 0])
	rec[0] = int(rec[0]) + 1
	if won:
		rec[1] = int(rec[1]) + 1
	rec[2] = int(rec[2]) + damage
	bucket[hero_id] = rec


## 按范围取英雄战绩：all / day / week / month → {hero_id: [对局, 胜, 伤害]}
func hero_scope_records(scope: String) -> Dictionary:
	if scope == "all":
		var out := {}
		for hid in hero_records:
			var raw: Array = hero_records[hid]
			out[hid] = [int(raw[0]), int(raw[1]), int(raw[2])]
		return out
	var days := 1
	if scope == "week":
		days = 7
	elif scope == "month":
		days = 30
	var out := {}
	var now := Time.get_unix_time_from_system()
	var bias := float(Time.get_time_zone_from_system().get("bias", 0)) * 60.0
	for i in days:
		var stamp := now - float(i) * 86400.0
		var key := Time.get_date_string_from_unix_time(int(stamp + bias))
		var bucket: Dictionary = hero_daily.get(key, {})
		for hid in bucket:
			var raw: Array = bucket[hid]
			var rec: Array = out.get(hid, [0, 0, 0])
			rec[0] = int(rec[0]) + int(raw[0])
			rec[1] = int(rec[1]) + int(raw[1])
			rec[2] = int(rec[2]) + int(raw[2])
			out[hid] = rec
	return out


## 同学派汇总：class_id -> {matches, wins, damage}
func class_scope_records(scope: String) -> Dictionary:
	var per_hero := hero_scope_records(scope)
	var out := {}
	for hid in per_hero:
		var hero := Database.hero(str(hid))
		var cls := hero.class_id if hero != null else "neutral"
		if not out.has(cls):
			out[cls] = {"matches": 0, "wins": 0, "damage": 0}
		var rec: Array = per_hero[hid]
		out[cls]["matches"] = int(out[cls]["matches"]) + int(rec[0])
		out[cls]["wins"] = int(out[cls]["wins"]) + int(rec[1])
		out[cls]["damage"] = int(out[cls]["damage"]) + int(rec[2])
	return out


# ── 首页展示用 ─────────────────────────────────────────────

func win_rate() -> int:
	var total := int(stats.get("totalMatches", 0))
	if total <= 0:
		return 0
	return clampi(int(stats.get("winCount", 0)) * 100 / total, 0, 100)


## 供 UI 直接取用的一致胜率（0~100），避免各屏自己算浮点出现 >100%
func win_rate_percent() -> float:
	var total := int(stats.get("totalMatches", 0))
	if total <= 0:
		return 0.0
	return clampf(float(int(stats.get("winCount", 0))) * 100.0 / float(total), 0.0, 100.0)
