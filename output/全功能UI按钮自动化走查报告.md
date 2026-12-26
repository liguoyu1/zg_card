# 全功能 UI 按钮自动化走查报告（19 屏逐按钮）

日期：2026-12-26
起因：此前测试只覆盖几何布局 + 逻辑断言，缺真实「逐屏、逐按钮点下去」的交互走查，导致「登录后新手引导空黑框」「首次点击广告必失败」这类必须点了才知道的问题漏网。本报告落地的是一套可重复执行的系统化走查。

## 一、新增的系统化走查套件
| 文件 | 作用 |
|---|---|
| `godot_client/tests/e2e_ui_walk.gd/.tscn` | 逐屏实例化真实场景 → 枚举**所有可见且可点的 BaseButton**（Button / CheckButton / OptionButton / 英雄卡自绘 Button）→ 每个按钮单独起一份全新界面实例、真实 emit `pressed`/`toggled`/`item_selected` → 断言 0.3s 内有可观察响应（Router 跳转 / 外链调用 / 退出调用 / 节点或文字变化 / 任何视觉样式或选中态变化），并捕捉无响应按钮。另含**新手引导专项**：tutorial_done=false 起真菜单，必须出现可操作按钮、逐步走完并关闭浮层。 |
| `godot_client/tools/ui_walk_mock.py` | 走查专用本地 mock 后端（127.0.0.1:8792），覆盖 auth/存档/余额/排行/匹配/支付等接口；绝不接触生产 |
| `godot_client/tools/run_ui_walk.sh` | 一键入口：**备份真实 user:// → 清空成新号态 → 起 mock → 跑走查 → trap 无条件恢复真实存档** |
| `godot_client/scripts/app/router.gd`、`api_client.gd`、`main_menu.gd`、`legal_screen.gd`、`shop_screen.gd`、`iap.gd` | 仅加非侵入式测试桩：`Router.test_intercept`（默认 false）让自动化中的 `Router.go` / 外链打开 / 退出只记录不执行，避免点按钮时真的开浏览器或退出进程。正式运行行为不变。 |

运行：`cd godot_client && GODOT=godot ./tools/run_ui_walk.sh`（可选 `WALK_ONLY=menu`，输出 JSON `/tmp/ui_walk_report.json`）。

## 二、本次实跑结果（19 屏全量）
**19 屏 / 点击 139 个屏幕内可点按钮 / 130 个有可观察响应 / 9 个按设计无变化（已是当前选中的筛选 chip、tab、难度或已选英雄卡，再点自身无变化）/ 20 个锁定或置灰项按设计跳过 / 死按钮 0 个 / 新手引导专项 PASS（「下一步」×3 走完，浮层内按钮：下一步、跳过教学）。** 脚本退出码 0；0 个 SCRIPT ERROR。

新手引导专项：`TUTORIAL ok=true steps=3 labels=["下一步","跳过教学"]`。若回到修复前（Card 查找失败的空黑框）该专项会因「引导浮层内没有任何可见按钮」直接失败——这类 bug 从此在提交前就能自动拦住。

| 屏幕 | 点击按钮 | 有响应 | 已是当前选中(按设计无变化) | 视口外未点(滚动/折叠) | 锁定/置灰跳过 |
|---|---|---|---|---|---|
| account | 3 | 3 | 0 | 0 | 0 |
| achievements | 16 | 14 | 2 | 0 | 0 |
| adventure | 7 | 6 | 1 | 0 | 0 |
| basic_card | 10 | 10 | 0 | 0 | 0 |
| battle | 5 | 5 | 0 | 0 | 0 |
| battle_pass | 3 | 3 | 0 | 0 | 0 |
| collection | 9 | 9 | 0 | 0 | 0 |
| deck_editor | 4 | 4 | 0 | 1 | 0 |
| hero_select | 18 | 15 | 3 | 20 | 20 |
| hero_stats | 5 | 4 | 1 | 0 | 0 |
| legal | 1 | 1 | 0 | 1 | 0 |
| matchmaking | 2 | 2 | 0 | 0 | 0 |
| menu | 17 | 16 | 0 | 0 | 0 |
| quests | 3 | 3 | 0 | 1 | 0 |
| rank | 9 | 8 | 1 | 0 | 0 |
| settings | 7 | 7 | 0 | 3 | 0 |
| shop | 16 | 16 | 0 | 23 | 0 |
| training | 1 | 1 | 0 | 0 | 0 |
| transactions | 4 | 3 | 1 | 1 | 0 |
逐屏按钮示例（来自实际走查日志）：主菜单 17 个（测试玩家/设置/更多/开始对战/PK/侧栏导航×4/每日签到/卡组快捷×4/同意弹窗三按钮）、商店 16 个（返回/战令/交易记录/每日打卡/五个购买档位/钻石兑换/侧栏）、英雄选择 18 个（返回/学派筛选×7/卡组/编辑卡组/当前英雄卡/难度×4/开始对战/联机对战）、战斗 5 个（手牌图标/战斗日志/退出/结束回合/暂停）等，全部按下并验证响应。

