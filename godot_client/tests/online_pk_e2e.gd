extends Node

## 真实线上 PK 全流程（两个进程，直连生产后台，不做任何 mock）：
##   host  = 本机已登录的测试号（user://account.json）
##   guest = 临时游客号（环境变量 ONLINE_TOKEN / ONLINE_PLAYER_ID / ONLINE_PLAYER_NAME）
## 流程：匹配队列 → 配对 → 同一房间 → 双方用真实 battle.tscn(online) 开局 →
##       host 结束回合经云端中继到 guest → guest 结束回合回到 host。
## 用法：
##   ONLINE_ROLE=host  godot --headless --path . tests/online_pk_e2e.tscn
##   ONLINE_ROLE=guest ONLINE_TOKEN=... ONLINE_PLAYER_ID=... ONLINE_PLAYER_NAME=... \
##       godot --headless --path . tests/online_pk_e2e.tscn

var _role := ""
var _battle: Node = null

func _ready() -> void:
	_role = OS.get_environment("ONLINE_ROLE")
	await get_tree().process_frame
	if _role == "guest":
		Api.token = OS.get_environment("ONLINE_TOKEN")
		Api.player_id = OS.get_environment("ONLINE_PLAYER_ID")
		Api.player_name = OS.get_environment("ONLINE_PLAYER_NAME")
		Api.email = ""
		await get_tree().create_timer(1.2).timeout
	print("[pk_e2e] ", _role, " base=", Api.base_url, " health=", await Api.health())
	var my_hero := "H_B001" if _role == "host" else "H_B002"
	var rating := 1000 if _role == "host" else 1010
	await Api.match_leave()
	await Api.match_join(my_hero, rating)
	if _role == "host":
		await get_tree().create_timer(0.8).timeout
	var res := {"matched": false}
	for i in 30:
		res = await Api.match_check(my_hero, rating)
		if bool(res.get("matched", false)):
			break
		await get_tree().create_timer(0.5).timeout
	if not bool(res.get("matched", false)):
		print("[pk_e2e] ", _role, " FAIL no match")
		get_tree().quit(1)
		return
	var opp: Dictionary = res.get("opponent", {})
	var opp_id := str(opp.get("odID", ""))
	var opp_hero := str(opp.get("odHeroId", ""))
	var is_host := Api.player_id < opp_id
	print("[pk_e2e] ", _role, " matched room=", res.get("roomId"), " me=", Api.player_id, " opp=", opp_id, " opp_hero=", opp_hero, " is_host=", is_host)
	Router.current = "battle"
	Router.payload = {"hero": my_hero, "enemy_hero": opp_hero, "online": true,
			"is_host": is_host, "match_id": str(res.get("roomId", "")), "opp_id": opp_id, "pk": true}
	_battle = (load("res://scenes/battle.tscn") as PackedScene).instantiate()
	add_child(_battle)
	for ti in 16:
		await get_tree().create_timer(0.5).timeout
		var e0 = _battle.get("engine")
		if _role == "guest":
			print("[pk_dbg] guest t=%.1f engine=%s phase=%s remote_seed=%s seen=%s" % [0.5 * (ti + 1), str(e0 != null), str(e0.state.phase if e0 != null else -1), str(_battle.get("_remote_seed")), str(_battle.get("_seen_seq"))])
		if e0 != null and e0.state.phase == Enums.PHASE_PLAYING:
			break
	var eng = _battle.get("engine")
	var my_pid := str(_battle.get("_my_pid"))
	if eng == null or eng.state.phase != Enums.PHASE_PLAYING:
		print("[pk_e2e] ", _role, " FAIL battle did not start phase=", eng.state.phase if eng != null else -1)
		get_tree().quit(1)
		return
	var seed_v: int = int(eng.state.seed_value)
	print("[pk_e2e] ", _role, " battle started my_pid=", my_pid, " seed=", seed_v, " remote_seed=", _battle.get("_remote_seed"), " turn=", eng.state.turn_number, " active=", eng.state.active_id)
	var out := {"role": _role, "pid": my_pid, "seed": seed_v, "turn": eng.state.turn_number, "active": eng.state.active_id, "online": bool(_battle.get("_online"))}
	if _role == "host":
		out["started_my_turn"] = eng.is_my_turn(my_pid)
		await get_tree().create_timer(1.0).timeout
		_battle.call("_on_end_turn")
		out["ended_turn"] = true
		print("[pk_e2e] host sent end turn; waiting for guest to act through cloud...")
		var back := false
		for i in 40:
			await get_tree().create_timer(0.4).timeout
			if eng.is_my_turn(my_pid) and int(eng.state.turn_number) >= 3:
				back = true
				break
		out["turn_back_to_host"] = back
		out["final_turn"] = int(eng.state.turn_number)
		out["final_active"] = eng.state.active_id
		var stored: Array = await Api.poll_actions(str(Router.payload.get("match_id", "")), 0)
		var types := []
		for a in stored:
			var act: Dictionary = a.get("action", {}) if a is Dictionary else {}
			types.append("%s:%s" % [str(a.get("odID", "")).substr(0, 6) if a is Dictionary else "?", str(act.get("type", ""))])
		print("[pk_e2e] host seen_seq=", _battle.get("_seen_seq"), " server_actions=", types)
		print("[pk_e2e] host started_my_turn=", out["started_my_turn"], " turn_back_to_host=", back, " final_turn=", out["final_turn"], " active=", out["final_active"])
		_write("/tmp/online_pk_host.json", out)
		await get_tree().create_timer(1.0).timeout
		get_tree().quit(0 if (out["started_my_turn"] and back) else 1)
	else:
		var got := false
		for i in 40:
			await get_tree().create_timer(0.4).timeout
			if eng.is_my_turn(my_pid):
				got = true
				break
		out["received_host_end"] = got
		out["turn_when_mine"] = int(eng.state.turn_number)
		if got:
			await get_tree().create_timer(0.8).timeout
			_battle.call("_on_end_turn")
			out["sent_end"] = true
			await get_tree().create_timer(2.5).timeout
			var stored: Array = await Api.poll_actions(str(Router.payload.get("match_id", "")), 0)
			var types := []
			for a in stored:
				var act: Dictionary = a.get("action", {}) if a is Dictionary else {}
				types.append("%s:%s" % [str(a.get("odID", "")).substr(0, 6) if a is Dictionary else "?", str(act.get("type", ""))])
			print("[pk_e2e] guest after send: _seq=", _battle.get("_seq"), " server_actions=", types)
		print("[pk_e2e] guest received_host_end=", got, " turn=", out["turn_when_mine"], " seed=", seed_v, " remote_seed=", _battle.get("_remote_seed"))
		_write("/tmp/online_pk_guest.json", out)
		await get_tree().create_timer(1.0).timeout
		get_tree().quit(0 if got else 1)


func _write(path: String, data: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data))
		f.close()
