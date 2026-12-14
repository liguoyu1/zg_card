# 01 · 存档 / 云同步 / 账号 / 登录

对照对象：Flutter `lib/`（线上版，行为权威） ↔ Godot `godot_client/scripts/`。
两侧共用同一后台（`server/routes/api/[...].ts`、`server/utils/database.ts`），
服务端实现作为判定参照。下表每条都标了双方 file:line。

| 判定 | 含义 |
|---|---|
| 一致 | 行为/数值对齐 |
| 语义不同 | 功能存在，规则或字段含义不同 |
| 缺失 | Flutter 有、Godot 无 |
| P0/P1/P2/P3 | 丢钱丢资产 / 数据不一致 / 规则体验 / 纯展示（见 `README.md`） |

---

## 1. 登录 / 游客 / 设备登录 / token 落地

| # | 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|---|
| 1.1 | 启动恢复本地会话 | `auth_provider.dart:17-31` → `auth_service.dart:44-60`（`auth_token`/`auth_player_id`/`auth_player_name`） | `api_client.gd:44-50` → `_load_account()` `api_client.gd:823-834`（`user://account.json`） | 一致 | — |
| 1.2 | token 落地时机 | 登录成功即 `_persist()` 写 SharedPreferences：`auth_service.dart:84-98`，调用点 `:138 :157 :176 :195 :252` | 先落内存，再 `_save_account()` 写 `user://account.json`：`api_client.gd:247-267`（`_accept_session`）、`:72`（`ensure_account`）、`:837-846` | 一致 | — |
| 1.3 | 存档的账号隔离 | 存档 key 带账号前缀 `accountId_`，切号换存档区：`save_manager.dart:19-24, 30-54` | 只有一份 `user://meta.json`，**不按账号隔离**：`meta_state.gd:16` | 语义不同 | P0：换号依赖 `logout()` 的 `reset_local()` 兜底；不走退出的换号会把上一个人的金币/卡/流水带进新账号 |
| 1.4 | 设备登录（匿名） | `auth_service.dart:185-201`（`POST /api/auth/device`，iOS 内购前置）；调用 `shop_screen.dart:157-169`、`:438-445` | `api_client.gd:56-74` `ensure_account()`（device 幂等，失败回落 guest）；启动即调 `boot_screen.gd:189` | 一致 | — |
| 1.5 | 游客登录 | 独立入口 + 玩家自填昵称：`login_screen.dart:78-95` → `auth_provider.dart:50-54` → `auth_service.dart:166-182`（`POST /api/auth/guest`） | 无独立游客入口；仅 device 失败时用「玩家+随机数」调 guest `api_client.gd:60-62`；账号页「游客」实为 `ensure_account()` `account_screen.gd:171-175` | 语义不同 | P2：同设备永远拿到同一个匿名账号，昵称输入基本无效（服务端按 deviceId 返回旧名） |
| 1.6 | 游客→邮箱注册（保留进度） | 携带 `migrateToken` 原地绑定：`auth_service.dart:131-133` | 只发 `{email,password,name}`：`api_client.gd:89-99` | 缺失 | P0：升级即新建账号，游客已购钻石/卡留在孤儿匿名号；不满足 Apple 5.1.1(v)「保留匿名账号资产」 |
| 1.7 | Xsolla 静默登录 | 启动无会话即试：`auth_provider.dart:21-27` → `auth_service.dart:261-275` | 首页才试：`main_menu.gd:86-90` → `api_client.gd:123-157`；回调 token 兑换 `account_screen.gd:255-272` | 语义不同 | P2：时机晚一屏，Web 首屏可能先以游客态渲染 |
| 1.8 | 登录后触发云同步 | `_bindBalanceSync()` `auth_provider.dart:87-93` → `setSession`+`afterLogin`（`balance_sync_service.dart:32-41, 62-67`） | 调用方手动：`account_screen.gd:178-183`（恢复限时 8s → `Cloud.activate()`）；启动路径 `boot_screen.gd:188-205` | 语义不同 | P1：登录后不做 `players` 表余额对齐（对齐只在启动 `boot_screen.gd:201-203`），换号后余额可能取到上一号的值 |
| 1.9 | 登录后设备信息补报 | `login_screen.dart:71-73`（游客不补报 `:90-92`） | 无 | 缺失 | P3：仅埋点 |

---

## 2. 上传时机与节流；空档 / 默认档判定

