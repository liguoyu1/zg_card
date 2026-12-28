extends Node

## VFX 素材/Shader 展示探针：离屏渲染各构件并截多帧，验收美术质量。
## 用法：godot --path . --resolution 1280x720 --position -20000,-20000 --borderless tests/vfx_showcase_probe.tscn
## 输出 /tmp/vfx_show_*.png

var layer: Control

func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#0a0e16")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	layer = Control.new()
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layer)
	await get_tree().process_frame
	await get_tree().process_frame
	var vp := get_viewport().get_visible_rect().size
	print("[vfx] vp=", vp)
	# 上排：出牌命中（随从召唤）、受击星芒、刀光、光束
	# 下排：阴阳家太极、通用学派旋涡、符阵+光尘（英雄技能）、烟雾
	BattleVfx.runes(layer, Vector2(180, 180), 190, Color(1.0, 0.86, 0.55, 0.9), 1.2, 0.4, 0.7)
	BattleVfx.shockwave(layer, Vector2(180, 180), 190, Color(1.0, 0.85, 0.55, 0.9), 0.9, 0.09, 0.3)
	BattleVfx.sparks(layer, Vector2(180, 180), Color(1.0, 0.82, 0.45, 0.95), 14, 190.0, 20.0, 0.0, TAU, 1.4)
	BattleVfx.vortex(layer, Vector2(470, 190), 360, Color(0.66, 0.53, 0.83, 1.0), Color(1.0, 0.9, 0.68, 1.0), 1, 1.6, 1.0)
	BattleVfx.vortex(layer, Vector2(830, 190), 360, Color(0.37, 0.72, 0.63, 1.0), Color(0.95, 1.0, 0.85, 1.0), 0, 0.72, 1.0)
	BattleVfx.motes(layer, Vector2(1140, 240), Color(1.0, 0.86, 0.5, 0.95), 26, 90.0, 130.0, 1.4, 16.0)
	BattleVfx.slash(layer, Vector2(250, 470), -0.6, 240.0, Color(1.0, 0.94, 0.75, 0.95), 0.9)
	BattleVfx.trail(layer, Vector2(380, 520), Vector2(700, 470), Color(1.0, 0.86, 0.55, 0.85), 16.0, 1.2)
	BattleVfx.smoke(layer, Vector2(830, 500), Color(1.0, 0.8, 0.55, 0.6), 6, 36.0, 10.0, 1.4, 110.0, true)
	BattleVfx.ink(layer, Vector2(1080, 500), 220, Color(0.56, 0.44, 0.78, 0.65), 1.2, true)
	BattleVfx.star(layer, Vector2(1080, 410), 180, Color(1.0, 0.95, 0.82, 0.95), 0.9)
	await _wait_shot(0.16, "vfx_show_160")
	await _wait_shot(0.16, "vfx_show_320")
	await _wait_shot(0.25, "vfx_show_570")
	await _wait_shot(0.35, "vfx_show_920")
	get_tree().quit(0)


func _wait_shot(t: float, name: String) -> void:
	await get_tree().create_timer(t).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("/tmp/%s.png" % name)
		print("[vfx] shot ", name)
