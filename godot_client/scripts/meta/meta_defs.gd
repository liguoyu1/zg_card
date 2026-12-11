## 元系统数据表（任务 / 战令 / 成就 / 冒险 / 商店 / 段位）
##
## 所有数字都是从 Flutter 版逐条对过来的：任务目标与奖励、战令经验公式与 14 档奖励、
## 35 个成就的门槛、68 个冒险关卡的敌人与奖励、卡牌售价公式、金币兑换档位、ELO 参数。
## 文案不写在这里 —— 一律走 Locale 的 quest.* / bp.* / achievement.* / adventure.* 键，
## 和 Flutter 版共用同一批翻译。
class_name MetaDefs
extends RefCounted

# ── 每日任务 ───────────────────────────────────────────────

const QUEST_POOL := [
	{"id": "q_win_3", "type": "win", "target": 3, "gold": 30, "dust": 0},
	{"id": "q_school_10", "type": "school", "target": 10, "gold": 0, "dust": 5, "owner": "bingjia"},
	{"id": "q_damage_50", "type": "damage", "target": 50, "gold": 25, "dust": 0},
	{"id": "q_hero_5", "type": "hero_power", "target": 5, "gold": 20, "dust": 0},
	{"id": "q_boss_1", "type": "boss", "target": 1, "gold": 40, "dust": 0},
	{"id": "q_draw_20", "type": "draw", "target": 20, "gold": 15, "dust": 0},
	{"id": "q_kill_15", "type": "kill", "target": 15, "gold": 25, "dust": 0},
	{"id": "q_spell_8", "type": "spell", "target": 8, "gold": 20, "dust": 0},
	{"id": "q_weapon_3", "type": "weapon", "target": 3, "gold": 15, "dust": 0},
	{"id": "q_minion_20", "type": "minion", "target": 20, "gold": 25, "dust": 0},
]
const DAILY_QUEST_COUNT := 3
const QUEST_REFRESH_PER_DAY := 1

# ── 战令 ───────────────────────────────────────────────────

const BP_MAX_LEVEL := 30
const BP_PREMIUM_GEMS := 300
const BP_XP_WIN := 10
const BP_XP_BOSS := 30


static func bp_xp_to_next(level: int) -> int:
	return 200 + (level - 1) * 50


## [等级, 免费?, 类型, 数量, 名称键后缀]
const BP_REWARDS := [
	{"level": 1, "free": true, "type": "gold", "amount": 50, "name": ""},
	{"level": 5, "free": true, "type": "pack", "amount": 1, "name": ""},
	{"level": 10, "free": true, "type": "gold", "amount": 100, "name": ""},
	{"level": 15, "free": true, "type": "pack", "amount": 1, "name": ""},
	{"level": 20, "free": true, "type": "gold", "amount": 200, "name": ""},
	{"level": 25, "free": true, "type": "pack", "amount": 2, "name": ""},
	{"level": 30, "free": true, "type": "gold", "amount": 300, "name": "至尊"},
	{"level": 1, "free": false, "type": "cardback", "amount": 1, "name": "青铜", "back": "cb_bronze"},
	{"level": 5, "free": false, "type": "skin", "amount": 1, "name": "墨家"},
	{"level": 10, "free": false, "type": "pack", "amount": 3, "name": ""},
	{"level": 15, "free": false, "type": "gold", "amount": 1, "name": "风云"},
	{"level": 20, "free": false, "type": "skin", "amount": 1, "name": "法家"},
	{"level": 25, "free": false, "type": "gold", "amount": 1, "name": "定秦"},
	{"level": 30, "free": false, "type": "cardback", "amount": 1, "name": "黄金至尊", "back": "cb_gold"},
]

# ── 成就（统计键 / 门槛 / 金币）─────────────────────────────

