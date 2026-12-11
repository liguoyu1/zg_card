## 卡牌效果注册表：卡牌 id → 若干原子效果（op 列表）。
##
## 设计取向：把「效果」写成数据而不是一堆类。Flutter 版每个效果一个 class，
## 196 张牌配了 40 多个类；改成 op 表之后新增卡牌只加一行数据，
## 并且效果顺序、目标类型都能被脚本统一校验（tests/test_effects.gd 会检查
## 每张带关键词的牌都有对应条目）。
##
## op 约定见 effect_engine.gd 的 execute_ops()。
class_name EffectTable
extends RefCounted

# 召唤模板（卡面没有独立卡牌，只作为随从生成）
const TEMPLATES := {
	"t_tieqi": {"name": "铁骑", "attack": 3, "health": 3, "keywords": []},
	"t_fali": {"name": "法吏", "attack": 2, "health": 2, "keywords": []},
	"t_xiaozi": {"name": "孝子", "attack": 1, "health": 1, "keywords": []},
	"t_yuanbing": {"name": "援兵", "attack": 2, "health": 2, "keywords": []},
	"t_xiaojiguan": {"name": "小机关兽", "attack": 1, "health": 1, "keywords": []},
	"t_jiguanjingwei": {"name": "机关守卫", "attack": 3, "health": 3, "keywords": []},
}

# ── 法术：目标类型（缺省 = 无需选目标） ────────────────────
const SPELL_TARGETS := {
	"B013": "friendly_minion",
	"B015": "friendly_minion",
	"B017": "enemy_minion",
	"B019": "friendly_role",
	"F013": "enemy_minion",
	"F015": "enemy_minion",
	"F017": "enemy_minion",
	"F018": "friendly_minion",
	"R017": "enemy_minion",
	"D009": "friendly_minion",
	"D013": "friendly_minion",
	"D018": "friendly_minion",
	"D019": "friendly_minion",
	"D020": "enemy_minion",
	"M014": "friendly_minion",
	"Y013": "friendly_minion",
	"Y019": "enemy_minion",
	"Y020": "friendly_minion",
	"Z018": "enemy_minion",
	"Z020": "enemy_minion",
	"N033": "enemy_minion",
	"N038": "any_minion",
}

# 出牌前置条件
const SPELL_CONDITIONS := {
	"B015": "damaged_friendly_minion",
}

