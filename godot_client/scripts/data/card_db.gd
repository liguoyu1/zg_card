## 卡牌 / 英雄数据库（Autoload: Database）。
##
## 数据来自 tools/export_data.py 从 Flutter 客户端导出的 assets/data/*.json。
## 对外只发克隆体（make_card），避免界面或对局改坏了模板数据。
extends Node

const CARDS_PATH := "res://assets/data/cards.json"
const HEROES_PATH := "res://assets/data/heroes.json"
const IMAGES_PATH := "res://assets/data/card_images.json"
const ART_ROOT := "res://assets/art/"

var _card_templates: Dictionary = {}      # base_id -> CardData（只读模板）
var _card_order: Array[String] = []
var _heroes: Dictionary = {}              # id -> HeroData
var _hero_order: Array[String] = []
var load_error: String = ""

var _image_map: Dictionary = {}           # base_id -> "minions/xxx.webp"
var _hero_image_map: Dictionary = {}      # hero_id -> "heroes/xxx.webp"
var _tex_cache: Dictionary = {}           # 相对路径 -> Texture2D


func _ready() -> void:
	_load()


## 一次性全量加载：给测试与非启动路径用（等价于 begin + 循环 step + finish）
func _load() -> void:
	load_begin()
	while not load_step(512):
		pass


# ── 分帧加载：启动屏要靠它拿到「真实进度」，不是编一个假百分比 ──────────

var _stage: int = 0            # 0 未开始 / 1 卡牌 / 2 英雄 / 3 立绘映射 / 4 完成
var _raw_cards: Array = []
var _raw_heroes: Array = []
var _idx: int = 0


func load_begin() -> void:
	_card_templates.clear()
	_card_order.clear()
	_heroes.clear()
	_hero_order.clear()
	load_error = ""
	_idx = 0
	_stage = 1

	var cards_raw := _read_json(CARDS_PATH)
	if cards_raw.is_empty():
		load_error = "无法读取 %s" % CARDS_PATH
		push_error(load_error)
		_stage = 4
		return
	_raw_cards = cards_raw.get("cards", [])

	var heroes_raw := _read_json(HEROES_PATH)
	if heroes_raw.is_empty():
		load_error = "无法读取 %s" % HEROES_PATH
		push_error(load_error)
		_stage = 4
		return
	_raw_heroes = heroes_raw.get("heroes", [])


## 本阶段总工作量（卡牌 + 英雄 + 一次立绘映射），进度条按它算百分比
func load_total() -> int:
	return _raw_cards.size() + _raw_heroes.size() + 1


## 当前阶段：1 卡牌 / 2 英雄 / 3 立绘映射 / 4 完成
func load_stage() -> int:
	return _stage


## 当前阶段结束时的累计工作量（用来算这一段的百分比）
func load_stage_total() -> int:
	match _stage:
		1:
			return _raw_cards.size()
		2:
			return _raw_cards.size() + _raw_heroes.size()
		_:
			return _raw_cards.size() + _raw_heroes.size() + 1


## 卡牌数量与英雄数量（界面显示「x/y」用）
func load_counts() -> Vector2i:
	return Vector2i(_raw_cards.size(), _raw_heroes.size())


## 立绘相对路径（启动预热要用，避免再去猜目录）
func card_art_path(base_id: String) -> String:
	var rel := str(_image_map.get(base_id, ""))
	return ART_ROOT + rel if rel != "" else ""


func hero_art_path(hero_id: String) -> String:
	var rel := str(_hero_image_map.get(hero_id, ""))
	return ART_ROOT + rel if rel != "" else ""


## 已处理的工作量
func load_done() -> int:
	match _stage:
		1:
			return _idx
		2:
			return _raw_cards.size() + _idx
		3, 4:
			return _raw_cards.size() + _raw_heroes.size()
		_:
			return 0
	return 0


