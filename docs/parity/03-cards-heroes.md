# 03 卡牌库 / 英雄 / 卡组 / 卡池

审计范围（只读，未改任何源码）：

- Flutter：`lib/domain/services/{card_data_provider,card_pool,hero_data_provider}.dart`、
  `lib/presentation/screens/{card_library_screen,hero_select_screen,deck_edit_screen,deck_editor_screen,hero_stats_screen}.dart`、
  `lib/data/cards/`、`lib/data/heroes/`、`lib/data/persistence/save_manager.dart`；
  另补查实际调用链 `game_provider.dart`、`game_screen.dart`、`shop_screen.dart`、`app_router.dart`。
- Godot：`godot_client/scripts/ui/{collection_screen,hero_select,deck_editor_screen,card_view}.gd`、
  `godot_client/scripts/meta/{meta_state,card_back_defs,deck_store,meta_defs,shop_defs}.gd`、
  `godot_client/scripts/data/card_db.gd`、`godot_client/scripts/domain/{card_data,hero_data}.gd`、
  `godot_client/assets/data/{cards,heroes}.json`。

判定口径沿用 `README.md`：**一致 / 语义不同 / 缺失**；影响 **P0–P3**。

**注**：任务给的 Godot 文件清单缺 `deck_store.gd`（卡池/初始卡/试用卡/卡组实际都在这里，`meta_state.gd` 只管货币），
本报告按真实实现补齐。`card_back_defs.gd` 只定义卡背，属 02 域，本报告不展开。

---

## 〇、数据基线：卡牌与英雄静态数据 100% 一致

先给结论：**数据层没有差异**，下面所有问题都是行为/UI 层。

### 0.1 卡牌静态数据

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 卡牌总数 | `data/cards/*.dart` 共 196 条（`bingjia_fajia.dart:5` 起、`mojia_...dart`、`neutral_cards.dart`、`rujia_daojia.dart`） | `assets/data/cards.json` 196 条（`cards` 数组） | 一致 | — |
| 卡牌 id 集合 | 196 个 id | 196 个 id，与 Flutter `diff` 为空 | 一致 | — |
| 逐字段取值（name/cost/attack/health/owner/rarity/description/flavor/keywords） | `domain/models/card.dart:52-65` | `domain/card_data.gd:9-22`，`from_dict` `:29-45` | 一致 | 脚本比对 196 张：数值/文本差异 **0**；唯一差异是关键词写法（见下） |
| 关键词命名 | `Keyword.divineShield`（`D005/DW002/R005/Z011`） | `"divine_shield"`（同 4 张） | 语义不同（纯命名） | P3：`Enums.keywords_from_keys` 能映射，不影响功能 |
| 稀有度分布 | 同 JSON | common 74 / rare 69 / epic 36 / legendary 17 | 一致 | — |
| 学派分布 | neutral 41，其余 7 学派各 22–23 | 同 | 一致 | — |
| 类型分布 | minion 112 / spell 66 / weapon 18 | 同 | 一致 | — |
| 空描述 / 空 flavor | 8 张空描述（`neutral_cards.dart` 8 处 `description: ''`）、flavor 无空 | 8 张空描述、flavor 无空 | 一致 | — |
| 卡面图 | `CardImageService.getImageByType(id, type)` 运行时拼路径 | `cards.json` 全部 `image: ""`，走 `card_db.gd:190 has_card_art` + 约定路径 | 语义不同 | P2：**数据里没有图字段**，两端都靠 id 约定；新增卡漏图时两端都会静默降级 |

### 0.2 英雄静态数据

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 英雄总数 / id 集合 | `data/heroes/heroes_data.dart:4-91`，21 位 | `assets/data/heroes.json` 21 位 | 一致 | id 集合 diff 为空：`H_B/F/R/D/M/Y/Z` × 001–003 |
| 字段集 | `domain/models/hero.dart:11-31`：id/name/className/kingdom/health/powerName/powerDescription/skillType/artAsset/flavor | `domain/hero_data.gd:5-14`：id/name/class_id/kingdom/health/power_name/power_desc/skill/flavor/art | 一致 | — |
| 逐字段取值 | 21 位 name/class/kingdom/power/flavor 全表 | 同 | 一致 | 比对差异 0；`health` 全为 30（Flutter 走模型默认值 `hero.dart:16`，Godot 显式 `"health":30`） |
| 技能类型 | `SkillType{defensive,buff,control,summon,random,draw,heal,debuff}` | `Enums.SKILL_*` 同 8 种，取值分布同 | 一致 | — |
| 立绘路径 | `assets/heroes/<school>_<pinyin>.png` | 同路径（`heroes.json.art`） | 一致 | — |

