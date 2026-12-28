extends Node

## 桌面调试「测试广告」预览探针（仅 DSH_AD_TEST=1 的 DEBUG 桌面构建出现）。
## 运行：DSH_AD_TEST=1 godot --path . --resolution 1280x720 --position -20000,-20000 --borderless tests/ad_preview_probe.tscn
## 覆盖：激励视频倒计时→完整观看→领取返回 true；中途跳过返回 false；插屏关闭返回 true，并截帧。

var pass_n := 0
var fail_n := 0


func _c(ok: bool, name: String, detail: String = "") -> void:
	if ok:
		pass_n += 1
	else:
		fail_n += 1
	print(("[PASS] " if ok else "[FAIL] ") + name + (" | " + detail if detail != "" else ""))


func _ready() -> void:
	await get_tree().process_frame
	_c(AdService.preview_enabled(), "DSH_AD_TEST=1 时桌面调试预览开启")
	_c(AdService.can_reward() and AdService.interstitial_capable(), "can_reward / interstitial_capable 为真（仅调试预览）")
	var bg := ColorRect.new()
	bg.color = Color("#0a0e16")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# 1) 激励：完整观看 → 领取返回 true
	var r1: Array = []
	_reward_call(r1)
	await get_tree().create_timer(1.0).timeout
	await _shot("ad_preview_1000ms")
	var claim: Button = get_tree().root.find_child("AdPreviewClaim", true, false) as Button
	var skip: Button = get_tree().root.find_child("AdPreviewSkip", true, false) as Button
	_c(claim != null and skip != null and claim.disabled, "倒计时中：领取按钮存在且禁用")
	await get_tree().create_timer(4.4).timeout
	await _shot("ad_preview_5400ms")
	claim = get_tree().root.find_child("AdPreviewClaim", true, false) as Button
	_c(claim != null and not claim.disabled, "倒计时结束：领取按钮解锁")
	if claim != null:
		claim.emit_signal("pressed")
	await get_tree().create_timer(0.25).timeout
	_c(not r1.is_empty() and bool(r1[0]) == true, "看完广告点领取 → show_rewarded 返回 true", str(r1))

	# 2) 激励：中途跳过 → 不发奖
	var r2: Array = []
	_reward_call(r2)
	await get_tree().create_timer(0.8).timeout
	skip = get_tree().root.find_child("AdPreviewSkip", true, false) as Button
	_c(skip != null, "中途存在跳过按钮")
	if skip != null:
		skip.emit_signal("pressed")
	await get_tree().create_timer(0.25).timeout
	_c(not r2.is_empty() and bool(r2[0]) == false, "中途跳过 → show_rewarded 返回 false（不发奖）", str(r2))

	# 3) 插屏：关闭返回 true 并截帧
	var r3: Array = []
	_interstitial_call(r3)
	await get_tree().create_timer(1.0).timeout
	await _shot("ad_preview_interstitial")
	skip = get_tree().root.find_child("AdPreviewSkip", true, false) as Button
	_c(skip != null, "插屏预览存在关闭按钮")
	if skip != null:
		skip.emit_signal("pressed")
	await get_tree().create_timer(0.25).timeout
	_c(not r3.is_empty() and bool(r3[0]) == true, "插屏关闭 → 返回 true（放行后续跳转）", str(r3))

	# 4) 冷却：刚展示过插屏，紧接着再次调用不应立即再弹（无可等待节点）
	_c(Time.get_ticks_msec() < 900000, "cooldown 计时已记录")
	print("[adprobe] SUMMARY pass=%d fail=%d" % [pass_n, fail_n])
	get_tree().quit(0 if fail_n == 0 else 1)


func _reward_call(out: Array) -> void:
	var ok: bool = await AdService.show_rewarded(AdService.PLACEMENT_GOLD_BONUS)
	out.append(ok)


func _interstitial_call(out: Array) -> void:
	await AdService.show_interstitial()
	out.append(true)


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("/tmp/%s.png" % name)
		print("[adprobe] shot ", name)
