// Web 专属实现：通过 dart:js_interop 调用 web/index.html 中暴露的 Adsterra 全局钩子。
// 此文件仅通过 conditional import 在 Web 平台编译，原生平台（AdMob）不会包含。
//
// 广告位说明：
//   - 插屏 / 激励视频：Adsterra Smart Link（zone 30760816），由本文件驱动。
//   - 页内嵌横幅：Adsterra Native Banner（zone 30760823），由 ad_banner_slot_web.dart 渲染。
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import '../../data/ad_event_service.dart';
import 'ad_service.dart';

class AdsterraWebAdService implements AdService {
  /// 检查全局是否挂载了指定钩子函数。
  bool _hasGlobal(String name) {
    try {
      return globalContext.has(name);
    } catch (_) {
      return false;
    }
  }

  /// 调用全局钩子函数，传递零个参数，返回结果（或 null）。
  JSAny? _callGlobal(String name) {
    final fn = globalContext[name] as JSFunction?;
    if (fn == null) return null;
    return fn.callAsFunction(globalContext);
  }

  @override
  Future<void> initialize() async {
    // Adsterra 钩子由 web/index.html 内联脚本同步挂载，无需异步初始化。
  }

  @override
  void gameLoadingFinished() {}

  @override
  void gameplayStart() {}

  @override
  void gameplayStop() {}

  /// 广告被拦截 / 匿名代理（VPN）时，智能链接只会打开 Adsterra 的拦截页，
  /// 玩家拿不到任何内容 —— 提前判定，不给假奖励也不弹无意义页面。
  bool _adUnavailable() {
    try {
      final fn = globalContext['__zgAdUnavailable'] as JSFunction?;
      if (fn == null) return false;
      return (fn.callAsFunction(globalContext) as JSBoolean?)?.toDart ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> showRewardedAd({required String placementId}) async {
    // 翻倍金币激励位：打开 Adsterra 智能链接（zone 30760816）。
    // 智能链接无标准「观看完成」回调，业界做法为「成功打开即视为已观看」，
    // 并施加最短展示时长保护，避免误触秒关。
    if (_adUnavailable()) {
      unawaited(AdEventService.report(placement: placementId, outcome: 'adblocked'));
      return false;
    }
    if (!_hasGlobal('__adOpenSmartLink')) {
      unawaited(AdEventService.report(placement: placementId, outcome: 'no_hook'));
      return false;
    }
    final opened =
        (_callGlobal('__adOpenSmartLink') as JSBoolean?)?.toDart ?? false;
    unawaited(AdEventService.report(
      placement: placementId,
      outcome: opened ? 'opened' : 'blocked',
    ));
    if (!opened) return false;
    // 最短展示时长保护（5 秒），保证广告有效曝光。
    await Future<void>.delayed(const Duration(seconds: 5));
    return true;
  }

  @override
  Future<void> showInterstitialAd({required String placementId}) async {
    // 插屏位：仅在游戏内主动调用时受控打开 Smart Link，不劫持任何点击。
    if (_adUnavailable()) {
      unawaited(AdEventService.report(placement: placementId, outcome: 'adblocked'));
      return;
    }
    if (!_hasGlobal('__adTriggerInterstitial')) {
      unawaited(AdEventService.report(placement: placementId, outcome: 'no_hook'));
      return;
    }
    // 钩子返回 window.open 的真实结果；开局自动触发时通常被浏览器判为非用户
    // 手势而拦截 —— 埋点会把这个比例暴露出来，而不是静默当成已展示。
    final opened =
        (_callGlobal('__adTriggerInterstitial') as JSBoolean?)?.toDart ?? false;
    unawaited(AdEventService.report(
      placement: placementId,
      outcome: opened ? 'opened' : 'blocked',
    ));
    // 给予广告新开页与渲染的缓冲时间。
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
}

/// 平台工厂函数：Web 下返回 Adsterra 实现。
AdService createPlatformAdService() => AdsterraWebAdService();
