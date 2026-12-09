import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_web_plugins/url_strategy.dart' show usePathUrlStrategy;

import 'package:flutter/material.dart' hide Card, Hero;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/audio/audio.dart';
import 'core/theme/app_theme.dart';
import 'data/analytics/analytics.dart';
import 'data/analytics/analytics_event.dart';
import 'data/analytics/analytics_pending.dart';
import 'data/persistence/save_manager.dart';
import 'data/device_report_service.dart';
import 'domain/services/battle_pass_service.dart';
import 'domain/services/balance_sync_service.dart';
import 'domain/services/ad_service_factory.dart';
import 'domain/services/purchase_service.dart';
import 'domain/services/quest_manager.dart';
import 'l10n/locale_service.dart';
import 'domain/services/auth_service.dart' show AuthState;
import 'presentation/providers/auth_provider.dart';
import 'routing/app_router.dart';

/// 首次访问时的界面语言：取浏览器/系统语言，映射到 assets/l10n/ 下已有的文件。
///
/// 之前这里写死 `?? 'en'`，等于**从不检测用户语言**：任何没手动切过语言的新用户
/// 第一次进来看到的都是英文界面。中文玩家会看到 "Sun Bin"、"Zhang Yi" 这种
/// 拼音英雄名和整屏英文，与「中文游戏」的预期完全不符。
///
/// 返回值必须与 assets/l10n/ 下的文件名一致（注意 zh_TW 的下划线和大写）。
String _detectSystemLocale() {
  const supported = <String>{
    'zh', 'zh_TW', 'en', 'ja', 'de', 'es', 'fil', 'fr', 'ms', 'ru', 'th',
  };
  try {
    final locale = WidgetsBinding.instance.platformDispatcher.locale;
    final lang = locale.languageCode.toLowerCase();
    final country = (locale.countryCode ?? '').toUpperCase();
    // 繁体中文单独一份文案：台湾/香港/澳门
    if (lang == 'zh' && const {'TW', 'HK', 'MO'}.contains(country)) {
      return 'zh_TW';
    }
    if (supported.contains(lang)) return lang;
    // 部分系统把菲律宾语报成 tl
    if (lang == 'tl') return 'fil';
  } catch (_) {}
  return 'en';
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // ── 埋点基线 ──
  // 0) 先定语言，再发任何事件。
  //    语言标记是「整批共享」的，随请求体外层只带一次；如果 app_boot 抢在
  //    读 prefs 之前发出，这批事件就没有 locale，后台分语言统计里会全部
  //    落进 unknown（实测 51 台设备 100% 是 unknown）。这里先用系统语言
  //    占位（同步、无 IO），读到用户显式选择后再覆盖。
  Analytics.setLocale(_detectSystemLocale());
  // 1) 标记 Dart 已跑起来（index.html 的 web_stuck 兜底据此判断）
  markAppBooted();
  // 2) 取走 index.html 在 Dart 启动前记下的 web_load（白屏时长），
  //    即使玩家在首屏就关掉页面也不会丢。
  final pending = await takePendingEvents();
  for (final e in pending) {
    final name = e['name'];
    if (name is! String) continue;
    final params = e['params'];
    Analytics.log(name, params is Map ? Map<String, Object?>.from(params) : null);
  }
  Analytics.log(Ev.appBoot);
  Analytics.logReturningVisitor();

  // 使用 path 策略（而非默认 hash 策略），使 /collection 等深层链接
  // 直接被 go_router 识别，否则 /collection 会被当作根路径 / 处理。
  usePathUrlStrategy();

  await SaveManager.init();
  SaveManager.onPlayerDataSaved = (_) => BalanceSyncService.schedule();
  SaveManager.onCollectionSaved = (_) => BalanceSyncService.schedule();
  final prefs = await SharedPreferences.getInstance();
  // 分享链接：点击带 ?ref= 的链接即持久化邀请人，避免随后从主页
  // 直接注册时丢参导致邀请关系断裂（3 天有效期窗口）。
  if (kIsWeb) {
    try {
      final ref = Uri.base.queryParameters['ref'];
      if (ref != null && ref.isNotEmpty) {
        await prefs.setString('invite_referrer_id', ref);
        await prefs.setInt('invite_referrer_at', DateTime.now().millisecondsSinceEpoch);
      }
    } catch (_) {}
  }
 final savedLocale = prefs.getString('locale_code') ?? _detectSystemLocale();
  await LocaleService.I.init(localeCode: savedLocale);
  // 埋点带语言标记，后台可按语言切分留存（不进每条事件参数，省体积）
  Analytics.setLocale(savedLocale);

  // 先 runApp 显示界面，再后台初始化其他
  runApp(const ProviderScope(child: WarringStatesApp()));

  // 翻译缺口自检：跑一会儿后把「查不到文案」的 key 上报一次。
  // 界面上已兜底（玩家看不到 key 名），但后台必须知道缺哪些，
  // 否则「某个语言/某个环境显示 key」这类问题只能靠玩家截图猜。
  Future.delayed(const Duration(seconds: 15), () {
    final miss = LocaleService.I.missingKeys;
    if (miss.isEmpty) return;
    Analytics.log(Ev.l10nMiss, {
      'count': miss.length,
      'locale': LocaleService.I.localeCode,
      'keys': miss.take(10).join(','),
    });
  });

  // 广告服务：尽早 init（Web=Adsterra，原生=AdMob；失败也照常开游戏）。
  getAdService().initialize();

  // ── 后台异步初始化（不阻塞首帧） ──
  // 注意：新手 20 张赠送与本周试用已移至 HomeScreen._init，
  // 仅在「注册登录用户」首次进入时触发；游客不送卡、不弹试用。

  if (!kIsWeb) {
    try {
      AudioManager.instance.init();
    } catch (_) {}
    PurchaseService.I.initialize().then((_) {
      PurchaseService.I.loadProducts();
    }).catchError((_) {});
  }

  // 任务与战令存档基于 shared_preferences，Web 上同样可用，
  // 不能被 kIsWeb 分支排除，否则 Web 端任务页永远是空的。
  try {
    await QuestManager.I.init();
  } catch (_) {}
  try {
    await BattlePassService.I.init();
  } catch (_) {}
}

