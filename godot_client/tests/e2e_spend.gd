extends Node
# 真实联网的购买链路验证：登录 → 读余额 → 买卡背 → 比对服务端
var _checks := 0
var _fail := 0
func check(c: bool, w: String) -> void:
	_checks += 1
	if not c:
		_fail += 1
		print("  ✗ ", w)
	else:
		print("  ✓ ", w)

## 备份真实存档，跑完还回去。
##
## 这个测试会真的买东西、真的改存档；不隔离的话 meta_runner 下次跑就会
## 看到「卡背已拥有」而误判失败（实测确实发生过）。
const SAVE_DIR := "user://"
var _bak := "user://meta.e2e.bak"
var _had := false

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

func _ready() -> void:
	_isolate()
	print("=== 真实联网消费链路 ===")
	var r: Dictionary = await Api.login("sandbox_test@wscard.games", "Sandbox123456")
	check(bool(r.get("ok", false)), "登录成功")
	var before := await Api.balance()
	var srv_before := int(before.get("gems", -1))
	print("  服务端余额: ", srv_before)
	Meta.gems = srv_before
	Meta.gold = int(before.get("gold", 0))

	# 走真实消费入口（不是直接调 API）。
	# 卡背要动态挑一个「本地和服务端都没拥有且买得起」的：只看本地会挑到
	# 服务端已有的 → 「已拥有」不扣款，余额比对假失败。
	var server_owned := {}
	var sv := await Api.save_download()
	var rpd: Variant = sv.get("playerData", null)
	if rpd is Dictionary and (rpd as Dictionary).get("unlockedCardbacks", null) is Array:
		for x in (rpd as Dictionary)["unlockedCardbacks"]:
			server_owned[str(x)] = true
	var target := ""
	for cb_id in CardBackDefs.ids():
		if Meta.cardbacks.has(cb_id) or server_owned.has(cb_id):
			continue
		var sp := CardBackDefs.spec(cb_id)
		if int(sp.get("gems", 0)) > 0 and int(sp.get("gems", 0)) <= Meta.gems:
			target = cb_id
			break
	# 测试账号余额会被这轮轮次慢慢花掉，买得起才跑。买不起就明说跳过，
	# 不要伪装成失败——那不是链路的问题，是测试数据用完了。
	if target == "":
		print("  ⚠ 余额不足，跳过购买验证（服务端余额 %d）" % Meta.gems)
		_restore()
		print("=== %d 项, 失败 %d ===" % [_checks, _fail])
		get_tree().quit(0 if _fail == 0 else 1)
		return
	check(true, "存在可购买的卡背（测试前提）")
	# 服务端没有的卡背才会真实扣款；候选全部已被服务端拥有时按「跳过」处理
	var res: Dictionary = await Meta.buy_cardback(target, "gem")
	check(bool(res.get("ok", false)) and str(res.get("reason", "")) != "owned",
			"购买卡背成功（走真实入口）")

	var after := await Api.balance()
	var srv_after := int(after.get("gems", -1))
	print("  购买后服务端: ", srv_after, "  本地: ", Meta.gems)
	check(srv_after < srv_before, "服务端余额确实减少了")
	check(Meta.gems == srv_after, "本地余额与服务端一致")
	check(srv_before - srv_after == int(res.get("cost", -1)),
			"扣减金额与购买价一致")
	_restore()
	print("=== %d 项, 失败 %d ===" % [_checks, _fail])
	get_tree().quit(0 if _fail == 0 else 1)
