extends Node

## 暂停菜单 / 退出确认弹窗探针（离屏截帧 + 计时冻结校验）。
## 用法：DSH_START_SCREEN= godot --path . --resolution 1280x720 \
##       --position -20000,-20000 --borderless tests/pause_dialog_probe.tscn
## 输出 /tmp/pause_<w>.png /tmp/exit_confirm_<w>.png

var _screen: Node = null

func _ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	Router.current = "battle"
	Router.payload = {"online": false, "no_mulligan": true}
	_screen = (load("res://scenes/battle.tscn") as PackedScene).instantiate()
	add_child(_screen)
	await get_tree().create_timer(1.6).timeout
	var vp := get_viewport().get_visible_rect().size
	var tag := "%dx%d" % [int(vp.x), int(vp.y)]
	var t0: float = float(_screen.get("_turn_left"))
	_screen.call("_set_paused", true)
	await get_tree().create_timer(1.1).timeout
	var t1: float = float(_screen.get("_turn_left"))
	print("[pause_probe] paused=", _screen.get("_ai_paused"), " turn_left before=", snapped(t0, 0.01),
			" after 1.1s=", snapped(t1, 0.01), " frozen=", absf(t0 - t1) < 0.05)
	await _shot("pause_%s" % tag)
	_screen.call("_confirm_exit")
	await get_tree().create_timer(0.4).timeout
	print("[pause_probe] confirm_overlay=", _screen.get("_confirm_overlay") != null)
	await _shot("exit_confirm_%s" % tag)
	get_tree().quit(0)


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("/tmp/%s.png" % name)
		print("[pause_probe] shot ", name)
