# 05 进程系统对齐审计：任务 / 战令 / 成就 / 段位 / 冒险 / Roguelite / 训练

对比对象：Flutter 原版（线上权威）与 Godot 重构版。只读审计，未改任何源码。
判定口径与影响分级沿用 [`docs/parity/README.md`](README.md)：一致 / 语义不同 / 缺失 / 多出，P0（丢钱丢资产）→ P3（纯展示）。

路径约定（下表 file:line 均省略前缀）：

- Flutter 前缀 `lib/`（如 `domain/services/quest_manager.dart:69` → `lib/domain/services/quest_manager.dart:69`）
- Godot 前缀 `godot_client/scripts/`（如 `meta/meta_state.gd:526` → `godot_client/scripts/meta/meta_state.gd:526`）

审计覆盖文件：

| 侧 | 文件 |
|---|---|
| Flutter | `domain/services/{quest_manager,battle_pass_service,achievement_service,elo_system,adventure_manager,roguelite_service,training_manager}.dart`、`domain/models/{quest,roguelite_run}.dart`、`presentation/screens/{quest,achievement,battle_pass,adventure,training,leaderboard}_screen.dart`、`presentation/screens/game_screen.dart`、`data/balance_service.dart` |
| Godot | `meta/{meta_state,meta_defs,roguelite_run,roguelite_service,training_data}.gd`、`ui/{quest,achievements,battle_pass,adventure,training,rank}_screen.gd`、`ui/battle_screen.gd`、`net/api_client.gd` |

---

## 1 任务（每日任务）

| # | 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|---|
| 1.1 | 任务池条数 | `domain/services/quest_manager.dart:69-76` = **6 条** | `meta/meta_defs.gd:12-23` = **10 条** | 多出 | P1 |
| 1.2 | 池内容 | q_win_3 / q_school_10 / q_damage_50 / q_hero_5 / q_boss_1 / q_draw_20 | 同上 6 条 + **q_kill_15(15 杀,25 金)、q_spell_8(8 法术,20 金)、q_weapon_3(3 武器,15 金)、q_minion_20(20 随从,25 金)**（`meta/meta_defs.gd:19-22`） | 多出 4 条 | P1 |
| 1.3 | 多出 4 条是否有文案 | `assets/l10n/*.json` 只有 6 条 `quest.*` 键（`en.json:1376-1379` 等） | 无 `quest.q_kill_15.*` 等键，`meta_state.gd:587-592` 回落到裸 id | 缺失 | P2（界面直接显示 `q_kill_15`） |
| 1.4 | 每日抽取条数 | 3 条（`quest_manager.dart:66` `pool.take(3)`） | 3 条（`meta_defs.gd:24` `DAILY_QUEST_COUNT=3`；`meta_state.gd:550`） | 一致 | — |
| 1.5 | 抽取算法 | `shuffle` 后取 3（`:64-67`），可能与昨日全同 | `shuffle` 后取 3，整组最多重抽 8 次避免与昨日全同，再逐条替换（`meta_state.gd:540-584`） | 语义不同 | P3 |
| 1.6 | 每任务奖励（6 条共有项） | 30 金 / 5 dust / 25 金 / 20 金（默认值 `domain/models/quest.dart:47`）/ 40 金 / 15 金（`quest_manager.dart:70-75`） | 30 / 0金+5dust / 25 / 20 / 40 / 15（`meta_defs.gd:13-18`） | 一致 | — |
| 1.7 | 完成目标值 | 3 / 10 / 50 / 5 / 1 / 20 | 3 / 10 / 50 / 5 / 1 / 20（`meta_defs.gd:13-18`） | 一致 | — |
| 1.8 | 每日刷新时间点 | 只比 `DateTime.now().day != _lastRefreshDate.day`（`quest_manager.dart:55`）→ **跨月同日不刷新**（12-14 → 01-14 不换） | 日期串比较 `quest_date == _today()`（`meta_state.gd:519-533`），跨月正常刷新 | 语义不同（Flutter 侧缺陷） | P2 |
| 1.9 | 刷新触发时机 | 仅 `init()`（`:28-43`）与 `reportEvent()`（`:80`）内调用 | 每次打开任务页 `Meta.daily_check()`（`ui/quest_screen.gd:14`）+ 每次 `report`（`meta_state.gd:596`） | 语义不同 | P2（隔天只开页面不打局，Flutter 看不到新任务） |
| 1.10 | 刷新次数上下限 | 1 次/日（`quest_manager.dart:19,23,138`；UI `quest_screen.dart:124` 显示 1/1） | 1 次/日（`meta_defs.gd:25`；`meta_state.gd:663`；UI `quest_screen.gd:23-25`） | 一致 | — |
| 1.11 | 刷新作用范围 | 替换指定 1 条，去重池（`quest_manager.dart:137-150`） | 替换指定 1 条，去重池（`meta_state.gd:662-685`） | 一致 | — |
| 1.12 | 进度累加 | `reportEvent`（`quest_manager.dart:79-94`）**全仓库无任何调用点**（仅 `main.dart:135` 调 `init`）→ 线上任务进度永不增长 | `meta_state.gd:595-643`；事件由 `ui/battle_screen.gd:1664-1727` 逐条上报（card/spell/weapon/minion/damage/kill/draw/hero_power）、`meta_state.gd:928-930` 上报 win/boss | 语义不同（Godot 多出奖励来源） | P1 |
| 1.13 | 学派任务过滤 | `event.cardSchool != null && event.cardSchool != 'bing'` → 学派为 null 也算数（`quest_manager.dart:102`） | 要求 `owner == 'bingjia'` 精确匹配（`meta_state.gd:609`） | 语义不同 | P3（且 Flutter 该分支不可达） |
| 1.14 | 领取方式 | `claimReward` 异步 `loadPlayerData().then(save)`，未 await（`quest_manager.dart:118-134`） | `add_gold` + `add_dust` 同步落盘（`meta_state.gd:646-659`） | 语义不同 | P2（脚下有覆盖竞态） |
| 1.15 | dust 奖励是否真发 | 只 `copyWith(gold:...)`（`quest_manager.dart:126-130`），`PlayerData` 无 dust 字段（`data/persistence/save_manager.dart:255-266`）→ **5 dust 永远不发** | `add_dust` 真发（`meta_state.gd:654-655`） | 语义不同 | P2 |
| 1.16 | 重复领取校验 | `quest.claimed` + 完成校验（`:121`） | `q["claimed"]` / `q["completed"]`（`meta_state.gd:650`） | 一致 | — |
| 1.17 | 每日理论收益 | 6 池均值 21.7 金/条 → 3 条约 **65 金** | 10 池均值 21.5 金/条 → 3 条约 **64.5 金** | 一致（数值上等价） | — |