---

## 一、初始资产

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 初始金币 | `save_manager.dart:259`：`gold = 100` | `shop_defs.gd:26` `STARTER_GOLD := 100`，`meta_state.gd:25` | 一致 | — |
| 初始钻石 | `save_manager.dart:259`：`gems = 0` | `shop_defs.gd:27` `STARTER_GEMS := 0`，`meta_state.gd:26` | 一致 | — |
| 初始英雄 | `save_manager.dart:261` `unlockedHeroes = ['H_B001']` | `shop_defs.gd:24` `STARTER_HEROES := ["H_B001"]`，`meta_state.gd:29` | 一致 | 默认档同一位孙膑 |
| **注册用户首启英雄** | `hero_select_screen.dart:109-113`：仅 `ids.isEmpty && firstRun` 才随机；默认档非空 → **实际恒为 H_B001** | 无随机分支 → 恒为 H_B001 | 一致（实现路径不同） | P3：两处代码都写了「随机基础英雄」的意图，实际都不触发（Flutter 该分支是死分支） |
| **游客首启英雄** | `hero_select_screen.dart:72-103`：游客随机 `starterHeroPool` 七选一（`:85-92`），旧游客档 `:75-83` 重掷 | 无游客概念，恒 H_B001 | **语义不同** | **P1**：Godot 无账号体系，等价于「所有新玩家都是孙膑」；Flutter 游客七学派随机，首屏体验与配套卡池都不同 |
| 游客随机池 | `card_pool.dart:32-40`：七学派 001 号（H_B001/F001/R001/D001/M001/Y001/Z001） | — | 缺失 | 同上 |
| 初始卡牌数量 | `card_pool.dart:15-17`：14 普通 + 4 稀有 + 2 史诗 = **20 张** | `deck_store.gd:17-19`：`STARTER_COMMON 14 / STARTER_RARE 4 / STARTER_EPIC 2` = 20 张 | 一致 | — |
| 初始卡牌构成算法 | `card_pool.dart:76-96` `_pick`：先取本学派同稀有度（洗牌），不足用中立补 | `deck_store.gd:118-139`：同算法（本学派洗牌 → 不足补中立） | 一致 | 默认孙膑（兵家）：兵家普通 9 张 < 14 → 9 兵家 + 5 中立；稀有 6≥4 取 4；史诗 6≥2 取 2 |
| 种子围绕哪位英雄 | `card_pool.dart:62-66`：`unlockedHeroes.first` | `deck_store.gd:108-114`：`SaveData.last_hero()`，为空取 `all_heroes()[0]` | 语义不同 | P2：Godot 用「上次出战英雄」，云端恢复出「有英雄但无卡」的档时会按最后玩的英雄发牌；Flutter 按初始英雄 |
| 种子触发时机 | `card_pool.dart:20-30` `loadOwnedIds()` 惰性触发（首次进卡牌库/卡组编辑器） | `deck_store.gd:25-27` `_ready()` 首次启动即触发 | 语义不同 | P3：Godot 更早落盘 20 张；对首屏「拥有 N 张」计数无可见差异 |
| 旧档迁移重播种 | `card_pool.dart:54-58,59`：`isLegacyStarter`（无卡、0 战、gems=0、gold≤100、英雄≤1…）→ 重播 | 无等价逻辑：`deck_store.gd:106-107` 只要 `Meta.collection` 非空就直接返回 | **缺失** | **P1**：线上老档（Flutter 时代只有 H_B001 没卡的用户）在 Godot 里永远只有 0–1 张卡，凑不够 30 张，只能靠预设卡组开局 |
| 初始卡计入「已收集」统计 | `card_pool.dart:101-102` 只写 `unlockedCards` | `deck_store.gd:141-143` 同步 `Meta.stats["cardsCollected"]` 并 `save_game()` | 语义不同 | P2：Godot 的成就「收集 30 张」会把初始 20 张算进去，Flutter 侧由其他路径刷新，两边进度数值可能差 20 |

---

