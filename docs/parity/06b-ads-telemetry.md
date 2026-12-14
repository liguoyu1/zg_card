# 06b 广告 / 客服工单 / 埋点上报 / 活动公告 / 资源与版本

审计范围：`lib/domain/services/ad_service*.dart`、`lib/data/analytics/`、
`lib/data/{device_report_service,support_service,activity_service,ad_event_service,asset_registry,card_image_service,data_version}.dart`
↔ `godot_client/scripts/{net/ad_service.gd,net/analytics.gd,net/api_client.gd,app/app_config.gd,...}`
＋共用服务端 `server/routes/api/[...].ts`、`server/utils/database.ts`。

判定口径沿用 `README.md`：**一致 / 语义不同 / 缺失**；影响 **P0–P3**。
本次只读审计，未修改任何源码。

---

## 一、广告

### 1.1 架构与平台分工

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 广告服务抽象与平台工厂 | `lib/domain/services/ad_service.dart:22`（抽象）、`ad_service_factory.dart:13-18`（条件导入 web/admob） | `godot_client/scripts/net/ad_service.gd:36-43`（`available()` 按 `OS.has_feature` 分支）、`:47-61`（`show_rewarded` 统一入口） | 一致 | — |
| Web 页内横幅（Adsterra Native Banner，zone 30760823） | `ad_banner_slot_web.dart:1-60`（`HtmlElementView` + MutationObserver 自适应高度）、6 屏 9 处插槽：`home_screen.dart:274`、`card_library_screen.dart:350,511,529`、`achievement_screen.dart:215,361`、`transactions_screen.dart:118`、`legal_screen.dart:90`、`adventure_screen.dart:218`；可见性由 `ad_slot_scope.dart:10` 按 Tab 控制 | `screen_base.gd:9-11,71-84` 保留了 `wants_banner` + `__zgBannerShow(on)` 通道，但 `WEB_BANNER_ENABLED := false`（`:71`）写死禁用；且外壳里 `__zgBannerShow` 是空函数（`export_presets.cfg:31` 内联 HTML shell） | **缺失**（有意关闭） | **P1（收入）**：Flutter Web 唯一常驻广告形态的收益在 Godot 版归零。注释说明是「用户口径：浏览器里放首页广告不合适」→ **是产品决策而非重构回归**；但外壳钩子也是空函数，将来要恢复不是改一个常量就够 |
| Web 激励位实现 | `ad_service_web.dart:60-82`：调 `__adOpenSmartLink`，成功后再等 5s | `ad_service.gd:176-188`：同样 `__adOpenSmartLink` + `WEB_MIN_SECONDS=5.0` | 一致 | — |
| Web 拦截/代理预检 | `ad_service_web.dart:49-57` → `web/index.html:325-346`：诱饵 div（`adsbox ad-banner adsbygoogle`）判 `offsetHeight==0 / display:none` + 容器文案含 proxy/blocked | `ad_service.gd:178-181` 调 `__zgAdUnavailable`，其实现是 `export_presets.cfg:31` 内联 shell：`__zgAdBlocked` **恒为 false**，只有 `body.innerText` 同时含 `effectivecpmnetwork` 和 `blocked` 才判拦截 | **语义不同** | P2：Godot 检测基本失效（要智能链接在本页打开才可能命中；正常 `_blank` 打开时永远返回「可用」）→ 拦截用户的假奖励风险回到 Flutter 已修掉的状态 |
| Web 短链 zone（30760816） | `web/index.html:356-378`（Flutter 自己的 web 壳） | 同一 URL，但写在 `export_presets.cfg:31` 的内联 HTML shell 里（Godot 无独立 web 目录） | 一致（同一 zone/URL，各自维护一份壳） | P3：两份壳要同步改，改一处漏一处会导致两端行为分叉 |
| 原生激励单元 ID | `ad_service_admob.dart:32-36`（and/iOS 各一） | `ad_service.gd:12-13` 注释同值；内置在 `ios_native/AdMobBridge.m` / `android_plugins/AdMobBridge` | 一致 | — |
| 原生插屏单元 ID | `ad_service_admob.dart:25-29` | `ad_service.gd:12` 注释同值 | 一致 | — |
| 原生 SDK 接入方式 | `google_mobile_ads` 插件（`ad_service_admob.dart:15,49`） | iOS 走文件 IPC 轮询（`ad_service.gd:120-158`）、Android 走 `JavaClassWrapper`（`:199-230`） | 语义不同（实现手段） | P3：iOS 侧靠 0.25s 步进轮询 `res.json`，最长等 90s（`ad_service.gd:29-30,144-158`）；AdMob 插件是原生回调，无轮询延迟 |
| 广告期间静音/停 BGM | `ad_service_admob.dart:206-217`（`_onAdStarted/_onAdFinished`） | 无（`ad_service.gd` 全文件无 Audio 调用） | 缺失 | P2：Godot 原生端广告播放时 BGM 继续，AdMob 插屏/激励声音与游戏 BGM 叠加 |
| 桌面端兜底 | `ad_service_factory.dart:13-14` 非 Web 即 AdMob → `AdMobAdUnits.rewarded` 对非 Android/iOS `throw UnsupportedError`（`ad_service_admob.dart:35`），异常从 `showRewardedAd` 冒出 | `ad_service.gd:36-43` `available()` 返回 false，`show_rewarded` 返回 false，不抛 | 语义不同 | P3：Godot 更安全；Flutter 桌面端会抛未捕获异步异常 |

