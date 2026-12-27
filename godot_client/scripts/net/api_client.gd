## 正式后台客户端（Autoload: Api）。
##
## 对着 `server/routes/api/[...].ts` 的路由逐条实现，基址与 Flutter 版
## `lib/core/api_config.dart` 保持一致（生产 Railway）。可用环境变量
## `ZG_API_BASE` 覆盖成预发/本地，方便对拍。
##
## 设计取舍：
##   · 只用 HTTPRequest，不引第三方库，Web/iOS/Android 三端都能跑；
##   · 所有请求串行排队 —— 服务端没有批量接口，并发只会让弱网更乱；
##   · 任何失败都返回 {ok:false}，调用方按「离线」处理，绝不因为后台挂了把
##     玩家挡在门外（Flutter 版也是这个策略：匹配失败就静默打 AI）。
extends Node

signal online_changed(is_online: bool)
signal leaderboard_loaded(rows: Array)
signal announcements_loaded(items: Array)
signal account_changed(player_id: String, player_name: String)
signal balance_changed(gold: int, gems: int)

const PRODUCTION := "https://app-server-production-39d1.up.railway.app"
const ACCOUNT_PATH := "user://account.json"
const DEFAULT_TIMEOUT := 12.0

## 当前基址：默认生产，可用 `ZG_API_BASE` 覆盖（部署预发/本地对拍用）
var base_url: String = PRODUCTION
var token: String = ""
var player_id: String = ""
var player_name: String = ""
## 注册账号的邮箱；游客与匿名设备登录为空。支付前用它判断能否走 Xsolla 通道
var email: String = ""
var device_id: String = ""
## 最近一次健康检查结果；false 时所有网络入口都应快速失败
var online: bool = false
## 最近一次错误（给界面展示用，不做重试风暴）
var last_error: String = ""
## 最近一次往返耗时（毫秒），设置页用来显示链路状况
var ping_ms: int = 0

var _req: HTTPRequest = null
var _queue: Array = []
var _busy: bool = false
var _busy_since: int = 0
## 最近一次 save_version() 读到的服务端版本（unix 秒）；0 = 尚未对齐。
## save_upload 用它做 baseVersion 乐观锁（RK-02 / S-04 / F14）。
var _last_base_version: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var env := OS.get_environment("ZG_API_BASE")
	# RK-16：正式构建不允许用环境变量改 API 基址（桌面端可被环境注入）。
	# 只有 debug 构建（编辑器/开发跑）保留对拍能力。
	if env != "" and OS.is_debug_build():
		base_url = env.trim_suffix("/")
	elif env != "":
		push_warning("ZG_API_BASE 在正式构建中被忽略（RK-16）")
	device_id = _load_or_make_device_id()
	_load_account()
	# 真机对拍专用（仅 debug 包）：user://api_base_override.txt 可指向局域网本地服务端，
	# 用 adb run-as 写入，正式 release 包一律忽略，不会污染线上玩家。
	if OS.is_debug_build() and FileAccess.file_exists("user://api_base_override.txt"):
		var ov := FileAccess.get_file_as_string("user://api_base_override.txt").strip_edges()
		if ov.begins_with("http://") or ov.begins_with("https://"):
			base_url = ov.trim_suffix("/")


# ── 账号 ───────────────────────────────────────────────────

## 设备登录（幂等，iOS 匿名购买也走这个），失败回落游客登录
func ensure_account() -> bool:
	if token != "" and player_id != "":
		return true
	var res := await post("/api/auth/device", {"deviceId": device_id})
	if not _ok(res) or not res["data"].has("token"):
		var fallback_name := player_name if player_name != "" else "玩家%d" % (int(Time.get_unix_time_from_system()) % 10000)
		res = await post("/api/auth/guest", {"name": fallback_name})
	if not _ok(res) or not res["data"].has("token"):
		return false
	var data: Dictionary = res["data"]
	token = str(data.get("token", ""))
	var player: Dictionary = data.get("player", {})
	player_id = str(player.get("id", ""))
	var name := str(player.get("name", ""))
	if name != "":
		player_name = name
	_save_account()
	account_changed.emit(player_id, player_name)
	return token != ""


## 可用于支付的账号：已登录且带邮箱（游客与匿名设备账号不放行 Xsolla）
func has_paid_account() -> bool:
	return has_account() and email != ""


func has_account() -> bool:
	return token != "" and player_id != ""


# ── 邮箱账号 ───────────────────────────────────────────────

## 注册：成功直接带上 token，与 Flutter 版登录态一致
func register(email: String, password: String, name: String = "") -> Dictionary:
	var body := {"email": email, "password": password}
	if name != "":
		body["name"] = name
	var res := await post("/api/auth/register", body)
	var out := await _accept_session(res)
	if bool(out.get("ok", false)) and self.email == "":
		# 服务端不一定回显邮箱，注册参数就是权威来源（self. 避开形参遮蔽）
		self.email = email
		_save_account()
	return out


func login(email: String, password: String) -> Dictionary:
	var res := await post("/api/auth/login", {"email": email, "password": password})
	return _accept_session(res)


