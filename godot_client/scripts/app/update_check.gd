## 版本更新提醒：问服务端「最新版本是多少」，比本地新就弹一次窗。
##
## 为什么要服务端：商店包和 Web 包的版本号只有发布侧知道，客户端自己算不出来。
## 服务端 `/api/version` 返回 `{version, minSupported, urls}`：
##   · version      > 本地  → 提醒一次（同一版本只提醒一次，存在 SaveData 里）
##   · minSupported > 本地  → 强制提醒，不给「稍后」（老协议会把请求打崩）
##
## 失败一律静默：版本检查不是关键路径，断网也不该弹任何东西。
class_name UpdateCheck
extends RefCounted

const ENDPOINT := "/api/version"
const PROMPTED_KEY := "update_prompted_version"

## "1.2.3" → [1, 2, 3]。非数字段按 0 处理，保证脏数据不会崩。
static func parse(version: String) -> Array:
	var out: Array[int] = []
	for part in version.strip_edges().trim_prefix("v").split("."):
		var digits := ""
		for ch in part:
			if ch >= "0" and ch <= "9":
				digits += ch
			else:
				break
		out.append(int(digits) if digits != "" else 0)
	while out.size() < 3:
		out.append(0)
	return out

## remote 比 local 新？
static func is_newer(remote: String, local: String) -> bool:
	var a := parse(remote)
	var b := parse(local)
	for i in 3:
		if a[i] != b[i]:
			return a[i] > b[i]
	return false

## local 低于 min_supported？（空 min 视为不限制）
static func is_below(local: String, min_supported: String) -> bool:
	if min_supported.strip_edges() == "":
		return false
	return is_newer(min_supported, local)

## 拉一次版本信息并按需弹窗。调用方不用 await。
static func maybe_prompt(owner: Control) -> void:
	var api := owner.get_node_or_null("/root/Api")
	if api == null or not api.online:
		return
	var info: Dictionary = await api.version_info()
	if info.is_empty():
		return
	var remote := str(info.get("version", ""))
	var local: String = AppConfig.GAME_VERSION
	if remote == "" or not is_newer(remote, local):
		return
	var forced := is_below(local, str(info.get("minSupported", "")))
	if not forced and str(SaveData.get_setting(PROMPTED_KEY, "")) == remote:
		return
	SaveData.set_setting(PROMPTED_KEY, remote)
	_show(owner, local, remote, forced, info.get("urls", {}))


static func _show(owner: Control, local: String, remote: String, forced: bool,
		urls: Variant) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 150
	owner.add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	layer.add_child(center)
	var panel := UI.panel(UI.PANEL, 16, UI.GOLD_DIM)
	panel.custom_minimum_size = Vector2(440, 0)
	center.add_child(panel)
	var box := UI.vbox(12)
	panel.add_child(box)
	box.add_child(UI.title(Locale.t("update.title", {"version": remote},
			"Version %s available" % remote), UI.FS_H3, UI.GOLD))
	var body := UI.label(Locale.t("update.body", {"current": local, "version": remote}, ""),
			UI.FS_SMALL, UI.TEXT_DIM)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(400, 0)
	box.add_child(body)

	var row := UI.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_END
	if not forced:
		var later := UI.button(Locale.t("update.later", {}, "Later"), UI.FS_SMALL)
		later.pressed.connect(func() -> void: layer.queue_free())
		row.add_child(later)
	var go := UI.primary_button(Locale.t("update.now", {}, "Update now"))
	go.custom_minimum_size = Vector2(160, 44)
	go.pressed.connect(func() -> void:
		_open_store(urls)
		layer.queue_free())
	row.add_child(go)
	box.add_child(row)


## 按平台跳商店/官网：Web 直接刷新（同源就是最新包），移动端交给系统。
static func _open_store(urls: Variant) -> void:
	var u: Dictionary = urls if urls is Dictionary else {}
	if OS.has_feature("web"):
		var js := JavaScriptBridge.get_interface("window")
		if js != null:
			js.location.reload()
		return
	var key := "ios" if OS.has_feature("ios") else "android"
	var url := str(u.get(key, ""))
	if url == "":
		return
	OS.shell_open(url)
