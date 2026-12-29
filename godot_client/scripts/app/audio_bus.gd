## 音频总线（Autoload: Audio）。
##
## 资源目录约定：
##   res://assets/audio/sfx/<name>.(wav|ogg)   界面/战斗音效
##   res://assets/audio/music/<name>.ogg       背景音乐与胜利/失败小段
##   res://assets/audio/voice/<hero>_intro.ogg 英雄台词，<hero>_power 技能台词，N_* 旁白
##
## 为什么资源表是「静态清单」而不是扫目录：
## 导出时 Godot 不会把源 `.wav/.ogg` 打进 pck，只打导入产物
## （`.sample` / `.oggvorbisstr`），所以线上包里
## `DirAccess.open("res://assets/audio/sfx")` 拿到的是空目录 —— 素材明明都在、
## 游戏却全程静音，而且一条报错都没有。改成
## `scripts/app/audio_manifest.gd`（tools/gen_audio_manifest.py 生成）里的固定表 +
## 显式 `load()`，导出包里才拿得到资源。改完素材记得重跑生成脚本。
##
## 目录里新加文件但忘了重跑清单时，编辑器里仍会补扫出来（`_dev_scan`），
## 只是导出包里不会有 —— 所以清单是唯一可靠来源。
extends Node

const MANIFEST := preload("res://scripts/app/audio_manifest.gd")

const SFX_DIR := "res://assets/audio/sfx"
const MUSIC_DIR := "res://assets/audio/music"
const VOICE_DIR := "res://assets/audio/voice"

## 音乐段落：切场景时同一首不重启，不同首交叉淡化 0.6s。
const DEFAULT_TRACK := "menu"
const MUSIC_FADE := 0.6

var _sfx: Dictionary = {}
var _music: Dictionary = {}
var _voice: Dictionary = {}
var _music_player: AudioStreamPlayer
var _voice_player: AudioStreamPlayer
var _voice_cache: Dictionary = {}
var _duck_tween: Tween
var _music_tween: Tween
var _current_music: String = ""
var _pending_music: String = ""
## Web 端在第一次用户手势之前，AudioContext 是 suspended 的；
## 这时开始的 BGM 会被丢掉（不是静音播放，是整段没数据）。
## 所以网页版先记下想播的曲目，第一次手势后再真正开播。
var _web_locked: bool = false
var _web_cb: JavaScriptObject = null


func _ready() -> void:
	_verify_buses()
	_music_player = AudioStreamPlayer.new()
	_music_player.bus = "Music"
	_music_player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_music_player)
	_voice_player = AudioStreamPlayer.new()
	_voice_player.bus = "SFX"
	_voice_player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_voice_player)

	_sfx = MANIFEST.SFX.duplicate()
	_music = MANIFEST.MUSIC.duplicate()
	_voice = MANIFEST.VOICE.duplicate()
	_dev_scan(SFX_DIR, _sfx)
	_dev_scan(MUSIC_DIR, _music)
	_dev_scan(VOICE_DIR, _voice)

	apply_settings()
	SaveData.settings_changed.connect(apply_settings)
	_install_web_unlock()
	print("[Audio] sfx=%d music=%d voice=%d web_locked=%s" % [
		_sfx.size(), _music.size(), _voice.size(), str(_web_locked)])
	# 自检：导出包里源路径要靠 remap 映射到导入产物（.sample/.oggvorbisstr）。
	# 这两个 false 就是「素材在、游戏静音」的直接证据，线上控制台能一眼看到。
	print("[Audio] exists click=%s menu=%s" % [
		str(ResourceLoader.exists(str(_sfx.get("click", "")))),
		str(ResourceLoader.exists(str(_music.get(DEFAULT_TRACK, ""))))])


## 编辑器/桌面调试时，把磁盘上新加但还没进清单的文件补进来。
## 导出包里这是死代码（OS.has_feature("editor") 为 false）。
func _dev_scan(dir_path: String, into: Dictionary) -> void:
	if not OS.has_feature("editor") and not OS.has_feature("pc"):
		return
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for file in dir.get_files():
		var ext := file.get_extension().to_lower()
		if ext in ["ogg", "wav", "mp3"] and not into.has(file.get_basename()):
			into[file.get_basename()] = dir_path.path_join(file)


## 总线（Master/SFX/Music）必须在
## `project.godot` 的 `audio/buses/default_bus_layout` 里声明好，
## 导出包启动时直接存在。
##
## 绝对不要在运行时 `AudioServer.add_bus()`：在 Web 导出里加完总线后
## 整条混音链会变成静音（播放器 `playing=true`、位置照样往前走，
## 但总线峰值恒为 -200dB、扬声器一点声都没有），而且不报任何错。
## 线上表现就是「素材都在、游戏全静音」，极难查。
func _verify_buses() -> void:
	for bus_name in ["SFX", "Music"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			push_error("[Audio] 缺少音频总线 %s：请检查 default_bus_layout.tres" % bus_name)


func music_enabled() -> bool:
	return float(SaveData.get_setting("music", 0.35)) > 0.001


## 音频总开关。关掉时连 click 都不响，但游戏逻辑不受影响。
func sfx_enabled() -> bool:
	return float(SaveData.get_setting("sfx", 0.8)) > 0.001


func apply_settings() -> void:
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"),
			linear_to_db(maxf(0.0001, float(SaveData.get_setting("sfx", 0.8)))))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"),
			linear_to_db(maxf(0.0001, float(SaveData.get_setting("music", 0.35)))))
	# 静音开关单独存在时（滑杆为 0）不该继续空转播放器
	if not music_enabled():
		stop_music()
	elif _music_player != null and not _music_player.playing and _current_music != "":
		play_music(_current_music)