| # | 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|---|
| 2.1 | 触发源 | 写档回调：`main.dart:81-82` → `save_manager.dart:60, 90` → `schedule()` | `Meta.changed` 信号：`cloud_save.gd:36`（`activate()` 连接 `:31-37`）→ `_schedule()` `:39-42` | 语义不同 | P1：Godot 只在显式 `Meta.save_game()`/发信号处上传；静默改字段（如直接写 `Meta.gold` 未发信号）不触发 |
| 2.2 | 防抖 | 2 秒：`balance_sync_service.dart:103-107` | 6 秒 one_shot Timer（重复 start 重置）：`cloud_save.gd:13, 22-28, 39-42` | 语义不同 | P2：跨端可见延迟更长 |
| 2.3 | 最小上传间隔 | 5 秒，窗口内改动排队补传：`balance_sync_service.dart:26, 110-120` | 无「已上传时刻」概念，只有 6 秒静默合并；连续变更可每 6 秒一次 PUT | 语义不同 | P2：弱网下 PUT 次数更多（每次 PUT 前还多一次 GET，见 2.8） |
| 2.4 | 启动/回前台/周期拉取 | 5 秒轮询 `balance_sync_service.dart:27, 53-56`；回前台 `main.dart:164-166`；登录后 `:62-67` | 仅启动一次 `boot_screen.gd:195`、登录后一次 `account_screen.gd:192`；**无轮询、无生命周期拉取** | 缺失 | P0：另一端的改动在本次进程内永不被拉下（只能重启/重登），多端长期分叉 |
| 2.5 | 空档判定 `isEmptySave` | `save_merger.dart:39-42`：`pd.unlockedCards.isEmpty && pd.unlockedHeroes.length <= 1 && (coll == null \|\| coll.cards.isEmpty)`；唯一用途：判断**云端**是否空档 `balance_sync_service.dart:169` | 无同名函数；等价判定分散：`fresh`（无 meta.json）`cloud_save.gd:160`、卡为空 `:176` | 缺失 | P1：Godot 无「云端空档」概念，云端被写成全空 `playerData` 时识别不出来 |
| 2.6 | 默认档判定 `isDefaultSave` | `save_merger.dart:45-50`：`d.firstRun \|\| (d.gems == 0 && d.gold <= 100 && d.unlockedCards.isEmpty && d.unlockedHeroes.length <= 1)`；用途①跳过上传 `balance_sync_service.dart:122`；用途②云端无档且本地非默认才上传 `:149` | 无；跳过交给服务端 `database.ts:1214-1226`（同表达式，但不看 `firstRun`） | 语义不同 | P1：Godot 每条变更都真发 PUT，靠服务端兜底；`firstRun` 语义缺失（Godot 恒发 `firstRun:false`，`cloud_save.gd:140`） |
| 2.7 | 上传内容 | 整包 `{playerData, collection, exportTime}` `save_manager.dart:211-215`；`PUT /api/save` `balance_service.dart:169-193` | `{playerData, client:"godot", version}` `cloud_save.gd:48-50`；`api_client.gd:395-400` | 语义不同 | P1：Godot 不传 `collection`（卡副本/收藏并集断在这里）；Flutter 不传 `unlockedCardbacks`/`bpPremium`（见 3.17/3.18） |
| 2.8 | 上传前先读云端 | 需要全量时才拉：`balance_sync_service.dart:83-93, 133-186` | **每次 flush 都 GET 再 PUT**：`cloud_save.gd:48-49, 65-100` | 语义不同 | P1：请求量翻倍；GET→PUT 之间无版本校验，天然竞态 |
| 2.9 | 上传失败处理 | 静默，5 秒轮询即重试通道：`balance_sync_service.dart:95-99` | 只记 `last_upload_ok/last_error` `cloud_save.gd:51-53`；等下一次 `Meta.changed` 或 6 秒定时器 | 语义不同 | P1：长时间无本地变更时失败存档不会自动补传 |
| 2.10 | 上传前归属纠正 | `pd.id != _playerId` 时改写 id/name：`balance_sync_service.dart:277-281` | 无（直接取 `Api.player_id`：`cloud_save.gd:125-126`） | 一致 | — |

---

## 3. 合并规则逐字段

Flutter 的合并在**拉取**路径：本地为基准、云端并入（`balance_sync_service.dart:184, 190-204` + `save_merger.dart:8-36`）。
Godot 的合并在**上传**路径：只把服务端独占字段并进待上传包（`cloud_save.gd:65-100`）；拉取路径只做「只增不减」对账（`:173-204`）。