## 处理 budget 个条目；max_stage 用于「先只做卡牌，再单独做英雄」的分段展示。
## 返回 true 表示推进到了 max_stage 允许的终点。
func load_step(budget: int, max_stage: int = 4) -> bool:
	if _stage == 4:
		return true
	var n := 0
	while n < budget:
		if _stage == 1:
			if _idx >= _raw_cards.size():
				if max_stage <= 1:
					return true
				_idx = 0
				_stage = 2
				continue
			var card := CardData.from_dict(_raw_cards[_idx])
			_card_templates[card.base_id] = card
			_card_order.append(card.base_id)
			_idx += 1
			n += 1
		elif _stage == 2:
			if _idx >= _raw_heroes.size():
				if max_stage <= 2:
					return true
				_idx = 0
				_stage = 3
				continue
			var hero := HeroData.from_dict(_raw_heroes[_idx])
			_heroes[hero.id] = hero
			_hero_order.append(hero.id)
			_idx += 1
			n += 1
		elif _stage == 3:
			if max_stage <= 3:
				return true
			_load_images()
			_stage = 4
			return true
		else:
			return true
	return _stage == 4


## 立绘映射：与 Flutter 的 card_image_service.dart 同一份表（tools/export_assets.py 生成）
func _load_images() -> void:
	_image_map.clear()
	_hero_image_map.clear()
	var raw := _read_json(IMAGES_PATH)
	for key in ["_minionImageMap", "_spellImageMap", "_weaponImageMap"]:
		var group: Dictionary = raw.get(key, {})
		for cid in group:
			var folder := "minions"
			if key == "_spellImageMap":
				folder = "spells"
			elif key == "_weaponImageMap":
				folder = "weapons"
			_image_map[str(cid)] = "%s/%s" % [folder, str(group[cid])]
	var heroes: Dictionary = raw.get("_heroImageMap", {})
	for hid in heroes:
		_hero_image_map[str(hid)] = "heroes/%s" % str(heroes[hid])


func card_texture(base_id: String) -> Texture2D:
	var rel := str(_image_map.get(base_id, ""))
	return _texture(rel)


func hero_texture(hero_id: String) -> Texture2D:
	var rel := str(_hero_image_map.get(hero_id, ""))
	return _texture(rel)


## 抠好的透明底立绘（assets/art/heroes_cut/<stem>.webp，由
## tools/cut_hero_portraits.py 批量生成）。缺文件时回落到带背景的原图，
## 保证新加的立绘不会因为还没抠图就变成空白。
func hero_cut_texture(hero_id: String) -> Texture2D:
	var rel := str(_hero_image_map.get(hero_id, ""))
	if rel == "":
		return null
	var cut := "heroes_cut/%s" % rel.get_file()
	if ResourceLoader.exists(ART_ROOT + cut):
		return _texture(cut)
	return _texture(rel)


## 玩家头像用的圆形小图（assets/art/avatars/<立绘文件名>.png，由同一批立绘
## 裁头肩 + 圆遮罩预生成）。头像选择器和顶栏头像章都走这里，保证只有一份缓存。
func hero_avatar_texture(hero_id: String) -> Texture2D:
	var rel := str(_hero_image_map.get(hero_id, ""))
	if rel == "":
		return null
	var stem := rel.get_file().get_basename()
	return _texture("avatars/%s.png" % stem)


## 英雄显示名（读本地化表 hero.<ID>.name，缺键时退回数据表里的中文名）
func hero_display_name(hero_id: String) -> String:
	var key := "hero.%s.name" % hero_id
	var fallback := hero_id
	var hd = _heroes.get(hero_id, null)
	if hd != null:
		fallback = hd.name
	return Locale.t(key, {}, fallback)


func has_card_art(base_id: String) -> bool:
	return _image_map.has(base_id)


## 后台分帧预热立绘：每帧只 load 一张，菜单空闲时悄悄把英雄图灌进缓存。
## 没有这一步，第一次进选将页要同步解 ~21 张 webp，实测冷 497ms、热 28ms，
## 玩家看到的是点「对战」后近半秒的白屏。预热完与二次构建一样快。
func warm_textures_async() -> void:
	if _warming:
		return
	_warming = true
	_warm_next.call_deferred()


var _warming := false
var _warm_queue: Array = []

