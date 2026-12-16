## 启动加载器：把「开屏到能进主页」之间的真实工作拆成可计量的步骤。
##
## 进度不是按时间编的：每一步的 0..1 都来自真实 API —— 线程加载的
## `ResourceLoader.load_threaded_get_status().progress`、数据库分帧解析的
## 「已处理 / 总数」、纹理首次解码完成的个数。没做完就一定到不了 100%。
##
## 唯一的"设计手段"是限速：每帧最多推进 MAX_STEP_PER_SEC，避免 web 上资源都在
## 内存里时进度条一帧从 0 跳到 100，看不出加载过什么。卡住的步骤不会被限速掩盖。
class_name BootLoader
extends RefCounted

## 进度上限速（每秒最多推进多少 0..1）
const MAX_STEP_PER_SEC := 1.15

const FONT_PATHS := [
	"res://assets/fonts/ui_regular.ttf",
	"res://assets/fonts/ui_title.ttf",
	"res://assets/fonts/ui_symbols.ttf",
	"res://assets/fonts/ui_thai.ttf",
]

const UI_ART_PATHS := [
	"res://assets/ui/bg_battlefield.webp",
	"res://assets/ui/panel_frame.webp",
	"res://assets/ui/panel_lacquer.webp",
	"res://assets/ui/btn_bronze.webp",
	"res://assets/ui/btn_ink.webp",
	"res://assets/ui/slider_grab.webp",
]

const MENU_SCENE := "res://scenes/main_menu.tscn"

## 各步骤权重，加起来是 100（改权重记得保持总和）
const STEPS := [
	{"key": "splash.stage_theme", "weight": 6.0},
	{"key": "splash.stage_fonts", "weight": 12.0},
	{"key": "splash.stage_art", "weight": 12.0},
	{"key": "splash.stage_cards", "weight": 32.0},
	{"key": "splash.stage_heroes", "weight": 10.0},
	{"key": "splash.stage_menu", "weight": 16.0},
	{"key": "splash.stage_warmup", "weight": 12.0},
]

var _index: int = 0
var _local: float = 0.0            # 当前步骤的局部进度 0..1
var _shown: float = 0.0            # 对外展示的（限速后）总进度
var _done: bool = false
var _failed: String = ""
var _detail: String = ""

# 线程加载用
var _thread_paths: Array = []
var _thread_idx: int = 0
var _thread_started: bool = false
# 数据库分帧
var _db_started := false
var _db_total := 0
# 预热
var _warm_paths: Array = []
var _warm_idx := 0
## 同一资源最多轮询多少次仍是「加载中」就直接同步兜底。
## 有些平台（无头、部分移动端）线程加载不会推进，不兜底会永远停在某一格。
const MAX_POLLS := 24
var _polls := 0


func _init() -> void:
	_thread_paths = []


## 当前步骤的文案 key（界面自己去 Locale 取，loader 不碰 UI）
func stage_key() -> String:
	if _index >= STEPS.size():
		return "splash.stage_ready"
	return str(STEPS[_index]["key"])


## 具体在做什么，例如「卡牌 128/196」。空字符串表示没有可展示的细项
func detail() -> String:
	return _detail


func raw_progress() -> float:
	if _done:
		return 1.0
	var acc := 0.0
	for i in _index:
		acc += float(STEPS[i]["weight"])
	if _index < STEPS.size():
		acc += float(STEPS[_index]["weight"]) * clampf(_local, 0.0, 1.0)
	return clampf(acc / 100.0, 0.0, 1.0)


func progress() -> float:
	return _shown


func is_done() -> bool:
	return _done


func failed() -> String:
	return _failed


## 失败后重试：回到卡牌加载那一步重新来。
## 之前卡牌库解析失败就红字 + set_process(false) 停死，没有重试也没有放行，
## 只能刷新整页（Web）或重装（原生）。
func retry() -> void:
	if _failed == "":
		return
	_failed = ""
	_done = false
	_index = 3
	_local = 0.0
	_detail = ""
	_db_started = false
	_polls = 0
	_thread_started = false
	Database.load_error = ""


## 每帧调用：推进当前步骤，顺便把展示进度往真实进度上靠（限速）
func step(delta: float) -> void:
	if _done:
		_shown = 1.0
		return
	match _index:
		0:
			_step_theme()
		1:
			_step_threaded(FONT_PATHS, "fonts", delta)
		2:
			_step_threaded(UI_ART_PATHS, "art", delta)
		3:
			_step_cards(delta)
		4:
			_step_heroes(delta)
		5:
			_step_threaded([MENU_SCENE], "menu", delta)
		6:
			_step_warmup(delta)
	if _index >= STEPS.size():
		_done = true
		_shown = 1.0
		return
	var target := raw_progress()
	if target > _shown:
		_shown = minf(target, _shown + MAX_STEP_PER_SEC * delta)
	# 真实进度已到 1 但还没进入下一步时，允许贴上去，避免最后一格悬着
	if raw_progress() >= 1.0:
		_shown = 1.0


