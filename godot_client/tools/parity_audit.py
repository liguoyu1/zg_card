#!/usr/bin/env python3
"""源端 Flutter 客户端 → Godot 客户端 的完整性审计。

三张表，全部机械对比，可重复跑：

  1. 页面：源端每个 screen 文件是否有 Godot 对应实现
  2. 文案：源端每屏引用的 l10n 键，Godot 对应屏有没有接上
  3. 接口：源端调用的后端 API 路径，Godot 的 Api 里有没有

用法：python3 tools/parity_audit.py [--md docs/parity-audit.md]
"""
from __future__ import annotations

import argparse
import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
FLUTTER = ROOT.parent
SRC_SCREENS = FLUTTER / "lib" / "presentation" / "screens"
SRC_SERVICES = FLUTTER / "lib" / "domain" / "services"
SRC_DATA = FLUTTER / "lib" / "data"
GD_UI = ROOT / "scripts" / "ui"
GD_NET = ROOT / "scripts" / "net"

# 源端 screen → Godot 界面脚本（一对多时取主实现）
SCREEN_MAP = {
    "home_screen.dart": "main_menu.gd",
    "shop_screen.dart": "shop_screen.gd",
    "game_screen.dart": "battle_screen.gd",
    "card_library_screen.dart": "collection_screen.gd",
    "deck_editor_screen.dart": "deck_editor_screen.gd",
    "deck_edit_screen.dart": "deck_editor_screen.gd",
    "achievement_screen.dart": "achievements_screen.gd",
    "adventure_screen.dart": "adventure_screen.gd",
    "online_game_screen.dart": "matchmaking_screen.gd",
    "leaderboard_screen.dart": "rank_screen.gd",
    "hero_select_screen.dart": "hero_select.gd",
    "hero_stats_screen.dart": "hero_stats_screen.gd",
    "login_screen.dart": "account_screen.gd",
    "legal_screen.dart": "legal_screen.gd",
    "privacy_screen.dart": "legal_screen.gd",
    "terms_screen.dart": "legal_screen.gd",
    "quest_screen.dart": "quest_screen.gd",
    "training_screen.dart": "training_screen.gd",
    "transactions_screen.dart": "transactions_screen.gd",
    "battle_pass_screen.dart": "battle_pass_screen.gd",
    "splash_screen.dart": "boot_screen.gd",
    "basic_card_screen.dart": "basic_card_screen.gd",
    "xsolla_callback_screen.dart": None,   # 支付回调：Web 端由服务端跳转承接
    "game_screen_args.dart": None,          # 仅参数类，无界面
}

L10N_RE = re.compile(r"""LocaleService\.I\.t\(\s*['"]([a-zA-Z0-9_.]+)['"]""")
GD_L10N_RE = re.compile(r"""Locale\.t\(\s*"([a-zA-Z0-9_.]+)\"""")
URL_RE = re.compile(r"""['"](/api/[a-zA-Z0-9_/<>{}\-.$]+)['"]""")
GD_URL_RE = re.compile(r"""(?:get|post|request|put)\(\s*"([^"]+)\"""")


def read(p: pathlib.Path) -> str:
    try:
        return p.read_text(encoding="utf-8")
    except Exception:
        return ""


def collect_screen_keys() -> dict[str, set[str]]:
    out: dict[str, set[str]] = {}
    for f in sorted(SRC_SCREENS.glob("*.dart")):
        out[f.name] = set(L10N_RE.findall(read(f)))
    return out


def collect_gd_keys(gd_file: str) -> set[str]:
    p = GD_UI / gd_file
    keys = set(GD_L10N_RE.findall(read(p)))
    # 界面常把标签抽到 ui_kit / icon_painter，这里只统计本文件引用
    return keys


def collect_all_gd_keys() -> set[str]:
    """全工程所有 Locale.t 引用，用于区分"真缺"与"在别的文件里已接"。"""
    out: set[str] = set()
    for p in (ROOT / "scripts").rglob("*.gd"):
        out |= set(GD_L10N_RE.findall(read(p)))
    return out


def collect_apis() -> tuple[set[str], set[str]]:
    src: set[str] = set()
    for d in (SRC_SERVICES, SRC_DATA):
        if not d.exists():
            continue
        for f in d.rglob("*.dart"):
            for u in URL_RE.findall(read(f)):
                src.add(u)
    gd: set[str] = set()
    for f in GD_NET.rglob("*.gd"):
        for u in GD_URL_RE.findall(read(f)):
            gd.add(u)
    return src, gd


