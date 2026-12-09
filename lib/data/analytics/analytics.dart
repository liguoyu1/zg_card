import 'analytics_sink_stub.dart'
    if (dart.library.js_interop) 'analytics_sink_web.dart' as sink;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import 'analytics_event.dart';

/// 埋点上报入口（自建统计，不依赖第三方，不被墙/不被拦截）。
///
/// 设计要点：
/// 1. **永不抛异常、永不阻塞**：埋点失败绝不能影响游戏。
/// 2. **批量发送**：Web 端在页面卸载时（visibilitychange/pagehide）一次性
///    用 `navigator.sendBeacon` 发出去，不占主线程、不依赖页面还活着。
/// 3. **失败丢弃而非重试**：埋点丢一条不致命；重试反而会在弱网下堆请求。
/// 4. 设备标识 `clientId` 存 localStorage：无账号也能算 D1/D7 留存。
class Analytics {
  Analytics._();

  static const String _endpoint = '${ApiConfig.baseUrl}/api/analytics/event';

  static bool _enabled = true;
  static String? _clientId;
  static String? _locale;
  static final List<_Pending> _queue = <_Pending>[];
  static bool _flushInstalled = false;

  /// 队列上限：弱网/页面长期不卸载时防止无限增长
  static const int _maxQueue = 120;

  /// 总开关（隐私同意失败等场景可关）。默认开。
  static void setEnabled(bool value) => _enabled = value;

  /// 语言标记，供后台按语言切分留存（不进每条事件的 params，省体积）
  static void setLocale(String code) => _locale = code;

  /// 上报一个事件。`params` 只接受 String / num / bool。
  static void log(String event, [Map<String, Object?>? params]) {
    if (!_enabled) return;
    try {
      _queue.add(_Pending(
        name: event,
        params: _sanitize(params),
        ts: DateTime.now().millisecondsSinceEpoch,
      ));
      if (_queue.length > _maxQueue) _queue.removeAt(0);
      _installFlushHook();
      // 首屏关键事件立即发，其余等 flush（减少请求数）
      if (_isCritical(event)) _flush();
    } catch (_) {
      // 埋点失败不影响游戏
    }
  }

  /// 页面级浏览事件（用于回答「进来了但停在哪一页」）。
  static void page(String path) => log(Ev.pageView, {P.reason: path});

  /// 留存基线：记录「第几次访问 / 距上次访问隔了几天」。
  static Future<void> logReturningVisitor() async {
    if (!_enabled) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getInt('analytics_last_visit_ms');
      final count = (prefs.getInt('analytics_visit_count') ?? 0) + 1;
      final now = DateTime.now().millisecondsSinceEpoch;
      await prefs.setInt('analytics_last_visit_ms', now);
      await prefs.setInt('analytics_visit_count', count);
      if (last == null) return; // 首次访问不算回访
      final gapDays = (now - last) ~/ Duration.millisecondsPerDay;
      if (gapDays < 1) return; // 同日内刷新不算留存
      log(Ev.dayReturn, {
        P.day: gapDays,
        P.reason: count == 2 ? 'first_return' : 'repeat',
      });
    } catch (_) {}
  }

  /// 立即发出队列。页面卸载时也会被自动调用。
  static Future<void> flush() => _flush();

  static bool _isCritical(String event) =>
      event == Ev.appBoot || event == Ev.homeReady || event == Ev.battleBegin;

  static Future<void> _flush() async {
    if (_queue.isEmpty) return;
    final batch = List<_Pending>.from(_queue);
    _queue.clear();
    try {
      _clientId ??= await _ensureClientId();
      await sink.sendBatch(
        endpoint: _endpoint,
        clientId: _clientId,
        locale: _locale,
        platform: kIsWeb
            ? 'web'
            : (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android'),
        events: batch.map((e) => e.toJson()).toList(),
      );
    } catch (_) {
      // 丢弃：埋点不是关键路径
    }
  }

  /// 当前登录账号 id。登录后 clientId 会切成 `u-<playerId>`，
  /// 这样同一个人在手机和电脑上登录只算**一个**设备，而不是两个。
  static String? _accountId;

  /// 切换账号归属（登录 / 退出时调用，传 null 表示退出登录）。
  ///
  /// 为什么需要：原始 clientId 只是「这台浏览器」的随机串。
  /// 玩家换设备登录、或清了缓存，就会被当成新设备，留存和 DAU 全部失真。
  /// 登录后改用账号 id，跨设备合并；未登录仍退回浏览器 id。
  static Future<void> setAccountId(String? id) async {
    if (_accountId == id) return;
    _accountId = id;
    if (id == null || id.isEmpty) {
      _accountId = null;
      _clientId = await _ensureClientId();
    } else {
      _clientId = 'u-$id';
    }
  }

  static Future<String> _ensureClientId() async {
    // 测试流量：URL 带 ?t=1 打开的会话，clientId 一律 `t-` 前缀。
    // 后台报表默认排除这批数据——否则自己反复点页面的流量会全部混进
    // 真实指标（每开一个无痕窗口或新 context 都是一台「新设备」）。
    if (Uri.base.queryParameters['t'] == '1') {
      final rnd = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
      return 't-$rnd';
    }
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString('analytics_client_id');
    if (id == null || id.isEmpty) {
      final rnd = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
      id = 'c-$rnd';
      await prefs.setString('analytics_client_id', id);
    }
    return id;
  }

  /// 页面卸载 / 切后台时把队列发掉——这是埋点不丢的关键。
  static void _installFlushHook() {
    if (_flushInstalled) return;
    _flushInstalled = true;
    sink.installUnloadFlush(flush);
  }

  static Map<String, Object>? _sanitize(Map<String, Object?>? params) {
    if (params == null || params.isEmpty) return null;
    final out = <String, Object>{};
    params.forEach((k, v) {
      if (v == null) return;
      if (v is String || v is num || v is bool) out[k] = v;
    });
    return out.isEmpty ? null : out;
  }
}

class _Pending {
  _Pending({required this.name, this.params, required this.ts});
  final String name;
  final Map<String, Object>? params;
  final int ts;

  Map<String, Object?> toJson() => {
        'name': name,
        if (params != null) 'params': params,
        'ts': ts,
      };
}
