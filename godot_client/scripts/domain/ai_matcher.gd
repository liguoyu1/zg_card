## AI 匹配器：决定这一局该给玩家什么强度的对手。
##
## 源码 lib/domain/services/ai_matcher.dart 一比一移植。三个输入一个输出：
##   profile        玩家能力画像（决策质量）
##   match_count    已完成对局数（决定处于哪个阶段）
##   （局内血量/场面）只用于判断要不要开「翻盘窗口」，不参与定档
##
## 输出难度档位 + 是否允许放水翻盘。
class_name AiMatcher
extends RefCounted

## 前 N 局是教学期：必须让玩家赢。
##
## 这不是作弊 —— 新手还没有能力判断游戏好不好玩，先让他赢两局建立
## 「我能玩这个游戏」的认知，再开始真正的对抗。
## 行业数据：新手前 3 局全输的留存，比前 3 局全赢低一半以上。
const TUTORIAL_MATCHES := 3


## 各阶段目标胜率。玩家感知到的难度，本质是「我赢的概率」
static func target_win_rate(match_count: int) -> float:
	if match_count < TUTORIAL_MATCHES:
		return 0.85   # 教学期
	if match_count < 10:
		return 0.65   # 上手期
	if match_count < 30:
		return 0.55   # 进阶期
	return 0.50       # 长期：公平对抗


## 从能力画像 + 阶段推出技能档位（返回值是 AiController.Difficulty）。
##
## 逻辑：能力分决定「基准档」，阶段上限决定「不许超过哪一档」。
## 教学期无论能力分多高都用最弱档；之后能力分落在哪一段用哪一档，
## 但不超过该阶段允许的上限。
static func skill_for(profile: PlayerSkillProfile, match_count: int) -> int:
	# 信号不足：给最弱档。宁可让新手赢得容易，也不要一上来就打不过
	if profile == null or not profile.has_enough_signal():
		return AiController.Difficulty.EASY

	var score := profile.ability_score()

	# 教学期强制最弱
	if match_count < TUTORIAL_MATCHES:
		return AiController.Difficulty.EASY

	# 能力分 → 基准档
	var base := AiController.Difficulty.EASY
	if score < 35.0:
		base = AiController.Difficulty.EASY
	elif score < 60.0:
		base = AiController.Difficulty.NORMAL
	elif score < 80.0:
		base = AiController.Difficulty.HARD
	else:
		base = AiController.Difficulty.ABYSS

	# 阶段上限：早期不允许直接顶到最高档（否则玩家会觉得难度突然跳变）
	var cap := 1
	if match_count >= 30:
		cap = 3
	elif match_count >= 10:
		cap = 2
	return mini(base, cap)


## 是否允许在局内给玩家翻盘窗口。
##
## 只在「明显输定」时开启（血量差 >= 15 且场面差 >= 6）。
## 目的是让玩家觉得「差一点就赢了」而不是「被彻底碾死」——
## 前者会再来一局，后者会退游戏。
static func allow_catch_up_window(player_health: int, opponent_health: int,
		player_board_attack: int, opponent_board_attack: int) -> bool:
	var health_gap := opponent_health - player_health
	var board_gap := opponent_board_attack - player_board_attack
	return health_gap >= 15 and board_gap >= 6


## 完整决策：这一局用哪个档位、是否允许放水
static func match(profile: PlayerSkillProfile, match_count: int,
		player_health: int = 30, opponent_health: int = 30,
		player_board_attack: int = 0, opponent_board_attack: int = 0) -> Dictionary:
	return {
		"skill": skill_for(profile, match_count),
		"catch_up_window": allow_catch_up_window(player_health, opponent_health,
				player_board_attack, opponent_board_attack),
	}