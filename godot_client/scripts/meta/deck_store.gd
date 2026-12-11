## 卡组与卡池（Autoload: Decks）
##
## 对齐 Flutter 版 card_pool.dart + Deck 模型：
##   · 自有卡牌：Meta.collection 的键（新档自动种 14 普 + 4 稀 + 2 史诗，围绕初始英雄学派）
##   · 周试用卡牌：每周从没拥有的卡里抽 8 张，按「周序号 + 玩家」定种子，周内稳定
##   · 卡组：30 张、可命名、可按英雄保存多套，落盘 user://decks.json
## 对局开局优先用启用卡组，凑不满 30 张时回落到该英雄学派的预设卡组（保证随时能打）。
extends Node

signal changed

const SAVE_PATH := "user://decks.json"
const DECK_SIZE := 30
const TRIAL_COUNT := 8

## 新档初始卡：普通 14 / 稀有 4 / 史诗 2（与 Flutter CardPool 一致）
const STARTER_COMMON := 14
const STARTER_RARE := 4
const STARTER_EPIC := 2

var decks: Array = []
var active_id: String = ""


func _ready() -> void:
	_ensure_starter_cards()
	load_decks()


# ── 存档 ───────────────────────────────────────────────────

func load_decks() -> void:
	decks = []
	active_id = ""
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	decks = parsed.get("decks", [])
	active_id = str(parsed.get("active", ""))
	# 脏数据兜底：卡组 id 丢了就把启用项清空
	if active_id != "" and deck(active_id).is_empty():
		active_id = ""


func save_decks() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("卡组存档写入失败: %s" % SAVE_PATH)
		return
	f.store_string(JSON.stringify({"decks": decks, "active": active_id}, "  "))
	f.close()


# ── 卡池 ───────────────────────────────────────────────────

func owned_ids() -> Dictionary:
	var out := {}
	for id in Meta.collection:
		if int(Meta.collection[id]) > 0 and Database.has_card(str(id)):
			out[str(id)] = true
	return out


## 当前周的试用卡 id（随机 8 张未拥有的）
func trial_ids() -> Dictionary:
	var owned := owned_ids()
	var week := int((Time.get_unix_time_from_system() - 1704067200.0) / 604800.0)  # 2024-01-01 起算
	var rng := Rng.new(week * 7919 + 13)
	var pool: Array[String] = []
	for c in Database.all_cards():
		if not owned.has(c.base_id):
			pool.append(c.base_id)
	var out := {}
	var picked := rng.shuffled(pool)
	for i in mini(TRIAL_COUNT, picked.size()):
		out[str(picked[i])] = true
	return out


func is_owned(base_id: String) -> bool:
	return int(Meta.collection.get(base_id, 0)) > 0


func is_trial(base_id: String) -> bool:
	return trial_ids().has(base_id)


## 可用卡池（自有 + 试用），按费用升序 —— 卡组编辑器左栏就是它
func pool() -> Array[CardData]:
	var owned := owned_ids()
	var trials := trial_ids()
	var out: Array[CardData] = []
	for c in Database.all_cards():
		if owned.has(c.base_id) or trials.has(c.base_id):
			out.append(c)
	out.sort_custom(func(a: CardData, b: CardData) -> bool:
		if a.cost == b.cost:
			return a.base_id < b.base_id
		return a.cost < b.cost)
	return out


func _ensure_starter_cards() -> void:
	if not Meta.collection.is_empty():
		return
	var hero_id := SaveData.last_hero()
	var hero := Database.hero(hero_id)
	if hero == null:
		var all := Database.all_heroes()
		if all.is_empty():
			return
		hero = all[0]
	var rng := Rng.new(int(Time.get_unix_time_from_system()) & 0x7FFFFFFF)
	var owner := hero.class_id
	var picks: Array[String] = []
	for pair in [[Enums.COMMON, STARTER_COMMON], [Enums.RARE, STARTER_RARE], [Enums.EPIC, STARTER_EPIC]]:
		var rarity: int = pair[0]
		var want: int = pair[1]
		var faction: Array[String] = []
		var neutral: Array[String] = []
		for c in Database.all_cards():
			if c.rarity != rarity:
				continue
			if c.owner == owner:
				faction.append(c.base_id)
			elif c.owner == "neutral":
				neutral.append(c.base_id)
		var take := rng.shuffled(faction)
		var chosen: Array[String] = []
		for i in mini(want, take.size()):
			chosen.append(str(take[i]))
		if chosen.size() < want:
			for id in rng.shuffled(neutral):
				if chosen.size() >= want:
					break
				chosen.append(str(id))
		picks.append_array(chosen)
	for id in picks:
		Meta.collection[id] = int(Meta.collection.get(id, 0)) + 1
	Meta.stats["cardsCollected"] = Meta.collection.size()
	Meta.save_game()
	print("[Decks] 新档初始卡牌 %d 张（%s 学派）" % [picks.size(), owner])