### 1.2 触发点

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 战后「翻倍奖励」激励位 | `game_screen.dart:996`（结算页 `onDoubleReward`）→ `:1003-1012` 调 `showRewardedAd(AdPlacement.goldBonus)` | `battle_screen.gd:2074-2081`（仅 `won && _mission_id=="" && _training_id==""` 显示按钮）→ `:2087-2091` 调 `show_rewarded(PLACEMENT_GOLD_BONUS)` | 一致 | — |
| 广告失败提示 | `game_screen.dart:1014` `game.ad_failed` | `battle_screen.gd:2091` 同键 | 一致 | — |
| 开局插屏 | `game_screen.dart:261-286`：**已主动移除**，注释说明 Web 端 `window.open` 等于劫持标签页；`showInterstitialAd` 全仓库已无调用点（死代码 `ad_service_web.dart:85`、`ad_service_admob.dart:105`） | `ad_service.gd:98-105` `show_interstitial()` 已实现但**全仓库无调用点** | 一致（都形同虚设） | P3：两端都无插屏收入；Godot 的 `show_interstitial` 若被接上，iOS 首次无预载（见下行）会先等 SDK 冷启 |
| 插屏预加载 | `ad_service_admob.dart:47-54,69-89` 构造即 `_preloadInterstitial()` | `ad_service.gd:108-115` `preload_interstitial()` **无调用点**；`main_menu.gd`/`boot_loader.gd` 均未调 | 缺失（启动预载） | P3：即便以后接插屏，Godot iOS 首次展示要等 SDK 冷启 |
| 广告可用性判断驱动 UI | 无（Flutter 不判断，未接 SDK 时直接失败/NoOp） | `ad_service.gd:36-43` 有 `available()`，但 `battle_screen.gd:2074` 不判断就显示按钮 | 语义不同 | P2：桌面/Web 无钩子时玩家看到按钮→点→"Ad not completed"，Flutter 同样如此；Godot 明明有能力区分却没接 |
| 广告会话生命周期 | `game_screen.dart:281`（`gameplayStart`）、`:876`、`:2368`（`gameplayStop`）；`main.dart:117` `initialize()` | `ad_service.gd:90-95` `gameplay_start/stop` 空实现，无调用点 | 一致（两端都是空壳） | P3：频次完全依赖 AdMob SDK 自身节流 |

### 1.3 奖励额度与频次

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 奖励内容 | `game_screen.dart:1020-1031`：再给一份 `_rewardGold` + 同稀有度随机一张随从 | `battle_screen.gd:2093-2113`：同样的 `_last_reward_gold` + 同稀有度随从 | 一致 | — |
| 金币是否入服务端账本 | 本地 `SaveManager.savePlayerData`（`game_screen.dart:1029-1032`）+ 后台 `BalanceSyncService` 补同步 | `battle_screen.gd:2097-2105` 直接 `Api.add_gold(...)`，以服务端返回余额为准 | 语义不同 | P2：Godot 更及时；Flutter 依赖延时同步，断网即本地虚高 |
| 领奖后按钮状态 | 结算页关闭（一次性） | `battle_screen.gd:2088-2089` 立即 `disabled=true` 且文案改「奖励已翻倍」 | 一致 | — |
| 频次限制（冷却 / 每日上限 / 只领一次） | **无**（全仓库无冷却计数；`showRewardedAd` 仅受广告库存约束） | **无**（`ad_service.gd` 无计数，`battle_screen.gd` 无记录表） | 一致（都没做） | P1：结算页本身不可重入（`_result_shown`），但服务端 `Api.add_gold` 只按金额入账、不按对局 id 去重 → 重放该请求即重复发奖；两端同样无幂等键 |
| 广告奖励入服务端流水 | `ad_event_service.dart:22-42` 只报事件，不记奖励 | `battle_screen.gd:2098` `detail="看广告奖励"` | 语义不同 | P2：Flutter 端广告奖励不进流水，对账时「金币从哪来」查不到 |