| # | 字段 | Flutter 规则 | Godot 规则 | 判定 | 影响 |
|---|---|---|---|---|---|
| 3.1 | `name` | 本地优先 `save_merger.dart:10`；合并后强制 `_playerName` `balance_sync_service.dart:200` | 本地优先（上传 `Api.player_name`），云端名不恢复 | 一致 | — |
| 3.2 | `level` / `exp` | `max` `save_merger.dart:11-12` | 不合并（恒 `1` / `stats.bpXp`） | 语义不同 | P2：等级/经验不跨端 |
| 3.3 | `gold` / `gems` | 双方 `max` `save_merger.dart:13-14`；另有服务端权威只增补差 `balance_sync_service.dart:256-270` | 本地覆盖云端（`cloud_save.gd:127-130` 只并专属字段）；仅启动时用 `players` 表硬对齐 `meta_state.gd:1363-1367` | 语义不同 | P0：本地少 → 上传即压掉云端余额；本地多 → 只在个别路径调 `/api/balance/sync` 补 |
| 3.4 | `rankScore` | `max` `save_merger.dart:15` | 本地覆盖 `cloud_save.gd:131`；老档不读云端（只在 `fresh` 时读 `:166-169`） | 语义不同 | P1：换端 ELO 回退/分叉 |
| 3.5 | `rank` | `max` `save_merger.dart:16` | 恒 `1` `cloud_save.gd:132` | 语义不同 | P2 |
| 3.6 | `unlockedHeroes` | 并集 `save_merger.dart:17`；服务端反制为「库中列表权威」`database.ts:1222-1227` | 上传并集（本地∪云端∪`Meta.unlocked_heroes`）`cloud_save.gd:85-98`；拉取时**云端覆盖本地**（+初始英雄）`:183-194` | 语义不同 | P1：本地刚买未上传的英雄，在另一台设备登录会被覆盖（靠服务端 buy-hero 记账兜底） |
| 3.7 | `unlockedCards` | 并集 `save_merger.dart:18` | 上传只带本地 `Meta.collection` 键（`cloud_save.gd:116-118`），**不与云端并集**；服务端也只护英雄（`database.ts:1222-1227`） | 缺失 | P0：旧设备本地卡少 → PUT 整包覆盖，云端已购卡被抹掉 |
| 3.8 | `achievedMedals` | 并集 `save_merger.dart:19` | 上传按训练通关派生 `cloud_save.gd:119-123`；**恢复路径不读该字段**（`restore_if_fresh` 无此分支） | 缺失 | P1：成就/称号跨端丢失；Godot 的 `achievements` 数组根本不上传（`meta_state.gd:53`，只在本地 `save_game` `:223`） |
| 3.9 | `deckSlots` | 逐键 `max` `save_merger.dart:20, 56-62` | 恒 `{"slot_1":0}` `cloud_save.gd:136`；真实卡组只在本地 `deck_store.gd:143` | 缺失 | P1：卡组/卡组槽不跨端 |
| 3.10 | `totalMatches` / `winCount` | `max` `save_merger.dart:21-22` | 上传取 `Meta.stats` `cloud_save.gd:138-139`；老档不合并 `stats`，仅 `fresh` 覆盖 `:170-172` | 语义不同 | P1：战绩不合并，只在新装整体覆盖 |
| 3.11 | `stats` | 逐键 `max` `save_merger.dart:23, 56-62` | 同上；平时只本地 | 语义不同 | P1 |
| 3.12 | `lastTrialWeek` | `max` `save_merger.dart:24` | 恒 `0` `cloud_save.gd:142`；本地真值 `meta_state.gd:61` 不参与同步 | 语义不同 | P1：换端后每周试用弹窗重复出现（或永不弹） |
| 3.13 | `lastLogin`/`firstRun`/`starterSeeded` | 本地值（`copyWith` 未覆盖，`save_merger.dart:9-25`） | `lastLogin`=上传时刻 `cloud_save.gd:137`、`firstRun`=false `:140`、`starterSeeded`=true `:143` | 语义不同 | P1：`starterSeeded` 恒 true 会让 Flutter 的「旧版初始档」判定失效（`balance_sync_service.dart:160-167`、`card_pool.dart:53-60`） |
| 3.14 | `collection.cards` | 逐键 `max` `save_merger.dart:32` | 无 `collection` 结构；云端只有 `unlockedCards` 键表 | 缺失 | P0：卡牌数量（副本/分解素材）不上云（见 7.22） |
| 3.15 | `collection.cardCopies` | 逐键 `max` `save_merger.dart:33` | 无 | 缺失 | P0：同上 |
| 3.16 | `collection.favoriteCards` | 并集 `save_merger.dart:34` | 本地 `favorites`（`meta_state.gd:62`）不上传、不恢复 | 缺失 | P2：收藏红心跨端丢失 |
| 3.17 | `unlockedCardbacks` | Flutter 不认识该键（`save_manager.dart:330-338` 无），整包上传会冲掉 | 上传/恢复均并集 `cloud_save.gd:70-84, 196-201` | 语义不同 | P0（双向）：Godot 买卡背 → Flutter 一次自动存档即抹掉；反向 Godot 能读回 |
| 3.18 | `bpPremium` | Flutter 不认识该键（同上） | 上传/恢复均取或 `cloud_save.gd:99-100, 202-204` | 语义不同 | P0（双向）：同上，Flutter 上传会让高级战令「掉档」 |
| 3.19 | 对局历史 | 仅本地，明确不进云端：`save_manager.dart:210-222`（`exportSave` 无 `matchHistory`） | 仅本地 `meta.json`（`save_game` 的 `history` `meta_state.gd:223`） | 一致 | — |
| 3.20 | 本地事件流 | 仅本地、不随云档导入：`save_manager.dart:129, 145-158, 221` | 无事件流；`txns` 只在本地 `meta_state.gd:83, 229` | 语义不同 | P2 |