# ── 法术效果 ───────────────────────────────────────────────
const SPELLS := {
	# 兵家
	"B013": [{"op": "buff_minion", "keywords": ["taunt"]}],
	"B014": [{"op": "pending_death"}],
	"B015": [{"op": "buff_minion", "atk": 4, "hp": 4}],
	"B016": [{"op": "summon", "card": "t_tieqi", "n": 2}],
	"B017": [{"op": "betray"}],
	"B018": [{"op": "damage_aoe", "n": 4}],
	"B019": [{"op": "protect_role"}],
	"B020": [{"op": "destroy_highest"}],
	# 法家
	"F013": [{"op": "swap_stats"}],
	"F014": [{"op": "damage_aoe", "n": 3}],
	"F015": [{"op": "silence_freeze"}],
	"F016": [{"op": "summon", "card": "t_fali", "n": 3}],
	"F017": [{"op": "adjacent_destroy"}],
	"F018": [{"op": "buff_minion", "atk": 2, "hp": 1}, {"op": "draw", "n": 1}],
	"F019": [{"op": "destroy_all", "cond": "cost_even"}],
	"F020": [{"op": "set_all_stats", "atk": 3, "hp": 3}],
	# 儒家
	"R013": [{"op": "heal_all_friendly", "n": 6}],
	"R014": [{"op": "buff_all", "atk": 1, "hp": 1}],
	"R015": [{"op": "silence_all"}],
	"R016": [{"op": "summon", "card": "t_xiaozi", "n": 3}],
	"R017": [{"op": "set_target_attack", "n": 1}],
	"R018": [{"op": "draw_buff_if_minion", "n": 3, "atk": 2, "hp": 2}],
	"R019": [{"op": "discover", "pool": "all"}],
	"R020": [{"op": "buff_minion", "keywords": ["divine_shield", "taunt"]}],
	# 道家
	"D013": [{"op": "buff_minion", "atk": 2, "hp": 2, "keywords": ["taunt"]}],
	"D014": [{"op": "freeze_all", "side": "all"}],
	"D015": [{"op": "heal_all_friendly", "n": 8}],
	"D016": [{"op": "buff_all", "atk": -2, "side": "enemy"}],
	"D017": [{"op": "set_all_stats", "atk": 4, "hp": 4}],
	"D018": [{"op": "buff_minion", "keywords": ["charge", "windfury", "divine_shield"]}],
	"D019": [{"op": "buff_minion", "atk": 1, "hp": 2}],
	"D020": [{"op": "destroy_if_attack_at_most", "n": 3}],
	# 墨家
	"M013": [{"op": "freeze_all", "side": "all"}],
	"M014": [{"op": "buff_minion", "hp": 5}],
	"M015": [{"op": "summon", "card": "t_xiaozi", "n": 2}],
	"M016": [{"op": "protect_role"}],
	"M017": [{"op": "draw", "n": 3}],
	"M018": [{"op": "buff_all", "atk": 2, "hp": 2}],
	"M019": [{"op": "destroy_random"}],
	"M020": [{"op": "silence_all"}],
	# 阴阳家
	"Y013": [{"op": "buff_minion", "atk": 2, "hp": 2}],
	"Y014": [{"op": "heal_all_friendly", "n": 4}, {"op": "damage_aoe", "n": 4}],
	"Y015": [{"op": "random_five_element", "n": 3}],
	"Y016": [{"op": "discover", "pool": "spell"}],
	"Y017": [{"op": "summon", "card": "t_tieqi", "n": 3}],
	"Y018": [{"op": "buff_all", "atk": 4, "hp": 4},
			 {"op": "buff_all", "atk": -4, "hp": -4, "side": "enemy"}],
	"Y019": [{"op": "damage_draw", "n": 3}],
	"Y020": [{"op": "buff_minion", "atk": 1, "hp": 1}, {"op": "draw", "n": 1}],
	# 纵横家
	"Z013": [{"op": "draw", "n": 1}, {"op": "gain_mana_crystal"}],
	"Z014": [{"op": "buff_all", "atk": -1, "hp": -1, "side": "enemy"}],
	"Z015": [{"op": "damage_enemy_hero", "n": 3}, {"op": "draw", "n": 1}],
	"Z016": [{"op": "discover", "pool": "all"}],
	"Z017": [{"op": "draw_discard"}],
	"Z018": [{"op": "betray"}],
	"Z019": [{"op": "hero_immune", "n": 1}],
	"Z020": [{"op": "return_to_hand"}],
	# 中立
	"N029": [{"op": "draw", "n": 2}],
	"N030": [{"op": "damage_aoe", "n": 1}],
	"N031": [{"op": "discover", "pool": "all"}],
	"N032": [{"op": "buff_all", "hp": 2}],
	"N033": [{"op": "damage_minion", "n": 4}],
	"N034": [{"op": "damage_enemy_hero", "n": 3}],
	"N035": [{"op": "summon", "card": "t_yuanbing", "n": 2}],
	"N036": [{"op": "draw", "n": 3}],
	"N037": [{"op": "damage_aoe", "n": 5}],
	"N038": [{"op": "buff_minion", "atk": 3, "hp": 3, "keywords": ["taunt"]}],
}

