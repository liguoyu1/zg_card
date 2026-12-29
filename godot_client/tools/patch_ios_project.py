#!/usr/bin/env python3
"""给 Godot 导出的 iOS 工程补两样上架必需的配置（引擎模板都不带）。

Godot 的 iOS 模板不带 ATT，导出后需要：
  1. 把 ios_native/ATTHelper.m 拷进 App 目录
  2. 在 project.pbxproj 里登记 fileRef / buildFile / group / Sources 阶段
  3. 在 Debug 与 Release 的 OTHER_LDFLAGS 追加 -framework AppTrackingTransparency
  4. 补 Info.plist 的 NSUserTrackingUsageDescription
  5. 不动 entitlements：本仓库不使用 Apple Game Center（排行榜走自建服务端），
     App Store Connect 上该能力已取消，entitlement 多了 Game Center 会在归档时
     报 "Provisioning profile doesn't include the Game Center capability"（见 AGENTS.md §三）

用法：
  python3 tools/patch_ios_att.py [--project build/ios/<name>.xcodeproj]

重复执行安全：已注入过会直接跳过（幂等）。
"""
from __future__ import annotations

import argparse
import hashlib
import os
import pathlib
import plistlib
import re
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
# 注入 App target 的原生源码（每个都按同一套 pbxproj 规则登记）
SOURCES = [
    (ROOT / "ios_native" / "ATTHelper.m", "ATTHelper.m",
     ["-framework AppTrackingTransparency"]),
    # StoreKit 内购桥：GDScript 侧 scripts/net/storekit_bridge.gd 通过
    # Documents/zg_sk/*.json 与它通信（Godot 4 的 iOS 插件要 godot-cpp，
    # 本机拿不到，所以把 SKPaymentQueue 逻辑直接编进 App target）
    (ROOT / "ios_native" / "StoreKitBridge.m", "StoreKitBridge.m",
     ["-framework StoreKit"]),
    # AdMob 广告桥：GDScript 侧 scripts/net/ad_service.gd 通过
    # Documents/zg_ads/*.json 与它通信。GoogleMobileAds.framework 是动态库，
    # 除了 -framework 还要 embed 进 .app，见 embed_xcframework()。
    (ROOT / "ios_native" / "AdMobBridge.m", "AdMobBridge.m",
     ["-framework GoogleMobileAds"]),
]
FRAMEWORK_FLAGS = [
    "-framework AppTrackingTransparency",
    "-framework StoreKit",
    "-framework GoogleMobileAds",
    "-ObjC",
]
# 动态 xcframework：源在 Flutter 工程的 Pods（本地已有，不需要联网拉 Pod）
EMBED_FRAMEWORKS = [
    (ROOT.parent / "ios" / "Pods" / "Google-Mobile-Ads-SDK" / "Frameworks"
     / "GoogleMobileAdsFramework" / "GoogleMobileAds.xcframework",
     "GoogleMobileAds.xcframework"),
]
PLIST_KEY = "NSUserTrackingUsageDescription"
PLIST_TEXT = ("用于向你展示更相关的广告，并可减少重复广告的打扰。"
              "Used to show you more relevant ads and fewer repetitive ones.")
# AdMob 必须的 App ID（缺了 SDK 启动即崩），与 Flutter 版一致
PLIST_GAD_ID = "GADApplicationIdentifier"
SKADNET_KEY = "SKAdNetworkItems"
# 与 Flutter 版 ios/Runner/Info.plist 保持一致（仓库 AGENTS.md 要求保留 SKAdNetworkItems）
SKADNET_ITEMS = [{"SKAdNetworkIdentifier": "cstr6suwn9.skadnetwork"}]
PLIST_GAD_VALUE = "ca-app-pub-8497428839827677~6670277053"


def _stable_id(seed: str) -> str:
    """pbxproj 的 24 位十六进制 ID，按种子稳定生成，重跑不会漂。"""
    return hashlib.md5(seed.encode()).hexdigest().upper()[:24]


