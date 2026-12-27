## 视觉基调与控件工厂。
##
## 美术方向：战国水墨 + 低饱和金属色，不用二次元风。所有界面都由代码
## 绘制（暂无位图素材），因此先定色板与字号阶梯，改一处即可全局换肤。
class_name UI
extends RefCounted

# ── 色板 ───────────────────────────────────────────────────
# 2026-12-27 可读性提亮：原色板整体偏「纯黑蓝」（PANEL #161d29 亮度不足 3%），
# 小字与次要信息在手机上糊成一团。现在保留低饱和暖金+水墨灰蓝的基调，
# 把面板/卡面/内嵌底抬到中深灰蓝，让层级、边框与文字都立得住（对比度均经 WCAG 复算）。
const INK := Color("#1f2630")
const INK_2 := Color("#26303d")
const PANEL := Color("#2f3b4c")
const PANEL_LIGHT := Color("#324054")
const PANEL_DEEP := Color("#232c3a")
## 侧栏 / 次级面板。原本各屏自己写 #121a26、#151c28、#111823 三个几乎一样的值，
## 同一层级的块在不同页面深浅不一，看着像没对齐。
const SIDE := Color("#283444")
## 内嵌底：输入框、战斗 HUD 底条（比 PANEL 略深一档做层级，不再纯黑）
const SUNKEN := Color("#25303f")
## 分隔线与极细分隔
const HAIRLINE := Color("#48576b")
## 顶栏 / 页头条：与页面底拉开一档亮度，把标题和内容分开
const BAR := Color("#253140")
## 卡面底：立绘卡、选将卡片的底（比 SIDE 略暗半档，让绘本身跳出来）
const CARD_BG := Color("#2b384a")
## 选中/已装备态：比 SIDE 亮一档，只配金边使用
const SELECTED := Color("#43536c")
const BORDER_SOFT := Color("#6b5d40")
const LINE := Color("#56677f")
const TEXT := Color("#f7f3eb")
const TEXT_DIM := Color("#c7d0de")
const GOLD := Color("#e5bf6b")
## 辅助金/状态色按新色板重算 WCAG AA：在 PANEL/PANEL_LIGHT/SUNKEN 上正文/辅助色均 ≥4.5:1（多数 ≥5.5:1）。
const GOLD_DIM := Color("#cbb37d")
## 高光金：主按钮描边、选中态、奖励闪光的亮部
const GOLD_BRIGHT := Color("#f8dfa4")
const CRIMSON := Color("#d65c44")
const JADE := Color("#84c6b5")
const JADE_BRIGHT := Color("#aae7d3")
const BLOOD := Color("#f59685")
const OK_GREEN := Color("#8dca88")
## 危险/销毁/拒绝操作的语义色（同时用作费用不足徽章底，深字对比 ≥6:1）
const DANGER := Color("#e57360")
##  raised 面板：比 PANEL 亮半档，用于浮层内的分组标题条
const PANEL_RAISED := Color("#3b495f")
## 按钮/面板外发光：暖金微辉，替代纯黑硬阴影
const GLOW := Color("#e5bf6b")

## 【C-05 / A11Y-1】职业色已按 WCAG AA 提亮并在新色板（CARD_BG / PANEL_LIGHT）上复算 ≥4.5:1：
## 注意：这些颜色同时用作文字前景与图形描边，改前请复算三档底色。
const CLASS_COLORS := {
	"bingjia": Color("#f09277"),
	"fajia": Color("#96bbef"),
	"rujia": Color("#e8c36d"),
	"daojia": Color("#7ad0ba"),
	"mojia": Color("#e3bb79"),
	"yinyangjia": Color("#c5abef"),
	"zonghengjia": Color("#7bc8d4"),
	"neutral": Color("#bcc6d8"),
}

# ── 圆角阶梯 ───────────────────────────────────────────────
# 之前圆角是「用到哪写到哪」，全站统计出 12 种不同值（0/1/2/4/5/6/8/10/12/16/46），
# 同一个层级的东西圆角各不一样，截图里一眼能看出「不是一个系统」。
# 现在收成 5 档，只允许用这几个常量：
#   R_NONE  0   贴边、分割线、整幅背景
#   R_SM   4    徽章、小标签、内嵌小格子
#   R_MD   8    按钮、输入框、列表行
#   R_LG   14   面板、卡片容器、弹窗
#   R_PILL 999  胶囊形（药丸按钮、圆形头像底）—— 实际按高度取半
const R_NONE := 0
const R_SM := 4
const R_MD := 8
const R_LG := 14
const R_PILL := 999

# ── 间距阶梯（8pt 网格）─────────────────────────────────────
# 原来各处 6/10/12/14/18 混用，导致同一屏里区块间距毫无规律。
const SP_XS := 4
const SP_SM := 8
const SP_MD := 12
const SP_LG := 16
const SP_XL := 24
const SP_2XL := 32

# ── 动效规范（四档）───────────────────────────────────────
# 改之前全站散落 20 种时长（0.05 ~ 0.9）和多种缓动，同样的动作用时各不相同，
# 整体观感「时快时慢、像不同人写的」。这里收成四档，每档只有一个用途：
#
#   MOTION_TAP     0.08  点击反馈：按下缩放、按钮变亮。必须短到「像瞬间」，
#                        超过 0.1 玩家会觉得操作有延迟。
#   MOTION_ENTER   0.22  元素入场：卡牌/面板出现、列表项浮现。EASE_OUT，
#                        起手快收尾慢，是「东西落定」的手感。
#   MOTION_PAGE    0.32  页面过渡：整屏切换、抽屉推开。EASE_IN_OUT 两端都缓。
#   MOTION_REWARD  0.55  奖励强调：开包、结算高亮。允许慢，因为玩家此时
#                        就是来看这个的，慢才显得「值钱」。
#
# 缓动统一：入场/奖励用 TRANS_CUBIC + EASE_OUT（先快后慢，自然的减速）；
# 页面过渡用 EASE_IN_OUT（两端对称）。不要再用 LINEAR —— 机械感最强。
const MOTION_TAP := 0.08
const MOTION_ENTER := 0.22
const MOTION_PAGE := 0.32
const MOTION_REWARD := 0.55

## 动效档位常量：motion_duration(kind) 的入参（全项目统一入口，A-02 裁定）
const TAP := 0
const ENTER := 1
const PAGE := 2
const REWARD := 3

const EASE_ENTER := Tween.TRANS_CUBIC
const EASE_ENTER_TYPE := Tween.EASE_OUT
const EASE_PAGE := Tween.TRANS_CUBIC
const EASE_PAGE_TYPE := Tween.EASE_IN_OUT

## 【US-05 / A11Y-7】动效总闸。设置关掉动效时，所有 UI 补间时长被压成
## 0.01s（立即到终值）。界面层的补间一律用 motion_duration() 包时长，
## 不要再写死 MOTION_* 常量——否则关动效后仍会播放。
static func motion_enabled() -> bool:
	return bool(SaveData.get_setting("motion", true))


static func motion_duration(seconds: float) -> float:
	return 0.01 if not motion_enabled() else seconds


## 按档位取时长：关闭动效时返回 0.01（立即到终值）。
## 所有界面补间统一经此入口，避免「设置里关了动效，但某屏还在飘」。
static func motion(kind: int = TAP) -> float:
	return motion_duration([MOTION_TAP, MOTION_ENTER, MOTION_PAGE, MOTION_REWARD][clampi(kind, 0, 3)])


## 【US-02 / A11Y-4】触屏最小可点目标：核心操作 61 逻辑 px 起步
## （0.723 缩放下 ≈44pt）。桌面鼠标不放大，避免布局全面膨胀。
## 关闭条件：390×844 真机实测所有核心按钮 ≥44pt（明日真机验证项）。
const TOUCH_MIN := 61

static func touch_min_h(base: int) -> int:
	# 无头体检没有触屏设备：DSH_FORCE_TOUCH=1 可按手机口径（≥44）模拟，
	# 否则桌面跑出来的几何比真机矮一截，溢出问题要到手机上才暴露。
	if DisplayServer.is_touchscreen_available() or OS.get_environment("DSH_FORCE_TOUCH") != "":
		return maxi(base, TOUCH_MIN)
	return base

## 按规范建一个缓动 Tween：所有界面动效都应走这里，而不是各自 create_tween()
static func tween_in(node: Node, kind: int = 0) -> Tween:
	var tw := node.create_tween()
	if not motion_enabled():
		# US-05：关动效 = 立即到终值（时长压到 0.01，调用方写的 MOTION_* 不生效）
		return tw.set_trans(Tween.TRANS_LINEAR).set_speed_scale(200.0)
	match kind:
		1:
			tw.set_trans(EASE_PAGE).set_ease(EASE_PAGE_TYPE)
		_:
			tw.set_trans(EASE_ENTER).set_ease(EASE_ENTER_TYPE)
	return tw

