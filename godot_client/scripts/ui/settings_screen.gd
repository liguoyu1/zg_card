## 设置：账号 / 语言 / 音量 / 关于。
##
## 语言改成下拉框（OptionButton）：之前是 11 个按钮排一列，玩家要连点七八次
## 才能切到想要的语言，且主菜单上还有个「点一次换一个」的循环按钮。
## 现在只有这里能改，主菜单只显示当前语言，不再承担切换职责。
##
## 版式：左侧账号 + 语言（宽度固定），右侧音频 + 关于；每块都是「金条小标题 +
## 内容」的两段式，卡片按内容收敛高度，不再整块撑到底、把字压到描金边框上。
extends ScreenBase

const SIDE_W := 452


func _build() -> void:
	# 顶栏左侧只留「返回 + 设置」，账号相关的动作全部收到右上角：
	# 退出是这一屏最常用的操作，压在账号卡片里既难找又和删号挤在一起。
	var bar := topbar(Locale.t("general.settings", {}, "Settings"))
	if Api.has_account():
		var sign_out := UI.button(Locale.t("home.logout", {}, "Sign out"))
		sign_out.custom_minimum_size = Vector2(132, UI.touch_min_h(46))
		sign_out.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sign_out.pressed.connect(func() -> void:
			Api.logout()
			toast(Locale.t("auth.signed_out", {}, "Signed out"))
			_rebuild())
		bar.add_child(sign_out)
	content.add_child(bar)

	# 关于区/统计/法律按钮合计高度 > 720p；包一层纵向滚动，保证所有页面可达。
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	content.add_child(scroll)

	var narrow := narrow() if has_method("narrow") else get_viewport_rect().size.x < 760
	var body: BoxContainer = UI.vbox(14) if narrow else UI.hbox(18)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)

	var left := UI.vbox(14)
	left.custom_minimum_size = Vector2(0, 0) if narrow else Vector2(SIDE_W, 0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(_account_panel())
	left.add_child(_language_panel())
	left.add_child(_feedback_panel())
	if not narrow:
		left.add_child(_spacer())
	body.add_child(left)

	var right := UI.vbox(14)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(_audio_panel())
	right.add_child(_about_panel())
	if not narrow:
		right.add_child(_spacer())
	body.add_child(right)


func _spacer() -> Control:
	var c := Control.new()
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


# ── 账号 ───────────────────────────────────────────────────

func _account_panel() -> Control:
	var panel := UI.panel(UI.PANEL)
	var box := UI.vbox(12)
	panel.add_child(box)
	box.add_child(UI.section(Locale.t("terms.account", {}, "Account")))

	var head := UI.hbox(10)
	var name_text := Api.player_name if Api.player_name != "" else Api.player_id
	head.add_child(UI.title(name_text if Api.has_account() else
			Locale.t("auth.not_signed_in", {}, "Not signed in"), UI.FS_H3, UI.TEXT))
	head.add_child(_spacer_h())
	head.add_child(_net_status())
	box.add_child(head)

	if Api.has_account():
		var id_line := UI.label("ID  %s" % Api.player_id, UI.FS_TINY, UI.TEXT_DIM)
		id_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		id_line.clip_text = true
		box.add_child(id_line)
		var row := UI.hbox(8)
		var switch_btn := UI.button(Locale.t("home.switch_account", {}, "Switch account"), UI.FS_SMALL)
		switch_btn.custom_minimum_size = Vector2(0, 40)
		switch_btn.pressed.connect(func() -> void: Router.go("account", {"mode": "login"}))
		row.add_child(switch_btn)
		row.add_child(_spacer_h())
		box.add_child(row)

		# 删号不可逆、一年也用不到一次，不该是账号卡片里最大最亮的那块。
		# 降级成底部一行低饱和灰字，仍然可点（商店合规要求 App 内能自助删号），
		# 但不再把玩家的视线直接引向「卸载我」。
		# 用 LinkButton 而不是按钮：带底/带描边的控件无论怎么压颜色，都会在
		# 这张原画上冒出一块方框。纯文字链接才对得上「低频 + 不可逆」的分量。
		var del := LinkButton.new()
		del.text = Locale.t("home.delete_account", {}, "Delete account")
		del.add_theme_font_override("font", UI.ui_font())
		del.add_theme_font_size_override("font_size", UI.FS_TINY)
		del.add_theme_color_override("font_color", Color(0.54, 0.48, 0.44))
		del.add_theme_color_override("font_hover_color", UI.BLOOD)
		del.add_theme_color_override("font_pressed_color", UI.BLOOD)
		del.focus_mode = Control.FOCUS_NONE
		del.custom_minimum_size = Vector2(0, 34)
		del.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		del.pressed.connect(func() -> void: _confirm_delete())
		box.add_child(del)
	else:
		box.add_child(UI.label(Locale.t("auth.guest_hint", {},
				"Guest progress is saved on this device only."), UI.FS_SMALL, UI.TEXT_DIM))
		var login := UI.primary_button(Locale.t("auth.login", {}, "Login"))
		login.custom_minimum_size = Vector2(0, 48)
		login.pressed.connect(func() -> void: Router.go("account", {"mode": "login"}))
		box.add_child(login)
	return panel


func _spacer_h() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _net_status() -> Control:
	var chip := UI.card(7)
	var row := UI.hbox(6)
	chip.add_child(row)
	row.add_child(UI.label("●", UI.FS_SMALL, UI.OK_GREEN if Api.online else UI.BLOOD))
	# 这里只放短状态词；排行榜那句「仅显示本机战绩」塞进小药丸会把卡片撑变形
	var text := "%d ms" % Api.ping_ms if Api.online else Locale.t("common.offline", {}, "Offline")
	row.add_child(UI.label(text, UI.FS_TINY, UI.TEXT_DIM))
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return chip


func _confirm_delete() -> void:
	var root := UI.overlay_root(self)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UI.framed_style(UI.PANEL, 26))
	var box := UI.vbox(14)
	panel.add_child(box)
	center.add_child(panel)
	box.add_child(UI.title(Locale.t("home.delete_account_again_title", {}, "Confirm again"),
			UI.FS_H3, UI.BLOOD))
	var desc := UI.label(Locale.t("home.delete_account_again_desc", {},
			"This permanently deletes your cloud account and all data."), UI.FS_SMALL, UI.TEXT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(420, 0)
	box.add_child(desc)
	var row := UI.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_END
	var no := UI.ghost_button(Locale.t("common.cancel", {}, "Cancel"), UI.FS_BODY)
	no.pressed.connect(func() -> void: root.queue_free())
	row.add_child(no)
	var yes := UI.accent_button(Locale.t("home.delete_account_confirm_btn", {}, "Delete permanently"),
			"danger", UI.FS_SMALL)
	yes.pressed.connect(func() -> void:
		root.queue_free()
		_do_delete())
	row.add_child(yes)
	box.add_child(row)


func _do_delete() -> void:
	var ok: bool = await Api.delete_account()
	toast(Locale.t("home.delete_account_success", {}, "Account deleted") if ok
			else Locale.t("auth.err_unknown", {}, "Operation failed, please retry"))
	_rebuild()


# ── 语言 ───────────────────────────────────────────────────

func _language_panel() -> Control:
	var panel := UI.panel(UI.PANEL)
	var box := UI.vbox(12)
	panel.add_child(box)
	box.add_child(UI.section(Locale.t("home.language", {}, "Language")))

	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(0, 46)
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.add_theme_font_override("font", UI.ui_font())
	picker.add_theme_font_size_override("font_size", UI.FS_BODY)
	for i in Locale.SUPPORTED.size():
		var code: String = Locale.SUPPORTED[i]
		picker.add_item("%s  ·  %s" % [Locale.LANGUAGE_LABELS.get(code, code), code], i)
		picker.set_item_metadata(i, code)
		if code == Locale.code:
			picker.select(i)
	picker.item_selected.connect(func(idx: int) -> void:
		Locale.set_locale(str(picker.get_item_metadata(idx)))
		_rebuild())
	box.add_child(picker)
	return panel


# ── 音频 ───────────────────────────────────────────────────

func _audio_panel() -> Control:
	var panel := UI.panel(UI.PANEL)
	var box := UI.vbox(14)
	panel.add_child(box)
	box.add_child(UI.section(Locale.t("general.audio", {}, "Audio")))
	box.add_child(_slider_row("sfx", Locale.t("general.sfx", {}, "SFX")))
	# 音乐素材已接入（menu / battle 两条 BGM），这句「后续上线」的提示不再成立，
	# 留着会让玩家以为拖了没用。
	box.add_child(_slider_row("music", Locale.t("general.music", {}, "Music")))
	return panel


# ── 反馈：震动 / 动效 ──────────────────────────────────────

## 移动端玩家最需要、桌面端最不需要的两个开关。都默认开，
## 关掉后立刻生效（震动是逐次判断，动效是 Router 每次转场判断）。
func _feedback_panel() -> Control:
	var panel := UI.panel(UI.PANEL)
	var box := UI.vbox(12)
	panel.add_child(box)
	box.add_child(UI.section(Locale.t("general.feedback", {}, "Feedback")))
	box.add_child(_switch_row("vibrate", Locale.t("general.vibrate", {}, "Vibration"),
			Locale.t("general.vibrate_hint", {}, "Light haptics in battle")))
	box.add_child(_switch_row("motion", Locale.t("general.motion", {}, "Screen transitions"),
			Locale.t("general.motion_hint", {}, "Turn off to skip the fade")))
	# F10：同意可撤回——这里是正式开关（首启弹窗也写同一份设置）。
	box.add_child(_consent_row())
	# UX-1：教学可重开（重看三步教学）
	var replay := UI.ghost_button(Locale.t("settings.replay_tutorial", {}, "Replay tutorial"))
	replay.custom_minimum_size = Vector2(0, UI.touch_min_h(40))
	replay.pressed.connect(func() -> void:
		Meta.tutorial_done = false
		Meta.save_game()
		toast(Locale.t("settings.replay_tutorial_done", {},
				"Tutorial will show on the main menu")))
	box.add_child(replay)
	return panel


## 数据上报同意开关。三态存储，开关只呈现「当前是否允许」；
## 默认（未询问）按关闭展示，打开即视为正式同意并补发积压事件。
func _consent_row() -> Control:
	var row := UI.hbox(12)
	var col := UI.vbox(1)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UI.label(Locale.t("settings.data_consent", {}, "Usage data"),
			UI.FS_SMALL, UI.TEXT))
	col.add_child(UI.label(Locale.t("settings.data_consent_hint", {},
			"Off = no analytics and no web ad rewards"), UI.FS_TINY, UI.TEXT_DIM))
	row.add_child(col)
	var toggle := CheckButton.new()
	toggle.button_pressed = SaveData.consent_granted()
	toggle.focus_mode = Control.FOCUS_NONE if DisplayServer.is_touchscreen_available() else Control.FOCUS_ALL
	toggle.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	toggle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	toggle.custom_minimum_size = Vector2(56, 44)
	toggle.toggled.connect(func(on: bool) -> void:
		Analytics.set_consent(on))
	UI.wire_click(toggle)
	row.add_child(toggle)
	return row


