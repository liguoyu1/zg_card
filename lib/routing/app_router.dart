import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../core/navigator_key.dart';
import '../data/analytics/analytics.dart';
import '../domain/models/hero.dart' as hero;
import '../presentation/screens/achievement_screen.dart';
import '../presentation/screens/adventure_screen.dart';
import '../presentation/screens/battle_pass_screen.dart';
import '../presentation/screens/card_library_screen.dart';
import '../presentation/screens/deck_editor_screen.dart';
import '../presentation/screens/game_screen.dart';
import '../presentation/screens/game_screen_args.dart';
import '../presentation/screens/hero_select_screen.dart';
import '../presentation/screens/home_screen.dart';
import '../presentation/screens/leaderboard_screen.dart';
import '../presentation/screens/hero_stats_screen.dart';
import '../presentation/screens/legal_screen.dart';
import '../presentation/screens/privacy_screen.dart';
import '../presentation/screens/terms_screen.dart';
import '../presentation/screens/xsolla_callback_screen.dart';
import '../presentation/screens/login_screen.dart';
import '../presentation/screens/online_game_screen.dart';
import '../presentation/screens/quest_screen.dart';
import '../presentation/screens/shop_screen.dart';
import '../presentation/screens/transactions_screen.dart';
import '../presentation/screens/training_screen.dart';
import '../presentation/widgets/responsive_layout.dart';

class AppRouter {
  static GoRouter router({Listenable? refreshListenable}) => GoRouter(
    refreshListenable: refreshListenable,
    navigatorKey: rootNavigatorKey,
    initialLocation: '/',
    // 路由级 page_view：用来回答「玩家进来了但停在哪一页」。
    observers: [_AnalyticsRouteObserver()],
    routes: [
      ShellRoute(
        builder: (context, state, child) => ResponsiveShell(child: child, initialPath: state.uri.path),
        routes: [
          GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
          GoRoute(path: '/battle/hero-select', builder: (_, state) => HeroSelectScreen(isPkMode: state.uri.queryParameters['mode'] == 'pk')),
          GoRoute(path: '/battle/training', builder: (_, __) => const TrainingScreen()),
          GoRoute(path: '/collection', builder: (_, __) => const CardLibraryScreen()),
          GoRoute(path: '/collection/deck-editor', builder: (_, __) => const DeckEditorScreen()),
          GoRoute(path: '/progress/achievement', builder: (_, __) => const AchievementScreen()),
          GoRoute(path: '/progress/quest', builder: (_, __) => const QuestScreen()),
          GoRoute(path: '/progress/leaderboard', builder: (_, __) => const LeaderboardScreen()),
          GoRoute(path: '/progress/hero-stats', builder: (_, __) => const HeroStatsScreen()),
          GoRoute(path: '/progress/battle-pass', builder: (_, __) => const BattlePassScreen()),
          GoRoute(path: '/shop/adventure', builder: (_, __) => const AdventureScreen()),
          GoRoute(path: '/shop/shop', builder: (_, __) => const ShopScreen()),
          GoRoute(path: '/shop/transactions', builder: (_, __) => const TransactionsScreen()),
          GoRoute(path: '/legal', builder: (_, __) => const LegalScreen()),
      // 服务条款（/terms）— 全屏独立页
      GoRoute(path: '/terms', builder: (_, __) => const TermsScreen()),
      // 隐私政策与数据管理说明（/privacy）— 全屏独立页
      GoRoute(path: '/privacy', builder: (_, __) => const PrivacyScreen()),
        ],
      ),
      // 对战页面在 ShellRoute 外，不显示底部导航栏
      GoRoute(
        path: '/battle/game',
        builder: (_, state) {
          final args = state.extra as GameScreenArgs;
          return GameScreen(
            playerId: args.playerId,
            playerHero: args.playerHero,
            difficulty: args.difficulty,
            missionContext: args.missionContext,
            runHp: args.runHp,
            opponentHero: args.opponentHero,
            isPkFlow: args.isPkFlow,
          );
        },
      ),
      GoRoute(
        path: '/battle/online-match',
        builder: (_, state) {
          final selectedHero = state.extra as hero.Hero;
          return MatchmakingScreen(selectedHero: selectedHero);
        },
      ),
      GoRoute(
        path: '/battle/online-game',
        builder: (_, state) {
          final args = state.extra as GameScreenArgs;
          return GameScreen(
            playerId: args.playerId,
            playerHero: args.playerHero,
            isOnline: args.isOnline,
            opponentHero: args.opponentHero,
            isHost: args.isHost,
            isPkFlow: args.isPkFlow,
            matchId: args.matchId,
            oppId: args.oppId,
          );
        },
      ),
      // 登录页面 — 全屏无底部导航
      GoRoute(path: '/auth/login', builder: (_, __) => const LoginScreen()),
      // Xsolla OAuth 回调（登录后携带 access_token 回到本页完成验证）
      GoRoute(
          path: '/auth/xsolla',
          builder: (_, __) => const XsollaCallbackScreen()),
    ],
  );
}


/// 把每次路由跳转上报为一次 page_view（落到自有 analytics_events 表）。
class _AnalyticsRouteObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _track(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    if (newRoute != null) _track(newRoute);
  }

  void _track(Route<dynamic> route) {
    final name = route.settings.name;
    if (name == null || name.isEmpty) return;
    Analytics.page(name);
  }
}
