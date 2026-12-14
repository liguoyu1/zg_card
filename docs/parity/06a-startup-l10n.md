# 06a 启动流程 / 路由页面 / 本地化 / 设置

审计范围：

- 启动：`lib/main.dart`、`lib/presentation/screens/splash_screen.dart`、
  `lib/shared/widgets/splash_screen.dart`、`web/index.html`
  ↔ `godot_client/project.godot`、`godot_client/scripts/app/boot_loader.gd`、
  `godot_client/scripts/ui/boot_screen.gd`
- 路由：`lib/routing/app_router.dart`、`lib/presentation/widgets/responsive_layout.dart`
  ↔ `godot_client/scripts/app/router.gd`、`app_config.gd`、`scripts/ui/main_nav.gd`
- 本地化：`lib/l10n/`、`assets/l10n/*.json`
  ↔ `godot_client/scripts/app/locale_service.gd`、`godot_client/assets/l10n/*.json`
- 设置：`lib/core/audio/`、`lib/presentation/screens/home_screen.dart`
  ↔ `godot_client/scripts/ui/settings_screen.gd`、`scripts/app/save_data.gd`、
  `scripts/app/audio_bus.gd`、`scripts/app/haptics.gd`

判定口径沿用 `README.md`：**一致 / 语义不同 / 缺失**；影响 **P0–P3**。
本次只读审计，未修改任何源码（唯一例外：§3.6 记录的 P0 在审计期间由他人修复，本报告已按修复后代码复核）。

---

## 一、启动流程

### 1.1 Flutter 侧实际启动序列

`main()` 是同步阻塞到 `runApp` 的一条直线，**没有开屏阶段**：

| # | 动作 | Flutter 位置 | 说明 |
|---|---|---|---|
| 1 | `WidgetsFlutterBinding.ensureInitialized()` | `lib/main.dart:59` | — |
| 2 | 先定语言占位（系统语言，同步） | `main.dart:61` | 只为埋点带 locale，不是 UI 语言 |
| 3 | `markAppBooted()` + 消费 `web_load` 待发事件 | `main.dart:63-72` | index.html 在 Dart 起来前先记了白屏时长 |
| 4 | `Analytics.log(appBoot)` / `logReturningVisitor` | `main.dart:73-74` | — |
| 5 | `usePathUrlStrategy()` | `main.dart:78` | 否则 `/collection` 被当根路径 |
| 6 | `await SaveManager.init()` | `main.dart:80` | 本地存档 |
| 7 | `SharedPreferences.getInstance()` + `?ref=` 邀请归因 | `main.dart:83-93` | — |
| 8 | `await LocaleService.I.init(localeCode: prefs['locale_code'] ?? 系统语言)` | `main.dart:95-96` | 见 §3.1 |
| 9 | `runApp(WarringStatesApp)` | `main.dart:101` | 首帧即 `HomeScreen`（`app_router.dart:35` `initialLocation: '/'`） |
| 10 | 15s 后上报翻译缺口 | `main.dart:106-114` | `LocaleService.missingKeys` |
| 11 | 广告 SDK `initialize()`（不 await） | `main.dart:117` | — |
| 12 | 非 Web：`AudioManager.init()` / `PurchaseService.initialize()` / `QuestManager.init()` / `BattlePassService.init()` | `main.dart:124-140` | 全部 try/catch 静默 |
| 13 | `WarringStatesApp.initState`：`DeviceReportService.report()` + `authProvider.loadSession()` | `main.dart:157-159` | 恢复登录态（含 Xsolla 静默登录）**与首帧并行，不阻塞** |
| 14 | `HomeScreen.initState → _init()`：新手引导标记、Xsolla 支付返回、周试炼 | `home_screen.dart:100-154` | 见 §1.2 |

### 1.2 Flutter 开屏组件 `splash_screen.dart` 是**死代码**

`lib/presentation/screens/splash_screen.dart`（380 行）与 `lib/shared/widgets/splash_screen.dart`
（305 行）两份文件都只定义了 `class SplashScreen`，**全仓库无任何实例化点**
（`grep -rn "SplashScreen(" lib/ web/` 只命中两处 `const SplashScreen({super.key})` 构造函数）。
路由表 `app_router.dart:38-107` 也没有 `/splash` 路由，`initialLocation: '/'`。
它设计的行为（若被挂上）如下，仅供对齐参考：

| 行为 | 位置 |
|---|---|
| 800ms 淡入 + 0.8→1.0 `easeOutBack` 缩放 | `splash_screen.dart:33-55` |
| 音频预初始化（非阻塞，异常静默） | `:58`、`:97-104` |
| 资源预加载队列 `AssetPreloadQueue.I.queueAll(const [])` | `:62` —— **传的是空数组**，注释写「全部英雄 + 前一半卡牌」，实际什么都没预加载 |
| 进入条件：`progress >= 0.9` 或 8 秒超时 | `:65-79` |
| 进入方式：`pushReplacement` 淡入 `HomeScreen`，500ms | `:81-95` |
| 进度 UI：百分比 + `已加载 n/总数` + 当前资源名 | `:243-320` |

> 结论：**Flutter 线上没有开屏页、没有启动进度、没有启动期失败兜底**。
> 玩家看到的第一个界面就是 `HomeScreen`（`app_router.dart:42`），
> Web 端额外的「戰 / 战国卡牌 / WARRING STATES」外壳在 `web/index.html:250-259`，
> 由 `flutter-first-frame` 事件 + 600ms 延迟淡出（`web/index.html:264-274`）。

### 1.3 Godot 侧启动序列

`project.godot:11` `run/main_scene="res://scenes/boot.tscn"` → `boot_screen.gd`。
开屏进度不是假动画，由 `BootLoader`（`boot_loader.gd`）的 7 个加权步骤驱动，
权重合计 100（`boot_loader.gd:34-42`）：