class WarringStatesApp extends ConsumerStatefulWidget {
  const WarringStatesApp({super.key});

  @override
  ConsumerState<WarringStatesApp> createState() => _WarringStatesAppState();
}

class _WarringStatesAppState extends ConsumerState<WarringStatesApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    LocaleService.I.localeVersion.addListener(_onLocaleChanged);
    // 打开网站即上报一次设备信息（无论是否登录）
    DeviceReportService.report();
    // 启动时恢复登录态（含 Xsolla 静默无感登录）
    ref.read(authProvider.notifier).loadSession();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      BalanceSyncService.refreshNow();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LocaleService.I.localeVersion.removeListener(_onLocaleChanged);
    super.dispose();
  }

  Locale _locale() {
    final code = LocaleService.I.localeCode;
    if (code == 'zh_TW') return const Locale('zh', 'TW');
    return Locale(code);
  }

  void _onLocaleChanged() {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // 埋点设备标识跟随登录账号：
    // 登录后同一账号在多台设备上算一个设备（clientId = u-<playerId>），
    // 否则换个设备、清个缓存就变成「新设备」，DAU 和留存全失真。
    // 初始态由 initState 里的 loadSession() 触发，这里只处理后续变更。
    ref.listen<AuthState?>(authProvider, (_, next) {
      Analytics.setAccountId(next?.playerId);
    });

    return MaterialApp.router(
      title: '\u6218\u56FD\u5361\u724C',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const _NoOverscrollBehavior(),
      theme: WarringStatesTheme.dark,
      routerConfig: AppRouter.router(refreshListenable: LocaleService.I.localeVersion),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      locale: _locale(),
      supportedLocales: const [
        Locale('en', ''),
        Locale('zh', ''),
        Locale('zh', 'TW'),
        Locale('fr', ''),
        Locale('de', ''),
        Locale('ja', ''),
        Locale('ru', ''),
        Locale('es', ''),
        Locale('fil', ''),
        Locale('ms', ''),
        Locale('th', ''),
      ],
    );
  }
}

/// 全局禁用 overscroll 拉伸
class _NoOverscrollBehavior extends ScrollBehavior {
  const _NoOverscrollBehavior();

  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) {
    return child;
  }
}
