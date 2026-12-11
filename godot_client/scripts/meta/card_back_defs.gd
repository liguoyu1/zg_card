## 卡背定义：纯数据表。样式由 CardBackArt 程序化绘制，不依赖任何位图，
## 所以从 26×36 的对手手牌缩略图到 160×220 的商店预览都是同一套画法，不会糊。
##
## 卡背出现在「对手手牌」这个天然的展示位上，因此做成可收集、可购买的外观。
class_name CardBackDefs

const DEFAULT_ID := "cb_default"

## [id, 名称键, 中文兜底, 纹样, 主色, 暗色, 描边色, 金币价, 钻石价]
## 配色按水彩低饱和走，避免金色一统
const LIST := [
	{"id": "cb_default", "key": "card_back.name_default", "fallback": "素面",
		"pattern": "cloud", "base": "#1a2130", "deep": "#10161f", "accent": "#8a7440",
		"gold": 0, "gems": 0},
	{"id": "cb_bronze", "key": "card_back.name_bronze", "fallback": "青铜",
		"pattern": "fret", "base": "#2b3a34", "deep": "#16211d", "accent": "#7f9a86",
		"gold": 900, "gems": 18},
	{"id": "cb_ink", "key": "card_back.name_ink", "fallback": "墨玉",
		"pattern": "ink", "base": "#171b1e", "deep": "#0c0f11", "accent": "#b9bfc2",
		"gold": 1200, "gems": 24},
	{"id": "cb_legal", "key": "card_back.name_legal", "fallback": "玄褐",
		"pattern": "grid", "base": "#2a201a", "deep": "#17110d", "accent": "#a8845c",
		"gold": 1200, "gems": 24},
	{"id": "cb_flame", "key": "card_back.name_flame", "fallback": "烽火",
		"pattern": "diag", "base": "#331b18", "deep": "#1d0f0d", "accent": "#c2452f",
		"gold": 1600, "gems": 32},
	{"id": "cb_jade", "key": "card_back.name_jade", "fallback": "青玉",
		"pattern": "cloud", "base": "#1e2f2c", "deep": "#111c1a", "accent": "#6fa36b",
		"gold": 1800, "gems": 36},
	{"id": "cb_silk", "key": "card_back.name_silk", "fallback": "素绢",
		"pattern": "mount", "base": "#cfc6b0", "deep": "#a49b86", "accent": "#4a4638",
		"gold": 2400, "gems": 48},
	{"id": "cb_gold", "key": "card_back.name_gold", "fallback": "黄金至尊",
		"pattern": "fret", "base": "#2e2415", "deep": "#1a1409", "accent": "#d8b25c",
		"gold": 3000, "gems": 64},
]


static func spec(id: String) -> Dictionary:
	for s in LIST:
		if str(s["id"]) == id:
			return s
	return LIST[0]


static func ids() -> Array:
	var out: Array = []
	for s in LIST:
		out.append(str(s["id"]))
	return out


static func display_name(id: String) -> String:
	var s := spec(id)
	return Locale.t(str(s["key"]), {}, str(s["fallback"]))