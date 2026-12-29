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

- **本项目不使用 Apple Game Center**，排行榜由自建服务端 `/api/leaderboard` 实现。
  App Store Connect 上该 App 的 Game Center 能力**已取消**，因此
  `ios/Runner/Runner.entitlements` 里**不要**再声明
  `com.apple.developer.game-center`。

  历史教训：曾经因为「App Store Connect 要求 Game Center key」而强行加上该
  entitlement，后来在后台取消了 Game Center，但本地 entitlement 没跟着改，
  归档直接卡在
  「Provisioning profile doesn't include the Game Center capability」——
  entitlement 必须与 App ID 实际能力一致，**后台开/关能力时本地要同步改**。

  `CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements`（三个配置）仍需保留，
  它同时承载后续可能新增的其他 entitlement。
- 本项目**不使用 Apple Pay**，entitlements 里不要再放 `com.apple.developer.in-app-payments`。
- 含 `NSUserTrackingUsageDescription` 时，App Store Connect 的「App 隐私」必须声明
  「用于跟踪的数据」（广告标识符），否则同样无法提审——这一步只能在网页控制台完成。
- **ATT 不只是 Info.plist 那行文案**：iOS 14+ 必须在运行时调用
  `ATTrackingManager.requestTrackingAuthorization`，否则系统永远不弹授权框、IDFA 恒为 0。
  已在 `ios/Runner/AppDelegate.swift` 的 `applicationDidBecomeActive` 中实现（仅
  `notDetermined` 时请求一次，延迟 1s 等 App 进入前台）。改动该文件后应确认二进制链接了
  `AppTrackingTransparency.framework`。

## 四、发布说明（强制：多语言 + 可直接复制粘贴）

**两条硬性要求，任何发版都不可省略：**

### 1. 必须覆盖全部 11 种语言

与 `assets/l10n/` 支持的语言**完全一致**，一个都不能少：
`zh` `zh_TW` `en` `ja` `de` `es` `fr` `ru` `th` `ms` `fil`

格式带语言标签，正文为**纯文本**：

```
<zh-CN>…</zh-CN>
<en-US>…</en-US>
```

### 2. 正文必须能直接复制粘贴

- 语言标签内**只放正文**，不要混入 Markdown 标记（`**`、列表符号、表格、代码块）
- 不要用 `\n` 转义，不要夹杂说明性文字
- 文件里单独划出「复制粘贴区 / COPY-PASTE ZONE」，用户全选即可用
- 技术明细、校验记录、提审清单等放在复制区**之外**

### 3. 长度限制

Play 单语言上限 **500 字符**（含换行）。交付前必须逐语言核验：

```bash
python3 - <<'PY'
import re
s=open('RELEASE_NOTES-x.y.z.md',encoding='utf-8').read()
for tag in ['zh-CN','zh-TW','en-US','ja-JP','de-DE','es-ES','fr-FR','ru-RU','th-TH','ms-MY','fil-PH']:
    m=re.search(rf'<{tag}>(.*?)</{tag}>', s, re.S)
    n=len(m.group(1).strip())
    print(f'{tag:8s} {n:4d}  {"OK" if n<=500 else "超限 "+str(n-500)}')
PY
```

欧洲语言（de/es/fr/ru）和菲律宾语极易超限，需用短句、条目式表述，避免从句。

### 4. 卡牌译名一致性

卡牌名必须与 `assets/l10n/*.json` 中的既有译名保持一致，不要自创。

## 四点五、iOS 与 Android 版本号必须同步

**同一个版本号同时覆盖两个平台**，不允许某个平台单独升版。每次发版：

1. `pubspec.yaml` 的 `version: x.y.z+n` 同时决定 Android `versionCode/versionName`
   和 iOS `CFBundleVersion/CFBundleShortVersionString`
2. 两端产物**必须**是同一次 `./scripts/package_release.sh --build` 的产物
3. 交付前核验两端版本号一致：

```bash
# Android
aapt2 dump badging dist/*.apk | grep ^package:
# iOS
unzip -p dist/*.ipa 'Payload/*.app/Info.plist' | plutil -extract CFBundleShortVersionString raw -
unzip -p dist/*.ipa 'Payload/*.app/Info.plist' | plutil -extract CFBundleVersion raw -
```

