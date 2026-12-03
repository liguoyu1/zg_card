# 项目约定（AI / 协作者通用）

本文件是本仓库的长期约定，任何自动化助手在开始工作前都应遵守。

## 一、发布打包：必须先更新版本号（强制）

**触发条件**：只要产出面向用户/商店的安装包（Android AAB、Android APK、iOS IPA），无论改动大小、无论是否是「重新打包」，都算一次发布。

**必须按顺序做到**：

1. 递增 `pubspec.yaml` 的版本：`version: x.y.z+n`
   - `x.y.z` 为语义版本；`n` 为构建号，**必须严格大于上一版**
   - 例：`1.1.4+14` → `1.1.5+15`
   - 不允许在同一版本号下反复打包（Play/App Store 会拒绝重复构建号）
2. 同步更新全部 `assets/l10n/*.json` 的 `home.version` 为 `vx.y.z`
3. 只用 `./scripts/package_release.sh --build` 产出交付物（输出到 `dist/`）
4. 上传前确认脚本自检通过：签名指纹、版本号、广告权限
5. 清理 `dist/` 中旧版本文件，避免误传

`scripts/package_release.sh` 会读取 `release-history.txt`，**已登记过的版本会被拒绝重复打包**。需要覆盖时显式声明 `ALLOW_REPACK=1`（仅用于尚未上传时修正同一个包）。

## 二、签名与商店配置

- Android 签名固定使用 `android/keystore/release.keystore`（alias `zgcard`，SHA1 `DB:8B:CE:51:14:98:B4:A6:53:E5:0D:6F:2E:D8:11:84:8C:E1:B1:CD`）；与 Play 登记不一致会被拒收，脚本会拦住
- `android/key.properties` 里的密码属于本地机密，不要提交到公开位置
- iOS 导出配置 `ios/ExportOptions.plist` 必须保留 `manageAppVersionAndBuildNumber=false`，否则 Xcode 导出时会把 build 号自增，与商店声明不符
- 广告 ID 合规：`AndroidManifest.xml` 显式声明 `com.google.android.gms.permission.AD_ID`；`Info.plist` 保留 `NSUserTrackingUsageDescription` 与 `SKAdNetworkItems`

## 三、发布说明

每次发版准备中英文（必要时日/韩）更新文案，格式带语言标签：

```
<zh-CN>…</zh-CN>
<en-US>…</en-US>
```

Play 单语言上限 500 字符，注意卡牌名与 `assets/l10n/*.json` 中的既有译名保持一致。

## 四、Web 部署

- 部署 = `git push origin main`（Railway 自动构建，约 90–150 秒）
- 验证：`curl -sI https://wscard.games/main.dart.js` 的 `last-modified` 是否更新；l10n 文案可查 `https://wscard.games/assets/assets/l10n/en.json`

## 五、质量门禁

- 改动卡牌/效果后必须跑：`./.flutter-sdk/bin/flutter test`
- 卡牌效果需同时满足：`test/unit/card_effect_coverage_test.dart`（全部卡牌有处理器）与 `test/unit/card_effect_functional_test.dart`（处理器真的改变状态，`NOOP(0)`）
- 注意 `android/`、`ios/`、`test/` 在 `.gitignore` 中，提交这些目录需 `git add -f`
