# 02 商店 / 经济 / 支付 / 流水

审计范围：`lib/presentation/screens/{shop_screen,transactions_screen}.dart`、
`lib/data/{balance_service,xsolla_payment_service}.dart`、
`lib/domain/services/{ad_service*,balance_sync_service,purchase_service,battle_pass_service,activity_service}.dart`
↔ `godot_client/scripts/ui/{shop_screen,transactions_screen,battle_screen}.gd`、
`godot_client/scripts/net/{api_client,iap,ad_service}.gd`、
`godot_client/scripts/meta/{meta_state,shop_defs,meta_defs,card_back_defs}.gd`
＋共用服务端 `server/routes/api/[...].ts`、`server/utils/{database,xsolla,apple_iap}.ts`。

判定口径沿用 `README.md`：**一致 / 语义不同 / 缺失**；影响 **P0–P3**。
本次只读审计，未修改任何源码。

---

## 一、价格表逐项对照

### 1.1 卡牌直购（稀有度基准 + 身材/关键词加成，再 ×1.5）

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 稀有度基准价 | `shop_screen.dart:274-277`：common 100 / rare 300 / epic 800 / legendary 2000 | `meta_defs.gd:173`：`RARITY_PRICE = {common:100, rare:300, epic:800, legendary:2000}` | 一致 | — |
| 身材加成 | `shop_screen.dart:279-280`：随从 `attack>=5` +200、`health>=6` +200（可叠加） | `meta_defs.gd:240-244`：`is_minion()` 后同判定同值 | 一致 | — |
| 关键词加成 | `shop_screen.dart:281`：`keywords.length * 150` | `meta_defs.gd:245-246`：`Enums.keyword_key_list(bits).size() * 150`（`enums.gd:104-109` 位掩码解码，与 Flutter 列表等长） | 一致 | — |
| 总倍率与取整 | `shop_screen.dart:283`：`(base * 1.5).round()` | `meta_defs.gd:174,247`：`PRICE_MULTIPLIER=1.5`，`int(round(base*1.5))` | 一致 | — |
| **实付金价（示例）** | 普通随从 100→**150**；传说 2000→**3000**；5/6 身材传说 2400→**3600** | 同左 | 一致 | — |
| 钻石价换算 | `shop_screen.dart:214`：`(goldPrice + 49) ~/ 50`（50 金 = 1 钻，向上取整） | `meta_defs.gd:250-251`：`ceil(gold/50)` | 一致 | — |
| **实付钻价（示例）** | 150→**3**；450→**9**；1200→**24**；3000→**60** | 同左 | 一致 | — |
| 卡牌商店候选池 | `shop_screen.dart:687`：排除 common 后洗牌 | `shop_screen.gd:637-639`：`if c.rarity != Enums.COMMON` | 一致 | — |

### 1.2 英雄直购

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 稀有度表值 | `shop_screen.dart:567-571`：`H_B001=8000 … H_Z003=25000` | `shop_defs.gd:10-18`：`HERO_BASE` 同 20 条同值 | 一致 | — |
| 统一倍率 | `shop_screen.dart:572`：`(p[hid] ?? 12000) * 2` | `shop_defs.gd:19-21,47-48`：`HERO_PRICE_FALLBACK=12000`，`* HERO_PRICE_MULTIPLIER(2)` | 一致 | — |
| **实付金价（示例）** | H_B001→**16000**；H_B003→**40000**；H_Z003→**50000**；未知 id→**24000** | 同左 | 一致 | — |
| **实付钻价** | `_gemPrice`：16000→**320**；40000→**800**；50000→**1000** | `shop_defs.gd:51-52` `hero_gem_price` → 同左 | 一致 | — |
| 价格来源 | 客户端硬编码表（服务端 `purchasePlayerAsset` 只校验余额，不校验价格） | 同左 | 一致（同缺陷） | **P1 算错钱**：`server/utils/database.ts:1145` 直接采用客户端 `cost`，改包即 1 金买英雄；两端同罪，非回归 |