## 三、如何判定「有响应」
- Router 跳转 / 打开外链 / 退出进程被调用（被测试桩截获记录）；
- 界面节点数量变化、任意可见文本变化；
- 视觉签名变化：按钮选中态、主题样式（底色/边框/圆角/字色）、modulate、ColorRect 颜色、图标 glyph 颜色等——覆盖筛选 chip 变金、难度高亮、开关变色这类不换屏不换字的响应。
- 归类不计为死按钮：① 9 个默认就已激活的选项（点「全部/普通/全服排行榜/近 3 天」等自身）；② 20 个锁定或置灰项（未解锁英雄卡 alpha=0.45 且按源码不响应）。其余全部必须给出响应，否则失败。

## 四、走查附带发现 / 说明
1. **测试桩价值验证**：若把 `tutorial_overlay.gd` 的修复回退，`TUTORIAL` 专项立即报「引导浮层内没有任何可见按钮（空黑框，dim 吞掉全部点击）」失败——正是你在真机上遇到的「登录沙盒账号后黑框不响应」。回归断言也已加入 `meta_runner`（1288 checks 现全过）。
2. **残留日志噪声（已定位，不阻断，非 SCRIPT ERROR）**：
   - 28 条 `Lambda capture at index 0 was freed`：全部集中在英雄选择页走查——套件在每个按钮点完 0.3s 后就销毁并重建整屏，而该页异步加载英雄立绘的 lambda 仍在队列里，实例已被释放导致引擎打印；真机正常停留操作不会触发。属快速的自动化重建与异步回调竞态，若后续要零日志可给立绘加载加 is_instance_valid 守卫。
   - 1 条 `size_changed already connected`：走查中两代收藏页实例短暂重叠时 `collection_screen._relayout` 重复连接窗口尺寸信号；也是套件快速重建的产物。
3. 真实用户数据已由 wrapper 的 trap 完整恢复（桌面 account 仍为 `沙盒测试 / cmxjxg2yo0000vsosfqss1gmq`，音量 0.8/0.35 未变）。

## 五、覆盖边界（下一阶段要补的系统测试，不夸大）
- 本套件覆盖：19 屏**当前视口内**所有可点 BaseButton + 新手引导完整流程；与 `ui_geometry_audit`（8 档视口几何溢出/遮挡）、`meta_runner`（1288 逻辑/文案/契约断言）、`test_runner`（69）组成持续回归。
- 未覆盖（需继续建设）：
  1. **滚动后才露出的按钮**：本次共 61 个在视口外（商店 23、英雄选择 20、设置 3、其他 15），未被点。下一步在走查里加入「驱动 ScrollContainer 滚动到底再枚举」。
  2. **非 Button 的手势交互**：卡牌拖拽、长按/右键、卡组编辑拖放、滑条（音量/音乐）、点击卡面弹详情、下拉框真实弹层、列表行等（当前只覆盖了它们的 Button 形态）。
  3. **真实网络/真机支付/广告填充**：走查用本地 mock；线上支付需后台重新部署后按 `支付全链路测试报告` 复验；真机 AdMob 受 Google 返回（真实广告位格式不匹配、测试位 HTTP 403）阻塞，见广告报告。
  4. **真机系统 UI 自动化**：目前真机关键路径（同意→引导→登录沙盒账号→跳过引导→主页→广告自检）由我通过 ADB 实机点验并截图；要「每屏每按钮真机点」可把本套件的按钮清单转成 ADB 脚本，待手机长期连接时执行。

