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
## 轮询云存档版本的间隔（秒）。Flutter 版是 5s 轮询 + 回前台立即拉一次；
## Godot 之前只有「本地变了就上传」的单向同步，别的设备（或 Flutter 版）
## 改了档，这边要重启才看得到 —— 多端长期分叉。
const POLL_INTERVAL := 5.0

var enabled: bool = false
var last_upload_ok: bool = false
var last_error: String = ""

var _timer: Timer = null
var _poll_timer: Timer = null
## 最后一次见过的服务端版本（updatedAt 转 unix 秒）；0=还没对齐过
var _last_seen_version: int = 0
var _polling: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.wait_time = THROTTLE
	_timer.timeout.connect(_flush)
	add_child(_timer)
	_poll_timer = Timer.new()
	_poll_timer.one_shot = false
	_poll_timer.wait_time = POLL_INTERVAL
	_poll_timer.timeout.connect(_poll)
	add_child(_poll_timer)


## 轮询：服务端版本比我们见过的更新 → 拉下来做「只增不减」的资产对账。
## 余额/战绩不在这里覆盖（由 players 表对齐与对局流程各自负责）。
func _poll() -> void:
	if _polling or not enabled or not Api.has_account():
		return
	_polling = true
	var ver: int = await Api.save_version()
	if ver > 0:
		if _last_seen_version == 0:
			# 首次轮询：先把云端的资产对一遍账，再记住版本号
			await restore_if_fresh()
			_last_seen_version = ver
		elif ver > _last_seen_version:
			await restore_if_fresh()
			_last_seen_version = ver
	_polling = false


func _notification(what: int) -> void:
	# 回到前台立刻拉一次，不用等下一个 5 秒
	if what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		if enabled and Api.has_account():
			_poll()


## 由启动页在账号就绪后调用
func activate() -> void:
	if enabled:
		return
	enabled = true
	Meta.changed.connect(_schedule)
	if _poll_timer != null:
		_poll_timer.start()


func _schedule() -> void:
	if not enabled or not Api.has_account():
		return
	_timer.start()


func _flush() -> void:
	if not Api.has_account():
		return
	var save := to_player_data()
	await _merge_server_assets(save)
	var ok: bool = await Api.save_upload({
		"playerData": save,
		"collection": to_collection(),
		"client": "godot",
		"version": AppConfig.GAME_VERSION,
	})
	last_upload_ok = ok
	if ok:
		# 自己这一笔也会推进 updatedAt，记下来，免得下一轮轮询把它当成别端改动
		_last_seen_version = await Api.save_version()
	else:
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
	# 英雄同理：本地少了几位（换设备/清缓存后还没拉回来）不能把服务端的记录冲掉
	var merged_heroes: Array = []
	for x in save.get("unlockedHeroes", []):
		if not merged_heroes.has(str(x)):
			merged_heroes.append(str(x))
	for x in rpd.get("unlockedHeroes", []):
		var hid := str(x)
		if hid != "" and not merged_heroes.has(hid):
			merged_heroes.append(hid)
	for hid in Meta.unlocked_heroes:
		var h2 := str(hid)
		if not merged_heroes.has(h2):
			merged_heroes.append(h2)
	save["unlockedHeroes"] = merged_heroes
	# 高级战令：任一侧解锁即为解锁，不能因为本地没这个字段就回退成未解锁
	save["bpPremium"] = bool(Meta.bp_premium) or bool(rpd.get("bpPremium", false))


func upload_now() -> bool:
	await _flush()
	return last_upload_ok


## 本地元系统 → Flutter 版 PlayerData 结构
func to_player_data() -> Dictionary:
	# 英雄是逐个买的（商店 /api/shop/buy-hero 卖的就是它），必须上报**真实归属**。
	# 原来这里无脑上报全部 21 位：服务端存档里永远是「全英雄」，
	# 既让购买记录失去意义，也会把免费英雄带给读同一份存档的 Flutter 端。
	var heroes: Array = []
	for hid in Meta.unlocked_heroes:
		heroes.append(str(hid))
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