### 1.4 广告事件上报（ad-event）

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 上报接口 | `ad_event_service.dart:29-38` `POST /api/ad-event` | `ad_service.gd:64-76` 同接口（经 `Api.post`） | 一致 | — |
| placement 取值 | `'ad_gold_bonus'` / `'ad_interstitial'`（`ad_service.dart:15,18`） | `'gold_bonus'` / `'interstitial'`（`ad_service.gd:21-22`） | **语义不同** | **P1**：同一广告位在 `ad_events` 表里两套名字，`/api/ad-stats`（`[...].ts:906-918`）按 placement 分组会把老客户端和新客户端拆成两行，收益对比失效 |
| outcome 取值 | `opened` / `blocked` / `no_hook` / `adblocked`（`ad_service_web.dart:65,69,76,88,92,99`） | `shown` / `unavailable`（`ad_service.gd:60`） | **语义不同** | **P1**：Godot 把「弹窗被拦」「钩子缺失」「用户代理拦截」全压成一个 `unavailable`，正好丢掉 Flutter 埋点设计要区分的三态（见 `ad_event_service.dart:18-21` 注释） |
| 上报时机 | Web 每次 show* 都报；AdMob 原生端**不报**（`ad_service_admob.dart` 无 AdEventService 引用） | 仅 `show_rewarded` 报；`show_interstitial`（`:98-105`）**不报** | 语义不同 | P2 |
| platform 字段 | `web` / `android` / `ios` | `godot_web` / `godot_ios` / `godot_android`（`ad_service.gd:78-85`） | 语义不同（有意为之，可接受） | P3：服务端 `slice(0,16)` 放得下，报表可区分客户端 |
| 设备标识 | `ensureDeviceId()`（`ad_event_service.dart:28`） | `api.device_id`（`ad_service.gd:75`） | 一致 | — |

---

## 二、客服工单

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 提交接口 | `support_service.dart:36-48` `POST /api/support/tickets`，Bearer 鉴权 | `api_client.gd:654-668` 同接口（`post(..., true)`） | 一致 | — |
| 字段：message | 文本域 2000 上限（`support_service.dart:86-88`；服务端 `[...].ts:359` 也校验 2000） | `main_menu.gd:884-891`、`shop_screen.gd:482-486` 两处 `TextEdit` 均**无字符上限**；服务端返回 `{error:'message too long'}` → `_ok()` 为 false → 只弹「提交失败」 | 语义不同 | P2：玩家不知道是字数超限，重试必然再失败 |
| 字段：contact | `support_service.dart:95-101` | `main_menu.gd:892-894`、`shop_screen.gd:487-489` | 一致 | — |
| 字段：category | `shop_screen.dart:108` 传 `'payment'`；`home_screen.dart:503` 不传 | `shop_screen.gd:433` `_support_dialog("payment")` → `:502` 透传；`main_menu.gd:911` 不传 | 一致（分流对齐） | — |
| 字段：platform | `support_service.dart:20-26,46` → `web/ios/android/other` | `api_client.gd:669-678` `_platform_name()` → `web/ios/android/other`（**不带 godot_ 前缀**） | 一致 | — |
| 未登录门槛 | `home_screen.dart:502-511`：未登录提示 `home.login_first_support` | 商店入口有：`shop_screen.gd:475-478` 先查 `Api.has_account()` 再弹 `home.login_first_support`；主页入口没有：`main_menu.gd:906-915` 直接提交，`api_client.gd:656-657` 返回 `reason=login` 后统一弹「提交失败」 | 语义不同（仅主页入口） | P2：主页点客服的游客只看到「失败」，不知道要先登录 |
| 附件上传 | **无**（无 multipart、无图片选择器） | **无** | 一致 | P3：两端都不支持截图附件，服务端 `[...].ts:357-366` 也只收 JSON |
| 查看历史工单 | **无**（`support_service.dart` 只有 `submit`；`GET /api/support/tickets` 在 `[...].ts:369-372` 仅 `isSupportAdmin` 可用） | **无**（`api_client.gd` 无 ticket list 方法） | 一致（都没有） | P2：玩家提交后无法自查进度，客服侧只能人工回邮；两端同样缺，但这是**产品缺口**，不是重构回归 |
| 售后外部跳转 | `support_service.dart:59-65` `openAfterSalesPage()`（iOS→reportaproblem，其他→help.xsolla.com） | `shop_screen.gd:424-429,468-471` `_open_after_sales`（按 `Iap.channel()` 选同一组 URL，`OS.shell_open`） | 一致 | — |
| 入口位置 | 商店页（`shop_screen.dart:108-111`）+ 主页菜单 `support`（`home_screen.dart:503`） | 商店页（`shop_screen.gd:430`）+ 主页菜单（`main_menu.gd:841`） | 一致 | — |

