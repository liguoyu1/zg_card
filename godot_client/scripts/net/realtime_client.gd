## 实时联机长连接（Autoload: Rt）。
##
## 为什么单独做这条通道（对比旧实现）：
##   · 旧实现每次动作 submit_action 都新建一个 HTTPS 连接 + TLS 握手，跨境一次往返 700ms+；
##   · 服务端用「客户端毫秒时间戳当 seq」过滤 after，两端时钟有偏差时会永久漏掉对方动作；
##   · 倒计时完全按本机 delta 自减，只在己方回合显示，超时交回合由本端说了算。
##
## 现在：一条持久 WebSocket（纯 RFC 6455，Godot 4 全平台含 Web/Android/iOS 原生支持），
##   · 动作走服务端分配的全局单调 seq，收到即推；
##   · 匹配由服务端 pairOnlineMatch 原子配对后主动 push `match.found`，两端秒进；
##   · 用 ping/pong 往返估计时钟偏移 offsetMs，`server_now_ms()` 对齐服务器时钟，
##     配合服务端下发的 turn.deadline 驱动倒计时，超时由服务端裁决广播。
extends Node

signal connected_changed(is_connected: bool)
signal action_received(match_id: String, seq: int, od_id: String, action: Dictionary, turn: Dictionary, by_server: bool, caid: String)
signal match_found(data: Dictionary)
signal room_state_received(match_id: String, state: Dictionary)
signal turn_changed(match_id: String, turn: Dictionary)
signal presence_changed(match_id: String, online_ids: Array)

const PING_INTERVAL := 1.5
const MIN_RECONNECT := 0.8
const MAX_RECONNECT := 6.0
## 跨境链路下 WSS 握手若超过 10s 仍未完成，主动断开重连，避免卡在 STATE_CONNECTING 干等系统 TCP 超时。
const CONNECT_TIMEOUT := 10.0

var _ws: WebSocketPeer = null
var _is_open: bool = false
var _connecting: bool = false
var _connect_elapsed: float = 0.0
var _auto_reconnect: bool = false
var _reconnect_left: float = 0.0
var _reconnect_backoff: float = MIN_RECONNECT
var _ping_acc: float = 0.0

## 想保持加入的房间（用于断线重连后自动重进 + sync 补发漏掉的动作）
var _desired_rooms: Dictionary = {}
## matchId -> 已收到的最大服务端 seq
var _last_seq: Dictionary = {}
## 每房间已投递过的服务端 seq 集合（有界）：防止重连时先收到高 seq 实时帧、再收到 sync 补发时把低 seq 误当重复丢弃
var _seen_sets: Dictionary = {}
var _seen_order: Dictionary = {}

## 匹配状态（断线重连自动重排）
var _searching: bool = false
var _queue_hero: String = ""
var _queue_rating: float = 1000.0

var _clock_offset_ms: float = 0.0
var _clock_synced: bool = false
var _best_rtt_ms: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func is_open() -> bool:
	return _is_open and _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN


func clock_ready() -> bool:
	return is_open() and _clock_synced


func ws_url_from_http(http_base: String) -> String:
	var b := http_base.trim_suffix("/")
	if b.begins_with("https://"):
		b = "wss://" + b.substr(8)
	elif b.begins_with("http://"):
		b = "ws://" + b.substr(7)
	return b + "/ws/game"


func ensure_connected() -> void:
	_auto_reconnect = true
	if not is_open() and not _connecting:
		_start_connect()


func disconnect_now() -> void:
	_auto_reconnect = false
	_searching = false
	_desired_rooms.clear()
	_close_socket()


func _start_connect() -> void:
	_close_socket()
	if Api.token == "":
		return
	var url := ws_url_from_http(Api.base_url) + "?token=" + Api.token.uri_encode()
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1 << 20
	_ws.outbound_buffer_size = 1 << 20
	var err := _ws.connect_to_url(url)
	if err != OK:
		push_warning("[Rt] connect_to_url failed: %d" % err)
		_ws = null
		_connecting = false
		_schedule_reconnect()
		return
	_connecting = true
	_connect_elapsed = 0.0


func _close_socket() -> void:
	var was_open := _is_open
	if _ws != null:
		if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_ws.close()
		_ws = null
	_is_open = false
	_connecting = false
	_connect_elapsed = 0.0
	_clock_synced = false
	if was_open:
		connected_changed.emit(false)


func _schedule_reconnect() -> void:
	if not _auto_reconnect:
		return
	_reconnect_left = _reconnect_backoff
	_reconnect_backoff = minf(MAX_RECONNECT, _reconnect_backoff * 1.8)