| 步骤 | key | 权重 | 实现 | 进度来源 |
|---|---|---|---|---|
| 1 | `splash.stage_theme` | 6 | `UI.theme()` 同步构建 | 瞬时完成 `boot_loader.gd:149-154` |
| 2 | `splash.stage_fonts` | 12 | 4 个 ttf 线程加载 | `ResourceLoader.load_threaded_get_status().progress`（`:158-201`） |
| 3 | `splash.stage_art` | 12 | 6 张 UI webp 线程加载 | 同上 |
| 4 | `splash.stage_cards` | 32 | `Database.load_begin/load_step(1)` 分帧解析 | 已处理/总数（`:203-224`） |
| 5 | `splash.stage_heroes` | 10 | `Database.load_step(2)` | 已处理/总数（`:227-240`） |
| 6 | `splash.stage_menu` | 16 | `main_menu.tscn` 线程加载 | 线程进度 |
| 7 | `splash.stage_warmup` | 12 | 英雄立绘 4 张 + 卡面 10 张同步预热 | 张数（`:242-272`） |

收尾（`boot_screen.gd:119-145`）：

1. 0.16s 图标回弹 + 等 0.42s（`:122-124`）
2. `_connect_backend()`（`:126`）—— **不 await**，与进主页并行
3. 支付回跳判定（`:127-138`）：URL `status=` 优先，存档 `pending_payment` 兜底 → 目标 `shop`
4. `?screen=` 调试入口（`:148-157`）
5. `Router.go("menu")`（`:140-144`），转场淡入淡出（`router.gd:47,56`）

`_connect_backend()`（`boot_screen.gd:188-205`）：`Api.ensure_account()` → 失败则离线放行 →
`Cloud.restore_if_fresh()` → `Meta.mark_boot_settled()` → `Api.balance()` 覆盖 `Meta` 余额
→ `Cloud.activate()`。

### 1.4 逐点对照

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 首屏 | `app_router.dart:35,42` 直接 `HomeScreen` | `project.godot:11` → `boot_screen.gd:18` 开屏 | **语义不同** | P2：Godot 多一次开屏；Flutter 冷启动首帧就要等卡牌库/英雄数据，弱网下是白屏 |
| 开屏进度来源 | 无（`splash_screen.dart` 死代码，且 `queueAll(const [])` 为空） | `boot_loader.gd:34-42` 七步真实进度 | **缺失（Flutter 侧）** | P3：Godot 体验更好，非缺陷 |
| 进度限速 | 无 | `boot_loader.gd:13,131-135` `MAX_STEP_PER_SEC=1.15` | 缺失（Flutter 侧） | P3 |
| 线程加载卡死兜底 | 无 | `boot_loader.gd:63,184-189` 轮询 24 次后强制同步 `load()` | 缺失（Flutter 侧） | P3 |
| 启动期音频初始化 | `splash_screen.dart:58,99` 开屏内 `AudioManager.init()`（死代码）；实际在 `main.dart:124-126` 非 Web 后台跑 | `audio_bus.gd:26-36` Autoload `_ready` 即初始化，Web 也初始化 | **语义不同** | P2：Flutter Web 端 `AudioManager` 从不 init（`main.dart:124` `if (!kIsWeb)`），Web 播放音效静默失败 |
| 启动期登录/会话恢复 | `main.dart:159` `loadSession()`，与首帧并行 | `boot_screen.gd:189` `Api.ensure_account()`，与进主页并行 | 一致 | — |
| 启动期拉云存档 | **无**（`main.dart` 无云存档拉取；靠 `BalanceSyncService` 5s 轮询 `balance_sync_service.dart:36,57`） | `boot_screen.gd:195` `Cloud.restore_if_fresh()` | **语义不同** | P1：Flutter 新设备首次进入可能先看到空/旧数据再被轮询覆盖；Godot 进主页前已还原 |
| 启动期余额对齐 | `main.dart:154-156` 仅在 `resumed` 时 `refreshNow()` | `boot_screen.gd:201-203` `Api.balance()` 强制覆盖本地 | **语义不同** | P1：Godot 更权威；Flutter 冷启动不校准 |
| 版本检查 | **无**（`lib/` 全仓库无 `/api/version` 调用） | `update_check.gd:12,46-61`，由 `main_menu.gd:48` 在**主页**触发 | **缺失（Flutter 侧）** | P2：Flutter 老版本永不提示升级；Godot 挂在主页而非开屏，弱网会延后弹 |
| 强更兜底 | 无 | `update_check.gd:57` `minSupported` → 无「稍后」按钮 | 缺失（Flutter 侧） | P2 |
| 支付回跳 | `home_screen.dart:113-119` 首页 `_init` 消费 Xsolla status → `context.go('/shop/shop')` | `boot_screen.gd:133-144` + `169-186` 开屏内判定 → `Router.go("shop")` | 一致（语义等价） | — |
| 调试直进页面 | 无 | `boot_screen.gd:148-157` `?screen=battle` | 缺失（Flutter 侧） | P3 仅本机验收 |
| Web 外壳交棒 | `web/index.html:264-274` 监听 `flutter-first-frame` + 600ms | `boot_screen.gd:35-36` 主动 `window.mfBootDone()` | **语义不同** | P2：Godot 4.7 只隐藏不删除 DOM，靠主动调用交棒；两条链路互不兼容，改外壳必须同时改两处 |
| 语言初始化时机 | `main.dart:95-96` 在读 prefs **之后**加载界面语言 | `locale_service.gd:38-42` 先定语言再 `_load_all()`（旧版顺序颠倒，已修） | 一致 | 见 §3.6 修复记录 |
| 版本号来源 | `pubspec.yaml:4` `1.1.9+19` | `app_config.gd:5` 硬编码 `"1.1.9"` + `project.godot:10` `config/version="1.1.9"` | **语义不同** | **P1**：`app_config.gd:4` 注释写「版本只留一处：project.godot」，但显示（`boot_screen.gd:88`、`settings_screen.gd:273`）与强更判定（`update_check.gd:54`）读的都是硬编码常量，改 `project.godot` 不生效 |
| 首启新手引导 | `home_screen.dart:103-112` 读 `tutorial_done`（置位 `:299`） | `main_menu.gd:57` `TutorialOverlay.maybe_show()` | 一致 | — |
| 启动埋点 | `main.dart:73` `app_boot` + `main.dart:106` `l10n_miss` | `main_menu.gd:53-56` `home_ready`（含 `boot_ms`、`is_guest`） | 语义不同 | P2：Godot 无 `app_boot`/`l10n_miss` 事件名，后台留存口径按 Flutter 事件名建表会对不上 |