---

## 三、埋点上报

### 3.1 传输通道

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 批量上报 | `analytics.dart:43-58`（`log` 入队）、`:89-108`（`_flush` 批量） | `analytics.gd:32-43`（`track`）、`:64-84`（`_flush`） | 一致 | — |
| 队列上限 120 | `analytics.dart:34,51` | `analytics.gd:14,40-41` | 一致 | — |
| 关键事件立即发 | `analytics.dart:86-87`（app_boot/home_ready/battle_begin） | `analytics.gd:17,42-43` 同一份名单 | 一致 | — |
| Web 发送方式 | `analytics_sink_web.dart:14-63` `sendBeacon`（Blob `application/json`）+ `fetch(keepalive)` 兜底 | `api_client.gd` `HTTPRequest` 普通 POST | 语义不同 | **P1**：Godot Web 端没有 `sendBeacon`/`pagehide` 兜底，玩家关标签页时队列（≤120 条）整批丢失；Flutter 专门为此写了 `analytics_sink_web.dart:66-90` |
| 卸载时 flush | `analytics_sink_web.dart:70-90`（pagehide + visibilitychange）、`analytics_sink_native.dart:59-83`（paused/detached/inactive） | **无**（`analytics.gd` 全文件无 `_notification`/`NOTIFICATION_WM_CLOSE_REQUEST`/`NOTIFICATION_APPLICATION_PAUSED`） | 缺失 | **P1**：同上，且原生端切后台也不 flush |
| 平台字段 | `web`/`android`/`ios`（`analytics.dart:100-102`） | `godot_web`/`godot_ios`/`godot_android`/`godot_desktop`（`analytics.gd:86-97`） | 语义不同（有意） | P3 |
| clientId | `analytics.dart:126-142` 持久化 `analytics_client_id`，`?t=1` 加 `t-` 前缀 | `analytics.gd:75` `api.device_id` | 语义不同 | P3：Godot 复用账号设备号，无「测试流量」区分能力 |
| accountId | `analytics.dart:110-124`，`main.dart:193` 登录后 `setAccountId` | `analytics.gd:80-82` 有则带 `player_id` | 一致 | — |
| locale | `main.dart:61,98` 先系统语言占位再覆盖 | `analytics.gd:77` 直接 `Locale.code` | 一致 | — |
| 参数净化 | `analytics.dart:151-159` 非标量丢弃 | `analytics.gd:100-110` 非标量 `str()` 转换 | 语义不同 | P3：Godot 会把字典转成 `"{...}"` 字符串存进 JSON 字段 |
| Web 启动前事件接力 | `analytics_pending.dart:8`、`main.dart:62-74`（`web_load`/`web_stuck` 经 localStorage 转交） | **无** `web_load`/`web_stuck`：Godot 没有自定义 web 壳，HTML 内联在 `export_presets.cfg:31`（`html/head_include`），里面只有启动动画与广告钩子，无埋点注入 | 缺失 | P2：Godot Web 端无法量化白屏时长与 15s 加载失败率 |

### 3.2 事件清单与覆盖

Flutter `Ev` 全集（`lib/data/analytics/analytics_event.dart:8-51`）＝ 16 个；Godot 实发 12 个。

