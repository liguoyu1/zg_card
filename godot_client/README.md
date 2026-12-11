# Warring States Card · Godot 客户端

仓库根目录 Flutter 客户端（`lib/` 约 33k 行 Dart）的 **Godot 4.7 重构版**：独立工程目录、一套代码出 Web / iOS / Android 三端。

**重构的验收口径是「功能与素材一比一」**：卡牌 196 张、英雄 21 位、立绘 218 个 webp、11 种语言的文案键、商店/任务/战令/成就/排行/冒险的数值，全部从 Flutter 侧原样迁过来；只允许代码与架构不同。

原 `lib/`、`android/`、`ios/` 不动，本工程与之并存。

---

## 1. 对齐状态

| 模块 | 状态 | 说明 |
|---|---|---|
| 对局核心 | 已对齐 | 出牌 / 攻击 / 嘲讽 / 圣盾 / 毒 / 风怒 / 吸血 / 亡语 / 战吼 / 法术目标 / 武器 / 学派共振 / 连招 / 发现 / 英雄技能 / 疲劳 / 换牌 / 胜负 |
| 牌面立绘 | 已对齐 | `assets/art/` 218 个 webp（minions 112 / spells 66 / weapons 18 / heroes 21）+ `card_frame.png`；自测逐张断言 196/196 卡、21/21 英雄都有贴图 |
| 图鉴 | 已对齐 | 196 张，按学派 + 类型筛选 |
| 商店 | 已对齐 | 卡包 500 金、单卡直购（稀有度基价 100/300/800/2000、身材与关键词加价、×1.5）、宝石价 `ceil(金/50)`、金↔宝石三档兑换、5 张开包与 70/22/7/1 出率 |
| 每日任务 | 已对齐 | 6 条模板池，每日随机 3 条、每天 1 次刷新，进度由对局事件实时上报 |
| 战令 | 已对齐 | 30 级、`200+(lv-1)*50` 经验、胜 10 / 首领 30 XP、14 条免费 + 付费奖励 |
| 成就 | 已对齐 | 35 条，含 `min_matches` 门槛（胜率类 20 局起算）与金币奖励 |
| 排行榜 | 已对齐 | ELO 初始 1000、K=40/32/24、21 个段位阈值、最近 30 局明细；全服「日/周/月 × 胜场/金币」榜单接 `/api/rankings`（见 §7） |
| 冒险 | 已对齐 | 5 章 56 关（10/10/10/12/14），线性解锁、首领标记、金币 + 指定卡奖励，敌方英雄与难度按关卡生效 |
| 卡组编辑 | 已对齐 | 自有卡 + 周试用卡池、30 张校验、费用曲线、一键补满、启用后开局即用；`user://decks.json` |
| 训练模式 | 已对齐 | 10 关前置链 + 勋章；点「开始训练」直接按关卡难度开一局，胜利记通关 |
| 基础卡教学 | 已对齐 | 各学派预设卡去重铺开、学派筛选、关键词与描述详情 |
| 英雄统计 | 本地权威 | 全部 / 今日 / 本周 / 本月，按学派与英雄两级；数据来自本地对局记账 |
| 法律 / 条款 / 隐私 | 已对齐 | 三页共用一套场景，文案与 Flutter 同一批 l10n 键，含网页全文与数据请求入口 |
| 交易记录 | 本地权威 | 本地账本记录购买 / 开包 / 兑换 / 对局 / 任务 / 成就 / 关卡，三档时间窗 |
| 设置 / 战绩 | 已对齐 | 11 种语言、音效音乐开关、难度、清档、法律三页入口 |
| 字体 | 已修 | 内置思源黑体 / 宋体子集（SIL OFL 1.1），不再依赖系统字体 |
| iOS ATT | 已修 | 引擎模板不带，已注入原生 `ATTrackingManager` 请求（见 §6） |

自测：**700 项断言全绿**（对局 69 + 元系统 631），含 120 局 AI 自对轰、同种子确定性、16 张界面的节点/按钮/内容区铺开冒烟、卡组校验与回落、训练前置链、账本与英雄记账、逐卡立绘覆盖、字体字形覆盖。