### 1.5 失败兜底对照

| 失败场景 | Flutter | Godot | 判定 | 影响 |
|---|---|---|---|---|
| 卡牌数据库解析失败 | 无此阶段 | `boot_loader.gd:208-212` 记 `_failed`；`boot_screen.gd:108-112` 红字显示错误并 `set_process(false)` | **缺失（Flutter 侧）** | **P1**：Godot 出错后**没有重试按钮、也不进主页**，等于整机卡死；`general.retry` 键存在（`en.json`）但开屏没用 |
| 单个贴图/字体加载失败 | 无（死代码里也没有） | `boot_loader.gd:196-198` 跳过该张，继续 | 缺失（Flutter 侧） | P3 |
| 后台不可达 | `main.dart:135-140` 全部 try/catch 静默，照常进主页 | `boot_screen.gd:190-194` 打印「离线模式」+ `Meta.mark_boot_settled()` 放行 | 一致 | — |
| 存档写入失败 | 无处理（`SaveManager` 内部） | `save_data.gd:56-58` `push_warning` 后返回 | 语义不同 | P3 |
| 场景切换失败 | go_router 无对应 | `router.gd:49-53` `push_error` + 解锁 `_busy` + 反向淡出 | 缺失（Flutter 侧） | P3 |
| 转场协程异常导致全屏点不动 | 无此风险 | `router.gd:17-18,34-38` 3 秒看门狗强制放行 | 缺失（Flutter 侧） | P3 |

---

## 二、页面清单

### 2.1 Flutter 路由 ↔ Godot screen 全表

Flutter 路由表：`app_router.dart:38-107`；Godot 映射表：`router.gd:61-104`；
Godot 场景常量：`app_config.gd:9-28`。

| # | Flutter 路由 | Flutter 页面文件 | Godot screen 键 | Godot 场景 | 判定 |
|---|---|---|---|---|---|
| 1 | `/` | `home_screen.dart` | `menu` | `main_menu.tscn` | 一致 |
| 2 | `/battle/hero-select`（`?mode=pk`） | `hero_select_screen.dart` | `hero_select` | `hero_select.tscn` | **语义不同**（参数丢失，见 2.3） |
| 3 | `/battle/training` | `training_screen.dart` | `training` | `training.tscn` | 一致 |
| 4 | `/battle/game` | `game_screen.dart` | `battle` | `battle.tscn` | 一致 |
| 5 | `/battle/online-match` | `game_screen.dart` 内 `MatchmakingScreen` | `matchmaking` | `matchmaking.tscn` | 一致 |
| 6 | `/battle/online-game` | `game_screen.dart`（`isOnline` 参数集） | `battle`（`payload.online=true`） | `battle.tscn` | **语义不同**（两套参数并成一个 payload） |
| 7 | `/collection` | `card_library_screen.dart` | `collection` | `collection.tscn` | 一致 |
| 8 | `/collection/deck-editor` | `deck_editor_screen.dart` | `deck_editor` | `deck_editor.tscn` | 一致（`deck_edit_screen.dart` 是另一份死文件） |
| 9 | `/progress/achievement` | `achievement_screen.dart` | `achievements` | `achievements.tscn` | 一致 |
| 10 | `/progress/quest` | `quest_screen.dart` | `quests` | `quests.tscn` | 一致 |
| 11 | `/progress/leaderboard` | `leaderboard_screen.dart` | `rank` | `rank.tscn` | 一致（键名不同） |
| 12 | `/progress/hero-stats` | `hero_stats_screen.dart` | `hero_stats` | `hero_stats.tscn` | **缺失入口**（见 2.2） |
| 13 | `/progress/battle-pass` | `battle_pass_screen.dart` | `battle_pass` | `battle_pass.tscn` | 一致 |
| 14 | `/shop/adventure` | `adventure_screen.dart` | `adventure` | `adventure.tscn` | 一致 |
| 15 | `/shop/shop` | `shop_screen.dart` | `shop` | `shop.tscn` | 一致 |
| 16 | `/shop/transactions` | `transactions_screen.dart` | `transactions` | `transactions.tscn` | 一致 |
| 17 | `/legal` | `legal_screen.dart` | `legal`（`mode=legal`） | `legal.tscn` | 一致（Godot 三页合一共用场景） |
| 18 | `/terms` | `terms_screen.dart` | `legal`（`mode=terms`） | `legal.tscn` | 一致 |
| 19 | `/privacy` | `privacy_screen.dart` | `legal`（`mode=privacy`） | `legal.tscn` | 一致 |
| 20 | `/auth/login` | `login_screen.dart` | `account`（`payload.mode=login`） | `account.tscn` | 一致 |
| 21 | `/auth/xsolla` | `xsolla_callback_screen.dart` | 无 scene（`main_menu.gd:65-74` 认 `?token=`） | — | **语义不同**（Godot 无路由，靠首页参数） |
| 22 | —（无路由） | `basic_card_screen.dart` 由 `training_screen.dart:34` `MaterialPageRoute` 直推 | `basic_card` | `basic_card.tscn` | **语义不同**：Flutter 绕过路由（无深链、无 page_view 埋点），Godot 走 `Router.go("basic_card")`（`training_screen.gd:59`） |
| 23 | —（Flutter 无） | — | `settings` | `settings.tscn` | **缺失（Flutter 侧）**：Flutter 没有任何设置页 |

### 2.2 缺失页面 / 缺失入口

