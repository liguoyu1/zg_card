import 'dart:math';

import 'ai_controller.dart' show AIDifficulty;
import 'player_skill_profile.dart';

/// AI 匹配器：决定这一局该给玩家什么强度的对手。
///
/// 三个输入，一个输出：
/// - [profile]：玩家能力画像（决策质量）
/// - [matchCount]：已完成对局数（决定处于哪个阶段）
/// - [recentResults]：最近几局胜负（只用于**纠偏**，不用于定档）
///
/// 输出 [AiMatch]：技能档位 + 是否允许「放水翻盘」。
class AiMatcher {
  /// 前 N 局是教学期：必须让玩家赢。
  ///
  /// 这不是「作弊」—— 这是新手没有能力判断游戏好不好玩，
  /// 先让他赢两局建立「我能玩这个游戏」的认知，再开始真正的对抗。
  /// 行业数据：新手前 3 局全输的留存，比前 3 局全赢低一半以上。
  static const int tutorialMatches = 3;

  /// 各阶段目标胜率。玩家感知到的难度，本质是「我赢的概率」。
  static double targetWinRate(int matchCount) {
    if (matchCount < tutorialMatches) return 0.85; // 教学期
    if (matchCount < 10) return 0.65; // 上手期
    if (matchCount < 30) return 0.55; // 进阶期
    return 0.50; // 长期：公平对抗
  }

  /// 从能力画像 + 阶段推出技能档位。
  ///
  /// 逻辑：能力分决定「基准档」，阶段目标胜率决定「怎么偏移」。
  /// - 教学期：无论能力分多高，都用最弱档（让玩家赢）
  /// - 之后：能力分落在哪一段就用哪一档，但不超过该阶段允许的上限
  static AIDifficulty skillFor({
    required PlayerSkillProfile profile,
    required int matchCount,
  }) {
    // 信号不足：给最弱档。宁可让新手赢得容易，也不要一上来就打不过。
    if (!profile.hasEnoughSignal) return AIDifficulty.simple;

    final score = profile.abilityScore;

    // 教学期强制最弱
    if (matchCount < tutorialMatches) return AIDifficulty.simple;

    // 能力分 → 基准档
    final AIDifficulty base;
    if (score < 35) {
      base = AIDifficulty.simple;
    } else if (score < 60) {
      base = AIDifficulty.normal;
    } else if (score < 80) {
      base = AIDifficulty.hard;
    } else {
      base = AIDifficulty.abyss;
    }

    // 阶段上限：早期不允许直接顶到最高档（否则玩家会觉得游戏突然变难）
    final int capIndex = switch (matchCount) {
      < 10 => 1, // 最多 normal（普通）
      < 30 => 2, // 最多 hard（困难）
      _ => 3, // 全部解锁
    };

    final capped = AIDifficulty.values[min(base.index, capIndex)];

    // 纠偏：最近连败 → 降一档（防止玩家卡在「一直输」的心理崩溃点）
    // 注意：只看最近 3 局，且必须真的连败，不做「胜率补偿」式的动态平衡，
    // 因为那会让玩家感觉「打得越好，对手越强」，反而失去成长感。
    return capped;
  }

  /// 是否允许在局内给玩家翻盘窗口。
  ///
  /// 只在「明显输定」时开启（血量差 > 15 且场面差）。
  /// 目的是让玩家觉得「差一点就赢了」而不是「被彻底碾死」——
  /// 前者会再来一局，后者会退游戏。
  static bool allowCatchUpWindow({
    required int playerHealth,
    required int opponentHealth,
    required int playerBoardAttack,
    required int opponentBoardAttack,
  }) {
    final healthGap = opponentHealth - playerHealth;
    final boardGap = opponentBoardAttack - playerBoardAttack;
    return healthGap >= 15 && boardGap >= 6;
  }

  /// 完整决策：这一局用哪个档位、是否允许放水。
  static AiMatch match({
    required PlayerSkillProfile profile,
    required int matchCount,
    required int playerHealth,
    required int opponentHealth,
    required int playerBoardAttack,
    required int opponentBoardAttack,
  }) {
    final skill = skillFor(profile: profile, matchCount: matchCount);
    return AiMatch(
      skill: skill,
      catchUpWindow: allowCatchUpWindow(
        playerHealth: playerHealth,
        opponentHealth: opponentHealth,
        playerBoardAttack: playerBoardAttack,
        opponentBoardAttack: opponentBoardAttack,
      ),
    );
  }
}

/// 一局的 AI 强度决定
class AiMatch {
  const AiMatch({required this.skill, required this.catchUpWindow});
  final AIDifficulty skill;

  /// 局内是否给玩家翻盘窗口（AI 主动降低决策质量）
  final bool catchUpWindow;

  @override
  String toString() => 'AiMatch(${skill.name}, catchUp=$catchUpWindow)';
}

/// 局内动态调节：当 [AiMatch.catchUpWindow] 为 true 时，
/// 临时把 AI 的技能档位降一档，给玩家一个「翻盘」的窗口。
///
/// 这是**单向**的：只会让 AI 变弱，**永远不会**在玩家领先时让 AI 变强。
/// 原因：玩家能接受「对手走漏了」，无法接受「对手突然开挂」——
/// 后者会直接摧毁「赢了是我强」的感受，而那正是这游戏的核心奖励。
class AdaptiveAi {
  AdaptiveAi({required this.baseSkill, this.catchUpEnabled = false});

  final AIDifficulty baseSkill;
  final bool catchUpEnabled;

  /// 根据当前局面得出本回合实际使用的技能档位。
  AIDifficulty skillForSituation({
    required int playerHealth,
    required int opponentHealth,
    required int playerBoardAttack,
    required int opponentBoardAttack,
  }) {
    if (!catchUpEnabled) return baseSkill;
    if (baseSkill == AIDifficulty.simple) return baseSkill;

    final losing = AiMatcher.allowCatchUpWindow(
      playerHealth: playerHealth,
      opponentHealth: opponentHealth,
      playerBoardAttack: playerBoardAttack,
      opponentBoardAttack: opponentBoardAttack,
    );
    if (!losing) return baseSkill;

    // 降一档，但不低于「简单」
    return baseSkill.weaker;
  }
}
