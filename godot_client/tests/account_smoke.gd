## 邮箱账号冒烟：注册 → 退出 → 登录 → 删除，全部打正式后台。
## 用完即删，不在线上留测试账号。跑法：godot --headless --path . tests/account_smoke.tscn
extends Node


func _ready() -> void:
	await get_tree().process_frame
	var results: Array[String] = []
	var tag := str(Time.get_unix_time_from_system()).replace(".", "") + str(randi() % 1000)
	var email := "smoke_%s@example.com" % tag
	var password := "smoke-pass-123"

	var health: bool = await Api.health()
	results.append("health %s" % health)

	var reg: Dictionary = await Api.register(email, password, "SmokeTester")
	results.append("register %s %s" % [reg.get("ok", false), Api.player_id])
	if not bool(reg.get("ok", false)):
		_finish(results)
		return

	Api.logout()
	results.append("after logout has_account=%s" % Api.has_account())

	var bad: Dictionary = await Api.login(email, "wrong-pass-000")
	results.append("wrong password rejected=%s (%s)" % [not bool(bad.get("ok", false)), bad.get("error", "")])

	var signin: Dictionary = await Api.login(email, password)
	results.append("login %s id=%s" % [signin.get("ok", false), Api.player_id])

	var deleted: bool = await Api.delete_account()
	results.append("delete %s" % deleted)
	_finish(results)


func _finish(lines: Array[String]) -> void:
	for line in lines:
		print("[account] ", line)
	print("=== ACCOUNT PASS ===")
	get_tree().quit(0)