| 类型 | 条目 | Flutter | Godot | 判定 | 影响 |
|---|---|---|---|---|---|
| 页面 | 设置页 | 无（语言/静音散落在首页 PopupMenu：`home_screen.dart:479-489,540-555,563`） | `settings.tscn` + `settings_screen.gd` | 缺失（Flutter 侧） | P2：Godot 新增了 4 个 Flutter 不存在的可调项（见 §4） |
| 入口 | 英雄统计 `/progress/hero-stats` | `achievement_screen.dart:80` 按钮进入 | **`router.gd:97` 有映射，但全仓库无 `Router.go("hero_stats")` 调用点** | **缺失入口** | **P1**：Godot 该页实际不可达，等于白做 |
| 入口 | 交易记录 | 首页菜单项 `home_screen.dart:490-500`（未登录弹提示） | 仅商店页账本按钮 `shop_screen.gd:36` | **语义不同** | P2：Godot 首页少一个入口 |
| 入口 | 音效开关 | 首页菜单项 `home_screen.dart:479-489`（`home.sound_on/off`） | 无开关，只有设置页两条滑杆 `settings_screen.gd:192-193` | 语义不同 | P3 |
| 入口 | 皮肤（敬请期待） | 首页菜单项 `home_screen.dart:523-543`（`home.skin_coming_soon`） | 无 | **缺失** | P3 |
| 入口 | 下载 App | 无 | 更多菜单 `main_menu.gd:844`（`home.download_title`） | 缺失（Flutter 侧） | P3 |
| 入口 | 每日签到 | 首页签到条 `home_screen.dart:356-391` | 更多菜单 `main_menu.gd:717` `_checkin_row()` | 一致 | — |
| 入口 | 排行榜 | 首页 4 宫格 `home_screen.dart:261` | 更多菜单 `main_menu.gd:704`（`rank`） | 一致（位置不同） | P3 |
| 入口 | 主 Tab 数 | 4 个：`/`、`/collection`、`/progress/achievement`、`/shop/shop`（`responsive_layout.dart:23`） | 4 个：`menu`/`collection`/`achievements`/`shop`（`main_nav.gd:18-27`） | 一致 | — |
| 入口 | 断点 | 底部栏/侧栏（`responsive_layout.dart:114`） | `MainNav.wants_rail()` ≥840 逻辑像素（`main_nav.gd:52-53`） | 一致 | — |
| 埋点 | 路由级 `page_view` | `app_router.dart:113-130` `_AnalyticsRouteObserver` | 无（仅首页 `home_ready`） | **缺失** | P2：Godot 端「玩家停在哪一页」完全不可见 |

### 2.3 参数不一致

| 行为点 | Flutter | Godot | 判定 | 影响 |
|---|---|---|---|---|
| PK 模式传参 | 路由 query：`/battle/hero-select?mode=pk`（`app_router.dart:43`）→ `HeroSelectScreen(isPkMode: ...)`（`hero_select_screen.dart:30-31`），点英雄**直接** `push('/battle/online-match', extra: hero)`（`:184-185`） | `hero_select.gd` 无 `payload.get("mode")`；点英雄走难度弹窗 → `Router.go("battle")`（`:478`），PK 是底部独立按钮 `_start_pk()`（`:392-395,481-486`） | **语义不同** | P2：首页「PK」入口在 Godot 落到的页面里没有 PK 语义，玩家点英雄会进普通对局 |
| 匹配页入参 | `extra: hero`（对象，`app_router.dart:81-82`） | `{"hero": _selected.id}`（字符串 id，`hero_select.gd:485`） | 语义不同（类型） | P2：Godot 需自己 `Database.hero(id)` 回查 |
| 对战页入参 | 三套独立参数：`GameScreenArgs{playerId, playerHero, difficulty, missionContext, runHp, opponentHero, isPkFlow}`（`app_router.dart:66-75`，离线）/ `{isOnline, isHost, matchId, oppId}`（`:90-98`，联机） | 单一 `Router.payload` 字典，键名 `online`/`pk_flow`/`difficulty`/`match_id` 等（`battle_screen.gd:225-227`） | 语义不同 | P2：键名无契约，两端不能共用同一份跳转数据 |
| 法律页入参 | 三个独立路由 | `payload.mode ∈ {legal, terms, privacy}`，缺省 `legal`（`legal_screen.gd:40-42`） | 一致（等价） | — |
| 法律页返回目标 | `Navigator.pop` 回首页 | 硬编码 `back_to := "settings"`（`legal_screen.gd:44`） | **语义不同** | P3：从首页「更多 → 法律」进去，返回落在设置页而不是首页 |
| 法律页网页版入口 | 仅 `legal` 页有「查看完整隐私政策」按钮（`legal_screen.dart:99-114`） | `mode != "terms"` 时显示（`legal_screen.gd:82-91`），`privacy` 额外多一个「邮件联系」 | 语义不同 | P3 |
| 广告横幅位 | 9 处 `AdBannerSlot`（首页/卡牌库×3/成就×2/冒险/交易/法律） | 6 个屏 `wants_banner = true`（`main_menu.gd:41`、`collection_screen.gd:23`、`achievements_screen.gd:43`、`adventure_screen.gd:28`、`legal_screen.gd:36`、`transactions_screen.gd:35`） | 语义不同 | P3：Godot 每屏只 1 条，卡牌库少 2 条 |

---

## 三、本地化

### 3.1 语言清单 / 默认 / 回退

