import 'package:warring_states_card/domain/models/hero.dart' as hero;
import 'package:warring_states_card/domain/models/mission_context.dart';
import 'package:warring_states_card/domain/services/services.dart';

/// Args container for passing GameScreen params through GoRouter's `extra`.
class GameScreenArgs {

  const GameScreenArgs({
    required this.playerId,
    required this.playerHero,
    this.difficulty = AIDifficulty.normal,
    this.missionContext,
    this.runHp,
    this.opponentHero,
    this.isOnline = false,
    this.isHost = false,
    this.isPkFlow = false,
    this.matchId,
    this.oppId,
  });
  final String playerId;
  final hero.Hero playerHero;
  final AIDifficulty difficulty;
  final MissionContext? missionContext;
  final int? runHp;
  final hero.Hero? opponentHero;
  final bool isOnline;
  final bool isHost;

  /// 本局是否经「PK 匹配」进入（含没匹配到真人、降级成 AI 的情况）。
  ///
  /// 与 [isOnline] 分开：降级局故意用单机引擎跑（playerId=player_1，
  /// 不计 PK 胜场榜），但仍是从匹配页进来的，玩家感知上就是 PK。
  /// 中途退出的冷却惩罚按这个标记算。
  final bool isPkFlow;
  final String? matchId;
  final String? oppId;
}
