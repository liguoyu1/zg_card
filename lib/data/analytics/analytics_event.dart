/// 埋点事件名与参数名的唯一来源。
///
/// 命名约定：`名词_动词` 过去时（`battle_start` 用现在时表示开始，`battle_end`
/// 表示结束）。参数名用 snake_case，与 GA4 自定义维度一致。
///
/// 只记录**漏斗节点**，不记录每次点击。原则：一个事件要么能回答
/// 「玩家走到哪一步停了」，要么不该存在。
class Ev {
  Ev._();

  // ── 启动 / 加载 ──
  /// 网页开始加载（Dart 代码启动即上报，含 boot_ms 白屏时长代理）
  static const appBoot = 'app_boot';
  /// 首屏（主页）可交互
  static const homeReady = 'home_ready';

  // ── 首局漏斗 ──
  /// 点了「开始对战」
  static const battleStart = 'battle_start';
  /// 对局真正开打（进入牌桌首帧）
  static const battleBegin = 'battle_begin';
  /// 对局结束
  static const battleEnd = 'battle_end';

  // ── PK 匹配（冷启动最大流失点）──
  static const matchStart = 'match_start';
  static const matchFound = 'match_found';
  /// 无人可匹配，降级为 AI
  static const matchFallbackAi = 'match_fallback_ai';
  static const matchCancel = 'match_cancel';

  // ── 留存：关掉之后还愿意回来 ──
  static const dayReturn = 'day_return';

  /// 路由级页面浏览（参数 reason = 路径）
  static const pageView = 'page_view';
  /// 页面加载完成（index.html 上报，衡量白屏时长）
  static const webLoad = 'web_load';
  /// 加载 15 秒后仍未进入游戏（index.html 上报，衡量加载失败率）
  static const webStuck = 'web_stuck';

  // ── 引导 ──
  static const tutorialShow = 'tutorial_show';
  static const tutorialDone = 'tutorial_done';

  // ── 翻译缺口 ──
  /// 某次运行里出现了「查不到文案」的 key。
  /// 参数: keys(逗号拼接,最多10个) / count(总数) / locale(当前语言)。
  /// 有了它才能定位「玩家为什么看到 key 名」发生在哪种语言/哪个环境。
  static const l10nMiss = 'l10n_miss';
}

/// 事件参数名（常量集中，避免各处手写字符串漂移）
class P {
  P._();

  static const mode = 'mode';
  static const result = 'result';
  static const durationMs = 'duration_ms';
  static const waitMs = 'wait_ms';
  static const difficulty = 'difficulty';
  static const heroId = 'hero_id';
  static const oppHeroId = 'opp_hero_id';
  static const isGuest = 'is_guest';
  static const isOnline = 'is_online';
  static const day = 'day';
  static const bootMs = 'boot_ms';
  static const reason = 'reason';
  static const locale = 'locale';
  static const platform = 'platform';
}
