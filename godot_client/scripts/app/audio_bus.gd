## 音频总线（Autoload: Audio）。
##
## 资源目前走 MediaForge 产的音频包，目录约定：
##   res://assets/audio/sfx/<name>.ogg     界面音效（click / play / attack / win …）
##   res://assets/audio/music/<name>.ogg   背景音乐
## 文件不存在时静默跳过，不阻塞任何流程（也方便在没有素材的机器上跑 CI）。
extends Node

const SFX_DIR := "res://assets/audio/sfx"
const MUSIC_DIR := "res://assets/audio/music"

var _sfx: Dictionary = {}
var _music: Dictionary = {}
var _music_player: AudioStreamPlayer
var _current_music: String = ""


func _ready() -> void:
	_ensure_bus("SFX")
	_ensure_bus("Music")
	_music_player = AudioStreamPlayer.new()
	_music_player.bus = "Music"
	add_child(_music_player)
	_scan(SFX_DIR, _sfx)
	_scan(MUSIC_DIR, _music)
	apply_settings()
	SaveData.settings_changed.connect(apply_settings)


func _ensure_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) != -1:
		return
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")


func _scan(dir_path: String, into: Dictionary) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for file in dir.get_files():
		var ext := file.get_extension().to_lower()
		if ext in ["ogg", "wav", "mp3"]:
			into[file.get_basename()] = dir_path.path_join(file)


func apply_settings() -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"),
			linear_to_db(maxf(0.0001, float(SaveData.get_setting("sfx", 0.8)))))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"),
			linear_to_db(maxf(0.0001, float(SaveData.get_setting("music", 0.5)))))


## 播放一次性音效；缺失时返回 false（调用方无需判断）
func play_sfx(name: String, pitch_jitter: float = 0.0) -> bool:
	var path: String = _sfx.get(name, "")
	if path == "":
		return false
	var stream := load(path) as AudioStream
	if stream == null:
		return false
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = "SFX"
	if pitch_jitter > 0.0:
		player.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
	return true


func play_music(name: String) -> void:
	var path: String = _music.get(name, "")
	if path == "":
		return
	if _current_music == name and _music_player.playing:
		return
	var stream := load(path) as AudioStream
	if stream == null:
		return
	_current_music = name
	_music_player.stream = stream
	_music_player.play()


func stop_music() -> void:
	_current_music = ""
	_music_player.stop()


func available_sfx() -> Array:
	return _sfx.keys()