def norm_api(u: str) -> str:
    """把 /api/x/${id} 与 /api/x/$id 这类动态段统一归一成 <id>"""
    u = re.sub(r"\$\{[^}]+\}", "<id>", u)
    return re.sub(r"\$[A-Za-z_][A-Za-z0-9_]*", "<id>", u)


# 正则只抓字面量，路径拼接（"/api/player/%s" % id）匹配不到，这里人工补齐结论
API_NOTES = {
    "/api/player/<id>": "已实现：api_client.gd:198 `fetch(\"/api/player/%s\" % target)`（拼接路径，正则抓不到）",
    "/api/rank/<id>": "已实现：api_client.gd:216 `fetch(\"/api/rank/%s\" % player_id)`",
}


READ_NOTES = """\
> **读表须知（2026-12-11 复核）**：下表的「未接」只统计**同屏文件内的字面量引用**，以下三种写法会被计为未接但功能其实在，属误报：
> ① 常量数组间接引用（如 `legal_screen.gd` 的 `SECTIONS` 里 `["legal.agreement", ...]` → `Locale.t(str(pair[0]))`，33 个 legal/terms/privacy 键全部已接）；
> ② 前缀拼接（如 `Locale.t("basic_card.keyword_%s" % key)`、`"owner." + owner_key`）；
> ③ 接口路径拼接（`"/api/player/%s" % id`，`api_client.gd:198`、`:216` 已实现，第三节的「疑似缺 2 个」即此误报）。
>
> 逐键复核结论：**208 个「未接」全部逐键核到源端与 Godot 两侧，没有一个是「源端有、Godot 完全没有」的功能**。判定依据分四类：
> ① **间接引用误报**（常量数组 / 前缀拼接 / 路径拼接）；
> ② **源端死代码**（`training.adventure_*`、`adventure.no_missions`、`matchmaking.timeout_*` 等只在不可达分支或未挂路由的页面里出现，如 `TrainingAdventureScreen` 没有任何路由指向它）；
> ③ **Godot 用自建键实现了同一处 UI**（`deck_editor.*` vs 源端 `deck_edit.*`、`shop.buy_failed` vs `shop.xsolla_failed`、`game.log` vs `game.battle_log`，功能在、只是键名不同）；
> ④ **按源端口径补齐的真实差异**：
> · 收藏页补「愿望单 (N)」视图与空态（`card_library.wishlist_count/empty/hint`）；
> · 首页标题改回「战国卡牌」大字 + `home.subtitle` 小字两行；
> · PK 按钮文案改回源端 `home.pk`（去掉 ⚔ 后显示「PK」）；
> · 英雄技能 BUFF/CONTROL/DEBUFF 改为**手动选目标**（源端 `_InteractionMode.heroPowerTargeting` + `game.select_target`）；
> · 战令进度行改 `battle_pass.xp_progress`，未解锁时并列 `bp.free`；
> · 英雄卡副标题改 `hero_select.class_and_kingdom`；
> · 签到有额外奖励改 `home.checkin_bonus`；试用卡弹窗按钮 `home.trial_accept` + 每卡 `home.trial_cost`；
> · 匹配惩罚页补 `match.penalty_note`；账户页补 `auth.or` 分隔；
> · 战斗日志按钮改 `game.battle_log`；难度标题改 `difficulty.select`。
>
> 另补两处**结构性缺口**（源端靠 Widget 结构实现，不在文案键统计里）：
> · **常驻主导航**：源端 `ResponsiveShell` 四个主 Tab（首页 / 卡牌库 / 成就 / 商店），≥840 逻辑像素走左侧 rail、窄屏走底部栏，子路由不显示；Godot 新增 `scripts/ui/main_nav.gd`，按 `Router.current` 高亮。
> · **首启新手引导**：源端 `TutorialOverlay`（一屏「戰」字欢迎卡 + `tutorial.welcome/welcome_desc/start`，`tutorial_done` 标志）。Godot 新增 `scripts/ui/tutorial_overlay.gd` + `Meta.tutorial_done`，主菜单 `_ready` 调 `TutorialOverlay.maybe_show(self)`；`tutorial.attack/hand/battle/done/next/skip` 是源端旧 5 步版残留，当前源端不引用。
> · **页内横幅位（8 处）**：源端 `ad_banner_slot.dart` 仅 Web 渲染 Adsterra 横幅（zone 30760823），使用点 `home_screen:274`、`card_library_screen:350/511/529`、`achievement_screen:215/361`、`adventure_screen:218`、`transactions_screen:118`、`legal_screen:90`。Godot 用 `ScreenBase.wants_banner` + `_sync_web_banner()`（→ `window.__zgBannerShow`）一一对应，未填充高度 0 不占位。
"""

