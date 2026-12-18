## 视觉基调与控件工厂。
##
## 美术方向：战国水墨 + 低饱和金属色，不用二次元风。所有界面都由代码
## 绘制（暂无位图素材），因此先定色板与字号阶梯，改一处即可全局换肤。
class_name UI
extends RefCounted

# ── 色板 ───────────────────────────────────────────────────
const INK := Color("#0b0e14")
const INK_2 := Color("#111722")
const PANEL := Color("#161d29")
const PANEL_LIGHT := Color("#1e2735")
const PANEL_DEEP := Color("#0e131b")
## 侧栏 / 次级面板。原本各屏自己写 #121a26、#151c28、#111823 三个几乎一样的值，
## 同一层级的块在不同页面深浅不一，看着像没对齐。
const SIDE := Color("#121a26")
## 最深内嵌：输入框、战斗 HUD 底条。原 #0d121b / #0d131c
const SUNKEN := Color("#0d131c")
## 分隔线与极细分隔。原 #242b38 散落在各处
const HAIRLINE := Color("#242b38")
## 顶栏 / 页头压暗条：比页面底略亮一档，用来把标题和内容分开
const BAR := Color("#111822")
## 卡面底：立绘卡、选将卡片的底（比 SIDE 更暗，让绘本身跳出来）
const CARD_BG := Color("#131a25")
## 选中/已装备态：比 SIDE 亮一档，只配金边使用
const SELECTED := Color("#18202c")
const BORDER_SOFT := Color("#3a3324")
const LINE := Color("#2c3648")
const TEXT := Color("#ece5d5")
const TEXT_DIM := Color("#8e98a8")
const GOLD := Color("#c8a45c")
## 以下三个颜色按 WCAG AA 校正过：原本在 PANEL_LIGHT(#1e2735) 上
## BLOOD 只有 3.0:1、JADE 3.0、GOLD_DIM 3.3，小字号（12~14px）读不清。
## 保持色相，提亮到 >=4.6:1（实测 4.63 / 4.69 / 4.63）。
const GOLD_DIM := Color("#9f8d62")
const CRIMSON := Color("#a6432f")
const JADE := Color("#6a998d")
const BLOOD := Color("#d27565")
const OK_GREEN := Color("#6fa36b")