## 本地收藏 → Flutter 的 Collection 结构（save_manager.dart:342-352）。
## 之前只发 unlockedCards 数组，重复卡数量、收藏夹全丢，
## Flutter 端读到的每张卡都是 1 张。
func to_collection() -> Dictionary:
	var cards: Dictionary = {}
	for base_id in Meta.collection.keys():
		var n := int(Meta.collection[base_id])
		if n > 0:
			cards[str(base_id)] = n
	var fav: Array = []
	for f in Meta.favorites:
		var sid := str(f)
		if sid != "" and not fav.has(sid):
			fav.append(sid)
	return {"cards": cards, "cardCopies": cards.duplicate(), "favoriteCards": fav}


## 登录时拉一次云端存档。
##
## 分两种口径：
##   * 新装（本地没有 meta.json）：金币/钻石/段位/战绩 + 全部资产都按云端来；
##   * 老档：只做「只增不减」的资产对账（卡牌/英雄/卡背/战令），
##     金币钻石和战绩一律不动，避免把在玩的进度冲掉。
##
## 老档也要对账，是因为清理浏览器缓存、换设备之后本地资产会归零，
## 而云端明明有购买记录 —— 老代码只在「没有 meta.json」时才恢复，
## 结果这类玩家重登之后发现自己买的英雄和卡全没了。
func restore_if_fresh() -> bool:
	if not Api.has_account():
		return false
	var fresh := not FileAccess.file_exists(Meta.SAVE_PATH)
	var save: Dictionary = await Api.save_download()
	var pd = save.get("playerData", null)
	if not pd is Dictionary:
		return false
	var changed := false
	if fresh:
		Meta.gold = int(pd.get("gold", Meta.gold))
		Meta.gems = int(pd.get("gems", Meta.gems))
		Meta.rating = int(pd.get("rankScore", Meta.rating))
		if pd.get("stats") is Dictionary:
			for k in pd["stats"].keys():
				Meta.stats[str(k)] = int(pd["stats"][k])
	# 优先用 collection 里的数量（Flutter 存了每张卡的重复张数）；
	# 老存档只有 unlockedCards 数组时按每张 1 张补。
	var coll = save.get("collection", null)
	if coll is Dictionary:
		for key in ["cards", "cardCopies"]:
			var m = coll.get(key, null)
			if m is Dictionary:
				for base_id in m.keys():
					var cid2 := str(base_id)
					var cnt := int(m[base_id])
					if cid2 != "" and cnt > int(Meta.collection.get(cid2, 0)):
						Meta.collection[cid2] = cnt
						changed = true
		if coll.get("favoriteCards") is Array:
			for fv in coll["favoriteCards"]:
				var fid := str(fv)
				if fid != "" and not Meta.favorites.has(fid):
					Meta.favorites.append(fid)
					changed = true
	if pd.get("unlockedCards") is Array:
		for base_id in pd["unlockedCards"]:
			var cid := str(base_id)
			if cid != "" and int(Meta.collection.get(cid, 0)) <= 0:
				Meta.collection[cid] = 1
				changed = true
	# 英雄：商店逐个卖，服务端是权威（buy-hero 由服务端记账，上传时服务端会忽略
	# 客户端这份列表）。所以这里以云端为准覆盖本地，而不是取并集 ——
	# 并集会把「旧客户端无脑上报全 21 位」那份脏数据永久留在本地。
	# 初始英雄（孙膑）永远保留，云端列表为空时不覆盖。
	if pd.get("unlockedHeroes") is Array and not (pd["unlockedHeroes"] as Array).is_empty():
		var heroes: Array = []
		for hid in pd["unlockedHeroes"]:
			var sid_h := str(hid)
			if sid_h != "" and not heroes.has(sid_h):
				heroes.append(sid_h)
		for st in ShopDefs.STARTER_HEROES:
			if not heroes.has(str(st)):
				heroes.append(str(st))
		if heroes != Meta.unlocked_heroes:
			Meta.unlocked_heroes = heroes
			changed = true
	# 服务端记录过的付费资产要能读回来，否则重装就白买了
	if pd.get("unlockedCardbacks") is Array:
		for cb in pd["unlockedCardbacks"]:
			var sid := str(cb)
			if sid != "" and not Meta.cardbacks.has(sid):
				Meta.cardbacks.append(sid)
				changed = true
	if bool(pd.get("bpPremium", false)) and not Meta.bp_premium:
		Meta.bp_premium = true
		changed = true
	Meta.mark_restored()
	Meta.changed.emit()
	return fresh or changed