# ── 战吼 ───────────────────────────────────────────────────
const BATTLECRIES := {
	# 中立
	"N002": [{"op": "draw", "n": 1}],
	"N006": [{"op": "draw", "n": 1}],
	"N007": [{"op": "heal_self", "n": 2}],
	"N011": [{"op": "damage_random_enemy_minion", "n": 1}],
	"N012": [{"op": "heal_self", "n": 3}],
	"N014": [{"op": "self_buff", "atk": 1, "hp": 1}],
	"N019": [{"op": "draw", "n": 2}],
	"N021": [{"op": "buff_all", "atk": 1, "hp": 1}],
	"N022": [{"op": "damage_random_enemy_minion", "n": 2}],
	"N024": [{"op": "draw", "n": 3}],
	"N025": [{"op": "damage_random_enemy_minion", "n": 3}],
	"N026": [{"op": "buff_all", "atk": -2, "hp": -2, "side": "enemy"}],
	"N027": [{"op": "destroy_all", "side": "enemy", "cond": "attack_lt_5"}],
	"N028": [{"op": "heal_all_friendly", "n": 10}],
	# 兵家
	"B001": [{"op": "self_buff", "atk": 1}],
	"B006": [{"op": "damage_random_enemy_minion", "n": 2}],
	"B008": [{"op": "destroy_all", "side": "enemy"}],
	"B009": [{"op": "buff_all", "atk": 1, "hp": 1}],
	"B010": [{"op": "buff_strongest", "keywords": ["taunt", "divine_shield"]}],
	"B011": [{"op": "gain_armor", "n": 5}],
	"B012": [{"op": "draw", "n": 3}],
	# 法家
	"F001": [{"op": "adjust_random_enemy", "atk": -2}],
	"F004": [{"op": "silence_random_enemy"}],
	"F005": [{"op": "destroy_random", "side": "enemy", "cond": "attack_le_2"}],
	"F006": [{"op": "buff_all", "atk": -1, "side": "enemy"}],
	"F008": [{"op": "hand_cost", "n": -2}],
	"F009": [{"op": "draw", "n": 2}],
	"F010": [{"op": "buff_strongest", "atk": 2, "hp": 2}],
	"F011": [{"op": "return_to_hand"}],
	"F012": [{"op": "destroy_all", "side": "enemy", "cond": "attack_odd"}],
	# 儒家
	"R001": [{"op": "heal_self", "n": 2}],
	"R003": [{"op": "buff_strongest", "atk": 1, "hp": 1}],
	"R004": [{"op": "silence_freeze_random_enemy"}],
	"R006": [{"op": "draw", "n": 2}],
	"R008": [{"op": "buff_all", "keywords": ["divine_shield", "taunt"]}],
	"R009": [{"op": "draw_buff_if_minion", "n": 3, "atk": 2, "hp": 2}],
	"R010": [{"op": "buff_all", "atk": 1}],
	# 道家
	"D003": [{"op": "discover", "pool": "spell"}],
	"D004": [{"op": "adjust_random_enemy", "atk": -2}],
	"D007": [{"op": "damage_random_enemy_minion", "n": 2}],
	"D008": [{"op": "hand_cost", "n": -3, "spells_only": true}],
	"D009": [{"op": "protect_role"}],
	"D010": [{"op": "buff_strongest", "keywords": ["windfury", "divine_shield"]}],
	"D011": [{"op": "silence_random_enemy"}],
	# 墨家
	"M001": [{"op": "damage_random_enemy_minion", "n": 1}],
	"M003": [{"op": "buff_strongest", "atk": 1, "hp": 1}],
	"M005": [{"op": "gain_armor", "n": 2}],
	"M007": [{"op": "discover", "pool": "all"}],
	"M008": [{"op": "summon", "card": "t_jiguanjingwei", "n": 2}],
	"M009": [{"op": "buff_weapon", "n": 2}],
	"M010": [{"op": "buff_strongest", "keywords": ["divine_shield"]}],
	"M011": [{"op": "draw", "n": 2}],
	# 阴阳家
	"Y001": [{"op": "heal_self", "n": 2}],
	"Y002": [{"op": "discover", "pool": "spell"}],
	"Y004": [{"op": "adjust_random_enemy", "atk": -2}],
	"Y005": [{"op": "draw", "n": 1}],
	"Y006": [{"op": "buff_strongest", "atk": 1, "hp": 1}],
	"Y007": [{"op": "random_five_element", "n": 1}],
	"Y008": [{"op": "random_five_element", "n": 1}],
	"Y009": [{"op": "discover", "pool": "spell", "n": 3}],
	"Y010": [{"op": "spell_power", "n": 1}],
	"Y011": [{"op": "silence_random_enemy"}],
	# 纵横家
	"Z001": [{"op": "draw", "n": 1}],
	"Z002": [{"op": "adjust_random_enemy", "atk": -1, "hp": -1}],
	"Z004": [{"op": "draw", "n": 1}],
	"Z005": [{"op": "discover", "pool": "all"}],
	"Z006": [{"op": "draw", "n": 1}],
	"Z008": [{"op": "buff_all", "atk": -1, "hp": -1, "side": "enemy"}],
	"Z009": [{"op": "draw", "n": 2}],
	"Z010": [{"op": "return_to_hand"}],
	"Z011": [{"op": "draw", "n": 1}],
	"Z012": [{"op": "random_five_element", "n": 3}],
	# 战吼型武器
	"BW001": [{"op": "damage_random_enemy_minion", "n": 1}],
	"FW001": [{"op": "silence_random_enemy"}],
	"RW001": [{"op": "heal_self", "n": 3}],
	"RW002": [{"op": "buff_all", "atk": 1, "hp": 1}],
	"DW001": [{"op": "adjust_random_enemy", "atk": -2}],
	"MW001": [{"op": "damage_random_enemy_minion", "n": 2}],
	"MW002": [{"op": "discover", "pool": "spell"}],
	"NW003": [{"op": "destroy_random", "cond": "legendary"}],
	"YW001": [{"op": "random_five_element", "n": 1}],
	"YW002": [{"op": "draw", "n": 2}],
	"ZW002": [{"op": "buff_strongest", "atk": 2, "hp": 2}],
}

