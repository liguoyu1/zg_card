import 'dart:math';

/// AI 难度档位：同时是**给玩家看的难度标签**，也是**AI 的行为参数**。
///
/// 只有这一套名字 —— 玩家在难度框里看到的「简单/普通/困难/极难」，
/// 与代码里的 [simple]/[normal]/[hard]/[abyss] 一一对应，没有中间层。
///
/// 每一档调整的都是**判断力**，不是属性：
/// - 不给 AI 加血、加攻、塞好牌；
/// - 只控制它「看不看得懂局面」和「犯不犯错」。
///
/// 原因：玩家能接受「对手很聪明」，不能接受「对手作弊」。
/// 加属性会被一眼看穿（同一个随从打我 5 血打别人 3 血），
/// 而判断力差异只会让玩家觉得「这个对手好像变强了」。
enum AIDifficulty {
  /// 简单
  simple(mistakeChance: 0.45, seesLethal: false, tradesWell: false, plansAhead: false),

  /// 普通
  normal(mistakeChance: 0.22, seesLethal: true, tradesWell: false, plansAhead: false),

  /// 困难
  hard(mistakeChance: 0.08, seesLethal: true, tradesWell: true, plansAhead: true),

  /// 极难
  abyss(mistakeChance: 0.00, seesLethal: true, tradesWell: true, plansAhead: true);

  const AIDifficulty({
    required this.mistakeChance,
    required this.seesLethal,
    required this.tradesWell,
    required this.plansAhead,
  });

  /// 犯错概率：以这个概率放弃最优解、改用次优解。
  ///
  /// 不是「随机出牌」—— 次优解仍然是一个合法且合理的动作，
  /// 只是不是当前局面最好的那个。纯随机会让玩家觉得 AI 坏了，
  /// 「差一点的好决策」才让人觉得是真人在思考。
  final double mistakeChance;

  /// 是否会主动计算「斩杀」（把对手血量直接打到 0）。
  final bool seesLethal;

  /// 是否会做有利交换（用低价值随从换高价值随从）。
  final bool tradesWell;

  /// 是否会保留费用/手牌为下一回合做准备，以及拒绝亏本交换。
  final bool plansAhead;

  /// 比当前档位弱一档（用于局内翻盘窗口，最低到 [simple]）。
  AIDifficulty get weaker =>
      this == simple ? simple : AIDifficulty.values[index - 1];

  /// 比当前档位强一档（用于阶段解锁上限，最高到 [abyss]）。
  AIDifficulty get stronger =>
      this == abyss ? abyss : AIDifficulty.values[index + 1];
}