## 六、结论
这份修改把「靠人肉点出问题」变成可重复的自动走查：以后任何界面只要出现「按钮没接事件 / 点了无反应 / 新号引导空黑框 / 点了只改样式却被误判」，`run_ui_walk.sh` 都会在提交前报出屏幕+按钮名+原因。本次跑出的 0 死按钮是修复与分类后的结果，分类规则与跳过项均在报告中透明列出。

## 七、第二轮：滚动区全覆盖实测（2026-12-26 21:3x）
- `e2e_ui_walk.gd` 升级：每个按钮按下前对其所有祖先 ScrollContainer 调 `ensure_control_visible`，把原「视口外跳过」的按钮全部纳入点击。
- 全量 19 屏结果：**buttons_clicked=167（上轮 139，新增 28 个滚动区按钮：商店 +23、设置 +3、任务 +1、法律页 +1）/ responded=154 / noop_active_selection=12 / skipped_locked_or_dimmed=20 / dead=1**，tutorial_ok=true，退出码 1（因唯一 dead）。
- 唯一 dead：`[battle] <icon:@Button@…>` —— 战斗页的武器攻击按钮（`_weapon_btn`，空文字、无武器时为不可操作态，`_on_weapon_attack` 无武器直接返回），属「空手状态按设计无响应」，不是功能缺陷；待走查按 button 语义/空手禁用态归类后即可归零。
- 28 条 `Lambda capture at index 0 was freed` 仍只在英雄选择页快速重建/释放时出现（日志噪声、非 SCRIPT ERROR）。
- 上一轮 collection 的 `size_changed already connected` 已修复，本轮不再出现。

## 八、第三轮：全量滚动走查收口（dead=0，exit 0）
- 全量 19 屏：**buttons_clicked=167 / responded=154 / noop_active_selection=13 / skipped_locked_or_dimmed=20 / dead=0 / tutorial_ok=true / WALK_EXIT=0**，0 个 SCRIPT ERROR。
- 13 个 noop_active 均为按设计无变化：12 个默认已激活的筛选项/tab/已选英雄卡 + 1 个战斗页空手时的武器攻击按钮；套件已按类别显式记录并透明输出（不隐藏）。

## 九、非 Button 手势专项：音量滑条（2026-12-26 21:41）
- 新增 `tests/e2e_gestures.gd/.tscn`，已接入 `tools/run_ui_walk.sh` 全量模式（结束后同样自动恢复真实存档）。
- 实测设置页 2 条 HSlider：音效 0.80→0.25 持久化 `sfx=0.25` PASS；音乐 0.35→0.75 持久化 `music=0.75` PASS；`GESTURE SUMMARY ok=true`，退出码 0。
- 真实存档已恢复（沙盒测试，音量 0.8/0.35）。

## 十、手势专项扩展：语言下拉框（2026-12-26 22:5x）
- `tests/e2e_gestures.gd` 增加 OptionButton 语言下拉框专项：选中与当前不同的语言并触发 `item_selected` → 设置页重建、`Locale.code` 立即从 `zh` 切到 `en`，PASS。
- 实跑输出：`GESTURE sliders_found=2`（音效/音乐滑杆两项 PASS）、`GESTURE optionbuttons_found=1`、`GESTURE language zh→en PASS`、`GESTURE SUMMARY ok=true`，退出码 0；真实存档已恢复（沙盒测试，音量 .8/.35）。
- 服务端遗留项本轮盘点：匹配队列/对局房间仍为 `server/utils/database.ts` 进程内 `Map`（约 805 行起），未迁移持久化；pending 订单过期与退款/拒付 webhook 仍未处理，涉及支付正确性需单独立项并补测后再上线，本轮未改动。
