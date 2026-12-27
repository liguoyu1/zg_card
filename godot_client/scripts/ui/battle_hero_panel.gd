## 战斗页英雄条外框：高度按屏高分两档，不向父级传导子内容最小高度。
## CJK 字体行高 + 34px 血徽章会把 PanelContainer 撑高；这里用 clip_contents 锁死高度，
## 避免在 720p 横屏把战场/手牌/「结束回合」挤出视口。
## 2026-12-27：紧凑档 60 -> 48（范式重构后英雄条不再有深底横带，只是一行浮在背景上的
## 头像+血量+法力信息），单行内容（头像 40 / 血徽章 34）仍放得下，省下的高度归战场。
extends Control

const MAX_H_COMPACT := 56.0
const MAX_H_ROOMY := 92.0

func _target_h() -> float:
	if get_viewport() == null:
		return MAX_H_COMPACT
	return MAX_H_COMPACT if get_viewport_rect().size.y <= 760.0 else MAX_H_ROOMY

func _ready() -> void:
	clip_contents = true
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	# 保留调用方给的宽度（HUD 里要占固定一段），只接管高度
	custom_minimum_size = Vector2(custom_minimum_size.x, _target_h())

func _get_minimum_size() -> Vector2:
	# 宽度必须尊重调用方给的 custom_minimum_size.x（HUD 里要占固定一段），
	# 只锁高度：子内容高度不向父级传导。
	return Vector2(custom_minimum_size.x, _target_h())
