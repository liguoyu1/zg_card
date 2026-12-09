import 'dart:async';

import 'package:flutter/material.dart' hide Card, Hero;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:warring_states_card/domain/services/hero_data_provider.dart' as provider;
import 'package:warring_states_card/data/online_game_service.dart';
import 'package:warring_states_card/domain/models/hero.dart' as h;

import '../../core/theme/app_theme.dart';
import '../../l10n/locale_service.dart';
import '../../data/analytics/analytics.dart';
import '../../data/analytics/analytics_event.dart';
import '../../data/persistence/save_manager.dart';
import '../../domain/services/abandon_penalty.dart';
import '../../domain/services/match_policy.dart';
import '../../domain/services/services.dart' show AIDifficulty;
import 'game_screen_args.dart';

/// 联机对战服务提供者
final onlineGameServiceProvider = Provider((ref) => OnlineGameService());

/// 匹配状态
enum MatchQueueStatus { idle, searching, matched, error, timeout }

/// 是否以 AI 降级的方式开局。
/// 用独立字段而不是往 [MatchQueueStatus] 里加状态，是为了让「匹配中」的
/// 界面在降级前后保持一致 —— 玩家不该看到界面跳一下告诉他要打 AI 了。

/// 匹配界面
class MatchmakingScreen extends ConsumerStatefulWidget {

  const MatchmakingScreen({super.key, required this.selectedHero});
  final h.Hero selectedHero;

  @override
  ConsumerState<MatchmakingScreen> createState() => _MatchmakingScreenState();
}

class _MatchmakingScreenState extends ConsumerState<MatchmakingScreen> {
  MatchQueueStatus _status = MatchQueueStatus.idle;
  String? _errorMessage;
  OnlineGameService get _service => ref.read(onlineGameServiceProvider);

  String? _opponentId;
  String? _opponentName;
  String? _opponentHeroId;
  String? _matchId;
  bool? _isHost;
  String _playerName = '';
  bool _loggedIn = false;

  /// 进入本次匹配的时间点，用于统计 `match_start → 出结果` 的等待时长。
  DateTime? _matchStartedAt;

  /// 本局是否由 AI 降级而来（真人窗口内没匹配到）。
  /// 降级对局不计入 PK 胜场榜，见 [MatchPolicy.isRanked]。
  bool _fallbackAi = false;

  /// 降级时使用的 AI 难度
  AIDifficulty _fallbackDifficulty = AIDifficulty.normal;

  /// 中途退出惩罚的剩余冷却。> 0 时不发起匹配，只显示倒计时。
  Duration _cooldownLeft = Duration.zero;
  Timer? _cooldownTimer;

  @override
  void initState() {
    super.initState();
    _bootMatching();
  }