func _switch_row(key: String, text: String, hint: String) -> Control:
	var row := UI.hbox(12)
	var col := UI.vbox(1)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(UI.label(text, UI.FS_SMALL, UI.TEXT))
	col.add_child(UI.label(hint, UI.FS_TINY, UI.TEXT_DIM))
	row.add_child(col)

	var toggle := CheckButton.new()
	toggle.button_pressed = bool(SaveData.get_setting(key, true))
	toggle.focus_mode = Control.FOCUS_NONE if DisplayServer.is_touchscreen_available() else Control.FOCUS_ALL
	toggle.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	toggle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	toggle.custom_minimum_size = Vector2(56, 44)
	toggle.toggled.connect(func(on: bool) -> void:
		SaveData.set_setting(key, on)
		if key == "vibrate" and on:
			Haptics.light())
	UI.wire_click(toggle)
	row.add_child(toggle)
	return row


func _slider_row(key: String, text: String) -> Control:
	var row := UI.hbox(14)
	var l := UI.label(text, UI.FS_SMALL, UI.TEXT)
	l.custom_minimum_size = Vector2(84, 0)
	row.add_child(l)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = float(SaveData.get_setting(key, 0.8))
	slider.custom_minimum_size = Vector2(180, 38)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var value_label := UI.label("%d%%" % int(slider.value * 100), UI.FS_SMALL, UI.TEXT_DIM,
			HORIZONTAL_ALIGNMENT_RIGHT)
	value_label.custom_minimum_size = Vector2(46, 0)
	slider.value_changed.connect(func(v: float) -> void:
		SaveData.set_setting(key, v)
		Audio.apply_settings()
		value_label.text = "%d%%" % int(v * 100))
	row.add_child(slider)
	row.add_child(value_label)
	return row


