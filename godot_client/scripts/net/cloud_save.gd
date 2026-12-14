## 云存档（Autoload: Cloud）：把本地元系统状态同步到正式后台的 /api/save。
##
## 口径与 Flutter 版 `BalanceService.saveToCloud` 完全一致：上传的是
## `{playerData: {...}}`，字段名沿用 `PlayerData.toJson`（gold / gems /
## rankScore / unlockedCards / unlockedHeroes / stats …），这样同一账号在
## Web（Flutter）和 Godot 客户端之间读得到彼此的存档。
##
## 两条保守规则，宁可不同步也不毁档：
##   1. 只有本地**没有** meta.json（真正的新装）时才会拉云端覆盖本地；
##   2. 上传节流 6 秒，避免一次结算里 gold 变化十几次就打十几次接口。
extends Node

const THROTTLE := 6.0

var enabled: bool = false
var last_upload_ok: bool = false
var last_error: String = ""

var _timer: Timer = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.wait_time = THROTTLE
	_timer.timeout.connect(_flush)
	add_child(_timer)


## 由启动页在账号就绪后调用
func activate() -> void:
	if enabled:
		return
	enabled = true
	Meta.changed.connect(_schedule)


func _schedule() -> void:
	if not enabled or not Api.has_account():
		return
	_timer.start()


func _flush() -> void:
	if not Api.has_account():
		return
	var save := to_player_data()
	await _merge_server_assets(save)
	var ok: bool = await Api.save_upload({"playerData": save, "client": "godot", "version": AppConfig.GAME_VERSION})
	last_upload_ok = ok
	if not ok:
		last_error = Api.last_error


## 上传前把服务端已记录、但本地不产出的资产字段合并进来。
##
## 上传是整包覆盖（PUT /api/save）。而 /api/shop/buy-* 和 /api/shop/unlock-premium
## 是服务端往同一个 JSON 里写 unlockedCardbacks / bpPremium 的 —— 客户端不知道
## 这两个字段，整包一传就把它们冲掉了。表现是：刚买的卡背、刚解锁的高级战令，
## 下一次自动存档后从服务端消失，客服那边查不到购买记录。
##
## 只合并这两个「服务端独占」的字段，其余一律以本地为准（本地才是
## 金币、卡牌、战绩这些实时数据的权威来源）。
func _merge_server_assets(save: Dictionary) -> void:
	var remote: Dictionary = await Api.save_download()
	var rpd = remote.get("playerData", null)
	if not rpd is Dictionary:
		return
	# 卡背：取并集，本地和服务端谁有都算有
	var merged: Array = []
	for x in save.get("unlockedCardbacks", []):
		if not merged.has(str(x)):
			merged.append(str(x))
	for x in rpd.get("unlockedCardbacks", []):
		var sid := str(x)
		if sid != "" and not merged.has(sid):
			merged.append(sid)
	# 本地已知的卡背也要算进去（本地商店买了但还没上传过）
	for sid in Meta.cardbacks:
		var s2 := str(sid)
		if not merged.has(s2):
			merged.append(s2)
	save["unlockedCardbacks"] = merged
	# 高级战令：任一侧解锁即为解锁，不能因为本地没这个字段就回退成未解锁
	save["bpPremium"] = bool(Meta.bp_premium) or bool(rpd.get("bpPremium", false))


func upload_now() -> bool:
	await _flush()
	return last_upload_ok


## 本地元系统 → Flutter 版 PlayerData 结构
func to_player_data() -> Dictionary:
	# Godot 版没有「英雄逐个解锁」这一层（21 位英雄全开放），
	# 因此上报全部 id，保证 Flutter 端读到的阵容与这里一致。
	var heroes: Array = []
	for h in Database.all_heroes():
		heroes.append(h.id)
	var cards: Array = []
	for base_id in Meta.collection.keys():
		cards.append(str(base_id))
	var medals: Array = []
	for mid in Meta.training.keys():
		var row: Dictionary = Meta.training[mid]
		if str(row.get("status", "")) == "cleared":
			medals.append(str(mid))
	return {
		"id": Api.player_id,
		"name": Api.player_name,
		"level": 1,
		"exp": int(Meta.stats.get("bpXp", 0)),
		"gold": Meta.gold,
		"gems": Meta.gems,
		"rankScore": Meta.rating,
		"rank": 1,
		"unlockedHeroes": heroes,
		"unlockedCards": cards,
		"achievedMedals": medals,
		"deckSlots": {"slot_1": 0},
		"lastLogin": Time.get_datetime_string_from_system().replace(" ", "T"),
		"totalMatches": int(Meta.stats.get("totalMatches", 0)),
		"winCount": int(Meta.stats.get("winCount", 0)),
		"firstRun": false,
		"stats": Meta.stats,
		"lastTrialWeek": 0,
		"starterSeeded": true,
	}


## 只有新装（本地还没有 meta.json）才从云端恢复，避免覆盖已经在玩的档
func restore_if_fresh() -> bool:
	if not Api.has_account():
		return false
	if FileAccess.file_exists(Meta.SAVE_PATH):
		return false
	var save: Dictionary = await Api.save_download()
	var pd = save.get("playerData", null)
	if not pd is Dictionary:
		return false
	Meta.gold = int(pd.get("gold", Meta.gold))
	Meta.gems = int(pd.get("gems", Meta.gems))
	Meta.rating = int(pd.get("rankScore", Meta.rating))
	if pd.get("stats") is Dictionary:
		for k in pd["stats"].keys():
			Meta.stats[str(k)] = int(pd["stats"][k])
	if pd.get("unlockedCards") is Array:
		for base_id in pd["unlockedCards"]:
			Meta.collection[str(base_id)] = maxi(1, int(Meta.collection.get(str(base_id), 0)))
	# 服务端记录过的付费资产要能读回来，否则重装就白买了
	if pd.get("unlockedCardbacks") is Array:
		for cb in pd["unlockedCardbacks"]:
			var sid := str(cb)
			if sid != "" and not Meta.cardbacks.has(sid):
				Meta.cardbacks.append(sid)
	if bool(pd.get("bpPremium", false)):
		Meta.bp_premium = true
	Meta.save_game()
	Meta.changed.emit()
	return true