## 2. 目录

```
godot_client/
├── project.godot            # autoload：Database / Meta / Locale / SaveData / Audio / Router
├── export_presets.cfg       # Web / Android / iOS 三套预设（不含密钥）
├── icon.png                 # 1024² 应用图标
├── assets/
│   ├── data/cards.json      # 196 张牌（tools/export_data.py 从 Dart 源导出）
│   ├── data/heroes.json     # 21 位英雄
│   ├── data/card_images.json# 卡牌 id → 立绘文件名（tools/export_assets.py 生成）
│   ├── art/                 # 218 个 webp 立绘 + card_frame.png
│   ├── ui/                  # 界面贴图（自研 MediaForge 生成）：战场背景 / 描金木框 / 铜牌按钮
│   ├── fonts/               # ui_regular.ttf / ui_title.ttf / ui_thai.ttf / ui_symbols.ttf
│   └── l10n/*.json          # 11 种语言，复用 Flutter 的键
├── scripts/
│   ├── core/                # enums（关键词位掩码）、rng（xorshift32）
│   ├── domain/              # 纯逻辑：牌 / 玩家 / 状态 / 规则 / 效果表 / 引擎 / AI
│   ├── data/card_db.gd      # Database：模板、预组卡组、发现池、立绘懒加载
│   ├── meta/                # MetaDefs（数值表）+ Meta（存档与结算状态机）
│   ├── app/                 # AppConfig / Locale / SaveData / Audio / Router
│   └── ui/                  # 20 个界面 + CardView + UI（色板/九宫格贴图/主题）
├── scenes/                  # 20 个 .tscn，根节点挂脚本，布局全在代码里
├── tests/                   # test_runner（对局）+ meta_runner（元系统）
├── ios_native/ATTHelper.m   # iOS ATT 请求源码（导出后注入 Xcode 工程）
└── tools/                   # 数据/素材导出、字体裁剪、三端构建、iOS 工程补丁
```

## 3. 常用命令

```bash
cd godot_client

# 自测（无头，不开窗口、不抢焦点）
godot --headless --path . tests/test_runner.tscn   # 对局与规则（69）
godot --headless --path . tests/meta_runner.tscn   # 元系统与界面（631）

# 本地试玩（唯一会开窗口的命令）
godot --path .

# 三端打包
./tools/build_web.sh              # → build/web/（含 brotli 预压缩）
./tools/build_android.sh          # → 签名 APK
./tools/build_android.sh --aab    # → 签名 AAB（Play 上架，需 Gradle 模板）
./tools/build_ios.sh              # → build/ios/*.xcodeproj（含 ATT 注入）

# 数据 / 素材 / 字体再生成
python3 tools/export_data.py            # Dart 卡牌 → assets/data/*.json
python3 tools/export_assets.py          # Dart 卡图映射 → assets/art/ + card_images.json
python3 tools/subset_font.py            # 思源字体裁成本项目用到的字形
```

新增卡牌后必须重跑 `export_data.py` 与 `export_assets.py`，否则测试里的立绘与文案覆盖断言会红。

## 4. 架构：为什么这么分层

**`domain/` 里没有 `get_node`，也没有 `await`。** 规则层只认 `BattleState` 和 `PlayerState`，所以能在 `--headless` 下几秒跑完 120 局 AI 对轰。

- **效果表代替 40 多个效果类**：Flutter 每张法术一个 `CardEffect` 子类，这里压成 `{"op": "damage_aoe", "n": 3}`，`effect_engine.gd` 单入口执行。加牌 = 加一行表。
- **关键词位掩码**：`BATTLECRY=1 … DRAW=4096`，判定从字符串 `has()` 变位与。
- **自实现 xorshift32**：`RandomNumberGenerator` 不保证跨版本 / 跨平台稳定，而回放与联机同步要求同种子同结果。
- **卡牌就地可改**：Flutter 用 `copyWith` 造新对象，这里 `clone()` + 就地改，让动画能持有同一张牌引用。
- **`AiController.step()` 单步化**：界面在动作间插停顿与飘字，测试里 `while: step()` 就是完整推演。
- **元系统拆成「表 + 状态机」**：`MetaDefs` 是纯常量数值表（关卡 / 成就 / 战令 / 定价 / ELO），`Meta` 是 autoload 状态机（存档、结算、任务上报、成就检查），界面只读状态、只发动作。改数值不碰界面，改界面不碰数值。