| 事件名 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| `app_boot` | `main.dart:73` | `analytics.gd:29`（`_ready` 内） | 一致 | — |
| `home_ready` + `boot_ms` | `home_screen.dart:130` | `main_menu.gd:48-49` | 一致 | — |
| `battle_start` | `hero_select_screen.dart:282`、`home_screen.dart:229,239,925` | `hero_select.gd:473`、`adventure_screen.gd:292`、`training_screen.gd:154` | 一致 | — |
| `battle_begin` | `game_screen.dart:273-280`（mode/is_online/hero_id/difficulty） | `battle_screen.gd:128`（`_analytics_ctx()`） | 一致 | — |
| `battle_end` | `game_screen.dart:868-874`（正常结束）、`:1896-1904`（中途退出，`P.result='abandon'`） | `battle_screen.gd:1941` 只在正常结算发；中途退出路径 `:538-567` 只调 `Meta.record_abandon()`，**不发 `battle_end`** | 语义不同 | P2：Godot 侧「多少局被中途放弃」无法从埋点回答，Flutter 可以 |
| `match_start/found/fallback_ai/cancel` | `online_game_screen.dart:110,180,209,249` | `matchmaking_screen.gd:144,195,221,260` | 一致 | — |
| `tutorial_show/done` | `home_screen.dart:108,300` | `tutorial_overlay.gd:24,109` | 一致 | — |
| `l10n_miss` | `main.dart:105-115`：启动后延迟 15s 汇总发**一次**，`keys` 取前 10 | `locale_service.gd:107-112` 在 `t()` 查不到时**立即**调 `analytics.gd:50-58`；同一 key 去重、累计最多 10 条事件 | 语义不同（触发时机与事件条数） | P3：数据都能到，但 Godot 一次启动最多 10 条独立事件、Flutter 1 条聚合；后台按 `count` 聚合时口径不同 |
| `page_view` | `app_router.dart:129`（每个路由一条，`reason=path`） | **缺失**（`router.gd` 无埋点） | 缺失 | P2：无法回答「进来了但停在哪一页」，Godot 的漏斗只能到 battle_start |
| `day_return` | `analytics.dart:64-81`（gapDays≥1 才报，区分 first_return/repeat） | **缺失**（`save_data.gd` 无 visit_count/last_visit 记录） | 缺失 | **P1**：D1/D7 留存无法计算；这是后台最核心的两个指标之一 |
| `web_load` / `web_stuck` | `web/index.html:406-416` + `analytics_pending.dart` | 缺失 | 缺失 | P2 |
| 服务端白名单 | `[...].ts:25-33` 共 15 个（含 `day_return`/`l10n_miss`，**不含** `page_view`） | 同左 | 一致（受同一白名单约束） | P3：`page_view` 从 Flutter 发出也会被 `[...].ts:950` 过滤丢弃——**该事件两端都无效**，属服务端既有缺口 |

### 3.3 关键事件缺口（登录 / 购买 / 对局 / 广告 / 崩溃）

| 事件类别 | Flutter | Godot | 判定 | 影响 |
|---|---|---|---|---|
| 登录 / 注册 / 登出 | **无**（`Ev` 无对应常量；`Analytics.setAccountId` 只换归属，不发事件） | **无** | 一致（共同缺失） | P1：无法测注册转化率；「为什么没人注册」只能靠猜。Godot 不需要补，**两端一起补才有意义** |
| 购买 / IAP / 兑换 | **无**（`xsolla_payment_service.dart` 无 Analytics 调用；`Ev` 无购买类常量） | **无**（`iap.gd` 无 Analytics 调用） | 一致（共同缺失） | P1：付费漏斗完全空白，收入归因只能看服务端流水（`transactions`），看不到「谁点开商店没买」 |
| 对局 | 有（battle_start/begin/end + match_*） | 有 | 一致 | — |
| 广告 | 有（`/api/ad-event`，非 analytics 通道） | 有（同上） | 一致（通道一致，取值不同→见 §1.4） | P1 |
| 崩溃 / 异常 | **无**（无 Crashlytics/Sentry，`FlutterError.onError` 未接埋点） | **无**（`godot_client` 无崩溃上报） | 一致（共同缺失） | P2：线上崩溃只能靠商店后台的粗粒度数据 |

---

## 四、活动 / 公告

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 每日打卡接口 | `activity_service.dart:51-62` `POST /api/checkin`（Bearer） | `api_client.gd:644-649` 同接口；`has_account()` 前置 | 一致 | — |
| 打卡「未登录」处理 | `home_screen.dart:343-362` 打卡条对游客也显示；`:373-374` `token==null` **静默 return**（点了没反应） | `main_menu.gd:765-769` → `api_client.gd:645-646` 返回 `{"success": false}` → `:794` 弹 `home.checkin_failed` | 语义不同 | P3：Godot 至少给失败反馈；Flutter 游客点打卡毫无反应 |
| 打卡成功后金币写账 | `home_screen.dart:377` `BalanceSyncService.refreshNow()`（服务端已入账，客户端只刷新） | `main_menu.gd:773-783` 明确注释「不能再 add_gold」+ `Meta.log_txn` 本地流水 | 一致 | — |
| 连续奖励文案 | `home_screen.dart:389-395`（`checkin_bonus` 用 `goldTotal`） | `main_menu.gd:787-791` 同键 | 一致 | — |
| 打卡入口 | 主页（`home_screen.dart:360-368`） | 主页（`main_menu.gd:750-762`）**+ 商店页**（`shop_screen.gd:38-41,757`） | 语义不同 | P3：Godot 双入口，无功能影响 |
| 公告接口 | `activity_service.dart:66-78` `GET /api/announcements?lang=` | `api_client.gd:680-688` 同接口 + `announcements_loaded` 信号 | 一致 | — |
| **公告语言映射** | `announcement_bar.dart:72-73`：`zh`/`zh_TW`→`zh`，其余一律 `en`（英文兜底） | `main_menu.gd:997` 传 `Locale.code`（`ja`/`de`/`th`…原样） | **语义不同** | **P1**：服务端 `database.ts:1441-1455` 按 `locale` **精确匹配**，库里只有 `zh`/`en` 两套公告 → 日/德/俄/泰等 8 种语言玩家在 Godot 侧**完全看不到公告**，Flutter 侧能看到英文公告 |
| 公告展示位置 | 主页顶栏下方的独立横条（`home_screen.dart:289`，`announcement_bar.dart:99-110`），多条每 4s 轮播（`:83-88`） | 顶栏副行单行文本 + `▸` 展开全文（`main_menu.gd:996-1010,1043-1050`），**只取第 1 条** | 语义不同 | P2：Godot 只显示第一条公告（`_news_items[0]`），第 2 条起玩家永远看不到 |
| 公告刷新时机 | 主页 tab 激活时重拉（`announcement_bar.dart:59-64`） | `_load_news()` 调用点固定（`main_menu` 构建时一次，无激活重入） | 语义不同 | P3 |
| 公告字形清洗 | **无**（服务端标题带 emoji 直接渲染；Web 端回退字体来自 CanvasKit 的 gstatic Noto 下载，国内常拉不到 → 豆腐块） | `main_menu.gd:1002-1007,1045-1047` 走 `text_sanitizer.gd:25-55` 按随包字体 `has_char()` 逐字剔除 | 语义不同（Godot 更好） | P2：Flutter Web 公告标题可能出现方框，Godot 已解决 |
| 后台发布公告 | `POST /api/admin/announcements`（`[...].ts:761-767`，`x-admin-key`） | 同一服务端 | 一致 | — |
| 「活动」类功能（限时/节日活动） | 无（`activity_service.dart` 只有 checkin + announcements） | 无 | 一致（共同缺失） | P3：所谓「活动」目前就是打卡 + 公告 |

