## 战斗页英雄条外框：高度按屏高分两档，不向父级传导子内容最小高度。
## CJK 字体行高 + 34px 血徽章会把 PanelContainer 撑高；这里用 clip_contents 锁死高度，
## 避免在 720p 横屏把战场/手牌/「结束回合」挤出视口。
## 2026-12-27：紧凑档 72 -> 60（60 高减去面板上下 margin 后，英雄攻击热区
## 正好 44px），单行信息（头像 40 + 徽章 34）仍放得下，省下的垂直空间让给战场。
extends Control

const MAX_H_COMPACT := 60.0
const MAX_H_ROOMY := 92.0

func _target_h() -> float:
	if get_viewport() == null:
		return MAX_H_COMPACT
	return MAX_H_COMPACT if get_viewport_rect().size.y <= 760.0 else MAX_H_ROOMY

func _ready() -> void:
	clip_contents = true
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	custom_minimum_size = Vector2(0, _target_h())

func _get_minimum_size() -> Vector2:
	return Vector2(0, _target_h())
