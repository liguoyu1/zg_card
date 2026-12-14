## 多语言服务（Autoload: Locale）。
##
## 直接复用 Flutter 客户端的 assets/l10n/*.json：键名完全一致
## （card.B001.name / hero.H_B001.powerName / game.end_turn …），
## 因此两边文案永远同一份，翻译改一处即可。
extends Node

signal locale_changed(code: String)

const DIR := "res://assets/l10n"
const SUPPORTED: Array[String] = ["en", "zh", "zh_TW", "ja", "de", "es", "fr", "ru", "th", "fil", "ms"]
const FALLBACK := "en"
const LANGUAGE_LABELS := {
	"en": "English",
	"zh": "中文（简体）",
	"zh_TW": "繁體中文",
	"ja": "日本語",
	"de": "Deutsch",
	"es": "Español",
	"fr": "Français",
	"ru": "Русский",
	"th": "ไทย",
	"fil": "Filipino",
	"ms": "Bahasa Melayu",
}

var code: String = FALLBACK

var _dicts: Dictionary = {}
var _missing_keys: Dictionary = {}


func _ready() -> void:
	# 先定语言，再按语言加载词典。
	# 反过来的话 _load_all() 读的是默认值（FALLBACK=en），随后 code 改成
	# 系统语言（ja/de/…）时那份词典根本没读过，所有 t() 都回落到英文 ——
	# 表现就是「新装 + 非英文系统」启动后整屏英文。
	code = detect_system_locale()
	_load_all()
	# 玩家选过就以存档为准。SaveData 的 autoload 排在本服务之后，
	# 它的 _ready 还没跑，所以这里延后一帧再读，否则永远读到默认值。
	_apply_saved_locale.call_deferred()


func _apply_saved_locale() -> void:
	var saved := str(SaveData.get_setting("locale", ""))
	if saved != "" and SUPPORTED.has(saved) and saved != code:
		code = saved
		# 读存档这一步在 _ready 之后，切到的语言可能还没加载过
		_ensure_loaded(code)
		locale_changed.emit(code)


## 语言文件按需加载，不要一次全读。
##
## 11 种语言的 json 加起来 1.3MB，全读进内存对 Web 首屏是实打实的负担，
## 而运行时真正用到的永远只有「当前语言 + 英语兜底」两份。
## 切语言时再补读那一份即可，代价是一次很小的读取。
func _load_all() -> void:
	_ensure_loaded(code)
	_ensure_loaded(FALLBACK)

## 读一种语言（已读过就跳过）。文件不存在时静默，由 _lookup 走兜底。
func _ensure_loaded(locale_code: String) -> void:
	if _dicts.has(locale_code):
		return
	var path := DIR.path_join("%s.json" % locale_code)
	if not FileAccess.file_exists(path):
		return
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		_dicts[locale_code] = parsed


## 系统语言 → 已有文案文件。繁体中文单独一份（台/港/澳）。
func detect_system_locale() -> String:
	var raw := OS.get_locale()          # 形如 zh_CN / en_US / fil_PH
	var parts := raw.split("_")
	var lang := parts[0].to_lower()
	var region := parts[1].to_upper() if parts.size() > 1 else ""
	if lang == "zh":
		if region in ["TW", "HK", "MO"]:
			return "zh_TW"
		return "zh"
	if lang == "tl":
		return "fil"
	if SUPPORTED.has(lang):
		return lang
	return FALLBACK


func set_locale(new_code: String) -> void:
	var target := new_code if SUPPORTED.has(new_code) else FALLBACK
	SaveData.set_setting("locale", target)
	if target == code:
		return
	code = target
	_ensure_loaded(code)          # 切到的语言可能还没读过
	locale_changed.emit(code)


func next_locale() -> String:
	var idx := SUPPORTED.find(code)
	return SUPPORTED[(idx + 1) % SUPPORTED.size()]


## 翻译。args 用于 {name} 形式的占位符；fallback 是数据里自带的中文原名。
func t(key: String, args: Dictionary = {}, fallback: String = "") -> String:
	var text := _lookup(code, key)
	if text == "":
		text = _lookup(FALLBACK, key)
	if text == "":
		_missing_keys[key] = true
		var an := get_node_or_null("/root/Analytics")
		if an != null:
			an.track_l10n_miss(key)
		if fallback != "":
			return fallback
		return key.get_slice(".", key.get_slice_count(".") - 1)
	for k in args:
		text = text.replace("{%s}" % k, str(args[k]))
	return text


func _lookup(locale_code: String, key: String) -> String:
	var d: Dictionary = _dicts.get(locale_code, {})
	var v: Variant = d.get(key, "")
	return str(v) if v != null else ""


func missing_keys() -> Array:
	return _missing_keys.keys()


# ── 数据型文案（卡牌 / 英雄）────────────────────────────────

func card_name(card: CardData) -> String:
	if card == null:
		return ""
	return t("card.%s.name" % card.base_id, {}, card.name)


func card_desc(card: CardData) -> String:
	if card == null:
		return ""
	return t("card.%s.description" % card.base_id, {}, card.description)


func card_flavor(card: CardData) -> String:
	if card == null:
		return ""
	return t("card.%s.flavor" % card.base_id, {}, card.flavor)


func hero_name(hero: HeroData) -> String:
	if hero == null:
		return ""
	return t("hero.%s.name" % hero.id, {}, hero.name)


func hero_power_name(hero: HeroData) -> String:
	if hero == null:
		return ""
	return t("hero.%s.powerName" % hero.id, {}, hero.power_name)


func hero_power_desc(hero: HeroData) -> String:
	if hero == null:
		return ""
	return t("hero.%s.powerDesc" % hero.id, {}, hero.power_desc)


func hero_kingdom(hero: HeroData) -> String:
	if hero == null:
		return ""
	return t("hero.%s.kingdom" % hero.id, {}, hero.kingdom)


func class_name_of(class_id: String) -> String:
	return t("owner.%s" % class_id, {}, class_id.capitalize())


func rarity_name(rarity: int) -> String:
	match rarity:
		Enums.RARE:
			return t("rarity.rare", {}, "Rare")
		Enums.EPIC:
			return t("rarity.epic", {}, "Epic")
		Enums.LEGENDARY:
			return t("rarity.legendary", {}, "Legendary")
		_:
			return t("rarity.common", {}, "Common")


func keyword_name(key: String) -> String:
	return t("keyword.%s" % key, {}, BattleRules.keyword_label(key).capitalize())
