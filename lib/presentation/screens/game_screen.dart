import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import '../../domain/models/hero.dart' as hero;
import '../../domain/models/card.dart' as domain;
import '../../domain/models/player.dart';
import '../../domain/models/game_state.dart';
import '../../domain/services/abandon_penalty.dart';
import '../../domain/services/services.dart';
import '../../data/balance_service.dart';
import '../../presentation/providers/online_game_provider.dart';
import '../../domain/services/balance_sync_service.dart';
import '../../domain/services/spell_system.dart';
import '../../domain/services/ai_brain.dart';
import '../../domain/services/ai_matcher.dart';
import '../../domain/services/player_skill_profile.dart';
import '../../domain/services/ad_service.dart';
import '../../domain/services/ad_service_factory.dart';
import '../../shared/widgets/queued_asset_image.dart';
import '../../domain/services/achievement_service.dart';
import '../../domain/services/card_data_provider.dart';
import '../../domain/models/quest.dart';
import '../../core/audio/audio_manager.dart';
import '../providers/game_provider.dart';
import '../widgets/widgets.dart';
import '../widgets/impact_fx.dart';
import '../widgets/discover_dialog.dart';
import '../../domain/models/mission_context.dart';
import '../../domain/models/roguelite_run.dart';
import '../../l10n/locale_service.dart';
import '../../data/persistence/save_manager.dart';
import '../../data/card_image_service.dart';

import '../../core/theme/app_theme.dart';
import '../widgets/theme_widgets.dart';
import '../../data/analytics/analytics.dart';
import '../../data/analytics/analytics_event.dart';

/// 游戏主界面 - 战国卡牌游戏对战屏幕
enum _InteractionMode { none, attackTargeting, heroPowerTargeting, spellTargeting }

/// 属性增益飘字：上浮 + 放大 + 淡出
class _StatBuffFx extends StatefulWidget {
  const _StatBuffFx({required this.text, this.positive = true});
  final String text;
  final bool positive;

  @override
  State<_StatBuffFx> createState() => _StatBuffFxState();
}