## 退出：只清本地凭据，云端数据保留（下次用邮箱登录还能回来）
## Xsolla 平台登录：客户端拿到 access token 后交给服务端验证并合并账号
## （源端 AuthService.xsollaLogin，POST /api/auth/xsolla {token}）
func xsolla_login(access_token: String) -> Dictionary:
	if access_token == "":
		return {"ok": false, "error": "no_token"}
	var res := await post("/api/auth/xsolla", {"token": access_token})
	var out := await _accept_session(res)
	if bool(out.get("ok", false)):
		_save_account()
	return out


## Xsolla 静默无感登录（源端 AuthProvider.loadSession → trySilentXsollaLogin → xsolla_silent_web.dart）
## 浏览器已有 login.xsolla.com 会话时 GET /api/jwt/sso 直接返回 JWT，用户无需点按钮。
## 必须走 JS fetch(withCredentials)：Godot HTTPRequest 在 Web 上跨域不带 cookie。
func try_silent_xsolla() -> bool:
	if has_account():
		return false
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return false
	var pid: String = str(AppConfig.xsolla_project_id)
	if pid == "":
		return false
	var origin := web_origin()
	var url := "%s/api/jwt/sso?projectId=%s" % [AppConfig.xsolla_login_base(), pid.uri_encode()]
	if origin != "":
		url += "&login_url=%s" % (origin + "/auth/xsolla").uri_encode()
	var js := Engine.get_singleton("JavaScriptBridge")
	js.call("eval",
			"window.__zgSso={done:false,token:''};"
			+ "fetch('%s',{credentials:'include',headers:{'Accept':'application/json'}})" % url
			+ ".then(function(r){return r.ok?r.json():null})"
			+ ".then(function(b){var t=b&&(b.token||(b.data&&b.data.token));"
			+ "window.__zgSso={done:true,token:t||''}})"
			+ ".catch(function(){window.__zgSso={done:true,token:''}});")
	for _i in 24:
		await get_tree().create_timer(0.15).timeout
		var raw: Variant = js.call("eval",
				"JSON.stringify(window.__zgSso||{done:true,token:''})")
		var parsed: Variant = JSON.parse_string(str(raw))
		if parsed is Dictionary and bool((parsed as Dictionary).get("done", true)):
			var tok := str((parsed as Dictionary).get("token", ""))
			if tok == "":
				return false
			var res: Dictionary = await xsolla_login(tok)
			return bool(res.get("ok", false))
	return false


## 读 Web 页面 URL 上的查询参数（Xsolla 授权后会 redirect 回 /?token=...）。
## 非 Web 平台或取不到时返回空串，不抛错。
func web_query_param(name: String) -> String:
	if not OS.has_feature("web"):
		return ""
	if not Engine.has_singleton("JavaScriptBridge"):
		return ""
	var js := Engine.get_singleton("JavaScriptBridge")
	if js == null:
		return ""
	var raw: Variant = js.call("eval",
			"new URLSearchParams(window.location.search).get('%s') || ''" % name)
	return str(raw) if raw != null else ""


## 当前页面的 origin（Web），用作 Xsolla 授权后的 redirect 目标
func web_origin() -> String:
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return ""
	var js := Engine.get_singleton("JavaScriptBridge")
	var raw: Variant = js.call("eval", "window.location.origin")
	return str(raw) if raw != null else ""


## 当前页面地址（去掉 query/hash）：Xsolla 授权完要回到「同一目录」，否则挂在
## /godot/ 子目录时会被送回站根的 Flutter 版，token 就丢了。
func web_page_url() -> String:
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return ""
	var js := Engine.get_singleton("JavaScriptBridge")
	var raw: Variant = js.call("eval", "window.location.origin + window.location.pathname")
	return str(raw) if raw != null else ""


## Web 平台上整页跳转（Xsolla Login widget 授权完要 redirect 回来）
## 打开 Xsolla 支付页。
##
## Web 上必须开新窗口，不能再整页跳走：跳走等于把游戏进程重启一遍，
## 牌桌状态、当前页面、未提交的操作全没了。玩家付完钱回到的是一个刚启动的
## 游戏首页，看着就像「支付把我游戏刷没了」。之前那套「重载后靠存档兜底
## 跳回商店」只是把症状盖住，根子还是不该离开当前页。
##
## 做法：点击的同一个调用栈里立刻 window.open 出一个空白窗口占住位置
## （浏览器只在用户手势的同步栈里允许弹窗，晚一步就会被拦），
## 拿到句柄后把 Xsolla 地址写进去。这样支付页是独立窗口，游戏原地不动。
##
## 弹窗被拦时退回同页跳转——功能不能因为拦截就断掉，
## 那种情况下仍靠启动时的 status 参数恢复。
func web_redirect(url: String) -> void:
	var rnode := get_tree().root.get_node_or_null("Router") if is_inside_tree() else null
	if rnode != null and bool(rnode.get("test_intercept")):
		rnode.call("open_external", url)
		return
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		OS.shell_open(url)
		return
	var js := Engine.get_singleton("JavaScriptBridge")
	var safe := url.replace("'", "%27")
	var script := """
		(function(){
			var w = window.open('about:blank', 'xsolla_pay');
			if (!w) { window.location.href = '%s'; return; }
			try { w.location.href = '%s'; } catch (e) { window.location.href = '%s'; }
			try { w.focus(); } catch (e) {}
			var timer = setInterval(function(){
				if (w.closed) { clearInterval(timer); window.mfPayReturn && window.mfPayReturn(); }
			}, 800);
		})();
	""" % [safe, safe, safe]
	js.call("eval", script)


