## 战国青铜剪影图标：统一走 assets/ui/icons/silk/ 下的实心块面素材。
##
## 为什么换掉 IconPainter 的线条：24px 网格上的细线描在手机上半点存在感都没有，
## 而且它跟「漆器 + 青铜 + 竹简」的美术语汇不是一路——线条图标是现代 App 的语言，
## 玩家一眼就觉得是「套了个古风壳」。换成实心青铜剪影后，20px 仍能认出形状，
## 颜色跟着状态染色（一套图能当灰调/赤金/朱砂三态用）。
##
## 用法与 IconPainter 一致：SilkIcon.draw(self, kind, Rect2(...), color)。
## 没登记成素材的 kind 自动退回 IconPainter，绝不出现空白按钮。
class_name SilkIcon
extends RefCounted

const DIR := "res://assets/ui/icons/silk/"

## 语义 kind（IconPainter 那套命名）→ 素材名
const MAP := {
	"home": "nav_home",
	"collection": "nav_cards",
	"achievements": "nav_trophy",
	"shop": "nav_shop",
	"adventure": "mode_adventure",
	"quests": "entry_quest",
	"rank": "entry_rank",
	"training": "entry_training",
	"deck": "nav_cards",
	"battle": "sword",
	"pass": "star",
	"records": "entry_rank",
	"online": "mode_duel",
	"settings": "settings",
	"gift": "gift",
	"lock": "lock",
	"timer": "timer",
	"clock": "timer",
	"pause": "pause",
	"coin": "cur_coin",
	"gem": "cur_gem",
	"star": "star",
	"hp": "hp",
	"sword": "sword",
	"sword_cross": "mode_duel",
	"sound_on": "sound_on",
	"sound_off": "sound_off",
	"back": "back",
	"close": "close",
	"plus": "plus",
	"check": "check",
	"warning": "warning",
	"share": "share",
}

## 已经加载过的纹理，避免每次 _draw 都走 ResourceLoader
static var _cache: Dictionary = {}


static func texture(kind: String) -> Texture2D:
	var name: String = MAP.get(IconPainter.kind_of(kind), "")
	if name == "":
		return null
	if _cache.has(name):
		return _cache[name]
	var path := DIR + name + ".png"
	if not ResourceLoader.exists(path):
		return null
	var tex: Texture2D = load(path)
	_cache[name] = tex
	return tex


## 在 rect 内居中画一个图标；color 同时充当染色（素材是白色实心 + alpha）
static func draw(ci: CanvasItem, kind: String, rect: Rect2, color: Color) -> void:
	var tex := texture(kind)
	if tex == null:
		# 没素材的 kind 交给线条版兜底，宁可风格不统一也不能空一块
		IconPainter.draw_icon(ci, kind, rect, color, 2.0)
		return
	var s: float = minf(rect.size.x, rect.size.y)
	if s <= 1.0:
		return
	var box := Rect2(rect.position + (rect.size - Vector2(s, s)) * 0.5, Vector2(s, s))
	# 铸铜质感：先压一层暗影（右下偏 1px），再叠一层顶部冷高光，
	# 最后画本体。只有单色剪影时图标会糊成一个白块，加这两层才有"浮雕压铸"的厚度。
	var lift := maxf(0.8, s * 0.045)
	ci.draw_texture_rect(tex, Rect2(box.position + Vector2(lift * 0.6, lift), box.size), false,
			Color(0.03, 0.02, 0.01, color.a * 0.55))
	ci.draw_texture_rect(tex, Rect2(box.position - Vector2(0.0, lift * 0.7), box.size), false,
			Color(color.r, color.g, color.b, color.a * 0.22).lightened(0.35))
	ci.draw_texture_rect(tex, box, false, color)