### 迁移时修掉的 Flutter 逻辑偏差

1. **首回合水晶**：原版 `createMatch` 给 1 点、`startTurn` 又 +1 = 开局 2 费；这里初始 0，首回合 1 费。
2. **召唤物休眠**：原版召唤出的随从当回合能攻击；这里 `is_dormant = !CHARGE`。
3. **负增益不结算死亡**：`五德终始`（Y018）给敌方全体 -4/-4 后，原版靠外层兜底；这里在 `buff_all` 内直接 `kill_minion`，否则留 0/0 尸体。
4. **英雄免疫空转**：免疫回合攻击英雄不消费攻击权会让 AI 死循环；已改为消费。

## 5. 数据与本地化

- `cards.json` 字段：`base_id / cost / attack / health / max_health / type / keywords[] / owner / rarity / description…`，`keywords` 为字符串数组，运行时转位掩码。
- 牌面文字不落 `cards.json`：走 `Locale.card_name(base_id)` → `assets/l10n/*.json` 的 `card.<id>.name`，与 Flutter 共用同一套键。
- `Locale.t()` 三级回落：当前语言 → `en` → 代码内中文兜底。
- 字体：`assets/fonts/ui_regular.ttf`（正文，思源黑体子集 585KB）、`ui_title.ttf`（标题，思源宋体子集 837KB），只保留本项目用到的字形，并开启 `allow_system_fallback`。改动文案后重跑 `tools/subset_font.py` 即可补字。
- **字体回退链**：思源子集不含泰文，也不含 `⚙ ⚔ ✦` 这类符号，Web 端没有系统字体可回落，所以正文/标题都挂了 `ui_thai.ttf`（Noto Sans Thai，OFL）+ `ui_symbols.ttf`（Noto Sans Symbols 1/2 合并后的符号子集，12KB）。`meta_runner` 会断言回退链存在且泰文/符号可用。
- **文案完整性门禁**：`meta_runner` 的 `[l10n]` 段会逐语言比对 `en` 的键、并拦截「值等于键名」的占位和空串——这两类问题在界面上就是「同一语言里混进别的语言」和「整屏空白」。
- 界面贴图全部由内网 MediaForge（`/v1/image_generation`）生成，转 webp 后合计 424KB；`UI.panel()` / `UI.primary_button()` 自动用九宫格贴图，贴图缺失时回退纯色卡片。

## 6. 发布

### Android

- `package/unique_name = com.zgcard.warring_states_card`、`version/code=19`、`version/name=1.1.9`，与 Flutter 版一致——同名同钥匙才能覆盖更新。
- 签名复用 `../android/keystore/release.keystore`（alias `zgcard`），密码由 `build_android.sh` 从 `../android/key.properties` 现读注入，导出后还原预设，密钥不进库。
- 广告 ID：预设显式声明 `com.google.android.gms.permission.AD_ID`，脚本导出后用 `aapt2 dump permissions`（AAB 用 `unzip + strings`）做产物级校验，缺权限直接失败。
- AAB 需要 Gradle 模板：`android/build/` 不进版本库，`build_android.sh --aab` 会自动调 `tools/install_android_template.sh` 解压。两个坑记一下：模板要落在 `android/build/`，而版本标记 `.build_version`（内容 `4.7.2.stable`）要落在 **`android/.build_version`**，否则导出报「版本信息不存在」。

### iOS

