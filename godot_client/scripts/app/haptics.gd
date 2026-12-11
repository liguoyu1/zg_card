## 震动反馈（Autoload: Haptics）。
##
## Godot 4 没有跨平台统一的震动 API：Android 走 Input.vibrate_handheld()，
## iOS 侧该调用为 no-op（要真震动得接原生插件）。这里做成「有就震、没有就静默」，
## 并且一律先看设置开关，关掉后连调用都不发。
extends Node

const DURATION_MS := 22

func enabled() -> bool:
	return bool(SaveData.get_setting("vibrate", true))

## 轻震：出牌、切页这类确认反馈
func light() -> void:
	if not enabled():
		return
	Input.vibrate_handheld(DURATION_MS)

## 重震：自己受伤、英雄阵亡
func heavy() -> void:
	if not enabled():
		return
	Input.vibrate_handheld(DURATION_MS * 2)
