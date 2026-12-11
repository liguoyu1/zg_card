## 账号中心：邮箱登录 / 注册 / 游客进入 / 退出 / 删除账号。
##
## Flutter 版的 `auth_screen.dart` 这一层在 Godot 移植时被漏掉了，导致玩家
## 只能拿到一个隐式设备账号、看不到自己是谁、也没法换账号。这里补齐：
##   · 游客：设备登录（幂等），一个设备一个账号；
##   · 邮箱：`/api/auth/register`、`/api/auth/login`，成功后 token 存本地；
##   · 退出：只清本地凭据，云端存档保留，换设备还能登回来。
extends ScreenBase

var _mode: String = "login"
var _email: LineEdit
var _password: LineEdit
var _nickname: LineEdit
var _error: Label
var _busy: bool = false


func _build() -> void:
	_mode = str(Router.payload.get("mode", "login"))
	content.add_child(topbar(Locale.t("auth.app_name", {}, "Account"), "settings"))

	var center := CenterContainer.new()
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(center)

	var panel := UI.panel(UI.PANEL_LIGHT, 18, UI.GOLD_DIM)
	panel.custom_minimum_size = Vector2(520, 0)
	center.add_child(panel)
	var box := UI.vbox(14)
	panel.add_child(box)

	box.add_child(UI.title(Locale.t("auth.title_login" if _mode == "login" else "auth.title_register",
			{}, "Login"), UI.FS_H2, UI.GOLD))

	if Api.has_account():
		_signed_in(box)
		return

	var tabs := UI.hbox(8)
	for pair in [["login", "auth.login", "Login"], ["register", "auth.register", "Register"],
			["guest", "auth.guest_login", "Guest"]]:
		var mode: String = pair[0]
		var btn := UI.button(Locale.t(pair[1], {}, pair[2]), UI.FS_SMALL)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if mode == _mode:
			btn.add_theme_stylebox_override("normal",
					UI.stylebox(Color(UI.GOLD, 0.22), 8, UI.GOLD, 1, 10))
		btn.pressed.connect(func() -> void:
			_mode = mode
			_swap(""))
		tabs.add_child(btn)
	box.add_child(tabs)

	if _mode == "guest":
		box.add_child(UI.label(Locale.t("auth.guest_name_hint", {}, "Enter a nickname to start"),
				UI.FS_SMALL, UI.TEXT_DIM))
		_nickname = _field(Locale.t("auth.nickname", {}, "Nickname"))
		box.add_child(_nickname)
	else:
		_email = _field(Locale.t("auth.email", {}, "Email"))
		box.add_child(_email)
		_password = _field(Locale.t("auth.password_min", {}, "Password (min 6 characters)"), true)
		box.add_child(_password)
		if _mode == "register":
			_nickname = _field(Locale.t("auth.nickname", {}, "Nickname"))
			box.add_child(_nickname)

	_error = UI.label("", UI.FS_SMALL, UI.BLOOD)
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_error)

	var action := UI.primary_button(Locale.t("auth.login" if _mode == "login" else
			("auth.register" if _mode == "register" else "auth.guest_login"), {}, "Continue"))
	action.custom_minimum_size = Vector2(0, 46)
	action.pressed.connect(_submit)
	box.add_child(action)

	# Xsolla 平台登录（源端只在 Web 且配置了 projectId 时给入口）
	if AppConfig.is_web and AppConfig.xsolla_project_id != "":
		# 源端在主按钮与 Xsolla 之间有一行「或」（auth.or）
		box.add_child(UI.label(Locale.t("auth.or", {}, "or"), UI.FS_TINY, UI.TEXT_DIM,
				HORIZONTAL_ALIGNMENT_CENTER))
		var xs := UI.button(Locale.t("auth.xsolla_login", {}, "Sign in with Xsolla"), UI.FS_SMALL)
		xs.custom_minimum_size = Vector2(0, 44)
		xs.pressed.connect(_xsolla_login)
		box.add_child(xs)

	# 从 Xsolla widget 跳回来时 URL 上带 token，先兑换成自己的会话
	_handle_xsolla_callback()


func _field(placeholder: String, secret: bool = false) -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = placeholder
	edit.secret = secret
	edit.custom_minimum_size = Vector2(0, 44)
	edit.add_theme_font_override("font", UI.ui_font())
	edit.add_theme_font_size_override("font_size", UI.FS_BODY)
	edit.add_theme_color_override("font_color", UI.TEXT)
	edit.add_theme_color_override("font_placeholder_color", UI.TEXT_DIM)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#0e141d")
	sb.border_color = UI.LINE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	edit.add_theme_stylebox_override("normal", sb)
	var focus := sb.duplicate() as StyleBoxFlat
	focus.border_color = UI.GOLD
	edit.add_theme_stylebox_override("focus", focus)
	return edit


func _signed_in(box: VBoxContainer) -> void:
	box.add_child(UI.label(Api.player_name if Api.player_name != "" else Api.player_id,
			UI.FS_H3, UI.TEXT))
	box.add_child(UI.label("ID  " + Api.player_id, UI.FS_TINY, UI.TEXT_DIM))
	var prof: Dictionary = await Api.profile()
	if prof.has("elo"):
		var wins := int(prof.get("wins", 0))
		var losses := int(prof.get("losses", 0))
		box.add_child(UI.label("ELO %d · %s %d · %s %d" % [int(prof.get("elo", 0)),
				Locale.t("leaderboard.wins", {}, "Wins"), wins,
				Locale.t("leaderboard.games", {}, "Games"), wins + losses],
				UI.FS_SMALL, UI.TEXT_DIM))
	var row := UI.hbox(10)
	var out := UI.button(Locale.t("home.logout", {}, "Sign out"), UI.FS_BODY)
	out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	out.pressed.connect(func() -> void:
		Api.logout()
		_swap(""))
	row.add_child(out)
	var del := UI.button(Locale.t("home.delete_account", {}, "Delete account"), UI.FS_SMALL)
	del.pressed.connect(func() -> void:
		var ok: bool = await Api.delete_account()
		toast(Locale.t("home.delete_account_success", {}, "Account deleted") if ok
				else Locale.t("auth.err_unknown", {}, "Operation failed, please retry"))
		_swap(""))
	row.add_child(del)
	box.add_child(row)