# ── 亡语 ───────────────────────────────────────────────────
const DEATHRATTLES := {
	"N003": [{"op": "draw", "n": 1}],
	"B004": [{"op": "damage_enemy_hero", "n": 2}],
	"F002": [{"op": "damage_enemy_hero", "n": 1}],
	"F007": [{"op": "draw", "n": 1}],
	"M002": [{"op": "summon", "card": "t_xiaojiguan", "n": 1}],
	"M012": [{"op": "damage_random_enemy_minion", "n": 2}],
	"R007": [{"op": "buff_strongest", "atk": 2, "hp": 2}],
	"R012": [{"op": "summon", "card": "t_xiaozi", "n": 2}],
	"D001": [{"op": "draw", "n": 1}],
	"D012": [{"op": "buff_strongest", "atk": 3, "hp": 3}],
	"Y003": [{"op": "damage_random_enemy_minion", "n": 1}],
	"Y012": [{"op": "buff_strongest", "atk": 3, "hp": 3}],
	"Z007": [{"op": "damage_aoe", "n": 1}],
	# 武器亡语
	"BW002": [{"op": "damage_enemy_hero", "n": 2}],
}

# ── 武器佩戴（无战吼关键字的武器，装备即触发） ─────────────
const WEAPON_EQUIP := {
	"BW001": [{"op": "damage_random_enemy_minion", "n": 1}],
	"FW001": [{"op": "silence_random_enemy"}],
	"FW002": [{"op": "gain_armor", "n": 2}],
	"RW001": [{"op": "heal_self", "n": 3}],
	"RW002": [{"op": "buff_all", "atk": 1, "hp": 1}],
	"DW001": [{"op": "adjust_random_enemy", "atk": -2}],
	"MW001": [{"op": "damage_random_enemy_minion", "n": 2}],
	"MW002": [{"op": "discover", "pool": "spell"}],
	"YW001": [{"op": "random_five_element", "n": 1}],
	"YW002": [{"op": "draw", "n": 2}],
	"ZW001": [{"op": "draw", "n": 1}],
	"ZW002": [{"op": "buff_strongest", "atk": 2, "hp": 2}],
	"NW003": [{"op": "destroy_random"}],
}

