## 换牌页离屏渲染探针：把整屏存成 png，用来肉眼验收版式。
##
##   SHOT_OUT=/tmp/m.png PROBE_SIZE=1280x720 godot --display-driver headless \
##     --rendering-driver vulkan --path . tests/shot_mulligan.tscn
##
## 全程不开窗口、不抢焦点。
extends Node


func _ready() -> void:
	get_tree().current_scene = null
	var vp_env := OS.get_environment("PROBE_SIZE")
	var size := Vector2(1280, 720)
	if vp_env.contains("x"):
		var parts := vp_env.split("x")
		size = Vector2(float(parts[0]), float(parts[1]))
	get_window().size = Vector2i(size)
	await get_tree().process_frame

	Router.payload = {"mode": "normal"}
	var scene: PackedScene = load(AppConfig.SCENE_BATTLE)
	var battle: Node = scene.instantiate()
	add_child(battle)
	await _wait(1.8)

	for i in range(3):
		await get_tree().process_frame
	RenderingServer.force_draw(true)
	await get_tree().process_frame

	var img := get_viewport().get_texture().get_image()
	var out := OS.get_environment("SHOT_OUT")
	if out == "":
		out = "/tmp/mulligan_shot.png"
	var err := img.save_png(out)
	print("[shot] %s size=%s err=%d" % [out, img.get_size(), err])
	get_tree().quit()


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout