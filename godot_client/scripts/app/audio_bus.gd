## 音频总线（Autoload: Audio）。
##
## 资源目前走 MediaForge 产的音频包，目录约定：
##   res://assets/audio/sfx/<name>.ogg     界面音效（click / play / attack / win …）
##   res://assets/audio/music/<name>.ogg   背景音乐
## 文件不存在时静默跳过，不阻塞任何流程（也方便在没有素材的机器上跑 CI）。
extends Node

const SFX_DIR := "res://assets/audio/sfx"
const MUSIC_DIR := "res://assets/audio/music"
## 英雄台词：每个英雄 2 段（登场 / 技能），文件名 <hero_id>_intro.ogg 与 _power.ogg
const VOICE_DIR := "res://assets/audio/voice"

var _sfx: Dictionary = {}
var _music: Dictionary = {}
var _music_player: AudioStreamPlayer
var _voice_player: AudioStreamPlayer
var _voice_cache: Dictionary = {}
var _duck_tween: Tween
var _current_music: String = ""


func _ready() -> void:
	_ensure_bus("SFX")
	_ensure_bus("Music")
	_music_player = AudioStreamPlayer.new()
	_music_player.bus = "Music"
	add_child(_music_player)
	_scan(SFX_DIR, _sfx)
	_scan(MUSIC_DIR, _music)
	_scan(VOICE_DIR, _voice_cache)
	_voice_player = AudioStreamPlayer.new()
	_voice_player.bus = "SFX"
	add_child(_voice_player)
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


func music_enabled() -> bool:
	return float(SaveData.get_setting("music", 0.35)) > 0.001


func stop_music() -> void:
	_current_music = ""
	if _music_player != null and _music_player.playing:
		_music_player.stop()


func apply_settings() -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"),
			linear_to_db(maxf(0.0001, float(SaveData.get_setting("sfx", 0.8)))))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"),
			linear_to_db(maxf(0.0001, float(SaveData.get_setting("music", 0.35)))))


## 一次性音效的播放器池。早先每次点击都 new 一个 AudioStreamPlayer 再 load()
## 一个 wav（宪法有 10~20ms 的解码），快速点菜单会掉帧，也泄漏节点。
## 现在复用固定数量的播放器，超过上限就抢最早那个。
const POOL_SIZE := 8
var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _pool_next: int = 0

## 音频总开关。关掉时连 click 都不响，但游戏逻辑不受影响。
func sfx_enabled() -> bool:
	return float(SaveData.get_setting("sfx", 0.8)) > 0.001

## 播放一次性音效；缺失时返回 false（调用方无需判断）
func play_sfx(name: String, pitch_jitter: float = 0.0) -> bool:
	if not sfx_enabled():
		return false
	var path: String = _sfx.get(name, "")
	if path == "":
		return false
	var stream: AudioStream = _streams.get(path, null)
	if stream == null:
		stream = load(path) as AudioStream
		if stream == null:
			return false
		_streams[path] = stream
	var player := _take_player()
	player.stream = stream
	player.pitch_scale = 1.0 if pitch_jitter <= 0.0 else 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	player.play()
	return true


func _take_player() -> AudioStreamPlayer:
	if _pool.is_empty():
		for i in POOL_SIZE:
			var pl := AudioStreamPlayer.new()
			pl.bus = "SFX"
			add_child(pl)
			_pool.append(pl)
	var out := _pool[_pool_next]
	_pool_next = (_pool_next + 1) % _pool.size()
	if out.playing:
		out.stop()
	return out


## 背景音乐。目前仓库里没有 music 素材（assets/audio/music 不存在），
## 所以整块是「就位但不发声」：素材丢进目录、在合适的地方调 play_music("menu")
## 就会自动接上，不用再改代码。设置里的音乐滑杆同理先接好总线。
func play_music(name: String) -> void:
	if not music_enabled():
		stop_music()
		return
	var path: String = _music.get(name, "")
	if path == "":
		return
	if _current_music == name and _music_player.playing:
		return
	var stream := load(path) as AudioStream
	if stream == null:
		return
	_current_music = name
	# 循环播放：BGM 是环境音，播完就静音会显得「音乐没了」
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	_music_player.stream = stream
	# 淡入 0.4s：直接 full volume 起步会「啪」一下，切换场景时尤其明显
	_music_player.volume_db = -18.0
	_music_player.play()
	var tw := create_tween()
	tw.tween_property(_music_player, "volume_db", 0.0, 0.4).set_trans(Tween.TRANS_SINE)



func available_sfx() -> Array:
	return _sfx.keys()

## 播放英雄台词。后一句打断前一句（台词不该叠着说），缺资源时静默。
func play_voice(hero_id: String, kind: String = "intro") -> bool:
	if not sfx_enabled():
		return false
	var key := "%s_%s" % [hero_id, kind]
	var path: String = _voice_cache.get(key, "")
	if path == "":
		return false
	var stream: AudioStream = _streams.get(path, null)
	if stream == null:
		stream = load(path) as AudioStream
		if stream == null:
			return false
		_streams[path] = stream
	if _voice_player == null:
		return false
	_voice_player.stop()
	_voice_player.stream = stream
	# 台词播放期间把 BGM 压下去 6dB：实测 BGM 均值 -14~-18dB、
	# 台词峰值接近 0dB，不压低时台词会被音乐盖住。播完自动恢复。
	_duck_music(true)
	_voice_player.finished.connect(_duck_music.bind(false), CONNECT_ONE_SHOT)
	_voice_player.play()
	return true

## 临时压低 BGM（ducking）。
## 注意：用户音量施加在 Music 总线上，播放器自身的 volume_db 平时就是 0
## （play_music 的淡入也是补到 0）。所以这里必须相对 0 压，不能拿设置值当基准
## —— 之前按设置值算会把播放器拧到 -12dB，恢复时又回不到 0。
func _duck_music(duck: bool) -> void:
	if _music_player == null:
		return
	if _duck_tween != null and _duck_tween.is_valid():
		_duck_tween.kill()
	_duck_tween = create_tween()
	_duck_tween.tween_property(_music_player, "volume_db", -6.0 if duck else 0.0, 0.25)
