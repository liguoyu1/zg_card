import 'dart:math';

import '../models/models.dart';
import 'ai_controller.dart' show AIDifficulty;

/// AI 的一个候选动作。
///
/// [kind] 只有三种，因为 AI 回合的实际执行入口就这三种
/// （见 game_screen.dart 的 _aiPlayCards / _aiAttack）。
sealed class AiAction {
  const AiAction(this.score);
  /// 这个动作在当前局面下的价值，越大越好。
  final double score;
}

class AiPlayCard extends AiAction {
  const AiPlayCard(this.card, super.score);
  final Card card;
}

class AiAttackMinion extends AiAction {
  const AiAttackMinion(this.attackerId, this.targetId, super.score);
  final String attackerId;
  final String targetId;
}

class AiAttackHero extends AiAction {
  const AiAttackHero(this.attackerId, super.score);
  final String attackerId;
}

/// 单回合 AI 决策器：纯函数，无副作用，不碰网络/UI。
///
/// 之所以抽成纯函数：AI 行为是最难靠肉眼验证的部分，
/// 只有能单测「相同局面 → 相同决策」，才敢说四档难度真的有差别。
class AiBrain {
  AiBrain({required this.skill, Random? random})
      : _random = random ?? Random();

  final AIDifficulty skill;
  final Random _random;

  // ───────────────────────── 出牌 ─────────────────────────

  /// 计算本回合的出牌顺序。
  ///
  /// [state] 为当前对局，[aiId] 为 AI 玩家 id。
  /// 返回按「应该出的先后顺序」排好的卡牌列表（可能少于可出牌数，
  /// 因为低档位会留牌不打）。
  List<Card> planPlayOrder(GameState state, String aiId) {
    final me = state.getCurrentPlayer(aiId);
    // 只考虑付得起的牌
    final affordable = me.hand.where((c) => c.cost <= me.mana).toList();
    if (affordable.isEmpty) return const [];

    // 斩杀优先：能直接结束比赛就结束，任何档位（除新手）都不该漏
    if (skill.seesLethal) {
      final lethal = _findLethalSequence(state, me, affordable);
      if (lethal != null) return lethal;
    }

    // 按单卡价值排序（价值 = 站场收益 + 关键词收益 - 费用机会成本）。
    // 价值为负的牌直接剔除：典型是「没有目标的伤害法术」——
    // 旧实现会把直伤法术空放到满血空场上，是 AI 看起来蠢的主要原因之一。
    final scored = affordable
        .map((c) => MapEntry(c, _cardValue(c, me, state.opponent)))
        .where((e) => e.value > 0)
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    // 低档位的「判断力差」表现为**顺序变差**，而不是少出牌。
    //
    // 这里曾经写成「从末尾砍掉 0~2 张」，结果简单档偶尔一张都不出，
    // 玩家看到的是 AI 整回合空过——那是坏了，不是变弱。
    // 正确的降级：仍然把牌出完，但可能先出价值低的牌。
    if (skill.mistakeChance > 0 &&
        scored.length >= 2 &&
        _random.nextDouble() < skill.mistakeChance) {
      // 交换相邻两张，让低价值牌提前。幅度与档位成正比。
      final i = _random.nextInt(scored.length - 1);
      final tmp = scored[i];
      scored[i] = scored[i + 1];
      scored[i + 1] = tmp;
    }

    return scored.map((e) => e.key).toList();
  }

  /// 单卡在当前局面下的价值。
  ///
  /// 关键点：法术在没有目标时价值为 0（避免 AI 空放法术），
  /// 嘲讽在对手场优时价值高（真的能救场），而不是固定加分。
  double _cardValue(Card c, Player me, Player opp) {
    var v = 0.0;

    if (c.isMinion) {
      // 站场价值：攻击+血量，但血量超过攻击时略降（纯肉盾不主动）
      v += c.attack * 1.0 + c.health * 0.9;
      if (c.hasTaunt) {
        // 对手场攻越高，嘲讽越值钱
        final oppPressure = opp.board.fold<int>(0, (s, e) => s + e.attack);
        v += 2.0 + oppPressure * 0.35;
      }
      if (c.hasCharge) v += 2.5; // 冲锋能立刻换掉东西
      if (c.hasBattlecry) v += 1.5;
      if (c.keywords.contains(Keyword.deathrattle)) v += 1.0;
    } else if (c.isSpell) {
      // 法术必须有意义的目标，否则不出（新手除外，见下方 mistake）
      if (!_spellHasValue(c, me, opp)) return -100;
      v += 3.0;
      if (c.keywords.contains(Keyword.battlecry)) v += 1.0;
    } else {
      v += 2.0; // 武器
    }

    // 费用效率：同价值下优先用便宜牌，把费用留给后面的动作
    v -= c.cost * 0.15;

    // 低档位会「看错」卡的价值：加入噪声，让它的选择偏离最优
    if (skill.mistakeChance > 0) {
      v += (_random.nextDouble() - 0.5) * 8.0 * skill.mistakeChance;
    }

    return v;
  }

  bool _spellHasValue(Card c, Player me, Player opp) {
    // 伤害类法术：对手场上有随从，或能直接斩杀对面英雄
    final dmg = _estimateSpellDamage(c);
    if (dmg > 0) {
      if (opp.board.isNotEmpty) return true;
      if (dmg >= opp.health + opp.armor) return true;
      return false;
    }
    // 增益/回复类：自己场上有随从，或自己血量偏低
    if (me.board.isNotEmpty) return true;
    if (me.health < 12) return true;
    return false;
  }