class _StatBuffFxState extends State<_StatBuffFx>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.positive
        ? const Color(0xFF5BE08A)
        : const Color(0xFFFF5A3C);
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          final t = Curves.easeOutCubic.transform(_c.value);
          final fade = t < 0.75 ? 1.0 : (1 - (t - 0.75) / 0.25);
          return Transform.translate(
            offset: Offset(0, -26 * t),
            child: Transform.scale(
              scale: 0.7 + 0.5 * Curves.easeOutBack.transform(t.clamp(0.0, 0.6)),
              child: Opacity(
                opacity: fade.clamp(0.0, 1.0),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(150),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: color, width: 1.6),
                    boxShadow: [
                      BoxShadow(color: color.withAlpha(140), blurRadius: 12),
                    ],
                  ),
                  child: Text(
                    widget.text,
                    style: TextStyle(
                      color: color,
                      fontSize: 20,
                      height: 1.1,
                      fontWeight: FontWeight.w900,
                      shadows: const [
                        Shadow(color: Colors.black, blurRadius: 4),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 命中特效条目
class _ImpactEntry {
  _ImpactEntry(this.id, this.kind, this.rect);
  final String id;
  final ImpactKind kind;
  final Rect rect;
}

/// 伤害数字条目
class _DamageEntry {
  final String cardId;
  final int value;
  final DamageIndicatorState type;
  /// 触发时目标在屏幕上的位置（null 时回落屏幕中央）
  final Rect? rect;
  _DamageEntry(this.cardId, this.value, this.type, [this.rect]);
}

/// 属性增益/减益飘字（+2/+2、获得嘲讽…）
class _BuffEntry {
  _BuffEntry(this.id, this.text, this.rect, {this.positive = true});
  final String id;
  final String text;
  final Rect rect;
  final bool positive;
}

class GameScreen extends ConsumerStatefulWidget {
  final String playerId;
  final hero.Hero playerHero;
  final AIDifficulty difficulty;
  final MissionContext? missionContext;
  final int? runHp; // Roguelite: 继承的HP
  final hero.Hero? opponentHero; // Roguelite: 指定对手
  final bool isOnline;
  final bool isHost;
  /// 是否经 PK 匹配进入（含降级成 AI 的对局），决定中途退出是否要冷却
  final bool isPkFlow;
  final String? matchId;
  final String? oppId;

  const GameScreen({
    super.key,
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

  @override
  ConsumerState<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends ConsumerState<GameScreen>
    with TickerProviderStateMixin {
  // 战国主题颜色常量

  // 状态
  domain.Card? _selectedMinion;
  _InteractionMode _interactionMode = _InteractionMode.none;
  domain.Card? _pendingSpell;
  List<String> _spellTargetIds = const [];
  Map<String, int> _lastBoardHealths = {};
  bool _isPlayerTurn = true;
  bool _wasMyTurn = false; // 联机回合切换检测
  int _turnTimeRemaining = 20;
  int? _timerStartTime;
  final Set<String> _attackingCardIds = {};
  /// 伤害数字条目
  final List<_DamageEntry> _damageEntries = [];
  /// 战斗日志
  final List<String> _battleLog = [];
  /// 施法/效果浮动文字（如 "空城计!"）
  final List<String> _floatingTexts = [];
  /// AI 暂停标记
  bool _aiPaused = false;
  final DateTime _gameStartTime = DateTime.now();

  /// 本局的 AI 强度调节器。
  /// baseSkill 由难度档位决定，catchUpEnabled 由 AiMatcher 判断是否给翻盘窗口。
  late final AdaptiveAi _adaptiveAi = AdaptiveAi(
    baseSkill: widget.difficulty,
    catchUpEnabled: !widget.isOnline,
  );

  /// 玩家本回合的观测数据（用于累积能力画像）
  int _turnTradesMade = 0;
  int _turnTradesWon = 0;
  int _turnManaAtStart = 0;
  int _totalDamageDealt = 0;
  bool _gameEndProcessed = false; // 防止重复处理
  /// 本局是否已上报 gameplayStart（离开时据此补 gameplayStop）
  bool _adGameplayActive = false;
  String? _rewardCardName; // 战后奖励卡牌名称
  domain.Rarity? _rewardCardRarity;
  int _rewardGold = 0;
  bool _showBattleLog = false;
  /// 死亡动画队列 (卡ID → 卡牌数据, 延迟400ms后清除)
  final Map<String, domain.Card> _dyingCards = {};
  /// AI 回合阶段文字
  String _aiPhaseText = LocaleService.I.t('game.opponent_turn');
  /// 「发现」三选一处理中（防止重复弹窗）
  bool _discoverHandling = false;
  /// 战场准备门控
  bool _battlePreparing = true;
  double _battlePrepProgress = 0;

  /// 命中特效：按卡/英雄 id 取屏幕位置，需要 GlobalKey
  final Map<String, GlobalKey> _fxKeys = {};
  final List<_ImpactEntry> _impacts = [];
  final List<_BuffEntry> _buffs = [];
  /// 受击屏幕震动
  late final AnimationController _shakeCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  late final Animation<double> _shakeOffset = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: -7.0), weight: 1),
    TweenSequenceItem(tween: Tween(begin: -7.0, end: 6.0), weight: 2),
    TweenSequenceItem(tween: Tween(begin: 6.0, end: -3.0), weight: 2),
    TweenSequenceItem(tween: Tween(begin: -3.0, end: 0.0), weight: 1),
  ]).animate(CurvedAnimation(parent: _shakeCtrl, curve: Curves.easeOut));

  @override
  void initState() {
    super.initState();
    if (widget.isOnline) {
      // host 恒为 player1 先手，其首回合由 _initializeGame 直接启动，
      // 故初始即视为"在我的回合"，避免监听器误触发重复 startTurn。
      _wasMyTurn = widget.isHost;
      // 联机回合切换检测：监听 aiGameProvider 状态变化。
      ref.listenManual<GameState?>(aiGameProvider, (prev, cur) {
        _onOnlineStateChanged(prev, cur);
      });
    }
    // 开局前不再弹插屏广告。
    //
    // 原来的实现是在牌桌初始化前调 showInterstitialAd()，而 Web 端的「插屏」
    // 落地方式是 Adsterra Smart Link = `window.open(新标签页)`。后果：
    //   1. 玩家点「开始对战」→ 游戏标签页立刻失焦跳到广告页，体感等同被劫持；
    //   2. 浏览器把非直接用户手势的 window.open 判为弹窗直接拦截，
    //      代码里那句「通常被浏览器判为非用户手势而拦截」就是自认命中率极低；
    //   3. 真正想玩的人在这一步流失，不想玩的人看到广告也不会留下。
    // 净收益为负，故移除。战后「翻倍金币」激励位（ad_gold_bonus）保留：
    // 那是玩家主动点、有明确回报的，不打断对局节奏。
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _initializeGame();
      // 牌桌真正可玩：battle_start(点按钮) → battle_begin(进入牌桌) 的差值
      // 反映初始化耗时，是首局流失的观察指标。
      Analytics.log(Ev.battleBegin, {
        P.mode: widget.isOnline ? 'online' : 'solo',
        P.isOnline: widget.isOnline,
        P.heroId: widget.playerHero.id,
        // AI 难度：用来验证「自适应匹配」是否真的给新手发了简单难度。
        // 不带这个参数，后台只能看到一堆 unknown，等于没法验证。
        P.difficulty: widget.difficulty.name,
      });
      getAdService().gameplayStart();
      _adGameplayActive = true;
      // 延迟启动 BGM（等音频引擎就绪）
      Future.delayed(const Duration(seconds: 1), () {
        AudioManager.I.playBGM('bgm.mp3');
      });
    });
    // 启动回合计时器（每秒刷新）
    _startTimerLoop();
  }

  /// 联机状态变化处理：检测本地玩家回合开始（对端 end_turn → activePlayerId 变回 myId）。
  void _onOnlineStateChanged(GameState? prev, GameState? cur) {
    if (!mounted || !widget.isOnline) return;
    if (cur == null) return;
    if (cur.phase == GamePhase.ended) return; // 结束由 build 的 isEnded 分支处理
    final myTurnNow = cur.activePlayerId == widget.playerId;
    if (myTurnNow && !_wasMyTurn) {
      _startMyTurn();
    }
    _wasMyTurn = myTurnNow;
  }

  /// 本地玩家回合开始：启动回合引擎并恢复交互。
  void _startMyTurn() {
    if (!mounted || _wasMyTurn) return; // 防重复启动
    _wasMyTurn = true; // 先置位再启动引擎，避免 listener 重入再次触发
    ref.read(aiGameProvider.notifier).startTurn(widget.playerId);
    _beginTurnTracking();
    AudioManager.I.manaCrystal();
    setState(() {
      _isPlayerTurn = true;
    });
    _startTurnTimer();
  }

  void _startTimerLoop() {
    Future.doWhile(() async {
      await Future.delayed(const Duration(seconds: 1));
      if (!mounted) return false;
      _updateTimer();
      return true;
    });
  }

  /// 闪烁卡牌以提供视觉反馈（加到攻击动画集，0.3秒后移除）
  void _flashCard(String cardId) {
    setState(() => _attackingCardIds.add(cardId));
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) {
        setState(() => _attackingCardIds.remove(cardId));
      }
    });
  }

  /// 显示伤害数字（同时在该位置抛出命中特效）
  void _showDamage(String cardId, int value, DamageIndicatorState type) {
    if (!mounted) return;
    _spawnImpact(
      cardId,
      switch (type) {
        DamageIndicatorState.damage => ImpactKind.damage,
        DamageIndicatorState.heal => ImpactKind.heal,
        DamageIndicatorState.armor => ImpactKind.spell,
      },
    );
    if (cardId.startsWith('hero_') && type == DamageIndicatorState.damage) {
      _shake(value);
    }
    setState(() => _damageEntries.add(
          _DamageEntry(cardId, value, type, _rectOf(cardId)),
        ));
    Future.delayed(const Duration(milliseconds: 800), () {
      if (mounted) {
        setState(() => _damageEntries.removeWhere((e) => e.cardId == cardId && e.value == value));
      }
    });
  }

  GlobalKey _fxKeyFor(String id) => _fxKeys.putIfAbsent(id, () => GlobalKey());

  /// 目标当前的屏幕矩形（找不到时返回 null）
  Rect? _rectOf(String id) {
    final ro = _fxKeys[id]?.currentContext?.findRenderObject();
    if (ro is! RenderBox || !ro.hasSize) return null;
    final o = ro.localToGlobal(Offset.zero);
    return Rect.fromLTWH(o.dx, o.dy, ro.size.width, ro.size.height);
  }

  /// 属性变化飘字（增益绿色 / 减益红色）
  void _showStatBuff(String cardId, String text, {bool positive = true}) {
    final rect = _rectOf(cardId);
    if (rect == null || !mounted) return;
    final e = _BuffEntry('$cardId#${DateTime.now().microsecondsSinceEpoch}', text, rect, positive: positive);
    setState(() => _buffs.add(e));
    Future.delayed(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => _buffs.removeWhere((x) => x.id == e.id));
    });
  }

  /// 同一目标 250ms 内只抛一次，避免「伤害数字 + 状态 diff」重复出特效
  final Map<String, int> _lastImpactAt = {};

  /// 在目标当前屏幕位置抛一次命中特效
  void _spawnImpact(String targetId, ImpactKind kind) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = _lastImpactAt[targetId] ?? 0;
    if (now - last < 250) return;
    _lastImpactAt[targetId] = now;
    final ctx = _fxKeys[targetId]?.currentContext;
    final ro = ctx?.findRenderObject();
    if (ro is! RenderBox || !ro.hasSize) return;
    final origin = ro.localToGlobal(Offset.zero);
    final rect = Rect.fromLTWH(origin.dx, origin.dy, ro.size.width, ro.size.height);
    final entry = _ImpactEntry('$targetId#${DateTime.now().microsecondsSinceEpoch}', kind, rect);
    setState(() => _impacts.add(entry));
    Future.delayed(const Duration(milliseconds: 420), () {
      if (mounted) setState(() => _impacts.removeWhere((e) => e.id == entry.id));
    });
  }

  /// 受击屏幕震动（伤害越大越明显）
  void _shake(int damage) {
    if (damage <= 0) return;
    _shakeCtrl.forward(from: 0);
  }

  /// 命中特效覆盖层
  List<Widget> _buildImpactOverlays() {
    if (_impacts.isEmpty) return [];
    return [
      for (final e in _impacts)
        Positioned(
          left: e.rect.center.dx - 36,
          top: e.rect.center.dy - 36,
          child: ImpactFx(
            kind: e.kind,
            size: e.rect.width.clamp(120.0, 190.0),
            slashAngle: e.kind == ImpactKind.damage ? -0.6 : 0.5,
          ),
        ),
    ];
  }

  void _startTurnTimer() {
    _turnTimeRemaining = 20;
    _timerStartTime = DateTime.now().millisecondsSinceEpoch;
  }

  /// 显示错误提示（非法操作反馈）
  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: AppTheme.parchment)),
        backgroundColor: Colors.red.withAlpha(190),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.only(bottom: 100, left: 20, right: 20),
      ),
    );
  }

  void _triggerAttackAnimation(String attackerId, String targetId) {
    setState(() {
      _attackingCardIds.add(attackerId);
      _attackingCardIds.add(targetId);
    });
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) {
        setState(() {
          _attackingCardIds.remove(attackerId);
          _attackingCardIds.remove(targetId);
        });
      }
    });
  }

  void _updateTimer() {
    if (!mounted || !_isPlayerTurn || _timerStartTime == null) return;
    final elapsed = (DateTime.now().millisecondsSinceEpoch - _timerStartTime!) ~/ 1000;
    final remaining = 20 - elapsed;
    if (remaining <= 0) {
      // 超时自动结束回合
      _endTurn();
      return;
    }
    if (remaining != _turnTimeRemaining && mounted) {
      setState(() => _turnTimeRemaining = remaining);
    }
  }

  /// 显示施法/效果浮动文字（飘升淡出）
  void _showFloatingText(String text) {
    if (!mounted) return;
    setState(() => _floatingTexts.add(text));
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _floatingTexts.remove(text));
    });
  }

  /// 对比出牌/英雄技能前后的状态，可视化生命/护甲变化、随从死亡与召唤
  void _visualizeStateChange(GameState? prev, GameState? next) {
    if (!mounted || prev == null || next == null) return;
    final pid = widget.playerId;
    _diffPlayer(prev.getCurrentPlayer(pid), next.getCurrentPlayer(pid));
    final prevOpp = prev.player1.id == pid ? prev.player2 : prev.player1;
    final nextOpp = next.player1.id == pid ? next.player2 : next.player1;
    // 出牌/技能造成的对手伤害计入英雄总伤害（法术/英雄技能/亡语）
    final oppLoss = prevOpp.health - nextOpp.health;
    if (oppLoss > 0) _totalDamageDealt += oppLoss;
    _diffPlayer(prevOpp, nextOpp);
  }

  /// 对比单个玩家前后状态，输出伤害/治疗/护甲数字与死亡/召唤动画
  void _diffPlayer(Player prevP, Player nextP) {
    final heroId = 'hero_${prevP.id}';
    if (prevP.health > nextP.health) {
      _showDamage(heroId, prevP.health - nextP.health, DamageIndicatorState.damage);
    } else if (prevP.health < nextP.health) {
      _showDamage(heroId, nextP.health - prevP.health, DamageIndicatorState.heal);
    }
    if (prevP.armor != nextP.armor) {
      _showDamage(heroId, (nextP.armor - prevP.armor).abs(), DamageIndicatorState.armor);
    }
    final prevMap = {for (final c in prevP.board) c.id: c};
    final nextMap = {for (final c in nextP.board) c.id: c};
    for (final e in nextMap.entries) {
      final prevCard = prevMap[e.key];
      if (prevCard == null) {
        _flashCard(e.key); // 新召唤的随从
      } else {
        if (prevCard.health != e.value.health) {
          _showDamage(e.key, (e.value.health - prevCard.health).abs(),
              prevCard.health > e.value.health
                  ? DamageIndicatorState.damage
                  : DamageIndicatorState.heal);
        }
        // 增益反馈：攻/血提升或新增关键词都要有可见反馈，否则「+2/+2」像是没生效
        final dAtk = e.value.attack - prevCard.attack;
        final dHp = e.value.health - prevCard.health;
        if (dAtk > 0 || dHp > 0) {
          _showStatBuff(
            e.key,
            '+${dAtk > 0 ? dAtk : 0}/+${dHp > 0 ? dHp : 0}',
          );
        }
        final added = e.value.keywords
            .where((k) => !prevCard.keywords.contains(k))
            .toList();
        if (added.isNotEmpty) {
          _showStatBuff(
            e.key,
            LocaleService.I.t('basic_card.keyword_${added.first.name}',
                fallback: added.first.name.toUpperCase()),
          );
        }
      }
    }
    for (final c in prevP.board) {
      if (!nextMap.containsKey(c.id)) {
        // 随从死亡：亡语音效 + 死亡动画
        AudioManager.I.death();
        setState(() => _dyingCards[c.id] = c);
        Future.delayed(const Duration(milliseconds: 400), () {
          if (mounted) setState(() => _dyingCards.remove(c.id));
        });
      }
    }
  }

  /// 记录战斗日志
  void _log(String msg) {
    if (!mounted) return;
    setState(() {
      _battleLog.add(msg);
      if (_battleLog.length > 100) _battleLog.removeAt(0);
    });
  }

  void _initializeGame() {
    // 仅本地对局（单机 AI / 冒险）需要"先加载全所需卡牌再开战"的门控；
    // 真联机非 host 端等待轮询到 start 动作后再初始化状态。
    final startFirstTurnOnReady = !widget.isOnline || widget.isHost;
    if (widget.isOnline) {
      // 真联机：由 aiGameProvider 确定性引擎驱动（本地演化 + 网络提交）。
      ref.read(aiGameProvider.notifier).startOnlineGame(
        playerHero: widget.playerHero,
        opponentHero: widget.opponentHero!,
        matchId: widget.matchId!,
        myId: widget.playerId,
        oppId: widget.oppId!,
        isHost: widget.isHost,
      );
      // 非 host 不启动回合：等待轮询到 host 的 start_turn 后再行动。
      if (widget.isHost) {
        // host 恒为 player1，先手启动本地回合。
        _wasMyTurn = true;
      }
    } else if (widget.runHp != null && widget.opponentHero != null) {
      ref.read(aiGameProvider.notifier).startMissionGame(
        playerId: widget.playerId,
        playerHero: widget.playerHero,
        opponentHero: widget.opponentHero!,
        difficulty: widget.difficulty,
        playerHealth: widget.runHp,
      );
    } else {
      ref.read(aiGameProvider.notifier).startAIGame(
        playerId: widget.playerId,
        playerHero: widget.playerHero,
        difficulty: widget.difficulty,
      );
    }

    // 战场准备：收集所需卡牌与英雄，进入"战场准备"进度条，达标或超时后开战。
    _beginBattlePrep(startFirstTurnOnReady: startFirstTurnOnReady);
  }

  /// 收集本局所需素材（双方英雄 + 双方牌组/手牌/战场的卡牌），
  /// 用 queueAll 入队以便跟踪进度，加载完（或超时）后才开始首回合。
  void _beginBattlePrep({required bool startFirstTurnOnReady}) {
    final gs = ref.read(aiGameProvider);
    if (gs == null) {
      // 联机非 host：状态尚缺，不 gate，交由轮询/回合检测自然开始。
      _battlePreparing = false;
      return;
    }
    final paths = <String>{};
    for (final p in [gs.player1, gs.player2]) {
      final hp = CardImageService.getHeroImageAsset(p.hero.id);
      if (hp.isNotEmpty) paths.add(hp);
      for (final c in [...p.hand, ...p.deck, ...p.board]) {
        final img = CardImageService.getImageAsset(c.id);
        if (img.isNotEmpty) paths.add(img);
      }
    }
    AssetPreloadQueue.I.queueAll(paths);
    setState(() => _battlePreparing = true);
    final q = AssetPreloadQueue.I;
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    Future.doWhile(() async {
      await Future.delayed(const Duration(milliseconds: 100));
      if (!mounted) return false;
      final allDone = q.targetCount > 0 && q.targetLoaded >= q.targetCount;
      final timedOut = DateTime.now().isAfter(deadline);
      setState(() => _battlePrepProgress = q.targetCount == 0
          ? 1
          : q.targetLoaded / q.targetCount);
      if (allDone || timedOut) {
        _finishBattlePrep(startFirstTurnOnReady: startFirstTurnOnReady);
        return false;
      }
      return true;
    });
  }

  void _finishBattlePrep({required bool startFirstTurnOnReady}) {
    if (!mounted) return;
    setState(() {
      _battlePreparing = false;
      _battlePrepProgress = 1;
    });
    if (startFirstTurnOnReady) _startFirstTurn();
  }

  /// 开始首回合（本地单机/冒险，以及联机 host 端在素材就绪后调用）
  void _startFirstTurn() {
    if (!mounted) return;
    ref.read(aiGameProvider.notifier).startTurn(widget.playerId);
    _beginTurnTracking();
    AudioManager.I.manaCrystal();
    _isPlayerTurn = true;
    _startTurnTimer();
  }

  /// 首回合开始前，战场准备进度条 UI
  Widget _buildBattlePrepOverlay() {
    return Positioned.fill(
      child: Container(
        color: AppTheme.bgDark,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              LocaleService.I.t('game.deploying'),
              style: TextStyle(color: AppTheme.parchment, fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: 200,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: _battlePrepProgress,
                  minHeight: 10,
                  backgroundColor: Colors.white12,
                  valueColor: const AlwaysStoppedAnimation(AppTheme.goldAccent),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '${(_battlePrepProgress * 100).toInt()}%',
              style: TextStyle(color: AppTheme.parchment.withAlpha(180), fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gameState = ref.watch(aiGameProvider);
    _maybeHandleDiscover(gameState);

    if (gameState == null) {
      return Scaffold(
        backgroundColor: AppTheme.bgDark,
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(color: AppTheme.goldAccent),
              const SizedBox(height: 16),
              Text(
                LocaleService.I.t('game.deploying'),
                style: TextStyle(color: AppTheme.parchment, fontSize: 16),
              ),
            ],
          ),
        ),
      );
    }

    if (gameState.isEnded) {
      return Stack(
        children: [
          _buildGameContent(gameState),
          _buildGameEndOverlay(gameState),
        ],
      );
    }

    return Stack(
      children: [
        // 受击时整块棋盘横向震动，增强打击感
        AnimatedBuilder(
          animation: _shakeCtrl,
          builder: (_, child) =>
              Transform.translate(offset: Offset(_shakeOffset.value, 0), child: child),
          child: _buildGameContent(gameState),
        ),
        // 战场准备门控：素材加载完毕前显示进度条，遮住底层棋盘
        if (_battlePreparing) _buildBattlePrepOverlay(),
        // 命中特效覆盖层（斩击 + 火星 + 扩散环）
        ..._buildImpactOverlays(),
        // 伤害数字覆盖层
        ..._buildDamageOverlays(),
        // 属性增益飘字
        ..._buildBuffOverlays(),
        // 施法浮动文字
        ..._buildFloatingTextOverlays(),
        // 暂停遮罩
        if (_aiPaused)
          Positioned.fill(
            child: GestureDetector(
              onTap: () => setState(() => _aiPaused = false),
              child: Container(
                color: Colors.black54,
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.pause_circle, color: Colors.white, size: 64),
                    const SizedBox(height: 16),
                    Text(LocaleService.I.t('game.paused'), style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text(LocaleService.I.t('game.tap_to_continue'), style: TextStyle(color: Colors.white.withAlpha(180), fontSize: 14)),
                  ]),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// 构建伤害数字 Overlay —— 贴在受击目标身上，而不是屏幕中央
  List<Widget> _buildDamageOverlays() {
    if (_damageEntries.isEmpty) return [];
    final screen = MediaQuery.of(context).size;
    return [
      for (final entry in _damageEntries)
        () {
          final r = entry.rect;
          final cx = r?.center.dx ?? screen.width / 2;
          final top = r == null ? screen.height / 2 - 60 : r.top - 18;
          return Positioned(
            left: (cx - 60).clamp(4.0, screen.width - 124),
            top: top.clamp(60.0, screen.height - 180),
            child: SizedBox(
              width: 120,
              child: Center(
                child: DamageIndicator(
                  value: entry.value,
                  state: entry.type,
                  startPosition: Offset.zero,
                ),
              ),
            ),
          );
        }(),
    ];
  }

  /// 属性增益飘字覆盖层
  List<Widget> _buildBuffOverlays() {
    if (_buffs.isEmpty) return [];
    final screen = MediaQuery.of(context).size;
    return [
      for (final b in _buffs)
        Positioned(
          left: (b.rect.center.dx - 70).clamp(4.0, screen.width - 144),
          top: (b.rect.top - 6).clamp(60.0, screen.height - 200),
          child: _StatBuffFx(text: b.text, positive: b.positive),
        ),
    ];
  }

  /// 施法/效果浮动文字覆盖层
  List<Widget> _buildFloatingTextOverlays() {
    if (_floatingTexts.isEmpty) return [];
    final size = MediaQuery.of(context).size;
    return [
      for (var i = 0; i < _floatingTexts.length; i++)
        Positioned(
          left: size.width / 2 - 130,
          top: size.height * 0.14 + i * 40.0,
          child: _FloatingCastText(_floatingTexts[i]),
        ),
    ];
  }

  /// 胜利后生成随机奖励
  void _generateReward() {
    final rng = DateTime.now().millisecondsSinceEpoch;
    if (rng % 100 < 5) {
      // 5%: 稀有卡
      final rarePool = CardDataProvider.getAllCards()
          .where((c) => c.rarity == domain.Rarity.rare && c.isMinion)
          .toList();
      if (rarePool.isNotEmpty) {
        final card = rarePool[rng % rarePool.length];
        _rewardCardName = card.lname;
        _rewardCardRarity = card.rarity;
      }
    } else {
      // 95%: 1张普通卡 + 50-100金币
      final commonPool = CardDataProvider.getAllCards()
          .where((c) => c.rarity == domain.Rarity.common && c.isMinion)
          .toList();
      if (commonPool.isNotEmpty) {
        final card = commonPool[DateTime.now().millisecondsSinceEpoch % commonPool.length];
        _rewardCardName = card.lname;
        _rewardCardRarity = card.rarity;
      }
      // PK 联机奖励更高（3倍），刷人机需更多局才追平
      final isPkReward = widget.playerId != 'player_1' && widget.playerId != 'player_2';
      if (isPkReward) {
        _rewardGold = 150 + (DateTime.now().millisecondsSinceEpoch % 151); // 150-300
      } else {
        _rewardGold = 50 + (DateTime.now().millisecondsSinceEpoch % 51); // 50-100
      }
    }
  }

  Widget _buildGameEndOverlay(GameState gameState) {
    final isPlayerWinner = gameState.winnerId == widget.playerId;
    Future.microtask(() {
      if (isPlayerWinner) {
        AudioManager.I.victory();
      } else {
        AudioManager.I.defeat();
      }
    });
    if (!_gameEndProcessed) {
      _gameEndProcessed = true;
      Analytics.log(Ev.battleEnd, {
        P.mode: widget.isOnline ? 'online' : 'solo',
        P.result: isPlayerWinner ? 'win' : 'lose',
        P.durationMs: DateTime.now().difference(_gameStartTime).inMilliseconds,
        P.heroId: widget.playerHero.id,
      });
      // 完整打完一局 → 之前的「中途退出」记录一笔勾销
      if (widget.isPkFlow) AbandonPenalty.clearOnFinish();
      getAdService().gameplayStop();
      _adGameplayActive = false;
      if (isPlayerWinner) _generateReward();

      if (widget.missionContext != null) {
        Future.microtask(() {
          widget.missionContext!.onComplete(isPlayerWinner);
        });
      }

      Future.microtask(() async {
        try {
          final now = DateTime.now();
          final duration = now.difference(_gameStartTime).inSeconds;
          final gs = ref.read(aiGameProvider);
          if (gs == null) return;
          final opponent = gs.player1.id == widget.playerId ? gs.player2 : gs.player1;

          final record = MatchRecord(
            id: const Uuid().v4(),
            timestamp: now,
            playerId: widget.playerId,
            opponentId: opponent.id,
            isWin: isPlayerWinner,
            duration: duration,
            playerHero: widget.playerHero.id,
            opponentHero: opponent.hero.id,
            playerRankScore: 0,
            opponentRankScore: 0,
          );
          await SaveManager.addMatchRecord(record);

          // 排行榜数据源：金币人机也算；胜场榜仅计联机 PK。
          // 未登录时自动游客注册，确保有服务端账号。
          var odId = BalanceSyncService.playerId;
          if (odId == null) {
            try {
              odId = await BalanceService.ensureSession();
            } catch (_) {}
          }
          final isPk = widget.playerId != 'player_1' && widget.playerId != 'player_2';
          if (odId != null) {
            try {
              // PK 局对手是联机真实玩家（aiGameProvider 里是 ai_normal，取 online 状态的真实 ID）
              String oppId = '';
              if (isPk) {
                final os = ref.read(onlineGameProvider);
                oppId = os?.opponentId ?? '';
              }
              await BalanceService.recordOnlineMatch(
                odID: odId,
                heroId: widget.playerHero.id,
                heroClass: widget.playerHero.className,
                opponentHero: opponent.hero.id,
                opponentId: oppId,
                won: isPlayerWinner,
                goldEarned: isPlayerWinner ? _rewardGold : 0,
                isPk: isPk,
                damage: _totalDamageDealt,
              );
            } catch (_) {}
          }

          final pd = await SaveManager.loadPlayerData();
          if (pd != null) {
            final history = await SaveManager.loadMatchHistory();
            int curStreak = 0;
            for (int i = history.length - 1; i >= 0; i--) {
              if (history[i].isWin) curStreak++; else break;
            }
            final newStats = Map<String, int>.from(pd.stats);
            newStats['totalDamage'] = (newStats['totalDamage'] ?? 0) + _totalDamageDealt;
            newStats['currentWinStreak'] = curStreak;
            newStats['maxWinStreak'] = max(newStats['maxWinStreak'] ?? 0, curStreak);
            final heroKey = 'heroWins_${widget.playerHero.id}';
            newStats[heroKey] = (newStats[heroKey] ?? 0) + (isPlayerWinner ? 1 : 0);
            newStats['heroAnyWins'] = (newStats['heroAnyWins'] ?? 0) + (isPlayerWinner ? 1 : 0);
            if (isPlayerWinner) {
              newStats['totalGoldEarned'] = (newStats['totalGoldEarned'] ?? 0) + _rewardGold;
            }
            await SaveManager.savePlayerData(pd.copyWith(
              totalMatches: pd.totalMatches + 1,
              winCount: pd.winCount + (isPlayerWinner ? 1 : 0),
              exp: pd.exp + (isPlayerWinner ? 15 : 5),
              stats: newStats,
            ));

            final col = await SaveManager.loadCollection();
            final stats = AchievementService.buildStats(
              await SaveManager.loadPlayerData() ?? pd,
              col ?? Collection(),
              history,
            );
            final unlocked = await AchievementService.I.checkAchievements(
              alreadyAchieved: pd.achievedMedals,
              stats: stats,
            );
            if (unlocked.isNotEmpty && context.mounted) {
              _showAchievementUnlocks(unlocked);
            }
          }
        } catch (_) {}
      });
    }
    return GameEndOverlay(
      winnerId: gameState.winnerId!,
      isPlayerWinner: isPlayerWinner,
      onReturnToMenu: () {
        if (widget.runHp != null) {
          final player = gameState.player1.id == widget.playerId
              ? gameState.player1 : gameState.player2;
          Navigator.of(context).pop(RogueliteResult(
            victory: isPlayerWinner,
            remainingHp: isPlayerWinner ? player.health : 0,
            goldEarned: isPlayerWinner ? _rewardGold : 0,
          ));
        } else {
          context.go('/');
        }
      },
      onDoubleReward: isPlayerWinner ? _claimDoubleReward : null,
      rewardCardName: isPlayerWinner ? _rewardCardName : null,
      rewardCardRarity: isPlayerWinner ? _rewardCardRarity : null,
      rewardGold: isPlayerWinner ? _rewardGold : 0,
    );
  }

  void _claimDoubleReward() async {
    if (!mounted) return;

    // 激励视频（Web=Adsterra Smart Link，原生=AdMob rewarded）。
    // 只有广告成功展示才发奖，未展示时提示未完成。
    final rewarded = await getAdService().showRewardedAd(
      placementId: AdPlacement.goldBonus,
    );
    if (!mounted) return;
    if (!rewarded) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(LocaleService.I.t('game.ad_failed', fallback: 'Ad not completed'))),
      );
      return;
    }
    if (!mounted) return;

    final pd = await SaveManager.loadPlayerData();
    if (pd == null) return;
    // 双倍：额外奖励同稀有度卡牌 + 再给一份金币
    final allCards = CardDataProvider.getAllCards();
    final pool = allCards.where((c) => c.rarity == (_rewardCardRarity ?? domain.Rarity.common) && c.isMinion).toList();
    final bonusCardId = pool.isEmpty ? null : pool[DateTime.now().millisecondsSinceEpoch % pool.length].id;
    final newCards = [...pd.unlockedCards, if (bonusCardId != null) bonusCardId];
    await SaveManager.savePlayerData(pd.copyWith(
      gold: pd.gold + _rewardGold,
      unlockedCards: newCards,
    ));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${LocaleService.I.t('game.reward_doubled')} +$_rewardGold ${LocaleService.I.t('common.gold')}')),
      );
    }
  }

  /// 「发现」待选处理：我方弹三选一，AI / 对端自动随机选
  void _maybeHandleDiscover(GameState? gs) {
    if (!mounted || gs == null || !gs.hasDiscover || gs.isEnded) return;
    if (_discoverHandling) return;
    _discoverHandling = true;
    final mine = gs.discoverPlayerId == widget.playerId;
    if (!mine) {
      // AI 或联机对端：短暂停顿后自动选，避免卡住回合
      Future.delayed(const Duration(milliseconds: 600), () {
        if (!mounted) {
          _discoverHandling = false;
          return;
        }
        ref.read(aiGameProvider.notifier).autoPickDiscover();
        _discoverHandling = false;
        if (mounted) setState(() {});
      });
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final options = ref.read(aiGameProvider)?.discoverOptions ?? const <domain.Card>[];
      if (options.isEmpty) {
        _discoverHandling = false;
        return;
      }
      final picked = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => DiscoverDialog(options: options),
      );
      if (!mounted) return;
      _discoverHandling = false;
      if (picked != null) {
        ref.read(aiGameProvider.notifier).pickDiscover(widget.playerId, picked);
        if (mounted) setState(() {});
      }
    });
  }

  Widget _buildGameContent(GameState gameState) {
    // 判断是否是玩家回合
    _isPlayerTurn = gameState.activePlayerId == widget.playerId;

    // 玩家视角: player是玩家，opponent是AI
    final player = gameState.player1.id == widget.playerId
        ? gameState.player1
        : gameState.player2;
    final opponent = gameState.player1.id == widget.playerId
        ? gameState.player2
        : gameState.player1;

    // 响应式尺寸 — 竖屏高度驱动（手机竖屏宽度小，用高度定卡大小），横屏宽度驱动
    // 手牌与战场卡同一基准高度、同一 1:1.45 比例
    final screenSize = MediaQuery.of(context).size;
    final screenWidth = screenSize.width;
    final screenHeight = screenSize.height;
    final isPortrait = screenWidth < screenHeight;
    final cardHeight = isPortrait
        ? min(120.0, screenHeight * 0.115)
        : min(130.0, screenWidth * 0.09);
    final boardCardWidth = cardHeight / 1.45;
    final handCardWidth = cardHeight / 1.45;

    // 对局中按返回/浏览器后退会直接掉线重开，先让玩家确认
    return PopScope(
        canPop: gameState.phase == GamePhase.ended,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmExit();
        },
        child: Scaffold(
        backgroundColor: AppTheme.bg,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final isShort = constraints.maxHeight < 700;
            final adjCW = min(boardCardWidth, isShort ? 64.0 : boardCardWidth);
            final adjCH = min(cardHeight, isShort ? 88.0 : cardHeight);
            final adjHW = isShort ? 72.0 : handCardWidth;
            return SafeArea(
              child: Container(
                decoration: AppTheme.boardDecoration,
                child: Column(
                  children: [
                    // 对手区域（固定）
                    KeyedSubtree(key: _fxKeyFor('hero_${opponent.id}'), child: _buildHeroPanel(opponent, isOpponent: true, compact: isShort)),
                    _buildHandArea(opponent, adjHW, gameState, isShort: isShort, isEnemy: true, handHeight: cardHeight),
                    // 对战区：对手战场 + 分隔线 + 玩家战场（均分）
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(
                            child: _boardLane(isOpponent: true,
                              child: _buildBoardSection(opponent.board, isOpponent: true, boardCardWidth: adjCW, boardCardHeight: adjCH, gameState: gameState)),
                          ),
                          _buildMidline(gameState),
                          Expanded(
                            child: _boardLane(isOpponent: false,
                              child: _buildBoardSection(player.board, isOpponent: false, boardCardWidth: adjCW, boardCardHeight: adjCH, gameState: gameState)),
                          ),
                        ],
                      ),
                    ),
                    // 下方固定：玩家手牌 + 英雄面板 + 操作栏
                    _buildHandArea(player, adjHW, gameState, isShort: isShort, handHeight: cardHeight),
                    KeyedSubtree(key: _fxKeyFor('hero_${player.id}'), child: _buildHeroPanel(player, compact: isShort)),
                    _buildBottomControls(),
                  ],
                ),
              ),
            );
          },
        ),
    ));
  }

  /// 构建英雄面板（对手/玩家通用）
  /// 三列布局：头像+名 | 盾+武器 | 技能+手牌数/法力水晶
  Widget _buildHeroPanel(Player player, {bool isOpponent = false, bool compact = false}) {
    final vPad = compact ? 4.0 : 8.0;
    final hPad = compact ? 8.0 : 12.0;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: isOpponent ? Alignment.topCenter : Alignment.bottomCenter,
          end: isOpponent ? Alignment.bottomCenter : Alignment.topCenter,
          colors: [
            const Color(0xF0140F0C),
            (isOpponent ? AppTheme.cinnabar : AppTheme.goldAccent).withAlpha(28),
          ],
        ),
        border: Border(
          bottom: isOpponent ? BorderSide(color: AppTheme.cinnabar.withAlpha(90)) : BorderSide.none,
          top: !isOpponent ? BorderSide(color: AppTheme.goldAccent.withAlpha(90)) : BorderSide.none,
        ),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // 第一列：头像（血量在头像上）+ 英雄名
          GestureDetector(
            onTap: isOpponent && _isPlayerTurn && _selectedMinion != null ? _onOpponentHeroTap : null,
            child: Column(mainAxisSize: MainAxisSize.min,
              children: [
                HeroAvatar(hero: player.hero, health: player.health, armor: player.armor, hasWeapon: player.hasWeapon),
                const SizedBox(height: 2),
                SizedBox(width: 56,
                  child: Text(player.hero.lname, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                    style: const TextStyle(color: AppTheme.textPrimary, fontSize: 10.5, fontWeight: FontWeight.w800))),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // 第二列：盾在上，武器在下
          Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              if (player.armor > 0)
                _miniBadge(Icons.shield, '${player.armor}', AppTheme.armorOrange),
              if (player.armor > 0 && player.hasWeapon) const SizedBox(height: 4),
              if (player.hasWeapon) _buildWeaponDisplay(player.weapon!),
            ],
          ),
          const Spacer(),
          // 第三列：技能+手牌数（左右并列） / 法力水晶
          Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (!isOpponent)
                  _buildHeroPowerButton(player)
                else
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.auto_awesome, color: AppTheme.healthRed.withAlpha(200), size: 13),
                    const SizedBox(width: 3),
                    Text(player.hero.lpowerName, style: TextStyle(color: AppTheme.healthRed.withAlpha(230), fontSize: 10.5, fontWeight: FontWeight.w700)),
                  ]),
                const SizedBox(width: 4),
                _buildHandCountBadge(player, isOpponent),
              ]),
              const SizedBox(height: 6),
              ManaCrystals(currentMana: player.mana, maxMana: player.maxMana),
            ],
          ),
        ]),
        // 底部行已移到 _buildBottomControls
      ]),
    );
  }

  /// 固定底部操作栏
  /// AI 回合时的暂停/继续按钮
  Widget _buildPauseControls() {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      GestureDetector(
        onTap: () => setState(() => _aiPaused = !_aiPaused),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: _aiPaused ? AppTheme.goldAccent.withAlpha(180) : const Color(0xFF1C1612),
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: _aiPaused ? AppTheme.goldAccent : AppTheme.cinnabar.withAlpha(140)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(_aiPaused ? Icons.play_arrow : Icons.pause, color: Colors.white, size: 20),
            const SizedBox(width: 4),
            Text(_aiPaused ? LocaleService.I.t('game.continue_btn') : LocaleService.I.t('game.pause_btn'), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
          ]),
        ),
      ),
      const SizedBox(width: 8),
      const SizedBox(width: 16, height: 16,
        child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.cinnabar)),
      const SizedBox(width: 6),
      Flexible(child: Text(_aiPhaseText, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppTheme.healthRed, fontSize: 11.5, fontWeight: FontWeight.w700))),
    ]);
  }

  Widget _buildBottomControls() {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: const BoxDecoration(color: Color(0xFF100C0A)),
      child: Row(children: [
        if (_isPlayerTurn)
          Expanded(child: _buildEndTurnButton())
        else
          Expanded(child: _buildPauseControls()),
        if (_battleLog.isNotEmpty) ...[
          const SizedBox(width: 8),
          _roundIconBtn(Icons.receipt_long_rounded, () => setState(() => _showBattleLog = !_showBattleLog),
              badge: '${_battleLog.length}'),
        ],
        const SizedBox(width: 8),
        _confirmExitButton(),
      ]),
    );
  }

  Widget _buildHandCountBadge(Player player, bool isOpponent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppTheme.goldAccent.withAlpha(100)),
        image: DecorationImage(
          image: isOpponent ? const AssetImage('assets/back/card_back.png') : const AssetImage('assets/icons/icons_icon_qin.png'),
          fit: BoxFit.cover,
        ),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.style, color: AppTheme.parchment, size: 11),
        const SizedBox(width: 3),
        Text('${player.handCount}', style: const TextStyle(color: AppTheme.parchment, fontSize: 11, fontWeight: FontWeight.bold)),
      ]),
    );
  }

  /// 构建战场区域
  Widget _buildBoardSection(
    List<domain.Card> board, {
    required bool isOpponent,
    required double boardCardWidth,
    required double boardCardHeight,
    required GameState gameState,
  }) {
    // 检测伤害变化
    Map<String, CardAnimationState> animStates = {};
    for (final card in board) {
      final lastHealth = _lastBoardHealths[card.id];
      if (lastHealth != null && lastHealth > card.health) {
        animStates[card.id] = CardAnimationState.damaged;
      } else if (_attackingCardIds.contains(card.id)) {
        animStates[card.id] = CardAnimationState.attacking;
      }
    }

    // 更新健康值记录
    _lastBoardHealths = {
      for (final card in board) card.id: card.health,
    };

    // 战场容器高度 — 由外层 Expanded 撑满，只有空战场用固定最小高度
    final boardHeight = board.isEmpty ? 80.0 : boardCardHeight + 16;

    return Container(
      height: boardHeight,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: board.isEmpty
          ? Center(
              child: Text(
                isOpponent ? LocaleService.I.t('game.enemy_board_empty') : LocaleService.I.t('game.my_board_empty'),
                style: TextStyle(
                  color: AppTheme.textMuted.withAlpha(150),
                  fontSize: 12.5,
                  letterSpacing: 1.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final totalWidth = constraints.maxWidth;
                final totalCardWidth = board.length * boardCardWidth;
                final needsOverlap = totalCardWidth > totalWidth;
                final visibleW = needsOverlap ? boardCardWidth * 0.55 : boardCardWidth;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: board.asMap().entries.map((entry) {
                      final index = entry.key;
                      final card = entry.value;
                      final isSelected = _selectedMinion?.id == card.id;
                      // 确定选择状态
                      CardSelectionState selectionState = CardSelectionState.none;
                      if (_interactionMode == _InteractionMode.spellTargeting) {
                        // 法术选目标：合法目标高亮，其余置灰
                        if (_isValidSpellTarget(card.id)) {
                          selectionState = CardSelectionState.targetable;
                        }
                      } else if (isOpponent) {
                        if (_selectedMinion != null) {
                          final opponent = gameState.player1.id == widget.playerId
                              ? gameState.player2
                              : gameState.player1;
                          final hasTaunt = opponent.board.any((c) => c.hasTaunt);
                          if (!hasTaunt || card.hasTaunt) {
                            selectionState = CardSelectionState.targetable;
                          }
                        }
                      } else {
                        if (isSelected) {
                          selectionState = CardSelectionState.selected;
                        } else if (card.canAttack) {
                          selectionState = CardSelectionState.canAttack;
                        } else if (card.hasAttackedThisTurn) {
                          selectionState = CardSelectionState.hasAttacked;
                        }
                      }

                      final overlapOffset = (needsOverlap && index > 0)
                          ? -(boardCardWidth - visibleW)
                          : 0.0;
                      return Transform.translate(
                        offset: Offset(overlapOffset, 0),
                        child: Container(
                          key: _fxKeyFor(card.id),
                          width: needsOverlap && index > 0 ? visibleW : boardCardWidth,
                          height: boardCardHeight,
                          child: BoardCard(
                            key: ValueKey(card.id),
                            card: card,
                            animationState: animStates[card.id] ?? CardAnimationState.idle,
                            selectionState: selectionState,
                            onTap: () => _onBoardCardTap(card, isOpponent, gameState),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                );
              },
            ),
    );
  }

  /// 处理战场卡牌点击
  void _onBoardCardTap(domain.Card card, bool isOpponent, GameState gameState) {
    if (!_isPlayerTurn) return;

    // 法术选目标模式
    if (_interactionMode == _InteractionMode.spellTargeting) {
      final spell = _pendingSpell;
      if (spell == null) return;
      if (!_isValidSpellTarget(card.id)) {
        _showError(LocaleService.I.t('game.invalid_target'));
        return;
      }
      final prev = ref.read(aiGameProvider);
      _showFloatingText(spell.lname);
      ref.read(aiGameProvider.notifier).playCard(widget.playerId, spell, targetId: card.id);
      AudioManager.I.playCard();
      _log(LocaleService.I.t('game.log_play_card', args: {'name': spell.lname, 'cost': '${spell.cost}'}));
      _visualizeStateChange(prev, ref.read(aiGameProvider));
      setState(() {
        _interactionMode = _InteractionMode.none;
        _pendingSpell = null;
        _spellTargetIds = const [];
      });
      return;
    }

    // 英雄技能选目标模式
    if (_interactionMode == _InteractionMode.heroPowerTargeting) {
      _executeHeroPowerOnTarget(card, isOpponent, gameState);
      return;
    }

    if (isOpponent) {
      // 点击对手卡牌 - 发起攻击
      if (_selectedMinion != null) {
        // 检查嘲讽规则：对方战场上是否有嘲讽随从
        final opponent = gameState.player1.id == widget.playerId
            ? gameState.player2
            : gameState.player1;
        final hasTaunt = opponent.board.any((c) => c.hasTaunt);

        if (hasTaunt && !card.hasTaunt) {
          _showError(LocaleService.I.t('game.taunt_required'));
          return;
        }

        // 执行攻击
        final attacker = _selectedMinion;
        if (attacker == null) return;
        final targetCard = card; // 攻击前缓存目标
        _triggerAttackAnimation(attacker.id, card.id);
        AudioManager.I.attack();
        AudioManager.I.damage();
        _showDamage(card.id, attacker.attack, DamageIndicatorState.damage);
        _totalDamageDealt += attacker.attack; // 英雄全平台伤害统计
        _log(LocaleService.I.t('game.log_attack', args: {'attacker': attacker.lname, 'target': card.lname}));
        // 交换质量观测：用攻击前的数值算「这手交换赚不赚」。
        // 判据：看自己随从是否阵亡、目标是否阵亡，
        // 赚 = 打死了对方（尤其自己没死），亏 = 没打死还把自己搭进去。
        final willKillTarget = attacker.attack >= card.health;
        final willDie = card.attack >= attacker.health;
        _turnTradesMade += 1;
        if (willKillTarget && !willDie) {
          _turnTradesWon += 1;
        } else if (willKillTarget && willDie) {
          // 平换：对方更值钱才算赚
          if (card.attack + card.health > attacker.attack + attacker.health) {
            _turnTradesWon += 1;
          }
        }
        ref.read(aiGameProvider.notifier).minionAttack(
          widget.playerId,
          attacker,
          card.id,
        );
        // 检测目标是否死亡 → 死亡动画 + 音效
        Future.delayed(const Duration(milliseconds: 200), () {
          if (!mounted) return;
          final st = ref.read(aiGameProvider);
          if (st == null) return;
          final targetStillAlive = st.opponent.board.any((c) => c.id == card.id);
          if (!targetStillAlive) {
            AudioManager.I.death();
            setState(() {
              _dyingCards[targetCard.id] = targetCard;
            });
            Future.delayed(const Duration(milliseconds: 400), () {
              if (!mounted) return;
              setState(() => _dyingCards.remove(targetCard.id));
            });
          }
        });
        setState(() {
          _selectedMinion = null;
        });
      }
    } else {
      // 点击己方卡牌 - 选择攻击者
      if (card.canAttack) {
        setState(() {
          if (_selectedMinion?.id == card.id) {
            _selectedMinion = null;
          } else {
            _selectedMinion = card;
          }
        });
      } else if (_selectedMinion?.id == card.id) {
        // 取消选择
        setState(() {
          _selectedMinion = null;
        });
      }
    }
  }

  /// 英雄技能选目标：校验合法性并执行
  void _executeHeroPowerOnTarget(domain.Card card, bool isOpponent, GameState gameState) {
    final player = gameState.getCurrentPlayer(widget.playerId);
    final skill = HeroPowerFactory.create(player.hero.skillType);

    // BuffPower 只能选友方
    if (skill is BuffPower && isOpponent) return;
    // ControlPower/DebuffPower 只能选敌方
    if ((skill is ControlPower || skill is DebuffPower) && !isOpponent) return;

    final hpPrev = ref.read(aiGameProvider);
    _showFloatingText(player.hero.heroPowerName);
    ref.read(aiGameProvider.notifier).useHeroPower(widget.playerId, targetId: card.id);
    _flashCard(card.id);
    _visualizeStateChange(hpPrev, ref.read(aiGameProvider));
    setState(() => _interactionMode = _InteractionMode.none);
  }

  /// 处理英雄头像点击 (玩家随从攻击敌方英雄)
  void _onOpponentHeroTap() {
    if (!_isPlayerTurn) return;

    // 法术选目标模式 → 法术的目标均为随从/自身英雄，不能选敌方英雄
    if (_interactionMode == _InteractionMode.spellTargeting) return;

    // 英雄技能选目标模式 → 对敌方英雄使用
    if (_interactionMode == _InteractionMode.heroPowerTargeting) {
      final gameState = ref.read(aiGameProvider);
      if (gameState == null) return;
      final player = gameState.getCurrentPlayer(widget.playerId);
      final skill = HeroPowerFactory.create(player.hero.skillType);
      if (skill is BuffPower) return; // Buff 不能对敌人用

      final heroLowPrev = ref.read(aiGameProvider);
      _showFloatingText(player.hero.heroPowerName);
      ref.read(aiGameProvider.notifier).useHeroPower(widget.playerId, targetId: 'hero_${widget.playerId}');
      _visualizeStateChange(heroLowPrev, ref.read(aiGameProvider));
      setState(() => _interactionMode = _InteractionMode.none);
      return;
    }

    final attacker = _selectedMinion;
    if (attacker == null) return;

    final gameState = ref.read(aiGameProvider);
    if (gameState == null) return;

    final opponent = gameState.player1.id == widget.playerId
        ? gameState.player2
        : gameState.player1;

    // 有嘲讽时不能直接攻击英雄
    if (opponent.board.any((c) => c.hasTaunt)) return;

    // 随从攻击英雄
    _triggerAttackAnimation(attacker.id, 'hero');
    _totalDamageDealt += attacker.attack; // 英雄全平台伤害统计
    ref.read(aiGameProvider.notifier).minionAttackHero(widget.playerId, attacker);
    setState(() {
      _selectedMinion = null;
    });
  }

  /// 点击自己英雄头像 — 使用英雄技能或取消技能目标选择
  void _onPlayerHeroTap() {
    // 法术选目标模式：可对自身英雄施放，或再次点击取消
    if (_interactionMode == _InteractionMode.spellTargeting) {
      final spell = _pendingSpell;
      if (spell != null && _isValidSpellTarget('hero_${widget.playerId}')) {
        final prev = ref.read(aiGameProvider);
        _showFloatingText(spell.lname);
        ref.read(aiGameProvider.notifier).playCard(widget.playerId, spell, targetId: 'hero_${widget.playerId}');
        AudioManager.I.playCard();
        _log(LocaleService.I.t('game.log_play_card', args: {'name': spell.lname, 'cost': '${spell.cost}'}));
        _visualizeStateChange(prev, ref.read(aiGameProvider));
      }
      setState(() {
        _interactionMode = _InteractionMode.none;
        _pendingSpell = null;
        _spellTargetIds = const [];
      });
      return;
    }

    if (_interactionMode == _InteractionMode.heroPowerTargeting) {
      setState(() => _interactionMode = _InteractionMode.none);
      return;
    }
    if (_selectedMinion != null) {
      setState(() => _selectedMinion = null);
      return;
    }

    if (!_isPlayerTurn) return;
    final state = ref.read(aiGameProvider);
    if (state == null) return;
    final player = state.getCurrentPlayer(widget.playerId);
    if (player.mana < 2) {
      _showError(LocaleService.I.t('game.mana_insufficient_hero_power', args: {'cost': '2'}));
      return;
    }

    final skill = HeroPowerFactory.create(player.hero.skillType);

    // 检查技能是否需要选目标
    final needsTarget = player.board.isNotEmpty && _heroPowerNeedsTarget(skill);

    if (needsTarget) {
      // 进入选目标模式
      setState(() {
        _interactionMode = _InteractionMode.heroPowerTargeting;
        _selectedMinion = null;
      });
    } else {
      // 直接释放
      final hpPrev = ref.read(aiGameProvider);
      _showFloatingText(player.hero.heroPowerName);
      ref.read(aiGameProvider.notifier).useHeroPower(widget.playerId);
      AudioManager.I.buttonClick();
      _log(LocaleService.I.t('game.log_hero_power', args: {'skill': '${skill.runtimeType}'}));
      _flashCard('hero_${widget.playerId}');
      _visualizeStateChange(hpPrev, ref.read(aiGameProvider));
      setState(() => _selectedMinion = null);
    }
  }

  /// 英雄技能是否需要选目标
  bool _heroPowerNeedsTarget(HeroPowerEffect skill) {
    return skill is BuffPower || skill is ControlPower || skill is DebuffPower;
  }

  /// 构建手牌区域 — 手牌与战场卡同高同比例（cardHeight/1.45 宽）
  Widget _buildHandArea(Player player, double handCardWidth, GameState gameState, {bool isShort = false, bool isEnemy = false, double handHeight = 100}) {
    if (player.hand.isEmpty) {
      return Container(
        height: isShort ? 60 : 100,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Center(
          child: Text(
            LocaleService.I.t('game.hand_empty'),
            style: TextStyle(
              color: AppTheme.parchment.withAlpha(128),
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
      );
    }

    final count = player.hand.length;
    final isEnemyHand = player.id != widget.playerId;
    // 手牌多时折叠显示（每张更窄+重叠）
    const overlapThreshold = 5;
    final overlap = count > overlapThreshold && !isEnemyHand;
    final itemWidth = overlap
        ? handCardWidth * 0.7
        : handCardWidth;
    final totalOverlap = overlap ? (count - 1) * 4.0 : 0.0;

    return Container(
      // 手牌卡按 1:1.45 绘制，高度需覆盖整张卡，否则底部攻/血角标会压到下方英雄面板
      height: isShort ? handHeight * 1.05 : handHeight * 1.62 + 6,
      padding: EdgeInsets.only(left: isShort ? 4 : 8, right: totalOverlap + (isShort ? 4 : 8)),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: count,
        itemBuilder: (context, index) {
          final card = player.hand[index];

          if (isEnemyHand) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: _CardBack(width: handCardWidth, height: handHeight),
            );
          }

          final canAfford = player.mana >= card.cost;
          final isSelected = _selectedMinion?.id == card.id;

          // 确定手牌状态
          HandCardState cardState;
          if (isSelected) {
            cardState = HandCardState.selected;
          } else {
            cardState = canAfford
                ? HandCardState.playable
                : HandCardState.unplayable;
          }

          return Padding(
            padding: EdgeInsets.only(left: index == 0 ? 4 : 0, right: overlap && index < count - 1 ? 0 : 4),
            child: SizedBox(
              width: itemWidth,
              child: HandCard(
                card: card,
                cardState: cardState,
                canAfford: canAfford,
                onTap: () => _onHandCardTap(card, gameState),
              ),
            ),
          );
        },
      ),
    );
  }

  /// 处理手牌点击 — 按类型分发（随从/法术/武器）
  void _onHandCardTap(domain.Card card, GameState gameState) {
    if (!_isPlayerTurn) return;

    final player = gameState.player1.id == widget.playerId
        ? gameState.player1
        : gameState.player2;

    if (card.cost > player.mana) {
      _showError(LocaleService.I.t('game.mana_insufficient', args: {'cost': card.cost.toString(), 'mana': player.mana.toString()}));
      return;
    }

    // 随从：需要空位
    if (card.isMinion && player.boardCount >= GameRules.maxBoardSize) {
      _showError(LocaleService.I.t('game.board_full', args: {'max': GameRules.maxBoardSize.toString()}));
      return;
    }

    // 法术：条件不满足或需选目标时进入目标选择
    if (card.isSpell) {
      if (!SpellSystem.canPlay(gameState, player, card)) {
        _showError(LocaleService.I.t('game.spell_condition_failed'));
        return;
      }
      final targets = SpellSystem.validTargets(gameState, player, card);
      if (targets.isNotEmpty) {
        setState(() {
          _interactionMode = _InteractionMode.spellTargeting;
          _pendingSpell = card;
          _spellTargetIds = targets;
          _selectedMinion = null;
        });
        return;
      }
    }

    _castCard(card);
  }

  void _castCard(domain.Card card) {
    final prev = ref.read(aiGameProvider);
    if (card.isSpell || card.isWeapon) _showFloatingText(card.lname);
    ref.read(aiGameProvider.notifier).playCard(widget.playerId, card);
    AudioManager.I.playCard();
    _log(LocaleService.I.t('game.log_play_card', args: {'name': card.lname, 'cost': '${card.cost}'}));
    _visualizeStateChange(prev, ref.read(aiGameProvider));
  }

  /// 法术目标是否有效
  bool _isValidSpellTarget(String id) => _spellTargetIds.contains(id);

  /// 退出按钮。
  /// 图标用「门+箭头」而不是旗子：旗子在卡牌游戏里是「投降/认输」，
  /// 玩家不会把它理解为「离开牌桌」，容易被当成装饰忽略掉。
  Widget _confirmExitButton() =>
      _roundIconBtn(Icons.exit_to_app_rounded, _confirmExit, tooltip: LocaleService.I.t('game.exit'));

  /// 底栏圆形图标按钮（日志/认输）
  Widget _roundIconBtn(IconData icon, VoidCallback onTap, {String? badge, String? tooltip}) {
    final btn = WPressable(
      onTap: onTap,
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: AppTheme.panelGradient,
            border: Border.all(color: AppTheme.borderLight),
          ),
          child: Icon(icon, size: 20, color: AppTheme.textSecondary),
        ),
        if (badge != null)
          Positioned(
            right: -3,
            top: -3,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(color: AppTheme.cinnabar, borderRadius: BorderRadius.circular(8)),
              child: Text(badge, style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800)),
            ),
          ),
      ]),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip, child: btn);
  }

  /// 阵地底板：敌方偏红、我方偏金的淡色区域
  Widget _boardLane({required bool isOpponent, required Widget child}) {
    final c = isOpponent ? AppTheme.cinnabar : AppTheme.goldAccent;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: isOpponent ? Alignment.topCenter : Alignment.bottomCenter,
          end: isOpponent ? Alignment.bottomCenter : Alignment.topCenter,
          colors: [c.withAlpha(22), Colors.black.withAlpha(40)],
        ),
        border: Border.all(color: c.withAlpha(40)),
      ),
      child: Center(child: child),
    );
  }

  /// 中线：两侧渐隐金线 + 回合徽记（我方回合金、敌方回合红）
  Widget _buildMidline(GameState gameState) {
    final mine = _isPlayerTurn;
    final c = mine ? AppTheme.goldAccent : AppTheme.cinnabar;
    Widget line(bool left) => Expanded(
          child: Container(
            height: 1.5,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: left ? [Colors.transparent, c.withAlpha(170)] : [c.withAlpha(170), Colors.transparent],
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Row(children: [
        line(true),
        AnimatedContainer(
          duration: AppTheme.durMed,
          margin: const EdgeInsets.symmetric(horizontal: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFF140F0C),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: c.withAlpha(200)),
            boxShadow: [BoxShadow(color: c.withAlpha(80), blurRadius: 10)],
          ),
          child: Text(
            '${LocaleService.I.t(mine ? 'game.your_turn' : 'game.opponent_turn')} · ${gameState.turnNumber}',
            style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1),
          ),
        ),
        line(false),
      ]),
    );
  }

  /// 退出确认。
  ///
  /// PK/联机对局额外告知代价：中途退出下次进 PK 要等 N 秒。
  /// 单人打 AI 不罚——那是玩家自己的时间，罚了只会让人关游戏。
  Future<void> _confirmExit() async {
    // 先把这个代价算出来再弹窗，避免弹窗出现后数字才跳变
    int penaltySeconds = 0;
    if (widget.isPkFlow && !_gameEndProcessed) {
      penaltySeconds = await AbandonPenalty.secondsIfAbandonNow();
    }
    if (!mounted) return;

    final willPunish = penaltySeconds > 0;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(LocaleService.I.t(
            willPunish ? 'game.confirm_exit_pk_title' : 'game.confirm_exit_title')),
        content: Text(willPunish
            ? LocaleService.I.t('game.confirm_exit_pk_content',
                args: {'seconds': '$penaltySeconds'})
            : LocaleService.I.t('game.confirm_exit_content')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(LocaleService.I.t('common.cancel'),
                  style: const TextStyle(color: AppTheme.textSecondary))),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              if (willPunish) await AbandonPenalty.recordAbandon();
              // 退出行为本身记一笔：后台能回答「有多少局是被中途放弃的」
              Analytics.log(Ev.battleEnd, {
                P.mode: widget.isOnline ? 'online' : 'solo',
                P.result: 'abandon',
                P.durationMs:
                    DateTime.now().difference(_gameStartTime).inMilliseconds,
                P.heroId: widget.playerHero.id,
              });
              if (!mounted) return;
              context.go('/');
            },
            child: Text(LocaleService.I.t('game.confirm_exit_action')),
          ),
        ],
      ),
    );
  }

  Widget _miniBadge(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(30), borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 3),
        Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold)),
      ]),
    );
  }

  /// 构建英雄技能按钮
  Widget _buildHeroPowerButton(Player player) {
    final canUse = player.mana >= 2 && _isPlayerTurn;
    final isTargeting = _interactionMode == _InteractionMode.heroPowerTargeting;
    final c = isTargeting ? AppTheme.goldBright : (canUse ? AppTheme.goldAccent : AppTheme.textMuted);
    return WPressable(
      onTap: canUse ? () => _onPlayerHeroTap() : null,
      child: AnimatedContainer(
        duration: AppTheme.durMed,
        padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
        decoration: BoxDecoration(
          gradient: canUse || isTargeting
              ? LinearGradient(colors: [c.withAlpha(70), c.withAlpha(20)])
              : null,
          color: canUse || isTargeting ? null : Colors.black.withAlpha(60),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: c.withAlpha(isTargeting ? 255 : 150), width: isTargeting ? 1.6 : 1),
          boxShadow: [if (canUse) BoxShadow(color: c.withAlpha(70), blurRadius: 10)],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(shape: BoxShape.circle, color: AppTheme.manaBlue.withAlpha(canUse ? 255 : 90)),
            alignment: Alignment.center,
            child: const Text('2', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900)),
          ),
          const SizedBox(width: 6),
          Text(
            isTargeting ? LocaleService.I.t('game.select_target') : player.hero.lpowerName,
            style: TextStyle(color: canUse || isTargeting ? AppTheme.textPrimary : AppTheme.textMuted, fontSize: 12, fontWeight: FontWeight.w800),
          ),
        ]),
      ),
    );
  }

  Widget _buildWeaponDisplay(domain.Card weapon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF5B5F66), Color(0xFF34373C)]),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFA9AEB6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.gavel, color: Colors.white, size: 14),
          const SizedBox(width: 4),
          Text(
            '${weapon.attack}/${weapon.health}',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEndTurnButton() {
    final urgent = _turnTimeRemaining <= 5;
    final timerColor = urgent
        ? AppTheme.healthRed
        : _turnTimeRemaining <= 10
            ? AppTheme.damageOrange
            : const Color(0xFF1A1206);
    return _Breathing(
      active: urgent,
      child: WPrimaryButton(
        label: LocaleService.I.t('game.end_turn'),
        icon: Icons.hourglass_bottom_rounded,
        height: 46,
        danger: urgent,
        onTap: _endTurn,
        trailing: SizedBox(
          width: 26,
          height: 26,
          child: Stack(alignment: Alignment.center, children: [
            CircularProgressIndicator(
              value: (_turnTimeRemaining / 20).clamp(0.0, 1.0),
              strokeWidth: 2.5,
              color: urgent ? Colors.white : timerColor,
              backgroundColor: Colors.black.withAlpha(40),
            ),
            Text('$_turnTimeRemaining',
                style: TextStyle(
                    color: urgent ? Colors.white : timerColor, fontSize: 11, fontWeight: FontWeight.w900)),
          ]),
        ),
      ),
    );
  }

  Widget _buildBattleLog() {
    return Column(
      children: [
        IconButton(
          icon: Icon(
            _showBattleLog ? Icons.description : Icons.description_outlined,
            color: AppTheme.parchment,
            size: 20,
          ),
          onPressed: () => setState(() => _showBattleLog = !_showBattleLog),
          tooltip: LocaleService.I.t('game.battle_log'),
        ),
        if (_showBattleLog)
          Container(
            constraints: const BoxConstraints(maxHeight: 200, maxWidth: 300),
            decoration: BoxDecoration(
              color: AppTheme.agedWood.withAlpha(230),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppTheme.goldAccent.withAlpha(128)),
            ),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _battleLog.length,
              itemBuilder: (_, i) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: Text(
                  _battleLog[i],
                  style: TextStyle(color: AppTheme.parchment, fontSize: 11),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAITurnIndicator() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.cardBack.withAlpha(128),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.red.withAlpha(76)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.red,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _aiPhaseText,
            style: const TextStyle(
              color: Colors.red,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }

  /// 结束回合
  void _endTurn() {
    _timerStartTime = null; // 停止计时器
    _recordTurnObservation();
    ref.read(aiGameProvider.notifier).endTurn(widget.playerId);
    AudioManager.I.endTurn();
    setState(() {
      _isPlayerTurn = false;
      _wasMyTurn = false;
      _selectedMinion = null;
      _interactionMode = _InteractionMode.none;
    });

    // 联机：对端动作经网络轮询驱动，不再本地跑 AI 回合
    if (widget.isOnline) return;

    // AI回合
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) {
        _executeAITurn();
      }
    });
  }

  /// 玩家回合开始：记录本回合可用费用，作为「花了多少」的基准。
  void _beginTurnTracking() {
    _turnManaAtStart = ref.read(aiGameProvider)?.getCurrentPlayer(widget.playerId).mana ?? 0;
    _turnTradesMade = 0;
    _turnTradesWon = 0;
  }

  /// 记录玩家这一回合的**决策质量**（不看输赢）。
  ///
  /// 这些数据会累积成能力画像，用于下一局挑对手强度。
  /// 关键：故意输掉也不会让这些数字变好 —— 费用没花完就是没花完，
  /// 所以无法通过自残来把 AI 调弱后刷奖励。
  void _recordTurnObservation() {
    try {
      final state = ref.read(aiGameProvider);
      if (state == null) return;

      // 用回合开始时的费用与当前剩余费用算出实际花费
      final manaLeft = state.getCurrentPlayer(widget.playerId).mana;
      final spent = (_turnManaAtStart - manaLeft).clamp(0, _turnManaAtStart);

      final obs = TurnObservation(
        manaAvailable: _turnManaAtStart,
        manaSpent: spent,
        tradesMade: _turnTradesMade,
        tradesWon: _turnTradesWon,
      );

      // 异步落库，不阻塞回合切换。
      // 用 mergeStats 而不是读改写，避免与其他异步统计写入互相覆盖。
      SaveManager.mergeStats({
        'skill.turns': 1,
        'skill.mana_available': obs.manaAvailable,
        'skill.mana_spent': obs.manaSpent,
        'skill.trades_made': obs.tradesMade,
        'skill.trades_won': obs.tradesWon,
        'skill.idle_turns': obs.isIdle ? 1 : 0,
      }).catchError((_) {});

      // 重置本回合计数
        _turnTradesMade = 0;
      _turnTradesWon = 0;
    } catch (_) {
      // 埋点性质的统计，失败不影响对局
    }
  }

  /// 检查暂停，阻塞直到恢复
  Future<void> _checkPause() async {
    while (_aiPaused && mounted) {
      await Future.delayed(const Duration(milliseconds: 200));
    }
  }

  /// 执行AI回合（可暂停）
  void _executeAITurn() async {
    setState(() => _aiPhaseText = LocaleService.I.t('game.ai_starting'));
    // Step 1: AI 回合开始（回蓝+抽牌）
    final initState = ref.read(aiGameProvider);
    if (initState == null) return;
    ref.read(aiGameProvider.notifier).startTurn(initState.activePlayer.id);

    await Future.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    await _checkPause();
    if (!mounted) return;
    setState(() => _aiPhaseText = LocaleService.I.t('game.ai_playing'));
    await _aiPlayCards();

    await Future.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    await _checkPause();
    if (!mounted) return;
    setState(() => _aiPhaseText = LocaleService.I.t('game.ai_attacking'));
    await _aiAttack();

    await Future.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    final curState = ref.read(aiGameProvider);
    if (curState == null) return;
    // Step 4: AI 结束回合 → 启动玩家回合
    ref.read(aiGameProvider.notifier).endTurn(curState.activePlayer.id);
    await Future.delayed(const Duration(milliseconds: 500));
    if (mounted) {
      ref.read(aiGameProvider.notifier).startTurn(widget.playerId);
      _beginTurnTracking();
      setState(() {
        _isPlayerTurn = true;
        _aiPaused = false;
      });
      _startTurnTimer();
    }
  }

  /// AI出牌逻辑 — 每次操作重新读取最新 state
  Future<void> _aiPlayCards() async {
    final notifier = ref.read(aiGameProvider.notifier);
    var state = ref.read(aiGameProvider);
    if (state == null) return;
    final aiId = state.activePlayer.id;
    final s = state; // promote to non-null

    // AI 出牌顺序由 AiBrain 按当前难度档位决定：
    //   novice   → 可能漏打、可能空放法术
    //   steady   → 按卡牌价值出，优先站场
    //   sharp    → 会算斩杀、不浪费费用
    //   ruthless → 全局最优序列，几乎不犯错
    // 旧实现是硬编码「按费用降序」，四档完全一样（等于没有难度）。
    final playable = _aiBrainFor(s).planPlayOrder(s, aiId);

    for (final card in playable) {
      state = ref.read(aiGameProvider);
      if (state == null) return;
      if (card.isMinion && state.activePlayer.boardCount >= 7) break;
      if (card.cost > state.activePlayer.mana) continue;
      final prev = state;
      if (card.isSpell) {
        if (!SpellSystem.canPlay(state, state.activePlayer, card)) continue;
        _showFloatingText(card.lname);
        notifier.playCard(aiId, card, targetId: SpellSystem.autoTarget(state, state.activePlayer, card));
      } else {
        if (card.isWeapon) _showFloatingText(card.lname);
        notifier.playCard(aiId, card);
      }
      AudioManager.I.playCard();
      _log(LocaleService.I.t('game.log_play_card', args: {'name': card.lname, 'cost': '${card.cost}'}));
      _visualizeStateChange(prev, ref.read(aiGameProvider));
      await Future.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;
    }
    // AI 剩余费用 >= 2 且场上还有随从时用英雄技能
    state = ref.read(aiGameProvider);
    if (state != null && state.activePlayer.mana >= 2) {
      final aiPlayer = state.activePlayer;
      final skill = HeroPowerFactory.create(aiPlayer.hero.skillType);
      final hpPrev = state;
      _showFloatingText(aiPlayer.hero.heroPowerName);
      final needsTarget = aiPlayer.board.isNotEmpty && _heroPowerNeedsTarget(skill);
      if (needsTarget) {
        // 选第一个随从为目标
        notifier.useHeroPower(aiId, targetId: aiPlayer.board.first.id);
      } else {
        notifier.useHeroPower(aiId);
      }
      _visualizeStateChange(hpPrev, ref.read(aiGameProvider));
    }
  }

  /// AI攻击逻辑 — 每次操作重新读取最新 state，逐次延迟以产生视觉节奏
  Future<void> _aiAttack() async {
    var state = ref.read(aiGameProvider);
    if (state == null) return;
    final notifier = ref.read(aiGameProvider.notifier);
    final aiId = state.activePlayer.id;

    for (final _ in state.activePlayer.board.where((c) => c.canAttack)) {
      state = ref.read(aiGameProvider);
      if (state == null) return;
      final aiPlayer = state.activePlayer;
      // 按 ID 重新查找可攻击的随从（避免卡牌引用过期）
      final attacker = aiPlayer.board.where((c) => c.canAttack).firstOrNull;
      if (attacker == null) break;

      final humanPlayer = state.opponent;

      // 攻击目标由 AiBrain 决定。
      // 旧实现是「纯随机选目标」—— 四个难度共用，玩家输了也归因不到
      // 自己的决策，赢了也不觉得自己强。这是「没有爽感」的根源。
      final action = _aiBrainFor(state).chooseAttack(state, aiId, attacker);
      if (action == null) continue; // 高档位：判断亏本，本回合不打

      switch (action) {
        case AiAttackMinion(:final targetId):
          final target = humanPlayer.board.where((c) => c.id == targetId).firstOrNull;
          if (target == null) continue;
          _triggerAttackAnimation(attacker.id, target.id);
          _showDamage(target.id, attacker.attack, DamageIndicatorState.damage);
          notifier.minionAttack(aiId, attacker, target.id);
          _detectAIDeath(target);
        case AiAttackHero():
          _triggerAttackAnimation(attacker.id, 'hero');
          _showDamage('hero_${humanPlayer.id}', attacker.attack, DamageIndicatorState.damage);
          notifier.minionAttackHero(aiId, attacker);
        case AiPlayCard():
          break; // chooseAttack 不会返回出牌动作
      }
      AudioManager.I.attack();
      AudioManager.I.damage();
      _log(LocaleService.I.t('game.log_ai_attack', args: {'attacker': attacker.lname}));
      await Future.delayed(const Duration(milliseconds: 400));
      if (!mounted) return;
    }
  }

  /// 当前局面下 AI 应使用的决策器。
  ///
  /// 每回合重新构建，因为局内「翻盘窗口」会让档位动态下降。
  AiBrain _aiBrainFor(GameState state) {
    final human = state.getCurrentPlayer(widget.playerId);
    final ai = state.opponent;
    final effective = _adaptiveAi.skillForSituation(
      playerHealth: human.health,
      opponentHealth: ai.health,
      playerBoardAttack: human.board.fold<int>(0, (s, c) => s + c.attack),
      opponentBoardAttack: ai.board.fold<int>(0, (s, c) => s + c.attack),
    );
    return AiBrain(skill: effective);
  }

  /// 展示成就解锁弹窗
  void _showAchievementUnlocks(List<Achievement> unlocked) {
    if (!mounted) return;
    for (final ach in unlocked) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(LocaleService.I.t('game.battle_log_gold', args: {'title': ach.title, 'desc': ach.description, 'reward': '${ach.goldReward}'})),
          backgroundColor: const Color(0xFF2D1B00),
          duration: const Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// AI攻击后的死亡检测
  void _detectAIDeath(domain.Card targetCard) {
    Future.delayed(const Duration(milliseconds: 200), () {
      if (!mounted) return;
      final st = ref.read(aiGameProvider);
      if (st == null) return;
      final playerId = widget.playerId;
      final playerBoard = st.player1.id == playerId ? st.player1.board : st.player2.board;
      final stillAlive = playerBoard.any((c) => c.id == targetCard.id);
      if (!stillAlive) {
        AudioManager.I.death();
        setState(() => _dyingCards[targetCard.id] = targetCard);
        Future.delayed(const Duration(milliseconds: 400), () {
          if (!mounted) return;
          setState(() => _dyingCards.remove(targetCard.id));
        });
      }
    });
  }

  @override
  void dispose() {
    // 中途退出对局（返回菜单等）：上报 gameplayStop。
    if (_adGameplayActive) getAdService().gameplayStop();
    _shakeCtrl.dispose();
    super.dispose();
  }
}

/// 施法/效果浮动文字（飘升淡出）
class _FloatingCastText extends StatefulWidget {
  const _FloatingCastText(this.text);
  final String text;

  @override
  State<_FloatingCastText> createState() => _FloatingCastTextState();
}

class _FloatingCastTextState extends State<_FloatingCastText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double> _opacity;
  late final Animation<double> _dy;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
    _opacity = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 8),
    ]).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut));
    _dy = Tween(begin: 0.0, end: -46.0)
        .animate(CurvedAnimation(parent: _c, curve: Curves.easeOut));
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Transform.translate(
          offset: Offset(0, _dy.value),
          child: Opacity(
            opacity: _opacity.value,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
              decoration: BoxDecoration(
                color: AppTheme.bgMedium.withAlpha(220),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.goldBright, width: 1.5),
                boxShadow: [
                  BoxShadow(color: Colors.black54, blurRadius: 10, spreadRadius: 1),
                ],
              ),
              child: Text(
                widget.text,
                style: const TextStyle(
                  color: AppTheme.goldBright,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  shadows: [
                    Shadow(color: Colors.black87, blurRadius: 3, offset: Offset(1, 1)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


/// 敌方手牌卡背：漆红底 + 金色回纹边 + 中心印章
class _CardBack extends StatelessWidget {
  const _CardBack({required this.width, required this.height});
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF7A1E16), Color(0xFF3E0E0A)],
        ),
        border: Border.all(color: AppTheme.goldAccent.withAlpha(200), width: 1.2),
        boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 6, offset: Offset(0, 3))],
      ),
      padding: const EdgeInsets.all(3),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: AppTheme.goldAccent.withAlpha(90)),
        ),
        alignment: Alignment.center,
        child: Container(
          width: width * 0.46,
          height: width * 0.46,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.black.withAlpha(60),
            border: Border.all(color: AppTheme.goldAccent.withAlpha(170)),
          ),
          alignment: Alignment.center,
          child: Text('戰',
              style: TextStyle(
                  fontSize: width * 0.24, height: 1.1, fontWeight: FontWeight.w900, color: AppTheme.goldBright)),
        ),
      ),
    );
  }
}

/// 呼吸缩放：倒计时将尽时提醒
class _Breathing extends StatefulWidget {
  const _Breathing({required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<_Breathing> createState() => _BreathingState();
}

class _BreathingState extends State<_Breathing> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  @override
  void initState() {
    super.initState();
    if (widget.active) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _Breathing old) {
    super.didUpdateWidget(old);
    if (widget.active && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!widget.active && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
        scale: Tween(begin: 1.0, end: 1.04).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
        child: widget.child,
      );
}
