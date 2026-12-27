## 战斗页英雄条外框：高度按屏高分两档，不向父级传导子内容最小高度。
## CJK 字体行高 + 34px 血徽章会把 PanelContainer 撑高；这里用 clip_contents 锁死高度，
## 避免在 720p 横屏把战场/手牌/「结束回合」挤出视口。
## 2026-12-27：紧凑档 60 -> 48（范式重构后英雄条不再有深底横带，只是一行浮在背景上的
## 头像+血量+法力信息），单行内容（头像 40 / 血徽章 34）仍放得下，省下的高度归战场。
extends Control

const MAX_H_COMPACT := 56.0
const MAX_H_ROOMY := 92.0

## 调用方强制指定高度（>0 生效）。左下角的两行英雄块需要比单行 HUD 更高的高度，
## 但它的宽度/行数由 battle_screen 决定，这里只负责不把子内容高度传导给父级。
var force_h: float = 0.0

func _target_h() -> float:
	if force_h > 0.0:
		return force_h
	if get_viewport() == null:
		return MAX_H_COMPACT
	return MAX_H_COMPACT if get_viewport_rect().size.y <= 760.0 else MAX_H_ROOMY

func _ready() -> void:
	clip_contents = true
	# 纵向对齐由调用方决定：顶部对手条 SHRINK_BEGIN，左下角我方块 SHRINK_END。
	# 这里再强写 SHRINK_BEGIN 会把「左下角」变成「贴手牌带上沿」，正是用户说的「放中间」。
	# 保留调用方给的宽度，只接管高度
	custom_minimum_size = Vector2(custom_minimum_size.x, _target_h())

func _get_minimum_size() -> Vector2:
	# 宽度必须尊重调用方给的 custom_minimum_size.x（HUD 里要占固定一段），
	# 只锁高度：子内容高度不向父级传导。
	return Vector2(custom_minimum_size.x, _target_h())