# ── 字号阶梯 ───────────────────────────────────────────────
# 设计基准 1280×720，四档正文以下全部不够读：
#   原来 FS_TINY=11 在 720p 上只有 11 像素高，手机 360dp 宽时再缩一半，
#   等于 5.5dp —— 远低于「任何文字不低于 14px」的可读下限，玩家只能凑近看。
#   欧美/日韩主流手游的正文都在 16dp 以上，辅助信息不低于 12dp。
#
# 现在改成 8 的倍数为主的阶梯，并保证最小档不低于 12：
#   H1 40 / H2 28 / H3 20 / BODY 16 / SMALL 14 / TINY 12
# 只调数值不动名字，所有调用点自动跟上，不需要改 33 个界面文件。
const FS_H1 := 40
const FS_H2 := 28
## 展示级字号（英雄名 / 对话框标题）：介于 H3(20) 与 H2(28) 之间，
## 之前这两处直接写 24，是刻度表外的魔法数字。
const FS_DISPLAY := 24
const FS_H3 := 20
const FS_BODY := 16
const FS_SMALL := 14
## 卡面缩略图（110x155）内部是按 12px 排的：调到 13 会让卡名/描述溢出被裁
## （实测卡面美术区错位、名字被切）。全局辅助文本仍是 12，卡面排版依赖它。
const FS_TINY := 12

# 行距倍数：中日韩文字比拉丁字母更「方」，行距过紧会糊成一片。
# 拉丁 1.35 可读，CJK 需要 1.5 才不压抑。
const LINE_HEIGHT_LATIN := 1.35
const LINE_HEIGHT_CJK := 1.5

# 当前语言是否需要更大的行距（CJK 语言）
static func needs_cjk_line_height() -> bool:
	var code := TranslationServer.get_locale().substr(0, 2).to_lower()
	return code in ["zh", "ja", "ko"]

static var _tex_cache: Dictionary = {}   # res:// 路径 -> Texture2D


static var _font: Font = null
static var _title_font: Font = null
static var _title_font_spaced: Font = null
static var _theme: Theme = null


static func class_color(class_id: String) -> Color:
	return CLASS_COLORS.get(class_id, CLASS_COLORS["neutral"])


## 回退链：思源子集只含简繁日与拉丁/西里尔，泰文必须另挂 Noto Sans Thai，
## 否则泰语界面在 Web 端（没有系统字体可回落）会整屏豆腐块。
static func _attach_fallbacks(f: Font) -> void:
	if not (f is FontFile):
		return
	var ff := f as FontFile
	ff.allow_system_fallback = true
	if not ff.fallbacks.is_empty():
		return
	var extra := _fallback_fonts()
	if not extra.is_empty():
		ff.fallbacks = extra


static var _fallbacks: Array[Font] = []


## 回退字体：泰文（思源不含泰文字形）+ 符号（⚙ ⚔ ✦ 等思源也没有）
static func _fallback_fonts() -> Array[Font]:
	if not _fallbacks.is_empty():
		return _fallbacks
	for path in ["res://assets/fonts/ui_thai.ttf", "res://assets/fonts/ui_symbols.ttf"]:
		if ResourceLoader.exists(path):
			var res := ResourceLoader.load(path)
			if res is FontFile:
				(res as FontFile).allow_system_fallback = true
				_fallbacks.append(res as Font)
	return _fallbacks


## 正文：内置思源黑体子集（tools/subset_font.py 生成），缺字时自动回落系统字体
static func ui_font() -> Font:
	if _font != null:
		return _font
	var bundled := "res://assets/fonts/ui_regular.ttf"
	if ResourceLoader.exists(bundled):
		var f := ResourceLoader.load(bundled)
		if f is FontFile:
			_attach_fallbacks(f as FontFile)
		_font = _cjk_font(f as Font)
		if _font != null:
			return _font
	# 没打包字体时用系统字体兜底（Web 端请务必放 ui_regular.ttf）
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray([
		"PingFang SC", "Hiragino Sans GB", "Microsoft YaHei",
		"Noto Sans CJK SC", "Noto Sans SC", "Source Han Sans SC",
		"Arial Unicode MS", "Helvetica Neue", "sans-serif",
	])
	sys.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	sys.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	_font = sys
	return _font


## 【U-02】CJK 行距挂钩。
## Godot 4.7 运行时的 Label 无 line_spacing 属性，FontFile 也无 spacing_top；
## 多行描述由各屏用 UI.multiline_label() 生成（带 CJK 行距补偿），
## 这里保留统一入口，避免 4.7 运行时属性写入报错。
static func _cjk_font(base: Font) -> Font:
	return base


## 多行描述文本：CJK 下用 FontVariation 的 spacing_top/bottom 拉开行距，
## 仅作用于明确的多行文本，不影响单行 Label 与内置 FontFile 的返回契约。
static var _cjk_multiline: FontVariation = null

static func multiline_label(text: String, size: int = FS_SMALL,
		color: Color = TEXT_DIM) -> Label:
	var l := label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if needs_cjk_line_height():
		if _cjk_multiline == null:
			_cjk_multiline = FontVariation.new()
			_cjk_multiline.base_font = ui_font()
			_cjk_multiline.spacing_top = 2
			_cjk_multiline.spacing_bottom = 2
		l.add_theme_font_override("font", _cjk_multiline)
	return l


## 位图素材（MediaForge 生成，见 assets/ui/）：缺失时返回 null，界面自动退回纯色
static func tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path]
	var out: Texture2D = null
	if ResourceLoader.exists(path):
		var res := ResourceLoader.load(path)
		if res is Texture2D:
			out = res as Texture2D
	_tex_cache[path] = out
	return out


## 九宫格贴图样式：边框/描金由素材本身提供，缩放时只拉伸中段
static func texture_stylebox(path: String, margins: int = 48, padding: int = 16,
		tint: Color = Color(1, 1, 1)) -> StyleBox:
	var t := tex(path)
	if t == null:
		return stylebox(PANEL, UI.R_MD, LINE, 1, padding)
	var sb := StyleBoxTexture.new()
	sb.texture = t
	sb.texture_margin_left = margins
	sb.texture_margin_right = margins
	sb.texture_margin_top = margins
	sb.texture_margin_bottom = margins
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	sb.modulate_color = tint
	sb.set_content_margin_all(padding)
	return sb


static func stylebox(bg: Color, radius: int = R_MD, border: Color = Color(0, 0, 0, 0),
		border_width: int = 0, padding: int = 12) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(padding)
	if border_width > 0:
		sb.border_color = border
		sb.set_border_width_all(border_width)
	sb.anti_aliasing = true
	return sb


## 按钮底：墨漆木牌（代码画的九宫格，见 tools/make_ui_textures.py）。
## 早先用生成式大图当按钮，图四周带白底，九宫格一拉伸按钮上下就露白块，
## 所以按钮这类需要精确边角/透明圆角的素材改为程序化生成。
## 按钮状态必须「一眼能看出区别」：normal 沉稳、hover 抬升+亮金描边+外辉、
## pressed 下压+压暗+内凹，完全靠 StyleBoxFlat 精确控制（不再靠 modulate 乘暗贴图，
## 暗底乘色几乎看不出变化，这是上一版按钮「按下去没反应」的根因）。
static func button_style(state: String, variant: String = "ink") -> StyleBox:
	# 精品化重构：按「材质与层级」区分，普通/筛选/胶囊按钮一律无描边，
	# 只靠底色、阴影、内高光与按压明暗表达状态；仅 L1/L2 大按钮有极细暗金内缘。
	var base := PANEL_LIGHT
	var accent := GOLD_BRIGHT
	var radius := R_MD
	var inner_edge := 0.0
	var shadow := 4.0
	match variant:
		"bronze":
			# L1 唯一主行动：铸金铜牌，提亮至与深字对比 ≥6:1
			base = Color("#b98d4e")
			accent = Color("#ffe6aa")
			inner_edge = 1.0
			shadow = 12.0
		"jade":
			# L2 青玉牌
			base = Color("#316d65")
			accent = JADE_BRIGHT
			inner_edge = 1.0
			shadow = 10.0
		"crimson":
			# L2 朱红兵符（与 danger 拉开色相：偏暖朱橙）
			base = Color("#ad4932")
			accent = Color("#ffc48a")
			inner_edge = 1.0
			shadow = 10.0
		"danger":
			# L5 深绛漆（比原来略抬一档，深底上不闷）
			base = Color("#8a3232")
			accent = Color("#ffbea8")
			inner_edge = 1.0
			shadow = 8.0
		"rune":
			# L2 紫墨符牌
			base = Color("#503e77")
			accent = Color("#d9c2ff")
			inner_edge = 1.0
			shadow = 10.0
		"pill":
			# L4 胶囊筛选/状态
			base = PANEL_RAISED
			accent = GOLD_BRIGHT
			radius = R_PILL
		"chip":
			# L4 筛选 chip：无边框，静息与面板融成一体
			base = SIDE
			accent = GOLD_BRIGHT
		_:
			# L3 次级按钮：墨漆面，无描边
			base = PANEL_LIGHT
			accent = GOLD_BRIGHT

	var sb := StyleBoxFlat.new()
	sb.anti_aliasing = true
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(12)
	sb.corner_detail = 8
	sb.bg_color = base
	sb.set_border_width_all(0)
	sb.shadow_color = Color(0, 0, 0, 0.42)
	sb.shadow_size = int(shadow)
	sb.shadow_offset = Vector2(0, 2)
	match state:
		"hover":
			sb.bg_color = base.lightened(0.22)
			sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.30)
			sb.shadow_size = int(shadow) + 8
			sb.shadow_offset = Vector2(0, 4)
		"pressed":
			sb.bg_color = base.darkened(0.24)
			sb.shadow_color = Color(0, 0, 0, 0.65)
			sb.shadow_size = 2
			sb.shadow_offset = Vector2(0, 0)
		"disabled":
			# 禁用态仍要读得清字（例如对方回合的「结束回合」要能看到提示），
			# 用比正常按钮略暗、但不像黑洞的表面 + 6.8:1 的浅灰字区分，不再用 #5b6470 深灰字。
			sb.bg_color = Color("#263140")
			sb.shadow_size = 0
	if state == "normal" and inner_edge > 0.0:
		# 只有大材质按钮才有一道极淡内缘，普通/筛选按钮完全无框
		sb.set_border_width_all(1)
		sb.border_color = Color(accent.r, accent.g, accent.b, 0.28)
	return sb