def find_project(explicit: str | None) -> pathlib.Path:
    if explicit:
        return pathlib.Path(explicit).resolve()
    candidates = sorted((ROOT / "build" / "ios").glob("*.xcodeproj"))
    if not candidates:
        sys.exit("找不到导出的 Xcode 工程，先跑 tools/build_ios.sh")
    return candidates[0].resolve()


def patch_pbxproj(pbx: pathlib.Path, basename: str) -> bool:
    """按行改写 pbxproj：只在指定锚点行后插入，绝不整段替换，避免误伤工程结构。"""
    lines = pbx.read_text().splitlines(keepends=True)
    if any(basename in line for line in lines):
        print(f"  · pbxproj 已包含 {basename}，跳过登记")
        _link_frameworks(lines, pbx, basename)
        return False

    fileref = _stable_id("fileref:" + basename)
    buildfile = _stable_id("buildfile:" + basename)

    def find(needle: str) -> int:
        for i, line in enumerate(lines):
            if needle in line:
                return i
        return -1

    plan = [
        # (锚点行, 插在其后的新行)
        ("/* Begin PBXBuildFile section */",
         f"\t\t{buildfile} /* {basename} in Sources */ = {{isa = PBXBuildFile; "
         f"fileRef = {fileref} /* {basename} */; }};\n"),
        ("/* Begin PBXFileReference section */",
         f'\t\t{fileref} /* {basename} */ = {{isa = PBXFileReference; '
         f'lastKnownFileType = sourcecode.c.objc; path = "{basename}"; '
         f'sourceTree = "<group>"; }};\n'),
        ("/* dummy.cpp */,",
         f"\t\t\t\t{fileref} /* {basename} */,\n"),
        ("/* dummy.cpp in Sources */,",
         f"\t\t\t\t{buildfile} /* {basename} in Sources */,\n"),
    ]
    for needle, new_line in plan:
        idx = find(needle)
        if idx < 0:
            sys.exit(f"pbxproj 结构异常：找不到锚点 {needle!r}")
        lines.insert(idx + 1, new_line)

    pbx.write_text("".join(lines))
    print(f"  ✓ pbxproj 已登记 {basename}")
    _link_frameworks(lines, pbx, basename)
    return True


def _link_frameworks(lines: list[str], pbx: pathlib.Path, basename: str) -> None:
    """在 Debug / Release 两处 OTHER_LDFLAGS 追加缺失的 -framework。"""
    changes = 0
    for i, line in enumerate(lines):
        if "OTHER_LDFLAGS = \"" not in line:
            continue
        for flag in FRAMEWORK_FLAGS:
            name = flag.replace("-framework ", "")
            if name in line:
                continue
            lines[i] = re.sub(
                r'OTHER_LDFLAGS = "([^"\n]*)"',
                lambda m, f=flag: f'OTHER_LDFLAGS = "{m.group(1)} {f} "',
                lines[i],
            )
            line = lines[i]
            changes += 1
    if changes:
        pbx.write_text("".join(lines))
        print(f"  ✓ {basename}：{changes} 处构建配置补了 -framework")