func logout() -> void:
	token = ""
	player_id = ""
	player_name = ""
	email = ""
	_save_account()
	# 登录态清了还不够：本地存档里还留着上一个人的金币、钻石、卡组和流水。
	# 不清的话，退出后再进商店 / 交易记录，界面照样显示上一个人的余额。
	Meta.reset_local()
	account_changed.emit("", "")


func delete_account() -> bool:
	if not has_account():
		return false
	var res := await request("POST", "/api/auth/delete", {}, true)
	if _ok(res) and bool(res["data"].get("success", false)):
		logout()
		return true
	return false


func _accept_session(res: Dictionary) -> Dictionary:
	if not _ok(res) or not res["data"] is Dictionary:
		return {"ok": false, "error": last_error if last_error != "" else "network"}
	var data: Dictionary = res["data"]
	if data.has("error"):
		return {"ok": false, "error": str(data["error"])}
	var tok := str(data.get("token", ""))
	if tok == "":
		return {"ok": false, "error": "no_token"}
	token = tok
	var player: Dictionary = data.get("player", {})
	player_id = str(player.get("id", player_id))
	if str(player.get("name", "")) != "":
		player_name = str(player["name"])
	if str(player.get("email", "")) != "":
		email = str(player["email"])
	_save_account()
	account_changed.emit(player_id, player_name)
	return {"ok": true, "data": data}


## 玩家档案（服务端权威 elo / wins / losses / rank）
func profile(id: String = "") -> Dictionary:
	var target := id if id != "" else player_id
	if target == "":
		return {}
	var res := await fetch("/api/player/%s" % target.uri_encode())
	return res["data"] if _ok(res) and res["data"] is Dictionary else {}


# ── 排行榜 ─────────────────────────────────────────────────

func leaderboard(limit: int = 100) -> Array:
	var res := await fetch("/api/leaderboard?limit=%d" % limit)
	var rows: Array = res["data"] if _ok(res) and res["data"] is Array else []
	if not rows.is_empty():
		leaderboard_loaded.emit(rows)
	return rows


## 周期榜单（`/api/rankings`）：metric=wins|gold，period=day|week|month。
## 返回 {metric, period, board:{list:[{rank,odID,name,avatar,score,isMe}], myRank, myScore}}，
## 与 Flutter 端 `BalanceService.fetchRankings` 消费的同一份结构。
func rankings(metric: String = "wins", period: String = "week") -> Dictionary:
	var query := "metric=%s&period=%s" % [metric.uri_encode(), period.uri_encode()]
	if player_id != "":
		query += "&odID=%s" % player_id.uri_encode()
	var res := await fetch("/api/rankings?%s" % query)
	if not _ok(res) or not (res["data"] is Dictionary):
		return {}
	return res["data"]


## 自己当前的名次（服务端算「比我 elo 高的人数 + 1」）
func my_rank() -> int:
	if player_id == "":
		return 0
	var res := await fetch("/api/rank/%s" % player_id.uri_encode())
	if not _ok(res) or not res["data"] is Dictionary:
		return 0
	return int(res["data"].get("rank", 0))


## 上报一局结果；服务端负责算 ELO 与段位，返回更新后的档案。
##
## 身份只认 Authorization: Bearer —— 服务端不再接受 body 里的 odID
## （那等于允许任何人改任何人的战绩）。所以这里必须 auth=true，
## 并且 body 里也不再带 player_id。
func report_match(won: bool, opponent_rating: int = 0) -> Dictionary:
	if player_id == "":
		return {}
	var body := {"won": won}
	if opponent_rating > 0:
		body["opponentRating"] = opponent_rating
	var res := await post("/api/player/update-stats", body, true)
	return res["data"] if _ok(res) and res["data"] is Dictionary else {}


# ── 匹配与对局中继 ─────────────────────────────────────────

func match_join(hero_id: String, rating: int) -> bool:
	if player_id == "":
		return false
	var res := await post("/api/match/join", {
		"odID": player_id, "odName": player_name,
		"odHeroId": hero_id, "rating": rating,
	})
	return _ok(res) and (str(res["data"].get("status", "")) == "queued" or bool(res["data"].get("success", false)))


func match_check(hero_id: String, rating: int) -> Dictionary:
	if player_id == "":
		return {"matched": false}
	var res := await post("/api/match/check", {
		"odID": player_id, "odHeroId": hero_id, "rating": rating,
	})
	if not _ok(res) or not res["data"] is Dictionary:
		return {"matched": false}
	return res["data"]


## 上报一局对战事实到服务端 matches 表。
## 必须带 token —— 身份只认服务端签发的玩家，不信 body 里的 odID。
## 金币走 syncBalance、胜负走 report_match，这里只记「打了什么」，
## 三条路径各管各的，不重复记账。
func record_match(data: Dictionary) -> Dictionary:
	if player_id == "":
		return {}
	var res := await post("/api/match/record", data, true)
	return res["data"] if _ok(res) and res["data"] is Dictionary else {}