# ── 关于 ───────────────────────────────────────────────────

func _about_panel() -> Control:
	var panel := UI.panel(UI.PANEL)
	var box := UI.vbox(12)
	panel.add_child(box)
	box.add_child(UI.section(Locale.t("general.about", {}, "About")))

	var row := UI.hbox(12)
	var ver := UI.vbox(2)
	ver.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ver.add_child(UI.title("%s  v%s" % [AppConfig.CLIENT_NAME, AppConfig.GAME_VERSION],
			UI.FS_H3, UI.TEXT))
	ver.add_child(UI.label("Godot %s  ·  Web / iOS / Android"
			% Engine.get_version_info().get("string", "4"), UI.FS_TINY, UI.TEXT_DIM))
	row.add_child(ver)
	box.add_child(row)

	var stats := SaveData.progress()
	var stat_row := UI.hbox(10)
	for cell in [
		[str(int(stats.get("matches", 0))), Locale.t("game.matches", {}, "Matches")],
		[str(int(stats.get("wins", 0))), Locale.t("game.wins", {}, "Wins")],
		[str(int(stats.get("streak", 0))), Locale.t("game.streak", {}, "Streak")],
	]:
		var chip := UI.stat_chip(cell[0], cell[1])
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stat_row.add_child(chip)
	box.add_child(stat_row)

	var legal_row := UI.hbox(6)
	for pair in [["legal", "home.legal", "Legal"], ["terms", "terms.title", "Terms"],
			["privacy", "privacy.title", "Privacy"]]:
		var mode: String = pair[0]
		var b := UI.ghost_button(Locale.t(pair[1], {}, pair[2]))
		b.pressed.connect(func() -> void: Router.go("legal", {"mode": mode}))
		legal_row.add_child(b)
	legal_row.add_child(_spacer_h())
	box.add_child(legal_row)

	box.add_child(UI.label("Cards %d   ·   Heroes %d" % [
			Database.all_cards().size(), Database.all_heroes().size()],
			UI.FS_TINY, Color(UI.TEXT_DIM, 0.8)))
	return panel


func _rebuild() -> void:
	for child in content.get_children():
		child.queue_free()
	await get_tree().process_frame
	_build()