def embed_xcframework(proj: pathlib.Path) -> None:
    """把动态 xcframework 拷进工程根并挂到既有的 Embed Frameworks 阶段。

    Godot 的 iOS 模板已经建好名为 "Embed Frameworks" 的 PBXCopyFilesBuildPhase
    （dstSubfolderSpec = 10 = Frameworks），只是 files 列表为空，这里往里加条目。
    """
    pbx = proj / "project.pbxproj"
    app_dir = proj.parent
    for src, basename in EMBED_FRAMEWORKS:
        if not src.exists():
            print(f"  ! 找不到 {src}，跳过 {basename} 的嵌入（AdMob 将链接失败）")
            continue
        dest = app_dir / basename
        if not dest.exists():
            shutil.copytree(src, dest)
            print(f"  ✓ 拷贝 {basename} → {dest.relative_to(ROOT)}")

        text = pbx.read_text()
        if basename in text:
            print(f"  · pbxproj 已嵌入 {basename}，跳过")
            continue

        fileref = _stable_id("fileref:" + basename)
        buildfile = _stable_id("embedbuild:" + basename)
        lines = text.splitlines(keepends=True)

        def find(needle: str, start: int = 0) -> int:
            for i in range(start, len(lines)):
                if needle in lines[i]:
                    return i
            return -1

        # 1) PBXBuildFile（带 CodeSignOnCopy，否则真机签名校验会拒）
        anchor = find("/* End PBXBuildFile section */")
        if anchor < 0:
            sys.exit("pbxproj 结构异常：找不到 PBXBuildFile 段尾")
        lines.insert(anchor, (
            f"\t\t{buildfile} /* {basename} in Embed Frameworks */ = {{isa = PBXBuildFile; "
            f"fileRef = {fileref} /* {basename} */; "
            f"settings = {{ATTRIBUTES = (CodeSignOnCopy, RemoveHeadersOnCopy, ); }}; }};\n"
        ))

        # 2) PBXFileReference
        anchor = find("/* Begin PBXFileReference section */")
        if anchor < 0:
            sys.exit("pbxproj 结构异常：找不到 PBXFileReference 段")
        lines.insert(anchor + 1, (
            f'\t\t{fileref} /* {basename} */ = {{isa = PBXFileReference; '
            f'lastKnownFileType = wrapper.xcframework; name = {basename.replace(".xcframework", "")}; '
            f'path = "{basename}"; sourceTree = "<group>"; }};\n'
        ))

        # 3) 挂到 Embed Frameworks 的 files 列表里
        phase = find('/* Embed Frameworks */ = {')
        if phase < 0:
            sys.exit("pbxproj 结构异常：找不到 Embed Frameworks 阶段")
        files_line = find("files = (", phase)
        if files_line < 0:
            sys.exit("pbxproj 结构异常：Embed Frameworks 阶段没有 files 列表")
        lines.insert(files_line + 1,
                     f"\t\t\t\t\t{buildfile} /* {basename} in Embed Frameworks */,\n")

        pbx.write_text("".join(lines))
        print(f"  ✓ pbxproj 已嵌入 {basename}（Embed Frameworks + CodeSignOnCopy）")
    _link_frameworks(pbx.read_text().splitlines(keepends=True), pbx, "framework")


def patch_plist(app_dir: pathlib.Path) -> None:
    plists = list(app_dir.glob("*-Info.plist"))
    if not plists:
        print("  ! 没找到 Info.plist，跳过 ATT 文案检查")
        return
    plist = plists[0]
    raw = plist.read_bytes()
    data = plistlib.loads(raw)
    changed = False
    if PLIST_KEY in data:
        print(f"  · Info.plist 已有 {PLIST_KEY}")
    else:
        data[PLIST_KEY] = PLIST_TEXT
        changed = True
        print(f"  ✓ Info.plist 补上 {PLIST_KEY}")
    # AdMob 的 App ID：缺这个键 SDK 一初始化就崩，属于必填
    if PLIST_GAD_ID not in data:
        data[PLIST_GAD_ID] = PLIST_GAD_VALUE
        changed = True
        print(f"  ✓ Info.plist 补上 {PLIST_GAD_ID}")
    else:
        print(f"  · Info.plist 已有 {PLIST_GAD_ID}")
    # SKAdNetwork 归因：Play/App Store 两端都要求，缺了广告归因基本归零
    if SKADNET_KEY not in data:
        data[SKADNET_KEY] = SKADNET_ITEMS
        changed = True
        print(f"  ✓ Info.plist 补上 {SKADNET_KEY}（{len(SKADNET_ITEMS)} 项）")
    else:
        print(f"  · Info.plist 已有 {SKADNET_KEY}")
    # 引擎模板会写三个空的 NS*UsageDescription（相机/麦克风/相册）。App 用不到这些权限，
    # 但空字符串属于「无效用途说明」，上传后会被判 Invalid Binary（提审直接失败）。
    # 没有实际用途的一律删键，而不是留空。
    for key in [k for k in list(data) if k.endswith("UsageDescription")]:
        if not str(data[key]).strip():
            del data[key]
            changed = True
            print(f"  ✓ Info.plist 删除空用途说明 {key}（避免 Invalid Binary）")
    if changed:
        plist.write_bytes(plistlib.dumps(data))