func _advance() -> void:
	_index += 1
	_polls = 0
	_local = 0.0
	_detail = ""
	_thread_started = false
	_thread_idx = 0


# ── 各步骤 ─────────────────────────────────────────────────

func _step_theme() -> void:
	# 主题构建是同步的，量不大但确实是首屏要用到的第一件事
	UI.theme()
	_local = 1.0
	_detail = ""
	_advance()


## 通用线程加载：一次一个路径，拿引擎给的真实 progress
func _step_threaded(paths: Array, tag: String, _delta: float = 0.0) -> void:
	if not _thread_started:
		_thread_started = true
		_thread_idx = 0
	if _thread_idx >= paths.size():
		_local = 1.0
		_advance()
		return
	var path := str(paths[_thread_idx])
	if not ResourceLoader.exists(path):
		_thread_idx += 1
		return
	if not ResourceLoader.has_cached(path):
		var err := ResourceLoader.load_threaded_request(path, "", false)
		if err != OK:
			_thread_idx += 1
			return
	var p: Array = []
	var st := ResourceLoader.load_threaded_get_status(path, p)
	var cur := 0.0
	match st:
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			if not p.is_empty():
				cur = clampf(float(p[0]), 0.0, 1.0)
			_detail = "%d/%d" % [_warm_idx, _warm_paths.size()]
			_polls += 1
			if _polls > MAX_POLLS:
				# 兜底：直接同步加载这一张，别让人卡在开屏
				ResourceLoader.load(path)
				_thread_idx += 1
				_polls = 0
				cur = 1.0
		ResourceLoader.THREAD_LOAD_LOADED:
			ResourceLoader.load_threaded_get(path)
			_thread_idx += 1
			_polls = 0
			cur = 1.0
		_:
			# 失败也跳过：一张贴图坏了不该把人卡在开屏
			_thread_idx += 1
			cur = 1.0
	_local = clampf((float(_thread_idx) + cur) / float(maxi(1, paths.size())), 0.0, 1.0)
	_detail = "%d/%d" % [_thread_idx, paths.size()]


func _step_cards(delta: float) -> void:
	if not _db_started:
		_db_started = true
		Database.load_begin()
		_db_total = int(Database.load_total())
		if Database.load_error != "":
			_failed = Database.load_error
			_local = 1.0
			_advance()
			return
	# 每帧按 delta 给预算，卡牌越多分摊到越多帧（真实工作量，不按时间假装）
	var budget := maxi(8, int(96.0 * maxf(delta, 0.008)))
	var finished := Database.load_step(budget, 1)
	var done := int(Database.load_done())
	var total := maxi(1, int(Database.load_stage_total()))
	_detail = "%d/%d" % [done, total]
	_local = float(done) / float(total)
	if finished:
		# 英雄解析完，再把立绘映射一次做完（这步很小，不值得单独一屏）
		Database.load_step(1, 4)
		_local = 1.0
		_advance()


func _step_heroes(delta: float) -> void:
	# 卡牌解析完之后才轮到这里，两段分开是为了让开屏有清晰的「先兵后将」
	var budget := maxi(4, int(64.0 * maxf(delta, 0.008)))
	var finished := Database.load_step(budget, 2)
	var counts := Database.load_counts()
	var cards := counts.x
	var done := int(Database.load_done())
	var span := maxi(1, counts.y)
	_detail = "%d/%d" % [mini(done - cards, span), span]
	_local = clampf(float(done - cards) / float(span), 0.0, 1.0)
	if finished:
		_local = 1.0
		_advance()


func _step_warmup(_delta: float) -> void:
	# 预取首屏必然要用的几张图（英雄立绘 4 张 + 卡面 10 张），把 webp 解码从主菜单挪到这里。
	# 这里刻意同步加载、一帧一张：总量小，分摊到十几帧不会卡，进度也如实反映。
	if _warm_paths.is_empty():
		_warm_paths = _warm_list()
	if _warm_idx >= _warm_paths.size():
		_local = 1.0
		_detail = ""
		_advance()
		return
	var path := str(_warm_paths[_warm_idx])
	if not ResourceLoader.has_cached(path):
		ResourceLoader.load(path)
	_warm_idx += 1
	_local = float(_warm_idx) / float(maxi(1, _warm_paths.size()))
	_detail = "%d/%d" % [_warm_idx, _warm_paths.size()]


func _warm_list() -> Array:
	var out: Array = []
	# 主菜单/卡牌库一进去就会抽到的那批：英雄立绘前 4 张 + 卡面 10 张
	var heroes := Database.all_heroes()
	for i in mini(4, heroes.size()):
		var p := Database.hero_art_path(str(heroes[i].id))
		if p != "" and ResourceLoader.exists(p):
			out.append(p)
	var cards := Database.all_cards()
	for i in mini(10, cards.size()):
		var p := Database.card_art_path(str(cards[i].base_id))
		if p != "" and ResourceLoader.exists(p):
			out.append(p)
	return out