### 1.3 钻石档位 / 赠送

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 五档钻石 + 美元价 + SKU | `shop_screen.dart:604-611`（60/0.99、300/4.99、600/9.99、1500/19.99、3000/29.99）、`:453-456`（`gem_60…gem_3000`） | `shop_defs.gd:31-37`：同 5 档同价同 SKU | 一致 | — |
| iOS 基础赠送 | `shop_screen.dart:461`：`{60:0, 300:50, 600:150, 1500:500, 3000:1500}` | `shop_defs.gd:32-36` 的 `bonus` 字段：同值 | 一致 | — |
| Xsolla 追加赠送 | `shop_screen.dart:464`：`{60:12, 300:70, 600:150, 1500:400, 3000:900}` | `shop_defs.gd:32-36` 的 `xsolla_extra`：同值 | 一致 | — |
| **到账总数** | iOS：60/350/750/2000/4500；Xsolla：**72/420/900/2400/5400** | `shop_defs.gd:56-66` `gem_bonus`/`gem_total` → 同左 | 一致 | — |
| 服务端发钻口径 | `server/utils/xsolla.ts:136-142` `GEM_SKU_MAP` = 72/420/900/2400/5400（**只对应 Xsolla 总数**） | 同 | 一致 | **P1 算错钱**：iOS 走 `verifyIAPReceipt` 时 `database.ts:917` 用同一张 `GEM_SKU_MAP`，发 72 而非 60 —— 客户端显示 60，实际多给 12 |
| 价格展示 | `shop_screen.dart:473-479`：优先 StoreKit 本地化价，回退 `$0.99`；副标题显示「每美元得钻数」 | `shop_screen.gd:333`：`ShopDefs.usd_text` 写死 `$%.2f`；`shop_screen.gd:329` 只显示 `+bonus Bonus` | 语义不同 | P3 体验：Godot 无本地化价（中国区仍显示 $0.99），且无「性价比」数字 |

### 1.4 金币兑换（钻石 → 金币）

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 三档 | `shop_screen.dart:617-621`：20→1000、100→5000、200→10000 | `shop_defs.gd:40-44`：同三档同值（`meta_defs.gd:175-179` 另存一份同值 `GOLD_EXCHANGES`，未被商店使用） | 一致 | — |
| 汇率 | 50 金 / 钻（硬编码在档位里） | 同 | 一致 | — |
| 服务端校验 | `server/utils/database.ts:975-1001`：`gems < cost` → `insufficient gems`；`cost/reward <= 0` → `invalid amount` | 同接口 | 一致 | — |
| 文案 | 显示「钻石 20 换 1000 金币」 | `shop_screen.gd:532-535`：显示「每 100 金 = 2.0 钻」 | 语义不同 | P3 体验 |

### 1.5 卡背价格

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 卡背商店 | **无**（仅在战令奖励里发卡背：`battle_pass_service.dart:96,102`） | `shop_screen.gd:236-290` + `card_back_defs.gd:12-35`：8 款，金币/钻石双价 | **多余实现** | P2 数据不一致：Godot 新增了 Flutter 没有的付费商品，两端口径无法对齐 |
| 价格表 | — | `cb_default` 0/0；`cb_bronze` 900/18；`cb_ink` 1200/24；`cb_legal` 1200/24；`cb_flame` 1600/32；`cb_jade` 1800/36；`cb_silk` 2400/48；`cb_gold` 3000/64 | 缺失（Flutter 侧） | P2：金/钻比恒为 50，与 1.4 汇率自洽 |

### 1.6 战令价

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 高级战令解锁价 | `battle_pass_screen.dart:162-166` + `:164` 注释「高级战令**免费**解锁（不经 StoreKit；ASC 无 battle_pass_premium 商品）」→ `battle_pass_service.dart:45-49` 只置 `premium=true`，**不扣任何货币** | `meta_defs.gd:30` `BP_PREMIUM_GEMS = 300`；`meta_state.gd:713-741` 校验 `gems < 300` → 扣钻；`api_client.gd:551-555` → `POST /api/shop/unlock-premium`；`database.ts:1268-1300` 真扣 300 钻 | **语义不同** | **P0 算错钱**：Flutter 免费，Godot 收 300 钻。同一账号在两版之间切换会被白扣 300 钻 |
| 价格由谁定 | — | `database.ts:1270-1273`：`cost` 取自请求体，服务端只校验 `>0` 且余额够 | 语义不同 | **P0**：Godot 客户端可传 `cost=1` 以 1 钻解锁（Flutter 侧无此路径，属新增攻击面） |

---

