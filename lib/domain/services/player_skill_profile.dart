
/// 玩家能力画像：**只看决策质量，不看胜负**。
///
/// 为什么不用胜率：
/// 1. 胜率可以被故意输来操纵（想刷简单 AI 就故意连输几局）；
/// 2. 新手期胜率本来就低，用它调难度会把新手继续压到更低，形成死亡螺旋；
/// 3. 胜率里混入了运气（抽牌顺序），而抽牌运气与玩家能力无关。
///
/// 这里记录的四个指标都能在**单局内**观测到，与输赢无关：
/// - 费用利用率：每回合把多少可用费用花掉了
/// - 有利交换率：随从交换里「赚」的比例
/// - 空过回合率：明明能做事却什么都没做
/// - 平均回合数：打得多快
class PlayerSkillProfile {
  const PlayerSkillProfile({
    this.turns = 0,
    this.manaAvailable = 0,
    this.manaSpent = 0,
    this.tradesMade = 0,
    this.tradesWon = 0,
    this.idleTurns = 0,
    this.matchCount = 0,
  });

  /// 累计回合数（用于归一化）
  final int turns;

  /// 累计可用费用
  final int manaAvailable;

  /// 累计实际花费
  final int manaSpent;

  /// 做出过的随从交换次数
  final int tradesMade;

  /// 其中「赚了」的次数（换掉的目标价值 >= 自己损失）
  final int tradesWon;

  /// 明明有费用却没做任何事的回合数
  final int idleTurns;

  /// 已完成的对局数（含与 AI 的对局），用于分阶段
  final int matchCount;

  /// 费用利用率 0..1。低于 0.5 说明玩家还不懂「每回合花光费用」。
  double get manaEfficiency =>
      manaAvailable <= 0 ? 0 : (manaSpent / manaAvailable).clamp(0.0, 1.0);

  /// 有利交换率 0..1。样本太少时返回 0.5（中性），避免前几局被极端值带偏。
  double get tradeQuality {
    if (tradesMade < 3) return 0.5;
    return (tradesWon / tradesMade).clamp(0.0, 1.0);
  }

  /// 空过率 0..1。样本太少时返回 0。
  double get idleRate {
    if (turns < 3) return 0.0;
    return (idleTurns / turns).clamp(0.0, 1.0);
  }

  /// 综合能力分 0..100。
  ///
  /// 权重按「对胜负影响大小」分配：
  /// 费用利用率影响最大（新手最常见的错误就是费用没花完），
  /// 交换质量次之，空过率再次。
  double get abilityScore {
    final mana = manaEfficiency * 55; // 0..55
    final trade = tradeQuality * 30; // 0..30
    final idle = (1 - idleRate) * 15; // 0..15
    return (mana + trade + idle).clamp(0.0, 100.0);
  }

  /// 样本是否足够做决策。不足时用保守默认值（宁可让玩家打弱一点）。
  bool get hasEnoughSignal => turns >= 6 && matchCount >= 1;

  PlayerSkillProfile copyWith({
    int? turns,
    int? manaAvailable,
    int? manaSpent,
    int? tradesMade,
    int? tradesWon,
    int? idleTurns,
    int? matchCount,
  }) =>
      PlayerSkillProfile(
        turns: turns ?? this.turns,
        manaAvailable: manaAvailable ?? this.manaAvailable,
        manaSpent: manaSpent ?? this.manaSpent,
        tradesMade: tradesMade ?? this.tradesMade,
        tradesWon: tradesWon ?? this.tradesWon,
        idleTurns: idleTurns ?? this.idleTurns,
        matchCount: matchCount ?? this.matchCount,
      );

  Map<String, int> toStats() => {
        'skill.turns': turns,
        'skill.mana_available': manaAvailable,
        'skill.mana_spent': manaSpent,
        'skill.trades_made': tradesMade,
        'skill.trades_won': tradesWon,
        'skill.idle_turns': idleTurns,
        'skill.match_count': matchCount,
      };

  factory PlayerSkillProfile.fromStats(Map<String, int> stats) =>
      PlayerSkillProfile(
        turns: stats['skill.turns'] ?? 0,
        manaAvailable: stats['skill.mana_available'] ?? 0,
        manaSpent: stats['skill.mana_spent'] ?? 0,
        tradesMade: stats['skill.trades_made'] ?? 0,
        tradesWon: stats['skill.trades_won'] ?? 0,
        idleTurns: stats['skill.idle_turns'] ?? 0,
        matchCount: stats['skill.match_count'] ?? 0,
      );
}

/// 单回合的观测数据，由 game_screen 在玩家回合结束时提交。
class TurnObservation {
  const TurnObservation({
    required this.manaAvailable,
    required this.manaSpent,
    this.tradesMade = 0,
    this.tradesWon = 0,
  });

  final int manaAvailable;
  final int manaSpent;
  final int tradesMade;
  final int tradesWon;

  /// 本回合是否「空过」：有费用但一点没花，且没做交换。
  bool get isIdle => manaAvailable >= 2 && manaSpent == 0 && tradesMade == 0;
}
