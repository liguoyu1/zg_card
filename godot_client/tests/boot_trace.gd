extends Node

## 启动进度轨迹：无头跑一遍 BootLoader，按时间打印进度与阶段，
## 用来验证「进度条确实在走、且由真实步骤驱动」而不是空条。
## 用法：godot --headless --path . tests/boot_trace.tscn


func _ready() -> void:
	await get_tree().process_frame
	var loader := BootLoader.new()
	var t := 0.0
	var next_report := 0.0
	var frames := 0
	print("[boot-trace] 起始 %.1f%%  阶段=%s" % [loader.progress() * 100.0, loader.stage_key()])
	while not loader.is_done() and t < 12.0:
		loader.step(1.0 / 60.0)
		t += 1.0 / 60.0
		frames += 1
		if t >= next_report:
			next_report += 0.25
			print("[boot-trace] t=%4.2fs  %5.1f%%  阶段=%s  细项=%s" % [
					t, loader.progress() * 100.0, loader.stage_key(), loader.detail()])
	print("[boot-trace] 完成=%s  帧数=%d  用时≈%.2fs  失败=%s" % [
			str(loader.is_done()), frames, t, loader.failed()])
	get_tree().quit(0 if loader.is_done() else 1)