---

## 2 战令

| # | 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|---|
| 2.1 | 最高等级 | 30（`domain/services/battle_pass_service.dart:37`；UI `battle_pass_screen.dart:47`） | 30（`meta_defs.gd:29` `BP_MAX_LEVEL`） | 一致 | — |
| 2.2 | 等级曲线 | `xpToNext = 200 + (level-1)*50`（`domain/models/quest.dart:144`） | 同公式（`meta_defs.gd:35-36`） | 一致 | — |
| 2.3 | 每级所需经验 | L1 200 / L2 250 / L3 300 / … / L10 650 / … / L20 1150 / … / L29 1600 | 同 | 一致 | — |
| 2.4 | 升满 30 级总经验 | 200+250+…+1600 = **26,100 XP**（`quest.dart:144` 求和） | 同 26,100 | 一致 | — |
| 2.5 | 等价胜场 | 26,100 / 10 = **2610 胜**（不含首领 +30） | 同 | 一致 | — |
| 2.6 | 经验来源 | 胜 +10、首领 +30（`battle_pass_service.dart:67-75`） | 胜 +10、首领 +30（`meta_defs.gd:31-32`；`meta_state.gd:929-933`） | 一致 | — |
| 2.7 | 经验来源是否真触发 | `onEvent` **无任何调用点** → 线上战令永远 Lv1 0 XP | `record_match` 内调用 `add_bp_xp`（`meta_state.gd:929-933`） | 语义不同（Godot 会升级并发奖） | P1 |
| 2.8 | 满级后加经验 | 继续 `xp += amount`，再 clamp 到 1650（`battle_pass_service.dart:34-42`） | 满级直接 return，xp 冻结（`meta_state.gd:695-703`） | 语义不同 | P3 |
| 2.9 | 免费奖励清单 | Lv1 50 金 / Lv5 卡包1 / Lv10 100 金 / Lv15 卡包1 / Lv20 200 金 / Lv25 卡包2 / Lv30 300 金（称号“至尊”）`battle_pass_service.dart:88-95` | 完全同上（`meta_defs.gd:41-47`） | 一致 | — |
| 2.10 | 付费奖励清单 | Lv1 卡背“青铜” / Lv5 皮肤“墨家” / Lv10 卡包3 / Lv15 金1“风云” / Lv20 皮肤“法家” / Lv25 金1“定秦” / Lv30 卡背“黄金至尊”（`battle_pass_service.dart:96-102`） | 同上 + 卡背 id `cb_bronze`/`cb_gold`（`meta_defs.gd:48-54`） | 一致 | — |
| 2.11 | 价格 | **0（免费解锁）**，注释写明 ASC 无 `battle_pass_premium` 商品（`battle_pass_screen.dart:163-166`；`battle_pass_service.dart:45-49` 直接置 true） | **300 钻**（`meta_defs.gd:30`；UI `ui/battle_pass_screen.gd:8,83-84`；扣费 `meta_state.gd:713-741` 走服务端事务） | 语义不同 | **P0/P1（商业口径冲突）** |
| 2.12 | 领取后实际发奖 | `claimFreeReward`/`claimPremiumReward` 只把 level 写进集合，**不发金币/卡包/卡背/皮肤**（`battle_pass_service.dart:51-65`） | `bp_claim` → `_grant` 真发：金/开包/解锁卡背（`meta_state.gd:750-788`） | 语义不同 | P1（Godot 多发一整条战令的奖励） |
| 2.13 | 重复领取校验 | `claimedFreeRewards`/`claimedPremiumRewards` 集合（`:53,61`） | `bp_claimed_free`/`bp_claimed_premium` 数组（`meta_state.gd:756`） | 一致 | — |
| 2.14 | 领取前置 | 服务端校验 `level`、付费标记（`:52,60`）；UI 一键同时领两条轨（`battle_pass_screen.dart:145-148`） | 分轨领取 `bp_claim(level, free)`，付费轨要求 `bp_premium`（`meta_state.gd:750-757`） | 语义不同 | P2 |
| 2.15 | 皮肤类奖励 | 可点、可“领”（无任何效果），记入已领（`battle_pass_service.dart:97,100`） | 明确拒绝领取、不记已领、UI 标“暂未开放”（`meta_state.gd:765-767`；`ui/battle_pass_screen.gd:14,194-198`） | 语义不同 | P2 |
| 2.16 | 卡背类奖励 | 无卡背系统联动，领了等于没有（`battle_pass_service.dart:96,102`） | `unlock_cardback(cb_bronze/cb_gold)`（`meta_state.gd:782-786`） | 语义不同 | P2 |
| 2.17 | 赛季时长/赛季重置 | 无赛季概念（`battle_pass_service.dart:14-16` 存档只有 level/xp/premium/claimed） | 同样无赛季概念（`meta_state.gd:47-51`） | 一致（都缺失） | P3 |
| 2.18 | 奖励行展示 | 30 行全渲染，无奖励的级留空（`battle_pass_screen.dart:87-94`） | 只渲染 7 个有奖励的等级（`ui/battle_pass_screen.gd:49-59`） | 语义不同 | P3 |