const ACHIEVEMENTS := [
	{"id": "ach_first_win", "stat": "winCount", "target": 1, "gold": 50},
	{"id": "ach_10_wins", "stat": "winCount", "target": 10, "gold": 100},
	{"id": "ach_50_wins", "stat": "winCount", "target": 50, "gold": 200},
	{"id": "ach_100_wins", "stat": "winCount", "target": 100, "gold": 500},
	{"id": "ach_200_wins", "stat": "winCount", "target": 200, "gold": 800},
	{"id": "ach_500_wins", "stat": "winCount", "target": 500, "gold": 1500},
	{"id": "ach_50_matches", "stat": "totalMatches", "target": 50, "gold": 100},
	{"id": "ach_200_matches", "stat": "totalMatches", "target": 200, "gold": 300},
	{"id": "ach_500_matches", "stat": "totalMatches", "target": 500, "gold": 600},
	{"id": "ach_winrate_60", "stat": "winRate", "target": 60, "gold": 150, "min_matches": 20},
	{"id": "ach_winrate_70", "stat": "winRate", "target": 70, "gold": 300, "min_matches": 20},
	{"id": "ach_collect_30", "stat": "cardsCollected", "target": 30, "gold": 100},
	{"id": "ach_collect_60", "stat": "cardsCollected", "target": 60, "gold": 200},
	{"id": "ach_collect_100", "stat": "cardsCollected", "target": 100, "gold": 500},
	{"id": "ach_collect_150", "stat": "cardsCollected", "target": 150, "gold": 800},
	{"id": "ach_adventure_1", "stat": "chaptersCleared", "target": 1, "gold": 100},
	{"id": "ach_adventure_2", "stat": "chaptersCleared", "target": 2, "gold": 150},
	{"id": "ach_adventure_all", "stat": "chaptersCleared", "target": 3, "gold": 300},
	{"id": "ach_damage_1k", "stat": "totalDamage", "target": 1000, "gold": 100},
	{"id": "ach_damage_5k", "stat": "totalDamage", "target": 5000, "gold": 300},
	{"id": "ach_damage_10k", "stat": "totalDamage", "target": 10000, "gold": 600},
	{"id": "ach_damage_20k", "stat": "totalDamage", "target": 20000, "gold": 1000},
	{"id": "ach_gold_1k", "stat": "totalGoldEarned", "target": 1000, "gold": 100},
	{"id": "ach_gold_5k", "stat": "totalGoldEarned", "target": 5000, "gold": 300},
	{"id": "ach_gold_10k", "stat": "totalGoldEarned", "target": 10000, "gold": 600},
	{"id": "ach_streak_5", "stat": "maxWinStreak", "target": 5, "gold": 200},
	{"id": "ach_streak_10", "stat": "maxWinStreak", "target": 10, "gold": 500},
	{"id": "ach_streak_20", "stat": "maxWinStreak", "target": 20, "gold": 1000},
	{"id": "ach_hero_wins_10", "stat": "heroAnyWins", "target": 10, "gold": 100},
	{"id": "ach_hero_sunbin_50", "stat": "heroWins_H_B001", "target": 50, "gold": 400},
	{"id": "ach_hero_wuqi_50", "stat": "heroWins_H_B002", "target": 50, "gold": 400},
	{"id": "ach_hero_lianpo_50", "stat": "heroWins_H_B003", "target": 50, "gold": 400},
	{"id": "ach_hero_suqing_50", "stat": "heroWins_H_Z001", "target": 50, "gold": 400},
	{"id": "ach_hero_zhangyi_50", "stat": "heroWins_H_Z002", "target": 50, "gold": 400},
	{"id": "ach_hero_guiguzi_50", "stat": "heroWins_H_Z003", "target": 50, "gold": 400},
]

# ── 冒险关卡 ───────────────────────────────────────────────
## [关卡 id, 敌方英雄 id, 难度(0易 1普 2难 3极), 前置关卡, 金币, 奖励卡, 是否首领]