## Web：首次用户手势后再开播（浏览器自动播放策略），并顺带把
## AudioContext 从 suspended 里拽出来 —— 引擎自己会在手势里 resume，
## 这里只负责「手势之后再把 BGM 放出去」，避免开头几十秒白播。
func _install_web_unlock() -> void:
	if not OS.has_feature("web"):
		return
	_web_locked = true
	_web_cb = JavaScriptBridge.create_callback(_on_web_gesture)
	JavaScriptBridge.eval("""
		(function () {
			if (window.__zgAudioHookInstalled) { window.__zgAudioHook = window.__zgAudioHook; return; }
			window.__zgAudioHookInstalled = true;
			window.__zgAudioHook = function () {};
			var fire = function () {
				if (window.__zgAudioFired) return;
				window.__zgAudioFired = true;
				try { if (window.__zgAudioHook) window.__zgAudioHook(); } catch (e) {}
			};
			['pointerdown', 'mousedown', 'touchend', 'keydown'].forEach(function (ev) {
				window.addEventListener(ev, fire, { once: true, capture: true, passive: true });
			});
		})();
	""")
	JavaScriptBridge.get_interface("window").__zgAudioHook = _web_cb


func _on_web_gesture(_args: Array) -> void:
	if not _web_locked:
		return
	_web_locked = false
	var track := _pending_music if _pending_music != "" else _current_music
	_pending_music = ""
	if track != "":
		var name := track
		_current_music = ""
		play_music(name)
	print("[Audio] unlock track=%s playing=%s mix=%d out_lat=%.3f" % [
		track, str(_music_player != null and _music_player.playing),
		AudioServer.get_mix_rate(), AudioServer.get_output_latency()])


## 背景音乐。传 "" 或不存在的曲名时不改变当前曲目（避免误静音）。
func play_music(name: String = DEFAULT_TRACK, fade: float = MUSIC_FADE) -> void:
	if name == "":
		return
	if _web_locked:
		_pending_music = name
		return
	if not music_enabled():
		stop_music()
		return
	var path: String = _music.get(name, "")
	if path == "":
		push_warning("[Audio] 缺少音乐 %s（清单里没有）" % name)
		return
	if _current_music == name and _music_player.playing:
		return
	var stream := load(path) as AudioStream
	if stream == null:
		push_warning("[Audio] 音乐加载失败 %s" % path)
		return
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	_current_music = name
	_swap_track(stream, fade)


## 胜利/失败这类一次性小段：停掉 BGM，在 Music 总线上放一遍不循环的段落。
## 返回 false 表示没有这条素材，调用方可以退回 play_sfx。
func play_jingle(name: String, fade: float = 0.35) -> bool:
	var path: String = _music.get(name, "")
	if path == "":
		return false
	var stream := load(path) as AudioStream
	if stream == null:
		return false
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = false
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = false
	_current_music = ""
	_swap_track(stream, fade)
	return true


func _swap_track(stream: AudioStream, fade: float) -> void:
	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	if _music_player.playing and fade > 0.01:
		_music_tween = create_tween()
		_music_tween.tween_property(_music_player, "volume_db", -40.0, fade * 0.5)
		_music_tween.tween_callback(func() -> void: _start_track(stream, fade))
	else:
		_start_track(stream, fade)


func _start_track(stream: AudioStream, fade: float) -> void:
	_music_player.stream = stream
	_music_player.volume_db = -30.0 if fade > 0.01 else 0.0
	_music_player.play()
	if fade > 0.01:
		_music_tween = create_tween()
		_music_tween.tween_property(_music_player, "volume_db", 0.0, fade) \
				.set_trans(Tween.TRANS_SINE)


func stop_music(fade: float = 0.4) -> void:
	_current_music = ""
	if _music_player == null or not _music_player.playing:
		return
	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = create_tween()
	_music_tween.tween_property(_music_player, "volume_db", -40.0, fade)
	_music_tween.tween_callback(_music_player.stop)


## 一次性音效的播放器池。早先每次点击都 new 一个 AudioStreamPlayer 再 load()
## 一个 wav（首帧有 10~20ms 的解码），快速点菜单会掉帧，也泄漏节点。
## 现在复用固定数量的播放器，超过上限就抢最早那个。
const POOL_SIZE := 8
var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _pool_next: int = 0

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
			pl.process_mode = Node.PROCESS_MODE_ALWAYS
			add_child(pl)
			_pool.append(pl)
	var out := _pool[_pool_next]
	_pool_next = (_pool_next + 1) % _pool.size()
	if out.playing:
		out.stop()
	return out


func available_sfx() -> Array:
	return _sfx.keys()


func available_music() -> Array:
	return _music.keys()


## 播放英雄台词。后一句打断前一句（台词不该叠着说），缺资源时静默。
func play_voice(hero_id: String, kind: String = "intro") -> bool:
	return play_voice_key("%s_%s" % [hero_id, kind])


## 直接按清单键播放（旁白用 N_* 前缀，例如 N_turn_you）。
func play_voice_key(key: String) -> bool:
	if not sfx_enabled():
		return false
	var path: String = _voice.get(key, "")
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
## 用户音量施加在 Music 总线上，播放器自身的 volume_db 平时就是 0，
## 所以这里必须相对 0 压，不能拿设置值当基准。
func _duck_music(duck: bool) -> void:
	if _music_player == null or not _music_player.playing:
		return
	if _duck_tween != null and _duck_tween.is_valid():
		_duck_tween.kill()
	_duck_tween = create_tween()
	_duck_tween.tween_property(_music_player, "volume_db", -6.0 if duck else 0.0, 0.25)