---

## 3 成就

| # | 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|---|
| 3.1 | 条目总数 | **35**（`domain/services/achievement_service.dart:11-64`） | **35**（`meta_defs.gd:59-95`） | 一致 | — |
| 3.2 | id 集合差集 | — | — | **Flutter 独有 0 条；Godot 独有 0 条；顺序也完全一致** | 无 |
| 3.3 | 金币奖励 | 逐条比对 35/35 相同（50/100/200/500/800/1500、100/300/600、150/300、100/200/500/800、100/150/300、100/300/600/1000、100/300/600、200/500/1000、100、400×6） | 同（`meta_defs.gd:60-94`） | 一致 | — |
| 3.4 | 称号奖励 | 18 条非空 `titleReward`（`:13-63`） | `TITLED` 18 条 + `achievement.<id>.reward` 文案（`ui/achievements_screen.gd:11-18`；`assets/l10n/zh.json` 键值） | 一致（文案逐条相同） | — |
| 3.5 | 条件阈值 | 胜场 1/10/50/100/200/500；场次 50/200/500；收藏 30/60/100/150；冒险 1/2/3 章；伤害 1k/5k/10k/20k；金币 1k/5k/10k；连胜 5/10/20；英雄任意 10 + 6 英雄各 50（`:13-63`） | 同（`meta_defs.gd:60-94`） | 一致 | — |
| 3.6 | 胜率类样本门槛 | 总场次 < 20 不解锁（`achievement_service.dart:130`） | `min_matches: 20`（`meta_defs.gd:69-70`；`meta_state.gd:808`） | 一致 | — |
| 3.7 | 发奖方式 | 条件满足即自动发金币 + 记 `achievedMedals`（`achievement_service.dart:163-186`） | `check_achievements` 自动发金币（`meta_state.gd:802-818`） | 一致 | — |
| 3.8 | 检查触发点 | 仅对局结束一处（`presentation/screens/game_screen.dart:969`） | 对局 `meta_state.gd:937`、关卡通关 `:1203`、征途首领胜利 `:1244` | 语义不同 | P2（Godot 解锁更及时） |
| 3.9 | 英雄胜场数据来源 | 从 `MatchRecord` 历史现算，只认 21 个 hero id（`achievement_service.dart:151-154`）；历史上限 500（`data/persistence/save_manager.dart:123`）→ 超 500 局后旧胜场丢失，50 胜可能永远到不了 | 累计 `stats["heroWins_<id>"]`（`meta_state.gd:900`）；history 只留 30 条（`:923-924`）但不参与成就 | 语义不同 | P2 |
| 3.10 | heroAnyWins | 读 `data.stats['heroAnyWins']`（`:156-157`），由 `game_screen.dart:952` 写入 | 每胜 +1（`meta_state.gd:899`） | 一致（数值口径相同，仅累计方式不同） | — |
| 3.11 | 收藏家进度 | `collection.totalCards`（`:141`） | `Decks.owned_ids().size()`（`ui/achievements_screen.gd:230-231`） | 一致（口径等价：拥有卡种数） | — |
| 3.12 | 分类筛选 | 7 类 all/battle/collection/adventure/gold/streak/hero（`achievement_screen.dart:14,241-260`） | 同 7 类（`ui/achievements_screen.gd:20-28`） | 一致 | — |
| 3.13 | 称号展示 | 取已解锁里最后一个（`achievement_service.dart:198-204`） | 同规则（`ui/achievements_screen.gd:132-142`） | 一致 | — |
| 3.14 | 统计页 | 场次/伤害/金币/连胜/收藏/英雄 + 最近 10 场（`achievement_screen.dart:280-357`） | 同（`ui/achievements_screen.gd:240-298`） | 一致 | — |