| 行为点 | Flutter (file:line) | Godot (file:line) | 判定 | 影响 |
|---|---|---|---|---|
| 支持语言 | 11 种：`main.dart:37-40`（集合）+ `main.dart:208-219`（`supportedLocales`）+ `home_screen.dart:61-73`（下拉顺序） | 11 种：`locale_service.gd:11` `SUPPORTED` | 一致（清单相同） | — |
| 语言顺序 | `en, zh, zh_TW, fr, de, ja, ru, es, fil, ms, th`（`home_screen.dart:61-73`） | `en, zh, zh_TW, ja, de, es, fr, ru, th, fil, ms`（`locale_service.gd:11`） | **语义不同** | P3：语言下拉/循环顺序两端不同 |
| 默认语言 | `_localeCode = 'en'`（`locale_service.dart:13`） | `FALLBACK = "en"`（`locale_service.gd:12`）、`code = FALLBACK`（`:27`） | 一致 | — |
| 系统语言检测 | `main.dart:28-51`：`platformDispatcher.locale`，`zh+{TW,HK,MO}→zh_TW`，`tl→fil`，不支持则 `en` | `locale_service.gd:71-84`：`OS.get_locale()`，同规则 | 一致（规则逐条相同） | — |
| 回退语言 | 缺 key → `_enData`（`locale_service.dart:79-84`） | 缺 key → `_lookup(FALLBACK, key)`（`locale_service.gd:104-106`） | 一致 | — |
| 兜底文案 | 人话化 key 末段 + 调用方 fallback（`locale_service.dart:117-125`） | 先 fallback 再 key 末段（`locale_service.gd:112-114`） | 语义不同（优先级相反） | P3：Godot 优先用数据里的中文原名，Flutter 优先调用方 fallback |
| 缺口上报 | `missingKeys` 集合 + 15s 后 `l10n_miss` 事件（`main.dart:106-114`） | `_missing_keys` + `Analytics.track_l10n_miss`（`locale_service.gd:108-111`） | 一致 | — |
| 按需加载 | `init()` 只读 `en` + 当前语言（`locale_service.dart:34-45`） | `_load_all()` 读「当前语言 + en」（`locale_service.gd:59-61`） | 一致（都是按需） | 见 §3.6 |
| 数据型文案包装 | 无（调用点直接 `t('card.${id}.name')`） | `card_name/card_desc/hero_name/...`（`locale_service.gd:132-191`） | 语义不同 | P3 |
| 占位符替换 | 手写 `{k}` 扫描（`locale_service.dart:92-110`） | `str.replace("{k}")`（`locale_service.gd:115-116`） | 一致 | — |

### 3.2 语言切换与持久化

| 行为点 | Flutter | Godot | 判定 | 影响 |
|---|---|---|---|---|
| 切换入口 | 首页菜单 → 语言弹窗（`home_screen.dart:423-470`）；另有 `lang_zh`/`lang_en`/`lang_zh_TW` 三个硬编码 case（`:540-555`） | 设置页 `OptionButton` 下拉（`settings_screen.gd:159-182`）；首页语言按钮只跳设置（`main_menu.gd:171-179,208-214`） | **语义不同** | P3：Godot 不能从首页直接切语言 |
| 生效方式 | `init()` 重新读文件 + `localeVersion.value++` 触发 `GoRouter.refreshListenable`（`main.dart:196`）→ 整树重建 | `set_locale()` → `_ensure_loaded()` + `locale_changed` 信号 → 各屏自己重建（`settings_screen.gd:176-178` 调 `_rebuild()`） | 语义不同 | P3 |
| 持久化键 | `shared_preferences['locale_code']`（`home_screen.dart:78`、`main.dart:95`） | `user://save.json` → `settings.locale`（`save_data.gd:80-83`、`locale_service.gd:89`） | **语义不同** | P2：两端不同存储，同机切换客户端语言不跟随 |
| 是否持久化 | 是 | 是（`SaveData.set_setting` 即 `save_game()`，`save_data.gd:90-93`） | 一致 | — |
| 首启读取 | `prefs.getString('locale_code') ?? 系统语言`（`main.dart:95`） | `SaveData.get_setting("locale", "")`，为空则用系统语言（`locale_service.gd:45-51`） | 一致 | — |
| 语言标签文案 | `English` / `简体中文` / `繁體中文` / …（`home_screen.dart:61-73`） | `English` / `中文（简体）` / `繁體中文` / …（`locale_service.gd:13-25`） | 语义不同 | P3 |

### 3.3 key 数量统计

以 `en.json` 为基准（其余 10 个语言文件键集完全一致，均 1801/1908）：

| 指标 | Flutter `assets/l10n/` | Godot `godot_client/assets/l10n/` |
|---|---|---|
| 文件数 | 11 | 11（同名单） |
| 每语言 key 数 | **1801** | **1908** |
| 仅 Godot 有 | — | **107** |
| 仅 Flutter 有 | **0** | — |
| 同名 key 值不同（en） | — | **61 / 1801 = 3.4%** |
| 空值 | 无 | 1（`game`，扁平键，见下） |

> 与 `README.md` 里「Godot 覆盖 Flutter 全部 1801 个键，无缺失」一致：**Godot 侧 0 缺失**。
> 但反向有 107 个 Godot 新增键，Flutter 完全没有。

各语言「与 en 完全相同（即未翻译）」条数（Godot 侧，共 1908）：

| de | fil | fr | ms | es | ru | zh_TW | th | ja | zh |
|---|---|---|---|---|---|---|---|---|---|
| 260 | 241 | 237 | 221 | 212 | 202 | 121 | 104 | 98 | 26 |

各语言「与 Flutter 同名 key 值不同」条数：

| de | fil | zh_TW | zh | ja |
|---|---|---|---|---|
| 56 | 41 | 39 | 36 | 35 |

### 3.4 Godot 缺失的 key

**0 条**。`set(assets/l10n/en.json) - set(godot_client/assets/l10n/en.json) = ∅`
（11 个语言逐一验证均成立）。

### 3.5 反向：Flutter 缺失的 107 个 key（前 30 条 + 分类）

完整 107 条可用以下脚本复现：

```bash
python3 - <<'PY'
import json
f=json.load(open('assets/l10n/en.json')); g=json.load(open('godot_client/assets/l10n/en.json'))
print(sorted(set(g)-set(f)))
PY
```

前 30 条：