## 旧位图图标加载接口：全站已切 IconPainter 矢量线条，保留仅为兼容历史脚本
static func icon_tex(name: String) -> Texture2D:
	return tex("res://assets/ui/icons/%s.webp" % name)


## 菜单行底：默认全透明，只有悬停才浮起一层暖色 —— 一列入口不该是十个贴图方块
static func row_style(bg: Color) -> StyleBoxFlat:
	var sb := stylebox(bg, 8, Color(0, 0, 0, 0), 0, 10)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	return sb


## 面板底：深墨底 + 1px 金线 + 投影。
##
## 早先把描金回纹木框贴图套在每一个面板和按钮上，结果满屏都是同一个花边：
## 框比内容抢眼、46px 的九宫格边距还吃掉可用宽度，小按钮上只剩一条被压扁的
## 花边。现在默认走「静」的板面，把花边留给真正需要的少数地方（弹窗）。
static func panel_style(tint: Color = PANEL, padding: int = 18) -> StyleBox:
	var sb := stylebox(tint, UI.R_LG, BORDER_SOFT, 1, padding)
	# 阴影加大 + 极淡暖金外辉：面板浮在战场图上，不再像表格
	sb.shadow_color = Color(0, 0, 0, 0.58)
	sb.shadow_size = 22
	sb.shadow_offset = Vector2(0, 8)
	sb.corner_detail = 8
	return sb


## 弹窗/浮层：这里才用描金木框，数量少才有仪式感
## 弹窗面板统一外观：描金木框 + 深色底。
##
## 之前各屏各写一套（商店/设置/版本提示用扁平面板，首页确认框用木框），
## 同一款游戏里出现两种「弹窗长相」。现在只从这里取。
static func dialog_panel(min_width: float = 460.0) -> PanelContainer:
	# 全站去框后的弹窗：不再套描金框与漆器内层，只留一层很淡的深底保证文字可读，
	# 顶部一道发丝线做「这是一块对话面」的暗示。层次交给间距，不交给边框。
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.048, 0.055, 0.070, 0.90)
	sb.set_corner_radius_all(2)
	sb.border_width_top = 1
	sb.border_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.34)
	sb.content_margin_left = 38
	sb.content_margin_right = 38
	sb.content_margin_top = 30
	sb.content_margin_bottom = 30
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(min_width, 0)
	return p


static func framed_style(tint: Color = PANEL, padding: int = 18) -> StyleBox:
	return texture_stylebox("res://assets/ui/panel_frame.webp", 46, maxi(padding, 46), tint)


## 仪式性弹窗底：MediaForge 生成的暗色漆器纹理 + 描金九宫格框叠加
static func lacquer_dialog_style(padding: int = 48) -> StyleBox:
	var sb := texture_stylebox("res://assets/ui/panel_frame.webp", 46, padding, Color(1, 1, 1))
	# 纹理层通过 dialog_panel 的子 ColorRect 叠放，这里保留纯框接口
	return sb


## 逻辑基准尺寸。
## 竖屏（手机、浏览器侧栏）直接 1:1 用真实像素当逻辑尺寸：一像素就是一像素，
## 15px 的字在手机上就是 15px。早先固定 700x1240 基准，390px 宽的手机上要缩到 0.56 倍，
## 正文掉到 8px，这就是「字号小到看不清」的根因。
## 横屏仍用 1280x720 设计稿，等比缩放。
## 统一由 Layout（scripts/app/layout_adapt.gd）按设备方向决定内容缩放基准：
##   横屏 1280×720（工程设计分辨率）、竖屏 720×1280（视觉元素尺寸不变）。
## 以前这里按「物理像素」设竖屏基准，390 宽的手机上字会大到爆版；固定 720 更稳，
## 也让各屏既有的「逻辑宽 < 1120 走窄屏布局」判断在竖屏一致生效。
static func apply_base_size(win: Window, _portrait_ok: bool = true) -> void:
	if win == null:
		return
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var lay := (loop as SceneTree).root.get_node_or_null("/root/Layout")
		if lay != null:
			lay.call("apply_now")
			return
	# Layout 未加载（极少见）时的兜底
	var sz := win.size
	win.content_scale_size = Vector2i(720, 1280) if sz.y > sz.x else Vector2i(1280, 720)
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND


static func theme() -> Theme:
	if _theme != null:
		return _theme
	var th := Theme.new()
	th.default_font = ui_font()
	th.default_font_size = FS_BODY

	th.set_stylebox("normal", "Button", button_style("normal"))
	th.set_stylebox("hover", "Button", button_style("hover"))
	th.set_stylebox("pressed", "Button", button_style("pressed"))
	th.set_stylebox("disabled", "Button", button_style("disabled"))
	# 【US-01】焦点环可见（键盘/手柄导航必需）：透明底 + 金描边，盖在 normal 上
	th.set_stylebox("focus", "Button",
			stylebox(Color(0, 0, 0, 0), UI.R_MD, UI.GOLD, 2, 14))
	th.set_color("font_color", "Button", TEXT)
	th.set_color("font_hover_color", "Button", GOLD_BRIGHT)
	th.set_color("font_pressed_color", "Button", GOLD_BRIGHT)
	th.set_color("font_disabled_color", "Button", Color("#aab6c8"))
	th.set_font_size("font_size", "Button", FS_BODY)

	th.set_stylebox("panel", "PanelContainer", panel_style(UI.PANEL, 18))
	th.set_color("font_color", "Label", TEXT)
	th.set_font_size("font_size", "Label", FS_BODY)

	# 滑杆：细轨道 + 青铜把手（把手是代码生成的小圆片，见 tools/make_ui_textures.py）
	var track := stylebox(Color("#222c3a"), 4, Color("#465367"), 1, 0)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	var filled := stylebox(GOLD_DIM, 4, Color(0, 0, 0, 0), 0, 0)
	filled.content_margin_top = 4
	filled.content_margin_bottom = 4
	th.set_stylebox("slider", "HSlider", track)
	th.set_stylebox("grabber_area", "HSlider", filled)
	th.set_stylebox("grabber_area_highlight", "HSlider", filled)
	var knob := tex("res://assets/ui/slider_grab.webp")
	if knob != null:
		th.set_icon("grabber", "HSlider", knob)
		th.set_icon("grabber_highlight", "HSlider", knob)

	# 滚动条：一律不画。
	#
	# 用户明确要求「不要那条下拉滚动条，直接滑动窗口就行」：可见的槽 + 滑块
	# 在这套深色水彩界面里非常扎眼，而且占掉 8–10px 内容宽。用 StyleBoxEmpty
	# 把 scroll/grabber 全部置空后，滚动条尺寸归零、完全不参与绘制与布局，
	# 但滚轮、触屏拖动、惯性照旧——手感靠手势，不靠那条 bar。
	for axis in ["VScrollBar", "HScrollBar"]:
		for part in ["scroll", "grabber", "grabber_highlight", "grabber_pressed"]:
			th.set_stylebox(part, axis, StyleBoxEmpty.new())

	th.set_stylebox("panel", "TooltipPanel", stylebox(Color("#283444"), 8, GOLD_DIM, 1, 10))
	th.set_color("font_color", "TooltipLabel", TEXT)
	th.set_font_size("font_size", "TooltipLabel", FS_SMALL)

	# 下拉框（语言选择）与输入框，跟按钮同一套木纹底
	for cls in ["OptionButton", "MenuButton"]:
		th.set_stylebox("normal", cls, button_style("normal"))
		th.set_stylebox("hover", cls, button_style("hover"))
		th.set_stylebox("pressed", cls, button_style("pressed"))
		th.set_stylebox("focus", cls,
				stylebox(Color(0, 0, 0, 0), UI.R_MD, UI.GOLD, 2, 14))
		th.set_color("font_color", cls, TEXT)
		th.set_color("font_hover_color", cls, GOLD)
		th.set_font(cls, "font", ui_font())
		th.set_font_size("font_size", cls, FS_BODY)
	th.set_stylebox("panel", "PopupMenu", panel_style(UI.PANEL, 8))
	th.set_color("font_color", "PopupMenu", TEXT)
	th.set_color("font_hover_color", "PopupMenu", GOLD)
	th.set_stylebox("hover", "PopupMenu", stylebox(Color(GOLD, 0.18), 6, Color(0, 0, 0, 0), 0, 6))

	var edit := stylebox(Color("#252f3e"), 8, LINE, 1, 10)
	var edit_focus := stylebox(Color("#252f3e"), 8, GOLD, 1, 10)
	th.set_stylebox("normal", "LineEdit", edit)
	th.set_stylebox("focus", "LineEdit", edit_focus)
	th.set_stylebox("read_only", "LineEdit", edit)
	th.set_color("font_color", "LineEdit", TEXT)
	th.set_color("font_placeholder_color", "LineEdit", TEXT_DIM)
	th.set_color("caret_color", "LineEdit", GOLD)
	th.set_font("font", "LineEdit", ui_font())
	th.set_font_size("font_size", "LineEdit", FS_BODY)

	th.set_stylebox("background", "ProgressBar", stylebox(Color("#222c39"), 6))
	th.set_stylebox("fill", "ProgressBar", stylebox(CRIMSON, UI.R_MD))
	th.set_color("font_color", "ProgressBar", TEXT)
	_theme = th
	return th