- `bundle_identifier = com.game.Warringstates`、`app_store_team_id = N7R33K778S`、`min_ios_version = 15.0`（Xcode 27 已不支持 14）。
- **ATT 已实现**：引擎模板里没有 `ATTrackingManager`（`libgodot.a` 0 命中），所以 `ios_native/ATTHelper.m` 用 `+load` 挂 `UIApplicationDidBecomeActiveNotification`，App 激活后 1 秒请求一次授权。`tools/build_ios.sh` 导出后自动调 `tools/patch_ios_project.py`：
  - 把 `ATTHelper.m` 登记进 Xcode 工程的 Sources 阶段
  - 两处 `OTHER_LDFLAGS` 追加 `-framework AppTrackingTransparency`
  - 补 `Info.plist` 的 `NSUserTrackingUsageDescription`
  - 不写 `com.apple.developer.game-center`：本仓库不使用 Apple Game Center（排行榜走自建服务端），AGENTS.md §三 有过归档报「Provisioning profile doesn't include the Game Center capability」的教训；脚本会反向校验并移除该键
- 已验证：`xcodebuild -sdk iphoneos CODE_SIGNING_ALLOWED=NO build` **BUILD SUCCEEDED**；产物 `nm -u` 有 `ATTrackingManager` 未定义符号、`strings` 能搜到 `WSATTHelper`、Info.plist 有 ATT 文案、entitlements 无 Game Center。
- 只导出工程不签名：Godot 在 `export_project_only=true` 时只写 pck，落下的 `.xcodeproj` 是残缺的（没有 `rootObject`），所以脚本改走完整导出路径、忽略最后签名失败，再校验 `rootObject` 存在。
- 上架仍需在 Xcode 里选 Team → Archive，并在 App Store Connect 声明「用于跟踪的数据」。

### Web

- `thread_support=false`，产物可直丢静态托管（Railway / nginx / OSS），不需要 COOP/COEP。
- **因此 `HTTPRequest.use_threads` 在 Web 上必须为 false**：单线程 Web 构建里 Thread 不可用，开着它所有请求直接失败，表现就是「页面上什么数据都没有」。`api_client.gd` 里已按 `OS.has_feature("web")` 区分，并自带超时看门狗，避免一个卡住的请求把队列焊死。
- `build_web.sh` 会在 `index.html` 里加 `Cache-Control: no-store`：本地用 `python3 -m http.server` 调试时浏览器会启发式缓存旧 `index.pck`，改完代码刷新还是旧包。
- `build_web.sh` 会 brotli 预压缩：pck 11MB → 10MB，wasm 38MB → 6.6MB。
- 卡图导入改成有损（`compress/mode=1`，quality 0.85）：改之前 pck 38MB，现在 11MB。
- 必须走 HTTP，`file://` 打不开。

## 7. 与 Flutter 版的功能对齐

**原则：只改代码与架构，功能与图素材一比一。** 服务端不动，所以凡是原本依赖服务端的能力，
都在客户端做「本地等价实现」，入口、页面元素、数值口径与 Flutter 版一致，而不是留空或降级成一句说明。

