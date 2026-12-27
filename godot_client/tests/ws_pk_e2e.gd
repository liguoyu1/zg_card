extends Node

## 本地 WS 实时在线 PK 双进程验证（直连本地 Nitro WebSocket 服务，无 mock）：
## 验证 WS 实时匹配推送 → 同房同 seed 开战 → 回合结束动作端到端延迟 → 服务端回合时钟两端一致。
## 用法：
##   ZG_API_BASE=http://127.0.0.1:3210 WS_PK_OUT=/tmp/wspk ONLINE_ROLE=host  godot --headless --path . tests/ws_pk_e2e.tscn
##   ZG_API_BASE=http://127.0.0.1:3210 WS_PK_OUT=/tmp/wspk ONLINE_ROLE=guest ONLINE_TOKEN=... ONLINE_PLAYER_ID=... \
##       godot --headless --path . tests/ws_pk_e2e.tscn

var _role := ""
var _battle: Node = null
var _match_info := {}

func _ready() -> void:
	_role = OS.get_environment("ONLINE_ROLE")
	var out_dir := OS.get_environment("WS_PK_OUT")
	if out_dir == "":
		out_dir = "/tmp/wspk"
	DirAccess.make_dir_recursive_absolute(out_dir)
	await get_tree().process_frame
	if OS.get_environment("ONLINE_TOKEN") != "":
		Api.token = OS.get_environment("ONLINE_TOKEN")
		Api.player_id = OS.get_environment("ONLINE_PLAYER_ID")
		Api.player_name = OS.get_environment("ONLINE_PLAYER_NAME")
		Api.email = ""
	# 防止 autoload 用本地缓存 token 先自动连了一次：先断开再以当前 token 连接
	Rt.disconnect_now()
	await get_tree().create_timer(0.1).timeout
	Rt.match_found.connect(func(d): _match_info = d)
	print("[ws_pk] role=%s base=%s player=%s" % [_role, Api.base_url, Api.player_id])

	await Api.match_leave()
	Rt.queue_join("H_B001" if _role == "host" else "H_B002", 1000.0)
	var t0 := Time.get_ticks_msec()
	while _match_info.is_empty() and Time.get_ticks_msec() - t0 < 12000:
		await get_tree().create_timer(0.05).timeout
	if _match_info.is_empty():
		print("[ws_pk] FAIL no match within 12s role=", _role)
		get_tree().quit(1)
		return
	var room_id := str(_match_info.get("matchId", ""))
	var opp: Dictionary = _match_info.get("opponent", {})
	var is_host := bool(_match_info.get("isHost", false))
	print("[ws_pk] matched role=%s room=%s is_host=%s ws_match_delay_ms=%d" % [
		_role, room_id, str(is_host), Time.get_ticks_msec() - t0])
	_write_json("%s/match_%s.json" % [out_dir, _role], {"matchId": room_id, "isHost": is_host, "wsMatchMs": Time.get_ticks_msec() - t0})

	Router.current = "battle"
	Router.payload = {
		"hero": "H_B001" if _role == "host" else "H_B002",
		"enemy_hero": str(opp.get("odHeroId", "")) if str(opp.get("odHeroId", "")) != "" else "H_B002",
		"online": true, "is_host": is_host, "match_id": room_id,
		"opp_id": str(opp.get("odID", "")), "pk": true,
	}
	_battle = (load("res://scenes/battle.tscn") as PackedScene).instantiate()
	add_child(_battle)
	for _i in 300:
		await get_tree().create_timer(0.05).timeout
		var e = _battle.get("engine")
		if e != null and e.state.phase == Enums.PHASE_PLAYING and _battle.get("_server_deadline_ms") > 0.0:
			break
	var eng = _battle.get("engine")
	if eng == null or eng.state.phase != Enums.PHASE_PLAYING:
		print("[ws_pk] FAIL engine not playing phase=", eng.state.phase if eng != null else -1)
		get_tree().quit(1)
		return
	var seed_v: int = eng.state.seed_value
	_write_json("%s/start_%s.json" % [out_dir, _role], {"seed": seed_v, "deadline": _battle.get("_server_deadline_ms")})
	print("[ws_pk] playing role=%s seed=%d turn=%d active=%s my_pid=%s dl=%s label=%s" % [
		_role, seed_v, eng.state.turn_number, eng.state.active_id, _battle.get("_my_pid"),
		str(_battle.get("_server_deadline_ms")), _countdown_text()])

	# 严格文件握手：每一棒 sender 写 sent_r_leg.json，receiver 先等 sent 文件并核对 turnBefore，再观测 turn_number 增长。
	var latencies: Array = []
	for r in 3:
		for leg in 2:
			var sender_is_host := leg == 0
			var i_am_sender: bool = (is_host == sender_is_host)
			var my_pid := str(_battle.get("_my_pid"))
			var sent_path := "%s/sent_%d_%d.json" % [out_dir, r, leg]
			var ack_path := "%s/obs_%d_%d.json" % [out_dir, r, leg]
			if i_am_sender:
				var w0 := Time.get_ticks_msec()
				while (not eng.is_my_turn(my_pid) or eng.state.is_ended()) and Time.get_ticks_msec() - w0 < 8000:
					await get_tree().create_timer(0.02).timeout
				await get_tree().create_timer(0.05).timeout
				var turn_before: int = eng.state.turn_number
				_write_json(sent_path + ".ready", {"b": turn_before})
				var t_call0 := int(Time.get_unix_time_from_system() * 1000.0)
				_battle.call("_on_end_turn")
				var t_local_done := int(Time.get_unix_time_from_system() * 1000.0)
				_write_json(sent_path, {"at": t_call0, "localDoneAt": t_local_done, "by": _role, "turnBefore": turn_before})
				var w1 := Time.get_ticks_msec()
				while not FileAccess.file_exists(ack_path) and Time.get_ticks_msec() - w1 < 8000:
					await get_tree().create_timer(0.02).timeout
				var obs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ack_path))
				var e2e := int(obs.get("at", 0)) - t_call0
				var local_cost := t_local_done - t_call0
				var recv_cost := int(obs.get("afterAfter", 0)) - int(obs.get("at", 0))
				latencies.append(e2e)
				print("[ws_pk] LAT r=%d leg=%d e2e=%dms (localCallCost=%dms, peerUiCost=%dms)" % [r, leg, e2e, local_cost, recv_cost])
			else:
				var w0 := Time.get_ticks_msec()
				while not FileAccess.file_exists(sent_path) and Time.get_ticks_msec() - w0 < 8000:
					await get_tree().create_timer(0.005).timeout
				var sent: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(sent_path))
				var turn_before := int(sent.get("turnBefore", 0))
				var w1 := Time.get_ticks_msec()
				while eng.state.turn_number <= turn_before and Time.get_ticks_msec() - w1 < 8000:
					await get_tree().process_frame
				var obs_at := int(Time.get_unix_time_from_system() * 1000.0)
				var dl_at_obs: float = _battle.get("_server_deadline_ms")
				await get_tree().process_frame
				_write_json(ack_path, {"at": obs_at, "afterAfter": int(Time.get_unix_time_from_system() * 1000.0), "turnAfter": eng.state.turn_number, "label": _countdown_text(), "dl": dl_at_obs})
				print("[ws_pk] OBS r=%d leg=%d turn=%d label=%s dl=%s" % [r, leg, eng.state.turn_number, _countdown_text(), str(dl_at_obs)])

	# 双方再核一次当前服务端 deadline 与引擎状态
	await get_tree().create_timer(0.2).timeout
	_write_json("%s/final_%s.json" % [out_dir, _role], {
		"seed": seed_v, "turn": eng.state.turn_number, "active": eng.state.active_id,
		"deadline": _battle.get("_server_deadline_ms"), "label": _countdown_text(),
		"wsOpen": Rt.is_open(),
	})
	print("[ws_pk] DONE role=%s latencies=%s final_turn=%d label=%s" % [_role, str(latencies), eng.state.turn_number, _countdown_text()])
	await get_tree().create_timer(0.5).timeout
	get_tree().quit(0)


func _countdown_text() -> String:
	var lbl = _battle.get("_countdown_label")
	return str(lbl.text) if lbl != null and is_instance_valid(lbl) else ""


func _write_json(path: String, d: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(d))
		f.close()