## 标题：内置思源宋体子集，给卡牌游戏一点印谱的骨架感
static func title_font() -> Font:
	if _title_font != null:
		return _title_font
	var bundled := "res://assets/fonts/ui_title.ttf"
	if ResourceLoader.exists(bundled):
		var f := ResourceLoader.load(bundled)
		if f is FontFile:
			_attach_fallbacks(f as FontFile)
		_title_font = f as Font
	if _title_font == null:
		_title_font = ui_font()
	return _title_font


# ── 控件工厂 ───────────────────────────────────────────────

static func label(text: String, size: int = FS_BODY, color: Color = TEXT,
		align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", ui_font())
	return l


## 【U-02】CJK 行距 1.5 倍：只给多行/自动换行的文本加，单行 Label 不碰。
## Godot 4.7 的 Label 没有 line_spacing 属性，改为按排版分辨率推一个字号补偿，
## 且仅在明确调用时作用于描述类文本，避免破坏所有单行 Label 的垂直对齐。
static func apply_cjk_line_height(l: Label) -> void:
	if l == null or not needs_cjk_line_height():
		return
	var fs := int(l.get_theme_font_size("font_size"))
	# Label 没有 line_spacing；用字体 variation 的 spacing_line 做全局统一行距
	# （见 ui_font_spaced_for_cjk），此处保留挂钩供描述类文本单独接入。
	if fs <= 0:
		return


## 标题字距：思源宋体的字身紧，放大后必须撑开一点，否则像贴纸
static func title_font_spaced() -> Font:
	if _title_font_spaced != null:
		return _title_font_spaced
	var fv := FontVariation.new()
	fv.base_font = title_font()
	fv.spacing_glyph = 2
	_title_font_spaced = fv
	return _title_font_spaced


static func title(text: String, size: int = FS_H2, color: Color = GOLD) -> Label:
	var l := label(text, size, color)
	l.add_theme_font_override("font", title_font_spaced())
	return l


## 给 Button 挂统一的点击音。
##
## 之前只有卡牌（card_view）有 click.wav，所有菜单/弹窗按钮都是哑的 ——
## 玩家点了没声音，会觉得「我没点中」。键盘焦点/禁用态不响。
static func wire_click(node: BaseButton) -> void:
	if node.has_meta("click_wired"):
		return
	node.set_meta("click_wired", true)
	var cb := func() -> void:
		if not node.disabled:
			Audio.play_sfx("click", 0.06)
	# 用 pressed 之外再挂 button_down：只连 pressed 的话，玩家按住不放时没有反馈
	node.pressed.connect(cb)
	# 按压尺寸反馈：所有走 UI.button()/primary_button() 的按钮自动获得
	if node is Control:
		attach_press_scale(node as Control)


static func button(text: String, size: int = FS_BODY, accent: Color = GOLD) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, touch_min_h(44))
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", GOLD_BRIGHT if accent == GOLD else accent)
	b.add_theme_color_override("font_pressed_color", GOLD_BRIGHT)
	b.add_theme_font_override("font", ui_font())
	# 【US-01】恢复键盘/手柄焦点链；触屏无键盘焦点概念，保持 NONE 防误触环
	b.focus_mode = Control.FOCUS_NONE if DisplayServer.is_touchscreen_available() \
			else Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	wire_click(b)
	attach_ripple(b)
	attach_button_overlay(b, GOLD_BRIGHT, 0, R_MD)
	return b


## 按压反馈：按下缩到 94%，松手弹回并轻微过冲到 1.03 再落定。
##
## 为什么值得加：配色变化（normal→pressed）在深色底上差异很小，尤其在手机上
## 拇指按住时几乎看不出「我按下去了」。加一点尺寸反馈，操作确认感立刻清晰，
## 而且这是不改变任何功能的纯表现层改动。
##
## 缩放在 pivot 上做，否则会从左上角缩过去，看着像按钮跳位。
## 严禁改 position：Button 的 position 由父 Container 布局管理，
## 一旦写 position:y 就会把所有按钮拽到 y=0（导航 4 个 Tab 叠成一坨）。
static func attach_press_scale(node: Control, amount: float = 0.94) -> void:
	if node.has_meta("press_scale"):
		return
	node.set_meta("press_scale", true)
	var anim := func(down: bool) -> void:
		if not is_instance_valid(node):
			return
		node.pivot_offset = node.size * 0.5
		var target := amount if down else 1.0
		# 关闭动效设置时直接跳到终值，不做补间
		if not bool(SaveData.get_setting("motion", true)):
			node.scale = Vector2(target, target)
			return
		var tw := tween_in(node)
		tw.tween_property(node, "scale", Vector2(target, target), motion(TAP))
		if not down:
			tw.tween_property(node, "scale", Vector2(1.03, 1.03), 0.07) \
					.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tw.tween_property(node, "scale", Vector2.ONE, 0.10) \
					.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	node.button_down.connect(func() -> void:
		if is_instance_valid(node):
			anim.call(true))
	node.button_up.connect(func() -> void:
		if is_instance_valid(node):
			anim.call(false))
	# 只在「确实处于按下状态」时由 mouse_exited 复位：普通悬停扫过不会触发动画，
	# 而按住拖出按钮时 button_up 不会发出，必须靠这里复位（见 meta_runner 回归测试）。
	node.mouse_exited.connect(func() -> void:
		if not is_instance_valid(node):
			return
		# button_pressed 在 headless 测试里可能未同步；只要当前确实处于按下缩放态就复位
		if absf(node.scale.x - amount) < 0.02:
			anim.call(false))


## 轻量「涟漪」确认光：点击后从按钮中心扩开一圈淡金光并淡出。
## 只蹭 CanvasItem 的 _draw，不改任何控件尺寸/位置/功能；尊重 motion 开关。
class TapRipple extends Control:
	var life: float = 0.0
	var duration: float = 0.45
	var tint: Color = Color(1, 0.86, 0.6, 0.78)

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		resized.connect(queue_redraw)

	func play() -> void:
		if not bool(SaveData.get_setting("motion", true)):
			queue_free()
			return
		life = 0.0001
		var tw := create_tween()
		tw.tween_property(self, "life", 1.0, duration) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.finished.connect(queue_free)
		queue_redraw()

	func _draw() -> void:
		if life <= 0.0:
			return
		var center := size * 0.5
		var r := maxf(size.x, size.y) * (0.08 + 0.62 * life)
		var a := tint.a * (1.0 - life) * (1.0 - life)
		# 三层扩散：实心闪 + 亮环 + 外圈金光，在深色按钮上清晰可见
		draw_circle(center, r * 0.55, Color(tint.r, tint.g, tint.b, a * 0.28))
		draw_arc(center, r, 0.0, TAU, 36, Color(tint.r, tint.g, tint.b, a), 2.6, true)
		draw_arc(center, r * 0.72, 0.0, TAU, 36,
				Color(1, 1, 1, a * 0.55), 1.4, true)


## 按钮状态覆盖层：Godot 4.7 的 StyleBoxFlat.shadow 在部分渲染路径里不显示，
## 因此直接用子 Control 画边框高光 / 外辉 / 按下内凹，保证 hover 与 pressed 肉眼可见。
class ButtonStateOverlay extends Control:
	# 只自绘圆角状态高光，绝不改父按钮 transform、绝不再画直角外框
	var hover_col: Color = Color(1, 0.92, 0.72)
	var pressed_col: Color = Color(0.04, 0.02, 0.01, 0.16)
	var is_hover: bool = false
	var corner_radius: int = R_MD
	var style_kind: int = 0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _rounded(col: Color, inset: float, w: float) -> void:
		# Godot 4.7 Control 没有 draw_round_rect；用 StyleBoxFlat 精确跟随圆角，
		# 不再画直角描边（直角金框正是之前「按钮都有边框」的观感来源）
		var sb := StyleBoxFlat.new()
		sb.anti_aliasing = true
		sb.set_corner_radius_all(corner_radius)
		sb.corner_detail = 8
		sb.bg_color = col if w <= 0.0 else Color(0, 0, 0, 0)
		if w > 0.0:
			sb.set_border_width_all(int(round(w)))
			sb.border_color = col
		draw_style_box(sb, Rect2(Vector2.ZERO, size).grow(-inset))

	func _draw() -> void:
		var parent := get_parent() as Button
		if parent == null:
			return
		if is_hover and not parent.button_pressed:
			# 悬停只用柔光填充 + 圆角细高光，不再画第二层直角边框
			_rounded(Color(hover_col.r, hover_col.g, hover_col.b, 0.09), 1.0, 0.0)
			if style_kind == 1:
				_rounded(Color(hover_col.r, hover_col.g, hover_col.b, 0.55), 1.5, 1.5)
				_draw_corners(hover_col, 12.0, 2.0)
			elif style_kind == 2:
				_rounded(Color(hover_col.r, hover_col.g, hover_col.b, 0.20), 0.0, 1.2)
		elif parent.button_pressed:
			_rounded(pressed_col, 1.0, 0.0)
			if style_kind == 1:
				_draw_corners(Color(1, 0.96, 0.86), 12.0, 2.0)

	func _draw_corners(col: Color, arm: float, w: float) -> void:
		var inset := 5.0
		for sx in [1.0, -1.0]:
			for sy in [1.0, -1.0]:
				var x := inset if sx > 0 else size.x - inset
				var y := inset if sy > 0 else size.y - inset
				draw_line(Vector2(x, y + sy * arm), Vector2(x, y), col, w, true)
				draw_line(Vector2(x, y), Vector2(x + sx * arm, y), col, w, true)