const CHAPTERS := [
	{"id": "chapter_1", "missions": [
		["1-1", "H_B001", 0, "", 30, ["N001"], false],
		["1-2", "H_B002", 0, "1-1", 30, ["N002"], false],
		["1-3", "H_F001", 1, "1-2", 50, ["F001"], false],
		["1-4", "H_R001", 1, "1-3", 50, ["R001"], false],
		["1-5", "H_Z001", 2, "1-4", 100, ["Z001"], true],
		["1-6", "H_D001", 0, "1-5", 30, ["D001"], false],
		["1-7", "H_R002", 1, "1-6", 50, ["R002"], false],
		["1-8", "H_M001", 1, "1-7", 50, ["M001"], false],
		["1-9", "H_Y001", 1, "1-8", 50, ["Y001"], false],
		["1-10", "H_B001", 2, "1-9", 120, ["B008"], true],
	]},
	{"id": "chapter_2", "missions": [
		["2-1", "H_D001", 1, "1-10", 50, ["D002"], false],
		["2-2", "H_F002", 2, "2-1", 80, ["F002"], false],
		["2-3", "H_M001", 2, "2-2", 80, ["M002"], false],
		["2-4", "H_R003", 3, "2-3", 150, ["R010"], true],
		["2-5", "H_D002", 1, "2-4", 50, ["D003"], false],
		["2-6", "H_Y001", 1, "2-5", 50, ["Y002"], false],
		["2-7", "H_F001", 2, "2-6", 80, ["F003"], false],
		["2-8", "H_Z002", 1, "2-7", 50, ["Z002"], false],
		["2-9", "H_M003", 2, "2-8", 80, ["M003"], false],
		["2-10", "H_Y001", 3, "2-9", 180, ["Y008"], true],
	]},
	{"id": "chapter_3", "missions": [
		["3-1", "H_B003", 2, "2-10", 80, ["B003"], false],
		["3-2", "H_Y002", 3, "3-1", 120, ["N015"], false],
		["3-3", "H_B003", 2, "3-2", 80, ["B012"], false],
		["3-4", "H_F002", 2, "3-3", 80, ["F009"], false],
		["3-5", "H_Z003", 3, "3-4", 150, ["Z012"], true],
		["3-6", "H_F003", 2, "3-5", 80, ["F005"], false],
		["3-7", "H_Z002", 3, "3-6", 120, ["Z009"], false],
		["3-8", "H_B003", 2, "3-7", 80, ["B010"], false],
		["3-9", "H_Z003", 3, "3-8", 200, ["N028"], false],
		["3-final", "H_Z003", 3, "3-9", 500, ["N028", "N025"], true],
	]},
	{"id": "chapter_4", "missions": [
		["4-1", "H_D001", 1, "3-final", 60, ["D011"], false],
		["4-2", "H_F003", 2, "4-1", 80, ["F011"], false],
		["4-3", "H_M001", 2, "4-2", 80, ["M010"], false],
		["4-4", "H_D003", 3, "4-3", 150, ["D011"], true],
		["4-5", "H_Y003", 1, "4-4", 60, ["Y011"], false],
		["4-6", "H_R002", 2, "4-5", 80, ["R009"], false],
		["4-7", "H_Z001", 3, "4-6", 120, ["Z011"], false],
		["4-8", "H_B003", 2, "4-7", 80, ["B011"], false],
		["4-9", "H_B002", 2, "4-8", 80, ["B005"], false],
		["4-10", "H_Z002", 3, "4-9", 150, ["Z009"], true],
		["4-11", "H_R001", 1, "4-10", 60, ["R003"], false],
		["4-12", "H_Z001", 2, "4-11", 80, ["Z005"], false],
	]},
	{"id": "chapter_5", "missions": [
		["5-1", "H_Z001", 2, "4-12", 100, ["Z010"], false],
		["5-2", "H_B003", 3, "5-1", 120, ["B012"], false],
		["5-3", "H_F001", 2, "5-2", 100, ["F008"], false],
		["5-4", "H_Z002", 2, "5-3", 100, ["F006"], false],
		["5-5", "H_F003", 3, "5-4", 150, ["F010"], true],
		["5-6", "H_B003", 2, "5-5", 100, ["B006"], false],
		["5-7", "H_M002", 1, "5-6", 80, ["M008"], false],
		["5-8", "H_Y002", 2, "5-7", 100, ["Y009"], false],
		["5-9", "H_Z001", 3, "5-8", 150, ["Z004"], false],
		["5-10", "H_F002", 2, "5-9", 100, ["F007"], true],
		["5-11", "H_Z002", 3, "5-10", 150, ["Z003"], false],
		["5-12", "H_B002", 2, "5-11", 100, ["B002"], false],
		["5-13", "H_B001", 3, "5-12", 200, ["B008"], false],
		["5-final", "H_Z003", 3, "5-13", 800, ["N025", "N028", "B008"], true],
	]},
]