```
auth.guest_hint          bp.col_state             bp.coming_soon           bp.intro
bp.need_premium          bp.reward_pack           bp.state_claimed         bp.state_locked
bp.track_free            bp.track_premium         bp.track_rule            bp.xp_rule
card_back.name_bronze    card_back.name_default   card_back.name_flame     card_back.name_gold
card_back.name_ink       card_back.name_jade      card_back.name_legal     card_back.name_silk
card_library.dust_done   card_library.dust_failed card_library.owned_count_x card_library.select_hint
deck_editor.delete       deck_editor.delete_confirm deck_editor.duplicate  deck_editor.invalid_cards
deck_editor.last_deck    deck_editor.my_decks
```

按前缀归类（107 条）：

| 前缀 | 条数 | 说明 |
|---|---|---|
| `shop.*` | 14 | 卡背购买/装备、支付渠道、结算中、汇率、需要登录等 |
| `txn.*` | 14 | 交易记录页订单字段（`order_id`/`invoice_id`/`status_*`/`fail_reason`…） |
| `bp.*` | 11 | 战令轨道 / 状态 / 经验规则 |
| `deck_editor.*` | 9 | 多卡组功能（Flutter 无多卡组） |
| `quest.q_*` | 9 | 新增任务模板（`q_kill_15`/`q_minion_20`/`q_spell_8`/`q_weapon_3`） |
| `splash.*` | 9 | 开屏 7 个阶段名 + `tagline` + `stage_ready`（Flutter 无开屏，自然没有） |
| `card_back.name_*` | 8 | 卡背名称 |
| `game.*` | 7 | `game`（扁平空键）/`game.log`/`exit_confirm`/`opp_turn`/`turn_no`/`no_cards`/`ad_failed` |
| `home.*` | 7 | `rank`/`rank_next`/`rank_capped`/`recent_matches`/`no_matches`/`switch_hero`/`more` |
| `general.*` | 6 | `settings/audio/sfx/music/feedback_vibrate/motion` 系列（设置页专用） |
| `card_library.*` | 4 | 分解/已拥有数/选择提示 |
| `hero_select.*` | 4 | 卡组选择/换将 |
| 其他 | 5 | `auth.guest_hint`、`leaderboard.empty_hint`、`nav.home`、`rarity.all`、`training.progress` |

### 3.6 已修复：首启非英文玩家看到整屏英文（P0，本轮已修）

> **状态**：审计过程中已修复（commit `688659f`「docs(parity): … + 修语言加载顺序」）。
> 下面保留根因与复核结论，供回归对照。

**修复前**（`locale_service.gd` 旧版 `_ready`）：

```gdscript
func _ready() -> void:
    _load_all()                      # 旧 :34 → 此时 code 还是 "en"，只加载 en.json
    code = detect_system_locale()    # 旧 :35 → 改成 "zh"，但 zh.json 从未加载
    _apply_saved_locale.call_deferred()

func _apply_saved_locale() -> void:  # 旧 :41
    var saved := str(SaveData.get_setting("locale", ""))
    if saved != "" and SUPPORTED.has(saved) and saved != code:
        code = saved                 # 旧 :44 ← 直接赋值，不调 _ensure_loaded
        locale_changed.emit(code)
```

`_ensure_loaded` 当时只有两个调用点：`_load_all()`（此时 `code` 仍是 `"en"`）与
`set_locale()`。因此：

| 修复前场景 | 结果 |
|---|---|
| 新装 + 中文系统（`saved == ""`） | `code="zh"`，`_dicts` 只有 `en` → `t()` 一路回退英文 → **整屏英文** |
| 已存语言 == 系统语言（如都 `zh`） | `SaveData._apply_settings` → `set_locale("zh")`，`target == code` 早退 → **仍不加载 zh.json** → 整屏英文 |
| 已存语言 ≠ 系统语言 | `set_locale` 走 `code = target` + `_ensure_loaded(target)` → 正常 |

**修复后**（当前 `locale_service.gd:33-51`）：先 `code = detect_system_locale()`（`:38`）
再 `_load_all()`（`:39`），并在 `_apply_saved_locale()` 里补 `_ensure_loaded(code)`
（`:50`）。三条路径都保证「当前 code 的词典已加载」：

| 当前场景 | 结论 |
|---|---|
| 新装 + 非英文系统 | `_load_all()` 用检测到的 code 加载 → 正常 |
| 存档语言 == 系统语言 | 词典已在 `_load_all()` 加载过 → 正常 |
| 存档语言 ≠ 系统语言 | `_apply_saved_locale()` 补 `_ensure_loaded` → 正常 |

**复核**：`locale_service.gd:38-42,45-51,59-73` 已无「只加载 en」的路径；
与 Flutter 侧 `LocaleService.init()`（`locale_service.dart:39-45`，无论哪个 code 都先加载该文件）
行为一致。**剩余风险（P3）**：切语言仍依赖各屏自己接 `locale_changed` 重建，
`settings_screen.gd:176-178` 显式 `_rebuild()`，其余屏不重建 → 切完语言要重进页面才更新。

### 3.7 值不一致（61 条 en）与术语分叉

三处**批量、有意**的改写，Godot 侧内部一致，但与 Flutter 语义不同：

| 类别 | Flutter 用法 | Godot 用法 | 条数 | 影响 |
|---|---|---|---|---|
| 货币符号 | `💰`(11 处) / `💎`(7 处) | `◆`(11 处) / `❖`(7 处) | 18 | P3：Godot 全部换掉，Flutter 0 残留 → 换成 Web 字体渲染更稳；但同一玩家跨端截图对不上 |
| 状态符号 | `✅`(3) / `❌`(2) / `🏆`(1) / `🎴`(1) | `✓`(3) / `✕`(2) / `★`(1) / 无 | 7 | P3 |
| 货币名 | `Gems`(20 条含) | `Diamonds`(23 条含，Godot 侧 0 处 `Gems`) | 23 | P2：Godot 通篇 Diamonds，Flutter 混用（Flutter 自身 3 条已写 `Diamonds`）；商店/流水/删除账号文案全部受影响 |

其余措辞差异（示例）：