# ── 学派共振：英雄与武器同门时额外生效 ─────────────────────
const WEAPON_RESONANCE := {
	"BW001": [{"op": "buff_weapon", "n": 1}],
	"BW002": [{"op": "buff_weapon", "n": 1}],
	"BW003": [{"op": "buff_weapon", "n": 1}],
	"FW001": [{"op": "buff_weapon", "n": 1}],
	"FW002": [{"op": "gain_armor", "n": 2}],
	"RW001": [{"op": "buff_weapon", "n": 1}],
	"RW002": [{"op": "buff_weapon", "n": 1}],
	"DW001": [{"op": "buff_weapon", "n": 1}],
	"DW002": [{"op": "gain_armor", "n": 2}],
	"MW001": [{"op": "buff_weapon", "n": 1}],
	"MW002": [{"op": "buff_weapon", "n": 1}],
	"YW001": [{"op": "buff_weapon", "n": 1}],
	"YW002": [{"op": "gain_armor", "n": 2}],
	"ZW001": [{"op": "buff_weapon", "n": 1}],
	"ZW002": [{"op": "buff_weapon", "n": 1}],
}

# ── 手牌连锁（两张指定卡同时在手即触发） ───────────────────
const COMBOS := [
	{
		"id": "combo_suqin_zhangyi", "cards": ["Z008", "Z009"],
		"name": "合纵连横", "ops": [{"op": "buff_all", "atk": 1, "hp": 1, "side": "all"}],
	},
	{
		"id": "combo_mozi_gongshuban", "cards": ["M008", "M009"],
		"name": "机关术", "ops": [{"op": "summon", "card": "t_jiguanjingwei", "n": 2}],
	},
	{
		"id": "combo_zouyan_gande", "cards": ["Y008", "Y009"],
		"name": "五行相生", "ops": [{"op": "random_five_element", "n": 3}],
	},
	{
		"id": "combo_sunbin_wuqi", "cards": ["B010", "B009"],
		"name": "战国双璧", "ops": [{"op": "buff_all", "keywords": ["charge"]}],
	},
	{
		"id": "combo_kongzi_laozi", "cards": ["R008", "D008"],
		"name": "儒道双修", "ops": [{"op": "draw", "n": 3}, {"op": "heal_self", "n": 4}],
	},
]


static func spell_target_kind(card_id: String) -> String:
	return str(SPELL_TARGETS.get(card_id, "none"))


static func spell_ops(card_id: String) -> Array:
	return SPELLS.get(card_id, [])


static func battlecry_ops(card_id: String) -> Array:
	return BATTLECRIES.get(card_id, [])


static func deathrattle_ops(card_id: String) -> Array:
	return DEATHRATTLES.get(card_id, [])


static func weapon_equip_ops(card_id: String) -> Array:
	return WEAPON_EQUIP.get(card_id, [])


static func weapon_resonance_ops(card_id: String) -> Array:
	return WEAPON_RESONANCE.get(card_id, [])


static var _suffix_re: RegEx = null


static func _suffix_regex() -> RegEx:
	if _suffix_re == null:
		_suffix_re = RegEx.new()
		_suffix_re.compile("_(?:summon_|copy_|ret_)?\\d+$")
	return _suffix_re


## 卡牌 id 去掉实例后缀（B001_12 / B001_summon_7 / B001_ret_3 → B001）
static func base_id(raw: String) -> String:
	var re := _suffix_regex()
	var id := raw
	while re.search(id) != null:
		id = re.sub(id, "", false)
	return id
