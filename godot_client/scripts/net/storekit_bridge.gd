## iOS 内购（StoreKit）桥 —— GDScript 这一侧。
##
## 原生侧是 `ios_native/StoreKitBridge.m`（App 启动时挂 SKPaymentQueue 观察者，
## 由 tools/patch_ios_project.py 注入 Xcode 工程），两边用 Documents/zg_sk/ 下的
## 两个 JSON 文件通话：
##   req.json  我们写：{"op":"buy","sku":...,"seq":N,"player":odID}
##   res.json  原生写：{"seq":N,"op":"buy","status":"purchased","productId":...,"transactionId":...,"receipt":"base64"}
##
## 为什么不是插件：Godot 4 的 iOS 插件必须是 GDExtension（要 godot-cpp 编译 xcframework），
## 这台机器拿不到 godot-cpp。文件 IPC 不需要引擎侧任何扩展点，且天然跨重启——
## 崩溃时没结掉的交易，下次启动原生侧会重新投递。
##
## 注意：这里只负责把收据取回来。发钻石一律由服务端 POST /api/balance/verify-iap
## 校验后入账（transactionId 幂等），客户端绝不自己加余额。
extends RefCounted

const DIR_NAME := "zg_sk"
const TIMEOUT_SEC := 180.0
const POLL_STEP := 0.25

static var _seq_counter := 0


## 桥是否可用：只有 iOS 有这套原生代码，其他平台直接 false
static func available() -> bool:
	if not OS.has_feature("ios"):
		return false
	# 目录能被原生侧创建才是真的可用；拿不到路径说明不在 iOS 沙盒里
	return _dir() != ""


## <容器>/Documents/zg_sk
## Godot iOS 的 user:// 落在 <容器>/Documents/（部分是 <容器>/Library/...），
## 两种都要认：截到容器根再拼 Documents，原生侧 NSDocumentDirectory 与这里同址。
static func container_root(user_dir: String) -> String:
	for marker: String in ["/Documents/", "/Library/"]:
		var idx := user_dir.find(marker)
		if idx >= 0:
			return user_dir.substr(0, idx)
	return ""


static func _dir() -> String:
	if not OS.has_feature("ios"):
		return ""
	var user_dir := ""
	if ProjectSettings.has_method("globalize_path"):
		user_dir = str(ProjectSettings.globalize_path("user://"))
	var root := container_root(user_dir)
	if root == "":
		return ""
	var dir := root + "/Documents/" + DIR_NAME
	if not DirAccess.dir_exists_absolute(dir):
		var err := DirAccess.make_dir_recursive_absolute(dir)
		if err != OK and not DirAccess.dir_exists_absolute(dir):
			return ""
	return dir


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed
	return {}


static func _write_json(path: String, data: Dictionary) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	return true


static func _next_seq() -> int:
	_seq_counter += 1
	return int(Time.get_unix_time_from_system()) % 100000 * 1000 + _seq_counter


## 发起一次购买。返回：
##   {"ok": true, "productId":..., "transactionId":..., "receipt": "base64"}
##   {"ok": false, "reason": "cancelled" | "failed" | "timeout" | "unavailable", "error": "..."}
static func buy(sku: String) -> Dictionary:
	var dir := _dir()
	if dir == "":
		return {"ok": false, "reason": "unavailable"}
	var seq := _next_seq()
	var req := {"op": "buy", "sku": sku, "seq": seq}
	var player := _player_id()
	if player != "":
		req["player"] = player
	if not _write_json(dir.path_join("req.json"), req):
		return {"ok": false, "reason": "unavailable"}

	var waited := 0.0
	while waited < TIMEOUT_SEC:
		await Engine.get_main_loop().create_timer(POLL_STEP).timeout
		waited += POLL_STEP
		var res := _read_json(dir.path_join("res.json"))
		if res.is_empty() or int(res.get("seq", -1)) != seq:
			continue
		DirAccess.remove_absolute(dir.path_join("res.json"))
		return _to_result(res)
	return {"ok": false, "reason": "timeout"}


## 恢复购买：返回每条历史交易的字典数组（每条的字段同 buy 的成功返回）
static func restore() -> Array:
	var dir := _dir()
	if dir == "":
		return []
	DirAccess.remove_absolute(dir.path_join("restore.json"))
	DirAccess.remove_absolute(dir.path_join("res.json"))
	if not _write_json(dir.path_join("req.json"), {"op": "restore", "seq": _next_seq()}):
		return []

	var waited := 0.0
	while waited < TIMEOUT_SEC:
		await Engine.get_main_loop().create_timer(POLL_STEP).timeout
		waited += POLL_STEP
		var res := _read_json(dir.path_join("res.json"))
		if res.is_empty() or str(res.get("op", "")) != "restore":
			continue
		if str(res.get("status", "")) == "done":
			DirAccess.remove_absolute(dir.path_join("res.json"))
			break
		if str(res.get("status", "")) == "failed":
			DirAccess.remove_absolute(dir.path_join("res.json"))
			return []
	var list := _read_json_array(dir.path_join("restore.json"))
	DirAccess.remove_absolute(dir.path_join("restore.json"))
	return list


static func _read_json_array(path: String) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return []
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Array:
		return parsed
	return []


static func _player_id() -> String:
	var api: Node = Engine.get_main_loop().get_root().get_node_or_null("Api")
	if api == null:
		return ""
	var pid: Variant = api.get("player_id")
	return "" if pid == null else str(pid)


static func _to_result(res: Dictionary) -> Dictionary:
	var status := str(res.get("status", "failed"))
	if status == "cancelled":
		return {"ok": false, "reason": "cancelled"}
	if status == "failed":
		return {"ok": false, "reason": "failed", "error": str(res.get("error", ""))}
	var receipt := str(res.get("receipt", ""))
	if receipt == "" or status == "no_receipt":
		# 收据缺失时仍带出交易号：Xcode 本地 StoreKit 配置的交易没有 Apple 交易号，
		# 上层据此区分「本地测试环节」与「真机收据异常」。
		return {
			"ok": false,
			"reason": "receipt",
			"productId": str(res.get("productId", "")),
			"transactionId": str(res.get("transactionId", "")),
		}
	return {
		"ok": true,
		"productId": str(res.get("productId", "")),
		"transactionId": str(res.get("transactionId", "")),
		"receipt": receipt,
	}