## 二、英雄归属与解锁

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 归属数据源 | 本地存档 `unlockedHeroes`（`save_manager.dart:296`），登录后以服务端 `purchasePlayerAsset` 返回为准（`shop_screen.dart:556-560`） | `meta_state.gd:29` 本地数组；云恢复 `cloud_save.gd:189-193` 覆盖 | 一致 | README 已记「英雄归属改为服务端权威」 |
| 是否逐个解锁 | 是：商店单买（`shop_screen.dart:517-531`） | 是：`meta_state.gd:990-1022 buy_hero` → `unlocked_heroes.append` | 一致 | — |
| 初始集合 | `['H_B001']` | `["H_B001"]` | 一致 | — |
| 英雄可买范围 | `shop_screen.dart:761-774`：全 21 位洗牌后 `take(4)`，8h 周期种子（`:128` `_cycleKey(8)`） | `shop_screen.gd:553-565`：`ShopDefs.cycle_pick(..., CYCLE_HERO_COUNT=4, cycle_seed+1)`，`shop_defs.gd:88` `CYCLE_HOURS=8` | 一致 | 都是「每 8 小时 4 位」；选人算法不同（洗牌 vs 索引）→ 同周期两端可能不是同 4 位，**P3**（各端本地轮换，无跨端一致性要求） |
| 已拥有英雄展示 | `shop_screen.dart:773` `onTap: isOwned ? null`，`:789` 置灰 + `owned_tag` | `shop_screen.gd:592-594` `card.modulate = OWNED_DIM` + `shop.owned` | 一致 | — |
| 英雄价格 | `shop_screen.dart:565-573`：表值 ×2（H_B001 8000→16000 … H_Z003 25000→50000） | `shop_defs.gd:10-21,47-48`：同表同倍率 | 一致 | 与 02 域结论一致 |
| 锁定英雄在选将页 | `hero_select_screen.dart:349-352` 名字旁锁图标，`:370` 右侧锁/箭头，`onTap=null`（`:192`） | `hero_select.gd:236-238` 矢量锁图标，`:276` `modulate.a=0.45` 整体压暗，`:277-279` 点击 return | 语义不同 | P2：Godot 多了整卡压暗；Flutter 只有图标。玩法等价（都不可点） |
| 已解锁置顶 | `hero_select_screen.dart:153-156` | `hero_select.gd:146-162` | 一致 | — |
| 解锁后可购买入口 | 仅商店（无「英雄详情 → 购买」链路） | 仅商店 | 一致 | — |
| 云端恢复后本地补齐 | `unlockedHeroes` 由服务端返回整表覆盖 | `cloud_save.gd:189-193` 整表覆盖 | 一致 | — |

---