---

## 4. 恢复时机与恢复字段清单

| # | 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|---|
| 4.1 | 恢复触发时机 | 不只「无本地档」：登录后 `afterLogin` `balance_sync_service.dart:62-67`、5 秒轮询 `:53-56`、回前台 `main.dart:164-166` 都走 `refreshNow` → `_syncFromCloud` | 只有两处：启动 `boot_screen.gd:195`、账号页登录后 `account_screen.gd:189-198`（8s 上限）；无轮询、无回前台 | 缺失 | P0：多端并发/另一端先玩，本端整局看不到更新 |
| 4.2 | 「本地空」的判据 | 按**资产**判空：`localHasAssets = 有卡 \|\| 英雄>1 \|\| 有 collection.cards` `balance_sync_service.dart:137-140`；空 → 整包导入 `:172-176`；双方都有 → 逐字段合并 `:184-185` | 按**文件存在**判空：`fresh = not FileAccess.file_exists(meta.json)`（`cloud_save.gd:157-160`）；老档只做资产对账 | 语义不同 | P0：清缓存但文件仍在、或本地被清零时，Godot 不会像 Flutter 那样整包恢复余额/段位/战绩 |
| 4.3 | 云端无档 | 本地有资产且非默认 → 上传初始档；否则用 `players` 余额初始化 `balance_sync_service.dart:148-155, 215-227` | 无（`pd` 非字典即 return `cloud_save.gd:162-164`）；余额由启动对齐兜底 `boot_screen.gd:201-203` | 语义不同 | P1 |
| 4.4 | 恢复字段（fresh 路径） | `importSave` 整包：`playerData` 19 键 + `collection` 3 键 `save_manager.dart:217-222` | 仅 `gold`/`gems`/`rankScore`/`stats` `cloud_save.gd:166-172` | 缺失 | P0：`level`/`exp`/`rank`/`deckSlots`/`lastTrialWeek`/`firstRun`/`starterSeeded`/`name`/`achievedMedals`/`collection` 全不恢复 |
| 4.5 | 恢复字段（老档路径） | 逐字段合并（见 §3）`save_merger.dart:8-36` | 卡（补 1 张）`cloud_save.gd:173-178`；英雄（覆盖）`:183-194`；卡背 `:196-201`；`bpPremium` `:202-204`；**金币/钻石/段位/战绩/勋章/收藏/卡组一律不动** | 语义不同 | P0：老档换端恢复不到余额与段位（Flutter 会 `max` 合并 + 服务端补差） |
| 4.6 | 卡牌数量 | `Collection.cards` / `cardCopies` 逐键 `max` `save_merger.dart:32-33` | 只认「有没有」：本地计数 ≤0 时补 1 `cloud_save.gd:176-177` | 缺失 | P0：副本数量/分解素材跨端归 1 |
| 4.7 | 归属纠正 | `_fixOwnership()` 导入后改 id/name `balance_sync_service.dart:206-212` | 无（上传时取 `Api.player_id` `cloud_save.gd:125`） | 一致 | — |
| 4.8 | 恢复前不落盘保护 | 无此机制（先拉后写，天然顺序） | `_fresh_install`/`_boot_settled` 防默认档先写盘 `meta_state.gd:18-22, 98-111, 210-215`；`mark_restored()` `:107-111` | 语义不同 | Godot 独有防护，正向差异 |
| 4.9 | 恢复后余额以账本为准 | 只增补差（`gemGain>0` 才加）`balance_sync_service.dart:256-270` | 启动时**无条件覆盖**为 `players` 表值 `meta_state.gd:1363-1367`；但账号页登录后不调用 | 语义不同 | P1：可能把本地刚入账未上报的余额回退 |

