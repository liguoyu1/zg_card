## 青铜剪影图标自检（无头，不渲染、不抢焦点）。
##
##   godot --headless --path . --script tests/silk_icon_check.gd
##
## 检查两件事：
##   1. 各屏实际用到的语义 kind 都能解析到素材（解析不到会退回线条版，风格就断了）
##   2. 素材能真正 load 成 Texture2D（缺 .import 或路径写错时会是 null）
extends SceneTree

## 各屏在用的 kind（来自 main_nav / menu_row / icon_button / battle HUD 的调用点）
const KINDS := [
	"home", "collection", "achievements", "shop",            # 主导航四个 Tab
	"adventure", "quests", "rank", "training", "deck",        # 主菜单入口
	"battle", "online", "pass", "records", "settings",        # 战斗 / 战令 / 记录 / 设置
	"gift", "lock", "timer", "coin", "gem", "star",           # 货币与状态
	"hp", "sword", "sword_cross", "check", "close", "plus",
	"back", "warning", "share", "sound_on", "sound_off",
]


func _init() -> void:
	var missing: Array[String] = []
	var broken: Array[String] = []
	for k in KINDS:
		var tex := SilkIcon.texture(k)
		if tex == null:
			missing.append("%s→%s" % [k, str(SilkIcon.MAP.get(IconPainter.kind_of(k), "?"))])
			continue
		if tex.get_width() <= 0:
			broken.append(k)
	print("[silk] 检查 %d 个 kind" % KINDS.size())
	print("[silk] 缺素材（会退回线条版）: %s" % ("无" if missing.is_empty() else str(missing)))
	print("[silk] 纹理异常: %s" % ("无" if broken.is_empty() else str(broken)))
	print("[silk] 样例尺寸: nav_home=%s" % str(SilkIcon.texture("home").get_size()))
	print("[silk] RESULT: %s" % ("PASS" if missing.is_empty() and broken.is_empty() else "FAIL"))
	quit(0 if missing.is_empty() and broken.is_empty() else 1)