历史教训：曾因 iOS 单独升到 `1.1.8+18` 而 Android 停在 `1.1.7+17`，
`dist/` 里同时存在两个版本，容易误传。**任何平台打包失败，先修好再一起重打，
不要只打成功的那个平台。**

## 五、Web 部署

- 部署 = `git push origin main`（Railway 自动构建，约 1–2 分钟）。注意仓库的 git-lfs
  pre-push 钩子在本机没装 git-lfs 会直接拒绝推送，提交里不含 LFS 文件时用
  `git push --no-verify origin main`。
- **2026-12-29 起根路径就是 Godot 新客户端**（`godot_client/` 的 Web 导出），
  Flutter 老客户端的产物不再构建；`/g/` 只做 301 到 `/`。镜像里 Flutter 相关
  入口（`web/index.html`、`web/flutter_bootstrap.js`）会被显式删掉，静态站
  （落地页 / 攻略 / 法务 / 下载 / robots / sitemap）仍从仓库 `web/` 覆盖进镜像。
- 首页 `index.html` 由 Godot 导出后再用
  `godot_client/tools/web_static/inject_seo_head.py` 注入
  canonical / description / og（Godot 只导出 title，不补就丢 SEO）。
- 老访客浏览器里可能还留着 Flutter 的 Service Worker，
  `godot_client/tools/web_static/flutter_service_worker.js` 是自毁脚本：
  清缓存、注销自己、再刷新页面，否则他们会一直停在缓存的旧界面。
- 验证：`curl -s https://wscard.games/ | grep index.pck`（命中即新客户端），
  `curl -sI https://wscard.games/index.pck` 的 `last-modified` 是否更新；
  `/g/` 应返回 301。Godot 产物用 `index.wasm` / `index.pck`，没有 `main.dart.js`。

## 六、质量门禁

- 改动卡牌/效果后必须跑：`./.flutter-sdk/bin/flutter test`
- 卡牌效果需同时满足：`test/unit/card_effect_coverage_test.dart`（全部卡牌有处理器）与 `test/unit/card_effect_functional_test.dart`（处理器真的改变状态，`NOOP(0)`）
- 注意 `android/`、`ios/`、`test/` 在 `.gitignore` 中，提交这些目录需 `git add -f`

## 七、发布后 SEO 收尾（强制，否则 Bing 会一直报错）

`web/` 里改了任何页面（新增文章、改标题、加语言页）都必须走完这套流程，否则
Bing Webmaster 会持续报「pages not submitted via IndexNow」「new pages missing from sitemaps」。
`lastmod` 只认**已提交**的 git 提交日，所以先把页面改动提交，再生成并提交 sitemap：

```bash
git add <本次改动的 web/ 文件> && git commit -m "..."   # 先提交页面本身
python3 scripts/gen_sitemap.py     # 按已提交的 git 日期生成 sitemap.xml；未提交改动不计入
python3 scripts/seo_verify.py      # 必须通过；失败不得 push
git add web/sitemap.xml && git commit -m "chore(seo): 更新 sitemap"
git push origin main               # 部署（只推送已提交的内容）
sh scripts/seo_publish.sh          # 等线上生效 → 只把变更页推给 IndexNow
```

- 新增页面：先登记进 `scripts/seo_manifest.py` 的 `CANON`（不在表里的页面会被
  `seo_verify.py` 判失败），sitemap 与 hreflang 由生成器产出，**不要手改 sitemap.xml**。
- 未提交的工作区改动不会进 sitemap，也不会随 push 上线；只暂存本次发布需要的文件，
  不要把无关脏改动一起提交。提交页面后若忘了重新生成 sitemap，`seo_verify.py` 会失败。
- 新增 App 路由：必须把前缀加进 `nginx.conf` 里
  `^/(battle|collection|progress|shop|auth|legal|pay-return)` 那条正则，否则直接访问会 404。
  （Godot 客户端本身不做 URL 路由，这些前缀现在只是把请求送回首页，`/pay-return`
  仍是真实的支付回跳页。）
- 未登记的路径一律真 404，`/g/` 一律 301 到 `/`：这两条是为了不让 Bing 把 App
  画面状态、或同一份内容的历史地址，当成「sitemap 漏收的新页面」。