---

## 五、资源与版本

### 5.1 data_version 机制

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 全局数据版本信号 | `lib/data/data_version.dart:6-10`（`ValueNotifier<int>` + `bumpDataVersion()`） | 无同名机制；等价物是 `meta_state.gd:9-14` 的细粒度信号（`changed`/`currency_changed`/`quests_changed`/`battle_pass_changed`/`achievement_unlocked`） | 语义不同 | P3 |
| 谁递增 | `save_manager.dart:61,91,110,230`（存玩家数据/收藏/英雄等 4 处） | `Meta` 每次改数值即 emit（如 `battle_screen.gd:2101` `currency_changed.emit`） | 语义不同 | — |
| 谁监听 | `achievement_screen.dart:34`、`card_library_screen.dart:41,54`（addListener/removeListener） | `main_menu.gd:327`、`screen_base.gd:36`、`shop_screen.gd:64`（共 3 处 `currency_changed.connect`） | 语义不同 | **P2**：Flutter 是「全量脏标记，任何页面重读」，Godot 只有货币信号被订阅；收藏/任务/卡组改动（`Meta.grant_card`、`Decks`）不会通知已打开的页面 → 卡牌库/成就页在 Godot 侧可能显示旧数据，直到手动刷新 |
| 跨 tab 同步 | `data_version.dart` 注释即为此目的 | 靠 `Meta.changed` 广播，但无全局「数据版本号」 | 语义不同 | P2：同上 |

### 5.2 资源清单与图片加载

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 资源映射来源 | 硬编码静态 Map：`card_image_service.dart:38-300+`、`asset_registry.dart:6-150` | 运行时读 JSON：`card_db.gd:160-176`（`IMAGES_PATH`，由 `tools/export_assets.py` 从 Flutter 表生成） | 语义不同 | P3：Godot 少一处手改风险，但多一个「JSON 未随包」的失败面 |
| 资源根路径 | `assets/${AssetStyle.current.dirName}/`（支持 `chibi_cute`/`fantasy_rpg` 三套皮肤，`card_image_service.dart:11-16`） | `ART_ROOT := "res://assets/art/"`（`card_db.gd:10`），单一目录 | 语义不同 | P2：Godot 无皮肤切换能力（`assets/art` 之外的 `chibi_cute`/`fantasy_rpg` 未移植） |
| 缺失资源兜底 | `asset_registry.dart:30,124,148` 回退到默认图（`icons_icon_bingjia.png` 等）；`card_image_service.dart:16-17` 返回**空串** → `QueuedAssetImage` 的 `Image.asset('')` 走 `errorBuilder` 灰块（`queued_asset_image.dart:180-183`） | `card_db.gd:191-197`：`rel==""`→`null`、`ResourceLoader.exists()` 失败→缓存 `null`；`card_view.gd:287-288` 拿 null 画斜线占位 | 一致（都有兜底） | — |
| 资源清单校验 | **无**（无 manifest、无 hash 校验、无版本比对） | **无**（同上；`boot_loader.gd` 只按路径列表线程加载，缺文件即跳过） | 一致（共同缺失） | P2：Web 版 CDN 半更新/资源 404 时，两端都只能表现为「图不显示」，没有可诊断信号 |
| 图片缓存 | `queued_asset_image.dart:5-60`：全局队列，最多 3 并发、队列上限 400、`_done` 集合 + 监听器；另有 Flutter `ImageCache` | `card_db.gd:20,186-200`：`_tex_cache` 字典（相对路径→Texture2D），**无上限、无淘汰** | 语义不同 | P2：Godot 长期游玩会把所有卡面纹理常驻内存（Web 端 WASM 堆易涨）；Flutter 有 3 并发节流+LRU |
| 启动预加载 | `hero_select_screen.dart:55` `AssetPreloadQueue.I.queueAll(getAllHeroPaths())` | `boot_loader.gd:19-33,35-51`（字体/UI 图/卡牌/英雄分权重，真实进度） | 语义不同（Godot 更完整） | P3 |