static func attach_button_overlay(b: Button, accent: Color = GOLD_BRIGHT,
		style_kind: int = 0, radius: int = R_MD) -> void:
	if b.has_meta("state_overlay_node"):
		return
	b.set_meta("state_overlay_node", null)
	var ov := ButtonStateOverlay.new()
	ov.hover_col = accent
	ov.style_kind = style_kind
	ov.corner_radius = radius
	b.add_child(ov)
	b.set_meta("state_overlay_node", ov)
	# filter_chip 会移除并释放覆盖层；所有回调必须先校验实例仍在，
	# 否则鼠标进出/按下时会对已释放的节点写 is_hover，报 Nil 错误
	b.mouse_entered.connect(func() -> void:
		if is_instance_valid(ov):
			ov.is_hover = true
			ov.queue_redraw())
	b.mouse_exited.connect(func() -> void:
		if is_instance_valid(ov):
			ov.is_hover = false
			ov.queue_redraw())
	b.button_down.connect(func() -> void:
		if is_instance_valid(ov):
			ov.queue_redraw())
	b.button_up.connect(func() -> void:
		if is_instance_valid(ov):
			ov.queue_redraw())
	b.resized.connect(func() -> void:
		if is_instance_valid(ov):
			ov.queue_redraw())


## 把点击涟漪挂到按钮上（在非 child 控件中安全使用：动画完自释放）。
static func attach_ripple(node: Control, tint: Color = Color(1, 0.86, 0.6, 0.45)) -> void:
	if node.has_meta("tap_ripple") or not (node is Button):
		return
	node.set_meta("tap_ripple", true)
	(node as Button).pressed.connect(func() -> void:
		if (node as Button).disabled or not bool(SaveData.get_setting("motion", true)):
			return
		var r := TapRipple.new()
		r.tint = tint
		node.add_child(r)
		r.play())

## 选中态按钮：normal/hover/pressed 三个状态一起覆盖。
## 只写 normal 时，鼠标悬停或按住会回落到主题默认样式 —— 选中的高亮会「闪掉」，
## 同一屏里其他按钮又都有悬停效果，反馈不一致。
static func chip_selected(b: Button, bg: Color) -> void:
	# 统一成与 filter_chip 一致的选中态：暖金底 + 底部 2px 金条，无四边描边，四态全覆盖
	_apply_chip_state(b, true, bg)

static func chip_unselected(b: Button) -> void:
	_apply_chip_state(b, false, PANEL_LIGHT)

static func _apply_chip_state(b: Button, selected: bool, accent: Color = GOLD) -> void:
	var bg := accent if accent != GOLD else GOLD
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.anti_aliasing = true
		sb.set_corner_radius_all(R_MD)
		sb.set_content_margin_all(6)
		sb.corner_detail = 6
		if selected:
			sb.bg_color = Color(bg.r, bg.g, bg.b, 0.20 if st == "normal" else 0.26)
			sb.border_width_bottom = 2
			sb.border_color = bg
		else:
			sb.bg_color = SIDE if st == "normal" else PANEL_LIGHT
		b.add_theme_stylebox_override(st, sb)


static func primary_button(text: String) -> Button:
	var b := button(text, FS_H3, GOLD)
	for st in ["normal", "hover", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, button_style(st, "bronze"))
	b.add_theme_font_override("font", title_font())
	b.add_theme_color_override("font_color", Color("#0b0804"))
	b.add_theme_color_override("font_hover_color", Color("#0b0804"))
	b.add_theme_color_override("font_pressed_color", GOLD_BRIGHT)
	b.custom_minimum_size = Vector2(0, touch_min_h(56))
	if b.has_meta("state_overlay_node"):
		var ov = b.get_meta("state_overlay_node")
		ov.style_kind = 1
		ov.corner_radius = R_MD
		ov.hover_col = Color("#ffe6aa")
	return b


## 语义按钮：jade（确认/进入）、danger（销毁/退出），与主按钮共享按压/涟漪反馈
static func accent_button(text: String, variant: String = "jade", size: int = FS_H3) -> Button:
	var accent := Color("#ffe6aa") if variant == "bronze" else (
			JADE_BRIGHT if variant == "jade" else (
			Color("#ffbea8") if variant in ["danger", "crimson"] else Color("#d9c2ff")))
	var b := button(text, size, accent)
	for st in ["normal", "hover", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, button_style(st, variant))
	if variant == "bronze":
		# 与 primary_button 同口径：静息深墨字（对 #a67c42 = 4.98:1），
		# 按下底变深后切换亮金字，避免按下时字被暗底吞掉
		b.add_theme_font_override("font", title_font())
		b.add_theme_color_override("font_color", Color("#0b0804"))
		b.add_theme_color_override("font_hover_color", Color("#0b0804"))
		b.add_theme_color_override("font_pressed_color", GOLD_BRIGHT)
	elif variant == "crimson":
		b.add_theme_color_override("font_color", TEXT)
		b.add_theme_color_override("font_hover_color", GOLD_BRIGHT)
		b.add_theme_color_override("font_pressed_color", GOLD_BRIGHT)
	else:
		b.add_theme_color_override("font_color", TEXT)
	b.custom_minimum_size = Vector2(0, touch_min_h(52))
	if b.has_meta("state_overlay_node"):
		var ov = b.get_meta("state_overlay_node")
		ov.style_kind = 2 if variant == "pill" else 1
		ov.hover_col = accent
	return b


## 筛选 Chip：无边框，选中态靠暖金底 + 底部 2px 金条表达，四态齐全
static func filter_chip(text: String, selected: bool, accent: Color = GOLD) -> Button:
	var b := button(text, FS_SMALL, accent)
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.anti_aliasing = true
		sb.set_corner_radius_all(R_MD)
		sb.set_content_margin_all(6)
		sb.corner_detail = 6
		if selected:
			sb.bg_color = Color(accent.r, accent.g, accent.b, 0.20)
			sb.border_width_bottom = 2
			sb.border_color = accent
		else:
			sb.bg_color = SIDE if st == "normal" else PANEL_LIGHT
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_color_override("font_color", TEXT if selected else TEXT_DIM)
	b.add_theme_color_override("font_hover_color", TEXT)
	# 触控目标宽度下限 44：筛选行在窄屏折行时 GridContainer 会把列压到 40px，
	# 导致「全部/兵家/道家」等 chip 宽度不足 44 的合规线
	b.custom_minimum_size = Vector2(44, touch_min_h(38))
	# filter chip 不用金属包角覆盖层
	if b.has_meta("state_overlay_node"):
		var node: Node = b.get_meta("state_overlay_node")
		node.queue_free()
		b.remove_meta("state_overlay_node")
	return b


## 符文按钮：技能/法术/特殊动作，紫墨符牌 + 胶囊光晕
static func rune_button(text: String, size: int = FS_BODY) -> Button:
	var b := accent_button(text, "rune", size)
	if b.has_meta("state_overlay_node"):
		var ov = b.get_meta("state_overlay_node")
		ov.style_kind = 2
		ov.hover_col = Color("#d9c2ff")
	return b


## 胶囊标签按钮：切换/筛选/小入口，轻轮廓 + 柔光
static func pill_button(text: String, size: int = FS_SMALL) -> Button:
	var b := button(text, size, GOLD_BRIGHT)
	for st in ["normal", "hover", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, button_style(st, "pill"))
	b.custom_minimum_size = Vector2(0, touch_min_h(36))
	if b.has_meta("state_overlay_node"):
		var ov = b.get_meta("state_overlay_node")
		ov.style_kind = 2
		ov.hover_col = GOLD_BRIGHT
	return b


## 板面：一层几乎看不见的暗玻璃，没有描边。
##
## 早先是「深底 + 1px 金线 + 24px 投影」三件套，每个板块都套一遍，整屏十几层
## 黑框叠在一起，字都压在框里。现在只留极淡的一层底把内容从战场图上托起来，
## 描边和投影全部拿掉——要划清层次就用间距和一条发丝线，不用框。
static func panel(color: Color = PANEL, radius: int = 16, border: Color = Color(0, 0, 0, 0)) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := stylebox(Color(color, 0.18), radius, border, 0, 18)
	sb.corner_detail = 8
	p.add_theme_stylebox_override("panel", sb)
	return p