## 最近对局（换设备后从服务端恢复历史）
func match_list(limit: int = 20) -> Array:
	if player_id == "":
		return []
	var res := await request("GET", "/api/match/list", null, true)
	if not _ok(res) or not res["data"] is Dictionary:
		return []
	var rows = res["data"].get("matches", [])
	return rows if rows is Array else []

func match_leave() -> void:
	if player_id == "":
		return
	await post("/api/match/leave", {"odID": player_id})


func submit_action(match_id: String, seq: int, action: Dictionary) -> bool:
	if match_id == "":
		return false
	var res := await post("/api/game/submit-action", {
		"matchId": match_id, "odID": player_id, "seq": seq, "action": action,
	}, true)
	return _ok(res) and not res["data"].has("error")


var last_poll_turn: Dictionary = {}
var last_poll_server_now: int = 0


func poll_actions(match_id: String, after: int, wait_ms: int = 0) -> Array:
	if match_id == "":
		return []
	var body := {"matchId": match_id, "after": after}
	var res: Dictionary
	if wait_ms > 0:
		# 长轮询：走独立 HTTPRequest（不占 Api._busy 串行队列），否则挂起的 poll 会卡住本地 submit_action。
		body["wait"] = wait_ms
		var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
		res = await _perform("POST", base_url + "/api/game/poll-actions", headers, JSON.stringify(body), float(wait_ms) / 1000.0 + 6.0)
	else:
		res = await post("/api/game/poll-actions", body)
	if not _ok(res) or not res["data"] is Dictionary:
		return []
	var d: Dictionary = res["data"]
	last_poll_turn = d.get("turn", {}) if d.get("turn") is Dictionary else {}
	last_poll_server_now = int(d.get("serverNow", 0))
	var actions = d.get("actions", [])
	return actions if actions is Array else []


# ── 云存档 / 余额 / 流水 ───────────────────────────────────

func save_upload(save: Dictionary) -> bool:
	if not has_account():
		return false
	# RK-02 / S-04 / F14：上传带 baseVersion（乐观锁）。服务端据此拒绝
	# 「拿旧版本整包覆盖新版本」的并发写；409 时调用方应先拉云端合并再重传。
	var body := {"odID": player_id, "save": save}
	if _last_base_version > 0:
		body["baseVersion"] = _last_base_version
	var res := await request("PUT", "/api/save", body, true)
	if int(res.get("code", 0)) == 409:
		last_error = "save_conflict"
	return _ok(res)


func save_download() -> Dictionary:
	if not has_account():
		return {}
	var res := await fetch("/api/save", true)
	if not _ok(res):
		return {}
	var data = res["data"]
	if data is Dictionary:
		var inner = data.get("save", null)
		return inner if inner is Dictionary else data
	return {}


func save_version() -> int:
	if not has_account():
		return -1
	var res := await fetch("/api/save/version", true)
	if not _ok(res) or not res["data"] is Dictionary:
		return -1
	# 服务端返回的是 { success, updatedAt: ISO字符串 }，不是 version 数字。
	# 以前读 "version" 恒得 -1，等于没有版本号（服务端也没有这个字段）。
	var iso := str(res["data"].get("updatedAt", ""))
	if iso == "":
		return 0
	var ver := int(Time.get_unix_time_from_datetime_string(iso.replace("Z", "")))
	_last_base_version = ver
	return ver


## 扣费要真的写到服务端。
##
## 之前所有消费（商店、抽卡、升级、通行证）都只在本地 add_gold(-n)，
## 服务端完全不知道 —— 数据库里的余额永远不减少，等于可以无限花，
## 换个设备重装就又是满的。服务端本来就有 spend-gems / spend-gold 接口
## （带余额校验、乐观锁、流水），只是一直没被调用。
##
## 返回 {ok, gems/gold} 或 {ok:false, reason}。reason 为 insufficient 时要
## 回滚本地扣减 —— 服务端说不够，就是不够，不能只信本地。
func spend_gems(amount: int, detail: String = "") -> Dictionary:
	return await _spend("spend-gems", "gems", amount, detail)

func spend_gold(amount: int, detail: String = "") -> Dictionary:
	return await _spend("spend-gold", "gold", amount, detail)

## 分解卡牌：服务端校验「确实拥有」后扣卡 + 发钻发金 + 记流水。
## 不接这个接口的话，本地 +5 钻是凭空造的 —— syncBalance 明确拒绝客户端
## 上报的钻石，所以本地和服务端会永久分叉，换设备分解出来的钻就没了。
func disenchant_card(base_id: String, gems: int, gold: int, reward_id: String = "") -> Dictionary:
	if player_id == "":
		return {}
	var body := {"baseId": base_id, "gems": gems, "gold": gold}
	if reward_id != "":
		body["rewardId"] = reward_id
	var res := await post("/api/card/disenchant", body, true)
	return res["data"] if _ok(res) and res["data"] is Dictionary else {}