### 5.3 Web 字体缺字形兜底

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 字体声明 | `app_theme.dart:112` `static const String fontFamily = 'NotoSansSC'`——**但全仓库无任何地方使用**（`ThemeData` 未设 `fontFamily`，`pubspec.yaml` 无 `fonts:` 段） | 随包 4 个子集字体（`godot_client/assets/fonts/ui_regular.ttf` 等，`boot_loader.gd:19-24`），`project.godot:46-47` 开 MSDF | 语义不同 | **P1**：Flutter 的字体常量是死代码，Web 端实际靠 Flutter Web 自带回退（CanvasKit 从 gstatic 拉 Noto）+ 浏览器字体；国内网络拉不到时 emoji/生僻字会画方框 |
| 缺字形兜底 | **无**（无逐字 `hasGlyph` 检查、无清洗；Flutter Web 缺字形画 □） | `text_sanitizer.gd:25-55` 逐字符 `Font.has_char()`，剔掉不支持字符 + 变体选择符/ZWJ/肤色修饰；整条 emoji 时返回空串避免「公告 \|」 | 语义不同（Godot 更好） | P2 |
| 兜底覆盖范围 | — | 仅 3 处调用：`main_menu.gd:523`（风味文案）、`:1002,1004,1045,1047`（公告） | 语义不同 | P2：卡名/战力数字/任务文案仍不经过清洗，Godot 的机制没铺开 |
| 泰文 | 无专门处理 | `ui_thai.ttf` 已随包（`boot_loader.gd:23`）**且**已进 UI 字体回退链（`ui_kit.gd:164-173`，并把 `allow_system_fallback=true`）；但 `text_sanitizer.gd:15-16` 的 `_load_fonts()` 只载 regular/title/symbols，**不含** `ui_thai.ttf` → 泰文会被判为「缺字形」而删除 | **语义不同（缺陷）** | **P1**：UI 本来画得出泰文，是清洗器把它删空 → 泰语玩家公告条为空（`main_menu.gd:1002-1010` 判空后整条隐藏）。同一函数还漏了系统回退字体，生僻字同理 |

### 5.4 版本

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 版本检查接口 | `GET /api/version`（`[...].ts:177`） | `api_client.gd:691-697` `version_info()` | 一致 | — |
| 版本比较与提示 | Flutter 侧未做强制升级弹窗（仅商店/关于页显示版本） | `update_check.gd:7-50`：`is_newer`/`is_below` + 同一版本只提示一次 + `minSupported` 强制 | 语义不同（Godot 新增） | P3：Godot 多了 `minSupported` 强制门；Flutter 只能靠商店自动更新，服务端协议一旦不兼容老版本没有任何拦截手段 |
| 存档版本 | `save_manager.dart:23` `save_version` + 服务端 `GET /api/save/version`（`[...].ts:305`） | `cloud_save.gd:103-160` `upload_now/restore_if_fresh` + `api_client.gd:415-421` `save_version()` | 一致 | — |
| 设备信息上报 | `device_report_service.dart:27-55` `POST /api/device-report`（启动 `main.dart:157`、登录 `login_screen.dart:73`、支付回跳 `xsolla_callback_screen.dart:64`） | **无**（`godot_client` 无 device-report 调用） | **两端都无效**：服务端**没有 `/api/device-report` 路由**（`server/routes/api/[...].ts` 全文无此路径）→ Flutter 三次调用全是 404（`catch` 静默吞掉） | P3：两端都没有设备画像数据；Flutter 白花 3 个请求，Godot 干脆不写。清理或补服务端，二选一 |
| 应用配置 | `lib/core/api_config.dart`（baseUrl） | `godot_client/scripts/app/app_config.gd`（94 行，baseUrl + 端点） | 一致 | — |