| 能力 | Flutter 侧来源 | Godot 侧现状 |
| --- | --- | --- |
| 卡组编辑 | `deck_editor_screen.dart`（卡池 + 30 张 + 费用曲线） | `deck_editor_screen.gd`：自有卡 + 周试用卡池、费用曲线、30 张强校验、一键补满、启用；落盘 `user://decks.json` |
| 卡池与试用 | `card_pool.dart`（14 普 + 4 稀 + 2 史诗、每周 8 张试用） | `Decks`：新档自动种 20 张；周序号定种子的 8 张试用，周内稳定 |
| 训练模式 | `training_screen.dart` + `training_manager.dart`（10 关、前置链、勋章） | `training_screen.gd`：同 10 关与前置链、状态徽章、详情奖励；「开始训练」真的开一局，胜利记通关并给勋章（Flutter 是 TODO） |
| 基础卡教学 | `basic_card_screen.dart` | `basic_card_screen.gd`：各学派预设卡去重铺开 + 学派筛选 + 关键词/描述详情 |
| 英雄统计 | `hero_stats_screen.dart`（服务端 `/api/hero-stats`） | `hero_stats_screen.gd`：本地按「英雄 × 天」记账，全部/今日/本周/本月四档，先学派后英雄 |
| 法律 / 条款 / 隐私 | `legal_screen.dart` / `terms_screen.dart` / `privacy_screen.dart` | `legal_screen.gd` 一场景三 mode，同 l10n 文案，附网页全文与数据请求入口 |
| 交易记录 | `transactions_screen.dart`（服务端流水 + 本地事件） | `transactions_screen.gd`：本地账本 `Meta.txns`（购买/开包/兑换/对局/任务/成就/关卡），近 3 天 / 近 1 月 / 全部 |
| 支付与战令付费轨 | Xsolla / IAP | 300 宝石解锁付费轨 + 钻石兑换金币，形成完整可玩闭环（不依赖商店回调） |
| 排行榜 | `BalanceService.fetchRankings` | **接正式后台**：`/api/rankings?metric=wins|gold&period=day|week|month`（服务端本轮新加，按周期聚合胜场 / 入账金币）+ `/api/rank/{odID}` 我的名次；「日/周/月 + 胜场/金币」两个切换与源端一致，未上榜时给「尚未上榜」一行；断网保留本机 ELO 段位块与离线提示 |
| 联机 PK | `OnlineGameService` + `MatchmakingScreen` | `matchmaking_screen.gd`：真实入队/轮询/退队，3 秒真人窗口后静默降级 AI；命中真人则 `battle_screen` 用 `submit-action`/`poll-actions` 中继动作、同种子重放 |
| 账号 | 游客 / 设备 / 邮箱登录 | `Api`：`/api/auth/device` 幂等设备登录（失败回落 `/api/auth/guest`），token 存 `user://account.json` |
| 云存档 | `BalanceService.saveToCloud` | `Cloud`：`PUT /api/save`，载荷是同一份 `{playerData:{...}}`，与 Flutter 端可互读；节流 6 秒，仅新装才拉云端覆盖 |
| 每日打卡 / 公告 | `ActivityService` | `/api/checkin` 真发金币并入本地流水；`/api/announcements` 在主菜单顶部窄带展示、点击看全文 |
| 广告 / 埋点 | AdMob / Adsterra / `/api/analytics/event` | 广告三端已真接（`ad_service.gd`：iOS/Android AdMob、Web Adsterra）；埋点 `analytics.gd` 报 `app_boot`/`home_ready`/`battle_*`/`match_*`/`tutorial_*`/`l10n_miss`，带 clientId+accountId |

网络层只做「能用就用、不能用就离线」：所有接口失败都返回 `{ok:false}`，业务侧按离线走，
不会出现因为后台抖动把玩家挡在门外的情况。协议口径与 `server/routes/api/[...].ts` 逐条对齐。

### 版本更新提醒（发布后主动弹窗）

- 服务端 `GET /api/version` 下发 `{version, minSupported, urls}`；
  `version` 取环境变量 `APP_VERSION`（缺省 `1.1.9`），`minSupported` 取 `APP_MIN_VERSION`。
- **每次发版必须做**：把 Railway 上的 `APP_VERSION` 改成与 `pubspec.yaml`/`export_presets.cfg`
  相同的版本号。忘了改，老版本用户就永远不会收到提醒（客户端只会「远端比本地新」才弹）。
- `APP_MIN_VERSION` 只在协议不兼容、必须强制更新时抬；抬了之后旧版本只给「立即更新」，没有「稍后」。
- 客户端行为：同一版本只提醒一次（存档 `update_prompted_version`）；Web 点「立即更新」直接刷新，
  iOS/Android 跳商店；断网或接口 404 一律静默。
- 商店链接只在服务端维护一处。

## 8. 质量门禁

改动后至少跑：

```bash
godot --headless --path . tests/test_runner.tscn   # 必须 ALL PASS (69)
godot --headless --path . tests/meta_runner.tscn   # 必须 ALL PASS (631，含字体回退与 11 语言文案门禁)
godot --headless --path . tests/net_smoke.tscn     # 必须 NET PASS（打正式后台，可离线跳过）
godot --headless --path . tests/account_smoke.tscn # 必须 ACCOUNT PASS（注册/错密码/登录/删号，跑完不留测试号）
```

`meta_runner` 会把 `user://meta.json` 与 `user://decks.json` 临时挪开再还原，跑测试不会污染真实存档。