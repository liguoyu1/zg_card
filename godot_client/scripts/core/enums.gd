## 全局枚举与关键词位掩码。
##
## 关键词用位掩码而非字符串数组：判定、增删、复制都是一次整数运算，
## 也让「圣盾被打破」「沉默清空关键词」这类频繁操作不会产生垃圾对象。
class_name Enums
extends RefCounted

# ── 卡牌类型 ────────────────────────────────────────────────
const MINION := 0
const SPELL := 1
const WEAPON := 2

# ── 稀有度 ──────────────────────────────────────────────────
const COMMON := 0
const RARE := 1
const EPIC := 2
const LEGENDARY := 3

# ── 关键词位掩码 ────────────────────────────────────────────
const BATTLECRY := 1
const DEATHRATTLE := 2
const CHARGE := 4
const TAUNT := 8
const DIVINE_SHIELD := 16
const POISONOUS := 32
const WINDFURY := 64
const INSPIRE := 128
const LIFESTEAL := 256
const STEALTH := 512
const SILENCE := 1024
const COMBO := 2048
const DRAW := 4096

const KEYWORD_BITS := {
	"battlecry": BATTLECRY,
	"deathrattle": DEATHRATTLE,
	"charge": CHARGE,
	"taunt": TAUNT,
	"divine_shield": DIVINE_SHIELD,
	"poisonous": POISONOUS,
	"windfury": WINDFURY,
	"inspire": INSPIRE,
	"lifesteal": LIFESTEAL,
	"stealth": STEALTH,
	"silence": SILENCE,
	"combo": COMBO,
	"draw": DRAW,
}

# ── 卡牌归属（学派）────────────────────────────────────────
const OWNERS := ["neutral", "bingjia", "fajia", "rujia", "daojia", "mojia", "yinyangjia", "zonghengjia"]

# ── 英雄技能类型 ────────────────────────────────────────────
const SKILL_DEFENSIVE := "defensive"
const SKILL_BUFF := "buff"
const SKILL_CONTROL := "control"
const SKILL_SUMMON := "summon"
const SKILL_RANDOM := "random"
const SKILL_DRAW := "draw"
const SKILL_HEAL := "heal"
const SKILL_DEBUFF := "debuff"

# ── 对局阶段 ────────────────────────────────────────────────
const PHASE_WAITING := 0
const PHASE_MULLIGAN := 1
const PHASE_PLAYING := 2
const PHASE_ENDED := 3

# ── 阵营（效果作用方）──────────────────────────────────────
const SIDE_SELF := "self"
const SIDE_ENEMY := "enemy"
const SIDE_ALL := "all"


static func type_from_key(key: String) -> int:
	match key:
		"spell":
			return SPELL
		"weapon":
			return WEAPON
		_:
			return MINION


static func rarity_from_key(key: String) -> int:
	match key:
		"rare":
			return RARE
		"epic":
			return EPIC
		"legendary":
			return LEGENDARY
		_:
			return COMMON


static func keywords_from_keys(keys: Array) -> int:
	var bits := 0
	for k in keys:
		bits |= int(KEYWORD_BITS.get(str(k), 0))
	return bits


static func keyword_key_list(bits: int) -> Array[String]:
	var out: Array[String] = []
	for k in KEYWORD_BITS:
		if bits & int(KEYWORD_BITS[k]):
			out.append(k)
	return out


static func rarity_color(rarity: int) -> Color:
	match rarity:
		RARE:
			return Color("#7fa8c9")
		EPIC:
			return Color("#9c7fc9")
		LEGENDARY:
			return Color("#d9a441")
		_:
			return Color("#c8bfae")
