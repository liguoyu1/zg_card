import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/api_config.dart';
import 'device_id_store.dart';

/// 广告事件埋点（fire-and-forget，失败静默，绝不影响游戏流程）。
///
/// 目的：区分 Web 端「广告真的打开了」与「被弹窗拦截 / 钩子缺失」，
/// 从而判定收益长期为零是流量太小（A）还是广告根本没展示（B）。
class AdEventService {
  AdEventService._();
  static final AdEventService I = AdEventService._();

  static const String _baseUrl = ApiConfig.baseUrl;

  /// outcome 取值：
  ///   - `opened`  window.open 成功，广告页面已打开
  ///   - `blocked` window.open 返回 null（弹窗被拦截）
  ///   - `no_hook` 页面未挂载注入钩子（index.html 脚本缺失 / 未加载）
  static Future<void> report({
    required String placement,
    required String outcome,
    String platform = 'web',
  }) async {
    try {
      final deviceId = await ensureDeviceId();
      await http.post(
        Uri.parse('$_baseUrl/api/ad-event'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'platform': platform,
          'placement': placement,
          'outcome': outcome,
          'deviceId': deviceId,
        }),
      );
    } catch (_) {
      // 埋点失败不影响广告与奖励逻辑
    }
  }
}