func _submit() -> void:
	if _busy:
		return
	var email := _email.text.strip_edges() if _email != null else ""
	var password := _password.text if _password != null else ""
	var nickname := _nickname.text.strip_edges() if _nickname != null else ""

	if _mode != "guest":
		if not _valid_email(email):
			_paint_error(Locale.t("auth.err_email", {}, "Please enter a valid email"))
			return
		if password.length() < 6:
			_paint_error(Locale.t("auth.password_min", {}, "Password (min 6 characters)"))
			return
	if _mode == "guest" and nickname == "":
		_paint_error(Locale.t("auth.err_guest_name", {}, "Please enter a nickname"))
		return

	_busy = true
	_error.text = Locale.t("common.loading", {}, "Loading...")
	_error.add_theme_color_override("font_color", UI.TEXT_DIM)

	var result: Dictionary
	if _mode == "login":
		result = await Api.login(email, password)
	elif _mode == "register":
		result = await Api.register(email, password, nickname)
	else:
		if nickname != "":
			Api.player_name = nickname
		var ok: bool = await Api.ensure_account()
		result = {"ok": ok}

	_busy = false
	if bool(result.get("ok", false)):
		# 云端存档恢复是加分项：它万一挂住（弱网、代理拦截），界面会永远停在账号页，
		# 玩家看到的就是「注册完了点什么都没反应」。这里限时等，超时先放人进游戏。
		await _restore_cloud_bounded(8.0)
		Cloud.activate()
		Router.go("menu")
		return
	var code := str(result.get("error", ""))
	_paint_error(_friendly(code))


func _restore_cloud_bounded(seconds: float) -> void:
	var slot: Array = [false]
	var job := func() -> void:
		await Cloud.restore_if_fresh()
		slot[0] = true
	job.call()
	var started := Time.get_ticks_msec()
	while not bool(slot[0]) and Time.get_ticks_msec() - started < int(seconds * 1000.0):
		await get_tree().process_frame


## 服务端的错误文案是中文常量，这里按关键词翻译成本地语言，避免德/法/俄界面里突然冒一句中文
func _friendly(code: String) -> String:
	if code == "":
		return Locale.t("auth.err_unknown", {}, "Operation failed, please retry")
	if code.contains("格式"):
		return Locale.t("auth.err_email", {}, "Please enter a valid email")
	if code.contains("6位") or code.contains("6 位"):
		return Locale.t("auth.password_min", {}, "Password (min 6 characters)")
	if code.contains("不能为空") or code.contains("缺少"):
		return Locale.t("auth.err_required", {}, "Please fill in all fields")
	if code.contains("已注册") or code.contains("已存在") or code.contains("exists"):
		return Locale.t("auth.err_email_taken", {}, "This email is already registered")
	if code.contains("密码") or code.contains("不存在") or code.contains("credentials"):
		return Locale.t("auth.err_credentials", {}, "Wrong email or password")
	return code


func _paint_error(text: String) -> void:
	if _error == null:
		return
	_error.add_theme_color_override("font_color", UI.BLOOD)
	_error.text = text


func _valid_email(v: String) -> bool:
	var at := v.find("@")
	var dot := v.rfind(".")
	return at > 0 and dot > at + 1 and dot < v.length() - 1


func _swap(_reason: String) -> void:
	for child in content.get_children():
		child.queue_free()
	await get_tree().process_frame
	_build()

# ── Xsolla 平台登录（源端 _xsollaLogin + /auth/xsolla 回调页）────
#
# 流程：点按钮 → 整页跳到 Xsolla Login widget → 授权后 redirect 回本站
# 并带 ?token=<xsolla jwt> → 本页读到 token 后 POST /api/auth/xsolla 合并账号。
# 只在 Web 生效：原生端没有同标签页跳转这回事，源端也是同样的限制。

func _xsolla_login() -> void:
	if not AppConfig.is_web or AppConfig.xsolla_project_id == "":
		return
	var redirect := Api.web_page_url()
	if not redirect.ends_with("/"):
		redirect += "/"
	var url := "%s?projectId=%s&login_url=%s&locale=%s" % [AppConfig.xsolla_widget_base(),
			AppConfig.xsolla_project_id.uri_encode(),
			redirect.uri_encode(),
			Locale.code.uri_encode()]
	Api.web_redirect(url)


func _handle_xsolla_callback() -> void:
	if not AppConfig.is_web:
		return
	var tok := Api.web_query_param("token")
	if tok == "":
		return
	# 拿到 token 立刻从地址栏抹掉，避免刷新页面时重复兑换
	Api.web_redirect(Api.web_origin() + "/")
	var res: Dictionary = await Api.xsolla_login(tok)
	if bool(res.get("ok", false)):
		Router.go("menu")
		return
	var err := str(res.get("error", ""))
	if err == "no_token":
		_error.text = Locale.t("auth.xsolla_no_token", {}, "No credential received")
	else:
		_error.text = "%s: %s" % [Locale.t("auth.xsolla_login_failed", {}, "Xsolla sign-in failed"),
				err if err != "" else Locale.t("matchmaking.error", {}, "Network unavailable")]