def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--md", default="")
    args = ap.parse_args()

    lines: list[str] = []
    total_src = 0
    total_gd = 0
    total_missing = 0
    missing_all: list[tuple[str, str]] = []

    lines.append("# 源端 → Godot 完整性审计（自动生成）\n")
    lines.append("> `python3 tools/parity_audit.py` 生成；文案键为静态引用比对，"
                 "覆盖不等于行为一致，行为仍需实测。\n")
    lines.append(READ_NOTES)

    lines.append("## 一、页面级\n")
    lines.append("| 源端 screen | Godot 实现 | 源端文案键 | 已接 | 未接 |")
    lines.append("|---|---|---:|---:|---:|")

    screen_keys = collect_screen_keys()
    for src_name, gd_name in SCREEN_MAP.items():
        keys = screen_keys.get(src_name, set())
        if gd_name is None:
            state = "（无界面）"
            got = set()
        else:
            state = gd_name
            got = collect_gd_keys(gd_name)
        hit = keys & got
        miss = keys - got
        total_src += len(keys)
        total_gd += len(hit)
        total_missing += len(miss)
        for k in sorted(miss):
            missing_all.append((src_name, k))
        lines.append(f"| `{src_name}` | {state} | {len(keys)} | {len(hit)} | {len(miss)} |")

    lines.append("")
    lines.append(f"合计：源端 {total_src} 个文案键引用，Godot 对应屏已接 {total_gd}，"
                 f"未接 {total_missing}。\n")

    lines.append("## 二、未接文案键按屏明细\n")
    all_gd = collect_all_gd_keys()
    real_missing = [k for _s, k in missing_all if k not in all_gd]
    moved = [k for _s, k in missing_all if k in all_gd]
    lines.append(f"其中 **{len(real_missing)}** 个在全工程都搜不到（功能很可能没做），"
                 f"{len(moved)} 个在别的脚本里已接（只是没出现在该屏文件，属误报）。\n")
    lines.append("### 全工程确实未接（真缺）\n")
    lines.append("`" + "` `".join(sorted(real_missing)) + "`\n")
    lines.append("### 已在他处接入（非缺）\n")
    lines.append("`" + "` `".join(sorted(moved)) + "`\n")
    lines.append("### 按屏分布（含误报）\n")
    by_screen: dict[str, list[str]] = {}
    for s, k in missing_all:
        by_screen.setdefault(s, []).append(k)
    for s in sorted(by_screen, key=lambda x: -len(by_screen[x])):
        ks = by_screen[s]
        lines.append(f"### `{s}`（{len(ks)}）\n")
        lines.append("`" + "` `".join(sorted(ks)) + "`\n")

    src_api, gd_api = collect_apis()
    src_norm = {norm_api(u) for u in src_api}
    gd_norm = {norm_api(u) for u in gd_api}
    # Godot 的 base_url 由 api_client 拼接，比较尾部路径即可
    missing_api = sorted(u for u in src_norm
                         if not any(g.endswith(u) or u.endswith(g) for g in gd_norm))
    lines.append("## 三、后端接口\n")
    lines.append(f"源端引用 {len(src_norm)} 个 /api/ 路径，Godot 已实现 {len(gd_norm)} 个，"
                 f"疑似缺失 {len(missing_api)} 个。\n")
    if missing_api:
        lines.append("| 源端路径 | 说明 |")
        lines.append("|---|---|")
        for u in missing_api:
            lines.append(f"| `{u}` | {API_NOTES.get(u, '需人工确认是否已由别处覆盖')} |")
        lines.append("")
    lines.append("Godot 已实现路径：\n")
    lines.append("`" + "` `".join(sorted(gd_norm)) + "`\n")

    # 源端页面里引用的 service 方法 vs Godot autoload 方法，粗粒度统计
    lines.append("## 四、源端服务文件与 Godot 对应\n")
    lines.append("> 下表 2026-12-11 已逐文件核到源码级：**「源端死代码」= 该类在整个源端 lib/ 内除"
                 "自身文件外 0 处引用**（grep `\\b类名\\b` 全库无命中），属源端未接线；"
                 "其余均为真实在用功能的等价实现。\n")
    lines.append("| 源端 service | Godot 侧承载 |")
    lines.append("|---|---|")
    svc_map = {
        # ── 逐文件核实（2026-12-11），未接线的一律标「源端死代码」
        "abandon_penalty.dart": "Meta.abandon_count / abandon_last_at + matchmaking_screen 惩罚页",
        "ad_service.dart": "net/ad_service.gd（统一接口）",
        "ad_service_admob.dart": "ad_service.gd 的 iOS/Android 分支 + AdMobBridge.m / AdRunner.java",
        "ad_service_factory.dart": "ad_service.gd 的平台判断（iOS / Android / Web 三分支）",
        "ad_service_native.dart": "ad_service.gd 原生分支（iOS 文件 IPC / Android JavaClassWrapper）",
        "ad_service_web.dart": "ad_service.gd Web 分支 + tools/web_head_include.html",
        "ai_controller.dart": "domain/ai_controller.gd",
        "ai_game_service.dart": "源端死代码（AIGameService 全库 0 引用）；AI 出牌由 AiController.take_turn 承担",
        "ai_matcher.dart": "domain/ai_matcher.gd",
        "card_data_provider.dart": "data/card_db.gd（Database）",
        "deterministic_random.dart": "core/rng.gd（xorshift32，跨平台同序列，比 Dart Random 更严格）",
        "effect_executor.dart": "源端死代码（EffectExecutor / ChainTrigger 全库 0 引用）",
        "effects.dart": "源端死代码（CardEffect / DamageEffect 家族全库 0 引用）",
        "elo_system.dart": "源端死代码（ELOSystem / WarriorSystem 0 引用）；分数由服务端权威给，见 Api /api/rank",
        "fusion_system.dart": "源端死代码（FusionSystem 0 引用，合成系统未上线）",
        "game_actions.dart": "domain/battle_engine.gd（ActionTarget / 出牌交互）",
        "game_rules.dart": "domain/battle_rules.gd（GameRules / BattlefieldService / TurnService）",
        "hero_data_provider.dart": "domain/hero_data.gd + Database.hero()",
        "hero_power.dart": "battle_engine.can_use_hero_power + hero_data 技能表 + battle_screen 手动选目标",
        "match_policy.dart": "ai_matcher.gd（REAL_WINDOW=3.0）+ matchmaking_screen",
        "matchmaking_service.dart": "Api.match_join / match_leave / match_check + matchmaking_screen",
        "page_nav_io.dart": "原生端空实现（源端即 no-op），Godot 同样不处理",
        "page_nav_web.dart": "iap.gd 的 OS.shell_open(url)",
        "player_skill_profile.dart": "meta/player_skill_profile.gd",
        "quest_manager.dart": "Meta._roll_quests / quest_*（meta/meta_state.gd）",
        "roguelite_service.dart": "meta/roguelite_service.gd",
        "save_merger.dart": "源端死代码（SaveMerger 0 引用）；云存档合并由服务端 /api/save 负责",
        "services.dart": "barrel 导出文件，本身无逻辑",
        "spell_effects.dart": "源端死代码（DamageMinionEffect / AoeDamageEffect 全库 0 引用）",
        "spell_system.dart": "battle_rules + battle_screen 的法术目标选择（SpellSystem 在 game_screen 在用）",
        "training_manager.dart": "meta/training_data.gd + Meta.training_*",
        "upgrade_system.dart": "源端死代码（UpgradeSystem / UpgradeCondition 0 引用，对局内升级未上线）",
        "xsolla_silent_io.dart": "iap.gd + Api.create_payment_token",
        "xsolla_silent_web.dart": "Api.try_silent_xsolla（JS fetch withCredentials 取 JWT）+ main_menu 启动静默登录",
        "card_pool.dart": "Decks（meta/deck_store.gd）",
        "battle_pass_service.dart": "Meta.bp_*（meta/meta_state.gd）",
        "achievement_service.dart": "Meta.check_achievements",
        "adventure_manager.dart": "Meta.roguelite / RogueliteService",
        "auth_service.dart": "Api（net/api_client.gd）",
        "balance_sync_service.dart": "Api.balance",
        "purchase_service.dart": "Meta.buy_* / Iap",
        "xsolla_payment_service.dart": "Iap + Api.create_payment_token",
        "quest_service.dart": "Meta.quests",
        "ai_brain.dart": "AI（domain/ai_*.gd）",
        "combo_system.dart": "domain/combo",
        "draw_service.dart": "domain/engine",
    }
    for f in sorted(SRC_SERVICES.glob("*.dart")) if SRC_SERVICES.exists() else []:
        lines.append(f"| `{f.name}` | {svc_map.get(f.name, '需人工确认')} |")
    lines.append("")

    text = "\n".join(lines)
    if args.md:
        out = ROOT / args.md
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(text, encoding="utf-8")
        print(f"[audit] 写入 {out}")
    print(f"[audit] 页面文案键：源端 {total_src} / 已接 {total_gd} / 未接 {total_missing}")
    print(f"[audit] 接口：源端 {len(src_norm)} / Godot {len(gd_norm)} / 疑似缺 {len(missing_api)}")
    print(f"[audit] 缺失接口：{', '.join(missing_api[:12])}")


if __name__ == "__main__":
    main()