**Godot 相对 Flutter 的恢复缺口**：`level`、`exp`、`rank`、`name`、`deckSlots`/卡组、`lastTrialWeek`、
`achievedMedals`、`collection.cards`/`cardCopies`/`favoriteCards`，以及「本地有档但资产为空」场景下
`gold`/`gems`/`rankScore`/`stats` 的全量恢复。

---

## 5. 多端冲突：版本号 / updatedAt

| # | 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|---|
| 5.1 | 云端版本读取 | `fetchRemoteVersion` `balance_service.dart:304-319`（`GET /api/save/version` → `updatedAt` 毫秒；`null` 无档，`-1` 解析失败） | `save_version()` `api_client.gd:415-421` 读 `res["data"]["version"]`；服务端只返回 `updatedAt`（`database.ts:1248-1262`）→ **恒 -1**；且全仓库无调用点 | 缺失 | P0/P1：Godot 完全没有冲突检测 |
| 5.2 | 版本比较 / 是否需要拉取 | `needFullSync = !_bootstrapped \|\| v == null \|\| v < 0 \|\| v > _lastRemoteVersion` `balance_sync_service.dart:83-93` | 无 | 缺失 | P1 |
| 5.3 | 上传后版本对齐 | 用服务端 `updatedAt` 回填 `_lastRemoteVersion`（防本机时钟偏差）`balance_sync_service.dart:125, 127-130`；`balance_service.dart:169-193` | 无（PUT 只取 `ok` `api_client.gd:395-400`） | 缺失 | P1 |
| 5.4 | 服务端并发策略 | 无 If-Match，`upsert` 后写者胜 `database.ts:1230-1234`；两道护栏：默认档跳过 `:1214-1226`、英雄沿用库值 `:1222-1227` | 同（共用） | 语义不同 | P0：双方都靠「先合并再 PUT」，而 Godot 只并 4 个字段，冲突时卡/余额被覆盖 |
| 5.5 | 拉取失败保护 | 下载 `null` 绝不动本地 `balance_sync_service.dart:142-144`；云端解析异常保守返回 `:158` | 下载空字典不修改 `cloud_save.gd:161-164` | 一致 | — |

---

## 6. 退出登录 / 删除账号