def check_entitlements(app_dir: pathlib.Path) -> None:
    """只做校验：本工程不使用 Game Center，entitlements 里不许出现该能力。"""
    files = list(app_dir.glob("*.entitlements"))
    if not files:
        return
    path = files[0]
    try:
        data = plistlib.loads(path.read_bytes())
    except Exception:
        return
    key = "com.apple.developer.game-center"
    if data.get(key) is True:
        del data[key]
        path.write_bytes(plistlib.dumps(data))
        print(f"  ✓ entitlements 移除了 {key}（本工程不使用 Game Center）")
    else:
        print("  · entitlements 无 Game Center，符合 AGENTS.md")



STOREKIT_SRC = ROOT / "ios_native" / "ZGStoreKit.storekit"

SCHEME_TMPL = """<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1600"
   version = "1.3">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{target_id}"
               BuildableName = "{product}.app"
               BlueprintName = "{target_name}"
               ReferencedContainer = "container:{proj_name}.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <StoreKitConfigurationFileReference
         identifier = "../../../{storekit}">
      </StoreKitConfigurationFileReference>
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{target_id}"
            BuildableName = "{product}.app"
            BlueprintName = "{target_name}"
            ReferencedContainer = "container:{proj_name}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{target_id}"
            BuildableName = "{product}.app"
            BlueprintName = "{target_name}"
            ReferencedContainer = "container:{proj_name}.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""


def add_storekit_config(proj: pathlib.Path) -> None:
    """真机/模拟器都能用本地 StoreKit 配置测内购（不扣真钱、不用 ASC 商品过审）。

    Xcode 只在 Run 的 LaunchAction 里认 StoreKitConfigurationFileReference，
    所以除了拷 .storekit，还要生成一份 shared scheme 把它挂上去——
    Godot 模板本身不带 shared scheme，xcodebuild -scheme 用的是自动 scheme。
    """
    if not STOREKIT_SRC.exists():
        print(f"  ! 缺 {STOREKIT_SRC}，跳过 StoreKit 配置")
        return
    app_dir = proj.parent
    dest = app_dir / STOREKIT_SRC.name
    dest.write_text(STOREKIT_SRC.read_text())
    print(f"  ✓ 拷贝 {STOREKIT_SRC.name} → {dest.relative_to(ROOT)}")

    pbx = (proj / "project.pbxproj").read_text()
    m = re.search(
        r"([0-9A-F]{24})\s*/\*\s*([^*]+?)\s*\*/\s*=\s*\{\s*\n\s*isa\s*=\s*PBXNativeTarget;",
        pbx,
    )
    if not m:
        print("  ! 解析不到 PBXNativeTarget，跳过 scheme 生成")
        return
    target_id, target_name = m.group(1), m.group(2).strip()

    product = "warring-states-card"
    for line in pbx.splitlines():
        if "PRODUCT_NAME =" in line:
            product = line.split("=", 1)[1].strip().strip('";')
            break

    scheme_dir = proj / "xcshareddata" / "xcschemes"
    scheme_dir.mkdir(parents=True, exist_ok=True)
    scheme = SCHEME_TMPL.format(
        target_id=target_id,
        target_name=target_name,
        product=product,
        proj_name=proj.stem,
        storekit=STOREKIT_SRC.name,
    )
    out = scheme_dir / f"{proj.stem}.xcscheme"
    out.write_text(scheme)
    print(f"  ✓ 生成 shared scheme（Run 挂本地 StoreKit 配置）→ {out.relative_to(ROOT)}")



def override_team(pbx: pathlib.Path) -> None:
    """真机签名团队：`ZG_IOS_TEAM=XXXXXXXXXX ./tools/build_ios.sh` 覆盖，
    默认沿用 export_presets.cfg 里的 app_store_team_id，仓库不被个人账号污染。"""
    team = os.environ.get("ZG_IOS_TEAM", "").strip()
    if not team:
        return
    text = pbx.read_text()
    new, n = re.subn(r"DEVELOPMENT_TEAM = [^;]+;", f'DEVELOPMENT_TEAM = "{team}";', text)
    if n == 0:
        new = text.replace(
            'CODE_SIGN_STYLE = "Automatic";',
            f'CODE_SIGN_STYLE = "Automatic";\n\t\t\t\tDEVELOPMENT_TEAM = "{team}";',
        )
    pbx.write_text(new)
    print(f"  ✓ 签名团队改为 {team}（{n or '新增'} 处）")



## 从旧工程备份里继承签名相关字段：用户在 Xcode 里手动选的 Team / Bundle ID / Profile
## 不该被「重新导出」冲掉（他被冲掉过两次，是真的烦）。
_SIG_FIELDS = [
    ("DEVELOPMENT_TEAM", r"DEVELOPMENT_TEAM = \"?([^\";]*)\"?;"),
    ("PRODUCT_BUNDLE_IDENTIFIER", r"PRODUCT_BUNDLE_IDENTIFIER = \"?([^\";]*)\"?;"),
    ("PROVISIONING_PROFILE_SPECIFIER", r"PROVISIONING_PROFILE_SPECIFIER = \"?([^\";]*)\"?;"),
]


def inherit_signing(pbx: pathlib.Path, backup: pathlib.Path) -> None:
    if not backup.exists():
        return
    old = backup.read_text()
    new = pbx.read_text()
    changed = []
    for key, pat in _SIG_FIELDS:
        m = re.search(pat, old)
        if not m:
            continue
        val = m.group(1)
        if val == "":
            continue
        if key == "DEVELOPMENT_TEAM" and os.environ.get("ZG_IOS_TEAM", "").strip():
            continue  # 显式指定的优先级高于继承
        new, n = re.subn(pat, f'{key} = "{val}";', new)
        if n:
            changed.append(f"{key}={val}")
    if changed:
        pbx.write_text(new)
        print(f"  ✓ 继承上次的签名配置：{', '.join(changed)}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--project", default=None, help="xcodeproj 路径")
    ap.add_argument("--inherit-signing", default=None,
                    help="从旧 pbxproj 备份继承 Team / Bundle ID / Provisioning（重新导出后调用）")
    ap.add_argument("--scheme-only", action="store_true",
                    help="只重建 StoreKit 配置与 shared scheme（xcodebuild 会重写 scheme，构建后补一次）")
    args = ap.parse_args()

    proj = find_project(args.project)
    if args.inherit_signing:
        inherit_signing(proj / "project.pbxproj", pathlib.Path(args.inherit_signing))
        return
    if args.scheme_only:
        add_storekit_config(proj)
        override_team(proj / "project.pbxproj")
        return
    app_dir = proj.parent
    # App 源码目录：含 dummy.cpp 的那个（Godot 模板固定结构）
    target_dir = app_dir
    for candidate in [app_dir] + [d for d in app_dir.iterdir() if d.is_dir()]:
        if (candidate / "dummy.cpp").exists():
            target_dir = candidate
            break
    else:
        sys.exit(f"在 {app_dir} 下找不到 dummy.cpp，工程结构不符合 Godot iOS 模板")
    for source, basename, _flags in SOURCES:
        dest = target_dir / basename
        dest.write_text(source.read_text())
        print(f"  ✓ 拷贝 {basename} → {dest.relative_to(ROOT)}")
        patch_pbxproj(proj / "project.pbxproj", basename)
    embed_xcframework(proj)
    patch_plist(target_dir)
    check_entitlements(target_dir)
    add_storekit_config(proj)
    override_team(proj / "project.pbxproj")
    print("  · iOS 原生配置注入完成（ATT 激活后 1 秒请求一次；StoreKit 观察者常驻）")


if __name__ == "__main__":
    main()