  int _estimateSpellDamage(Card c) {
    // 描述里出现「造成N点伤害」的粗略提取；拿不到就算 0
    final m = RegExp(r'造成\s*(\d+)\s*点伤害').firstMatch(c.description);
    if (m != null) return int.tryParse(m.group(1)!) ?? 0;
    final m2 = RegExp(r'Deal\s*(\d+)\s*damage', caseSensitive: false)
        .firstMatch(c.description);
    if (m2 != null) return int.tryParse(m2.group(1)!) ?? 0;
    return 0;
  }

  /// 尝试找出本回合的斩杀序列。
  ///
  /// 只在「场上随从 + 手牌直伤」总和能打穿对手时返回；
  /// 找的是**可行解**，不做完整搜索（卡池小，贪心足够）。
  List<Card>? _findLethalSequence(GameState state, Player me, List<Card> affordable) {
    final opp = state.opponent;
    final needed = opp.health + opp.armor;
    if (needed <= 0) return [];

    // 对手有嘲讽时无法直接打脸，除非能先解掉
    final hasTaunt = opp.board.any((c) => c.hasTaunt);
    if (hasTaunt) return null;

    // 场上随从的可攻击伤害总和
    var boardDmg = me.board
        .where((c) => c.canAttack)
        .fold<int>(0, (s, c) => s + c.attack);

    // 手牌里的直伤法术
    final directDamage = <Card>[];
    for (final c in affordable) {
      if (c.isSpell) {
        final d = _estimateSpellDamage(c);
        if (d > 0) directDamage.add(c);
      }
    }
    directDamage.sort((a, b) => _estimateSpellDamage(b).compareTo(_estimateSpellDamage(a)));

    final spellDmg =
        directDamage.fold<int>(0, (s, c) => s + _estimateSpellDamage(c));

    if (boardDmg + spellDmg < needed) return null;

    // 斩杀成立：先出伤害法术（随从攻击由 _aiAttack 自动打脸）
    return directDamage;
  }

  // ───────────────────────── 攻击 ─────────────────────────

  /// 决定某个攻击者应该攻击谁。
  ///
  /// 返回 null 表示「这回合不打」（高档位会为了留场而不做亏本交换）。
  AiAction? chooseAttack(GameState state, String aiId, Card attacker) {
    final me = state.getCurrentPlayer(aiId);
    final opp = state.opponent;

    final taunts = opp.board.where((c) => c.hasTaunt).toList();
    if (taunts.isNotEmpty) {
      // 有嘲讽必须打嘲讽；选打得死且代价最小的那个
      final best = _bestTauntTarget(attacker, taunts, me);
      return AiAttackMinion(attacker.id, best.id, 1.0);
    }

    final oppHeroHp = opp.health + opp.armor;

    // 斩杀：能打脸打死就直接打脸，所有看得懂的档位都会这么做
    if (skill.seesLethal && attacker.attack >= oppHeroHp) {
      return AiAttackHero(attacker.id, 100.0);
    }

    // 新手：随机打（但不会随到随从以外的地方，避免看起来像坏掉）
    if (!skill.tradesWell) {
      final candidates = <AiAction>[
        AiAttackHero(attacker.id, attacker.attack.toDouble()),
        ...opp.board.map((t) => AiAttackMinion(attacker.id, t.id, 0.5)),
      ];
      return candidates[_random.nextInt(candidates.length)];
    }

    // 会算交换：给每个目标打分，取最高
    final options = <AiAction>[];

    // 打脸：稳定伤害，但有被对手随从反打的隐性成本
    options.add(AiAttackHero(attacker.id, attacker.attack * 1.0));

    for (final target in opp.board) {
      final kills = attacker.attack >= target.health;
      final dies = target.attack >= attacker.health;
      final tradeValue = _minionValue(target) - (dies ? _minionValue(attacker) : 0);

      var score = 0.0;
      if (kills && !dies) {
        score = tradeValue + 6.0; // 白吃一个，非常赚
      } else if (kills && dies) {
        score = tradeValue + 1.0; // 平换，看谁更值钱
      } else if (!kills && dies) {
        score = -5.0; // 白送，除非有特殊理由否则不打
      } else {
        score = -1.0; // 互相掉血但都没死，一般不如打脸
      }

      // 高攻威胁优先处理（疼在身上的不是血量，是攻击）
      if (target.attack >= 4) score += 2.0;

      options.add(AiAttackMinion(attacker.id, target.id, score));
    }

    options.sort((a, b) => b.score.compareTo(a.score));
    final best = options.first;

    // 中低档位：即使算出好选择，也可能手滑选次优
    if (skill.mistakeChance > 0 && options.length > 1) {
      if (_random.nextDouble() < skill.mistakeChance) {
        return options[1 + _random.nextInt(options.length - 1)];
      }
    }

    // 高档位：明显亏本的交换不做（保留随从），除非能打脸且没有更好选择
    if (best.score < 0 && skill.plansAhead) {
      return null;
    }

    return best;
  }

  Card _bestTauntTarget(Card attacker, List<Card> taunts, Player me) {
    // 优先打能打死的，其次打攻击最高的
    final killable = taunts.where((t) => attacker.attack >= t.health).toList();
    final pool = killable.isNotEmpty ? killable : taunts;
    return pool.reduce((a, b) => a.attack > b.attack ? a : b);
  }

  double _minionValue(Card c) => c.attack * 1.0 + c.health * 0.9 + (c.hasTaunt ? 1.5 : 0);
}