结论：**成就系统条目层 0 缺失 / 0 多出，35/35 全等（id、顺序、阈值、金币、称号文案）。**

---

## 4 段位（ELO + 排行榜）

| # | 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|---|
| 4.1 | 初始分 | 1000（`domain/services/elo_system.dart:6`） | 1000（`meta_defs.gd:185`；`meta_state.gd:55`） | 一致 | — |
| 4.2 | 段位阈值表 | 21 档：0/200/400/600/800、1000…1800、2000…2800、3000…3800、4000（`elo_system.dart:17-39`） | 21 档逐条相同（`meta_defs.gd:192-204`） | 一致（逐值比对 21/21） | — |
| 4.3 | K 因子 | 40（<30 局）/32（<2000 分）/24（≥2000）（`elo_system.dart:9-11,53-61`） | 同（`meta_defs.gd:186-190,228-230`） | 一致 | — |
| 4.4 | 期望胜率公式 | `1/(1+10^((B-A)/400))`（`elo_system.dart:42-44`） | 同（`meta_defs.gd:223-224`） | 一致 | — |
| 4.5 | 积分变更是否生效 | `calculateRatingChange` **无调用点**；`PlayerData.rankScore` 只被读/合并，从不因对局写入（`save_manager.dart:294,312-319`；`save_merger.dart:15`） | 每局写入：`rating_change(rating, rating, won, totalMatches)`（`meta_state.gd:915-916`）→ 对手分=自己，期望恒 0.5，**胜 +20/+16/+12、负 −20/−16/−12** | 语义不同 | P1 |
| 4.6 | 升降级规则 | 无显式升/降级逻辑，`getRank` 按当前分落档（`elo_system.dart:70-80`） | 同（`meta_defs.gd:207-212` 按分落档） | 一致（都是“分数驱动”） | — |
| 4.7 | 连胜/连败加成 | 已定义 `WarriorSystem`：胜 5/4/3 连胜 ×1.3/1.2/1.1，败 4/3 连败 ×0.8/0.9（`elo_system.dart:101-138`）但**无调用点** | 完全缺失 | 缺失 | P2 |
| 4.8 | 降级保护 / 新手保护 / 匹配区间 | `protectionAfterDemotion=3`（`:154`）、`isNewbieProtection` <10 局（`:190-192`）、区间 100→200（`:168-187`）——全部无调用点 | 完全缺失 | 缺失 | P2 |
| 4.9 | 赛季重置 | 无（全仓库无 season 代码，`grep -rn season lib` 为空） | 无（`grep -rn season godot_client/scripts` 为空） | 一致（都缺失） | P2 |
| 4.10 | 排行榜数据来源 | `BalanceService.fetchRankings` → `/api/rankings?metric&period&odID`（`data/balance_service.dart:400-415`） | `Api.rankings` → 同一 `/api/rankings`（`net/api_client.gd:290-297`；消费方 `ui/rank_screen.gd:113`） | 一致 | — |
| 4.11 | 榜单维度/周期 | wins、gold × day、week、month，**默认 day + wins**（`leaderboard_screen.dart:16-17`） | 同维度/周期（`ui/rank_screen.gd:13-16`），**默认 week + wins**（`:21-22`） | 语义不同 | P3 |
| 4.12 | 榜单展示内容 | 只 wins/gold，不显示 ELO（`leaderboard_screen.dart:240-272`） | 额外显示本机段位/评分/距下一段/近 30 局（`ui/rank_screen.gd:30-60`） | 多出 | P3 |
| 4.13 | ELO 文案 | — | 近 30 局行写成 `"ELO +%d" % Meta.rating`（`ui/rank_screen.gd:231-232`）→ 把绝对分显示成 `+值` | 多出（文案错） | P3 |
| 4.14 | 未上榜兜底 | `leaderboard.not_in_list`（`leaderboard_screen.dart:307-310`） | 同（`ui/rank_screen.gd:147-148`） | 一致 | — |