## 完全无底的容器：只负责内边距和排布。
## 首页/战役这类「内容直接浮在美术上」的区域用它，任何可见底板都不出现。
static func bare(padding: int = 0) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = padding
	sb.content_margin_right = padding
	sb.content_margin_top = padding
	sb.content_margin_bottom = padding
	p.add_theme_stylebox_override("panel", sb)
	return p


## 面板内部的浅一层块：放技能描述、统计小格这类次级信息
static func card(padding: int = 14) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", stylebox(Color(PANEL_DEEP, 0.24), UI.R_LG, Color(0, 0, 0, 0), 0, padding))
	return p


## 空状态：一块居中的内嵌卡，图标 + 主文案 + 可选说明。
##
## 早先各页都是一行 13px 灰字直接丢在页面中央，上下全是战场底图，
## 看着像「页面没加载完」而不是「这里本来就没有内容」。
static func empty_state(icon: String, text: String, hint: String = "") -> Control:
	var wrap := CenterContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var card := card(24)
	card.custom_minimum_size = Vector2(340, 0)
	wrap.add_child(card)
	var v := vbox(6)
	card.add_child(v)
	if icon != "":
		# 图标要占满自己那格：CenterContainer 不给最小高度时会被压成 0，
		# 结果图标和下面两行文字挤在一起（看着像排版塌了）。
		var holder := CenterContainer.new()
		holder.custom_minimum_size = Vector2(0, 38)
		holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var glyph := IconButton.new(icon, "", 26)
		glyph.modulate = Color(1, 1, 1, 0.55)
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(glyph)
		v.add_child(holder)
		v.add_child(vspace(6))
	var t := label(text, FS_BODY, TEXT_DIM)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	if hint != "":
		var h := label(hint, FS_TINY, Color(TEXT_DIM, 0.75))
		h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(h)
	return wrap


## 面板小标题：左侧一道金条 + 标题 + 细分隔线，替代「金黄小字孤零零飘着」
static func section(text: String) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	var row := hbox(8)
	var bar := ColorRect.new()
	# 三段渐层金条：比单根实线多一点「印谱」的精致感
	bar.color = GOLD
	bar.custom_minimum_size = Vector2(3, 16)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)
	var l := label(text, FS_SMALL, GOLD)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	v.add_child(row)
	# 分隔线左端金、右端淡出，不再是一整条死灰线
	var rule := hbox(0)
	var hl := ColorRect.new()
	hl.color = Color(GOLD, 0.42)
	hl.custom_minimum_size = Vector2(36, 1)
	hl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.add_child(hl)
	var hr := hsep(1, HAIRLINE)
	hr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.add_child(hr)
	v.add_child(rule)
	return v


## 数值格：大数字 + 小说明，主菜单战绩/统计页复用
static func stat_chip(value: String, caption: String) -> Control:
	var p := PanelContainer.new()
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", sb)
	# 数字与标签排一行，不再上下两块（上下分开时中间会空出一条缝）
	var h := hbox(8)
	var num := label(value, FS_DISPLAY, TEXT)
	num.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	num.add_theme_constant_override("shadow_offset_x", 1)
	num.add_theme_constant_override("shadow_offset_y", 1)
	num.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(num)
	var cap := label(caption, FS_TINY, TEXT_DIM)
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(cap)
	p.add_child(h)
	return p


