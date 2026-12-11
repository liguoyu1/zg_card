## 训练关卡表（与 Flutter 版 training_manager.dart 的 allTrainings 逐条对齐）
##
## 10 关，前置关完成才解锁；每关给一枚学习勋章（铜/银/金/特殊）。
## 文案走 Locale 的 training.<id>.name / .description / .reward_<i>，与 Flutter 共用翻译。
class_name TrainingData
extends RefCounted

## 勋章等级：bronze / silver / gold / special（对应 Flutter 的 MedalLevel）
const MEDAL_BRONZE := "bronze"
const MEDAL_SILVER := "silver"
const MEDAL_GOLD := "gold"
const MEDAL_SPECIAL := "special"

## [id, 前置 id, 目标分, AI 难度(0~2), 勋章等级, 奖励条数]
const MISSIONS := [
	{"id": "basic_play", "prereq": "", "target": 100, "difficulty": 0, "medal": MEDAL_BRONZE, "rewards": 1},
	{"id": "attack_teaching", "prereq": "basic_play", "target": 100, "difficulty": 0, "medal": MEDAL_BRONZE, "rewards": 1},
	{"id": "skill_usage", "prereq": "basic_play", "target": 100, "difficulty": 0, "medal": MEDAL_BRONZE, "rewards": 1},
	{"id": "battlecry", "prereq": "attack_teaching", "target": 100, "difficulty": 1, "medal": MEDAL_SILVER, "rewards": 1},
	{"id": "deathrattle", "prereq": "attack_teaching", "target": 100, "difficulty": 1, "medal": MEDAL_SILVER, "rewards": 1},
	{"id": "spell_mastery", "prereq": "skill_usage", "target": 100, "difficulty": 1, "medal": MEDAL_SILVER, "rewards": 1},
	{"id": "combo_skills", "prereq": "spell_mastery", "target": 100, "difficulty": 1, "medal": MEDAL_GOLD, "rewards": 1},
	{"id": "class_strategy", "prereq": "battlecry", "target": 100, "difficulty": 2, "medal": MEDAL_SILVER, "rewards": 1},
	{"id": "deck_building", "prereq": "class_strategy", "target": 100, "difficulty": 2, "medal": MEDAL_GOLD, "rewards": 1},
	{"id": "battle_tactics", "prereq": "deck_building", "target": 100, "difficulty": 2, "medal": MEDAL_SPECIAL, "rewards": 2},
]

const STATUS_LOCKED := "locked"
const STATUS_UNLOCKED := "unlocked"
const STATUS_COMPLETED := "completed"


static func mission(training_id: String) -> Dictionary:
	for m in MISSIONS:
		if str(m["id"]) == training_id:
			return m
	return {}


static func mission_name(training_id: String) -> String:
	return Locale.t("training.%s.name" % training_id, {}, training_id)


static func mission_desc(training_id: String) -> String:
	return Locale.t("training.%s.description" % training_id, {}, "")


static func reward_text(training_id: String, index: int) -> String:
	return Locale.t("training.%s.reward_%d" % [training_id, index], {}, "")


static func status_text(status: String) -> String:
	match status:
		STATUS_UNLOCKED:
			return Locale.t("training.playable", {}, "Playable")
		STATUS_COMPLETED:
			return Locale.t("training.completed", {}, "Completed")
		_:
			return Locale.t("training.locked", {}, "Locked")


static func status_color(status: String) -> Color:
	match status:
		STATUS_UNLOCKED:
			return UI.OK_GREEN
		STATUS_COMPLETED:
			return Color("#6ea0d8")
		_:
			return UI.TEXT_DIM


static func medal_color(level: String) -> Color:
	match level:
		MEDAL_SILVER:
			return Color("#b9c1cc")
		MEDAL_GOLD:
			return UI.GOLD
		MEDAL_SPECIAL:
			return Color("#9c7fc9")
		_:
			return Color("#a9744f")