const DIFFICULTY_KEYS := ["easy", "normal", "hard", "extreme"]

# ── 商店 ───────────────────────────────────────────────────

const RARITY_PRICE := {"common": 100, "rare": 300, "epic": 800, "legendary": 2000}
const PRICE_MULTIPLIER := 1.5
const GOLD_EXCHANGES := [
	{"gems": 20, "gold": 1000},
	{"gems": 100, "gold": 5000},
	{"gems": 200, "gold": 10000},
]
const PACK_SIZE := 5
const PACK_RARITY_WEIGHTS := {"common": 70, "rare": 22, "epic": 7, "legendary": 1}

# ── 段位（ELO）────────────────────────────────────────────

const RATING_INITIAL := 1000
const K_NEW := 40
const K_MID := 32
const K_PRO := 24
const K_NEW_GAMES := 30
const K_MID_RATING := 2000

const RANKS := [
	{"id": "bronze5", "min": 0}, {"id": "bronze4", "min": 200},
	{"id": "bronze3", "min": 400}, {"id": "bronze2", "min": 600},
	{"id": "bronze1", "min": 800}, {"id": "silver5", "min": 1000},
	{"id": "silver4", "min": 1200}, {"id": "silver3", "min": 1400},
	{"id": "silver2", "min": 1600}, {"id": "silver1", "min": 1800},
	{"id": "gold5", "min": 2000}, {"id": "gold4", "min": 2200},
	{"id": "gold3", "min": 2400}, {"id": "gold2", "min": 2600},
	{"id": "gold1", "min": 2800}, {"id": "diamond5", "min": 3000},
	{"id": "diamond4", "min": 3200}, {"id": "diamond3", "min": 3400},
	{"id": "diamond2", "min": 3600}, {"id": "diamond1", "min": 3800},
	{"id": "legend", "min": 4000},
]


static func rank_of(rating: int) -> Dictionary:
	var current: Dictionary = RANKS[0]
	for r in RANKS:
		if rating >= int(r["min"]):
			current = r
	return current


## 距下一段位还差多少分；已封顶返回 -1
static func rating_to_next(rating: int) -> int:
	for r in RANKS:
		if int(r["min"]) > rating:
			return int(r["min"]) - rating
	return -1


static func expected_score(a: int, b: int) -> float:
	return 1.0 / (1.0 + pow(10.0, float(b - a) / 400.0))


static func rating_change(player_rating: int, opponent_rating: int, won: bool, game_count: int) -> int:
	var k := K_NEW
	if game_count >= K_NEW_GAMES:
		k = K_MID if player_rating < K_MID_RATING else K_PRO
	var expected := expected_score(player_rating, opponent_rating)
	var actual := 1.0 if won else 0.0
	return int(round(float(k) * (actual - expected)))


# ── 售价 ───────────────────────────────────────────────────

static func card_price(card: CardData) -> int:
	var base: int = RARITY_PRICE.get(_rarity_key(card.rarity), 100)
	if card.is_minion():
		if card.attack >= 5:
			base += 200
		if card.health >= 6:
			base += 200
	if card.keywords != 0:
		base += Enums.keyword_key_list(card.keywords).size() * 150
	return int(round(float(base) * PRICE_MULTIPLIER))


static func gem_price(gold_price: int) -> int:
	return int(ceil(float(gold_price) / 50.0))


static func _rarity_key(rarity: int) -> String:
	match rarity:
		Enums.RARE:
			return "rare"
		Enums.EPIC:
			return "epic"
		Enums.LEGENDARY:
			return "legendary"
		_:
			return "common"


## 关卡 → 章节 id
static func chapter(chapter_id: String) -> Dictionary:
	for c in CHAPTERS:
		if str(c["id"]) == chapter_id:
			return c
	return {}


static func chapter_of_mission(mission_id: String) -> String:
	for c in CHAPTERS:
		for m in c["missions"]:
			if m[0] == mission_id:
				return str(c["id"])
	return ""


static func mission(mission_id: String) -> Array:
	for c in CHAPTERS:
		for m in c["missions"]:
			if m[0] == mission_id:
				return m
	return []