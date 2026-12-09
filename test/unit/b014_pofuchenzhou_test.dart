import 'package:flutter_test/flutter_test.dart';
import 'package:warring_states_card/domain/models/models.dart';
import 'package:warring_states_card/domain/services/card_data_provider.dart';
import 'package:warring_states_card/domain/services/game_rules.dart';
import 'package:warring_states_card/domain/services/hero_data_provider.dart';
import 'package:warring_states_card/domain/services/spell_system.dart';

/// 「破釜沉舟」B014：使所有友方随从获得 +2/+2，下回合开始时全部死亡。
///
/// 这张卡有两个必检的点：
/// 1. 面板 +2/+2 必须真的加上（否则就是「只死不加」的纯亏卡）
/// 2. 下回合开始时这些随从确实全部消失
Card _minion(String id, {int attack = 3, int health = 5}) => Card(
      id: id,
      name: id,
      type: CardType.minion,
      cost: 2,
      attack: attack,
      health: health,
      maxHealth: health,
      description: '',
      owner: CardOwner.neutral,
      rarity: Rarity.common,
    );

Card get _b014 => CardDataProvider.getAllCards().firstWhere((c) => c.id == 'B014');

GameState _state(List<Card> board) {
  final deck = List.generate(6, (i) => _minion('D$i'));
  return GameState(
    player1: Player(
      id: 'player_1',
      hero: HeroDataProvider.getHeroById('H_B001')!,
      health: 30,
      mana: 10,
      maxMana: 10,
      board: List.of(board),
      deck: deck,
      hand: const [],
    ),
    player2: Player(
      id: 'ai_x',
      hero: HeroDataProvider.getHeroById('H_F001')!,
      health: 30,
      board: [_minion('EN1')],
      deck: deck,
      hand: const [],
    ),
    activePlayerId: 'player_1',
  );
}

void main() {
  test('B014 破釜沉舟：所有友方随从获得 +2/+2', () {
    final s = _state([_minion('FR1'), _minion('FR2')]);

    final after = SpellSystem.executeSpell(s, 'player_1', _b014, null);

    for (final id in ['FR1', 'FR2']) {
      final c = after.player1.board.firstWhere((x) => x.id == id);
      expect(c.attack, 3 + 2, reason: '$id 攻击力应 +2（卡面描述）');
      expect(c.health, 5 + 2, reason: '$id 生命值应 +2（卡面描述）');
      expect(c.maxHealth, 5 + 2, reason: '$id 生命上限也应 +2');
    }
  });

  test('B014 破釜沉舟：下回合开始时随从全部死亡', () {
    final s = _state([_minion('FR1'), _minion('FR2')]);

    final cast = SpellSystem.executeSpell(s, 'player_1', _b014, null);
    expect(cast.player1.pendingDeathIds, containsAll(['FR1', 'FR2']),
        reason: '施放后应把全排标记为待死亡');

    final nextTurn = TurnService().startTurn(cast, 'player_1');
    final alive = nextTurn.player1.board.map((c) => c.id).toList();
    expect(alive, isEmpty, reason: '下回合开始时这些随从应全部死亡');
  });

  test('B014 破釜沉舟：敌方随从不受影响', () {
    final s = _state([_minion('FR1')]);

    final after = SpellSystem.executeSpell(s, 'player_1', _b014, null);
    final enemy = after.player2.board.firstWhere((c) => c.id == 'EN1');

    expect(enemy.attack, 3, reason: '敌方随从不应被加强');
    expect(enemy.health, 5, reason: '敌方随从不应被加强');
    expect(after.player2.pendingDeathIds, isEmpty,
        reason: '敌方随从不应被标记死亡');
  });
}