## 二、购买流程

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 二选一弹窗（金币/钻石） | `shop_screen.dart:218-269` `_chooseCurrency`：标题=商品名，两按钮等宽横排，取消返回 null | `shop_screen.gd:714-747` `_ask_currency`：同结构，标题按 card/hero/cardback 反查 | 一致 | — |
| 弹窗默认展示价 | 按钮文案带价：`pay_gold {'price':…}` / `pay_gem {'price':…}`（`:240,252`） | `shop_screen.gd:733,739`：`"%s %d" % [Gold, gold_price]` | 一致 | — |
| 登录前置 | `shop_screen.dart:149-152` `_requireLogin`；钻石购买另加 `_requirePaidAccount`（`:155-159`，需邮箱） | `shop_screen.gd:359-365` 按 `Iap.buy_gems` 的 `login` / `need_account` reason 弹同款 | 一致 | — |
| iOS 匿名购买会话 | `shop_screen.dart:163-172` `_ensurePurchaseSession`：未登录时静默 `deviceLogin(deviceId)`，满足 Apple 5.1.1(v) | `iap.gd:105-106`：`_buy_ios` 先 `Api.has_paid_account()`（`api_client.gd:78-79` = 已登录**且带邮箱**），否则 `need_account` | **语义不同** | **P0 丢资产/审核**：iOS 匿名设备账号在 Godot 侧根本买不了，Flutter 已按 Apple 要求放行 |
| 本地余额预检 | `shop_screen.dart:541-544`：`_data.gems < cost` / `_data.gold < cost` → 提示不足 | `meta_state.gd:507-514` `can_afford`；`buy_card:1044`、`buy_hero:997`、`buy_cardback:278` | 一致 | — |
| 服务端事务 | `shop_screen.dart:545-563` `_purchase` → `POST /api/shop/buy-{card,hero}`，成功用返回的 `gold/gems/unlocked*` 覆盖本地 | `meta_state.gd:456-481` `_sync_purchase` → `api_client.gd:557-560` 同接口，成功用返回余额覆盖 | 一致 | — |
| **网络失败处理** | `shop_screen.dart:549-553`：`res == null` 或 `!res.ok` → 提示失败并 **return，本地不扣钱不入档** | `meta_state.gd:480` 返回 `"network"` → `buy_card:1055-1059` / `buy_hero:1009-1013` **本地扣钱**并 `_add_to_collection` / `unlocked_heroes.append` | **语义不同** | **P0 丢资产**：Godot 断网也能"买到"，下次 `boot_screen.gd:201-203` 用服务端余额覆盖后扣款消失 → **白嫖商品**；Flutter 是直接失败 |
| 服务端余额不足回滚 | `shop_screen.dart:550-553`：直接报错 | `meta_state.gd:470-479`：`insufficient*` → `_fetch_balance()` 拉服务端权威值覆盖并 `save_game()` | 语义不同 | P2：Godot 多一次自动对账，方向正确 |
| 重复购买拦截（本地） | `shop_screen.dart:518`（英雄 `unlockedHeroes.contains`）、`:696`（卡牌 `onTap: isOwned ? null`） | `shop_screen.gd:691-694`（`_confirm_buy` 二次校验）、`meta_state.gd:991-992`（英雄）、`:1040-1041`（卡牌 `card_count>0`）、`:270-271`（卡背） | 一致 | — |
| 重复购买拦截（服务端） | `shop_screen.dart:550-553`：`already owned` → 只提示错误，**不补本地** | `meta_state.gd:1002-1008` / `1049-1054`：`already owned` → **本地补齐资产**且不扣钱 | 语义不同 | P1 数据不一致：换设备时 Godot 能自愈，Flutter 会卡在"买不了/没到手" |
| 失败文案粒度 | `shop_screen.dart:549-553`：透出 `res.error` 原文 | `shop_screen.gd:619,709`：任何失败都显示 `shop.insufficient` | 语义不同 | P2 体验：Godot 把网络错/服务端错统一报"余额不足" |
| 购买后流水 | `shop_screen.dart:205-208,526-529`：本地记 `card_purchase`/`hero_purchase` 事件 | `meta_state.gd:1062`/`1015`：本地 `_log_txn` | 一致 | — |
| 并发保护 | 无（Flutter 侧无幂等键） | `shop_screen.gd:351-355` `_purchasing` 闸门，防连点 | 语义不同 | P3：Godot 更严 |

---

## 三、已拥有商品展示规则

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 置灰系数 | `shop_screen.dart:704-705`（卡）、`:774-775`（英雄）：`Opacity(opacity: isOwned ? 0.5 : 1.0)` | `shop_screen.gd:16` `OWNED_DIM = Color(0.5,0.5,0.5)`；`:675`（卡）、`:593`（英雄）、`:261`（卡背 `owned and not equipped`） | 一致 | — |
| 点击禁用 | 卡 `:696` `onTap: isOwned ? null`；英雄 `:773` 同 | 卡 `:673-677` 只挂 owned 标签、不连 `clicked`；英雄 `:592-594` 不建购买按钮 | 一致 | — |
| 已拥有徽标 | `shop_screen.dart:723-724`、`:798-799`：`shop.owned_tag` | `shop_screen.gd:676`、`:594`：`shop.owned`（**不同 l10n 键**） | 语义不同 | P3 体验：两版文案键不同，翻译易分叉 |
| 已拥有时隐藏价格 | `shop_screen.dart:723-730`（不渲染 `WCurrency`） | `shop_screen.gd:673-685`（不渲染价格标签） | 一致 | — |
| 已拥有仍展示 | 卡：`shop_screen.dart:687` 候选池未过滤，靠 `isOwned` 置灰；英雄：`:765` 注释「不再过滤已拥有，保留展示」 | 卡：`shop_screen.gd:668` 同一批 6 张；英雄：`:563-566` 同一批 4 个 | 一致 | — |
| 卡背「已拥有但未装备」 | 无对应（Flutter 无卡背商店） | `shop_screen.gd:259-279`：置灰 + 保留「使用」按钮 | 缺失（Flutter 侧） | P2 |
| 服务端二次兜底 | 无 | `shop_screen.gd:691-694`：`card_count>0` → 提示并重建，不弹支付 | 语义不同 | P3：Godot 更严（防跨设备旧引用） |

