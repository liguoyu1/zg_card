# 07 前后端交互层（API 契约）

三方对照：Flutter 客户端（`lib/`）↔ Godot 客户端（`godot_client/scripts/`）↔ 服务端实际路由（`server/routes/api/[...].ts`）。
服务端缺席的路由用线上 curl 实测确认为 404。

## A. 路由覆盖：有两条接口根本不存在

| 接口 | Flutter 调用点 | Godot 调用点 | 服务端 | 实测 |
|---|---|---|---|---|
| `POST /api/device-report` | `device_report_service.dart:50` | `api_client.gd`（设备上报） | **无此路由** | `{"error":"Not found"}` |
| `GET /api/hero-stats` | `hero_stats_screen.dart:31` | 未调用（本地算） | **无此路由** | `{"error":"Not found"}` |

后果：Flutter 启动/登录/支付回跳三次设备上报全部静默 404；英雄战绩页服务端数据永远为空。
Godot 的 `hero_stats` 页改成本地统计，因此**两端看到的数据源不同**（Flutter 期望全服、Godot 只算本机）。

## B. 鉴权口径：同一接口两种身份模型

| 接口 | Flutter | Godot | 服务端要求 | 判定 |
|---|---|---|---|---|
| `POST /api/match/record` | **不带 Authorization**，只在 body 传 `odID`（`balance_service.dart:372-392`） | 带 `Bearer` token（`api_client.gd:355`） | 昨天加严成只认 token | **不一致，且打断线上**：Flutter 全部 401（fire-and-forget，玩家无感，`matches` 表断流）。已修：token 优先，无 token 回落 `body.odID` |
| `POST /api/player/update-stats` | 用 `online_game_service` 自己 guest 登录拿到的 token（`online_game_service.dart:19-21`） | 用账号 token | 只认 token | **语义不一致**：Flutter 的联机战绩记到**临时 guest 账号**，Godot 记到主账号。同一玩家两版 ELO 分属两个身份 |
| `GET /api/save` `PUT /api/save` | 账号 token | 账号 token | token + `odID===token.playerId` | 一致 |
| `POST /api/shop/buy-*` | `buy-hero` / `buy-card`（**从不调 buy-cardback**） | `buy-hero` / `buy-card` / `buy-cardback` | token | 卡背购买是 Godot 单边契约 |

## C. 字段契约

| 接口 | Flutter 发送 | Godot 发送 | 服务端实际读取 | 判定 |
|---|---|---|---|---|
| `match/record` | `odID, heroId, heroClass, opponentHero, opponentId, won, goldEarned, isPk, damage` | `won, draw, heroId, damage, duration, mode, rewardGold` | `won, draw, heroId, opponentId, damage, turns, duration, boss, mode, rewardGold, rewardCard` | **双方各丢一半**：Flutter 的 `heroClass/opponentHero/goldEarned/isPk` 服务端从不读；Godot 的 `duration/mode` Flutter 从不发 |
| `save/version` | 读 `updatedAt`（`balance_service.dart` 上传返回） | 读 `version`（`api_client.gd:421`） | 返回 `{success, updatedAt}` | **Godot 解析错，恒 -1**（已修：改读 `updatedAt` 并转 unix 秒） |
| `announcements?lang=` | 映射：`zh/zh_TW→zh`，其余→`en` | 传完整 `Locale.code` | 按 locale 精确匹配（库内只有 zh/en） | **不一致**：ja/de/th 等 8 语言公告永久空白（已修：按 Flutter 映射） |
| `analytics/event` | `{clientId, accountId, locale, platform, events[]}` | 同结构（`analytics.gd:75-78`） | 批量入库 | 一致 |
| `ad-event` | placement `ad_gold_bonus`，outcome 4 态 | placement `gold_bonus`，outcome 2 态 | 按字符串分组统计 | **不一致**：`/api/ad-stats` 报表被撕成两半（未修，P1） |
| `balance/sync` | `{odID, gems, gold}` + token | 同 | 同 | 一致 |
| `balance/exchange` | `{gemsCost, goldReward}` | 同 | 同 | 一致 |
| `shop/buy-*` | `{assetId, cost, currency}` | 同 | 同（但**不校验价格**，P0 见 02） | 一致但有安全缺口 |
| `checkin` | `{}` + token | `{}` + token | 按 token | 一致 |

## D. 错误约定

服务端绝大多数分支返回 **HTTP 200 + `{error: '...'}`**（只有少数真 4xx）。
Flutter 判断 `body['success'] != true`，Godot 判断 `error` 字段是否存在 —— 两端都“能工作”，但对“失败”的定义不同；一旦服务端改成真 4xx，Flutter 侧会把错误当成功解析（`body['success']` 为 null）。

## E. 已修（本轮）

1. `match/record` 兼容 Flutter 旧调用（token 优先 + `odID` 回落），恢复线上 Flutter 对上局表的写入。
2. Godot `save_version()` 改读 `updatedAt`（原来恒 -1）。
3. 公告语言参数按 Flutter 映射（`zh*→zh`，其余 `→en`）。

## F. 待修

1. **P1**：`/api/device-report` 路由不存在（两端都调）——要么补路由，要么两端删掉调用。
2. **P1**：`/api/hero-stats` 不存在，Flutter 页面数据源为空；Godot 用本地统计，口径不同。
3. **P1**：`ad-event` placement / outcome 枚举统一（影响收益报表）。
4. **P1**：Flutter 联机用 guest 身份 → 战绩/ELO 归属与 Godot 不同，需统一到账号身份。
5. **P2**：`match/record` 字段集统一（`heroClass/opponentHero/goldEarned/isPk` 要么服务端落库，要么两端都别发）。
6. **P2**：错误约定统一（真 4xx + `{error}`），两端解析同步改。

## G. 兼容红线（不改 Flutter 代码与行为）

Godot 是新版本，服务端两版共用 —— 任何服务端加严都等于改 Flutter 的运行行为。
审计出三处我自己踩过的，已全部改回兼容：

| 改动 | 对 Flutter 的影响 | 处置 |
|---|---|---|
| `match/record` 只认 token | Flutter 不带 Authorization → 401，对局表断流 | token 优先 + 无 token 回落 `body.odID` |
| `profile` 只返回 `id/name/elo` | Flutter 读 `odID/odName/rating/totalMatches/winCount/winRate` → 全默认值 | 新增旧字段别名（仍是白名单，无 `passwordHash/guestToken`） |
| 存档忽略 `unlockedHeroes` | Flutter 买的英雄上传后不落库，重装即丢 | 改为并集；只把「恰好等于全 21 位」判定为旧 Godot 脏数据并忽略 |
| 云端 `unlockedCards` 可被空表覆盖 | 一次空上传抹掉全部已购卡（实测发生） | 空表 + 库里非空 → 保留库里那份（不做并集，否则分解删卡失效） |

实测（新建 guest 账号，避免污染玩家数据，测完已删除）：
- profile 同时返回 `odID/odName/rating/totalMatches/winCount/winRate`，无敏感字段
- 上传 `[H_B001,H_B002]` → 库里 `[H_B001,H_B002]`
- 上传全 21 位（旧 Godot 脏数据）→ 库里不变
- 再上传 `[H_B003]` → 并集 `[H_B001,H_B002,H_B003]`