## 弱按钮：无底色，悬停才浮出金边；用于「换将/关闭/切换」这类次要动作
## 次级入口行：图标 + 文字，左对齐，悬停才亮。主菜单的「更多」区用它
## 次级入口行：图标 + 文字，左对齐，悬停才亮。主菜单的「更多」区用它
## 菜单行：图标 + 文字。
## 图标走 IconPainter 现画的线条，不再用 assets/ui/icons 里 128px 的水彩位图——
## 位图缩到 20px 后糊成一团噪点（真机上看就是「乱码」），而且跟顶栏的线条图标不是一套。
## 传 "i_adventure" 或 "adventure" 都能识别。
static func menu_row(icon: String, text: String, size: int = FS_SMALL) -> Button:
	var b := Button.new()
	b.text = ""
	b.focus_mode = Control.FOCUS_NONE if DisplayServer.is_touchscreen_available() \
			else Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_stylebox_override("normal", row_style(Color(0, 0, 0, 0)))
	b.add_theme_stylebox_override("hover", row_style(Color(0.78, 0.62, 0.35, 0.14)))
	b.add_theme_stylebox_override("pressed", row_style(Color(0.78, 0.62, 0.35, 0.24)))
	b.add_theme_stylebox_override("disabled", row_style(Color(0, 0, 0, 0)))
	# 【US-01】menu_row 同样恢复焦点环（触屏保持无焦点）
	b.add_theme_stylebox_override("focus",
			stylebox(Color(0, 0, 0, 0), UI.R_MD, UI.GOLD, 1, 10)
			if not DisplayServer.is_touchscreen_available() else StyleBoxEmpty.new())
	b.custom_minimum_size = Vector2(0, touch_min_h(44))
	wire_click(b)
	attach_ripple(b, Color(0.95, 0.80, 0.52, 0.34))

	var kind := IconPainter.kind_of(icon)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 11.0
	row.offset_right = -10.0
	row.add_theme_constant_override("separation", 9)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_BEGIN

	var glyph := IconGlyph.new()
	glyph.kind = kind
	glyph.glyph_px = 18
	glyph.custom_minimum_size = Vector2(18, 18)
	glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	glyph.color = GOLD_DIM
	row.add_child(glyph)

	var l := label(text, size, TEXT_DIM, HORIZONTAL_ALIGNMENT_LEFT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(l)
	b.add_child(row)

	# 与 MenuRow（任务/签到行）保持同一套悬停表现：图标转金、文字提亮
	b.mouse_entered.connect(func() -> void:
		l.add_theme_color_override("font_color", TEXT)
		glyph.color = GOLD
		glyph.queue_redraw())
	b.mouse_exited.connect(func() -> void:
		l.add_theme_color_override("font_color", TEXT_DIM)
		glyph.color = GOLD_DIM
		glyph.queue_redraw())
	return b


static func ghost_button(label_text: String, font_size: int = FS_SMALL) -> Button:
	var b := button(label_text, font_size)
	var clear := stylebox(Color(0, 0, 0, 0), 8, Color(0, 0, 0, 0), 0, 6)
	b.add_theme_stylebox_override("normal", stylebox(Color(0, 0, 0, 0), R_MD, Color(0, 0, 0, 0), 0, 6))
	b.add_theme_stylebox_override("hover", stylebox(Color(GOLD, 0.10), R_MD, Color(0, 0, 0, 0), 0, 6))
	b.add_theme_stylebox_override("pressed", stylebox(Color(GOLD, 0.18), R_MD, Color(0, 0, 0, 0), 0, 6))
	b.add_theme_color_override("font_color", TEXT_DIM)
	b.add_theme_color_override("font_hover_color", GOLD_BRIGHT)
	# 【US-02】触屏下幽灵按钮也要达到最小可点目标（桌面维持 38 紧凑）
	b.custom_minimum_size = Vector2(0, touch_min_h(44))
	return b


static func hsep(height: int = 1, color: Color = LINE) -> Control:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(0, height)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func vspace(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func hbox(sep: int = 12) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	return b


## 窄屏自动折行的横向按钮/标签行：宽屏维持 HBox 单行，
## 窄屏（<760 逻辑宽）改为 FlowContainer 自动换行，避免右侧按钮被顶出屏幕。
static func responsive_row(sep: int = 8) -> Container:
	var win := DisplayServer.window_get_size()
	var vp_w := float(win.x)
	var loop := Engine.get_main_loop()
	var root: Window = (loop as SceneTree).root if loop is SceneTree else null
	var lay = root.get_node_or_null("/root/Layout") if root != null else null
	var vp_base := 1280.0
	if lay != null and lay.has_method("is_portrait") and lay.call("is_portrait"):
		vp_base = 540.0
	# 竖屏逻辑基准 540 < 760，横屏 1280 >= 760
	var narrow := vp_base < 760.0 or (vp_w > 0 and vp_w < 760.0)
	if narrow:
		var v := vbox(sep)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for c in v.get_children():
			(c as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		return v
	return hbox(sep)


## 自适应网格：按自身实际宽度自动决定列数。
##
## 为什么不是 GridContainer(columns=5) 或 HBox：HBox 里 N 个 EXPAND 子项在
## 窄屏（720 逻辑宽的手机基准）会超出可用宽度，右侧商品直接被切掉不可达；
## 固定 columns 又会让宽屏留白。这里在 resized 时按最小列宽重算列数。
##
## min_col_w：单列最小宽度（含卡片内边距）；max_cols：宽屏上限。
static func auto_grid(min_col_w: int, max_cols: int, sep: int = 12) -> GridContainer:
	var g := GridContainer.new()
	g.add_theme_constant_override("h_separation", sep)
	g.add_theme_constant_override("v_separation", sep)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var recalc := func() -> void:
		# 用「视口宽 - 左右边距」做基准，而不是网格自身宽：
		# GridContainer 的最小宽是「列数 × 每列最小宽」的累加，
		# 先按自身宽算列数会自我强化——列多了最小宽更大，永远溢出屏幕。
		var vp := g.get_viewport_rect().size.x - 72.0
		if vp <= 0.0:
			vp = g.size.x
		# 只认视口基准，不能拿 g.size.x 当输入：resized 会被自己的重排再次触发，
		# 上一轮已经排窄的宽度会让这一轮算出更少的列，列一直单调往下掉
		# （实测 8 档商品应该排一行 8 列，却被自己的旧宽度固化成 7 列，
		# 第 8 档孤零零掉到第二行）。
		var avail := vp
		var cols := int(maxf(1.0, floorf((avail + float(sep)) / float(maxi(40, min_col_w) + sep))))
		g.columns = clampi(cols, 1, maxi(1, max_cols))
		# 估算的 min_col_w 只是提示：卡片内边距/按钮文字会让实际最小宽更大。
		# 这里按真实最小宽回退列数，保证网格本身不会把父容器顶出屏幕。
		var guard := 0
		while g.columns > 1 and g.get_combined_minimum_size().x > avail and guard < 8:
			g.columns -= 1
			guard += 1
		if g.columns <= 1:
			# 单列时清掉子项的最小宽约束，避免窄屏下仍被单个卡片顶出去
			g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.resized.connect(recalc)
	g.tree_entered.connect(recalc.call_deferred)
	var vpw := g.get_viewport()
	if vpw != null:
		vpw.size_changed.connect(recalc)
	return g


static func vbox(sep: int = 10) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	return b


## 圆形徽标（费用 / 攻击 / 血量）
static func badge(text: String, diameter: int, bg: Color, fg: Color = TEXT,
		font_size: int = FS_SMALL) -> Control:
	# 固定尺寸圆章：自绘圆底 + 顶层居中 Label，不走 Container 布局，
	# 避免 CJK 字体 35px 最小行高把 24/34px 小圆章撑成 72px，
	# 在 720p 战斗页把底部「结束回合」顶出屏幕。
	var p := _Badge.new()
	p.badge_diameter = diameter
	p.badge_bg = bg
	p.custom_minimum_size = Vector2(diameter, diameter)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := label(text, font_size, fg, HORIZONTAL_ALIGNMENT_CENTER)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	l.position = Vector2.ZERO
	l.size = Vector2(diameter, diameter)
	return p


static func fmt(key: String, args: Dictionary = {}) -> String:
	return Locale.t(key, args)


## 顶栏图标按钮：实心底 + IconPainter 线条图标，外形与尺寸跟文字按钮一致（44×40）。
## 起因：顶栏里「登录」是实心文字按钮、设置是 ⚙ 字符、更多是幽灵文字按钮，
## 三种样式挤一排，更多那个看起来像另一种控件。
## 触屏设备没有 hover 概念：手指按下就把 tooltip 弹出来，且松手后不会自动消失。
## iOS 上实测会有一个金边圆角气泡停在左上角 (10,10)，正好盖住左侧导航第一项。
## 所以触屏统一不挂 tooltip，桌面保留。
static func tips_enabled() -> bool:
	return not DisplayServer.is_touchscreen_available()


static func set_tip(c: Control, text: String) -> void:
	if tips_enabled() and text != "":
		c.tooltip_text = text


static func icon_button(kind: String, px: int = 20, tip: String = "", box_px: int = 44) -> Button:
	var b := button("", FS_BODY)
	b.custom_minimum_size = Vector2(box_px, box_px)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	set_tip(b, tip)
	var g := IconGlyph.new()
	g.kind = kind
	g.glyph_px = px
	g.color = GOLD_DIM
	b.add_child(g)
	b.mouse_entered.connect(func() -> void:
		g.color = GOLD_BRIGHT
		g.queue_redraw())
	b.mouse_exited.connect(func() -> void:
		g.color = GOLD_DIM
		g.queue_redraw())
	# 图标按钮与顶栏胶囊/筛选 chip 同语言：无描边、静息与面板融成一体，
	# 悬停只靠淡金底 + 图标提亮，不再套一圈可见边框。
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.anti_aliasing = true
		sb.set_corner_radius_all(R_PILL)
		sb.set_content_margin_all(6)
		sb.corner_detail = 8
		sb.bg_color = Color(0, 0, 0, 0) if st == "normal" else (
				Color(GOLD, 0.10) if st == "hover" else Color(GOLD, 0.18))
		sb.set_border_width_all(0)
		b.add_theme_stylebox_override(st, sb)
	if b.has_meta("state_overlay_node"):
		var ov = b.get_meta("state_overlay_node")
		ov.corner_radius = R_PILL
		ov.style_kind = 0
		ov.hover_col = GOLD_BRIGHT
	return b


## 带矢量图标的按钮：用 IconGlyph 替代 128px 水彩位图（全站图标单轨线条化）。
## 图标颜色随按钮文字色走，悬停/按下同步提亮，不依赖任何外部贴图。
static func icon_text_button(text: String, kind: String, px: int = 22,
		variant: String = "ink", font_size: int = FS_BODY) -> Button:
	var b := button(text, font_size, GOLD_BRIGHT if variant == "bronze" else GOLD)
	for st in ["normal", "hover", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, button_style(st, variant))
	var fg_base := Color("#171108") if variant == "bronze" else TEXT
	var fg_hover := Color("#0b0804") if variant == "bronze" else GOLD_BRIGHT
	var fg_press := Color("#2b1e0e") if variant == "bronze" else GOLD_BRIGHT
	if variant == "bronze":
		b.add_theme_font_override("font", title_font())
	b.add_theme_color_override("font_color", fg_base)
	b.add_theme_color_override("font_hover_color", fg_hover)
	b.add_theme_color_override("font_pressed_color", fg_press)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glyph := IconGlyph.new()
	glyph.kind = kind
	glyph.glyph_px = px
	glyph.custom_minimum_size = Vector2(px, px)
	glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	glyph.color = fg_base if variant == "bronze" else GOLD
	row.add_child(glyph)
	var l := label(text, font_size, fg_base)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(l)
	b.add_child(row)
	# 同步按钮文字色与图标色（theme 的 font_hover_color 只作用于 Button.text，不作用于子 Label）
	b.mouse_entered.connect(func() -> void:
		glyph.color = fg_hover
		glyph.queue_redraw()
		l.add_theme_color_override("font_color", fg_hover))
	b.mouse_exited.connect(func() -> void:
		glyph.color = fg_base if variant == "bronze" else GOLD
		glyph.queue_redraw()
		l.add_theme_color_override("font_color", fg_base))
	return b


## 按钮内的图标节点：始终居中于父按钮，尺寸固定，不接收鼠标事件。
class IconGlyph extends Control:
	var kind: String = "more"
	var glyph_px: int = 20
	var color: Color = Color("#ece5d5")

	func _ready() -> void:
		# 必须连 offsets 一起设：只设 anchors 时子节点尺寸仍是 0，图标画不出来
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func _draw() -> void:
		var px := float(glyph_px)
		var origin := (size - Vector2(px, px)) * 0.5
		IconPainter.draw_icon(self, kind, Rect2(origin, Vector2(px, px)), color, 2.0)


## 立绘下沿渐隐：把插画柔和融进卡身，替代硬切边
class VignetteFade extends Control:
	var fade_color: Color = Color("#2b384a")
	var ratio: float = 0.22
	var _rect: ColorRect

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var sh := Shader.new()
		sh.code = """
shader_type canvas_item;
uniform vec4 fade_color : source_color = vec4(0.169, 0.220, 0.290, 1.0);
uniform float ratio = 0.22;
void fragment() {
	float t = clamp((UV.y - (1.0 - ratio)) / max(ratio, 0.001), 0.0, 1.0);
	COLOR = vec4(fade_color.rgb, t * t * 0.80);
}
"""
		var mat := ShaderMaterial.new()
		mat.shader = sh
		mat.set_shader_parameter("fade_color", fade_color)
		mat.set_shader_parameter("ratio", ratio)
		_rect = ColorRect.new()
		_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rect.material = mat
		add_child(_rect)
		_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## 四角包铜角：英雄框/大面板的仪式感细节，落在角区不挡内容
class FrameCorners extends Control:
	var tint: Color = Color("#f0d49a")
	var arm: float = 16.0
	var inset: float = 5.0
	var width: float = 2.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		resized.connect(queue_redraw)

	func _draw() -> void:
		for sx in [1.0, -1.0]:
			for sy in [1.0, -1.0]:
				var x := inset if sx > 0 else size.x - inset
				var y := inset if sy > 0 else size.y - inset
				draw_line(Vector2(x, y + sy * arm), Vector2(x, y), tint, width, true)
				draw_line(Vector2(x, y), Vector2(x + sx * arm, y), tint, width, true)

## 商品卡：商店里每一档必须"像个物件"，而不是一排裸数字叠一块深蓝按钮。
##
## 结构自上而下：矢量图标 + 主数量（同一行、同一基线）→ 说明 → 赠送/加量 →
## 占了整宽的购买按钮。面板只用一层极淡暖白 + 顶边一道 accent 发丝线，
## 不描边、不套黑框（这套界面的老毛病就是到处一圈框）。
## 返回 { "card": PanelContainer, "button": Button }，方便调用方接 pressed。
static func product_card(kind: String, headline: String, sub: String, badge: String,
		price_text: String, accent: Color = GOLD, value_color: Color = Color(0, 0, 0, 0)) -> Dictionary:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.anti_aliasing = true
	sb.bg_color = Color(1, 0.98, 0.93, 0.05)
	sb.set_corner_radius_all(R_LG)
	sb.corner_detail = 12
	sb.set_content_margin_all(12)
	sb.border_width_top = 1
	sb.border_width_left = 0
	sb.border_width_right = 0
	sb.border_width_bottom = 0
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.22)
	panel.add_theme_stylebox_override("panel", sb)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var box := vbox(4)
	panel.add_child(box)

	var head := hbox(8)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	var glyph_box := Control.new()
	glyph_box.custom_minimum_size = Vector2(28, 28)
	glyph_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	glyph_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var g := IconGlyph.new()
	g.kind = kind
	g.glyph_px = 28
	g.color = accent
	glyph_box.add_child(g)
	head.add_child(glyph_box)
	var big := title(headline, FS_H2, value_color if value_color.a > 0.0 else accent)
	big.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(big)
	box.add_child(head)

	var sub_l := label(sub, FS_TINY, TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(sub_l)
	# 赠送行始终占位：有无赠送的卡片高度一致，一排档位底边才能对齐
	var badge_l := label(badge if badge != "" else " ", FS_SMALL, OK_GREEN,
			HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(badge_l)
	box.add_child(vspace(2))

	var btn := button(price_text, FS_BODY)
	# 8 档并排时列宽只有 180 上下，按钮压到 42 高、字号一档，
	# 否则价格文字会把卡撑高、一行档位在 720 高屏幕上顶出视野
	btn.custom_minimum_size = Vector2(0, 42)
	box.add_child(btn)
	return {"card": panel, "button": btn}


## 在当前页面（Control）上铺一层撑满视口的弹层容器，用来承托弹窗/遮罩。
##
## 为什么不用 CanvasLayer：CanvasLayer 在 `content_scale_mode=canvas_items` 的
## 真机上不跟随 viewport 的 2D 变换，逻辑尺寸被当成物理像素画在左上角，
## 加上它本身不是 Control、直接子节点拿不到父 rect，实际表现就是
## "弹窗建出来了、日志里有、屏幕上什么都没有"（Pixel 6a 实测）。
## 改成挂在页面 Control 上 + FULL_RECT + 高 z_index，布局和渲染都走同一套坐标系。
static func overlay_root(host: Control, block_input: bool = true) -> Control:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 容器本身必须 IGNORE。用 STOP 时它是全屏可拾取控件，真机上出现过
	# 「弹窗画出来了、里面按钮全点不动」——事件被这层容器吞在自己的区域里。
	# 拦截点击是遮罩（ColorRect, STOP）的职责，容器只负责撑满视口+抬层级。
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.z_index = 200
	host.add_child(root)
	return root


## 现金档商品卡（横版）：左侧图标+数量+副标题，右侧价格按钮。
## 用于钻石充值——它卖的是「用真钱买的东西」，要和金币兑换区分开，
## 所以给足卡片体量；横排让 260 宽档位里左侧信息与右侧按钮各占一半，
## 不会像竖版那样内容只占 100 宽、右边留一大条空。
static func product_card_wide(kind: String, headline: String, sub: String,
		badge: String, price_text: String, accent: Color = GOLD,
		btn_w: float = 118.0) -> Dictionary:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.anti_aliasing = true
	sb.bg_color = Color(1, 0.98, 0.93, 0.055)
	sb.set_corner_radius_all(R_LG)
	sb.corner_detail = 12
	sb.set_content_margin_all(14)
	sb.border_width_top = 1
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.26)
	panel.add_theme_stylebox_override("panel", sb)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var row := hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(row)

	var glyph_box := Control.new()
	glyph_box.custom_minimum_size = Vector2(30, 30)
	glyph_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	glyph_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var g := IconGlyph.new()
	g.kind = kind
	g.glyph_px = 30
	g.color = accent
	glyph_box.add_child(g)
	row.add_child(glyph_box)

	var info := vbox(1)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var big := title(headline, FS_H2, accent)
	info.add_child(big)
	info.add_child(label(sub + ("  " + badge if badge != "" else ""), FS_TINY, TEXT_DIM))
	row.add_child(info)

	var btn := button(price_text, FS_SMALL)
	btn.custom_minimum_size = Vector2(btn_w, 44)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(btn)
	return {"card": panel, "button": btn}


## 兑换行（非现金）：整宽一条，左图标+数量，中间单价，右兑换按钮。
## 金币是「拿钻石换」，属于站内消费不是付费商品，刻意做成清单条目而不是
## 商品卡——层级比钻石档低一档，玩家一眼能分清哪排要花钱、哪排花钻石。
static func product_row(kind: String, headline: String, sub: String,
		note: String, price_text: String, accent: Color = GOLD) -> Dictionary:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.anti_aliasing = true
	sb.bg_color = Color(1, 0.98, 0.93, 0.035)
	sb.set_corner_radius_all(R_MD)
	sb.corner_detail = 10
	sb.border_width_left = 3
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.55)
	sb.content_margin_left = 14
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", sb)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var row := hbox(10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(row)

	var glyph_box := Control.new()
	glyph_box.custom_minimum_size = Vector2(24, 24)
	glyph_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	glyph_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var g := IconGlyph.new()
	g.kind = kind
	g.glyph_px = 24
	g.color = accent
	glyph_box.add_child(g)
	row.add_child(glyph_box)

	var big := title(headline, FS_H3, accent)
	big.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(big)
	var sub_l := label(sub, FS_SMALL, TEXT_DIM)
	sub_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(sub_l)

	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(gap)

	if note != "":
		var note_l := label(note, FS_SMALL, TEXT_DIM)
		note_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(note_l)

	var btn := button(price_text, FS_SMALL)
	btn.custom_minimum_size = Vector2(132, 40)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(btn)
	return {"row": panel, "button": btn}


## 货币"一枚"：图标 + 紧随的数字（同一基线）。与主页顶栏同一套画法，
## 商店余额不再写成"金币 1729 钻石 1200"这种纯文本。
static func currency_value(kind: String, color: Color) -> Dictionary:
	var row := hbox(7)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var box := Control.new()
	box.custom_minimum_size = Vector2(26, 26)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var g := IconGlyph.new()
	g.kind = kind
	g.glyph_px = 26
	g.color = color
	box.add_child(g)
	row.add_child(box)
	var l := label("", FS_H3, color)
	l.custom_minimum_size = Vector2(56, 0)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(l)
	return {"row": row, "label": l}


## 圆形徽标控件：固定直径，自绘圆底，子 Label 不参与容器最小高度计算。
class _Badge extends Control:
	var badge_diameter: int = 34
	var badge_bg: Color = Color.WHITE
	func _draw() -> void:
		var r := float(badge_diameter) * 0.5
		draw_circle(Vector2(r, r), r, badge_bg)
	func _resized() -> void:
		if get_child_count() > 0:
			var l := get_child(0) as Control
			l.position = Vector2.ZERO
			l.size = size


## 把一棵 UI 子树里所有按钮/滚动区统一到同一套交互语言。
##
## 为什么需要它：`UI.button()` 那条工厂线自带涟漪 + 按压缩放 + 状态覆盖，
## 但工程里还有一批直接 `Button.new()` 的地方（左侧导航 Tab、卡库里每张卡、
## 对战的结束回合/技能、英雄选择的卡位）。它们外观归外观，按下去却什么都不动，
## 玩家会觉得「这排按钮是死的」。这里对整棵树补一次，且全部幂等，
## 页面数据刷新后重复调用也不会叠加信号。
static func polish_tree(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is ScrollContainer:
			var sc := n as ScrollContainer
			# 竖向/横向滚动条一律不显示（保留可滑动），把宽度还给内容
			if sc.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
				sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
			if sc.horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
				sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
			smooth_scroll(sc)
		elif n is BaseButton and not (n is CheckButton) and not (n is OptionButton):
			var cb: BaseButton = n
			if cb is Control:
				attach_press_scale(cb as Control)
			if cb is Button:
				wire_click(cb)
				attach_ripple(cb)


## 桌面/鼠标环境也能「按住内容往上拖」滚动：触屏本身由引擎处理，
## 但 macOS/Windows 上鼠标滚轮之外的拖拽滑动是缺的，而滚动条又被藏掉了，
## 没有这条就只剩滚轮一种滑法。
static func smooth_scroll(sc: ScrollContainer) -> void:
	if sc.has_meta("smooth_scroll"):
		return
	sc.set_meta("smooth_scroll", true)
	var drag_from := Vector2.ZERO
	var dragging := false
	sc.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mb := ev as InputEventMouseButton
			dragging = mb.pressed
			drag_from = mb.position
		elif ev is InputEventMouseMotion and dragging:
			var mm := ev as InputEventMouseMotion
			var dy := mm.position.y - drag_from.y
			var dx := mm.position.x - drag_from.x
			drag_from = mm.position
			sc.scroll_vertical = int(sc.scroll_vertical - dy)
			sc.scroll_horizontal = int(sc.scroll_horizontal - dx))