---

## 四、签到 / 看广告奖励 / 刷新周期与上限

### 4.1 每日签到

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 入口位置 | 首页 `home_screen.dart:341-374` `_buildCheckinBar` | 商店顶栏 `shop_screen.gd:38-41`（`shop.checkin` 按钮） | 语义不同 | P2 体验 |
| 请求 | `activity_service.dart:51-62` → `POST /api/checkin`（Bearer） | `api_client.gd:644-648` 同接口 | 一致 | — |
| 基础金币 | 服务端 `database.ts:20` `CHECKIN_GOLD=500` | 同一服务端 | 一致 | — |
| 连续奖励 | `database.ts:21-22`：`streak >= 8` → +2000 | 同 | 一致 | — |
| 时区 | `database.ts:23` `CHECKIN_TZ_OFFSET_HOURS=8` | 同 | 一致 | — |
| 到账方式 | `home_screen.dart:378-379`：`await BalanceSyncService.refreshNow()` 后 `setState` 重读存档（**不本地加钱**） | `shop_screen.gd:765-770`：优先用 `goldTotal` 覆盖本地，缺失才 `Meta.add_gold(gained)` | 语义不同 | P2：Godot 有本地兜底路径，服务端未回 `goldTotal` 时会本地加钱（服务端也已加 → 双计） |
| 本地流水 | 不记（服务端 `earn_gold` 为唯一来源） | `shop_screen.gd:771`：`Meta.log_txn("checkin", …)` | 语义不同 | P3：脱机时 Godot 会显示一条 `txn.checkin`（该键在 Flutter l10n 中不存在） |
| 重复签到 | 服务端 `already:true`，`home_screen.dart:386` 提示 `home.checkin_done` | `shop_screen.gd:757-758` 先 `btn.disabled=true`，成功后不再恢复 | 语义不同 | P3 |
| 失败恢复 | `home_screen.dart:384` 弹 `home.checkin_failed`（按钮仍可点） | `shop_screen.gd:774-777` 恢复按钮文案 | 一致 | — |

### 4.2 看广告奖励（战后翻倍）

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 触发条件 | `game_screen.dart:996-999`：`isPlayerWinner` 才给 `onDoubleReward` | `battle_screen.gd:2072-2081`：`won && _mission_id=="" && _training_id==""` | 语义不同 | P2：Godot 额外排除冒险/训练局 |
| 广告位 | `AdPlacement.goldBonus = 'ad_gold_bonus'`（`ad_service.dart:15`） | `AdService.PLACEMENT_GOLD_BONUS`（`ad_service.gd:47`） | 一致 | — |
| 未看完 | `game_screen.dart:1012-1017`：提示 `game.ad_failed`，不发奖 | `battle_screen.gd:2090-2092`：同 | 一致 | — |
| **奖励金额** | `game_screen.dart:848-852`：PK 联机局 **150–300** 金（3 倍口径），人机局 **50–100** 金（`_rewardGold` 再给一份） | `battle_screen.gd:1990`：`_last_reward_gold = Meta.gold - gold_before`，而 `meta_state.gd:905` 不区分 PK、恒 `50 + rng(51)` → **50–100** | **语义不同** | **P1 算错钱**：PK 局翻倍少给 100–200 金 |
| 额外卡牌 | `game_screen.dart:1023-1026`：同稀有度 `isMinion` 随机一张，`unlockedCards` 追加 | `battle_screen.gd:2103-2108`：同稀有度 `is_minion`，`Meta.grant_card` | 一致 | — |
| 金币落账 | `game_screen.dart:1027-1030`：**只改本地存档**（`pd.gold + _rewardGold`），不上报 | `battle_screen.gd:2095-2102`：`Api.add_gold(extra_gold, "看广告奖励")`，成功用服务端余额覆盖 | 语义不同 | **P1 数据不一致**：Flutter 的广告金币只在本地；Godot 走服务端账本（更正确，但与 Flutter 行为不同） |
| 按钮防重 | `game_screen.dart` 无 disabled（靠弹窗关闭） | `battle_screen.gd:2088-2089`：点击即 `disabled=true` | 语义不同 | P3 |

