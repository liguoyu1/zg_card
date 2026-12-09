/// PK 匹配的降级策略（纯逻辑，无 UI / 无网络，方便单测）。
///
/// 背景：冷启动期在线人数接近 0，真人匹配在 20 秒后必然超时，玩家看到
/// 「暂时没有匹配到对手」后基本不会再点第二次 —— 这是最确定的一条流失。
///
/// 策略：**先给真人一个短窗口，然后静默降级为 AI**，全程不打断玩家的
/// 「我在打 PK」的预期。理由：
/// - 玩家来 PK 买的是「和对手对抗」的体验，不是「和真人打过」这个事实；
/// - 真人窗口太长会把「匹配中」变成负体验，太短又会错过偶遇真人；
/// - 降级发生在界面内部，不弹窗、不要求二次确认（任何确认框都是又一次流失点）。
///
/// 注意：降级后的对局**不计入 PK 胜场榜**，避免刷 AI 冒充联机战绩。
library;

/// 匹配阶段
enum MatchPhase {
  /// 正在等真人
  searchingReal,

  /// 已降级为 AI 对局（界面继续显示「匹配中」，但不再等待）
  fallbackAi,
}

class MatchPolicy {
  MatchPolicy._();

  /// 等真人的时长。3 秒是取舍：
  /// - 短于 3 秒：偶发真人也接不住，且像「根本没匹配」；
  /// - 长于 5 秒：玩家开始怀疑网络，切走。
  static const Duration realOpponentWindow = Duration(seconds: 3);

  /// 轮询间隔。比原来的 2 秒更密，保证 3 秒窗口内至少能探一次。
  static const Duration pollInterval = Duration(milliseconds: 1200);

  /// 降级后 AI 的难度。用「普通」而不是「简单」：
  /// 简单 AI 会让玩家觉得 PK 很水，反而伤害对游戏的判断；
  /// 普通难度下赢一局有胜任感，输一局也能归因于自己的决策。
  static const String fallbackDifficulty = 'normal';

  /// 根据已耗时判断当前应处于哪个阶段。
  ///
  /// [elapsed] 从点击开始匹配算起。返回 [MatchPhase.fallbackAi] 时，
  /// 调用方应停止等待真人、立即以 AI 开局。
  static MatchPhase phaseFor(Duration elapsed) =>
      elapsed >= realOpponentWindow ? MatchPhase.fallbackAi : MatchPhase.searchingReal;

  /// 剩余可等待毫秒（用于进度提示，0 表示已应降级）。
  static int remainingMs(Duration elapsed) {
    final left = realOpponentWindow - elapsed;
    return left.isNegative ? 0 : left.inMilliseconds;
  }

  /// 降级后展示给玩家的文案键。
  ///
  /// 刻意**不**直接写「找不到玩家，给你个 AI」，而是「找到对手了」——
  /// 降级是为了保住体验，不是为了向玩家坦白基础设施不足。
  /// 对局结束时在结算处轻描淡写地标注为训练赛即可（见 [isRanked]）。
  static const String matchedCopy = 'matchmaking.matched';

  /// 降级对局是否计入 PK 排名。**必须为 false**：
  /// 否则玩家可以反复触发降级刷 AI 冲榜，榜单立刻失去意义。
  static bool isRanked({required bool fallbackAi}) => !fallbackAi;
}