## 三、卡池与获取

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 卡牌总数 | 196（`card_data_provider.dart:17-26` 聚合 8 个学派列表） | 196（`card_db.gd:239-246 all_cards()`） | 一致 | — |
| 自有卡池来源 | `save_manager.dart:297 unlockedCards`（扁平 id 列表，允许重复） | `meta_state.gd` `collection: Dictionary`（id→张数，`_add_to_collection:967-968`） | 语义不同 | P2：Flutter 用列表装重复（`game_screen.dart:1026` 直接 append 可能重复），Godot 用计数；同一张卡多张时 Flutter 的「拥有」只有一个 id，Godot 有 ×N（卡牌库详情显示 ×N，`collection_screen.gd:246-250`） |
| 卡池 = 自有 + 当周试用 | `card_pool.dart:136-144 getUsableCards` | `deck_store.gd:91-102 pool()` | 一致 | 都按费用升序 |
| **开包（概率卡池）** | **无**。`shop_screen.dart:271-283` 明码直购；`card_pool.dart:11` 注释「移除开包功能」；战令 `type:'pack'` 奖励（`battle_pass_service.dart:90-98`）领取时**只标记已领、不发任何东西**（`battle_pass_service.dart:51-64`、`battle_pass_screen.dart:146-147`） | **有**：`meta_state.gd:1069-1094 _random_pack_card` + `:1096-1113 open_pack` + `:1117-1122 buy_pack`（500 金 / 5 张） | **缺失（Godot 多出）** | **P1**：Godot 多出一条 Flutter 没有的发卡通路。可达路径：战令奖励 `type:"pack"`（`meta_defs.gd:42,44,46,50`）→ `meta_state.gd:779-781 _grant → open_pack()`；`buy_pack` 目前无 UI 调用（半死代码）。反之 Flutter 战令奖励是**全空发**（连金币也不发），本身是 Flutter 侧 bug，但口径以 Flutter 为准则 Godot 必须收敛到「不发」或补 UI 前先决策 |
| 稀有度权重 | 无（无抽卡） | `meta_defs.gd:181`：`{common:70, rare:22, epic:7, legendary:1}`，累加 100 | 缺失（Godot 专有） | P1：同上一行；权重实现见 `meta_state.gd:1077-1087`（线性扣减） |
| 开包张数 / 价格 | — | `meta_defs.gd:180` `PACK_SIZE=5`；`meta_state.gd:1117` `PACK_PRICE=500` | 缺失（Godot 专有） | 同上 |
| 重复卡处理（开包） | — | `open_pack` 直接 `_add_to_collection` 累加，重复即多一张（无转换/无保底） | 缺失 | P2：若保留开包，重复卡既不能分解传说也不会变尘，只能卡牌库分解（普通 5 钻） |
| 重复卡处理（直购） | 已拥有则不可点（`shop_screen.dart:694` `isOwned ? null`） | `meta_state.gd:1032-1039` `card_count>0` 直接 `reason:"owned"` | 一致 | — |
| 战斗胜利奖励卡 | `game_screen.dart:824-851` 生成：5% 稀有随从 / 95% 普通随从；**但只有看激励视频翻倍时才真正写档**（`:1021-1030`），普通结算只展示不入库 | `meta_state.gd:905-910`：胜局必定 `_random_pack_card("common")` 入收藏 | **语义不同** | **P1**：Godot 每胜 +1 普通卡，Flutter 仅广告翻倍 +1；卡池增长速度 Godot 明显更快，直接冲击「收集」类成就与服务端对账 |
| 战斗金币 | `game_screen.dart:845-850`：人机 50–100，PK 150–300 | `meta_state.gd:905`：`50 + rng(51)`，不区分 PK | 语义不同 | P2（属 04/05 域，此处仅记录与卡池相关的发卡口径） |
| 卡牌直购池 | `shop_screen.dart:687-691`：排除 common → 洗牌 → `take(6)` | `shop_screen.gd:636-640`：排除 common → `cycle_pick(6, cycle_seed)` | 一致 | — |
| 卡牌直购价格 | `shop_screen.dart:271-283`：稀有度基准 + 身材 + 关键词，`×1.5` | `meta_defs.gd:238-247`：同公式 ×1.5 | 一致 | 与 02 域一致 |
| 分解（dust）入口 | `card_library_screen.dart:236-238`：仅 `owned && rarity==common` 显示按钮 | `collection_screen.gd:281-287`：仅 `owned && rarity==COMMON` | 一致 | — |
| 分解规则 | `card_library_screen.dart:282-291`：从 `unlockedCards` 删一个 id，**+5 钻 +1 金** | `meta_state.gd:331-367`：`card_count-1`，`DISENCHANT_GEMS=5 / GOLD=1`（`meta_state.gd:327-328`） | 一致 | 数值一致 |
| 分解的底层限制 | UI 限普通卡（能力入口即全部） | `meta_state.gd:332-334` **只校验 `card_count>0`，不校验稀有度**；UI 挡住了，但 `Meta.disenchant_card` 本身可分解传说 | 语义不同 | P2：任何未来入口（脚本/任务/客服）都能分解传说换 5 钻；建议在 `meta_state.gd:332` 补稀有度断言 |
| **当周试用卡：数量** | `card_pool.dart:13` `trialCardCount = 8` | `deck_store.gd:14` `TRIAL_COUNT = 8` | 一致 | — |
| 试用卡：种子 | `card_pool.dart:124-127`：`weekNumber + playerId.hashCode` → **每个玩家不同** | `deck_store.gd:69-70`：`week*7919+13` → **全服同一批 8 张** | 语义不同 | P2：Godot 每周全世界玩家试用同 8 张；Flutter 按玩家 id 分散 |
| 试用卡：周序号 | `card_pool.dart:147-150`：`DateTime(2024)` 起算天数/7（本地时区） | `deck_store.gd:69`：`(unix - 1704067200)/604800`（UTC，2024-01-01） | 语义不同 | P3：边界周可能差一周（本地 vs UTC） |
| 试用卡：游客 | `card_library_screen.dart:60-79`：游客试用 = **整个学派（含中立补到 20 张）**，不是 8 张 | 无游客分支 → 游客也是 8 张 | **语义不同** | **P1**：游客可用的牌池 Flutter 约 20 张、Godot 8 张；卡组能否凑 30 张因此不同 |
| 试用卡：登录用户 | `card_pool.dart:107-131`，另 `home_screen.dart:157-187` 每周首次进主页弹窗（游客不弹，`:158-159`） | `deck_store.gd:67-79` + `main_menu.gd:1132,1183` 弹窗，`meta_state.gd:61` `last_trial_week=-1` 表示从没弹过 | 一致 | 弹窗机制一致，候选集不同（见上） |
| 试用卡过期后 | 每次实时算，过期自然不在集合 | 每次实时算（`trial_ids()` 无缓存） | 一致 | — |
| 卡组内试用卡失效 | 无校验（卡组不落盘，见第四节） | `deck_store.gd:206-209` 注释+校验：过期试用卡 → 整组 `is_valid=false` → 回落学派预设 | 语义不同 | P2：Godot 有明确兜底，Flutter 无卡组概念 |