### 4.3 刷新周期与上限

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 商店周期 | `shop_screen.dart:136-139` `_cycleKey(8)` → `_heroShopCache = 'hs_<cycle>'`（`:128`）；卡、英雄共用同一周期种子 | `shop_defs.gd:88-105`：`CYCLE_HOURS=8`，`cycle_key/cycle_seed/cycle_code` | 一致 | — |
| 卡牌批次 | `shop_screen.dart:689` `pool.take(6)`（注释 `:682` 写「每2h刷新」与代码 8h 不符，代码为准） | `shop_defs.gd:89` `CYCLE_CARD_COUNT=6`；`shop_screen.gd:640` | 一致 | — |
| 英雄批次 | `shop_screen.dart:767` `pool.take(4)` | `shop_defs.gd:90` `CYCLE_HERO_COUNT=4`；`shop_screen.gd:563-564` | 一致 | — |
| **同一周期选出的是不是同一批** | `Random(_heroShopCache.hashCode)`（`:686,764`）—— Dart `String.hashCode` | `cycle_seed()` = `("hs_%d").hash()`（`shop_defs.gd:99-100`）—— GDScript 字符串 hash；英雄另加 `+1`（`shop_screen.gd:564`） | **语义不同** | **P1 数据不一致**：同一 8h 窗口两版挂出**完全不同**的 4 英雄/6 卡牌，玩家跨端看到的商店不一样 |
| 每日任务刷新 | `MetaDefs.QUEST_REFRESH_PER_DAY`（Flutter 侧同值 1） | `meta_defs.gd:24-25`：`DAILY_QUEST_COUNT=3`、`QUEST_REFRESH_PER_DAY=1` | 一致 | — |
| 卡牌稀有度筛选 | **无**（Flutter 商店无筛选行） | `shop_screen.gd:18,642-654`：`RARITY_FILTERS` 五档（仅过滤本批 6 张） | 多余实现 | P3 |
| 刷新代号展示 | `shop_screen.dart:627`：英雄副标题 `hashCode % 100` | `shop_screen.gd:104-105,558-559`：`cycle_code()`，卡牌也显示 | 语义不同 | P3 |

---

## 五、充值 / IAP / Xsolla

### 5.1 下单

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 平台分流 | `shop_screen.dart:322-365`：iOS→Apple IAP；Web/Android→Xsolla，Android Xsolla 失败再降级 IAP（`:362-363`） | `iap.gd:30-33,53-92`：iOS→StoreKit；其余→Xsolla；**无 IAP 降级** | 语义不同 | P2 体验：Android Xsolla 起不来时 Godot 直接失败 |
| 支付中标记 | `shop_screen.dart:343-345`：`markXsollaPending(true)` + `markXsollaPendingAt(now)` | `iap.gd:74-75`：`SaveData.set_pending_payment(at, sku, orderId)` | 一致 | — |
| 下单接口 | `xsolla_payment_service.dart` → `POST /api/payment/create-token` | `api_client.gd:565-573` 同接口（body 多 `returnUrl`） | 一致 | — |
| 服务端建单顺序 | `routes/api/[...].ts:501-525`：**先落 pending 订单再取 token**，取 token 失败则标 `failed` | 同 | 一致 | — |
| 沙盒判定 | `routes:493-497`：由 `players.sandbox_payment` 决定，**不接受客户端传参** | `api_client.gd:568-569` 注释称「Web 版默认要沙盒」，实际未传参 | 语义不同（注释与实现不符） | P2：注释会误导后续实现成「客户端可指定沙盒」 |
| 邮箱门槛 | `shop_screen.dart:330` `_requirePaidAccount`（仅非 iOS） | `iap.gd:62-67`（Xsolla 分支）+ `:105-106`（iOS 分支也拦） | **语义不同** | **P0**：见 §2 iOS 匿名购买 |
| 支付页打开方式 | Web 同页跳转（`xsolla_payment_service.dart`） | `iap.gd:76-91`：Web 开独立窗口 + `window.mfPayReturn` 回调；Android `OS.shell_open` | 语义不同 | P2：Godot 保住了牌局状态，Flutter 会整页重载 |

### 5.2 回调与到账判定

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 跳回入口 | `shop_screen.dart:46,50-123` `_handleXsollaReturn`（`takeReturnStatus`） | `shop_screen.gd:71,151-171` `_settle_pending_payment`（`SaveData.take_payment_return`） | 一致 | — |
| 取消 | `shop_screen.dart` 无独立分支 | `shop_screen.gd:80-84,159-163`：`status` 含 `cancel` → 清 pending + 提示「未扣款」 | 语义不同 | P3：Godot 更准确 |
| 到账判定依据 | `shop_screen.dart:65-76`：**先按订单查** `checkXsollaCredited(playerId, pendingAt)` 轮询 11 次 × 2s | `shop_screen.gd:104-144`：**先轮询余额**（10 次 × 2s），余额变了再查 `payment_order_status` / `payment_recent` 决定记「充值」还是「校准」 | 语义不同 | P2：Godot 以余额为真相（更稳），Flutter 以订单为真相 |
| 是否自行推算差额 | `shop_screen.dart:375-381`：`gemDiff = 服务端 - 本地`，只补正数（`_pollXsollaBalance`） | `shop_screen.gd:96-103,127`：明令禁止差额相加，`sync_balance_from_server(srv, …)` 直接对齐 | **语义不同** | **P1 数据不一致**：同一次到账，两版记入的交易金额不同 |
| 结果弹窗 | `shop_screen.dart:81-120`：成功 / 处理中两态 + 售后 / 客服 | `shop_screen.gd:405-439` `_show_payment_result`：同两态同按钮 | 一致 | — |
| 售后地址 | `openAfterSalesPage()`（`shop_screen.dart:99`） | `shop_screen.gd:468-471`：iOS → `reportaproblem.apple.com`，其余 → `help.xsolla.com` | 一致 | — |
| 轮询次数 | `shop_screen.dart:370`：6 次 × 2.5s | `iap.gd:26-27`：`POLL_TIMES=6`、`POLL_WAIT=2.5` | 一致 | — |
| 结算轮询 | `shop_screen.dart:69`：11 次 × 2s | `iap.gd:331-332`：`SETTLE_TIMES=8`、`SETTLE_WAIT=1.5` | 语义不同 | P3 |