func _warm_next() -> void:
	if _warm_queue.is_empty():
		# 数据表在 autoload _ready 里已同步加载完，这里只剩贴图
		# 首页英雄台先要 3 张抠图，排在最前面，避免首屏人物空一拍才出现
		for rel in _hero_image_map.values():
			_warm_queue.append("heroes_cut/%s" % str(rel).get_file())
		_warm_queue.append_array(_hero_image_map.values())
		_warm_queue.append_array(_image_map.values())
		if _warm_queue.is_empty():
			_warming = false
			return
	var rel: String = _warm_queue.pop_front()
	_texture(rel)
	# 每帧一张：单张解压约 20ms，摊开进行帧里，菜单不卡顿
	get_tree().process_frame.connect(_warm_next, CONNECT_ONE_SHOT)


func _texture(rel: String) -> Texture2D:
	if rel == "":
		return null
	if _tex_cache.has(rel):
		return _tex_cache[rel]
	var path := ART_ROOT + rel
	if not ResourceLoader.exists(path):
		_tex_cache[rel] = null
		return null
	var tex := ResourceLoader.load(path) as Texture2D
	_tex_cache[rel] = tex
	return tex


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed
	return {}


# ── 卡牌 ───────────────────────────────────────────────────

func has_card(base_id: String) -> bool:
	return _card_templates.has(base_id)


## 取一张可安全修改的卡牌副本
func make_card(base_id: String) -> CardData:
	var tmpl: CardData = _card_templates.get(base_id)
	if tmpl == null:
		push_warning("未知卡牌 id: %s" % base_id)
		return null
	var c: CardData = tmpl.clone()
	c.uid = base_id
	return c


func template(base_id: String) -> CardData:
	return _card_templates.get(base_id)


func all_cards() -> Array[CardData]:
	var out: Array[CardData] = []
	for id in _card_order:
		out.append(_card_templates[id])
	return out


func cards_by_owner(owner: String) -> Array[CardData]:
	var out: Array[CardData] = []
	for id in _card_order:
		var c: CardData = _card_templates[id]
		if c.owner == owner:
			out.append(c)
	return out


func discover_pool(kind: String) -> Array[CardData]:
	var out: Array[CardData] = []
	for id in _card_order:
		var c: CardData = _card_templates[id]
		if kind == "spell" and c.type != Enums.SPELL:
			continue
		if c.cost > 8:
			continue
		out.append(c)
	return out


## 预设卡组（30 张）：15 张本门 + 15 张中立，与 Flutter 版一致
func preset_deck(owner: String) -> Array[CardData]:
	var deck: Array[CardData] = []
	var exclusive := cards_by_owner(owner)
	var neutral := cards_by_owner("neutral")
	for i in mini(15, exclusive.size()):
		deck.append(_fresh(exclusive[i]))
	for i in mini(15, neutral.size()):
		deck.append(_fresh(neutral[i]))
	# 不足 30 张时用中立牌补齐（新学派牌池没填满的兜底）
	var idx := 0
	while deck.size() < 30 and not neutral.is_empty():
		deck.append(_fresh(neutral[idx % neutral.size()]))
		idx += 1
	return deck


func _fresh(tmpl: CardData) -> CardData:
	var c := tmpl.clone()
	c.uid = tmpl.base_id
	return c


# ── 英雄 ───────────────────────────────────────────────────

func all_heroes() -> Array[HeroData]:
	var out: Array[HeroData] = []
	for id in _hero_order:
		out.append(_heroes[id])
	return out


func hero(hero_id: String) -> HeroData:
	return _heroes.get(hero_id)


func heroes_for_class(class_id: String) -> Array[HeroData]:
	var out: Array[HeroData] = []
	for id in _hero_order:
		var h: HeroData = _heroes[id]
		if h.class_id == class_id:
			out.append(h)
	return out


func class_ids() -> Array[String]:
	var seen := {}
	var out: Array[String] = []
	for id in _hero_order:
		var c: String = _heroes[id].class_id
		if not seen.has(c):
			seen[c] = true
			out.append(c)
	return out


func is_ready() -> bool:
	return not _card_templates.is_empty() and not _heroes.is_empty()