---

## 四、卡组

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 槽位数 | 无多套卡组：`save_manager.dart:262` 有 `deckSlots = {'slot_1': 0}` 字段，但**全仓无读写**（仅 `save_merger.dart:20` 合并），是死字段 | 存储层支持多套：`deck_store.gd:21-22 decks/active_id`，`:161-167 decks_for_hero`，`:170-187 duplicate_deck`；UI 只暴露单套（`deck_editor_screen.gd:45 comment`、`:304-306`） | 语义不同 | P2：Godot 数据结构多出「多套 + 按英雄归属」，UI 未开放；Flutter 该字段是历史遗留 |
| 每套张数 | 30：`deck_editor_screen.dart:66,242,313`（`deck_edit_screen.dart:11` 同） | 30：`deck_store.gd:13 DECK_SIZE`，`deck_editor_screen.gd:8 MAX_CARDS` | 一致 | — |
| 同名上限 | **实时编辑器无上限**（`deck_editor_screen.dart:65-68` 只判总数 <30）；唯一 2 张/传说 1 张的规则在 `deck_edit_screen.dart:10-27,41-49`，而该文件**全仓无引用**（死代码，路由只用 `DeckEditorScreen`，`app_router.dart:46`） | **无任何同名/传说限制**：`deck_editor_screen.gd:214-219` 只判总数，`deck_store.gd:196-210 is_valid` 只校验数量+拥有 | 一致（都=无限制） | **P1（规格缺失）**：线上 Flutter 实际允许 30 张同名牌；Godot 复刻了这个缺陷。若产品预期是「同名 2 / 传说 1」，两端都错，需先定口径 |
| 编辑校验：卡名 | `deck_editor_screen.dart:237-241` 非空 | `deck_editor_screen.gd:309-312` 非空 | 一致 | — |
| 编辑校验：张数 | `deck_editor_screen.dart:242-245` 必须 ==30（`>=` 判 30，实际池上限 30） | `deck_editor_screen.gd:313-316` 必须 ==30 | 一致 | — |
| 编辑校验：拥有/试用 | 卡池已过滤（`deck_editor_screen.dart:48-57`），但落盘时不复查 | `deck_store.gd:196-210` **保存/开局都复查**，且 `deck_editor_screen.gd:249-269` 对混入的无效卡给红字提示 | 语义不同 | P2：Godot 更严（试用过期 → 组失效回落预设）；Flutter 无落盘所以无所谓 |
| **卡组是否落盘** | **否**。`deck_editor_screen.dart:254` `Navigator.pop(deck)`，但路由 `app_router.dart:46` 是 `const DeckEditorScreen()` 且无 `.then`，返回值被丢弃；全仓无 deck 存储（无 SaveManager 方法、无 prefs key） | 是：`deck_store.gd:12,47-53` → `user://decks.json`（decks + active） | **缺失** | **P0/P1**：Flutter 的「保存卡组」是空操作——编辑 30 张、点保存、退出即丢。Godot 真正做到保存并生效，属**行为增强**，但若以 Flutter 为权威则两端玩家预期不一致（Godot 玩家会以为 Flutter 也有） |
| 开局用哪套牌 | 恒用学派预设：`game_provider.dart:34-36` `player1Deck ?? getPresetDeck(owner)`，而 `player1Deck` 全仓无调用方传值 | 单机：`battle_screen.gd:279-283` `Decks.cards_of(payload_deck, class)` → 有效则用自定义组，否则 `preset_deck`；联机：`battle_screen.gd:265-275` 强制双方预设（保证两端同牌序） | **语义不同** | **P1**：Godot 单机用玩家卡组、联机用预设；Flutter 永远预设 → 玩家在 Flutter 里改卡组完全不影响对局 |
| 预设卡组构成 | `neutral_cards.dart:169-175 getPresetDeck`：本学派前 15 + 中立前 15（按 id 顺序 take，无洗牌） | `card_db.gd:268-283 preset_deck`：本学派前 15 + 中立前 15，不足中立循环补 | 一致 | 学派卡 <15 时 Godot 会循环补中立，Flutter 直接不足 30（当前 8 学派都 ≥15，未触发） |
| 预设卡组是否去重 | 不去重（直接 take 列表） | 不去重（`_fresh` 只重设 uid） | 一致 | 两端预设都可能同卡多张，与「同名上限」规则冲突，但既无校验就无影响 |
| 卡组平均费用/曲线 | `deck_editor_screen.dart:77-121` 0–10 柱状；`deck_edit_screen.dart:354-381` 文本版 | `deck_editor_screen.gd:272-298` 11 档柱状 | 一致 | — |
| 卡池搜索 | 实时编辑器**无搜索**（只有卡名输入框用于卡组命名，`deck_editor_screen.dart:294-306`）；死代码 `deck_edit_screen.dart:172-189` 有搜索 | `deck_editor_screen.gd:89-94,134-152`：搜索卡名(当前语言)+卡牌 id | 缺失（Godot 多） | P3：196 张卡不给搜索只能滚；Godot 体验更好 |
| 一键补满 / 清空 | 无 | `deck_editor_screen.gd:326-333`（补满）、`:336-338`（清空） | 缺失（Godot 多） | P3：`_on_auto_fill` 会把同一张卡重复塞到 30 张，配合「无同名限制」不会报错，但产出的组不合法于产品预期 |