  /// 进匹配页的第一件事：先看有没有「中途退出」的冷却。
  ///
  /// 为什么在客户端拦而不是服务端：这事只需要让「随手退」有点成本，
  /// 不是反作弊。为它加服务端计数与鉴权不值得，本地一份就够。
  Future<void> _bootMatching() async {
    final left = await AbandonPenalty.remainingCooldown();
    if (!mounted) return;
    if (left <= Duration.zero) {
      await _startMatching();
      return;
    }
    setState(() => _cooldownLeft = left);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) { t.cancel(); return; }
      final next = _cooldownLeft - const Duration(seconds: 1);
      if (next <= Duration.zero) {
        t.cancel();
        setState(() => _cooldownLeft = Duration.zero);
        _startMatching();
      } else {
        setState(() => _cooldownLeft = next);
      }
    });
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  Future<void> _startMatching() async {
    setState(() {
      _status = MatchQueueStatus.searching;
      _fallbackAi = false;
    });
    _matchStartedAt = DateTime.now();
    Analytics.log(Ev.matchStart, {P.mode: 'pk'});

    // 匹配基础设施（游客登录 / 入队 / 网络）任一环节失败，都直接降级为 AI。
    //
    // 这是冷启动期最真实的路径：服务端队列不可用时，旧代码会跳到
    // 「Failed to join queue」错误页 —— 玩家看到的是一个只有「重试」
    // 的死路口。但玩家来是为了打牌，不是来调试匹配系统的：
    // 匹配挂了，就该让他打 AI，而不是把他挡在门外。
    try {
      final joined = await _ensureQueued();
      if (!joined) {
        _fallbackToAi(
          Duration.zero,
          reason: 'queue_unavailable',
        );
        return;
      }
      _pollMatchStatus();
    } catch (e) {
      debugPrint('Match start failed, falling back to AI: $e');
      _fallbackToAi(Duration.zero, reason: 'exception');
    }
  }

  /// 完成游客登录并入队。返回 false 表示基础设施不可用（而非「没匹配到人」）。
  Future<bool> _ensureQueued() async {
    if (!_loggedIn) {
      _playerName = LocaleService.I.t('matchmaking.default_name',
          args: {'id': '${DateTime.now().millisecondsSinceEpoch % 10000}'});
      final loginResult = await _service.guestLogin(_playerName);
      if (!loginResult) return false;
      _loggedIn = true;
    }

    return _service.joinMatchQueue(
      odID: _service.myId ?? '',
      odName: _playerName,
      odHeroId: widget.selectedHero.id,
      rating: 1000,
    );
  }

  /// 在 [MatchPolicy.realOpponentWindow] 内找真人；找不到就**静默降级为 AI**。
  ///
  /// 旧实现是「轮询 20 秒 → 超时 → 玩家点重试 → 还是没人」，冷启动期
  /// 每个新玩家都会准时在这条路上流失。现在改为：3 秒内没真人就直接开打，
  /// 玩家全程看到的都是「正在匹配…」，不会被打断。
  Future<void> _pollMatchStatus() async {
    final startedAt = _matchStartedAt ?? DateTime.now();
    while (mounted && _status == MatchQueueStatus.searching) {
      await Future.delayed(MatchPolicy.pollInterval);
      if (!mounted || _status != MatchQueueStatus.searching) return;

      final elapsed = DateTime.now().difference(startedAt);

      // 真人窗口已过：不再等，直接降级（不发额外请求，省一次往返）
      if (MatchPolicy.phaseFor(elapsed) == MatchPhase.fallbackAi) {
        _fallbackToAi(elapsed);
        return;
      }

      final result = await _service.checkMatchStatus(
        odID: _service.myId ?? '',
        odHeroId: widget.selectedHero.id,
        rating: 1000,
      );

      if (!mounted || _status != MatchQueueStatus.searching) return;

      if (result != null && result.opponentId != null) {
        Analytics.log(Ev.matchFound, {
          P.waitMs: DateTime.now().difference(startedAt).inMilliseconds,
        });
        setState(() {
          _status = MatchQueueStatus.matched;
          _matchId = result.matchId;
          _isHost = result.isHost;
          _opponentId = result.opponentId;
          _opponentName = result.opponentName;
          _opponentHeroId = result.opponentHeroId;
        });
        return;
      }
    }
  }

  /// 真人窗口耗尽：退出队列并以 AI 开局。
  ///
  /// 不再跳「超时」页 —— 那个页面本身就是流失点。界面保持「匹配成功」，
  /// 玩家感知不到区别；区别只在结算时的排名归属（不计 PK 榜）。
  void _fallbackToAi(Duration elapsed, {String reason = 'no_opponent'}) {
    // 主动退队，避免占用队列席位（离线玩家堆积会让真人偶遇越来越难）
    if (_service.myId != null) {
      _service.leaveMatchQueue(_service.myId!);
    }

    // AI 难度按玩家战绩自适应：给新手一个能赢的对手，而不是固定「简单」
    _loadAdaptiveDifficulty();

    Analytics.log(Ev.matchFallbackAi, {
      P.waitMs: elapsed.inMilliseconds,
      P.reason: reason,
    });

    // 对手名：从英雄库随机取一个，看起来就是一个真实玩家
    // （显示「未知」会让玩家立刻意识到匹配系统坏了）
    final heroes = provider.HeroDataProvider.getAllHeroes();
    final pick = heroes[DateTime.now().millisecondsSinceEpoch % heroes.length];

    setState(() {
      _fallbackAi = true;
      // 复用「匹配成功」界面，措辞不变（见 MatchPolicy.matchedCopy 注释）
      _status = MatchQueueStatus.matched;
      _matchId = null;
      _isHost = true; // 本地 AI 对局恒为先手
      _opponentId = null;
      _opponentHeroId = pick.id;
      _opponentName = pick.lname;
    });
  }

  /// 按玩家战绩选择 AI 难度（与 [_playOffline] 一致：0-5 简单，6-20 普通…）：
  /// 新手打简单才可能赢 → 有胜任感；老玩家打普通以上才有紧张感。
  void _loadAdaptiveDifficulty() {
    _fallbackDifficulty = AIDifficulty.normal;
    SaveManager.loadPlayerData().then((pd) {
      if (!mounted) return;
      final wins = pd?.winCount ?? 0;
      _fallbackDifficulty = wins <= 5
          ? AIDifficulty.simple
          : wins <= 20
              ? AIDifficulty.normal
              : wins <= 50
                  ? AIDifficulty.hard
                  : AIDifficulty.abyss;
    }).catchError((_) {});
  }

  void _cancelMatching() {
    Analytics.log(Ev.matchCancel, {
      P.reason: 'user_cancel',
      P.waitMs: _matchStartedAt == null
          ? 0
          : DateTime.now().difference(_matchStartedAt!).inMilliseconds,
    });
    setState(() => _status = MatchQueueStatus.idle);
    if (_service.myId != null) {
      _service.leaveMatchQueue(_service.myId!);
    }
    Navigator.pop(context);
  }

  void _startOnlineGame() {
    // ── 降级分支：真人窗口内没匹配到，直接以本地 AI 开局 ──
    // 复用单机对局的入口（/battle/game），而不是联机入口：
    //   · 不需要 matchId / oppId，避免用空 ID 去跑联机引擎；
    //   · isPk 判定依赖 playerId 不是 player_1/player_2，这里用 player_1
    //     就自动落到单机分支，**不计入 PK 胜场榜**（防刷榜）。
    if (_fallbackAi) {
      Navigator.pop(context);
      context.push('/battle/game', extra: GameScreenArgs(
        playerId: 'player_1',
        playerHero: widget.selectedHero,
        difficulty: _fallbackDifficulty,
        // 虽然是单机引擎在跑，但玩家是从匹配页进来的，退出要算中途退出
        isPkFlow: true,
      ));
      return;
    }

    if (_matchId == null || _opponentId == null || _opponentHeroId == null) return;

    // 查找对手英雄
    final allHeroes = provider.HeroDataProvider.getAllHeroes();
    final opponentHero = allHeroes.firstWhere(
      (h) => h.id == _opponentHeroId,
      orElse: () => allHeroes.first,
    );

    // 取匹配结果的 isHost（host 始终为 engine player1，先手）
    final isHost = _isHost ?? false;

    // 导航到对战页（游戏由 aiGameProvider 驱动）
    context.pushReplacement('/battle/online-game', extra: GameScreenArgs(
      playerId: _service.myId ?? 'player',
      playerHero: widget.selectedHero,
      opponentHero: opponentHero,
      isOnline: true,
      isHost: isHost,
      isPkFlow: true,
      matchId: _matchId,
      oppId: _opponentId,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      appBar: AppBar(
        title: Text(LocaleService.I.t('matchmaking.title')),
        backgroundColor: AppTheme.agedWood,
        foregroundColor: AppTheme.parchment,
      ),
      body: Center(child: _buildContent()),
    );
  }

  /// 中途退出的冷却界面：告诉玩家要等多久、为什么，而不是干等一个转圈。
  Widget _buildCooldown() {
    final shown = _cooldownLeft.inSeconds < 1 ? 1 : _cooldownLeft.inSeconds;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.hourglass_bottom_rounded, size: 72, color: AppTheme.goldAccent),
        const SizedBox(height: 24),
        Text(LocaleService.I.t('match.penalty_title'),
            style: const TextStyle(color: AppTheme.parchment, fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            LocaleService.I.t('match.penalty_content', args: {'seconds': '$shown'}),
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 14, height: 1.5),
          ),
        ),
        const SizedBox(height: 20),
        // 倒计时本身要大而清楚，玩家才知道这不是卡住了
        Text('$shown',
            style: const TextStyle(
                color: AppTheme.goldAccent, fontSize: 48, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Text(LocaleService.I.t('match.penalty_note'),
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
        const SizedBox(height: 28),
        OutlinedButton.icon(
          onPressed: () { if (context.canPop()) context.pop(); },
          icon: const Icon(Icons.arrow_back),
          label: Text(LocaleService.I.t('common.cancel')),
          style: OutlinedButton.styleFrom(foregroundColor: AppTheme.parchment),
        ),
      ],
    );
  }

  void _playOffline() async {
    // 根据玩家战绩自适应 AI 难度
    final pd = await SaveManager.loadPlayerData();
    final wins = pd?.winCount ?? 0;
    // 0-5→简单 6-20→普通 21-50→困难 50+→地狱
    final difficulty = wins <= 5 ? AIDifficulty.simple
        : wins <= 20 ? AIDifficulty.normal
        : wins <= 50 ? AIDifficulty.hard
        : AIDifficulty.abyss;

    if (!mounted) return;
    Navigator.pop(context);
    context.push('/battle/game', extra: GameScreenArgs(
      playerId: 'player_1',
      playerHero: widget.selectedHero,
      difficulty: difficulty,
    ));
  }

  Widget _buildContent() {
    // 冷却优先于一切状态：没冷却完就不发起匹配
    if (_cooldownLeft > Duration.zero) return _buildCooldown();
    switch (_status) {
      case MatchQueueStatus.idle:
        return Text(LocaleService.I.t('matchmaking.connecting'), style: const TextStyle(color: AppTheme.parchment));

      case MatchQueueStatus.searching:
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(width: 80, height: 80,
                child: CircularProgressIndicator(strokeWidth: 4, color: AppTheme.goldAccent)),
            const SizedBox(height: 24),
            Text(LocaleService.I.t('matchmaking.searching'),
                style: const TextStyle(color: AppTheme.parchment, fontSize: 18)),
            const SizedBox(height: 8),
            Text('${LocaleService.I.t('matchmaking.current_hero', args: {'name': widget.selectedHero.lname})}',
                style: const TextStyle(color: AppTheme.textSecondary)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.goldAccent.withAlpha(30),
                borderRadius: BorderRadius.circular(8),
              ),
              // 真人窗口只有 3 秒，之后会静默降级。这里**不显示秒数**：
              // 数字每跳一次都在提醒玩家「等了很久」，反而加速流失。
              child: Text(LocaleService.I.t('matchmaking.searching_hint'),
                  style: const TextStyle(color: AppTheme.goldAccent, fontSize: 13)),
            ),
            const SizedBox(height: 32),
            OutlinedButton(
              onPressed: _cancelMatching,
              child: Text(LocaleService.I.t('matchmaking.cancel')),
            ),
          ],
        );

      case MatchQueueStatus.timeout:
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.hourglass_empty, size: 80, color: Colors.grey),
            const SizedBox(height: 24),
            Text(LocaleService.I.t('matchmaking.timeout_title'),
                style: const TextStyle(color: AppTheme.parchment, fontSize: 20)),
            const SizedBox(height: 8),
            Text(LocaleService.I.t('matchmaking.timeout_desc'),
                style: const TextStyle(color: AppTheme.textSecondary, fontSize: 14)),
            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: _startMatching,
              icon: const Icon(Icons.refresh),
              label: Text(LocaleService.I.t('matchmaking.retry')),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.goldAccent,
                foregroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _playOffline,
              icon: const Icon(Icons.android),
              label: Text(LocaleService.I.t('matchmaking.play_ai')),
              style: OutlinedButton.styleFrom(foregroundColor: AppTheme.parchment),
            ),
          ],
        );

      case MatchQueueStatus.matched:
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.check_circle, size: 80, color: Colors.green),
            const SizedBox(height: 24),
            Text(LocaleService.I.t('matchmaking.matched'),
                style: const TextStyle(color: Colors.green, fontSize: 24, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            Text(LocaleService.I.t('matchmaking.opponent', args: {'name': _opponentName ?? LocaleService.I.t('matchmaking.opponent_unknown')}),
                style: const TextStyle(color: AppTheme.parchment, fontSize: 16)),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _startOnlineGame,
              icon: const Icon(Icons.play_arrow),
              label: Text(LocaleService.I.t('matchmaking.start')),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.goldAccent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
              ),
            ),
          ],
        );

      case MatchQueueStatus.error:
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 80, color: Colors.red),
            const SizedBox(height: 24),
            Text(_errorMessage ?? LocaleService.I.t('matchmaking.error'),
                style: const TextStyle(color: Colors.red, fontSize: 16)),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: _startMatching, child: Text(LocaleService.I.t('matchmaking.retry_btn'))),
          ],
        );
    }
  }
}
