extends Node
# 离线/无网络时不能阻塞、不能卡死 —— 这是目标里的硬要求。
# 断网后调消费入口必须立刻返回，且不改变本地余额（放行但不发请求）。
var _checks := 0
var _fail := 0
func check(c: bool, w: String) -> void:
	_checks += 1
	if not c:
		_fail += 1
		print("  ✗ ", w)
	else:
		print("  ✓ ", w)

func _ready() -> void:
	print("=== 离线场景 ===")
	# 未登录：不该发请求，直接放行
	Api.player_id = ""
	Api.token = ""
	var g := Meta.gems
	var t0 := Time.get_ticks_msec()
	var ok: bool = await Meta._sync_spend("gem", 50, "offline")
	var dt := Time.get_ticks_msec() - t0
	check(ok, "未登录时消费同步应放行（否则离线玩不了）")
	check(dt < 1000, "未登录时不得有网络等待（实测 %d ms）" % dt)
	check(Meta.gems == g, "未登录时不应改动本地余额")

	# 开关关闭：同样必须立刻返回
	Meta.spend_sync_enabled = false
	Api.player_id = "fake"
	Api.token = "fake"
	t0 = Time.get_ticks_msec()
	ok = await Meta._sync_spend("gem", 50, "off")
	dt = Time.get_ticks_msec() - t0
	check(ok, "同步开关关闭时应放行")
	check(dt < 500, "开关关闭时不得有网络等待（实测 %d ms）" % dt)
	Meta.spend_sync_enabled = true
	print("=== %d 项, 失败 %d ===" % [_checks, _fail])
	get_tree().quit(0 if _fail == 0 else 1)
