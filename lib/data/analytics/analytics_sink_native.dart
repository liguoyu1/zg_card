// 原生端（Android / iOS）埋点传输。
//
// 与 Web 端 `analytics_sink_web.dart` 发送**完全相同**的协议
// （`POST /api/analytics/event`，body 带 clientId/accountId/locale/platform/events），
// 因此服务端不需要任何改动，BI 报表天然能同时统计三个平台，
// 靠 `platform` 字段区分 web / android / ios。
//
// 与 Web 的差异只在「什么时候发」：
//   · Web 有 pagehide/visibilitychange，用 sendBeacon 在页面消失时兜底；
//   · 原生端没有页面卸载概念，改用 WidgetsBindingObserver 监听
//     paused / detached，切后台或退出时把队列发出去。
//     超时或进程被系统直接杀掉时仍可能丢最后一批，这是移动端固有限制，
//     但关键事件（app_boot/home_ready/battle_begin）本来就是立即发送。
import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

/// 网络超时。切后台时系统给的时间很短，不能拖太久。
const Duration _timeout = Duration(seconds: 5);

/// 发送一批事件。
///
/// 永不抛异常：埋点失败绝不能影响游戏。
Future<void> sendBatch({
  required String endpoint,
  required String? clientId,
  required String? accountId,
  required String? locale,
  required String platform,
  required List<Map<String, Object?>> events,
}) async {
  if (events.isEmpty) return;
  try {
    await http
        .post(
          Uri.parse(endpoint),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'clientId': clientId,
            'accountId': accountId,
            'locale': locale,
            'platform': platform,
            'events': events,
          }),
        )
        .timeout(_timeout);
  } catch (_) {
    // 静默丢弃：埋点不是关键路径
  }
}

/// 应用切后台 / 退出时把队列发出去。
///
/// 用 `WidgetsBindingObserver` 而不是 `AppLifecycleListener`：
/// 后者要求 Flutter 3.13+ 且需要在 widget 树里创建，
/// 埋点是全局单例，这里用 observer 更直接。
void installUnloadFlush(void Function() flush) {
  try {
    WidgetsBinding.instance.addObserver(_LifecycleFlushObserver(flush));
  } catch (_) {
    // 绑定尚未初始化时忽略（极早期调用）
  }
}

class _LifecycleFlushObserver extends WidgetsBindingObserver {
  _LifecycleFlushObserver(this._flush);
  final void Function() _flush;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // paused：切到后台（最常见，必须发）
    // detached：应用即将退出
    // inactive：iOS 上控制中心/来电，也给一次机会
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.inactive) {
      try {
        _flush();
      } catch (_) {}
    }
  }
}