## 服务端直接发金币（原子加钱 + 记流水）。
## 用于「看广告拿金币」这类奖励：以前只在本地 add_gold，服务端账上根本没有这笔钱。
## 返回 {success, gold} 或 {error}。
func add_gold(amount: int, detail: String = "") -> Dictionary:
	if player_id == "":
		return {}
	var res := await post("/api/balance/add-gold", {"odID": player_id, "amount": amount, "detail": detail}, true)
	return res["data"] if _ok(res) and res["data"] is Dictionary else {}

## 余额对账：【已禁用，RK-01 / 终裁 F2】。
##
## 旧实现把本地余额报给服务端、服务端补正差——那等于「本地造值→服务端入账」
## 的无限铸币通道（改内存/改档就能刷钻）。资金入账唯一合法通道是服务端自己的
## 接口（add-gold / verify-iap / payment webhook / 服务端结算），客户端一律
## 不再上报余额。保留函数体是为了让残留调用点编译通过并在日志里留痕。
func sync_balance(gems: int, gold: int) -> Dictionary:
	push_warning("sync_balance 已禁用（RK-01/F2）：客户端禁止上报余额入账")
	return {"ok": false, "refused": true}

## 扣费公共实现。currency 是返回体里回传余额的字段名（gems / gold）。
func _spend(kind: String, currency: String, amount: int, detail: String) -> Dictionary:
	if player_id == "" or amount <= 0:
		return {"ok": false, "reason": "no_account"}
	var res := await request("POST", "/api/balance/%s" % kind,
			{"odID": player_id, "amount": amount, "detail": detail}, true)
	var data: Variant = res.get("data", null)
	if not data is Dictionary:
		return {"ok": false, "reason": "network"}
	var d: Dictionary = data
	if bool(d.get("success", false)):
		return {"ok": true, currency: int(d.get(currency, 0))}
	# 服务端说余额不够 —— 这是权威结论，本地必须回滚，不能只信本地数字
	if str(d.get("error", "")).contains("insufficient"):
		return {"ok": false, "reason": "insufficient", currency: int(d.get(currency, 0))}
	return {"ok": false, "reason": str(d.get("error", "failed"))}

func balance() -> Dictionary:
	if player_id == "":
		return {}
	var res := await fetch("/api/balance/get/%s" % player_id.uri_encode())
	if not _ok(res) or not res["data"] is Dictionary:
		return {}
	var data: Dictionary = res["data"]
	balance_changed.emit(int(data.get("gold", 0)), int(data.get("gems", 0)))
	return data


## 交易流水请求是否成功（HTTP 200）。
## 用来区分「服务端明确说没有流水」和「网络挂了拿不到」：
## 前者必须以服务端为准，不能拿本地存档旧记录顶上；后者才允许回退。
var transactions_ok := false


func transactions(days: int = 0) -> Array:
	transactions_ok = false
	if player_id == "":
		return []
	# 资金流水是隐私数据：服务端要求 Bearer token 且只能读自己的（线上实测补上的鉴权）
	var res := await fetch("/api/balance/transactions/%s?days=%d" % [player_id.uri_encode(), days], true)
	if not _ok(res):
		return []
	transactions_ok = true
	var rows = res["data"]
	if rows is Dictionary:
		rows = rows.get("transactions", [])
	return rows if rows is Array else []


func exchange(gems_cost: int, gold_reward: int, reward_id: String = "") -> Dictionary:
	var body := {"gemsCost": gems_cost, "goldReward": gold_reward}
	if reward_id != "":
		body["rewardId"] = reward_id
	var res := await post("/api/balance/exchange", body, true)
	return res["data"] if _ok(res) and res["data"] is Dictionary else {}


## 上传 Apple 收据做服务端校验并发钻石（源端 BalanceService.verifyIAPReceipt）。
## POST /api/balance/verify-iap  body {odID, receipt, productId, transactionId}
## 返回 {success, alreadyProcessed, gems, gained, error?}；服务端按 transactionId 幂等，
## 所以崩溃后重新投递的老交易不会重复到账。
func verify_iap(receipt: String, product_id: String, transaction_id: String = "") -> Dictionary:
	if not has_account():
		return {"success": false, "error": "need_account"}
	var body := {
		"odID": player_id,
		"receipt": receipt,
		"productId": product_id,
	}
	if transaction_id != "":
		body["transactionId"] = transaction_id
	var res := await post("/api/balance/verify-iap", body, true)
	if not _ok(res) or not res["data"] is Dictionary:
		return {"success": false, "error": "http_%d" % int(res.get("code", 0))}
	var data: Dictionary = res["data"]
	if not bool(data.get("success", false)):
		return {"success": false, "error": str(data.get("error", "verify_failed"))}
	return {
		"success": true,
		"alreadyProcessed": bool(data.get("alreadyProcessed", false)),
		"gems": int(data.get("gems", 0)),
		"gained": int(data.get("gained", 0)),
	}


## 解锁高级战令：服务端一个事务里扣钻 + 记流水 + 写 bpPremium
func unlock_premium(cost: int) -> Dictionary:
	if not has_account():
		return {}
	var res := await post("/api/shop/unlock-premium", {"cost": cost}, true)
	return res["data"] if _ok(res) and res["data"] is Dictionary else {}

