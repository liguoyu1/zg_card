## 正式后台连通性冒烟：无头跑一遍真实接口，验证客户端网络层没有协议级错误。
##
##   godot --headless --path . tests/net_smoke.tscn
##
## 只读接口（健康检查/排行榜/公告）必须成功；写接口（打卡）允许因为
## 「今天已打卡」返回 success:false，那也说明链路是通的。
extends Node


func _ready() -> void:
	var fails := 0
	print("[net] base =", Api.base_url)

	var healthy: bool = await Api.health()
	print("[net] health:", healthy)
	if not healthy:
		fails += 1

	var logged_in: bool = await Api.ensure_account()
	print("[net] account:", logged_in, "id=", Api.player_id, "name=", Api.player_name)
	if not logged_in:
		fails += 1

	var board: Array = await Api.leaderboard(8)
	print("[net] leaderboard rows:", board.size())
	if board.size() > 0:
		var top: Dictionary = board[0]
		print("[net]   top1:", top.get("name", ""), "elo=", top.get("elo", 0))
	else:
		fails += 1

	if logged_in:
		var rank: int = await Api.my_rank()
		print("[net] my rank:", rank)

	var news: Array = await Api.announcements("zh")
	print("[net] announcements:", news.size())

	if logged_in:
		var checkin: Dictionary = await Api.checkin()
		print("[net] checkin:", JSON.stringify(checkin).substr(0, 120))

		var save_ok: bool = await Api.save_upload({"probe": "smoke", "at": Time.get_datetime_string_from_system()})
		print("[net] save upload:", save_ok)
		if not save_ok:
			fails += 1
		var ver: int = await Api.save_version()
		print("[net] save version:", ver)

	print("=== NET %s ===" % ("PASS" if fails == 0 else "FAIL(%d)" % fails))
	get_tree().quit(0 if fails == 0 else 1)