---

## 5 冒险

| # | 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|---|
| 5.1 | 章节数 | 5（chapter_1..chapter_5）（`domain/services/adventure_manager.dart:47-181`） | 5（`meta_defs.gd:100-167`） | 一致 | — |
| 5.2 | 关卡数 | **56**：10 / 10 / 10 / 12 / 14（`adventure_manager.dart:49-180`） | **56**：10 / 10 / 10 / 12 / 14（`meta_defs.gd:101-166`） | 一致 | — |
| 5.3 | 敌人配置 | 56 关逐关 `enemyHero`（H_B001/H_B002/H_F001/…），难度 easy/normal/hard/extreme | 56 关逐关比对：敌人 hero、难度（0/1/2/3）、前置关 id **56/56 全同**（`meta_defs.gd:102-165`） | 一致 | — |
| 5.4 | 每关金币奖励 | 30/30/50/50/100/30/50/50/50/120（ch1）… 500、800；总额 **6330** | 同表，总额 **6330**（`meta_defs.gd:102-165`） | 一致 | — |
| 5.5 | 每关奖励卡 | 56 关共 **59 张**（含重复：D011×2、Z009×2、B012×2、B008×3…），但 id 写成 `C_N001` 形式（`adventure_manager.dart:53` 等 6 处），而真实卡表 id 是 `N001`（`data/cards/neutral_cards.dart:9`），且全仓库无任何去 `C_` 前缀的映射 → **这批 id 解析不到卡，是死数据**（因为 5.7 也从不发放） | 同 59 张，id 正确（`N001`；l10n `card.N001.*`），可正常发到卡池（`meta_state.gd:1199-1200`） | 语义不同 | P2 |
| 5.6 | 首通奖励 | **无额外首通奖励**（`AdventureMission.rewardGold/rewardCards` 仅在训练页文案里被读：`presentation/screens/training_screen.dart:239`） | **无额外首通奖励**（`ui/battle_screen.gd:1966` 算了 `first_clear` 但只用于换一行文案） | 一致（都没有） | — |
| 5.7 | 关卡奖励是否真发 | **完全不发**：`adventure_screen.dart:55-68` 通关只写 `chaptersCleared`/`totalGoldEarned`，不碰关卡金币/卡 | **每通一次都发**：`clear_mission` 无条件 `add_gold(m[4])` + 发 `m[5]` 卡（`meta_state.gd:1191-1206`，仅 `cleared_missions` 去重记录，不拦重复发放）→ **可无限重复刷 6330 金 + 59 卡** | 多出（且可刷） | **P0** |
| 5.8 | 战斗结算金币（进征途） | 每胜 = 对局奖励 **50~100**（`game_screen.dart:852`；`RogueliteResult.goldEarned` `:990`） | 每胜 = **关卡金币 30~800**（`ui/battle_screen.gd:2026-2035`） | 语义不同 | P1（同关收益差 2~10 倍） |
| 5.9 | 战斗结算金币（进账号） | 同一笔 50~100 也写进 `PlayerData.gold` + 随机普通卡（`game_screen.dart:939-961, 1028`） | `record_match` 另发 50~100 金 + 普通卡（`meta_state.gd:904-911`），叠加 5.7 的关卡金币 | 语义不同 | P0（叠加双发） |
| 5.10 | 每日次数限制 | 无（无体力/次数概念） | 无 | 一致 | — |
| 5.11 | 征途失败上限 | 3 次（`domain/models/roguelite_run.dart:45`；`adventure_screen.dart:414`） | 3 次（`meta/roguelite_run.gd:33`；`ui/adventure_screen.gd:89`） | 一致 | — |
| 5.12 | 3 败后选择 | 结束 / 免费复活（重置 failCount，`adventure_screen.dart:428-466`；无广告调用） | 结束 / 免费复活（重置 fail_count，`ui/adventure_screen.gd:390-418`） | 一致（都不看广告） | — |
| 5.13 | 血量归零 | `applyBattleResult` 里 `currentHp<=0` → `result = lost`，**征途立即失败结束**（`roguelite_run.dart:83-91`） | 明确不结束：`apply_battle_result` 不改 result（`meta/roguelite_run.gd:63-72`），只有 3 败才弹窗 | 语义不同 | P1 |
| 5.14 | 通关记账口径 | `chaptersCleared = max(旧值, 章节序号+1)`（`adventure_screen.dart:58-63`）→ 通第 3 章即记 3 章 | `_chapters_cleared` 要求该章**全部关卡**都 cleared（`meta_state.gd:943-954`）；`record_run_victory` 又用“序号+1”覆盖（`:1235-1246`）→ 两套口径互相打架 | 语义不同 | P1（成就 ach_adventure_all 提前解锁） |
| 5.15 | 关卡解锁 | 前置关 cleared（`adventure_manager.dart:33-39`），但冒险主界面不走关卡列表（直接开征途） | 前置关 cleared（`meta_state.gd:1181-1188`），罗盘按 `prerequisite` | 一致 | — |
| 5.16 | 征途入口分段 | 固定 `segment = 0`（`adventure_screen.dart:341`） | 固定 `segment = 0`（`ui/adventure_screen.gd:250`） | 一致 | — |

