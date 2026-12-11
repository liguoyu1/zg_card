## 玩家能力画像：**只看决策质量，不看胜负**。
##
## 源码 lib/domain/services/player_skill_profile.dart 一比一移植。
## 为什么不用胜率：
##   1. 胜率可以被故意输来操纵（想刷简单 AI 就故意连输几局）；
##   2. 新手期胜率本来就低，用它调难度会把新手继续压到更低，形成死亡螺旋；
##   3. 胜率里混入抽牌运气，而运气与玩家能力无关。
##
## 四个指标都能在单局内观测，且与输赢无关：
##   费用利用率 / 有利交换率 / 空过率 / 平均回合数。
class_name PlayerSkillProfile
extends RefCounted

## 累计回合数（用于归一化空过率）
var turns: int = 0
## 累计可用费用
var mana_available: int = 0
## 累计实际花费
var mana_spent: int = 0
## 做出过的随从交换次数
var trades_made: int = 0
## 其中「赚了」的次数（换掉的目标价值 >= 自己损失）
var trades_won: int = 0
## 明明有费用却没做任何事的回合数
var idle_turns: int = 0
## 已完成的对局数（含与 AI 的对局），用于分阶段
var match_count: int = 0


## 费用利用率 0..1。低于 0.5 说明玩家还不懂「每回合花光费用」
func mana_efficiency() -> float:
	if mana_available <= 0:
		return 0.0
	return clampf(float(mana_spent) / float(mana_available), 0.0, 1.0)


## 有利交换率 0..1。样本太少时返回 0.5（中性），避免前几局被极端值带偏
func trade_quality() -> float:
	if trades_made < 3:
		return 0.5
	return clampf(float(trades_won) / float(trades_made), 0.0, 1.0)


## 空过率 0..1。样本太少时返回 0
func idle_rate() -> float:
	if turns < 3:
		return 0.0
	return clampf(float(idle_turns) / float(turns), 0.0, 1.0)


## 综合能力分 0..100。权重按「对胜负影响大小」分配：
## 费用利用率影响最大（新手最常见的错误就是费用没花完），交换质量次之，空过率再次。
func ability_score() -> float:
	var mana := mana_efficiency() * 55.0
	var trade := trade_quality() * 30.0
	var idle := (1.0 - idle_rate()) * 15.0
	return clampf(mana + trade + idle, 0.0, 100.0)


## 样本是否足够做决策。不足时用保守默认值（宁可让玩家打弱一点）
func has_enough_signal() -> bool:
	return turns >= 6 and match_count >= 1


## 把一回合的观测记进画像（源端 TurnObservation 的消费点）
func record_turn(obs: Dictionary) -> void:
	var avail := int(obs.get("mana_available", 0))
	var spent := int(obs.get("mana_spent", 0))
	var made := int(obs.get("trades_made", 0))
	var won := int(obs.get("trades_won", 0))
	turns += 1
	mana_available += avail
	mana_spent += spent
	trades_made += made
	trades_won += won
	# 空过：有费用但一点没花，且没做交换
	if avail >= 2 and spent == 0 and made == 0:
		idle_turns += 1


func to_stats() -> Dictionary:
	return {
		"skill.turns": turns,
		"skill.mana_available": mana_available,
		"skill.mana_spent": mana_spent,
		"skill.trades_made": trades_made,
		"skill.trades_won": trades_won,
		"skill.idle_turns": idle_turns,
		"skill.match_count": match_count,
	}


static func from_stats(stats: Dictionary) -> PlayerSkillProfile:
	var p := PlayerSkillProfile.new()
	p.turns = int(stats.get("skill.turns", 0))
	p.mana_available = int(stats.get("skill.mana_available", 0))
	p.mana_spent = int(stats.get("skill.mana_spent", 0))
	p.trades_made = int(stats.get("skill.trades_made", 0))
	p.trades_won = int(stats.get("skill.trades_won", 0))
	p.idle_turns = int(stats.get("skill.idle_turns", 0))
	p.match_count = int(stats.get("skill.match_count", 0))
	return p