### 5.3 到账 / 幂等 / 沙盒

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 收据校验 | `balance_service.dart:84-116` `verifyIAPReceipt` → `POST /api/balance/verify-iap` | `api_client.gd:526-547` 同接口同字段 | 一致 | — |
| 服务端发钻 | `database.ts:910-952`：Apple 校验 → `IAP_GEM_MAP[productId]` | 同 | 一致 | **P1**：见 §1.3，iOS 档位用的是 Xsolla 总数 |
| 幂等键 | `database.ts:921` `transactionId \|\| info.transactionId` → Redis `iap:<tx>` NX 120s + `externalId` 查重 | 同 | 一致 | — |
| 客户端幂等 | `shop_screen.dart:422-429`：`alreadyProcessed` → 不再本地加钻 | `iap.gd:139-145`：`gained>0` 才 `grant_gems`，`alreadyProcessed` 且 `gained==0` 时改 `poll_balance()` 补差 | 语义不同 | P2：Godot 多一条兜底 |
| **本地沙盒发钻** | 无 | `iap.gd:151-166` `_grant_local`：Debug 包 + 无 transactionId → 按档位**本地直接发钻**，不到服务端 | 多余实现 | **P0 丢资产/可刷**：Debug 包可无限免费得钻；虽限 `OS.is_debug_build()`，但无服务端痕迹 |
| 沙盒标记 | 交易页**不显示**任何沙盒字段 | `transactions_screen.gd:150-153`：`txn.sandbox` 徽标；来源 `paymentOrder.sandbox`（`routes:497,511`） | 缺失（Flutter 侧） | P3 |
| 恢复购买 | `shop_screen.dart:438-451` + `:289-320`：iOS 未登录先设备登录，再逐条 `verifyIAPReceipt` | `iap.gd:302-324` + `shop_screen.gd:220-231`：`StoreKit` 未接时如实提示不可用 | 语义不同 | P2：Godot 非 iOS 恒返回 0（提示「恢复失败」） |
| 战令解锁 | 免费（`battle_pass_service.dart:45-49`） | `api_client.gd:551-555` → 扣 300 钻 | **语义不同** | **P0**，见 §1.6 |
| 服务端是否校验价格 | — | `database.ts:1270-1273`：只校验 `cost>0`，不校验 `==300` | 语义不同 | **P0**：客户端可自定义价格 |

### 5.4 服务端 Webhook

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 验签 | `routes/api/[...].ts:560-575`：`getSignatureSource` 区分生产/沙盒密钥，失败 400 | 同 | 一致 | — |
| 沙盒密钥越权防护 | `routes:626-639`：沙盒密钥只能给 `sandboxPayment` 账号入账，否则 200 但拒绝 | 同 | 一致（共同资产） | — |
| 幂等 | `database.ts:851-867`：Redis `xsolla:<txn>` NX 300s + `externalId` 查重 | 同 | 一致 | — |
| 金额反查 | `routes:648-676`：无 `virtual_currency` 时按「金额 + 最近 6h pending 单（±1 分）」反查 | 同 | 一致 | — |
| dry_run | `routes:615-623`：`dry_run=1` 不入账回 200 | 同 | 一致 | — |
| 失败重试 | `routes:700-712`：入账失败回 500 触发重试并标 `failed` | 同 | 一致 | — |

---