func buy_asset(kind: String, asset_id: String, cost: int, currency: String = "gold") -> Dictionary:
	var path := "/api/shop/buy-hero" if kind == "hero" else ("/api/shop/buy-cardback" if kind == "cardback" else "/api/shop/buy-card")
	var res := await post(path, {"assetId": asset_id, "cost": cost, "currency": currency}, true)
	# 业务错误（HTTP 200 + data.error，如 "already owned" / "insufficient gems"）
	# 也要原样上交：_perform 会把带 error 的 data 标成 ok:false，
	# 直接丢弃 data 会让调用方把「已拥有」误判成「网络错误」。
	var data: Variant = res.get("data", null)
	return data if data is Dictionary else {}


## 创建 Xsolla 支付令牌，返回 {"url": "https://..."}。
## 与源端 POST /api/payment/create-token 一致：body {odID, sku}
func create_payment_token(sku: String, nonce: String = "") -> Dictionary:
	if not has_account():
		return {}
	# sandbox：Web 版默认要沙盒（不真扣钱），服务端按这个字段决定 paystation 域名，
	# 不传则回落到服务端的 XSOLLA_SANDBOX 环境变量（线上 Flutter 版不受影响）
	# F3：nonce 随 returnUrl 传给支付回跳页，回跳通知必须原样带回（防伪造）。
	var ret := payment_return_url()
	if nonce != "":
		ret += ("&" if ret.contains("?") else "?") + "nonce=" + nonce.uri_encode()
	var res := await post("/api/payment/create-token",
			{"odID": player_id, "sku": sku,
			 "returnUrl": ret}, true)
	# 保留服务端的 {error: ...}：以前 _ok() 为 false 就返回 {}，上层只能报笼统的「购买失败」，
	# 分不清「没绑邮箱」「登录失效」「网关不可用」。调用方必须检查 url 字段再用。
	return res["data"] if res["data"] is Dictionary else {}


## 查这次支付有没有入账。
##
## Web/Android 上点「购买」是同页跳去 Xsolla，付完再跳回来——页面整个重载，
## 内存里什么都不剩，之前那套「先记住余额、回来比差额」的做法必然拿不到钱：
## 重载后 before 变成付款后的余额，差额恒为 0，看起来就像没到账。
##
## 所以改成问服务端：after 是发起支付时记下的时间戳，服务端按它找
## 「在这之后入账的 Xsolla 交易」，有就是已到账，amount 是实际发放数。
func payment_recent(after: int) -> Dictionary:
	if not has_account():
		return {}
	var res := await fetch("/api/payment/recent/%s?after=%d" % [player_id, after], true)
	return res["data"] if _ok(res) and res["data"] is Dictionary else {}

## 付款跳回后按订单号问结果。比 payment_recent 准：那条只看「有没有新流水」，
## 这条直接回答这笔单子是 pending / paid / failed，玩家和客服都能对上号。
## 玩家自己的充值订单（全字段账本）。
## 与「流水」的区别：流水只记到账成功的钱；订单包含 pending / failed 的单，
## 付了钱没到账时恰恰要靠它定位卡在哪一步。
func my_orders(limit: int = 50) -> Array:
	if player_id == "":
		return []
	var res := await fetch("/api/payment/my-orders?limit=%d" % limit, true)
	var data: Dictionary = res["data"] if _ok(res) and res["data"] is Dictionary else {}
	var rows = data.get("orders", [])
	return rows if rows is Array else []

func payment_order_status(invoice_id: String, order_id: String = "") -> Dictionary:
	if not has_account():
		return {}
	var q := "invoice=%s" % invoice_id.uri_encode()
	if not order_id.is_empty():
		q += "&order=%s" % order_id.uri_encode()
	var res := await fetch("/api/payment/order-status?" + q, true)
	return res["data"] if _ok(res) and res["data"] is Dictionary else {}

## 付款完成后 Xsolla 把玩家送回哪个页面。
## Web 版动态取当前站点 + 所在路径：灰度跑在 /g/ 就回 /g/，根路径部署就回根路径，
## 不能写死域名，否则 /g/ 的玩家付完钱会被扔回 Flutter 版首页。
## 服务端只接受 wscard.games 白名单，非法值回落默认站点。
func payment_return_url() -> String:
	if OS.has_feature("web"):
		# 回跳地址不能是游戏页本身。
		#
		# Xsolla 付完款是把**支付窗口**跳到这个地址。如果它指向游戏页，
		# 那个窗口里就会再启动一份游戏——玩家看到的就是「付款完又load了一遍游戏」，
		# 比原版还差。所以回跳到站点的 /pay-return 轻页：
		# 它只做一件事——告诉主窗口「付完了」然后自己关掉。
		# 回跳页要落在本版本自己的目录下，且必须带真实文件名 index.html。
		#
		# 两个坑都踩过了：
		#   · 拼到当前路径 → /g/pay-return（无斜杠）在静态服务上是 404
		#   · 拼到站点根 → 根目录是 Flutter 老版本的 SPA，未知路径一律兜底成
		#     它的 index.html，拿到的根本不是我们的页面，而且不该去动老版本目录
		# 所以用 window.location.href 推导出本版本目录，再拼 pay-return/index.html。
		var base := str(JavaScriptBridge.eval(
				"window.location.origin + window.location.pathname.replace(/[^/]*$/, '')", true))
		if base.begins_with("http"):
			return base.trim_suffix("/") + "/pay-return/index.html"
	if OS.has_feature("android"):
		# Android 必须回到 App，不能回网页版：游客付费后浏览器跳去 wscard.games，
		# 人就被困在网页里了——App 里那个账号是设备会话，网页版根本没有他的登录态。
		# 用自定义 scheme 唤回 App，见 android/AndroidManifest.xml 的 intent-filter。
		return "zgcard://payment-return"
	return "https://wscard.games"

