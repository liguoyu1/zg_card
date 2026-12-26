// 原生平台（Android / iOS）AdMob 实现。
//
// 通过 ad_service_factory.dart 的条件导入在非 Web 平台编译；
// Web 平台仍然走 Adsterra（ad_service_web.dart），互不影响。
//
// 广告位映射（与 Google AdMob 后台一一对应）：
//   插屏（对局开始前）：and_wscard_insert / ios_wscard_insert（旧 high 实为 Native，已弃用为插屏）
//   激励（战后翻倍）  ：and_wscard_reward / ios_wscard_reward（AdMob 实际格式为 RewardedInterstitial）
//   and_wscard_line / ios_wscard_line 为横幅位，当前 UI 未使用，故此处不加载。
library;

import 'dart:async' show Completer, TimeoutException;
import 'dart:io' show Platform;

import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../core/audio/audio_manager.dart';
import 'ad_service.dart';

/// AdMob 广告位配置（按平台区分）。
class AdMobAdUnits {
  AdMobAdUnits._();

  /// 插屏广告单元 ID（对局开始前展示）。
  static String get interstitial {
    if (Platform.isAndroid) return 'ca-app-pub-8497428839827677/5061457541';
    if (Platform.isIOS) return 'ca-app-pub-8497428839827677/8065702867';
    throw UnsupportedError('AdMob 仅支持 Android / iOS');
  }

  /// 激励视频广告单元 ID（战后翻倍奖励）。
  static String get rewarded {
    if (Platform.isAndroid) return 'ca-app-pub-8497428839827677/9793640552';
    if (Platform.isIOS) return 'ca-app-pub-8497428839827677/6764152533';
    throw UnsupportedError('AdMob 仅支持 Android / iOS');
  }
}

/// 原生 AdMob 广告服务。
///
/// 职责：
///   - 初始化 MobileAds SDK（尽早调用一次，失败不影响游戏启动）
///   - 插屏：启动时预加载 + 展示 + 关闭后自动补加载
///   - 激励视频：按需加载，完整观看后返回 true 发奖
///   - 广告播放期间静音并暂停 BGM，结束后恢复（与 Web 端行为一致）
class AdMobAdService implements AdService {
  AdMobAdService() {
    try {
      MobileAds.instance.initialize();
    } catch (_) {
      // SDK 初始化失败不应阻塞游戏启动。
    }
    _preloadInterstitial();
  }

  InterstitialAd? _interstitialAd;
  RewardedInterstitialAd? _rewardedAd;
  Completer<InterstitialAd?>? _interstitialCompleter;
  Completer<RewardedInterstitialAd?>? _rewardedCompleter;

  // 广告播放前的音频状态，用于在广告结束后恢复。
  bool _mutedBeforeAd = false;
  bool _bgmBeforeAd = false;

  // ---------------------------------------------------------------------------
  // 插屏广告
  // ---------------------------------------------------------------------------