---

## 五、卡牌库页

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 页面结构 | 3 个 Tab：全部 / 已有 / 心愿单（`card_library_screen.dart:112-127`） | 单页 + 叠加筛选行；心愿单是**一个筛选状态**（`collection_screen.gd:41-43,157-159`） | 语义不同 | P3：Godot 心愿单和「已拥有」不能同时看，Flutter 可切 Tab |
| 学派筛选 | `card_library_screen.dart:328-331` 9 个 chip（含中立） | `collection_screen.gd:29-33` 同 9 项（`Enums.OWNERS` + all） | 一致 | — |
| 拥有状态筛选 | `card_library_screen.dart:334-341`：all/owned/trial/unowned | `collection_screen.gd:36-44`：同 4 项 + wishlist | 一致（Godot 多 wishlist） | — |
| 类型筛选 | **无** | `collection_screen.gd:46-58`：all/minion/spell/weapon | 缺失（Godot 多） | P3：纯增益 |
| 搜索 | `card_library_screen.dart:310-322`：按**当前语言卡名** `card.name.contains` | **无搜索框**（`collection_screen.gd` 全文无 LineEdit） | 缺失 | **P2**：196 张只能靠学派+状态筛。Godot 回归了 Flutter 已有能力 |
| 排序 | `card_library_screen.dart:167-186`：已拥有(按 `ownedOrdered` 最新优先) → 试用 → 未拥有；同组内不排序 | 无排序：`collection_screen.gd:140-160` 按 `Database.all_cards()` 的 id 顺序 | 语义不同 | **P1**：Flutter 新得的卡在「已有」页排最前；Godot 按 id 固定顺序，玩家感觉「看不到新卡」。这是本次最明显的可用性回退之一 |
| 分页 | 无（`SliverGrid` 全量 `childCount: cards.length`，`:343-355`） | 无（`GridContainer` 全量，`collection_screen.gd:164-211`） | 一致 | 196 张都能一次滚完 |
| 响应式列数 | 固定 `crossAxisCount: 4`（`card_library_screen.dart:348-349`） | 按可用宽度算 3–12 列（`collection_screen.gd:359-368`） | 语义不同 | P3：Godot 平板/iOS 横屏更好；手机固定 4 列 Flutter 可能偏小 |
| 已拥有标记 | 角标「已拥有」`card_library_screen.dart:459-464`；试用角标 `:453-458`；稀有度角标 `:471-481` | `collection_screen.gd:201-207`：`badge="owned"` / `"trial"` / 未拥有 `locked=true` 压暗 | 语义不同 | P2：Flutter 未拥有卡**不加锁**只不加标记；Godot 给 `locked` 压暗。视觉语义不同，但都能看出状态 |
| 「已有」页含试用卡 | `card_library_screen.dart:126`：`owned || trial` 都进「已有」 | Godot 的 `owned` 筛选**严格只含自有**（`collection_screen.gd:147-149`） | 语义不同 | P2：同名 Tab 含义不同；Godot 单看 owned 数会比 Flutter「已有」页少 8 张 |
| Tab/计数文案 | `card_library_screen.dart:119`：`_owned.length + _trial.length`（重叠双算，已拥有的试用卡计两次） | `collection_screen.gd:170-179`：分开显示「拥有 N · 试用 8 · 全部 196」 | 语义不同 | P3：Flutter 计数可能虚高（已拥有卡同时进 trial 集合时） |
| 详情：基础字段 | `card_library_screen.dart:217-228`：卡名、`类型·学派·稀有度`、`费用/攻击/生命`、描述、flavor、卡面图 | `collection_screen.gd:222-278`：卡名、`学派·稀有度·类型·费用/攻击/生命` 一行、描述、flavor、大卡面 | 一致 | 字段齐全度相同 |
| 详情：重复张数 | 不显示（`unlockedCards` 扁平列表） | `collection_screen.gd:246-250`：`owned ×N` | 缺失（Godot 多） | P3 |
| 详情：关键词 | 不单独展示（只在描述文本里） | `card_view.gd:405-408`（hand/preview 模式画关键词小标）+ `:521-552` | 缺失（Godot 多） | P3 |
| 详情：动作 | 分解（普通卡）、心愿单开关（`card_library_screen.dart:233-258`） | 分解、心愿单、**去商店**（`collection_screen.gd:281-306`） | 语义不同 | P3：Godot 多一个转化入口 |
| 详情形态 | 弹 Dialog（320 宽，`card_library_screen.dart:201`） | 右侧常驻侧栏 352 宽（`collection_screen.gd:79-94`），自动选中首张（`:194-195`） | 语义不同 | P3：大屏 Godot 更像图鉴，手机端侧栏会挤占网格 |
| 广告位 | 全部卡页顶部横幅 + 详情下方 + 心愿单（`card_library_screen.dart:350,511,529`） | `collection_screen.gd:21-23 wants_banner = true`（框架统一横幅） | 语义不同 | P2（属 06b 域）：位次/数量不同，需与营收口径对齐 |