func _process(delta: float) -> void:
	if _ws == null:
		if _auto_reconnect:
			_reconnect_left -= delta
			if _reconnect_left <= 0.0 and not _connecting:
				_start_connect()
		return

	_ws.poll()
	var st := _ws.get_ready_state()
	if st == WebSocketPeer.STATE_OPEN:
		if not _is_open:
			_on_socket_open()
		_read_packets()
		_ping_acc += delta
		if _ping_acc >= PING_INTERVAL:
			_ping_acc = 0.0
			_send({"t": "ping", "c": int(Time.get_unix_time_from_system() * 1000.0), "m": Time.get_ticks_msec()})
	elif st == WebSocketPeer.STATE_CLOSED or st == WebSocketPeer.STATE_CLOSING:
		if _is_open or _connecting:
			if _is_open:
				print("[Rt] WebSocket closed by peer, will reconnect")
			_close_socket()
			if _auto_reconnect:
				_schedule_reconnect()
	elif st == WebSocketPeer.STATE_CONNECTING and _connecting:
		_connect_elapsed += delta
		if _connect_elapsed >= CONNECT_TIMEOUT:
			print("[Rt] WebSocket handshake timeout (>%.0fs), retrying" % CONNECT_TIMEOUT)
			_close_socket()
			_reconnect_backoff = MIN_RECONNECT
			_reconnect_left = 0.5


func _on_socket_open() -> void:
	_is_open = true
	_connecting = false
	_reconnect_backoff = MIN_RECONNECT
	_ping_acc = PING_INTERVAL   # 立刻发第一枚 ping 对齐时钟
	print("[Rt] WebSocket connected: %s" % Api.base_url)
	connected_changed.emit(true)
	# 先补 auth（URL 已带 token，双保险，覆盖重连后身份）
	_send({"t": "auth", "token": Api.token})
	# 恢复房间订阅并补发漏掉的动作
	for mid in _desired_rooms.keys():
		_send({"t": "room.join", "matchId": str(mid)})
		_send({"t": "sync", "matchId": str(mid), "after": int(_last_seq.get(mid, 0))})
	# 若重连前还在匹配队列，重新入队
	if _searching:
		_send({"t": "queue.join", "heroId": _queue_hero, "rating": _queue_rating})


func _read_packets() -> void:
	while _ws != null and _ws.get_available_packet_count() > 0:
		var raw := _ws.get_packet().get_string_from_utf8()
		var parsed = JSON.parse_string(raw)
		if parsed is Dictionary:
			_handle_message(parsed)


func _send(d: Dictionary) -> bool:
	if not is_open():
		return false
	return _ws.send_text(JSON.stringify(d)) == OK


func _handle_message(m: Dictionary) -> void:
	match str(m.get("t", "")):
		"pong":
			var now_ticks := Time.get_ticks_msec()
			var sent_ticks := int(m.get("m", now_ticks))
			var rtt := maxi(0, now_ticks - sent_ticks)
			_best_rtt_ms = rtt if _best_rtt_ms == 0 else mini(_best_rtt_ms, rtt)
			# 只采信接近最佳 RTT 的包来修正时钟，避免偶发大抖动把偏移带偏
			if rtt <= maxi(60, int(_best_rtt_ms * 2.5)):
				var server_now := float(m.get("now", 0))
				var local_now := Time.get_unix_time_from_system() * 1000.0
				var offset := server_now + float(rtt) * 0.5 - local_now
				if not _clock_synced or absf(offset - _clock_offset_ms) > 5000.0:
					_clock_offset_ms = offset
				else:
					_clock_offset_ms = lerpf(_clock_offset_ms, offset, 0.3)
				if not _clock_synced:
					print("[Rt] clock_synced rtt=%dms best_rtt=%dms offset=%dms" % [rtt, _best_rtt_ms, int(_clock_offset_ms)])
				_clock_synced = true
		"match.found":
			var mid := str(m.get("matchId", m.get("roomId", "")))
			print("[Rt] match.found mid=%s players=%s isHost=%s" % [mid, str(m.get("players", [])), str(m.get("isHost", false))])
			if mid != "":
				_desired_rooms[mid] = true
			_searching = false
			match_found.emit(m)
		"room.state":
			var mid := str(m.get("matchId", ""))
			if m.get("turn") is Dictionary and not (m.get("turn") as Dictionary).is_empty():
				turn_changed.emit(mid, m["turn"])
			room_state_received.emit(mid, m)
		"action":
			_emit_action(m)
		"sync":
			var mid := str(m.get("matchId", ""))
			if m.get("turn") is Dictionary and not (m.get("turn") as Dictionary).is_empty():
				turn_changed.emit(mid, m["turn"])
			var msgs = m.get("messages", [])
			if msgs is Array:
				# 与服务端 seq 对齐排序后逐个重放，客户端内部去重（<= _last_seq 忽略）
				var sorted_msgs: Array = msgs.duplicate()
				sorted_msgs.sort_custom(func(a, b): return int(a.get("seq", 0)) < int(b.get("seq", 0)))
				for item in sorted_msgs:
					if item is Dictionary:
						_emit_action(item)
		"turn":
			var mid := str(m.get("matchId", ""))
			if m.get("turn") is Dictionary:
				turn_changed.emit(mid, m["turn"])
		"presence":
			presence_changed.emit(str(m.get("matchId", "")), m.get("online", []))


