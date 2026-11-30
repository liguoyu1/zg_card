/// 广告服务抽象层 —— Web 接入 Adsterra，原生（iOS/Android）接入 AdMob。
///
/// 广告位分工：
///   - Web 插屏 / 激励视频：Adsterra Smart Link（web/index.html 全局钩子）
///   - Web 页内横幅：Adsterra Native Banner（ad_banner_slot_web.dart）
///   - 原生插屏 / 激励视频：AdMob（ad_service_admob.dart）
/// 生命周期事件（gameplayStart/Stop 等）保留接口兼容，Adsterra/AdMob 无需上报。
library;

/// 游戏内广告位标识，仅用于区分触发场景。
class AdPlacement {
  AdPlacement._();

  /// 战后「翻倍奖励」激励视频位
  static const String goldBonus = 'ad_gold_bonus';

  /// 对局开始前的自然停顿（插屏位）
  static const String interstitial = 'ad_interstitial';
}

/// 广告服务统一接口。
abstract class AdService {
  /// 初始化广告 SDK（游戏启动时尽早调用一次）。
  Future<void> initialize();

  /// 加载完成、玩家可交互（保留接口兼容）。
  void gameLoadingFinished();

  /// 玩家进入实际操作（对局开始 / 复活后）。
  void gameplayStart();

  /// 玩家停下（结算 / 暂停 / 回主菜单）。
  void gameplayStop();

  /// 自然停顿处的插屏广告（Web=Adsterra Smart Link，原生=AdMob）。
  Future<void> showInterstitialAd({required String placementId});

  /// 激励视频。返回 true 表示完整观看，可以发奖。
  Future<bool> showRewardedAd({required String placementId});
}

/// 空实现：用于测试或无需广告的场景。
/// 激励位视为「已观看」直接发奖。
class NoOpAdService implements AdService {
  @override
  Future<void> initialize() async {}

  @override
  void gameLoadingFinished() {}

  @override
  void gameplayStart() {}

  @override
  void gameplayStop() {}

  @override
  Future<void> showInterstitialAd({required String placementId}) async {}

  @override
  Future<bool> showRewardedAd({required String placementId}) async => true;
}
