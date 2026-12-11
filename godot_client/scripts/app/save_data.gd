## 本地存档（Autoload: SaveData）。
##
## user:// 在桌面是文件、Web 是 IndexedDB、移动端是应用私有目录，
## 三端一套代码。只存设置与统计，牌局数据不进存档（牌局状态由 BattleEngine 持有）。
extends Node

signal changed
signal settings_changed

const PATH := "user://save.json"
const SAVE_VERSION := 1

var data: Dictionary = {}


func _ready() -> void:
	load_game()
	_apply_settings()


func _default() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"settings": {
			"locale": "",
			"sfx": 0.8,
			"music": 0.5,
			"animations": true,
			"difficulty": 1,
		},
		"progress": {
			"matches": 0,
			"wins": 0,
			"losses": 0,
			"draws": 0,
			"streak": 0,
			"best_streak": 0,
		},
		"last_hero": "",
		"owned_heroes": [],
	}


func load_game() -> void:
	data = _default()
	if not FileAccess.file_exists(PATH):
		return
	var text := FileAccess.get_file_as_string(PATH)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		_merge(data, parsed)


func save_game() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		push_warning("存档写入失败: %s" % PATH)
		return
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	changed.emit()


func _merge(base: Dictionary, incoming: Dictionary) -> void:
	for k in incoming:
		var v: Variant = incoming[k]
		if v is Dictionary and base.get(k) is Dictionary:
			_merge(base[k], v)
		else:
			base[k] = v


func _apply_settings() -> void:
	var saved_locale := str(data["settings"].get("locale", ""))
	if saved_locale != "" and Locale.SUPPORTED.has(saved_locale):
		Locale.set_locale(saved_locale)
	Locale.locale_changed.connect(_on_locale_changed)


func _on_locale_changed(new_code: String) -> void:
	data["settings"]["locale"] = new_code
	save_game()
	settings_changed.emit()


func get_setting(key: String, fallback: Variant = null) -> Variant:
	return data.get("settings", {}).get(key, fallback)


func set_setting(key: String, value: Variant) -> void:
	data["settings"][key] = value
	save_game()
	settings_changed.emit()


func progress() -> Dictionary:
	return data.get("progress", {})


func record_result(won: bool, draw: bool = false) -> void:
	var p: Dictionary = data["progress"]
	p["matches"] = int(p.get("matches", 0)) + 1
	if draw:
		p["draws"] = int(p.get("draws", 0)) + 1
	elif won:
		p["wins"] = int(p.get("wins", 0)) + 1
		p["streak"] = int(p.get("streak", 0)) + 1
		p["best_streak"] = maxi(int(p.get("best_streak", 0)), int(p["streak"]))
	else:
		p["losses"] = int(p.get("losses", 0)) + 1
		p["streak"] = 0
	save_game()


func remember_hero(hero_id: String) -> void:
	data["last_hero"] = hero_id
	save_game()


func last_hero() -> String:
	return str(data.get("last_hero", ""))