## 六、交易记录页

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 数据来源 | `transactions_screen.dart:42-44`：`BalanceService.getTransactions`（服务端）+ `SaveManager.loadEvents`（本地事件流），**两者合并** | `transactions_screen.gd:201-207,246-285`：优先服务端；仅当 `Api.transactions_ok == false` 才回退 `Meta.transactions(_days)` | **语义不同** | **P1 数据不一致**：在线时两版显示的行数/条目不同 |
| 合并规则 | `transactions_screen.dart:205-333` `mergeTransactionRows`：同「类型+金额+日」去重（服务端优先），`gem_purchase` 的 `opened` 在已有 `credited` 时抑制，`card/hero_purchase` 与 `spend_gold` 绝对值去重 | `transactions_screen.gd:266-282`：不做任何去重，服务端有数据就**整段丢弃**本地流水 | **语义不同** | P1：Flutter 会补出「买了什么」，Godot 只有服务端视角 |
| 时间窗 | `transactions_screen.dart:21`：3 / 30 / 0 三档，`:209` 本地事件按 `DateTime.now()-days` 过滤 | `transactions_screen.gd:13-19`：同三档；服务端 `routes:347-349` 夹取 `0..3650` | 一致 | — |
| 服务端条数上限 | 无（`database.ts:1517` `take: 2000`） | 同 | 一致 | — |
| 类型文案 | `transactions_screen.dart:52-77` `_typeLabel`：`earn_gems/spend_gems/earn_gold/earn_gold_match/spend_gold/exchange/gem_purchase/card_purchase/hero_purchase`，有 `detail` 时优先显示 detail | `transactions_screen.gd:325-335` `_kind_from_type`：只映射 `earn_*/spend_gold|gems` + `*disenchant*`，**无 `earn_gold_match`、无 `exchange`** | **语义不同** | P2 体验：Godot 侧对局金币与兑换行落到通用键 |
| 兑换一行还是两行 | 本地 `gold_exchange` 事件合并为**一行** `exchange`（`transactions_screen.dart:285-292`） | 服务端本就两条（`database.ts:990-995` `spend_gems` + `earn_gold`）→ Godot 显示**两行** | **语义不同** | P2 体验 |
| 商品名 | 服务端 `detail`/`sku` 原样显示（`:53-54`） | `transactions_screen.gd:294-321` `item_from_server_row`：`sku` → 兼容 `cardback:cb_x` / 中文全角括号格式，`:355-377` 再翻成卡名/英雄名 | 语义不同 | P3：Godot 可读性更好（但依赖正则猜格式） |
| 时间格式 | `transactions_screen.dart:79-84`：`MM-dd HH:mm` | `transactions_screen.gd:339-347`：`YYYY-MM-DD HH:mm:ss`（UTC→本地） | 语义不同 | P3 |
| 余额展示 | 无 | `transactions_screen.gd:42-46,234-241`：头部显示服务端权威 `gold/gems`，拉不到才用本地 | 缺失（Flutter 侧） | P3 |
| 充值订单区块 | **无**（只有流水） | `transactions_screen.gd:99-169`：`/api/payment/my-orders` 全字段订单卡（状态/SKU/金额/沙盒/订单号/发票号/交易号/失败原因） | 缺失（Flutter 侧） | P2：Godot 是「充了钱没到账」的唯一可查入口 |
| 广告位 | `transactions_screen.dart:118` `AdBannerSlot` | `transactions_screen.gd:34-35` `wants_banner = true` | 一致 | — |
| 空态 | `transactions_screen.dart:98-100` `txn.empty` | `transactions_screen.gd:83-85` `txn.empty` + `txn.empty_hint` | 语义不同 | P3 |
| 登录等待 | `transactions_screen.dart:33-37`：最多 3s 等 auth 恢复 | `transactions_screen.gd:203,213,225`：`Api.player_id == ""` 直接放弃 | 语义不同 | P2 体验：冷启动瞬间进页 Godot 显示空 |

---

## 七、余额同步

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 上报时机 | `balance_sync_service.dart:53-56` 5s 轮询 + `:103-107` 变动后 2s 防抖 + `:110-131` 5s 最小间隔节流；`_uploadIfDue` 调 `syncBalance(gems, gold)` | `api_client.gd:461-467` `sync_balance`；调用点由各业务动作自行触发（商店、签到、兑换、支付、`boot_screen.gd:201-203` 登录后对齐），**无定时轮询** | 语义不同 | P2 数据不一致：Godot 无周期性对账，脱机改动不会被拉平 |
| 上报内容 | 完整 `gems` + `gold` | 同 | 一致 | — |
| **服务端拒绝客户端加钻** | `database.ts:1027-1034`：`gemDelta > 0` 时**只记 `sync_rejected` 异常流水（amount 0）**，余额不变 | 同（共用服务端） | 一致 | — |
| 金币正差额度 | `database.ts:1036-1051`：单次 ≤ **1000**、每日 ≤ **8000**（按当日 `earn_gold` 累计） | 同 | 一致 | — |
| 本地余额对齐（只增） | `balance_sync_service.dart:256-270` `_reconcileBalanceFromServer`：**只补正差**，负差忽略 | `meta_state.gd:1333-1350` `sync_balance_from_server`：**直接赋值** `gems = server_gems`（可减）；`:1363-1367` `align_balance_from_server` 双币种直接赋值 | **语义不同** | **P1 数据不一致**：Godot 会下调本地余额（更贴近真相），Flutter 永不降 → 同一账号两端显示不同钻石数 |
| 不一致时的流水 | `balance_sync_service.dart` 不写流水；`shop_screen.dart:375-387` 在补差时写 `gem_purchase(credited)` | `meta_state.gd:1346-1347`：仅 `reason=="payment"` 且 `delta>0` 才写 `gem_purchase`，其余一律不造账 | 语义不同 | P2：Flutter 可能把陈年差额记成「钻石充值」 |
| 登录后强制对齐 | `balance_sync_service.dart:62-67` `afterLogin` → `refreshNow` → `_reconcileBalanceFromServer`（只增） | `boot_screen.gd:196-203`：`Cloud.restore_if_fresh()` 后 `Api.balance()` → `align_balance_from_server`（**双币种覆盖**） | **语义不同** | **P1**：Godot 的本地余额在登录后一定等于服务端；Flutter 可能高于服务端 |
| 交易页是否触发对账 | — | `transactions_screen.gd:25-29`：明确**不**调用 `sync_balance_from_server`，只读显示 | 语义不同 | P3（避免造账，正确） |
| 「钻石调整 / 余额校准」条目 | 无 | `meta_state.gd:1340-1345` 注释明确不再写 `gem_correction`/`balance_sync`（历史缺陷已修） | 一致 | — |
| 游客/未登录 | `balance_sync_service.dart:75` 未登录直接 return | `meta_state.gd:486-489` `spend_sync_enabled`/`Api.has_account()` 为假时放行本地 | 一致 | — |

