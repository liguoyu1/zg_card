import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/audio/audio_manager.dart';
import '../../core/theme/app_theme.dart';
import '../../data/persistence/save_manager.dart';
import '../../data/card_image_service.dart';
import '../../data/xsolla_payment_service.dart';
import '../../data/support_service.dart';
import '../../shared/widgets/queued_asset_image.dart';
import '../../shared/widgets/ad_banner_slot.dart';
import '../../shared/widgets/announcement_bar.dart';
import '../../data/activity_service.dart';
import '../../data/analytics/analytics.dart';
import '../../data/analytics/analytics_event.dart';
import '../../domain/models/card.dart' as domain;
import '../../domain/services/card_data_provider.dart';
import '../../domain/services/balance_sync_service.dart';
import '../../domain/services/card_pool.dart';
import '../../domain/services/purchase_service.dart';
import '../../l10n/locale_service.dart';
import '../providers/auth_provider.dart';
import '../../domain/services/auth_service.dart' show AuthState;
import '../widgets/theme_widgets.dart';
import '../widgets/tutorial_overlay.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  PlayerData? _cachedData;
  bool _loading = true;

  /// 新手引导是否展示（首启显示一次，完成后持久化）
  bool _showTutorial = false;

  /// 应用商店链接（已上线）
  static const String _iosStoreUrl =
      'https://apps.apple.com/app/id6782076699';
  static const String _androidStoreUrl =
      'https://play.google.com/store/apps/details?id=com.zgcard.warring_states_card';

  /// Android 下载：主 dl 直连（国内稳定）；itch.io 备选（海外）
  static const String _dlBase = 'https://dl-production-4a3d.up.railway.app/dl';
  static const String _androidDownloadUrl = _androidStoreUrl;
  static const String _itchDownloadUrl =
      'https://guoyuli.itch.io/warring-states-card/purchase';

  /// dl 历史版本（最多 3 个；新版本出现时最旧的移除）
  static const List<({String file, String label})> _dlHistory = [
    (
      file: '$_dlBase/app-arm64-v8a-release-1.0.0-20260817.apk',
      label: 'v1.0.0 (2026-08-17)'
    ),
  ];

  /// 支持的语言（下拉框显示母语名）
  static const List<({String code, String label})> _languages = [
    (code: 'en', label: 'English'),
    (code: 'zh', label: '简体中文'),
    (code: 'zh_TW', label: '繁體中文'),
    (code: 'fr', label: 'Français'),
    (code: 'de', label: 'Deutsch'),
    (code: 'ja', label: '日本語'),
    (code: 'ru', label: 'Русский'),
    (code: 'es', label: 'Español'),
    (code: 'fil', label: 'Filipino'),
    (code: 'ms', label: 'Bahasa Melayu'),
    (code: 'th', label: 'ไทย'),
  ];

  /// 切换语言：生效并持久化
  Future<void> _changeLanguage(String code) async {
    await LocaleService.I.init(localeCode: code);
    await SharedPreferences.getInstance()
        .then((p) => p.setString('locale_code', code));
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    // 首页首屏**不需要任何卡牌图片**：头图是纯装饰，首屏只有 4 个入口按钮，
    // 唯一用到卡图的地方是「每周试炼」弹窗（用户主动点开才渲染）。
    //
    // 以前这里预加载「全部英雄 + 一半卡牌」共 82 张图（实测约 2.9MB），
    // 与 wasm / main.dart.wasm 抢带宽，是首屏最大的单项流量——
    // 而用户在这一屏上看不到其中任何一张。
    //
    // 已移除。下游页面各自负责：
    //   · hero_select_screen 进入时 queueAll(getAllHeroPaths())
    //   · game_screen 进入时只加载本局双方用到的卡
    //   · responsive_layout 切到卡牌页时补齐全部卡图
    _init();
  }

  Future<void> _init() async {
    // 新手引导：首次启动展示（完成后置位）
    try {
      final done =
          await SharedPreferences.getInstance()
              .then((p) => p.getBool('tutorial_done') ?? false);
      if (!done && mounted) {
        setState(() => _showTutorial = true);
        Analytics.log(Ev.tutorialShow);
      }
    } catch (_) {}
    // Xsolla 支付返回：优先消费 URL 状态并立即跳回商店（不依赖登录/云同步，避免卡在主页）
    final xsollaStatus =
        kIsWeb ? XsollaPaymentService.consumeReturnStatus() : null;
    // 兜底：支付标记存在（status 偶发丢失）也回商店页
    final pending = await SaveManager.consumeXsollaPending();
    if ((xsollaStatus != null || pending) && mounted) {
      if (xsollaStatus != null)
        XsollaPaymentService.pendingReturnStatus = xsollaStatus;
      context.go('/shop/shop');
    }
    // 先用本地存档渲染，避免账号同步期间空白/初始状态停留
    var d = await SaveManager.loadPlayerData();
    if (mounted) {
      setState(() {
        _cachedData = d;
        _loading = false;
      });
      // 首屏可交互时刻：与 app_boot 一起构成「进得去吗」的判断，
      // 与「愿不愿意玩」的 battle_start 分开统计。
      Analytics.log(Ev.homeReady, {
        P.isGuest: ref.read(authProvider)?.email == null,
      });
    }
    // 恢复登录态并等待首次云端同步完成，同步后刷新为账号最新资产
    await ref.read(authProvider.notifier).loadSession();
    final auth = ref.read(authProvider);
    // 仅注册登录用户首次初始化赠送 20 张卡牌（游客不送，需注册登录后获得）
    // seed 内部判定：无卡或旧版初始档重新随机英雄+学派卡，老玩家不动
    if (auth?.email != null) {
      await CardPool.seedStarterCards();
    }
    await BalanceSyncService.waitForInitialSync();
    d = await SaveManager.loadPlayerData();
    if (mounted && d != null)
      setState(() {
        _cachedData = d;
      });
    if (d != null && d.firstRun) {
      final pd = d.copyWith(firstRun: false);
      await SaveManager.savePlayerData(pd);
      setState(() => _cachedData = pd);
    }
    _checkWeeklyTrial();
  }

  Future<void> _checkWeeklyTrial() async {
    // 游客不弹本周试用（需注册登录后获得）
    final auth = ref.read(authProvider);
    if (auth?.email == null) return;
    final data = await SaveManager.loadPlayerData();
    if (data == null) return;
    final week = CardPool.currentWeekNumber();
    if (data.lastTrialWeek == week) return;
    final trialIds = await CardPool.getWeeklyTrials();
    if (trialIds.isEmpty) return;
    final allCards = CardDataProvider.getAllCards();
    final cards = trialIds
        .map((id) => allCards.firstWhere(
              (c) => c.id == id,
              orElse: () => allCards.first,
            ))
        .toList()
      ..sort((a, b) {
        if (a.rarity.index != b.rarity.index)
          return a.rarity.index.compareTo(b.rarity.index);
        return a.cost.compareTo(b.cost);
      });
    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _WeeklyTrialDialog(cards: cards),
    );
    final pd = await SaveManager.loadPlayerData();
    if (pd != null) {
      await SaveManager.savePlayerData(pd.copyWith(lastTrialWeek: week));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();
    return Stack(
      children: [
        Scaffold(
      body: WThemeBackground(
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              _buildGoldDivider(),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async {
                    await BalanceSyncService.refreshNow();
                    if (mounted) setState(() {});
                  },
                  color: AppTheme.goldAccent,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(top: 16, bottom: 24),
                    child: Column(
                      children: [
                        // 主行动优先：新用户首屏第一眼看到「开始对战」
                        WStaggerIn(index: 0, child: _buildHeroBanner()),
                        const SizedBox(height: 12),
                        // 次行动：PK / 冒险（双列）
                        WStaggerIn(
                          index: 1,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(children: [
                              Expanded(
                                  child: _buildModeTile(
                                      icon: Icons.sports_kabaddi,
                                      label: LocaleService.I.t('home.pk').replaceAll('⚔', '').trim(),
                                      color: AppTheme.goldAccent,
                                      onTap: () {
                                        Analytics.log(Ev.battleStart, {P.mode: 'pk'});
                                        context.push('/battle/hero-select?mode=pk');
                                      })),
                              const SizedBox(width: 12),
                              Expanded(
                                  child: _buildModeTile(
                                      icon: Icons.explore_outlined,
                                      label: LocaleService.I.t('home.btn_adventure'),
                                      color: AppTheme.jade,
                                      onTap: () {
                                        Analytics.log(Ev.battleStart, {P.mode: 'adventure'});
                                        context.push('/shop/adventure');
                                      })),
                            ]),
                          ),
                        ),
                        const SizedBox(height: 14),
                        // 账号相关提示：主 CTA 之后，避免遮挡第一眼
                        if (ref.watch(authProvider)?.email == null)
                          _buildGuestHint(),
                        if (ref.watch(authProvider)?.email != null)
                          _buildCheckinBar(),
                        const SizedBox(height: 4),
                        // 次级功能入口：任务 / 成就 / 排行榜 / 训练（4 宫格）
                        WStaggerIn(
                          index: 2,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(children: [
                              for (final e in [
                                (Icons.event_note_outlined, LocaleService.I.t('home.btn_quests'), AppTheme.manaBlue, '/progress/quest'),
                                (Icons.emoji_events_outlined, LocaleService.I.t('home.btn_achievements'), AppTheme.goldBright, '/progress/achievement'),
                                (Icons.leaderboard_outlined, LocaleService.I.t('home.btn_leaderboard'), AppTheme.healthRed, '/progress/leaderboard'),
                                (Icons.school_outlined, LocaleService.I.t('home.btn_training'), AppTheme.daojia, '/battle/training'),
                              ])
                                Expanded(child: _buildChipEntry(e.$1, e.$2, e.$3, () => context.push(e.$4))),
                            ]),
                          ),
                        ),
                        const SizedBox(height: 8),
                        // 游戏选择菜单下方：广告横幅（真实 Adsterra 横幅，高度自适应素材）
                        const Padding(
                          padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                          child: SizedBox(
                              width: double.infinity,
                              child: AdBannerSlot()),
                        ),
                        const SizedBox(height: 16),
                        // 下载 Android/iOS 的页面按钮仅 Web 端展示（Android/iOS 原生不提供）
                        if (kIsWeb) ...[
                          _buildDownloadSection(),
                          const SizedBox(height: 24),
                        ],
                        _buildVersionText(),
                      ],
                    ),
                  ),
                ),
              ),
              // 底部系统公告（有则显示、多条循环、无则不显示）
              const AnnouncementBar(),
            ],
          ),
        ),
      ),
        ),
        // 新手引导（首次启动展示一次）
        if (_showTutorial)
          TutorialOverlay(onComplete: () {
            SharedPreferences.getInstance().then(
                (p) => p.setBool('tutorial_done', true));
            Analytics.log(Ev.tutorialDone);
            if (mounted) setState(() => _showTutorial = false);
          }),
      ],
    );
  }

  /// 游客提示：注册登录后解锁新手 20 张卡牌与每周试用卡牌
  Widget _buildGuestHint() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [AppTheme.goldAccent.withAlpha(34), AppTheme.bgMedium]),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.goldAccent.withAlpha(90)),
      ),
      child: Row(children: [
        Expanded(
            child: Row(children: [
          const Icon(Icons.card_giftcard_rounded, color: AppTheme.goldBright, size: 22),
          const SizedBox(width: 10),
          Expanded(
              child: Text(LocaleService.I.t('home.guest_hint'),
                  style: const TextStyle(color: AppTheme.textPrimary, fontSize: 12, height: 1.35))),
        ])),
        const SizedBox(width: 10),
        ElevatedButton(
          onPressed: () => context.push('/auth/login'),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(0, 34),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          child: Text(LocaleService.I.t('home.guest_register'),
              style: const TextStyle(fontSize: 12.5)),
        ),
      ]),
    );
  }

  /// 登录用户每日打卡（连续打卡第 8 天起额外 +2000）
  Widget _buildCheckinBar() {
    final auth = ref.watch(authProvider);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [AppTheme.goldAccent.withAlpha(34), AppTheme.bgMedium]),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.goldAccent.withAlpha(90)),
      ),
      child: Row(children: [
        const Icon(Icons.event_available_outlined,
            color: AppTheme.goldAccent, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(LocaleService.I.t('home.checkin_tip'),
              style: const TextStyle(color: AppTheme.textPrimary, fontSize: 12)),
        ),
        ElevatedButton(
          onPressed: () => _doCheckin(auth?.token),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(0, 34),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          child: Text(LocaleService.I.t('home.btn_checkin'),
              style: const TextStyle(fontSize: 12)),
        ),
      ]),
    );
  }

  /// 登录用户每日打卡（连续打卡第 8 天起额外 +2000）
  Future<void> _doCheckin(String? token) async {
    if (token == null) return;
    final msg = ScaffoldMessenger.of(context);
    final result = await ActivityService.I.checkin(token);
    if (!mounted) return;
    await BalanceSyncService.refreshNow();
    if (mounted) setState(() {});
    // 必须同时检查 success：服务端出错时返回的是 {error: ...}，
    // 反序列化后 success=false / gold=0，只判断 null 会把它当成
    // 「签到成功但 +0 金币」——玩家看到的就是「+0 金币」而不是失败提示。
    if (result == null || !result.success) {
      msg.showSnackBar(SnackBar(content: Text(LocaleService.I.t('home.checkin_failed'))));
    } else if (result.already) {
      msg.showSnackBar(SnackBar(content: Text(LocaleService.I.t('home.checkin_done', args: {'streak': '${result.streak}'}))));
    } else {
      final text = result.bonus > 0
          ? LocaleService.I.t('home.checkin_bonus',
              args: {'streak': '${result.streak}', 'gold': '${result.goldTotal}'})
          : LocaleService.I.t('home.checkin_ok', args: {'gold': '${result.gold}'});
      msg.showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Widget _buildHeader() {
    final auth = ref.watch(authProvider);
    final loggedIn = auth != null;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(children: [
        _buildSchoolEmblem(),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(LocaleService.I.t('home.title'),
              style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                  color: AppTheme.textPrimary,
                  letterSpacing: 2)),
          const SizedBox(height: 1),
          Text(LocaleService.I.t('home.subtitle'),
              style: const TextStyle(
                  fontSize: 10.5, color: AppTheme.goldAccent, letterSpacing: 1.2, fontWeight: FontWeight.w600)),
        ])),
        _buildUserMenu(loggedIn, auth),
      ]),
    );
  }

  /// 语言选择：独立弹窗（菜单内嵌 Dropdown 会因菜单宽度受限而溢出）
  Future<void> _showLanguagePicker() async {
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.agedWood,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(children: [
          const Icon(Icons.language, color: AppTheme.goldAccent, size: 20),
          const SizedBox(width: 8),
          Text(LocaleService.I.t('home.language'),
              style: const TextStyle(color: AppTheme.parchment, fontSize: 17)),
        ]),
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: _languages.length,
            itemBuilder: (_, i) {
              final l = _languages[i];
              final active = l.code == LocaleService.I.localeCode;
              return ListTile(
                dense: true,
                onTap: () => Navigator.pop(ctx, l.code),
                title: Text(l.label,
                    style: TextStyle(
                        color: active ? AppTheme.goldBright : AppTheme.parchment,
                        fontWeight:
                            active ? FontWeight.bold : FontWeight.normal)),
                trailing: active
                    ? const Icon(Icons.check,
                        color: AppTheme.goldBright, size: 18)
                    : null,
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(LocaleService.I.t('common.cancel'),
                style: const TextStyle(color: AppTheme.textMuted)),
          ),
        ],
      ),
    );
    if (picked != null && mounted) await _changeLanguage(picked);
  }

  Widget _buildUserMenu(bool loggedIn, AuthState? auth) {
    return PopupMenuButton<String>(
      offset: const Offset(0, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      onSelected: (v) async {
        switch (v) {
          case 'login':
            context.push('/auth/login');
            break;
          case 'sound':
            AudioManager.I.toggleMute();
            setState(() {});
            break;
          case 'invite':
            await _shareInvite(loggedIn, auth);
            break;
          case 'transactions':
            if (loggedIn) {
              context.push('/shop/transactions');
            } else {
              // 未登录：提示先登录查看交易记录
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(LocaleService.I.t('home.login_first_transactions')),
                ));
              }
            }
            break;
          case 'support':
            if (auth != null) {
              await showSupportDialog(context, token: auth.token);
            } else {
              // 未登录：提示先登录再联系客服
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(LocaleService.I.t('home.login_first_support')),
                ));
              }
            }
            break;
          case 'skin':
            if (!context.mounted) break;
            // 皮肤：未登录提示先登录；已登录显示敬请期待
            if (!loggedIn) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(LocaleService.I.t('home.login_first_skin')),
              ));
              break;
            }
            await showDialog<void>(
              context: context,
              builder: (ctx) => AlertDialog(
                backgroundColor: AppTheme.agedWood,
                title: Text(LocaleService.I.t('home.skin'),
                    style: const TextStyle(color: AppTheme.parchment)),
                content: Text(LocaleService.I.t('home.skin_coming_soon'),
                    style: const TextStyle(color: AppTheme.textSecondary)),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(LocaleService.I.t('ok'),
                        style: const TextStyle(color: Colors.grey)),
                  ),
                ],
              ),
            );
            break;
          case 'lang_zh':
            await LocaleService.I.init(localeCode: 'zh');
            await SharedPreferences.getInstance()
                .then((p) => p.setString('locale_code', 'zh'));
            setState(() {});
            break;
          case 'lang_en':
            await LocaleService.I.init(localeCode: 'en');
            await SharedPreferences.getInstance()
                .then((p) => p.setString('locale_code', 'en'));
            setState(() {});
            break;
          case 'lang_zh_TW':
            await LocaleService.I.init(localeCode: 'zh_TW');
            await SharedPreferences.getInstance()
                .then((p) => p.setString('locale_code', 'zh_TW'));
            setState(() {});
            break;
          case 'lang':
            if (!context.mounted) break;
            await _showLanguagePicker();
            break;
          case 'legal':
            context.push('/legal');
            break;
          case 'logout':
            await ref.read(authProvider.notifier).logout();
            setState(() {});
            break;
          case 'delete_account':
            await _confirmDeleteAccount();
            break;
        }
      },
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color:
              loggedIn ? AppTheme.goldAccent.withAlpha(60) : AppTheme.bgMedium,
          border: Border.all(
              color: loggedIn ? AppTheme.goldAccent : AppTheme.borderLight,
              width: 1.5),
        ),
        child: loggedIn
            ? Center(
                child: Text(
                  auth!.playerName.isNotEmpty
                      ? auth.playerName[0].toUpperCase()
                      : '?',
                  style: const TextStyle(
                      color: AppTheme.goldAccent,
                      fontSize: 16,
                      fontWeight: FontWeight.bold),
                ),
              )
            : const Icon(Icons.person_outline,
                color: AppTheme.textMuted, size: 20),
      ),
      itemBuilder: (_) {
        return [
          if (loggedIn) ...[
            PopupMenuItem(
                value: 'info',
                enabled: false,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${auth!.playerName}',
                          style: const TextStyle(
                              color: AppTheme.goldAccent,
                              fontWeight: FontWeight.bold,
                              fontSize: 14)),
                      Text(
                          'ID: ${auth.playerId.length > 8 ? auth.playerId.substring(0, 8) : auth.playerId}…',
                          style: const TextStyle(
                              color: AppTheme.textMuted, fontSize: 9)),
                    ])),
            const PopupMenuDivider(),
          ],
          PopupMenuItem(
              value: 'sound',
              child: ListTile(
                leading: Icon(
                    AudioManager.I.isMuted ? Icons.volume_off : Icons.volume_up,
                    color: AppTheme.parchment,
                    size: 20),
                title: Text(
                    LocaleService.I.t(AudioManager.I.isMuted
                        ? 'home.sound_off'
                        : 'home.sound_on'),
                    style: TextStyle(color: AppTheme.parchment)),
                contentPadding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              )),
          // 分享邀请：好友通过链接注册，双方各得钻石
          PopupMenuItem(
              value: 'invite',
              child: ListTile(
                leading: const Icon(Icons.share, color: AppTheme.parchment, size: 20),
                title: Text(LocaleService.I.t('home.invite_friends'),
                    style: const TextStyle(color: AppTheme.parchment)),
                contentPadding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              )),
          // 交易记录：仅登录可用，未登录点击提示登录
          PopupMenuItem(
              value: 'transactions',
              child: ListTile(
                leading: const Icon(Icons.receipt_long,
                    color: AppTheme.parchment, size: 20),
                title: Text(LocaleService.I.t('home.transactions'),
                    style: const TextStyle(color: AppTheme.parchment)),
                contentPadding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              )),
          PopupMenuItem(
              value: 'support',
              child: ListTile(
                leading: const Icon(Icons.support_agent,
                    color: AppTheme.parchment, size: 20),
                title: Text(LocaleService.I.t('home.contact_support'),
                    style: const TextStyle(color: AppTheme.parchment)),
                contentPadding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              )),
          // 皮肤：未登录提示登录；已登录显示敬请期待
          PopupMenuItem(
              value: 'skin',
              child: ListTile(
                leading: const Icon(Icons.checkroom,
                    color: AppTheme.parchment, size: 20),
                title: Text(LocaleService.I.t('home.skin'),
                    style: const TextStyle(color: AppTheme.parchment)),
                contentPadding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              )),
          PopupMenuItem<String>(
            value: 'lang',
            child: ListTile(
              leading: const Icon(Icons.language,
                  color: AppTheme.parchment, size: 20),
              title: Text(
                  _languages.firstWhere(
                          (l) => l.code == LocaleService.I.localeCode,
                          orElse: () => _languages.first)
                      .label,
                  style: const TextStyle(color: AppTheme.parchment)),
              trailing: const Icon(Icons.arrow_right,
                  color: AppTheme.textMuted, size: 20),
              contentPadding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
            ),
          ),
          // 法律法规与相关声明：所有用户可用
          PopupMenuItem(
              value: 'legal',
              child: ListTile(
                leading: const Icon(Icons.gavel,
                    color: AppTheme.parchment, size: 20),
                title: Text(LocaleService.I.t('home.legal'),
                    style: const TextStyle(color: AppTheme.parchment)),
                contentPadding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
              )),
          const PopupMenuDivider(),
          if (loggedIn) ...[
            PopupMenuItem(
                value: 'logout',
                child: ListTile(
                  leading:
                      const Icon(Icons.logout, color: Colors.redAccent, size: 20),
                  title: Text(LocaleService.I.t('home.logout'),
                      style: const TextStyle(color: Colors.redAccent)),
                  contentPadding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                )),
            // 删除账号（Apple 5.1.1(v)：支持账号创建必须提供账号删除）
            PopupMenuItem(
                value: 'delete_account',
                child: ListTile(
                  leading: const Icon(Icons.delete_forever,
                      color: Colors.redAccent, size: 20),
                  title: Text(LocaleService.I.t('home.delete_account'),
                      style: const TextStyle(color: Colors.redAccent)),
                  contentPadding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                )),
          ]
          else
            PopupMenuItem(
                value: 'login',
                child: ListTile(
                    leading: const Icon(Icons.login, color: AppTheme.parchment),
                    title: Text(LocaleService.I.t('home.login'),
                        style: const TextStyle(color: AppTheme.parchment)),
                    contentPadding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact)),
        ];
      },
    );
  }

  /// 删除账号：二次确认 → 调用后端彻底删除 → 清除本地会话与存档
  Future<void> _confirmDeleteAccount() async {
    if (!mounted) return;
    // 第一次确认：说明后果
    final first = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.agedWood,
        title: Text(LocaleService.I.t('home.delete_account'),
            style: const TextStyle(color: AppTheme.healthRed, fontSize: 16)),
        content: Text(LocaleService.I.t('home.delete_account_confirm_desc'),
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(LocaleService.I.t('shop.cancel'),
                  style: const TextStyle(color: Colors.grey))),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.healthRed),
              child: Text(LocaleService.I.t('home.delete_account'),
                  style: const TextStyle(color: Colors.white))),
        ],
      ),
    );
    if (first != true || !mounted) return;
    // 第二次确认：要求再次明确，防止误触
    final second = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.agedWood,
        title: Text(LocaleService.I.t('home.delete_account_again_title'),
            style: const TextStyle(color: AppTheme.healthRed, fontSize: 16)),
        content: Text(LocaleService.I.t('home.delete_account_again_desc'),
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(LocaleService.I.t('shop.cancel'),
                  style: const TextStyle(color: Colors.grey))),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.healthRed),
              child: Text(LocaleService.I.t('home.delete_account_confirm_btn'),
                  style: const TextStyle(color: Colors.white))),
        ],
      ),
    );
    if (second != true || !mounted) return;

    final err = await ref.read(authProvider.notifier).deleteAccount();
    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    // 删除成功：清除本地存档（含设备账号后缀区）
    await SaveManager.clearAll();
    if (mounted) setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(LocaleService.I.t('home.delete_account_success'))));
  }

  /// 分享邀请：生成带 ?ref=<playerId> 的链接并复制，好友注册后双方得钻石
  Future<void> _shareInvite(bool loggedIn, AuthState? auth) async {
    if (!loggedIn || auth == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(LocaleService.I.t('home.invite_login_first')),
        ));
      }
      return;
    }
    String base;
    if (kIsWeb) {
      // Web 端使用当前站点的协议+主机（wscard.games）
      try {
        base = '${Uri.base.scheme}://${Uri.base.host}';
      } catch (_) {
        base = 'https://wscard.games';
      }
    } else {
      base = 'https://wscard.games';
    }
    final link = '$base/?ref=${Uri.encodeComponent(auth.playerId)}';
    await Clipboard.setData(ClipboardData(text: link));
    if (!context.mounted) return;
    // 展示链接 + 提示，用户可手动复制或直接发送
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.agedWood,
        title: Text(LocaleService.I.t('home.invite_title'),
            style: const TextStyle(color: AppTheme.goldAccent, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(LocaleService.I.t('home.invite_desc'),
                style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.bgLight.withAlpha(200),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppTheme.goldAccent.withAlpha(90)),
              ),
              child: SelectableText(link,
                  style: const TextStyle(color: AppTheme.parchment, fontSize: 12)),
            ),
            const SizedBox(height: 6),
            Text(LocaleService.I.t('invite.autocopied'),
                style: const TextStyle(color: AppTheme.textMuted, fontSize: 11)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                  content: Text(LocaleService.I.t('invite.copied')),
                  backgroundColor: AppTheme.healGreen,
                ));
              }
              Navigator.pop(ctx);
            },
            child: Text(LocaleService.I.t('invite.copy'),
                style: const TextStyle(color: AppTheme.goldAccent)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(LocaleService.I.t('close'),
                style: const TextStyle(color: Colors.grey)),
          ),
        ],
      ),
    );
  }

  Widget _buildSchoolEmblem() {
    // 朱砂方印
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: AppTheme.cinnabarGradient,
          border: Border.all(color: AppTheme.goldAccent.withAlpha(160), width: 1.2),
          boxShadow: [BoxShadow(color: AppTheme.cinnabar.withAlpha(90), blurRadius: 10)]),
      child: const Center(
          child: Text('戰',
              style: TextStyle(
                  fontSize: 24,
                  height: 1.1,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFFFFF1DC)))),
    );
  }

  Widget _buildGoldDivider() {
    return Container(
        height: 2,
        decoration: BoxDecoration(
            gradient: LinearGradient(colors: [
          Colors.transparent,
          AppTheme.borderGold.withAlpha(60),
          AppTheme.borderGold.withAlpha(120),
          AppTheme.borderGold.withAlpha(60),
          Colors.transparent,
        ])));
  }

  /// 首页主 CTA：朱砂漆面大横幅 + 水墨纹样 + 呼吸光
  Widget _buildHeroBanner() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: WPressable(
        onTap: () {
          Analytics.log(Ev.battleStart, {P.mode: 'solo_banner'});
          context.push('/battle/hero-select');
        },
        scale: 0.975,
        child: Container(
          height: 148,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF8E2118), Color(0xFF5A140F), Color(0xFF1E0B08)],
            ),
            border: Border.all(color: AppTheme.goldAccent.withAlpha(150), width: 1.2),
            boxShadow: [
              BoxShadow(color: AppTheme.cinnabar.withAlpha(80), blurRadius: 24, offset: const Offset(0, 10)),
            ],
          ),
          child: Stack(children: [
            // 背景巨字「戰」作水印
            Positioned(
              right: -14,
              top: -30,
              child: Text('戰',
                  style: TextStyle(
                      fontSize: 190,
                      height: 1,
                      fontWeight: FontWeight.w900,
                      color: Colors.white.withAlpha(16))),
            ),
            // 顶部高光
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.center,
                    colors: [Colors.white.withAlpha(22), Colors.transparent],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black.withAlpha(70),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppTheme.goldAccent.withAlpha(120)),
                  ),
                  child: Text(LocaleService.I.t('home.subtitle').toUpperCase(),
                      style: const TextStyle(
                          fontSize: 9.5, letterSpacing: 1.6, fontWeight: FontWeight.w800, color: AppTheme.goldBright)),
                ),
                const Spacer(),
                Text(LocaleService.I.t('home.btn_battle'),
                    style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: 2,
                        shadows: [Shadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 2))])),
                const SizedBox(height: 10),
                Row(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      gradient: AppTheme.goldGradient,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [BoxShadow(color: AppTheme.goldAccent.withAlpha(110), blurRadius: 12)],
                    ),
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.play_arrow_rounded, size: 18, color: Color(0xFF1A1206)),
                      SizedBox(width: 2),
                      Text('PLAY',
                          style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: 2, color: Color(0xFF1A1206))),
                    ]),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  /// 次级模式卡（PK / 冒险）
  Widget _buildModeTile(
      {required IconData icon, required String label, required Color color, required VoidCallback onTap}) {
    return WPressable(
      onTap: onTap,
      child: Container(
        height: 84,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [color.withAlpha(46), const Color(0xFF1C1612)],
          ),
          border: Border.all(color: color.withAlpha(110)),
          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 5))],
        ),
        child: Row(children: [
          WIconMedal(icon: icon, color: color, size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(label,
                  maxLines: 1,
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.textPrimary)),
            ),
          ),
        ]),
      ),
    );
  }

  /// 次级功能入口：图标徽章 + 标签的宫格
  Widget _buildChipEntry(
      IconData icon, String label, Color color, VoidCallback onTap) {
    return WPressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          WIconMedal(icon: icon, color: color, size: 52),
          const SizedBox(height: 6),
          Text(label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 11.5,
                  height: 1.25,
                  fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }

  Widget _buildDownloadSection() {
    final version = LocaleService.I.t('home.version');
    final t = LocaleService.I.t;
    return Column(
      children: [
        WSectionTitle(
            label: t('home.download_title'), icon: Icons.phone_android),
        // Android 下载：点击展开全部选项（dl 主 + 历史 + itch 备选）
        ExpansionTile(
          leading: const Icon(Icons.android,
              color: Color(0xFF3DDC84), size: 28),
          title: Text(t('home.download_android'),
              style: const TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w600)),
          subtitle: Text(
              '${t('home.download_recommended')} · $version · ${t('home.download_versions', args: {'n': '${1 + _dlHistory.length}'})}'),
          tilePadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          iconColor: const Color(0xFF3DDC84),
          collapsedIconColor: AppTheme.manaBlue,
          children: [
            // 主下载：dl 直连（国内稳定）
            WMenuPlaque(
              icon: Icons.download,
              label: '${t('home.download_recommended')} · Google Play',
              subtitle: 'Google Play · $version',
              accentColor: const Color(0xFF3DDC84),
              onTap: () => launchUrl(Uri.parse(_androidDownloadUrl),
                  mode: LaunchMode.externalApplication),
            ),
            // dl 历史版本（最多 3 个，防止最新版有问题可回退）
            ..._dlHistory.map(
              (v) => WMenuPlaque(
                icon: Icons.history,
                label: t('home.download_legacy'),
                subtitle: v.label,
                accentColor: AppTheme.manaBlue,
                onTap: () => launchUrl(Uri.parse(v.file),
                    mode: LaunchMode.externalApplication),
              ),
            ),
            // 备选：itch.io（海外）
            WMenuPlaque(
              icon: Icons.cloud_download,
              label: t('home.download_android_mirror'),
              subtitle: 'itch.io · $version',
              accentColor: AppTheme.manaBlue,
              onTap: () => launchUrl(Uri.parse(_itchDownloadUrl),
                  mode: LaunchMode.externalApplication),
            ),
          ],
        ),
        // iOS：仅应用商店链接（与 Android 相同的展开式风格）
        ExpansionTile(
          leading: const Icon(Icons.apple, color: Colors.white, size: 28),
          title: Text(t('home.download_ios'),
              style: const TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w600)),
          subtitle: Text('App Store · $version'),
          tilePadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          iconColor: Colors.white,
          collapsedIconColor: AppTheme.manaBlue,
          children: [
            WMenuPlaque(
              icon: Icons.apple,
              label: t('home.download_ios'),
              subtitle: 'App Store',
              accentColor: Colors.white,
              onTap: () {
                launchUrl(Uri.parse(_iosStoreUrl),
                    mode: LaunchMode.externalApplication);
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildVersionText() {
    return Text(LocaleService.I.t('home.version'),
        style:
            TextStyle(fontSize: 10, color: AppTheme.textMuted.withAlpha(120)));
  }
}

class _WeeklyTrialDialog extends StatelessWidget {
  const _WeeklyTrialDialog({required this.cards});
  final List<domain.Card> cards;

  static const _rc = {
    domain.Rarity.common: Color(0xFF9E9E9E),
    domain.Rarity.rare: Color(0xFF2196F3),
    domain.Rarity.epic: Color(0xFF9C27B0),
    domain.Rarity.legendary: Color(0xFFFF9800)
  };
  static final _rl = {
    domain.Rarity.common: LocaleService.I.t('card_library.rarity_common'),
    domain.Rarity.rare: LocaleService.I.t('card_library.rarity_rare'),
    domain.Rarity.epic: LocaleService.I.t('card_library.rarity_epic'),
    domain.Rarity.legendary: LocaleService.I.t('card_library.rarity_legendary')
  };

  @override
  Widget build(BuildContext context) {
    // 手机竖屏小屏下内容可能超高：限制最大高度并允许滚动，
    // 避免按钮被挤出屏幕外（不可见/不可点击）。
    return Dialog(

      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(LocaleService.I.t('home.trial_weekly_title'),
                style: const TextStyle(
                    color: AppTheme.goldBright,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(LocaleService.I.t('home.trial_weekly_desc'),
                style: TextStyle(
                    color: Colors.white.withAlpha(180), fontSize: 12)),
            const SizedBox(height: 16),
            Wrap(
                spacing: 8,
                runSpacing: 8,
                children: cards.map((c) {
                  final rc = _rc[c.rarity]!;
                  final imgPath =
                      CardImageService.getImageByType(c.id, _typeEng(c.type));
                  return Container(
                    width: 84,
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border:
                            Border.all(color: rc.withAlpha(160), width: 1.5)),
                    clipBehavior: Clip.antiAlias,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      AspectRatio(
                          aspectRatio: 0.72,
                          child: imgPath.isNotEmpty
                              ? QueuedAssetImage(
                                  path: imgPath,
                                  placeholderColor: rc.withAlpha(60),
                                  placeholderBuilder: (_) =>
                                      _trialPlaceholder(c, rc))
                              : _trialPlaceholder(c, rc)),
                      Container(
                          padding: const EdgeInsets.all(4),
                          color: const Color(0xFF1C1612),
                          child: Column(children: [
                            Text(c.name,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center),
                            const SizedBox(height: 2),
                            Text(
                                LocaleService.I.t('home.trial_cost', args: {
                                  'rarity': _rl[c.rarity] ?? '',
                                  'cost': '${c.cost}'
                                }),
                                style: TextStyle(color: rc, fontSize: 8)),
                          ])),
                    ]),
                  );
                }).toList()),
            const SizedBox(height: 16),
            SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFFD700),
                      padding: const EdgeInsets.symmetric(vertical: 12)),
                  child: Text(LocaleService.I.t('home.trial_accept'),
                      style:
                          const TextStyle(fontSize: 16, color: Colors.black)),
                )),
          ]),
        ),
      ),
    );
  }

  /// 卡牌类型 → 英文（CardImageService.getImageByType 需要）
  String _typeEng(domain.CardType t) => switch (t) {
        domain.CardType.minion => 'minion',
        domain.CardType.spell => 'spell',
        domain.CardType.weapon => 'weapon',
      };

  /// 卡图缺失时的占位（稀有度色块 + 卡名首字）
  Widget _trialPlaceholder(domain.Card c, Color rc) => Container(
        color: rc.withAlpha(60),
        alignment: Alignment.center,
        child: Text(c.name.isNotEmpty ? c.name[0] : '?',
            style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.bold)),
      );
}