---

## 6 Roguelite（征途）

| # | 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|---|
| 6.1 | 分段数 | 每章 2 段（`domain/services/roguelite_service.dart:15-17`） | 每章 2 段（`meta/roguelite_service.gd:4-5,30`） | 一致 | — |
| 6.2 | 每段任务数 | 6（5 普通 + 首领）：`sublist(start, start+6)`（`roguelite_service.dart:21-22`） | 同（`roguelite_service.gd:32-35`，越界有保护） | 一致 | — |
| 6.3 | 层数 | 6 层；首层与首领层单节点，中间层 1 战斗 + 1 随机（`:27-77`） | 同（`roguelite_service.gd:40-62`） | 一致 | — |
| 6.4 | 段 0 首领后仍有第 6 层 | 有：1-1..1-5(首领)+1-6 → 首领层胜利即 `won`，`1-6` 层永远走不到（`adventure_screen.dart:400-409`） | 同（`ui/adventure_screen.gd:74-85`） | 一致（共同缺陷） | P3 |
| 6.5 | 随机池 | 战斗/休息/商店，休息与商店各 50%（`roguelite_service.dart:56`） | 同 50%（`roguelite_service.gd:55`） | 一致 | — |
| 6.6 | 起始血量 / 上限 | 30 / 30（`roguelite_run.dart:35-36`） | 30 / 30（`roguelite_service.gd:13`） | 一致 | — |
| 6.7 | 休息恢复 | +10 HP，不超上限（`roguelite_run.dart:93-96`） | +10（`roguelite_run.gd:76-77`） | 一致 | — |
| 6.8 | 商店单价 | 10 金（`adventure_screen.dart:502,517,525`） | 10 金（`roguelite_service.gd:11`；`ui/adventure_screen.gd:317,342`） | 一致 | — |
| 6.9 | 强化清单 | **无独立强化/祝福系统**，唯一成长是加牌：战斗后 3 选 1（同学派随从）、商店 3 选 1（全池随从）（`roguelite_service.dart:114-123`） | 同（`roguelite_service.gd:104-115`） | 一致（都缺失“强化”这个概念） | P3 |
| 6.10 | 奖励池数量 | 3 张（`roguelite_service.dart:122`） | 3 张（`roguelite_service.gd:104`） | 一致 | — |
| 6.11 | 结算公式：金币 | `run.gold += 对局金币(50~100)`（`roguelite_run.dart:85`） | `run.gold += 关卡金币(30~800)`（`roguelite_run.gd:65`） | 语义不同 | P1 |
| 6.12 | 结算公式：血量 | `currentHp = 剩余血量`；`<=0` → 征途失败（`roguelite_run.dart:84-90`） | `current_hp = 剩余血量`；`<=0` 仍继续（`roguelite_run.gd:64-72`） | 语义不同 | P1 |
| 6.13 | 征途金币计入成就 | 结束时把 `run.gold` 累加进 `totalGoldEarned`（`adventure_screen.dart:65`）→ 与对局内已计的金币重复计数 | 同（`meta_state.gd:1243`） | 一致（共同重复计数） | P3 |
| 6.14 | 临时牌组存法 | 存 `Card` 对象；读档时 `tempDeck: const []` → **读档丢全部临时卡**（`roguelite_run.dart:155`） | 存 `base_id` 字符串并整体保留（`roguelite_run.gd:98,117`；`roguelite_service.gd:119-127` 生成唯一 uid） | 语义不同 | P1（Flutter 读档丢强化，Godot 不丢） |
| 6.15 | 路径持久化 | 存 `allNodes`/`layers` 全量（`roguelite_run.dart:118-142`） | 同（`roguelite_run.gd:86-102`） | 一致 | — |
| 6.16 | 段 1 越界 | `sublist(5, 11)` 对 10 关章节会 `RangeError`（`roguelite_service.dart:22`），但 UI 只用段 0 故不可达 | 有 `idx < missions.size()` 保护（`roguelite_service.gd:34`） | 语义不同（潜在崩溃 vs 安全） | P3 |