  void _preloadInterstitial() {
    if (_interstitialAd != null || _interstitialCompleter != null) return;
    final completer = Completer<InterstitialAd?>();
    _interstitialCompleter = completer;
    InterstitialAd.load(
      adUnitId: AdMobAdUnits.interstitial,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _interstitialCompleter = null;
          _interstitialAd?.dispose();
          _interstitialAd = ad;
          if (!completer.isCompleted) completer.complete(ad);
        },
        onAdFailedToLoad: (_) {
          _interstitialCompleter = null;
          if (!completer.isCompleted) completer.complete(null);
        },
      ),
    );
  }

  Future<InterstitialAd?> _waitForInterstitial() async {
    final cached = _interstitialAd;
    if (cached != null) return cached;
    _preloadInterstitial();
    final completer = _interstitialCompleter;
    if (completer == null) return null;
    try {
      return await completer.future.timeout(const Duration(seconds: 3));
    } on TimeoutException {
      return null;
    }
  }

  @override
  Future<void> showInterstitialAd({required String placementId}) async {
    final ad = await _waitForInterstitial();
    if (ad == null) return;

    _onAdStarted();
    ad.fullScreenContentCallback = FullScreenContentCallback<InterstitialAd>(
      onAdShowedFullScreenContent: (_) {},
      onAdDismissedFullScreenContent: (ad) {
        _onAdFinished();
        ad.dispose();
        if (identical(_interstitialAd, ad)) _interstitialAd = null;
        _preloadInterstitial();
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        _onAdFinished();
        ad.dispose();
        if (identical(_interstitialAd, ad)) _interstitialAd = null;
        _preloadInterstitial();
      },
    );
    try {
      await ad.show();
    } catch (_) {
      _onAdFinished();
    }
  }

  // ---------------------------------------------------------------------------
  // 激励视频
  // ---------------------------------------------------------------------------

  Future<RewardedInterstitialAd?> _loadRewarded() async {
    final cached = _rewardedAd;
    if (cached != null) return cached;
    if (_rewardedCompleter != null) {
      try {
        return await _rewardedCompleter!.future
            .timeout(const Duration(seconds: 5));
      } on TimeoutException {
        return null;
      }
    }
    final completer = Completer<RewardedInterstitialAd?>();
    _rewardedCompleter = completer;
    RewardedInterstitialAd.load(
      adUnitId: AdMobAdUnits.rewarded,
      request: const AdRequest(),
      rewardedInterstitialAdLoadCallback: RewardedInterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _rewardedCompleter = null;
          _rewardedAd = ad;
          if (!completer.isCompleted) completer.complete(ad);
        },
        onAdFailedToLoad: (_) {
          _rewardedCompleter = null;
          if (!completer.isCompleted) completer.complete(null);
        },
      ),
    );
    try {
      return await completer.future.timeout(const Duration(seconds: 5));
    } on TimeoutException {
      _rewardedCompleter = null;
      return null;
    }
  }

  @override
  Future<bool> showRewardedAd({required String placementId}) async {
    final ad = await _loadRewarded();
    if (ad == null) return false;

    var earned = false;
    _onAdStarted();
    ad.fullScreenContentCallback = FullScreenContentCallback<RewardedInterstitialAd>(
      onAdShowedFullScreenContent: (_) {},
      onAdDismissedFullScreenContent: (ad) {
        _onAdFinished();
        ad.dispose();
        if (identical(_rewardedAd, ad)) _rewardedAd = null;
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        _onAdFinished();
        ad.dispose();
        if (identical(_rewardedAd, ad)) _rewardedAd = null;
      },
    );

    try {
      await ad.show(onUserEarnedReward: (_, __) => earned = true);
    } catch (_) {
      _onAdFinished();
      return false;
    }
    return earned;
  }

  // ---------------------------------------------------------------------------
  // 音频管理（与 Web 端行为一致）
  // ---------------------------------------------------------------------------

  void _onAdStarted() {
    _mutedBeforeAd = AudioManager.I.isMuted;
    _bgmBeforeAd = AudioManager.I.isMusicPlaying;
    if (!_mutedBeforeAd) AudioManager.I.setMuted(true);
    if (_bgmBeforeAd) AudioManager.I.stopBGM();
  }

  void _onAdFinished() {
    if (!_mutedBeforeAd) AudioManager.I.setMuted(false);
    if (_bgmBeforeAd) AudioManager.I.playBGM('bgm.mp3');
    _bgmBeforeAd = false;
  }

  // ---------------------------------------------------------------------------
  // AdService 生命周期方法（AdMob 无需上报，保留空实现）
  // ---------------------------------------------------------------------------

  @override
  Future<void> initialize() async {}

  @override
  void gameLoadingFinished() {}

  @override
  void gameplayStart() {}

  @override
  void gameplayStop() {}
}

/// 平台工厂函数：原生（Android/iOS）下返回 AdMob 实现。
AdService createPlatformAdService() => AdMobAdService();