---

## 六、英雄选择页

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 可选来源 | 存档 `unlockedHeroes`（`hero_select_screen.dart:107,125`）；游客 `:85-95` 随机一位 | `Meta.hero_unlocked(h.id)`（`hero_select.gd:155,181`）← `meta_state.gd:985-986` | 一致 | 数据源同为本地档；Godot 无游客分支 |
| 学派筛选 | `hero_select_screen.dart:202-223`：all + 7 学派（无中立） | `hero_select.gd:37-51`：all + `Database.class_ids()` | 一致 | — |
| 布局 | `ListView` 横排大卡（`hero_select_screen.dart:169-196`） | 4 列 `GridContainer` + 右侧详情（`hero_select.gd:76-103`） | 语义不同 | P3 |
| 默认选中 | 无（列表直接展示，无详情区） | `hero_select.gd:27-31`：默认 `SaveData.last_hero()` | 语义不同 | P3 |
| 锁定展示 | 锁图标（`:349-352,370`）+ 不可点（`:192`） | 锁图标（`:236-238`）+ 整体 45% 透明（`:276`）+ 点击直接 return（`:277-279`） | 语义不同 | P2（见第二节） |
| 卡面字段 | 立绘、名字、`学派·国家`（`:355`）、生命（`:361`）、**技能名**（`:365`） | 立绘、名字、`学派·国家`（`:241-246`）、**技能名**（`:248-251`）、选中角标（`:264-273`） | 一致 | 列表层字段集相同（Godot 多「已选中」标） |
| 技能描述 | 列表**不展示**；无英雄详情页（全仓无 hero detail 路由） | 右侧详情展示技能名 + **技能描述** + HP（`hero_select.gd:337-344`） | 缺失（Godot 多） | P2：Godot 信息更全；Flutter 玩家只能看技能名猜效果 |
| 技能类型/skill 字段 | `SkillType` 存在于模型（`hero.dart:8`），UI 未用 | `HeroData.skill`（`hero_data.gd:12`），UI 未用 | 一致 | 两端都只用于数据/对局逻辑 |
| 难度选择 | 首次对局跳过（`hero_select_screen.dart:186-190`），否则弹 4 档对话框（`:226-`） | 常驻 4 档按钮（`hero_select.gd:347-368`），首局强制推荐档（`:463-466`） | 语义不同 | P2（属 04 域，体验口径不同：Flutter 弹窗、Godot 常驻） |
| 推荐难度标记 | `hero_select_screen.dart:178-191,438-452` | `hero_select.gd:33-35,370-374` | 一致 | 都用 AiMatcher |
| 卡组选择 | **无**（卡组不落盘，见第四节） | `hero_select.gd:53-71,409-457`：显示当前组、弹窗选组、跳编辑器 | 缺失（Godot 多） | P1：Godot 有完整「选组 → 开战」链路，Flutter 没有 |
| PK 入口 | `hero_select_screen.dart:184-185` → `/battle/online-match` | `hero_select.gd:392-395,481-485` → `matchmaking` | 一致 | — |
| 英雄战绩页 | `hero_stats_screen.dart:28-41`：**服务端** `/api/hero-stats?scope=`，全平台聚合 | `hero_stats_screen.gd:1-10,52-60`：**本地** `Meta.hero_scope_records`，只统计本机 | 语义不同 | **P1**：同名页面口径不同——Flutter 显示全服数据，Godot 只显示自己的；玩家会看到两份不一致的胜率 |