| # | 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|---|
| 6.1 | 退出入口 | 头像菜单 `home_screen.dart:565-568` → `auth_provider.dart:81-85` | 账号页 `account_screen.gd:128-133`；设置页 `settings_screen.gd:61-90` | 一致 | — |
| 6.2 | 退出清凭据 | `_clearLocalSession()` 删 token/pid/name/avatar `auth_service.dart:232-239` | 清 `token/player_id/player_name/email` 并写回 `account.json` `api_client.gd:225-230` | 语义不同 | P3：Flutter 漏删 `auth_email`（`:235-238`），账号页残留上次邮箱 |
| 6.3 | 退出清同步会话 | `BalanceSyncService.clearSession()` 取消 debounce+轮询 `balance_sync_service.dart:43-50`，调用 `auth_provider.dart:84` | 无轮询可停；`Cloud.enabled` 保持 true，靠 `Api.has_account()` 短路 `cloud_save.gd:40, 46` | 语义不同 | P2 |
| 6.4 | 退出清本地存档 | **不清**（按账号隔离保留，切号后前缀变化）`save_manager.dart:19-21, 30-54` | **删除** `meta.json` 并把全部字段重置为脚本初值 `api_client.gd:233` → `meta_state.gd:191-206` | 语义不同 | P1：Godot 退出即销毁本地进度（再登回依赖云端，而恢复只覆盖部分字段，见 §4）；Flutter 换回原账号可完整续档 |
| 6.5 | 退出未清项 | 未清 `local_events` `save_manager.dart:129`、`save_ts_*` `:24`、Xsolla 三个 pending key `:160-208`、roguelite `:234-249`（key 不带账号前缀） | 未清 `SaveData`（`user://save.json` 的设置/`progress`/`owned_heroes`，`save_data.gd:19-40`） | 语义不同 | P2：设备级流水/进度残留，跨账号可见 |
| 6.6 | 删除账号（云端） | `POST /api/auth/delete` 带 Bearer `auth_service.dart:204-225` | 同 `api_client.gd:237-245` | 一致 | — |
| 6.7 | 删除账号（本地） | 服务层只清会话 `auth_service.dart:219`；本地存档由 UI 追加 `SaveManager.clearAll()` `home_screen.dart:794-803`；`clearAll` 删 playerData/collection/matchHistory/`save_version` `save_manager.dart:224-231` | `delete_account()` 成功后直接 `logout()` → `Meta.reset_local()` `api_client.gd:241-243`；设置页二次确认 `settings_screen.gd:129-152` | 语义不同 | P2：Flutter 清理依赖调用方，漏调则删号后本地档仍在（下次设备登录会把它当新档上传）；Godot 更彻底 |
| 6.8 | 删除后 `accountId` 复位 | 无复位 API，`SaveManager.accountId` 仍是已删账号 | 无此概念（文件已删） | 语义不同 | P2：Flutter 删号后同 id 重登仍读到旧存档区 |

---

## 7. PlayerData 字段对照（Flutter `toJson` 19 键）

Flutter 定义 `save_manager.dart:330-338`；Godot 上传结构 `cloud_save.gd:109-144`（19 键齐全）。
卡牌数量：Flutter 有 `Collection`（`save_manager.dart:342-356`：`cards` id→数量、`cardCopies`、`favoriteCards`），
Godot **无 Collection**，数量存本地 `Meta.collection`（`meta_state.gd:57`，`card_count()` `:331-336`），
但上传只发 `unlockedCards` 键数组（`cloud_save.gd:116-118, 134`），恢复只补 1（`:176-177`）。