---

## 摘要

1. 价格表（卡牌/英雄/钻石档/兑换）**数值、公式、取整全部一致**；卡背商店是 Godot 单边新增。
2. 最严重的经济分叉在**战令**：Flutter 免费，Godot 扣 300 钻，且服务端接受客户端报价。
3. Godot 断网时「本地记账 + 补发商品」，登录后被服务端余额覆盖 → 白嫖商品；Flutter 是直接失败。
4. 交易记录页两端合并规则不同：Flutter 服务端+本地去重合并，Godot 在线时整段丢弃本地流水。
5. 余额同步：Flutter 只增不减，Godot 登录后双币种硬覆盖 —— 同账号两端必然显示不同钻石数。
6. 商店 8h 周期两边算法不同（Dart `hashCode` vs GDScript `hash`），同窗口挂出的商品不是同一批。
7. iOS 匿名购买：Flutter 按 5.1.1(v) 放行设备账号，Godot 强制邮箱，直接买不了。
8. 看广告翻倍：PK 联机局 Flutter 给 150–300 金，Godot 不区分 PK、恒 50–100，且 Godot 会写服务端账本。
9. 服务端 `GEM_SKU_MAP` 是 Xsolla 总数（含 +20%），iOS 走同一张表 → 每档多给 12/70/150/400/900 钻。
10. 修复优先级：战令价 → 断网白嫖 → iOS 匿名 → 余额对齐方向 → 交易页合并。

## 最严重 5 条

| # | 问题 | 依据 | 级别 |
|---|---|---|---|
| 1 | **高级战令价格分叉**：Flutter 免费解锁，Godot 扣 300 钻；服务端 `unlockBattlePassPremium` 直接采信客户端 `cost`，改包 1 钻可解锁 | `battle_pass_screen.dart:162-166` ↔ `meta_defs.gd:30` + `meta_state.gd:713-741` + `database.ts:1270-1273` | P0 算错钱 |
| 2 | **Godot 断网可白嫖商品**：`_sync_purchase` 返回 `network` 时本地扣钱并发货，登录后 `align_balance_from_server` 用服务端余额覆盖，扣款消失 | `meta_state.gd:480,1009-1013,1055-1059` ↔ `boot_screen.gd:201-203`；Flutter 对应 `shop_screen.dart:549-553` 是直接失败 | P0 丢资产 |
| 3 | **iOS 匿名购买被 Godot 拦死**：`_buy_ios` 先要求 `has_paid_account()`（带邮箱），违反 Apple 5.1.1(v)；Flutter 已用 `deviceLogin` 静默建号 | `iap.gd:105-106` + `api_client.gd:78-79` ↔ `shop_screen.dart:163-172,327-338` | P0 丢资产/审核 |
| 4 | **iOS 每档多发钻**：`GEM_SKU_MAP` 是 Xsolla 总数（72/420/900/2400/5400），iOS 收据校验也用它，而客户端只显示 60/300/600/1500/3000 | `database.ts:917` + `xsolla.ts:136-142` ↔ `shop_screen.dart:461,463` | P1 算错钱 |
| 5 | **余额对齐方向对反**：Godot 登录后双币种硬覆盖（可降），Flutter 只补正差（不降）→ 同账号两端钻石数长期不同；且 Godot 无 5s 轮询对账 | `meta_state.gd:1333-1367` + `boot_screen.gd:201-203` ↔ `balance_sync_service.dart:53-56,256-270` | P1 数据不一致 |
