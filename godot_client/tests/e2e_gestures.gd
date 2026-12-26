extends Node
## 非 Button 手势/输入专项：设置页两个音量滑条（HSlider）真实拖动（value 改变触发 value_changed）
## 必须把新值持久化进 SaveData 的音效/音乐设置，并确认滑条视觉值随之改变。
## 用法：godot --headless --path . tests/e2e_gestures.tscn（需隔离存档，见 run_ui_walk.sh 同款备份）
func _ready() -> void:
	get_tree().current_scene = null
	get_window().size = Vector2i(1280, 720)
	await get_tree().process_frame
	Router.test_intercept = true
	Router.current = "settings"
	Router.payload = {}
	var packed := load("res://scenes/settings.tscn") as PackedScene
	var inst := packed.instantiate()
	add_child(inst)
	await get_tree().create_timer(0.7).timeout
	var sliders: Array = []
	_collect_sliders(inst, sliders)
	print("GESTURE sliders_found=%d" % sliders.size())
	var ok := sliders.size() >= 2
	for i in sliders.size():
		var s: HSlider = sliders[i]
		var before_sfx = float(SaveData.get_setting("sfx", 0.8))
		var before_mus = float(SaveData.get_setting("music", 0.35))
		var target := 0.25 if s.value > 0.5 else 0.75
		s.value = target   # 触发 Range.value_changed，等同拖动后落值
		await get_tree().create_timer(0.25).timeout
		var after_sfx = float(SaveData.get_setting("sfx", 0.8))
		var after_mus = float(SaveData.get_setting("music", 0.35))
		var which := "sfx" if absf(after_sfx - before_sfx) > 0.001 else ("music" if absf(after_mus - before_mus) > 0.001 else "none")
		var stored: float = after_sfx if which == "sfx" else after_mus
		var good := which != "none" and absf(stored - target) < 0.02 and absf(s.value - target) < 0.001
		print("GESTURE slider[%d] value %.2f→%.2f persisted(%s)=%.2f %s" % [i, before_sfx if which == "sfx" else before_mus, s.value, which, stored, "PASS" if good else "FAIL"])
		ok = ok and good
	# 语言下拉框（OptionButton）：选一个与当前不同的语言，触发 item_selected，断言 Locale.code 立即切换
	var pickers: Array = []
	_collect_options(inst, pickers)
	print("GESTURE optionbuttons_found=%d" % pickers.size())
	if not pickers.is_empty():
		var ob: OptionButton = pickers[0]
		var cur: String = Locale.code
		var target_idx := -1
		for i in ob.item_count:
			if str(ob.get_item_metadata(i)) != cur:
				target_idx = i
				break
		if target_idx >= 0:
			var want := str(ob.get_item_metadata(target_idx))
			ob.select(target_idx)
			ob.emit_signal("item_selected", target_idx)
			await get_tree().create_timer(0.35).timeout
			var got: String = Locale.code
			var good_lang := got == want
			print("GESTURE language %s→%s %s" % [cur, got, "PASS" if good_lang else "FAIL"])
			ok = ok and good_lang
		else:
			print("GESTURE language FAIL no alternate option")
			ok = false
	print("GESTURE SUMMARY ok=%s" % str(ok))
	if is_instance_valid(inst):
		inst.queue_free()
	get_tree().quit(0 if ok else 1)


func _collect_options(node: Node, out: Array) -> void:
	if node is OptionButton and (node as CanvasItem).is_visible_in_tree():
		out.append(node)
	for c in node.get_children():
		_collect_options(c, out)

func _collect_sliders(node: Node, out: Array) -> void:
	if node is HSlider and (node as CanvasItem).is_visible_in_tree():
		out.append(node)
	for c in node.get_children():
		_collect_sliders(c, out)