func _mark_seq_seen(mid: String, seq: int) -> bool:
	# 返回 true 表示这是首次见到的 seq；同时维护有界去重集合（保留最近 1024 条足够覆盖整局）
	if not _seen_sets.has(mid):
		_seen_sets[mid] = {}
		_seen_order[mid] = []
	var set_d: Dictionary = _seen_sets[mid]
	if set_d.has(seq):
		return false
	set_d[seq] = true
	var ord_a: Array = _seen_order[mid]
	ord_a.append(seq)
	if ord_a.size() > 1024:
		var old := int(ord_a.pop_front())
		set_d.erase(old)
	return true


func _emit_action(m: Dictionary) -> void:
	var mid := str(m.get("matchId", ""))
	var seq := int(m.get("seq", 0))
	if seq > 0 and not _mark_seq_seen(mid, seq):
		return
	if seq > int(_last_seq.get(mid, 0)):
		_last_seq[mid] = seq
	var turn_dict: Dictionary = m.get("turn") if m.get("turn") is Dictionary else {}
	if not turn_dict.is_empty():
		turn_changed.emit(mid, turn_dict)
	var act: Dictionary = m.get("action") if m.get("action") is Dictionary else {}
	# 公网延迟观测：时钟已对齐时给出「服务端生成广播 → 本端收到」的单程耗时估计，同时附 WS ping RTT
	var srv_ts := float(m.get("serverTs", 0))
	var lag_ms := int(server_now_ms() - srv_ts) if (_clock_synced and srv_ts > 0) else -1
	print("[Rt] action seq=%d type=%s turn=%s lag=%dms rtt=%dms" % [seq, str(act.get("type", "")), str(turn_dict.get("turnIndex", "")), lag_ms, _best_rtt_ms])
	action_received.emit(mid, seq, str(m.get("odID", "")), act, turn_dict, bool(m.get("byServer", false)), str(m.get("caid", "")))


## ── 对外业务接口 ──────────────────────────────────────────

func queue_join(hero_id: String, rating: float) -> void:
	_searching = true
	_queue_hero = hero_id
	_queue_rating = rating
	print("[Rt] queue_join hero=%s ws_open=%s" % [hero_id, str(is_open())])
	ensure_connected()
	if is_open():
		_send({"t": "queue.join", "heroId": hero_id, "rating": rating})


func queue_leave() -> void:
	_searching = false
	if is_open():
		_send({"t": "queue.leave"})


func join_room(match_id: String) -> void:
	if match_id == "":
		return
	_desired_rooms[match_id] = true
	ensure_connected()
	if is_open():
		_send({"t": "room.join", "matchId": match_id})


func leave_room(match_id: String) -> void:
	_desired_rooms.erase(match_id)
	_last_seq.erase(match_id)
	_seen_sets.erase(match_id)
	_seen_order.erase(match_id)
	if is_open():
		_send({"t": "room.leave", "matchId": match_id})


## 通过持久 WS 发送动作；返回 true 表示已交给当前打开的 socket，false 表示调用方需走 HTTP 兜底。
func send_action(match_id: String, action: Dictionary, client_action_id: String) -> bool:
	if match_id == "" or not is_open():
		return false
	return _send({"t": "action", "matchId": match_id, "action": action, "caid": client_action_id})


func server_now_ms() -> float:
	return Time.get_unix_time_from_system() * 1000.0 + _clock_offset_ms


## 供对局内刷新重连补偿用的当前 seq 水位
func last_seq(match_id: String) -> int:
	return int(_last_seq.get(match_id, 0))


func note_seq(match_id: String, seq: int) -> void:
	if seq > 0:
		_mark_seq_seen(match_id, seq)
	if seq > int(_last_seq.get(match_id, 0)):
		_last_seq[match_id] = seq