---

## 7 训练

| # | 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|---|
| 7.1 | 关卡数 | **10**（`domain/services/training_manager.dart:38-118`） | **10**（`meta/training_data.gd:15-26`） | 一致 | — |
| 7.2 | 关卡清单与前置 | basic_play → attack_teaching / skill_usage → battlecry / deathrattle / spell_mastery → combo_skills / class_strategy → deck_building → battle_tactics（`:38-118`） | 逐条相同（`training_data.gd:16-25`） | 一致（10/10，前置全同） | — |
| 7.3 | 目标分 | 每关 100（`:42-116`） | 每关 100（`training_data.gd:16-25`） | 一致 | — |
| 7.4 | 目标分是否参与判定 | 不参与（根本没有判定） | 不参与：通关只看 `won`；分数另算 `min(100, 40 + 伤害×0.5 + 30)`（`ui/battle_screen.gd:1954-1955`） | 一致（都不用它当门槛） | P3 |
| 7.5 | 奖励清单 | 每关 1~2 枚勋章文本：基础新秀/攻击新秀/技能新秀/战吼学者/亡语学者/法术学者/组合学者/职业学者/构筑学者/战术学者+全能学者（`:44-116`） | 每关 1 枚勋章等级（铜3/银4/金2/特殊1）+ 奖励文案条数（`training_data.gd:16-25`） | 语义不同 | P3（Flutter 的勋章名与 `allMedals:178-193` 10 枚名不对应） |
| 7.6 | 完成判定 | **无**：`completeTraining` 全仓库无调用者（`training_manager.dart:15-25`）；“开始训练”是 TODO 直接 pop（`presentation/screens/training_screen.dart:176-179`）→ 线上训练关永远打不了 | 胜利即完成：`record_training(id, won, score)`（`meta_state.gd:1277-1300`；调用 `ui/battle_screen.gd:1955`） | 缺失（Flutter 不可完成） | P1 |
| 7.7 | 进度持久化 | 内存 `Map`，且每帧 `new TrainingManager()`（`training_screen.dart:46`；`training_manager.dart:4`）→ **从不保存** | `meta.json` 的 `training` 字段 + 云存档（`meta_state.gd:77,175,228`；`net/cloud_save.gd:120-121`） | 语义不同 | P1 |
| 7.8 | 解锁规则 | 前置 completed 才解锁（`training_manager.dart:28-35`），因 7.6 实际只有 basic_play 可玩 | 前置 completed 才解锁（`meta_state.gd:1258-1273`） | 一致（规则同，可达性不同） | P2 |
| 7.9 | 状态枚举 | 4 态 locked/unlocked/inProgress/completed（`training_manager.dart:159`） | 3 态 locked/unlocked/completed（`training_data.gd:28-30`） | 语义不同 | P3 |
| 7.10 | 是否计入对局统计/ELO | 不产生对局 | 训练分支不走 `record_match`（`ui/battle_screen.gd:1951-1963`）→ 不计 ELO/场次 | 一致 | — |
| 7.11 | 结算是否给金币 | 无 | 无（`record_training` 只记进度 + 勋章，`_log_txn` 金额 0，`meta_state.gd:1296-1297`） | 一致 | — |