# ── 卡组 ───────────────────────────────────────────────────

func deck(deck_id: String) -> Dictionary:
	for d in decks:
		if str(d.get("id", "")) == deck_id:
			return d
	return {}


func list_decks() -> Array:
	return decks


## 某英雄可用的卡组（含未指定英雄的通用组）
func decks_for_hero(hero_id: String) -> Array:
	var out: Array = []
	for d in decks:
		var hid := str(d.get("hero_id", ""))
		if hid == "" or hid == hero_id:
			out.append(d)
	return out


func duplicate_deck(deck_id: String, new_name: String = "") -> Dictionary:
	var src := deck(deck_id)
	if src.is_empty():
		return {}
	var name := new_name.strip_edges()
	if name == "":
		name = "%s 2" % str(src.get("name", "deck"))
	var entry := {
		"id": str(Time.get_unix_time_from_system()).replace(".", "") + str(decks.size()),
		"name": name,
		"hero_id": str(src.get("hero_id", "")),
		"cards": (src.get("cards", []) as Array).duplicate(),
		"updated": Time.get_datetime_string_from_system(),
	}
	decks.append(entry)
	save_decks()
	changed.emit()
	return entry


func active_deck() -> Dictionary:
	if active_id == "":
		return {}
	return deck(active_id)


func is_valid(d: Dictionary) -> bool:
	var cards: Array = d.get("cards", [])
	if cards.size() != DECK_SIZE:
		return false
	var owned := owned_ids()
	var trials := trial_ids()
	for id in cards:
		var bid := str(id)
		if not Database.has_card(bid):
			return false
		# 只有「自有」或「当周试用」的卡能进组：未拥有的卡即使写进存档也不算数，
		# 试用卡过期后同样失效（整组会回落到该学派的预设卡组，不会卡住开局）
		if not owned.has(bid) and not trials.has(bid):
			return false
	return true


## 保存（id 为空则新建），返回卡组字典；校验失败返回 {}
func save_deck(deck_id: String, deck_name: String, hero_id: String, card_ids: Array) -> Dictionary:
	if deck_name.strip_edges() == "":
		return {}
	if card_ids.size() != DECK_SIZE:
		return {}
	for id in card_ids:
		if not Database.has_card(str(id)):
			return {}
	var entry := {
		"id": deck_id if deck_id != "" else str(Time.get_unix_time_from_system()).replace(".", ""),
		"name": deck_name.strip_edges(),
		"hero_id": hero_id,
		"cards": card_ids.duplicate(),
		"updated": Time.get_datetime_string_from_system(),
	}
	var replaced := false
	for i in decks.size():
		if str(decks[i].get("id", "")) == entry["id"]:
			decks[i] = entry
			replaced = true
			break
	if not replaced:
		decks.append(entry)
	if active_id == "":
		active_id = str(entry["id"])
	save_decks()
	changed.emit()
	return entry


func delete_deck(deck_id: String) -> bool:
	for i in decks.size():
		if str(decks[i].get("id", "")) == deck_id:
			decks.remove_at(i)
			if active_id == deck_id:
				active_id = ""
			save_decks()
			changed.emit()
			return true
	return false


func set_active(deck_id: String) -> bool:
	if deck(deck_id).is_empty():
		return false
	active_id = deck_id
	save_decks()
	changed.emit()
	return true


## 开局用牌：优先用指定卡组（对局前选的那套），其次启用卡组，最后回落到学派预设
func cards_of(deck_id: String, class_id: String) -> Array[CardData]:
	if deck_id != "":
		var picked := deck(deck_id)
		if not picked.is_empty() and is_valid(picked):
			var picked_cards: Array[CardData] = []
			for id in picked["cards"]:
				var pc := Database.make_card(str(id))
				if pc != null:
					picked_cards.append(pc)
			if picked_cards.size() == DECK_SIZE:
				return picked_cards
	return active_cards(class_id)


func active_cards(class_id: String) -> Array[CardData]:
	var out: Array[CardData] = []
	var d := active_deck()
	if not d.is_empty() and is_valid(d):
		for id in d["cards"]:
			var c := Database.make_card(str(id))
			if c != null:
				out.append(c)
	if out.size() == DECK_SIZE:
		return out
	return Database.preset_deck(class_id)


## 卡组平均费用（界面展示「曲线重心」）
func average_cost(card_ids: Array) -> float:
	if card_ids.is_empty():
		return 0.0
	var total := 0
	for id in card_ids:
		var t := Database.template(str(id))
		if t != null:
			total += t.cost
	return float(total) / float(card_ids.size())