| key | Flutter | Godot |
|---|---|---|
| `home.title` | `Home` | `Warring States Card` |
| `achievement.ach_collect_30.desc` | `Collect 30 cards` | `Own 30 cards` |
| `achievement.stats_collection` | `Collection` | `Cards owned` |
| `shop.card_shop` | `Card Shop` | `Cards` |
| `shop.hero_shop` | `Hero Shop` | `Heroes` |
| `shop.choose_payment` | `Choose payment method:` | `Choose payment` |
| `shop.payment_opened` | `Payment page opened. Please refresh after completing payment.` | `Payment page opened, diamonds arrive after confirmation` |
| `achievement.completed` | `✅ Completed` | `✓ Completed` |

空的扁平键 `game`（11 个语言文件均存在、值均为空串）→ `t("game")` 两端都会走「缺文案」路径，
Godot 人会话化为 `Game`、Flutter 同样，属一致的既有脏数据（P3）。

---

## 四、设置项

### 4.1 关键结论：Flutter 没有设置页

`app_router.dart:38-107` 无 `/settings` 路由，`lib/presentation/screens/` 无 `settings_screen.dart`。
Flutter 的全部可调项只有两处，都在首页 PopupMenu：

- 语言：`home_screen.dart:423-470`（弹窗）+ `:540-555`（三个硬编码 case）
- 静音：`home_screen.dart:479-489`（`AudioManager.I.toggleMute()`）

### 4.2 逐项对照

| 设置项 | Flutter (file:line) | 默认值 | Godot (file:line) | 默认值 | 判定 | 影响 |
|---|---|---|---|---|---|---|
| 音效音量 | **无 UI**（每个音效在 `audio_config.dart:60-110` 硬编码 0.4–0.9） | 按音效类型 0.4–0.9 | 滑杆 `settings_screen.gd:192,237-259` | `save_data.gd:26` = **0.8** | **缺失（Flutter 侧）** | P2：Flutter 玩家无法调音效 |
| 音乐音量 | **无 UI**（`playBGM` 写死 0.3，`audio_manager.dart:254`；`setBGMVolume` 钳到 0–0.5，`:271-272`） | 0.3（硬编码） | 滑杆 `settings_screen.gd:193` | `save_data.gd:27` = **0.5** | **缺失（Flutter 侧）/ 数值不同** | P2：Godot 默认 BGM 音量 0.5，Flutter 写死 0.3 |
| 静音开关 | 菜单项 `home_screen.dart:479-489` → `audio_manager.dart:13,118-125` | `false`（`audio_manager.dart:13`） | 无独立开关；用 sfx/music 滑杆 0 值表达（`audio_bus.gd:50,76-77`） | — | **语义不同** | **P1：Flutter 的静音只在内存（`_isMuted` 无任何 prefs 读写），重启即恢复有声；Godot 的滑杆值落盘** |
| 震动 | **无**（全仓库无 `HapticFeedback` 调用） | — | 开关 `settings_screen.gd:208-209` → `haptics.gd:11` | `true`（`get_setting` fallback） | **缺失（Flutter 侧）** | P3：Flutter 完全没有震动反馈 |
| 界面动效 | **无** | — | 开关 `settings_screen.gd:210-211` → `router.gd:109`（转场）、`ui_kit.gd:509`、`battle_screen.gd:733`（伤害数字） | `true`（fallback） | **缺失（Flutter 侧）** | P3 |
| 语言 | 首页弹窗 `home_screen.dart:423-470` | 系统语言 | 设置页 `settings_screen.gd:159-182` | 系统语言 | 一致（位置不同） | P3 |
| 画质 | **无** | — | **无**（`project.godot:52-56` 固定 `gl_compatibility` + `msaa_2d=1`） | 固定 | 一致（都没有） | P3 |
| 难度 | 首局不给选、之后弹窗（`hero_select_screen.dart:186-191`） | — | `hero_select.gd:365` 写 `difficulty`，`battle_screen.gd:245` 读 | `save_data.gd:29` = **1** | 语义不同 | P2：Godot 把难度当全局设置持久化，Flutter 每局选一次不落盘 |
| 账号 / 登录 / 注销 / 删除 | 首页菜单 `home_screen.dart:720-745` + 二次确认 `:749-830` | — | 设置页账号面板 `settings_screen.gd:47-91` + 二次确认 `:113-154` | — | 一致 | — |
| 关于（版本 / 统计 / 卡牌数） | 无 | — | 设置页 `settings_screen.gd:264-305` | — | **缺失（Flutter 侧）** | P3 |
| 法律入口 | 首页菜单 `home_screen.dart:563` | — | 设置页三个按钮 `settings_screen.gd:292-300` | — | 语义不同（位置） | P3 |

### 4.3 默认值汇总

| 键 | Godot 默认（`save_data.gd:21-41`） | 是否被代码读取 | 说明 |
|---|---|---|---|
| `locale` | `""` | 是（`locale_service.gd:42`） | 空串 = 用系统语言 |
| `sfx` | `0.8` | 是（`audio_bus.gd:61,76`、`settings_screen.gd:246`） | — |
| `music` | `0.5` | 是（`audio_bus.gd:50,63`、`settings_screen.gd:246`） | — |
| `animations` | `true` | **否**（全仓库无 `get_setting("animations")`，动效实际读 `"motion"`） | **P2 死键**：存档里带着一个永不生效的字段，改名时容易改错 |
| `difficulty` | `1` | 是（`hero_select.gd:365`、`battle_screen.gd:245`） | — |
| `vibrate` | **缺省**（只靠 `get_setting` 的 fallback `true`） | 是（`haptics.gd:11`） | 建议补进 `_default()` 以便「重置设置」可枚举 |
| `motion` | **缺省**（fallback `true`） | 是（`router.gd:109`、`ui_kit.gd:509`、`battle_screen.gd:733`） | 同上 |
| `update_prompted_version` | 缺省 | 是（`update_check.gd:13,58-60`） | 按版本去重提醒 |

### 4.4 落盘位置