---

## 汇总

| 域 | 一致点 | 语义不同 | Flutter 缺失（Godot 多出） | Godot 缺失 | 最重级别 |
|---|---|---|---|---|---|
| 任务 | 8 | 5 | 4 条任务 + dust 真发 + 进度上报 | — | P1 |
| 战令 | 9 | 6 | 300 钻售价、真发奖、卡背解锁 | — | P0/P1 |
| 成就 | 14 | 2 | — | — | P2 |
| 段位 | 6 | 2 | 本地每局改分 | WarriorSystem/保护/匹配区间/赛季重置 | P1/P2 |
| 冒险 | 8 | 5 | 可重复发放关卡奖励 | — | P0 |
| Roguelite | 9 | 4 | — | — | P1 |
| 训练 | 5 | 3 | 可完成 + 持久化 | — | P1 |

## 摘要（10 行内）

1. 成就系统是七个域里唯一完全对齐的：35 条 id/顺序/阈值/金币/18 个称号逐条相同，0 缺失 0 多出。
2. 段位阈值表（21 档）、K 值（40/32/24）、期望分公式两边一致；差异都在“有没有生效”上。
3. 冒险 5 章 56 关、敌人、难度、前置、奖励总额 6330 金 / 59 卡逐条相同——但只有 Godot 真发。
4. 任务/战令在 Flutter 侧是“死管道”：`reportEvent`、`onEvent` 无调用点，进度与经验永不增长。
5. Godot 把这两条管道接通了，于是多出任务金币、战令奖励、300 钻售价等一整层 Flutter 不存在的经济。
6. 任务池 Godot 10 条 vs Flutter 6 条，多的 4 条没有任何 l10n 文案，界面会直接显示 `q_kill_15`。
7. 征途规则（6 层、50% 休息/商店、10 金、+10 血、30 血、3 败）全对齐，分歧在结算口径与读档。
8. 训练关卡表 10/10 对齐，但 Flutter 线上打不了（开始按钮是 TODO），Godot 可打通并记勋章。
9. 赛季重置两边都没有；每日刷新 Flutter 只比“日”不认月，跨月不换任务。
10. 总体判断：Godot 在功能上更完整，代价是经济显著高于线上原版，属于“做得更多但与权威版不一致”。

## 最严重 5 条

1. **P0 冒险关卡奖励可无限重复刷**：Godot `clear_mission` 每次通关都发关卡金币+卡（`meta_state.gd:1191-1206`，仅去重记录不拦发放），56 关累计 6330 金 + 59 卡可循环刷；Flutter 侧关卡奖励从不发放（`adventure_screen.dart:55-68`），只在训练页当文案用。需改成首通发一次。
2. **P0/P1 战令定价与发奖双错**：Flutter 免费解锁（`battle_pass_screen.dart:163-166`）且领取不发任何实物（`battle_pass_service.dart:51-65`）；Godot 收 300 钻（`meta_defs.gd:30`）并真发金币/卡包/卡背（`meta_state.gd:775-788`）。价格与奖励必须二选一对齐权威版。
3. **P1 任务池多出 4 条且无文案**：Godot 10 条（`meta_defs.gd:19-22`）vs Flutter 6 条，`q_kill_15`/`q_spell_8`/`q_weapon_3`/`q_minion_20` 在所有 `assets/l10n/*.json` 里没有键，UI 回落成裸 id（`meta_state.gd:587-592`）。
4. **P1 冒险通关记账口径不一致**：Flutter 用“章节序号”直接置 `chaptersCleared`（`adventure_screen.dart:58-63`），Godot 要求整章全清（`meta_state.gd:943-954`）却又在 `record_run_victory` 用序号覆盖（`:1235-1246`）——成就 `ach_adventure_all`（阈值 3）会比线上早解锁。
5. **P1 征途金币与死亡判定两套规则**：每战金币 Flutter 取对局奖励 50~100（`game_screen.dart:852,990`），Godot 取关卡金币 30~800（`battle_screen.gd:2026-2035`）；同时 Flutter 血量归零立即判负结束（`roguelite_run.dart:83-91`），Godot 视为可继续（`roguelite_run.gd:63-72`）。玩家在两版里的征途长度与收益完全不同。
