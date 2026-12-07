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
- 广告 ID 合规：`Info.plist` 保留 `NSUserTrackingUsageDescription` 与 `SKAdNetworkItems`

### Android 包必须包含广告 ID 权限（强制，不可省）

**任何 Android 发布包（AAB / APK）都必须包含 `com.google.android.gms.permission.AD_ID` 权限**，且 `AndroidManifest.xml` 中保留显式声明：

```xml
<uses-permission android:name="com.google.android.gms.permission.AD_ID"/>
```

原因（Play 会直接拒收或让广告收入归零）：

- Play Console 的「广告 ID」声明为“使用广告 ID”时，若清单缺少该权限，Play 报「版本屏蔽错误」，且运行时广告标识符（GAID）会被置为一串 0，广告投放与归因全部失效
- 实测：GMS/AdMob 依赖通常会自动合并该权限，但这条链路会随依赖版本、模块化 AAB、`tools:node` 规则变化而失效，一旦丢失 Play 直接屏蔽版本，所以**源码里必须显式声明**，同时**产物级校验兜底**（校验的是包内清单，而不是源码）

验证方式（脚本已内置，缺权限直接失败）：

```bash
# APK
aapt2 dump permissions dist/*.apk | grep gms.permission.AD_ID
# AAB（二进制清单里可 grep 到字符串）
unzip -p dist/*.aab base/manifest/AndroidManifest.xml | strings | grep gms.permission.AD_ID
```

同时保持 Play Console 那页表单为：**使用广告 ID = 是**、用途勾 **「广告或营销」**、底部「关闭发布错误」**不勾**。

## 三、iOS 提审必备配置（强制）

- Game Center entitlement 必须存在：`ios/Runner/Runner.entitlements` 中保留
  `<key>com.apple.developer.game-center</key><true/>`，且 Xcode Runner target 的
  `CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements`（三个配置都要有）。
  缺它会在 App Store Connect 报「You must add the com.apple.developer.game-center key」，
  无法提交审核。
- 该 entitlement 要求 **App ID `com.game.Warringstates` 已在开发者后台开启 Game Center 能力**，
  且本机 Xcode 已登录 Apple ID（自动签名会据此重新生成 profile）。否则归档报
  「Provisioning profile doesn't include the Game Center capability」。
- 本项目**不使用 Apple Pay**，entitlements 里不要再放 `com.apple.developer.in-app-payments`。
- 含 `NSUserTrackingUsageDescription` 时，App Store Connect 的「App 隐私」必须声明
  「用于跟踪的数据」（广告标识符），否则同样无法提审——这一步只能在网页控制台完成。
- **ATT 不只是 Info.plist 那行文案**：iOS 14+ 必须在运行时调用
  `ATTrackingManager.requestTrackingAuthorization`，否则系统永远不弹授权框、IDFA 恒为 0。
  已在 `ios/Runner/AppDelegate.swift` 的 `applicationDidBecomeActive` 中实现（仅
  `notDetermined` 时请求一次，延迟 1s 等 App 进入前台）。改动该文件后应确认二进制链接了
  `AppTrackingTransparency.framework`。

## 四、发布说明

每次发版准备中英文（必要时日/韩）更新文案，格式带语言标签：

```
<zh-CN>…</zh-CN>
<en-US>…</en-US>
```

Play 单语言上限 500 字符，注意卡牌名与 `assets/l10n/*.json` 中的既有译名保持一致。

## 五、Web 部署

- 部署 = `git push origin main`（Railway 自动构建，约 90–150 秒）
- 验证：`curl -sI https://wscard.games/main.dart.js` 的 `last-modified` 是否更新；l10n 文案可查 `https://wscard.games/assets/assets/l10n/en.json`

## 六、质量门禁

- 改动卡牌/效果后必须跑：`./.flutter-sdk/bin/flutter test`
- 卡牌效果需同时满足：`test/unit/card_effect_coverage_test.dart`（全部卡牌有处理器）与 `test/unit/card_effect_functional_test.dart`（处理器真的改变状态，`NOOP(0)`）
- 注意 `android/`、`ios/`、`test/` 在 `.gitignore` 中，提交这些目录需 `git add -f`
