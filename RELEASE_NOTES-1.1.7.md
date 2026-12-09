# 战国卡牌 v1.1.7 — 版本说明

构建号：17（versionCode 17）
构建时间：2026-12-09
产物：
- `dist/warring_states_card-1.1.7+17.aab`（Play 上传用）
- `dist/warring_states_card-1.1.7+17.apk`（侧载 / 测试用）

---

## Play Console 发布说明

### 中文（zh-CN，上限 500 字符）

<zh-CN>本次更新修复了一批影响对局公平与账号数据的问题。

【卡牌修复】
· 破釜沉舟：此前只让随从在下回合死亡，卡面承诺的「+2/+2」完全没有生效，成了一张纯亏卡。现已正确生效。
· 冒险模式选英雄：补上英雄立绘，不再只有名字。
· 冒险模式章节页：修复关卡进度数字重复显示的问题。

【对局体验】
· 全部对局新增退出按钮。对战中主动退出会进入冷却，连续退出冷却时间累加（5秒起，最长60秒，24小时未中途退出则清零）。
· 移除开局强制跳转广告。此前每次进入对战都会打开广告页面。

【账号与数据】
· 每日签到金币显示修复：此前失败时会显示「+0金币」，实际未发放。
· 同一账号在不同设备登录不再被统计成多个用户。

感谢反馈问题的每一位玩家。</zh-CN>

### 英文（en-US，上限 500 字符）

<en-US>Fixes for match fairness and account data.

· Burn the Boats: the +2/+2 buff never applied. Now works as written.
· Adventure hero selection shows portraits, not just names.
· Fixed duplicated numbers on chapter progress.
· Every match has an exit button. Quitting a PK match early starts a stacking cooldown (5-60s, cleared after 24h).
· Removed the forced ad redirect on match start.
· Fixed check-in showing "+0 gold" when the reward failed.
· One account across devices counts as one user.</en-US>

---

## 审核备注（App Store Connect / Play 审核员可见）

本次为功能与缺陷修复版本，无新增权限申请，无新增广告位。

- 广告：仅保留横幅与激励视频，均为用户主动触发或页面内嵌，不存在自动跳转。
- 广告 ID 权限 `com.google.android.gms.permission.AD_ID` 已在清单中声明，Play Console「广告 ID」声明为「是」，用途勾选「广告或营销」。
- 对局退出冷却为纯本地计时（`SharedPreferences`），不涉及账号封禁，玩家可随时重新匹配，仅受短暂等待时间限制。

---

## 技术变更明细

### 卡牌 / 玩法
| 文件 | 改动 |
|---|---|
| `lib/domain/services/spell_effects.dart` | `PendingDeathEffect` 补上 +2/+2（含 `maxHealth` 同步），修复破釜沉舟 |
| `lib/presentation/screens/adventure_screen.dart` | 英雄选择改用真实立绘；修复进度数字重复打印；删除硬编码假数据「分段数」 |
| `lib/domain/services/abandon_penalty.dart` | 中途退出冷却：5s 起，每次递增，上限 60s，24h 无退出则清零 |
| `lib/presentation/screens/game_screen.dart` | 退出按钮图标改为门形；PK 中途退出弹确认并按规则计冷却；移除开局广告跳转 |

### 数据与统计
| 文件 | 改动 |
|---|---|
| `lib/data/analytics/analytics_sink_native.dart` | **新增**：Android/iOS 埋点上报（此前为空实现，原生端数据全部丢失） |
| `lib/data/analytics/analytics.dart` | 条件导入改为原生 sink；设备 id 不再因测试标记而失去持久化 |
| `server/utils/database.ts` | 签到用原子自增替代乐观锁，修复「+0金币」静默失败；并发连点按已签处理 |

### 基础设施
| 文件 | 改动 |
|---|---|
| `pubspec.yaml` | `http` 从传递依赖提升为显式依赖 |
| `nginx.conf` | l10n 资源单独设 `no-cache`，避免文案更新后客户端读旧缓存 |

---

## 已知限制

1. **iOS 包未产出**：本机缺 Apple ID 登录状态与 Game Center capability，归档失败。iOS 需在 Xcode 登录开发者账号、并在 App ID `com.game.Warringstates` 开启 Game Center 后重新打包。
2. **原生端最后一批事件可能丢失**：切后台时通过生命周期回调发送，若进程被系统直接杀掉，最后几秒的事件会丢。关键事件（启动、进房、开局）为立即发送，不受影响。
3. **10 种语言的部分文案仍缺翻译**：`auth.*`、`hero_stats.*`、`home.checkin*` 等约 74 个 key 在非中英文文件中缺失，会回退显示英文，不影响功能。

---

## 校验记录

```
版本号     1.1.7+17（versionCode 17, versionName 1.1.7）
签名 SHA1  db8bce511498b4a653e50d6f2ed811848ce1b1cd  ✓ 与 Play 登记一致
AD_ID 权限 APK ✓ / AAB ✓
包内素材   220 个 .webp（旧 1.1.6+16 包为 0，已删除）
测试       248 passed, ~5 skipped
静态检查   flutter analyze lib → 0 errors
埋点验证   libapp.so 含 /api/analytics/event 完整地址 ✓
```

---

## 提审前检查清单

- [x] `pubspec.yaml` 版本递增到 1.1.7+17
- [x] 11 个 `assets/l10n/*.json` 的 `home.version` 同步为 v1.1.7
- [x] `release-history.txt` 已登记 1.1.7+17
- [x] APK/AAB 均含 `com.google.android.gms.permission.AD_ID`
- [x] 签名指纹与 Play 登记一致
- [x] 包内素材完整（220 webp）
- [x] 旧版本残留包已清理（`dist/` 仅保留 1.1.4 ipa 与本版）
- [ ] **待办**：iOS 包需登录 Apple ID 后单独构建
