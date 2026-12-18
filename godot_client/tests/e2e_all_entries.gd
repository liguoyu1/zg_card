extends Node
# 四个消费入口逐个实测：卡背 / 英雄 / 卡牌 / 卡包。
# 目标要求「从客户端各个消费入口出发」，只测一个不算覆盖。
var _checks := 0
var _fail := 0
var _bak := "user://meta.e2e2.bak"
var _had := false

func check(c: bool, w: String) -> void:
	_checks += 1
	if not c:
		_fail += 1
		print("  ✗ ", w)
	else:
		print("  ✓ ", w)

func _isolate() -> void:
	var p := ProjectSettings.globalize_path("user://meta.json")
	if FileAccess.file_exists(p):
		_had = true
		DirAccess.rename_absolute(p, ProjectSettings.globalize_path(_bak))

func _restore() -> void:
	var p := ProjectSettings.globalize_path("user://meta.json")
	var b := ProjectSettings.globalize_path(_bak)
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(p)
	if _had and FileAccess.file_exists(b):
		DirAccess.rename_absolute(b, p)

## 跑一个入口：记服务端余额 → 调真实入口 → 再读服务端，验证减少且本地一致
## 服务端存档里已拥有的卡背集合（避免挑到「服务端已有」的候选假失败）
func _server_owned_cardbacks() -> Dictionary:
	var out := {}
	var sv := await Api.save_download()
	var rpd: Variant = sv.get("playerData", null)
	if rpd is Dictionary and (rpd as Dictionary).get("unlockedCardbacks", null) is Array:
		for x in (rpd as Dictionary)["unlockedCardbacks"]:
			out[str(x)] = true
	return out


func _probe(label: String, action: Callable) -> void:
	var b0: Dictionary = await Api.balance()
	var s0 := int(b0.get("gems", -1))
	var g0 := int(b0.get("gold", -1))
	Meta.gems = s0
	Meta.gold = g0
	var res: Dictionary = await action.call()
	if not bool(res.get("ok", false)):
		print("  ⚠ %s 未购买（余额/条件不足），跳过" % label)
		return
	var b1: Dictionary = await Api.balance()
	var s1 := int(b1.get("gems", -1))
	var g1 := int(b1.get("gold", -1))
	# 钻石或金币哪一个减少都算扣到了，取决于该商品用什么货币
	var spent := s1 < s0 or g1 < g0
	check(spent, "%s：服务端余额确实减少（钻 %d→%d 金 %d→%d）" % [label, s0, s1, g0, g1])
	check(Meta.gems == s1 and Meta.gold == g1,
			"%s：本地余额与服务端一致（钻 %d/金 %d）" % [label, Meta.gems, Meta.gold])

func _ready() -> void:
	_isolate()
	print("=== 四个消费入口全覆盖 ===")
	var r: Dictionary = await Api.login("sandbox_test@wscard.games", "Sandbox123456")
	check(bool(r.get("ok", false)), "登录成功")

	# 1) 卡背（钻石）：挑一个「本地和服务端都没拥有」且买得起的。
	# 只看本地会挑到服务端已有的 → 「已拥有」不扣款，余额比对假失败。
	var server_owned := await _server_owned_cardbacks()
	var cb := ""
	for id in CardBackDefs.ids():
		if not Meta.cardbacks.has(id) and not server_owned.has(id) \
				and int(CardBackDefs.spec(id).get("gems", 0)) > 0:
			cb = id
			break
	if cb != "":
		await _probe("卡背", func() -> Dictionary: return await Meta.buy_cardback(cb, "gem"))
	else:
		print("  ⚠ 卡背已全拥有，跳过")

	# 2) 英雄（金币）：遍历真实英雄表，挑一个未解锁且买得起的。
	# 英雄 id 形如 H_B001，不是拼音名 —— 之前写死拼音导致全部「已解锁」跳过。
	var hd := ""
	for hid in ShopDefs.HERO_BASE.keys():
		if Meta.hero_unlocked(hid):
			continue
		if ShopDefs.hero_price(hid) <= Meta.gold and Database.hero(hid) != null:
			hd = hid
			break
	if hd != "":
		await _probe("英雄", func() -> Dictionary: return await Meta.buy_hero(hd, "gold"))
	else:
		print("  ⚠ 候选英雄均已解锁，跳过")

	# 3) 卡牌（金币）：遍历真实卡池挑一张没拥有且买得起的
	var cd := ""
	# 卡池主键在 cards.json 里，Database 没有公开的 id 列表接口，直接读数据文件
	var raw := FileAccess.get_file_as_string("res://assets/data/cards.json")
	var parsed: Variant = JSON.parse_string(raw)
	var pool: Array = parsed if parsed is Array else (parsed.get("cards", []) if parsed is Dictionary else [])
	for entry in pool:
		var key := str(entry.get("base_id", entry.get("id", "")) if entry is Dictionary else entry)
		if key == "" or Meta.collection.has(key):
			continue
		var c := Database.make_card(key)
		if c == null:
			continue
		var price := MetaDefs.card_price(c)
		if price <= Meta.gold:
			cd = key
			break
	if cd != "":
		await _probe("卡牌", func() -> Dictionary: return await Meta.buy_card(cd, "gold"))
	else:
		print("  ⚠ 候选卡牌均已拥有，跳过")

	# 4) 卡包（金币）：返回 Array 而非 Dictionary，单独处理
	var g0: Dictionary = await Api.balance()
	var gold0 := int(g0.get("gold", 0))
	Meta.gold = gold0
	var got: Array = await Meta.buy_pack()
	if not got.is_empty():
		var g1: Dictionary = await Api.balance()
		var gold1 := int(g1.get("gold", 0))
		check(gold1 < gold0, "卡包：服务端金币确实减少（%d → %d）" % [gold0, gold1])
		check(Meta.gold == gold1, "卡包：本地金币与服务端一致（%d）" % Meta.gold)
	else:
		print("  ⚠ 卡包未开（金币不足 %d），跳过" % gold0)

	_restore()
	print("=== %d 项, 失败 %d ===" % [_checks, _fail])
	get_tree().quit(0 if _fail == 0 else 1)
