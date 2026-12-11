## 商店定义：价格表与商品档位。
##
## 全部对齐 Flutter 源端（lib/presentation/screens/shop_screen.dart）：
## 英雄直购价、卡牌直购价、宝石五档、金币兑换三档。
## 源端没有「概率卡包」，所以这里也不提供——卡和英雄都是明码直购。
class_name ShopDefs
extends RefCounted

## 英雄金币价：源端 _heroPrice 的表值再 ×2（英雄远贵于卡牌，最高传说卡 2000）
const HERO_BASE := {
	"H_B001": 8000, "H_B002": 12000, "H_B003": 20000,
	"H_F001": 10000, "H_F002": 12000, "H_F003": 18000,
	"H_R001": 8000, "H_R002": 12000, "H_R003": 20000,
	"H_D001": 8000, "H_D002": 12000, "H_D003": 18000,
	"H_M001": 10000, "H_M002": 12000, "H_M003": 18000,
	"H_Y001": 12000, "H_Y002": 18000, "H_Y003": 20000,
	"H_Z001": 10000, "H_Z002": 12000, "H_Z003": 25000,
}
const HERO_PRICE_FALLBACK := 12000
## 源端 _heroPrice 最后统一 ×2
const HERO_PRICE_MULTIPLIER := 2

## 初始英雄：与源端 SaveManager 默认值一致
const STARTER_HEROES: Array[String] = ["H_B001"]
## 初始资源：源端 gold=100 / gems=0
const STARTER_GOLD := 100
const STARTER_GEMS := 0

## 宝石五档：钻石数 / 美元价 / SKU。
## bonus = iOS 基础赠送；xsolla_extra = Web 与 Android 走 Xsolla 的追加赠予（+20%）。
const GEM_TIERS := [
	{"gems": 60, "usd": 0.99, "sku": "gem_60", "bonus": 0, "xsolla_extra": 12},
	{"gems": 300, "usd": 4.99, "sku": "gem_300", "bonus": 50, "xsolla_extra": 70},
	{"gems": 600, "usd": 9.99, "sku": "gem_600", "bonus": 150, "xsolla_extra": 150},
	{"gems": 1500, "usd": 19.99, "sku": "gem_1500", "bonus": 500, "xsolla_extra": 400},
	{"gems": 3000, "usd": 29.99, "sku": "gem_3000", "bonus": 1500, "xsolla_extra": 900},
]

## 金币兑换三档（20 钻 = 1000 金）
const GOLD_EXCHANGE := [
	{"gems": 20, "gold": 1000},
	{"gems": 100, "gold": 5000},
	{"gems": 200, "gold": 10000},
]


static func hero_price(hero_id: String) -> int:
	return int(HERO_BASE.get(hero_id, HERO_PRICE_FALLBACK)) * HERO_PRICE_MULTIPLIER


static func hero_gem_price(hero_id: String) -> int:
	return int(ceil(float(hero_price(hero_id)) / 50.0))


## 赠送额：iOS 只给基础赠送，Web/Android 叠加 Xsolla 活动赠予
static func gem_bonus(gems: int, channel: String) -> int:
	for t in GEM_TIERS:
		if int(t["gems"]) == gems:
			if channel == "ios":
				return int(t["bonus"])
			return int(t["bonus"]) + int(t["xsolla_extra"])
	return 0


static func gem_total(gems: int, channel: String) -> int:
	return gems + gem_bonus(gems, channel)


static func tier_of(sku: String) -> Dictionary:
	for t in GEM_TIERS:
		if str(t["sku"]) == sku:
			return t
	return {}


static func usd_text(usd: float) -> String:
	return "$%.2f" % usd


# ── 商店轮换（对齐源端 shop_screen 的 _cycleKey / _heroShopCache）──────
#
# 源端不是「全目录无限买」：
#   · 卡牌商店每次只挂 6 张，且排除普通卡；
#   · 英雄商店每次只挂 4 个，已拥有的也照样展示；
#   · 两者共用同一个 8 小时周期号做随机种子，同一周期内玩家看到的是同一批。
# 限量供给是这套经济模型的一部分，改成全量列表等于把商店改成目录。

const CYCLE_HOURS := 8
const CYCLE_CARD_COUNT := 6
const CYCLE_HERO_COUNT := 4


## 当前周期号：时间戳 / 周期长度取整（源端 _cycleKey）
static func cycle_key(hours: int = CYCLE_HOURS) -> int:
	return int(Time.get_unix_time_from_system()) / (hours * 3600)


## 周期种子：源端用 'hs_<周期号>'.hashCode
static func cycle_seed(hours: int = CYCLE_HOURS) -> int:
	return ("hs_%d" % cycle_key(hours)).hash()


## 向玩家展示的刷新代号（源端 subtitle 里的 code）
static func cycle_code(hours: int = CYCLE_HOURS) -> String:
	return str(absi(cycle_seed(hours)) % 100)


## 按种子从 items 里洗牌取前 count 个（源端 shuffle(rng) + take(n)）
static func cycle_pick(items: Array, count: int, seed_val: int) -> Array:
	var idx: Array = []
	for i in range(items.size()):
		idx.append(i)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	for i in range(idx.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = idx[i]
		idx[i] = idx[j]
		idx[j] = t
	var out: Array = []
	for i in range(mini(count, idx.size())):
		out.append(items[int(idx[i])])
	return out