---

## 七、数据字段完整性小结

| 维度 | Flutter | Godot | 判定 |
|---|---|---|---|
| 卡牌：id/name/type/cost/attack/health/maxHealth/keywords/owner/rarity/description/flavor | 全有（`card.dart:52-65`） | 全有（`card_data.gd:9-22`） | 一致 |
| 卡牌：image | 模型有 `imageAsset`（`card.dart:65`），但 196 张数据里都没填，运行时按 id 拼 | JSON `image` 全为 `""`，运行时按 id 约定 | 一致（同样的约定式取图） |
| 英雄：id/name/class/kingdom/health/powerName/powerDesc/skill/flavor/art | 全有（`hero.dart:11-31`） | 全有（`hero_data.gd:5-14`） | 一致 |
| 英雄：额外展示 | 无详情页 | 侧栏展示 power_desc（`hero_select.gd:340-342`） | Godot 多 |
| 关键词可读性 | 无关键词列表/图标 | 卡面小标（`card_view.gd:521-552`），`_keyword_glyph` 提供缩写 | Godot 多 |

---

## 八、摘要

1. **静态数据无差异**：卡牌 196 张、英雄 21 位，id 集合与逐字段取值完全一致（仅 `divine_shield` 命名写法不同）。
2. 初始金币 100 / 钻石 0 / 英雄 H_B001 / 卡牌 20 张（14 普+4 稀+2 史）两端一致。
3. 最大回退在「卡组」：Flutter 的保存卡组是空操作、对局永远用预设；Godot 真落盘并生效——方向是增强，但与权威版行为分叉。
4. 卡池获取口径分叉：Godot 多出开包（500 金/5 张，战令可达）、每胜必发 1 张普通卡；Flutter 开包已移除、胜局卡只有广告翻倍才入库。
5. 试用卡：Flutter 游客整个学派（≈20 张）、登录者按玩家 id 抽 8 张；Godot 全服同 8 张，且无游客分支。
6. 卡牌库：Godot 有类型筛选/重复张数，但**丢了搜索**、**丢了「最新获得优先」排序**（P1/P2）。
7. 选将页：Godot 多了技能描述与选组入口；锁定态表现不同（压暗 vs 纯图标）。
8. 英雄战绩页口径不同：Flutter 读服务端全服数据，Godot 只算本机。
9. 两处「死规则」：同名 2 张/传说 1 张只写在无人引用的 `deck_edit_screen.dart`；`deckSlots` 字段全仓无读写。
10. 老档迁移缺失：Godot 只认「收藏为空」才播初始卡，Flutter 有 legacy 重播条件 → 老用户可能只有 0–1 张卡。

## 九、最严重 5 条

| # | 问题 | 级别 | 证据 |
|---|---|---|---|
| 1 | **Godot 每场胜局必发 1 张普通卡，Flutter 不发**（仅广告翻倍入库）→ 卡池/收集成就/服务端对账全面跑偏 | P1 | `meta_state.gd:905-910` vs `game_screen.dart:824-851,1021-1030` |
| 2 | **Godot 保留开包通路（战令 `type:"pack"` → `open_pack`，权重 70/22/7/1，500 金 5 张），Flutter 无抽卡且战令领取是空发** | P1 | `meta_state.gd:1069-1122`、`meta_defs.gd:180-181`、`battle_pass_service.dart:51-64` |
| 3 | **卡组持久化不对等**：Flutter 保存结果被路由丢弃、对局恒用预设；Godot 真落盘并用于单机对局（联机仍预设） | P1 | `app_router.dart:46` + `deck_editor_screen.dart:254` + `game_provider.dart:34-36` vs `deck_store.gd:12,47-53,266-290`、`battle_screen.gd:279-283` |
| 4 | **游客/老档初始卡池窄化**：Godot 无游客分支（恒 H_B001、8 张试用），且无 legacy 重播种 → 老用户可能 0–1 张卡、凑不齐 30 张 | P1 | `shop_defs.gd:24`、`deck_store.gd:106-107` vs `hero_select_screen.dart:72-103`、`card_pool.dart:54-58`、`card_library_screen.dart:60-79` |
| 5 | **卡牌库失去搜索与「最新获得优先」排序**：196 张只能按学派/状态筛，新卡沉在 id 序列里 | P1/P2 | `collection_screen.gd`（无 LineEdit）、`:140-160` 固定 id 序 vs `card_library_screen.dart:310-322,167-186` |