| # | 键 | Flutter 语义 | Godot 语义 | 判定 | 影响 |
|---|---|---|---|---|---|
| 7.1 | `id` | 玩家 id（上传前强制改为当前账号）`balance_sync_service.dart:277-281` | `Api.player_id` `cloud_save.gd:125` | 一致 | — |
| 7.2 | `name` | 昵称（本地优先，登录态覆盖）`save_merger.dart:10` | `Api.player_name` `cloud_save.gd:126`；不恢复云端名 | 一致 | — |
| 7.3 | `level` | 玩家等级 `save_manager.dart:290` | 恒 `1` `cloud_save.gd:127` | 语义不同 | P2 |
| 7.4 | `exp` | 玩家经验 `:291` | `stats.bpXp`（战令经验）`cloud_save.gd:128` | 语义不同 | P1：两端读同一存档会互相误读/清零经验 |
| 7.5 | `gold` | 金币 `:292` | `Meta.gold` `cloud_save.gd:129` | 一致 | — |
| 7.6 | `gems` | 钻石 `:293` | `Meta.gems` `cloud_save.gd:130` | 一致 | — |
| 7.7 | `rankScore` | 段位分 `:294` | `Meta.rating` `cloud_save.gd:131` | 一致 | — |
| 7.8 | `rank` | 段位等级 `:295` | 恒 `1` `cloud_save.gd:132` | 语义不同 | P2 |
| 7.9 | `unlockedHeroes` | 已解锁英雄（并集）`:296` | 本地 `Meta.unlocked_heroes` `cloud_save.gd:113-115, 133` | 一致 | — |
| 7.10 | `unlockedCards` | 已拥有卡 id（并集），数量在 `Collection` | `Meta.collection` 的**键** `cloud_save.gd:116-118, 134` | 语义不同 | P0：数量在云端结构上无处存放（见 7.22） |
| 7.11 | `achievedMedals` | 成就 id `achievement_service.dart:179`（称号/成就页 `achievement_screen.dart:101`） | 训练关通关 id `cloud_save.gd:119-123`（来自 `Meta.training`） | 语义不同 | P1：两套 id 空间混写同一字段；恢复路径又不读它（§3.8） |
| 7.12 | `deckSlots` | 卡组槽（逐键 max）`:299` | 恒 `{"slot_1":0}` `cloud_save.gd:136` | 缺失 | P1 |
| 7.13 | `lastLogin` | 上次登录时间（缺失容错）`:279-281` | 上传时刻的本地时间串 `cloud_save.gd:137`，非登录时间、无时区 | 语义不同 | P2 |
| 7.14 | `totalMatches` | 总场次 `:301` | `stats.totalMatches` `cloud_save.gd:138` | 一致 | — |
| 7.15 | `winCount` | 胜场 `:302` | `stats.winCount` `cloud_save.gd:139` | 一致 | — |
| 7.16 | `firstRun` | 首次开局标记（默认档判定用）`:303` | 恒 `false` `cloud_save.gd:140` | 语义不同 | P1：见 2.6 |
| 7.17 | `stats` | 累加统计（`mergeStats` 原子读改写 `save_manager.dart:76-84`） | `Meta.stats`，键集不同（含 `bpXp`/`cardsCollected`/`chaptersCleared` 等 `meta_state.gd:114-117`） | 语义不同 | P1：键集不一致 → 逐键 `max` 合并出混合脏值 |
| 7.18 | `lastTrialWeek` | 上次试用周序号 `:305` | 恒 `0` `cloud_save.gd:142`（本地真值 `meta_state.gd:61`） | 语义不同 | P1 |
| 7.19 | `starterSeeded` | 是否已发初始卡（旧档判定）`:306` | 恒 `true` `cloud_save.gd:143` | 语义不同 | P1：见 3.13 |
| 7.20 | （额外）`unlockedCardbacks` | 无此键，上传时被抹掉 | 服务端独占，Godot 上传/恢复均并集 `cloud_save.gd:70-84, 196-201` | 语义不同 | P0（双向，见 3.17） |
| 7.21 | （额外）`bpPremium` | 无此键，上传时被抹掉 | 或运算合并 `cloud_save.gd:99-100, 202-204` | 语义不同 | P0（双向，见 3.18） |
| 7.22 | 卡牌数量载体 | `Collection.cards`（id→数量）+ `cardCopies` `save_manager.dart:342-356` | `Meta.collection`（base_id→数量）`meta_state.gd:57, 331-336`；云端口径只发键、恢复只补 1 `cloud_save.gd:116-118, 176-177` | 缺失 | P0：重复卡（分解成尘/钻的来源）跨端归 1，等于丢素材 |

---

## 已修（本轮，已核实）

- 新装不提前落盘，云端存档能真正拉回：`meta_state.gd:18-22, 98-111`。
- 恢复路径补上 `unlockedHeroes`，且以云端为准：`cloud_save.gd:183-194`。
- 服务端 `PUT /api/save` 忽略客户端 `unlockedHeroes`、默认档只跳过不删档：`database.ts:1214-1227`。

## 待修（按优先级）

1. **P0**：上传前对 `unlockedCards`/`achievedMedals`/`gold`/`gems` 做与云端并集/`max` 合并（对齐 `save_merger.dart:8-36`）。
2. **P0**：恢复改为「按资产判空 + 逐字段合并」，不再只看 `meta.json` 是否存在（对齐 `balance_sync_service.dart:137-185`）。
3. **P0**：`register` 带 `migrateToken`，游客升级保留资产（对齐 `auth_service.dart:131-133`）。
4. **P0**：云端表达卡牌数量（`cardCopies` 或对齐 `Collection`），恢复不再只补 1。
5. **P1**：用 `/api/save/version` 的 `updatedAt` 做轮询与上传后对齐；`save_version()` 改读 `updatedAt`。
6. **P1**：补 `achievedMedals`/`collection`/`favorites`/`deckSlots`/`lastTrialWeek` 的恢复。
7. **P1**：退出登录不清本地存档（对齐 `auth_service.dart:228-239`），只清账号态。
8. **P1**：登录后也跑一次 `players` 表余额对齐（`boot_screen.gd:201-203` 只在启动执行）。

## 未覆盖

- 服务端 `/api/auth/delete` 的级联删除范围（本审计只看客户端）。
- 弱网/并发压测（两端同时 PUT 的实测表现）。