## 【C-05 / A11Y-1】职业色已按 WCAG AA 提亮：旧值在最亮底 PANEL_LIGHT 上
## 只有 2.1~4.4:1（7/8 不达标）。新值保持色相，在最亮底上 ≥5.1:1、
## 卡面 CARD_BG 上 ≥5.9:1（2026-12-17 实算，脚本见审计报告）。
## 注意：这些颜色同时用作文字前景与图形描边，改前请复算三档底色。
const CLASS_COLORS := {
	"bingjia": Color("#e07a5f"),
	"fajia": Color("#7fa3d8"),
	"rujia": Color("#d4a94e"),
	"daojia": Color("#5fb8a2"),
	"mojia": Color("#c9a05a"),
	"yinyangjia": Color("#a888d4"),
	"zonghengjia": Color("#58b0bd"),
	"neutral": Color("#9aa3b5"),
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


## 【US-02 / A11Y-4】触屏最小可点目标：核心操作 61 逻辑 px 起步
## （0.723 缩放下 ≈44pt）。桌面鼠标不放大，避免布局全面膨胀。
## 关闭条件：390×844 真机实测所有核心按钮 ≥44pt（明日真机验证项）。
const TOUCH_MIN := 61

static func touch_min_h(base: int) -> int:
	return maxi(base, TOUCH_MIN) if DisplayServer.is_touchscreen_available() else base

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
		_font = f as Font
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


static func stylebox(bg: Color, radius: int = 10, border: Color = Color(0, 0, 0, 0),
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
static func button_style(state: String) -> StyleBox:
	match state:
		"hover":
			return texture_stylebox("res://assets/ui/btn_ink.webp", 16, 12,
					Color(1.45, 1.26, 1.02))
		"pressed":
			return texture_stylebox("res://assets/ui/btn_ink.webp", 16, 12,
					Color(0.80, 0.76, 0.70))
	return texture_stylebox("res://assets/ui/btn_ink.webp", 16, 12, Color(1, 1, 1))


## UI 图标（本地 MediaForge 生成后统一成单色金剪影，见 assets/ui/icons/）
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
	# 阴影加大：面板要「浮」在战场图上，纯 1px 描边会显得像表格
	sb.shadow_color = Color(0, 0, 0, 0.52)
	sb.shadow_size = 18
	sb.shadow_offset = Vector2(0, 6)
	sb.corner_detail = 8
	return sb


## 弹窗/浮层：这里才用描金木框，数量少才有仪式感
## 弹窗面板统一外观：描金木框 + 深色底。
##
## 之前各屏各写一套（商店/设置/版本提示用扁平面板，首页确认框用木框），
## 同一款游戏里出现两种「弹窗长相」。现在只从这里取。
static func dialog_panel(min_width: float = 460.0) -> PanelContainer:
	var p := PanelContainer.new()
	# padding 要给到 9-slice 边宽（46）以内：给 22 时内框会和内容重叠，看着像两层边框
	p.add_theme_stylebox_override("panel", framed_style(PANEL, 34))
	p.custom_minimum_size = Vector2(min_width, 0)
	return p


static func framed_style(tint: Color = PANEL, padding: int = 18) -> StyleBox:
	return texture_stylebox("res://assets/ui/panel_frame.webp", 46, padding, tint)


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
	th.set_stylebox("disabled", "Button", stylebox(Color("#141a24"), 8, Color("#232c3a"), 1, 14))
	# 【US-01】焦点环可见（键盘/手柄导航必需）：透明底 + 金描边，盖在 normal 上
	th.set_stylebox("focus", "Button",
			stylebox(Color(0, 0, 0, 0), UI.R_MD, UI.GOLD, 2, 14))
	th.set_color("font_color", "Button", TEXT)
	th.set_color("font_hover_color", "Button", GOLD)
	th.set_color("font_pressed_color", "Button", GOLD)
	th.set_color("font_disabled_color", "Button", Color("#5b6470"))
	th.set_font_size("font_size", "Button", FS_BODY)

	th.set_stylebox("panel", "PanelContainer", panel_style(UI.PANEL, 18))
	th.set_color("font_color", "Label", TEXT)
	th.set_font_size("font_size", "Label", FS_BODY)

	# 滑杆：细轨道 + 青铜把手（把手是代码生成的小圆片，见 tools/make_ui_textures.py）
	var track := stylebox(Color("#0b1017"), 4, Color("#2a3140"), 1, 0)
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

	# 滚动条：窄、暗、悬停才亮
	for axis in ["VScrollBar", "HScrollBar"]:
		var sc_bg := stylebox(Color(1, 1, 1, 0.035), 4, Color(0, 0, 0, 0), 0, 0)
		sc_bg.content_margin_left = 4
		sc_bg.content_margin_right = 4
		th.set_stylebox("scroll", axis, sc_bg)
		th.set_stylebox("grabber", axis, stylebox(Color("#39424f"), 4))
		th.set_stylebox("grabber_highlight", axis, stylebox(Color(GOLD_DIM, 0.9), 4))
		th.set_stylebox("grabber_pressed", axis, stylebox(GOLD, 4))

	th.set_stylebox("panel", "TooltipPanel", stylebox(Color("#0f141c"), 8, GOLD_DIM, 1, 10))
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

	var edit := stylebox(Color("#0f1218"), 8, LINE, 1, 10)
	var edit_focus := stylebox(Color("#0f1218"), 8, GOLD, 1, 10)
	th.set_stylebox("normal", "LineEdit", edit)
	th.set_stylebox("focus", "LineEdit", edit_focus)
	th.set_stylebox("read_only", "LineEdit", edit)
	th.set_color("font_color", "LineEdit", TEXT)
	th.set_color("font_placeholder_color", "LineEdit", TEXT_DIM)
	th.set_color("caret_color", "LineEdit", GOLD)
	th.set_font("font", "LineEdit", ui_font())
	th.set_font_size("font_size", "LineEdit", FS_BODY)

	th.set_stylebox("background", "ProgressBar", stylebox(Color("#0d121b"), 6))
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
	b.add_theme_color_override("font_hover_color", accent)
	b.add_theme_font_override("font", ui_font())
	# 【US-01】恢复键盘/手柄焦点链；触屏无键盘焦点概念，保持 NONE 防误触环
	b.focus_mode = Control.FOCUS_NONE if DisplayServer.is_touchscreen_available() \
			else Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	wire_click(b)
	return b


## 按压微缩：按下缩到 97%、松手弹回原大小。
##
## 为什么值得加：配色变化（normal→pressed）在深色底上差异很小，尤其在手机上
## 拇指按住时几乎看不出「我按下去了」。加一点尺寸反馈，操作确认感立刻清晰，
## 而且这是不改变任何功能的纯表现层改动。
##
## 缩放在 pivot 上做，否则会从左上角缩过去，看着像按钮跳位。
static func attach_press_scale(node: Control, amount: float = 0.97) -> void:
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
		tw.tween_property(node, "scale", Vector2(target, target), MOTION_TAP)
	node.button_down.connect(func() -> void: anim.call(true))
	node.button_up.connect(func() -> void: anim.call(false))
	node.mouse_exited.connect(func() -> void:
		# 按下后把指针拖出按钮：button_up 不会触发，必须在这里复位，否则永远缩着
		if not node.button_pressed:
			anim.call(false))

## 选中态按钮：normal/hover/pressed 三个状态一起覆盖。
## 只写 normal 时，鼠标悬停或按住会回落到主题默认样式 —— 选中的高亮会「闪掉」，
## 同一屏里其他按钮又都有悬停效果，反馈不一致。
static func chip_selected(b: Button, bg: Color) -> void:
	for st in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(st, stylebox(bg, 8, GOLD, 1, 10))


static func primary_button(text: String) -> Button:
	var b := button(text, FS_H3, GOLD)
	b.add_theme_stylebox_override("normal",
			texture_stylebox("res://assets/ui/btn_bronze.webp", 16, 14, Color(1, 1, 1)))
	b.add_theme_stylebox_override("hover",
			texture_stylebox("res://assets/ui/btn_bronze.webp", 16, 14, Color(1.14, 1.10, 1.02)))
	b.add_theme_stylebox_override("pressed",
			texture_stylebox("res://assets/ui/btn_bronze.webp", 16, 14, Color(0.86, 0.82, 0.76)))
	b.add_theme_color_override("font_color", Color("#1c1409"))
	b.add_theme_color_override("font_hover_color", Color("#0b0e14"))
	b.add_theme_color_override("font_pressed_color", Color("#0b0e14"))
	b.custom_minimum_size = Vector2(0, touch_min_h(56))
	return b


static func panel(color: Color = PANEL, radius: int = 16, border: Color = BORDER_SOFT) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := stylebox(color, radius, border, 1, 18)
	sb.shadow_color = Color(0, 0, 0, 0.52)
	sb.shadow_size = 18
	sb.shadow_offset = Vector2(0, 6)
	sb.corner_detail = 8
	p.add_theme_stylebox_override("panel", sb)
	return p


## 面板内部的浅一层块：放技能描述、统计小格这类次级信息
static func card(padding: int = 14) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", stylebox(PANEL_DEEP, UI.R_LG, Color("#263043"), 1, padding))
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
	bar.color = GOLD
	bar.custom_minimum_size = Vector2(3, 14)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)
	var l := label(text, FS_SMALL, GOLD)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	v.add_child(row)
	v.add_child(hsep(1, Color("#242b38")))
	return v


## 数值格：大数字 + 小说明，主菜单战绩/统计页复用
static func stat_chip(value: String, caption: String) -> Control:
	var p := card(10)
	var v := vbox(1)
	v.add_child(title(value, FS_H3, TEXT))
	v.add_child(label(caption, FS_TINY, TEXT_DIM))
	p.add_child(v)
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
	b.add_theme_stylebox_override("normal", clear)
	b.add_theme_stylebox_override("hover", stylebox(Color(GOLD, 0.12), 8, Color(GOLD, 0.55), 1, 6))
	b.add_theme_stylebox_override("pressed", stylebox(Color(GOLD, 0.2), 8, GOLD, 1, 6))
	b.add_theme_color_override("font_color", TEXT_DIM)
	# 【US-02】触屏下幽灵按钮也要达到最小可点目标（桌面维持 38 紧凑）
	b.custom_minimum_size = Vector2(0, touch_min_h(38))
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
		var avail := vp
		if g.size.x > 0.0:
			avail = minf(g.size.x, vp)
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
		font_size: int = FS_SMALL) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := stylebox(bg, diameter / 2, Color(0, 0, 0, 0), 0, 0)
	sb.set_corner_radius_all(diameter)
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(diameter, diameter)
	var l := label(text, font_size, fg, HORIZONTAL_ALIGNMENT_CENTER)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	p.add_child(l)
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


static func icon_button(kind: String, px: int = 20, tip: String = "") -> Button:
	var b := button("", FS_BODY)
	b.custom_minimum_size = Vector2(44, 40)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	set_tip(b, tip)
	var g := IconGlyph.new()
	g.kind = kind
	g.glyph_px = px
	b.add_child(g)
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
		IconPainter.draw_icon(self, kind, Rect2(origin, Vector2(px, px)), color, 1.9)
