## 法律与声明（/legal、/terms、/privacy 三页共用）
##
## 内容全部取 Flutter 版同一批 l10n 键（legal.* / terms.* / privacy.*），
## 页面结构照原版：标题 + 副标题 + 分节卡片，底部版权。
## 「查看完整网页版」按钮在桌面/移动端用系统浏览器打开官方站点。
extends ScreenBase

const SITE := "https://wscard.games"

## [节标题键, 正文键]
const SECTIONS := {
	"legal": [
		["legal.agreement", "legal.agreement_body"],
		["legal.privacy", "legal.privacy_body"],
		["legal.content", "legal.content_body"],
		["legal.age", "legal.age_body"],
		["legal.disclaimer", "legal.disclaimer_body"],
	],
	"terms": [
		["terms.account", "terms.account_body"],
		["terms.payment", "terms.payment_body"],
		["terms.conduct", "terms.conduct_body"],
		["terms.liability", "terms.liability_body"],
	],
	"privacy": [
		["privacy.collect", "privacy.collect_body"],
		["privacy.use", "privacy.use_body"],
		["privacy.manage", "privacy.manage_body"],
		["privacy.delete", "privacy.delete_body"],
	],
}


## 源端 legal_screen.dart:90 有 AdBannerSlot。
func _init() -> void:
	wants_banner = true


func _build() -> void:
	var mode := str(Router.payload.get("mode", "legal"))
	if not SECTIONS.has(mode):
		mode = "legal"

	var back_to := "settings"
	var title_key := "legal.title"
	var subtitle_key := "legal.subtitle"
	var updated_key := ""
	match mode:
		"terms":
			title_key = "terms.title"
			subtitle_key = ""
			updated_key = "terms.updated"
		"privacy":
			title_key = "privacy.title"
			subtitle_key = ""
			updated_key = "privacy.updated"

	content.add_child(topbar(Locale.t(title_key, {}, "Legal"), back_to))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	var col := UI.vbox(10)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)
	content.add_child(scroll)

	col.add_child(UI.title(Locale.t(title_key, {}, "Legal"), UI.FS_H2, UI.GOLD))
	if subtitle_key != "":
		var sub := UI.label(Locale.t(subtitle_key, {}, ""), UI.FS_SMALL, UI.TEXT_DIM)
		sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sub.custom_minimum_size = Vector2(0 if get_viewport_rect().size.x < 760.0 else 940, 0)
		col.add_child(sub)
	if updated_key != "":
		col.add_child(UI.label(Locale.t(updated_key, {}, ""), UI.FS_TINY, UI.TEXT_DIM))

	for pair in SECTIONS[mode]:
		col.add_child(_section(Locale.t(str(pair[0]), {}, str(pair[0])),
				Locale.t(str(pair[1]), {}, "")))

	# 网页版入口：应用商店申报时给的固定地址
	if mode != "terms":
		var row := UI.hbox(10)
		var web := UI.button(Locale.t("legal.open_web", {}, "Open the full policy online"), UI.FS_SMALL)
		web.pressed.connect(_open_site)
		row.add_child(web)
		if mode == "privacy":
			var mail := UI.button(Locale.t("privacy.contact_btn", {}, "Email us"), UI.FS_SMALL)
			mail.pressed.connect(_open_mail)
			row.add_child(mail)
		col.add_child(row)

	col.add_child(UI.vspace(6))
	col.add_child(UI.label("© %d Warring States Card" % Time.get_date_dict_from_system().get("year", 2026),
			UI.FS_TINY, UI.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))


func _section(title_text: String, body: String) -> Control:
	var panel := UI.panel(UI.SIDE, 10, UI.LINE)
	var v := UI.vbox(6)
	panel.add_child(v)
	v.add_child(UI.label(title_text, UI.FS_H3, UI.TEXT))
	var body_label := UI.label(body, UI.FS_SMALL, UI.TEXT_DIM)
	body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_label.custom_minimum_size = Vector2(0 if get_viewport_rect().size.x < 760.0 else 920, 0)
	v.add_child(body_label)
	return panel


func _open_site() -> void:
	if not Router.open_external(SITE + "/privacy"):
		OS.shell_open(SITE + "/privacy")


func _open_mail() -> void:
	if not Router.open_external("mailto:support@wscard.games?subject=data%20request"):
		OS.shell_open("mailto:support@wscard.games?subject=data%20request")