| 端 | 介质 | 具体位置 | 代码 |
|---|---|---|---|
| Flutter 语言 | `shared_preferences` | 键 `locale_code`（Android SharedPreferences / iOS NSUserDefaults / Web localStorage） | `home_screen.dart:78`、`main.dart:95` |
| Flutter 静音 | **不落盘** | 内存 `_isMuted` | `audio_manager.dart:13,118-125` |
| Flutter 音量 | **无设置项** | 硬编码 `audio_config.dart:60-110`、`audio_manager.dart:254` | — |
| Godot 全部设置 | `user://save.json` | 顶层 `settings.{locale,sfx,music,difficulty,...}`；Web 端 `user://` 落 IndexedDB | `save_data.gd:10,21-41,54-61,86-93` |
| Godot 支付途中状态 | 同上 | 顶层 `pending_payment.{at,sku,gems,order,invoice}` | `save_data.gd:107-119` |

---

## 五、最严重的 5 条

1. **P0（已修）｜Godot 首启非英文玩家整屏英文。** 旧版 `_ready` 先 `_load_all()`（此时
   `code` 还是 `en`）再把 `code` 改成系统语言，`_apply_saved_locale()` 又只赋值不加载，
   导致 `zh.json` 从未被读入、`t()` 全部回退英文。现已在 `locale_service.gd:38-51`
   改为「先定语言再加载 + 存档切语言补 `_ensure_loaded`」，三条启动路径复核通过
   （详见 §3.6）。**剩余 P3**：非设置页的其他屏切语言后不重建，需重进页面才更新。

2. **P1｜Godot 英雄统计页不可达。** `router.gd:97` 有 `hero_stats` 映射、`hero_stats.tscn`
   也存在，但全仓库没有任何 `Router.go("hero_stats")`；Flutter 侧从
   `achievement_screen.dart:80` 有明确入口。该页在 Godot 里是纯死代码。

3. **P1｜Godot 开屏失败即整机卡死。** `boot_loader.gd:208-212` 记录 `Database.load_error`，
   `boot_screen.gd:108-112` 红字显示错误后 `set_process(false)`：没有重试、没有「进主页」、
   没有离线降级。`en.json` 里 `general.retry` 键存在但开屏未使用。Flutter 侧对应
   `AssetPreloadQueue` 的 8 秒超时（`splash_screen.dart:65`）保证一定进得去（虽然该文件本身是死代码）。

4. **P1｜Flutter 静音不持久化，且完全没有设置页。** `audio_manager.dart:13,118-125`
   的 `_isMuted` 是纯内存字段，无任何 `shared_preferences` 读写，重启即恢复有声；
   Flutter 也**完全没有设置页**（`app_router.dart:38-107` 无 `/settings`），音量在
   `audio_config.dart:60-110` 写死，BGM 在 `audio_manager.dart:254` 写死 0.3。
   Godot 侧 4 个可调项（sfx 0.8 / music 0.5 / vibrate / motion）全部落 `user://save.json`，
   两端默认值也不同（BGM 0.3 vs 0.5）。

5. **P1｜版本号双源，注释与实现相反。** `app_config.gd:4` 注释「版本只留一处：project.godot」，
   但 `:5` `const GAME_VERSION := "1.1.9"` 才是开屏（`boot_screen.gd:88`）、设置关于
   （`settings_screen.gd:273`）、云存档上报（`cloud_save.gd:50`）、强更判定
   （`update_check.gd:54`）实际读的值；`project.godot:10` 的 `config/version` 无人读。
   发版只改 `project.godot` 会出现「显示旧版本 + 永远弹更新」。另外 Flutter 侧
   **完全没有版本检查**（全仓库无 `/api/version` 调用），老客户端永不提示升级。

---

## 六、摘要

1. 启动：Flutter 无开屏（`splash_screen.dart` 两份都是死代码，`queueAll(const [])` 还是空数组），首帧直接 `HomeScreen`；Godot 用 `BootLoader` 七步加权真实进度开屏。
2. 启动兜底：Godot 卡牌库解析失败后红字+停摆，无重试无放行；Flutter 无此阶段但有 8 秒超时（若挂上开屏）。
3. 页面：Flutter 21 条 go_router 路由（另有 `basic_card_screen.dart` 从训练页 `MaterialPageRoute` 直推、`deck_edit_screen.dart` 为死文件）↔ Godot 20 个 screen 键；`settings` 为 Godot 独有，`/auth/xsolla` 在 Godot 退化为首页 `?token=`。
4. 缺失入口：Godot `hero_stats` 只有路由映射、全仓库无调用点 → 页面不可达；Godot 首页还少「交易记录/静音/皮肤」三个 Flutter 菜单项。
5. 参数：Flutter `?mode=pk` 与 `extra: Hero` 在 Godot 全部丢失（无 `payload.mode`、只传 hero 字符串 id）；法律页返回硬编码 `settings`。
6. 本地化 key：Godot 1908 覆盖 Flutter 1801，**Godot 缺失 0 条**；反向 Flutter 缺 107 条（`shop.*` 14、`txn.*` 14、`bp.*` 11、`deck_editor.*` 9、`quest.q_*` 9、`splash.*` 9…）。
7. 本地化值：61 条同名 key 文案不同（`💰→◆` 18、`✅→✓` 7、`Gems→Diamonds` 23、措辞/`home.title` 其余），Godot 侧内部一致。
8. **P0（已修，commit `688659f`）**：Godot `locale_service.gd` 原加载顺序导致「新装 + 非英文系统」「存档语言==系统语言」两种启动整屏英文；现为「先定语言再加载」（`:38-51`），复核通过。
9. 设置：Flutter 无设置页（语言/静音在首页菜单），静音不持久化、音量写死；Godot 有独立设置页且多出 4 个 Flutter 不存在的可调项，全部落 `user://save.json`。
10. 另：`save_data.gd:30` 的 `animations` 是死键（代码读 `motion`）；`app_config.gd:5` 版本号与 `project.godot:10` 双源且显示值读硬编码常量；Flutter 无版本检查。