# ── 活动 ───────────────────────────────────────────────────

func checkin() -> Dictionary:
	if not has_account():
		return {"success": false}
	var res := await post("/api/checkin", {}, true)
	return res["data"] if _ok(res) and res["data"] is Dictionary else {"success": false}


## 联系客服：与源端 SupportService.submit 同一接口，
## body {message, contact, category, platform}，成功返回工单 id
## category 用于服务端分流：'payment' 走支付退款队列，'game' 走玩法队列
func support_ticket(message: String, contact: String = "",
		category: String = "") -> Dictionary:
	if not has_account():
		return {"ok": false, "reason": "login"}
	var body := {"message": message, "platform": _platform_name()}
	if contact != "":
		body["contact"] = contact
	if category != "":
		body["category"] = category
	var res := await post("/api/support/tickets", body, true)
	if not _ok(res):
		return {"ok": false, "reason": "network"}
	var data: Dictionary = res["data"] if res["data"] is Dictionary else {}
	return {"ok": true, "id": str(data.get("id", ""))}


func _platform_name() -> String:
	if OS.has_feature("web"):
		return "web"
	if OS.get_name() == "iOS":
		return "ios"
	if OS.get_name() == "Android":
		return "android"
	return "other"


## 英雄战绩（全服，按时间窗）：Flutter hero_stats_screen 调同一个接口。
func hero_stats(scope: String = "all") -> Dictionary:
	var res := await fetch("/api/hero-stats?scope=%s" % scope.uri_encode())
	return res["data"] if _ok(res) and res["data"] is Dictionary else {}


func announcements(lang: String = "zh") -> Array:
	var res := await fetch("/api/announcements?lang=%s" % lang.uri_encode())
	var items = res["data"] if _ok(res) else []
	if items is Array:
		announcements_loaded.emit(items)
		return items
	return []


## 最新版本信息：{version, minSupported, urls:{ios,android,web}}
## 由服务端发布侧维护（APP_VERSION / APP_MIN_VERSION 环境变量），客户端只做比较。
func version_info() -> Dictionary:
	var res := await fetch("/api/version")
	if not _ok(res) or not (res["data"] is Dictionary):
		return {}
	return res["data"]


func health() -> bool:
	var t0 := Time.get_ticks_msec()
	var res := await fetch("/api/health")
	if _ok(res):
		ping_ms = Time.get_ticks_msec() - t0
	var was := online
	online = _ok(res)
	if was != online:
		online_changed.emit(online)
	return online


# ── 传输层 ─────────────────────────────────────────────────

func fetch(path: String, auth: bool = false) -> Dictionary:
	return await request("GET", path, null, auth)


func post(path: String, body: Dictionary = {}, auth: bool = false) -> Dictionary:
	return await request("POST", path, body, auth)


## 统一入口：串行排队，返回 {ok, code, data}
func request(method: String, path: String, body = null, auth: bool = false, timeout: float = DEFAULT_TIMEOUT) -> Dictionary:
	# ST-06/C02：等待队列上限 30s。_perform 的槽位超时负责单请求卡死；
	# 这里防的是「_busy 被异常路径留在 true、后续请求无限排队」。
	var waited_ms := 0
	while _busy and waited_ms < 30000:
		await get_tree().create_timer(0.02).timeout
		waited_ms += 20
	if _busy:
		# 等待超时：认为上一个请求已经死了，强制复位再继续
		# （宁可并发一次也不能让全站请求永远排不上）。
		push_warning("请求队列等待超时，强制复位 _busy（ST-06）")
	_busy = true
	_busy_since = Time.get_ticks_msec()
	var url := base_url + path
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	if auth and token != "":
		headers.append("Authorization: Bearer %s" % token)
	# 每个请求都带设备号/版本/平台：服务端据此把流水记全，
	# 出问题时能直接定位「哪台设备、哪个版本」而不是靠猜。
	if device_id != "":
		headers.append("X-Device-Id: %s" % device_id)
	headers.append("X-Client-Version: %s" % str(ProjectSettings.get_setting("application/config/version", "")))
	headers.append("X-Client-Platform: %s" % _platform_tag())
	var payload := ""
	if body != null:
		payload = JSON.stringify(body)
	var result := await _perform(method, url, headers, payload, timeout)
	_busy = false
	if not _ok(result):
		last_error = str(result.get("error", "http_%d" % int(result.get("code", 0))))
	online = _ok(result)
	return result