---

## 六、摘要（10 行内）

1. 广告：Flutter Web 仍有**页内横幅**（6 屏 9 处）+ 战后激励位；Godot 横幅被 `WEB_BANNER_ENABLED=false` 关死，插屏两端都是死代码——**只剩激励位一条收入线**。
2. 广告事件口径**分裂**：placement（`ad_gold_bonus` vs `gold_bonus`）与 outcome（4 态 vs 2 态）都不同，`/api/ad-stats` 报表被撕成两半。
3. Godot 原生端广告不静音、不预载插屏、不判断 `available()` 就显示按钮。
4. 客服工单：接口、字段、category 分流、售后外部跳转都对齐；**两端都没有历史工单与附件**；Godot 主页入口漏了「请先登录」引导。
5. 埋点：Godot 覆盖 12/16 个事件，缺 `day_return`、`page_view`、`web_load`、`web_stuck`；`l10n_miss` 两端都有（Godot 逐条发，Flutter 聚合一条）。
6. Godot Web 端**无 `sendBeacon`/`pagehide` 兜底**，关标签页整批队列（≤120 条）丢失。
7. 登录/购买/崩溃三类事件**两端都没有**——不是重构回归，是产品级埋点缺口。
8. 活动公告：打卡一致；**Godot 传完整 locale 导致 8 种语言看不到公告**（服务端按 locale 精确匹配，库里只有 zh/en）。
9. 资源与版本：`data_version` 被换成细粒度信号，收藏/任务变更不再通知已开页面；Godot 纹理缓存无上限。
10. 字体：Flutter 的 `fontFamily='NotoSansSC'` 是死代码且无缺字形兜底；Godot 有 `TextSanitizer` 但漏了 `ui_thai.ttf`，反把泰文删空。

## 七、最严重 5 条

| # | 问题 | 证据 | 影响 | 修法 |
|---|---|---|---|---|
| 1 | **Godot 多语言玩家看不到公告** | `main_menu.gd:997` 传 `Locale.code`（ja/de/…）→ `database.ts:1441-1455` 按 `locale` 精确查 → 空；Flutter `announcement_bar.dart:72-73` 明确 `zh/zh_TW→zh，其余→en` | P1：非中英玩家运营公告 100% 触达失败 | 照抄 Flutter 映射：`zh/zh_TW→zh`，其余→`en` |
| 2 | **广告事件口径分裂，收益报表不可用** | placement `ad_service.dart:15` vs `ad_service.gd:21`；outcome `ad_service_web.dart:65-99`（opened/blocked/no_hook/adblocked）vs `ad_service.gd:60`（shown/unavailable）；分组 SQL `[...].ts:906-918` | P1：无法判断「广告没展示」的真实原因（拦截/无钩子/VPN），正是 `ad_event_service.dart:8-11` 注释要解决的问题 | Godot 改用与 Flutter 完全相同的 placement/outcome 常量；服务端 `ad-stats` 做一次历史值归一 |
| 3 | **`day_return` 缺失 → D1/D7 留存算不出来** | Flutter `analytics.dart:64-81`；Godot 无任何实现，`save_data.gd` 未记 `visit_count/last_visit` | P1：重构版上线后留存指标断档，无法与老版对比 | 在 `save_data.gd` 记 last_visit/visit_count，启动时按 gapDays 发 `day_return`（白名单 `[...].ts:25-33` 已含该事件，无需改服务端） |
| 4 | **Godot Web 埋点关页即丢** | `analytics.gd:64-84` 用 `HTTPRequest` POST；无 `pagehide`/`visibilitychange`/`NOTIFICATION_WM_CLOSE_REQUEST`；对比 `analytics_sink_web.dart:70-90` + `analytics.dart:145-149` | P1：Web 端最关键的首局漏斗后半段（battle_end 等非关键事件）大量丢失 | Web 下用 `JavaScriptBridge.eval` 调 `navigator.sendBeacon`，并在 `_notification` 里对 `WM_CLOSE_REQUEST`/`APPLICATION_PAUSED` 调 `flush()` |
| 5 | **`TextSanitizer` 漏泰文字体，反把泰文清空** | `text_sanitizer.gd:15-16` 只载 `ui_regular/ui_title/ui_symbols`，`ui_thai.ttf`（`boot_loader.gd:23` 已随包）不在列表；`main_menu.gd:1002-1007` 判定为空后公告条整条隐藏 | P1：泰语（`assets/l10n/th.json` 是完整支持语言）玩家公告区永久空白 | `_load_fonts()` 加入 `res://assets/fonts/ui_thai.ttf`；并补一条断言：任一支持语言的常见字符必须被 `clean()` 保留 |
