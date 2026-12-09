import 'package:flutter_test/flutter_test.dart';
import 'package:warring_states_card/domain/models/models.dart';
import 'package:warring_states_card/domain/services/card_data_provider.dart';
import 'package:warring_states_card/domain/services/hero_data_provider.dart';
import 'package:warring_states_card/domain/services/spell_system.dart';

/// 「背水一战」B015：使一个受伤的友方随从获得 +4/+4。
///
/// 这张卡有两个容易一起出错的点，所以单独锁死：
/// 1. 面板确实 +4/+4（不是 +4/+0 或只加攻）
/// 2. 前置条件「必须有受伤的友方随从」——满血时应该打不出去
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

/// 造一个「已受伤」的随从：当前血量低于上限。
/// Card 是不可变对象，必须走 copyWith，不能直接赋值。
Card _wounded(String id, {int attack = 3, int maxHealth = 5, int health = 2}) =>
    _minion(id, attack: attack, health: maxHealth).copyWith(health: health);

Card get _b015 => CardDataProvider.getAllCards().firstWhere((c) => c.id == 'B015');

/// 构造一个玩家 1 有若干友方随从的局面。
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
  test('B015 背水一战：受伤友方随从获得 +4/+4', () {
    final wounded = _wounded('FR1', health: 2); // 3/2，掉了 3 血
    final s = _state([wounded]);

    final after = SpellSystem.executeSpell(s, 'player_1', _b015, 'FR1');
    final target = after.player1.board.firstWhere((c) => c.id == 'FR1');

    expect(target.attack, 3 + 4, reason: '攻击力应 +4');
    expect(target.health, 2 + 4, reason: '生命值应 +4');
    // maxHealth 同步抬升，否则下回合会被「治疗」回原值
    expect(target.maxHealth, 5 + 4, reason: '生命上限也要 +4');
  });

  test('B015 背水一战：满血随从不能被选为目标', () {
    final healthy = _minion('FR1'); // 3/5 满血
    final s = _state([healthy]);

    expect(
      SpellSystem.canPlay(s, s.player1, _b015),
      isFalse,
      reason: '没有受伤随从时这张卡应该打不出去',
    );
  });

  test('B015 背水一战：有受伤随从时才可以打出', () {
    final wounded = _wounded('FR1', health: 1);
    final s = _state([wounded]);

    expect(
      SpellSystem.canPlay(s, s.player1, _b015),
      isTrue,
      reason: '存在受伤友方随从时应可打出',
    );
  });

  test('B015 背水一战：只打受伤的那一个，满血的不受影响', () {
    final wounded = _wounded('FR1', health: 2);
    final healthy = _minion('FR2');
    final s = _state([wounded, healthy]);

    final after = SpellSystem.executeSpell(s, 'player_1', _b015, 'FR1');
    final w = after.player1.board.firstWhere((c) => c.id == 'FR1');
    final h = after.player1.board.firstWhere((c) => c.id == 'FR2');

    expect(w.attack, 7);
    expect(w.health, 6);
    expect(h.attack, 3, reason: '未选中的满血随从不应被加强');
    expect(h.health, 5, reason: '未选中的满血随从不应被加强');
  });
}
