## 全局运行常量与平台判定（Autoload: AppConfig）。
extends Node

## 版本只留一处：project.godot 的 application/config/version（发版时改那里）
const GAME_VERSION := "1.1.9"
const CLIENT_NAME := "Warring States Card"
const DESIGN_SIZE := Vector2i(1280, 720)

const SCENE_BOOT := "res://scenes/boot.tscn"
const SCENE_MENU := "res://scenes/main_menu.tscn"
const SCENE_HERO_SELECT := "res://scenes/hero_select.tscn"
const SCENE_MATCHMAKING := "res://scenes/matchmaking.tscn"
const SCENE_BATTLE := "res://scenes/battle.tscn"
const SCENE_COLLECTION := "res://scenes/collection.tscn"
const SCENE_SETTINGS := "res://scenes/settings.tscn"
const SCENE_ACCOUNT := "res://scenes/account.tscn"
const SCENE_SHOP := "res://scenes/shop.tscn"
const SCENE_QUESTS := "res://scenes/quests.tscn"
const SCENE_BATTLE_PASS := "res://scenes/battle_pass.tscn"
const SCENE_ACHIEVEMENTS := "res://scenes/achievements.tscn"
const SCENE_RANK := "res://scenes/rank.tscn"
const SCENE_ADVENTURE := "res://scenes/adventure.tscn"
const SCENE_DECK_EDITOR := "res://scenes/deck_editor.tscn"
const SCENE_TRAINING := "res://scenes/training.tscn"
const SCENE_BASIC_CARD := "res://scenes/basic_card.tscn"
const SCENE_HERO_STATS := "res://scenes/hero_stats.tscn"
const SCENE_HERO_LIBRARY := "res://scenes/hero_library.tscn"
const SCENE_LEGAL := "res://scenes/legal.tscn"
const SCENE_TRANSACTIONS := "res://scenes/transactions.tscn"

## Xsolla Login 的公开配置（源端由 --dart-define 注入 XSOLLA_CLIENT_ID / XSOLLA_PROJECT_ID）。
## 没配就保持空串，账号页会隐藏「用 Xsolla 登录」入口——源端同样在 clientId 为空时直接返回。
## 线上 Flutter 版同样的 projectId（取自线上 main.dart.js），
## 空着会让 Web 端「用 Xsolla 登录」入口整块消失、静默登录也不发请求。
var xsolla_client_id: String = ""
var xsolla_project_id: String = "6db50f41-6a0a-4b9f-a033-8fd7bfaab372"
## Xsolla 沙盒环境：登录走 login-sandbox / sandbox-login-widget，不扣真钱。
## URL 加 ?xsolla_sandbox=0 或环境变量 ZG_XSOLLA_SANDBOX=0 切回生产。
## 注意：这只影响**登录**域名。支付走沙盒还是生产由服务端按账号的
## players.sandbox_payment 决定，客户端传什么都不作数（否则改个请求就能白拿钻石）。
var xsolla_sandbox: bool = true

var is_web: bool = false
var is_mobile: bool = false
var is_debug: bool = false


func _ready() -> void:
	is_web = OS.has_feature("web")
	is_mobile = OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")
	is_debug = OS.is_debug_build()
	xsolla_client_id = OS.get_environment("ZG_XSOLLA_CLIENT_ID")
	var pid := OS.get_environment("ZG_XSOLLA_PROJECT_ID")
	if pid != "":
		xsolla_project_id = pid
	var env_sandbox := OS.get_environment("ZG_XSOLLA_SANDBOX")
	if env_sandbox != "":
		xsolla_sandbox = env_sandbox == "1"
	if is_web:
		var win = JavaScriptBridge.get_interface("window")
		if win != null:
			var loc = win.location
			if loc != null:
				var q := String(loc.search)
				if q.contains("xsolla_sandbox=0"):
					xsolla_sandbox = false
				elif q.contains("xsolla_sandbox=1"):
					xsolla_sandbox = true
	print("[App] %s v%s | platform=%s web=%s mobile=%s" % [
		CLIENT_NAME, GAME_VERSION, OS.get_name(), is_web, is_mobile])


## 当前可用屏幕尺寸（逻辑像素），无窗口环境（headless）回落到设计尺寸
func screen_size() -> Vector2:
	var vp := get_viewport()
	if vp == null:
		return Vector2(DESIGN_SIZE)
	var size := vp.get_visible_rect().size
	if size.x < 16.0 or size.y < 16.0:
		return Vector2(DESIGN_SIZE)
	return size


func is_narrow() -> bool:
	var size := screen_size()
	return size.x < size.y * 1.25


## Xsolla Login 的域名：沙盒与生产只差域名前缀，projectId 不变
func xsolla_login_base() -> String:
	return "https://login-sandbox.xsolla.com" if xsolla_sandbox else "https://login.xsolla.com"


func xsolla_widget_base() -> String:
	return "https://sandbox-login-widget.xsolla.com/latest/" if xsolla_sandbox 			else "https://login-widget.xsolla.com/latest/"