func _perform(method: String, url: String, headers: PackedStringArray, payload: String, timeout: float) -> Dictionary:
	var req := HTTPRequest.new()
	req.timeout = timeout
	# Web 导出默认是单线程构建，Thread 不可用：开着 use_threads 请求会直接失败，
	# 表现就是「页面上一切数据都是空的」（排行榜/商店/公告全拉不到）。桌面端仍走线程以免卡帧。
	req.use_threads = not OS.has_feature("web")
	add_child(req)
	var verbs := {
		"GET": HTTPClient.METHOD_GET, "POST": HTTPClient.METHOD_POST,
		"PUT": HTTPClient.METHOD_PUT, "DELETE": HTTPClient.METHOD_DELETE,
	}
	var verb: int = verbs.get(method, HTTPClient.METHOD_GET)
	var err := req.request(url, headers, verb, payload)
	if err != OK:
		req.queue_free()
		return {"ok": false, "code": 0, "error": "request_failed_%d" % err, "data": {}}
	# 自己盯超时：只靠 req.timeout 时，一旦底层连接卡住不回调，_busy 会永远为 true，
	# 后面所有请求（排行榜/商店/公告）就都排在队里不动，看起来像「数据全空」。
	# 注意：GDScript 的 lambda 按值捕获局部变量，回调里不能用「给外层变量赋值」的办法回传，
	# 必须把结果写进数组/字典的槽位。
	var slot: Array = [null]
	req.request_completed.connect(func(outcome: int, code: int, hdrs: PackedStringArray, body: PackedByteArray) -> void:
		slot[0] = [outcome, code, hdrs, body])
	var started := Time.get_ticks_msec()
	while slot[0] == null and Time.get_ticks_msec() - started < int(timeout * 1000.0) + 1500:
		await get_tree().process_frame
	if slot[0] == null:
		req.cancel_request()
		req.queue_free()
		return {"ok": false, "code": 0, "error": "timeout", "data": {}}
	req.queue_free()
	var res: Array = slot[0]
	var outcome := int(res[0])
	var code := int(res[1])
	var raw: PackedByteArray = res[3]
	var text := raw.get_string_from_utf8()
	var data = {}
	if text.strip_edges() != "":
		var parsed = JSON.parse_string(text)
		data = parsed if parsed != null else {}
	var ok := outcome == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300
	# 2xx 但正文不是对象/数组（网关错误页、字面量 false、纯文本…）→ 按无效响应处理：
	# 以前 ok 仍是 true，调用方 res["data"].has(...) 会在 bool 上抛 SCRIPT ERROR。
	# 本服务所有合法响应只可能是 JSON Object 或 Array。
	if ok and text.strip_edges() != "" and not (data is Dictionary or data is Array):
		ok = false
	if ok and data is Dictionary and data.has("error"):
		ok = false
	# 兜底：网关/限流可能返回非对象 JSON（false / 字符串 / 数组），
	# 原来的 data.get 会在 bool 上直接抛 SCRIPT ERROR，把整条请求链打断。
	var err_text := "http_%d" % code
	if data is Dictionary:
		err_text = str(data.get("error", err_text))
	elif outcome != HTTPRequest.RESULT_SUCCESS:
		err_text = "outcome_%d" % outcome
	elif not ok:
		err_text = "invalid_response"
	return {"ok": ok, "code": code, "data": data, "error": "" if ok else err_text}


func _ok(res: Dictionary) -> bool:
	return bool(res.get("ok", false))


# ── 本地账号文件 ───────────────────────────────────────────

## 客户端平台标识，和服务端流水里的 platform 字段对应
func _platform_tag() -> String:
	if OS.has_feature("web"):
		return "godot_web"
	if OS.has_feature("android"):
		return "godot_android"
	if OS.has_feature("ios"):
		return "godot_ios"
	return "godot_desktop"


func _load_or_make_device_id() -> String:
	if FileAccess.file_exists(ACCOUNT_PATH):
		var raw := FileAccess.get_file_as_string(ACCOUNT_PATH)
		var parsed = JSON.parse_string(raw)
		if parsed is Dictionary and str(parsed.get("device_id", "")) != "":
			return str(parsed["device_id"])
	var uid := ""
	if OS.has_method("get_unique_id"):
		uid = OS.get_unique_id()
	if uid.length() < 8:
		uid = "%08x%08x" % [randi(), Time.get_unix_time_from_system()]
	return "zgd_" + uid.replace("-", "")


func _load_account() -> void:
	if not FileAccess.file_exists(ACCOUNT_PATH):
		return
	var raw := FileAccess.get_file_as_string(ACCOUNT_PATH)
	var parsed = JSON.parse_string(raw)
	if not parsed is Dictionary:
		return
	token = str(parsed.get("token", ""))
	player_id = str(parsed.get("player_id", ""))
	player_name = str(parsed.get("player_name", ""))
	email = str(parsed.get("email", ""))
	device_id = str(parsed.get("device_id", device_id))


func _save_account() -> void:
	var f := FileAccess.open(ACCOUNT_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"device_id": device_id, "token": token,
		"player_id": player_id, "player_name": player_name,
		"email": email,
	}, "  "))
	f.close()
