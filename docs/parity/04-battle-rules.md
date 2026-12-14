# 04 · 对局规则 / 卡牌效果 / AI / 结算 / ELO 对齐

- 权威实现：Flutter `lib/domain/services/*` + `lib/presentation/screens/game_screen.dart`（线上已跑）
- 对照实现：Godot `godot_client/scripts/domain/*` + `scripts/ui/battle_screen.gd` + `scripts/meta/meta_state.gd`
- 记录方式：只记事实（file:line），数值一律写具体数字

## 1. 回合流程

| 行为点 | Flutter(file:line) | Godot(file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 法力上限成长曲线 | `game_provider.dart:50,60` 初始 `mana=1,maxMana=1`；每回合 `game_rules.dart:416` `clamp(maxMana+1,0,10)` → 实际曲线 **2,3,4…10**（首回合 2 费） | `battle_engine.gd:37-38` 初始 `max_mana=0,mana=0`；`battle_engine.gd:114-115` `mini(+1,10)` → 曲线 **1,2,3…10**（首回合 1 费） | 差异 | Godot 首回合少 1 费、晚 1 回合封顶（第 10 回合 vs 第 9 回合）；与线上手感不同 |
| 起手换牌 | 无。`game_provider.dart:74` 设 `phase=mulligan`，但全仓无换牌 UI/逻辑，首回合直接开打（`game_screen.dart:648` `_startFirstTurn`） | `battle_engine.gd:58-74` `mulligan_replace` 支持任意张换回并补抽；`battle_screen.gd:1838-1900` 换牌界面 | 差异 | Godot 多出线上不存在的阶段；且换牌重洗改变开局分布（联机时 `battle_screen.gd:122-124` 才自动 keep） |
| 首回合抽牌 | 每回合都抽 1（`game_rules.dart:428-435`，首次 `startTurn` 也抽）→ 先手首回合 **5 张** | `battle_engine.gd:120-125` 仅 `turn_number > 1` 才抽 → 先手首回合 **4 张**，后手首回合 5 张 | 差异 | 双方开局手牌数不同；Godot 先手等于少一张牌，无硬币补偿 |
| 疲劳伤害 | `game_rules.dart:437-440` 计数器每次 +1，伤害 = 计数器（1,2,3…），直接扣血不吃护甲 | `player_state.gd:84-88` `fatigue += 1`；`take_hero_damage(fatigue, true)`（`player_state.gd:97-107`，ignore_armor） | 一致 | 同类实现，仅触发时机不同（见胜负判定） |
| 手牌上限 | `game_rules.dart:13` `maxHandSize=10`；满手时抽到的牌**直接丢弃**（`game_rules.dart:433-435`，无爆牌伤害） | `battle_rules.gd:5` `MAX_HAND=10`；`player_state.gd:84-93` 满手 return null，牌同样消失 | 一致 | 线上也没有爆牌伤害，此点不构成回归 |
| 场面上限 | `game_rules.dart:16` `maxBoardSize=7`；出牌时 `game_rules.dart:134` 判满 | `battle_rules.gd:6` `MAX_BOARD=7`；`battle_rules.gd:19-20` + `player_state.gd:38-39` | 一致 | — |
| 回合时长 | 20 秒，超时自动结束回合（`game_screen.dart:461-467`） | `battle_screen.gd:64` `TURN_SECONDS=20`；`battle_screen.gd:149-172` 超时 `_on_end_turn()` | 一致 | — |
| 英雄技能每回合一次 | **无 used 标记**：`game_screen.dart:1611-1619` 只判 `mana < 2`，`game_provider.dart:126-134` 也不设限 → 4 费可连放 2 次 | `battle_engine.gd:94` 回合开始 `hero_power_used=false`；`battle_engine.gd:360-366` `can_use_hero_power` 拦截 | 差异 | Godot 修掉了线上「一回合多次技能」漏洞；属规则收紧，需确认是否要跟线上一起保留 bug |
| 英雄技能费用/效果 | `hero_power.dart:47-54` 护甲 +2；`:65-100` +1/+1；`:111-119` 沉默；`:158-170` 召唤 1/1；`:186-196` 随机 1-2 伤；`:210-216` 抽 1；`:236-243` 治疗 2；`:262-268` 单点 1 伤；统一 `mana-2` | `battle_engine.gd:379-418` 同一组：护甲 +2 / +1+1 / 沉默 / 召唤 `t_xiaojiguan` / `rng.next_range(1,2)` / 抽 1 / 治疗 2（`HEAL_CAP=40`）/ 1 伤；`HERO_POWER_COST=2` | 一致 | 数值完全对齐 |
| 破釜沉舟（pending death） | `game_rules.dart:407-410` 下回合移除，亡语不触发 | `battle_engine.gd:102-109` 同（`silent:true`） | 一致 | — |

## 2. 关键数值

| 行为点 | Flutter(file:line) | Godot(file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 初始血量 | `game_rules.dart:19` 固定 `initialHealth=30`（冒险用 `runHp` 覆盖，`game_provider.dart:49,59`） | `battle_rules.gd:7` `INITIAL_HEALTH=30`，但实际取英雄数据 `battle_engine.gd:36` `hero.health` | 差异 | Flutter 忽略英雄自带 HP；Godot 一旦某英雄 HP≠30 即分叉 |
| 卡组张数 | `neutral_cards.dart:170-174` = 本学派 15 + 中立 15 = **30**，不足不补 | `card_db.gd:268-281` = 15 + 15 = 30，**不足 30 用中立牌循环补齐** | 差异 | 新学派牌池不满时 Godot 出现重复牌、Flutter 少于 30 张（疲劳提前） |
| 每回合抽牌数 | `game_rules.dart:25` `cardsPerTurn=1`（常量实际未被引用，`startTurn` 固定抽 1） | 固定抽 1（`battle_engine.gd:121`） | 一致 | — |
| 治疗上限 | `effects.dart:72` 初始生命 +10 = **40**；但吸血**不封顶**（`game_rules.dart:271-275`） | `battle_rules.gd:11` `HEAL_CAP=40`，吸血也封顶（`battle_engine.gd:292-294,312-314`） | 差异 | Flutter 吸血可无限叠血；Godot 已收敛到 40 |
| 护甲吸收 | `game_rules.dart:300-307`（英雄攻击）、`game_rules.dart:338-346`（随从打脸）先扣护甲 | `player_state.gd:97-107` 统一 `take_hero_damage` | 一致 | — |
| 疲劳穿甲 | 疲劳直接改 `health`，不吃护甲（`game_rules.dart:440`） | 疲劳 `ignore_armor=true`（`player_state.gd:87`） | 一致 | — |

## 3. 卡牌效果执行

| 行为点 | Flutter(file:line) | Godot(file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 法术效果表规模 | `spell_system.dart:90-193` `_spellEffects` **66** 张；目标规则 `:194-222` **22** 张 | `effect_table.gd` `SPELLS` **66** 张；`SPELL_TARGETS` **22** 张 | 一致 | 法术覆盖面 1:1 |
| 战吼/亡语表规模 | `effect_executor.dart:203-...` 战吼+亡语合计 **85** 张卡 | `effect_table.gd` `BATTLECRIES` **72** + `DEATHRATTLES` **13** = **85** | 一致 | 覆盖面 1:1 |
| 武器佩戴/学派共振 | `spell_system.dart:223-262`（表为空，走 `executeWeaponEquip` 硬编码） | `effect_table.gd` `WEAPON_EQUIP`/`WEAPON_RESONANCE` 为空表 + `battle_engine.gd:195-210` 硬编码 | 一致 | 同为「无表实现」 |
| 效果算子覆盖 | 类式：`effects.dart` + `spell_effects.dart` 共 **56** 个 Effect 类 | 字符串算子：`effect_engine.gd:43-358` 共 **44** 个 op | 差异（形态） | 两边语义可对齐，但 Godot 用字符串 op，缺静态检查；新增卡需同时改表+引擎 |
| Flutter 有、Godot 无的效果类型 | `CopyEffect` / `TransformEffect` / `ComboEffect` / `ConditionalEffect` / `DiscardEffect` / `SilenceEffect`（单体纯沉默）/ `WeaponEffect` | `effect_engine.gd` op 列表无 `copy` / `transform` / `discard` / 单体 `silence`（只有 `silence_freeze`、`silence_all`、`silence_random_enemy`） | 缺失 | 前 5 类在 Flutter 表内**也无引用**（死代码）；真正风险是 `SilenceEffect`——目前靠 `silence_freeze` 顶替，冻结行为会顺带加上 |
| 组合（Combo）系统 | `combo_system.dart:7-48` 5 个配方；`:68-80` 效果分支 | `effect_table.gd:284-306` 同 5 个配方（id/卡对/名字一致） | 一致 | — |
| 融合系统 | `fusion_system.dart:1-57`（3 张同名合成、尘价 25/100/400/1600） | 无对应文件 | 缺失 | 两边均**未接入战斗流程**（`FusionSystem.` 零引用），属卡牌养成而非对局，可延后 |
| 发现（三选一） | `spell_effects.dart` `DiscoverEffect` + `game_provider.dart:84-95` | `battle_engine.gd:462-471` `pick_discover` / `auto_resolve_discover`（guard 10） | 一致 | — |

## 4. 关键词机制

| 行为点 | Flutter(file:line) | Godot(file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 关键词集合 | `card.dart:12-26`：battlecry/deathrattle/charge/taunt/divineShield/poisonous/windfury/inspire/lifesteal/stealth/silence/combo/draw（13 个） | `enums.gd:20-32` 位掩码 13 个同名同序 | 一致 | 枚举 1:1 |
| 战吼 | `game_rules.dart:167-169` 出牌后执行；表 72 条 | `battle_engine.gd:181-194` 随从、`:195-205` 武器 | 一致 | — |
| 亡语 | `game_rules.dart:277-279`（攻击）、`:391`（消灭）、`:321`（武器耐久归零） | `battle_engine.gd:296-299`（`kill_minion`）、`:347-353`（武器碎裂） | 一致 | 两边都遵守「先移除再触发」 |
| 嘲讽 | `game_rules.dart:201-203`、`:289`、`:331` 强制 | `battle_rules.gd:26-30`；`battle_engine.gd:251-255` | 一致 | — |
| 冲锋 | `card.hasCharge` → `is_dormant=false`（`game_rules.dart:33,138`） | `battle_engine.gd:185` | 一致 | — |
| 圣盾 | `game_rules.dart:216-220`（目标）、`:233-237`（攻击方） | `battle_engine.gd:274-289` 先判盾后扣血 | 一致 | — |
| 风怒 | `game_rules.dart:252-262` 第一次攻击不清标记 | `battle_engine.gd:318-323` `_mark_attacked` | 一致 | — |
| 剧毒 | `game_rules.dart:66-69` 恶心实现：`attackerDamage = attacker.health` | `battle_rules.gd:37-38` `to_attacker = maxi(to_attacker, attacker.health)` | 差异（数值） | 两边都**没有正确实现「剧毒秒杀防守方」**；Godot 在多攻防守方时让攻击方多吃伤害。共同 bug，Godot 又自成一套 |
| 吸血 | `game_rules.dart:271-275`（随从）、`:361-364`（打脸）**无封顶** | `battle_engine.gd:292-294,312-314` 封顶 40 | 差异 | 见 §2 治疗上限 |
| 潜行 | 仅 `card.dart:98` getter，无任何攻击/取目标拦截 | 仅 `battle_rules.gd:61` 文本标签，无拦截 | 一致（都未实现） | 潜行随从可被直接选为攻击目标；两边同 bug |
| 激励 | 仅枚举（`card.dart:20`），无触发逻辑 | 仅位掩码（`enums.gd:27`），无触发逻辑 | 一致（都未实现） | — |
| 沉默 | `game_rules.dart:370-381` 清 `keywords` | `battle_engine.gd:395` `keywords = 0`（英雄技能）、`effect_engine.gd:199-221` 沉默系 op | 一致 | — |
| 冻结 | `spell_effects.dart:343-361` `SilenceAndFreezeEffect`；冻结非关键词，靠 `is_dormant` 表达 | `effect_engine.gd:222-226` `freeze_all` 等 | 差异（实现方式） | Godot 无独立冻结状态位，与源头像一致就无法区分「冰冻 1 回合」与「休眠」 |

## 5. AI

| 行为点 | Flutter(file:line) | Godot(file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 难度分级 | `ai_controller.dart:15-24` 四档 simple/normal/hard/abyss | `ai_controller.gd:14-20` EASY/NORMAL/HARD/ABYSS 四档同名 | 一致 | — |
| 档位参数 | `ai_controller.dart:15-24` mistake 0.45/0.22/0.08/0.00；seesLethal F/T/T/T；tradesWell F/F/T/T；plansAhead F/F/T/T | `ai_controller.gd:17-20` 同 4 组数组，逐值相同 | 一致 | — |
| 难度取值来源 | 玩家菜单传入 `widget.difficulty`（`game_screen.dart:204-208`），局内由 `AdaptiveAi` 降档 | 设置/payload：`battle_screen.gd:245` `difficulty` 默认 1，`:288` `AiController.new(engine, diff)`；无降档 | 差异 | Godot 无「翻盘窗口」实际生效路径（`ai_matcher.gd:72-76` 算出 `catch_up_window` 无人消费） |
| 单卡评分权重 | `ai_brain.dart:96-114` 随从 `atk*1.0 + hp*0.9`；嘲讽 `+2.0 + 对手场攻*0.35`；冲锋 +2.5；战吼 +1.5；亡语 +1.0；法术有值 +3.0；武器 +2.0；统一 `- cost*0.15` | `ai_controller.gd:93-111` 随从 `(atk+hp)*1.2 - cost*0.6`；嘲讽 +1.5；冲锋 +2.0；圣盾 +2.0；战吼/亡语 +1.0；武器 `atk*1.5+hp*0.8-cost*0.4`（已有武器再 -1.0）；场满 -10 | 差异 | 权重体系不同：Godot 认圣盾、Flutter 认对手场攻压强；同一手牌两边出牌顺序会不同 |
| 法术价值判定 | `ai_brain.dart:107-110,127-139` 无有效目标直接 -100（永不出手） | `ai_controller.gd:113-133` 按 op 类型加权（伤害 2.6、抽牌 1.2/张、治疗 1.0、buff 1.4、召唤 1.6、消灭 3.0、沉默 1.2），未知 op 兜底 +0.8 | 差异 | Flutter 绝不空放；Godot 未知 op 一律 +0.8，会空放未分类法术 |
| 犯错模型 | `ai_brain.dart:76-84` 出牌阶段「交换相邻两张」；`:120-122` 评分噪声 `±8.0*mistake`；`:252-256` 攻击选次优目标 | `ai_controller.gd:71-76` 同 `±8.0*mistake` 噪声；`:219-222` 攻击手滑选其它目标 | 差异（出牌） | 噪声公式一致；但 Flutter 的「顺序抖动」被 Godot 换成「重新打分」，低档位表现更像随机 |
| 斩杀判断 | `ai_brain.dart:57-59,155-186` 场面攻击 + 手牌直伤 ≥ 对手血+甲；对手有嘲讽则放弃；`:207-209` 攻击侧再判 | `ai_controller.gd:151-162` 只累加**场面剩余攻击**，不含手牌直伤 | 差异 | Godot 会漏斩杀（手里有火球时不算），高档位也会错过致命回合 |
| 交换评分 | `ai_brain.dart:229-246` 白吃 +6.0、平换 +1.0、白送 -5.0、互不掉血 -1.0；目标攻击 ≥4 再 +2.0 | `ai_controller.gd:196-212` 同 6.0/1.0/-5.0/-1.0，`c.attack >= 4` +2.0 | 一致 | — |
| 亏本不出手 | `ai_brain.dart:259-261` `plansAhead` 且 `score<0` → 不打 | `ai_controller.gd:225-226` 同 | 一致 | — |
| 匹配逻辑（阶段/上限） | `ai_matcher.dart:20` tutorial 3 局；`:23-28` 目标胜率 0.85/0.65/0.55/0.50；`:40-57` 能力分阈值 35/60/80；`:60-66` cap 1/2/3（<10、<30） | `ai_matcher.gd:17` 同 3 局；`:21-28` 同 0.85/0.65/0.55/0.50；`:48-56` 同 35/60/80；`:59-64` 同 cap | 一致 | `target_win_rate` 两边都**未被消费**（死代码） |
| 匹配结果去向 | 只用于 `hero_select_screen.dart:118` 推荐档 | 只用于 `hero_select.gd:33` 推荐档 | 一致 | 真实对局难度由玩家自选，不做自适应 |

## 6. 结算 / ELO / 段位 / 奖励

| 行为点 | Flutter(file:line) | Godot(file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 胜负判定 | `game_rules.dart:75-80` 双死返回 null（平局），但 `game_provider.dart:154-164` `result != null` 才结束 → **双死时游戏卡住不结束** | `battle_engine.gd:476-491` 双死 `is_draw=true` 且 `phase=ENDED` | 差异 | Godot 修掉死局；Flutter 线上是隐患（双方同时被疲劳/反伤打死） |
| 疲劳致死是否判负 | `game_provider.dart:138-141` `startTurn` 后**不调** `_checkGameEnd` → 疲劳死亡要等下一次操作才结算 | `battle_engine.gd:126` 抽牌后立即 `check_end()` | 差异 | Flutter 血量可为负继续打；Godot 即时结束 |
| ELO 公式 | `elo_system.dart:42-44` `1/(1+10^((Rb-Ra)/400))`；`:47-67` 变化量 `k*(actual-expected)` | `meta_defs.gd:222-225` 同公式；`:227-231` 同实现 | 一致 | 数学部分一致 |
| K 值 | `elo_system.dart:9-11` 新手 40 / 中级 32 / 专业 24；`:55-61` `gameCount<30` → 40，`rating<2000` → 32，否则 24 | `meta_defs.gd:186-190` `K_NEW=40,K_MID=32,K_PRO=24`，`K_NEW_GAMES=30`，`K_MID_RATING=2000`；`:227-231` 同分段 | 一致（本地） | 但**服务端**另用固定 32（`server/utils/database.ts:11,139-144`），三套并存 |
| 本地是否写分 | **不写**。`game_screen.dart:886-1000` 结算只发 `/api/match/record`（`balance_service.dart:367-392`，不改 ELO）；`online_game_service.dart:156-167` `updateStats` **全仓零调用** | 每局都写：`meta_state.gd:915` `MetaDefs.rating_change(rating, rating, won, ...)` → 恒 ±16 | 差异 | Godot 本地分与对手无关（自对自己），只有联机时被服务端覆盖（`battle_screen.gd:1827-1835`）；Flutter 本地分完全不动 |
| 段位阈值 | `elo_system.dart:17-39` 21 段：bronze5=0 … 每档 +200 … legend=4000 | `meta_defs.gd:192-203` 同 21 段同阈值 | 一致 | 与服务端不一致见下行 |
| 服务端段位 | 客户端未用；服务端 `server/utils/database.ts:146-164` `calculateRank`：<1000=1，每 100 分 +1，上限 20；名称 `:167-170` 青铜一…王者 | 同服务端 | 一致（但三套段位体系：客户端 21 段 vs 服务端 20 级） | 排行榜显示的 rank 与本地段位文字不同源 |
| 连胜 | `elo_system.dart:109-123` 3/4/5 连胜系数 1.1/1.2/1.3，3/4 连败 0.9/0.8；`:126-138` 折算。**结算路径未调用** | `meta_state.gd:901-913` 只维护 `streak/best_streak`，不参与任何系数 | 一致（都没生效） | 线上「勇者加成」实际未启用；Godot 照抄同样未启用 |
| 逃跑惩罚 | `abandon_penalty.dart:20,23,26,84-87` 5s×n，上限 60s，24h 衰减；仅 PK（`game_screen.dart:875,1873-1896`） | `meta_state.gd:34-38` `ABANDON_STEP=5 / ABANDON_MAX=60 / ABANDON_DECAY_SEC=86400`；`:846-852` 记录；仅 `_pk_flow`（`battle_screen.gd:539-560`） | 一致 | 参数逐值相同 |
| 胜利奖励 | `game_screen.dart:818-852`：95% 普通卡 + 金币 `50 + (ms % 51)` = 50-100；5% 只给稀有卡、**金币为 0**；PK 时 `150 + (ms % 151)` = 150-300 | `meta_state.gd:905-911`：金币 `50 + rng.next_int(51)` = 50-100 + 随机普通卡（必定）；无 5% 稀有分支，无 PK 三倍 | 差异 | Godot 金币期望更高（不再有 0 金币局），PK 端收益只有线上的 1/2~1/3 |
| 经验 | `game_screen.dart:960` 胜 +15 / 负 +5 exp | 无 exp 字段；改走战令 `meta_defs.gd:31-32` `BP_XP_WIN=10 / BP_XP_BOSS=30`（`meta_state.gd:934-938`） | 差异 | 等级成长曲线不可直接对齐 |
| 战绩落库 | `game_screen.dart:957-961` 本地 `totalMatches +1 / winCount` + 服务端 `/api/match/record` | `meta_state.gd:896-900` 同口径本地 +1/+1，并 `report("win"/"loss")`；`battle_screen.gd:2014` `Api.record_match` | 一致 | — |

## 7. 联机

| 行为点 | Flutter(file:line) | Godot(file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 协议 | HTTP 轮询 500ms：`game_provider.dart:334-345`；提交 `game_provider.dart:388-390`；服务端 `/api/game/submit-action`、`/poll-actions`（`server/routes/api/[...].ts:233-241,877-886`） | HTTP 轮询 0.5s：`battle_screen.gd:1491-1500`；提交 `:1485-1490`；同一组接口（`api_client.gd:374-390`） | 一致 | 同一套 REST 中继 |
| 确定性演化 | host 定 seed，两端同序 `initGame`（`game_provider.dart:310-330,358-374`） | host 定 seed，客机等 `start`（`battle_screen.gd:1549-1580`，超时 20s 按 0） | 一致 | 都靠同 seed + 重放 |
| 动作序号 | `online_game_service.dart:129-137` **每个玩家各自从 0 递增** | `battle_screen.gd:1488` `max(seq+1, unix_ms)` **毫秒量级** | 差异 | 服务端只按 `a.seq > afterSeq` 单游标过滤（`server/utils/database.ts:761`）：Flutter 双端计数器会互相吞动作；Godot 毫秒基数虽粗糙但实际可用 |
| 重放入口 | `game_provider.dart:355-386` `_applyRemoteAction` → `applyAction`（`game_actions.dart`） | `battle_screen.gd:1522-1547` `_apply_remote`，支持 play/attack/weapon/power/end/concede | 一致 | 语义同构 |
| 断线 | 无。`game_provider.dart:353-357` 轮询异常静默重试；无心跳、无超时判负 | 无。`battle_screen.gd:1501-1506` `_poll_busy` 防重入；无心跳、无超时判负 | 一致（都缺） | 一方掉线，另一方永远停在对手回合 |
| 重连 | 无。只有 `_pollTimer` 周期重试（不恢复状态） | 无 | 一致（都缺） | 冷启动期体验风险同等 |
| 认输/投降 | 无 concede 动作（`game_screen.dart` 无 sendAction('concede')） | `battle_screen.gd:1541-1542` 收到 `concede` 仅 `end_turn(对端)`，**不是判负**；本地也不发送 | 差异 | 联机无法认输；Godot 即使收到 concede 也只是跳过一回合 |
| 服务端裁决 | 无。`server/utils/database.ts:740-754` `submitGameAction` 只校验「房间存在 + 是房内玩家」，原样存最多 200 条；`:756-771` 纯推送 | 同服务端 | 一致（都无裁决） | 客户端可伪造任意动作；ELO 只在 `updatePlayerStats` 端由客户端自报 `won`（`server/routes/api/[...].ts:154-176`） |
| 匹配队列 | `matchmaking_service.dart:16-20` 按 `ELOSystem.canMatch` 差 ≤100 过滤；`elo_system.dart:168-187` 范围 100→最多 200；`:190-192` 新手 <10 局保护 | `api_client.gd:321-333` `match_join/match_check` 带 rating 交服务端；无客户端差值与新手保护 | 差异 | Godot 少一层本地匹配约束（对局质量更依赖服务端） |

## 摘要

1. 规则骨架（30 血 / 30 牌 / 手牌 10 / 场面 7 / 20 秒 / 4 张起手 / 疲劳 +1 / 技能 2 费）两边逐值一致，效果表 66 法术 + 22 目标 + 72 战吼 + 13 亡语 = 1:1 覆盖。
2. 真正分叉在**回合起点**：Flutter 首回合法力 2、先手首回合 5 张；Godot 首回合法力 1、先手 4 张 —— 整局节奏、斩杀线、AI 决策全部因此偏移。
3. AI 四档参数、交换评分、匹配阈值完全照搬；但**单卡权重体系不同**（Godot 认圣盾、Flutter 认对手场攻），且 Godot 斩杀不看手牌直伤，会漏杀。
4. 结算层是最脏的一块：Flutter 本地 ELO 完全不动（`updateStats` 零调用），Godot 每局自对自己恒 ±16 再被服务端覆盖；服务端又是固定 K=32 + 20 级段位，三套并存。
5. 联机两端都缺断线/重连/裁决，Flutter 的 seq 用双端独立计数器在单游标服务端上会丢动作；两边都无法认输。
6. 最有价值的「线上 bug 修复」是 Godot 的双死判平 + 疲劳即时判负 + 技能每回合一次；这三处若要 1:1 复刻线上，反而要改回 bug。
7. 潜行、激励、剧毒秒杀两边都没实现；吸血封顶只有 Godot 做了（40），Flutter 可无限叠血。

## 最严重 5 条

1. **首回合法力/手牌不一致**（`game_provider.dart:50` vs `battle_engine.gd:37`）：2 费 5 张 vs 1 费 4 张，直接改变开局强度与先手胜率。
2. **Flutter 双死卡死局**（`game_provider.dart:154-164` 只在 `result != null` 时结束）：双方同时死亡时对局永不结束；Godot 判平。
3. **ELO 三套并存且本地不自洽**（`elo_system.dart` 未接入、`meta_state.gd:915` 恒 ±16、`database.ts:11` K=32）：段位在客户端与服务端显示不一致，玩家可见。
4. **联机动作序号协议冲突**（`online_game_service.dart:129` 双端从 0 计数 vs `database.ts:761` 单游标）：Flutter 侧会漏应用对端动作，表现为「对面没动」或状态分叉。
5. **奖励与斩杀线偏移**（`game_screen.dart:818-852` 5% 局 0 金币、PK 三倍 vs `meta_state.gd:905-911` 必给金币；`ai_controller.gd:151` 不含手牌直伤）：经济产出和 AI 强度都不可直接对比。
