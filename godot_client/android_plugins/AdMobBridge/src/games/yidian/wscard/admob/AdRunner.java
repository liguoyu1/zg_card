package games.yidian.wscard.admob;

import android.app.Activity;
import android.app.Application;
import android.content.Context;
import android.os.Bundle;
import android.util.Log;

import androidx.annotation.NonNull;

import com.google.android.gms.ads.AdError;
import com.google.android.gms.ads.AdRequest;
import com.google.android.gms.ads.FullScreenContentCallback;
import com.google.android.gms.ads.LoadAdError;
import com.google.android.gms.ads.MobileAds;
import com.google.android.gms.ads.interstitial.InterstitialAd;
import com.google.android.gms.ads.interstitial.InterstitialAdLoadCallback;
import com.google.android.gms.ads.rewarded.RewardedAd;
import com.google.android.gms.ads.rewarded.RewardedAdLoadCallback;

/**
 * AdMob 广告（Android 侧），由 GDScript 用 JavaClassWrapper 直接调用。
 *
 * 为什么不用 GodotPlugin：Godot 4 的 Android 插件要在导出时把 gdap 写进 assets 并
 * 由 GodotPluginRegistry 装载，链路里任何一环没对齐，插件就是静默不生效。而
 * JavaClassWrapper 是引擎自带的 JNI 反射入口，只要类在 dex 里就能调，不需要注册。
 * 所以这里做成一个纯静态工具类，jar 由 build.gradle 直接编进包。
 *
 * 广告位与源端 Flutter 版一致：
 *   插屏（对局开始前）and_wscard_high   = ca-app-pub-8497428839827677/9905321196
 *   激励（战后翻倍）  and_wscard_reward = ca-app-pub-8497428839827677/9793640552
 *
 * GDScript 用法（scripts/net/ad_service.gd）：
 *   var cls = JavaClassWrapper.wrap("games.yidian.wscard.admob.AdRunner")
 *   cls.init()
 *   cls.requestAd("rewarded", seq)
 *   cls.pollResult(seq)  → "" | "rewarded" | "skipped" | "closed" | "failed"
 */
public final class AdRunner {
	private static final String TAG = "AdRunner";

	private static final String UNIT_INTERSTITIAL = "ca-app-pub-8497428839827677/9905321196";
	private static final String UNIT_REWARDED = "ca-app-pub-8497428839827677/9793640552";

	private static InterstitialAd interstitial;
	private static RewardedAd rewarded;
	private static boolean interstitialLoading;
	private static boolean rewardedLoading;
	private static boolean sdkReady;
	private static boolean initialized;

	private static Context appContext;
	private static Activity currentActivity;

	private static volatile int pendingSeq;
	private static volatile String pendingOp = "";
	private static volatile String pendingResult = "";

	private AdRunner() {
	}

	/** 初始化 SDK 并挂 Activity 生命周期回调（拿得到前台 Activity 才能展示广告） */
	public static synchronized void init() {
		if (initialized) {
			return;
		}
		initialized = true;
		appContext = currentApplication();
		if (appContext == null) {
			Log.w(TAG, "no application context yet");
			return;
		}
		if (appContext instanceof Application) {
			((Application) appContext).registerActivityLifecycleCallbacks(new Application.ActivityLifecycleCallbacks() {
				@Override
				public void onActivityResumed(@NonNull Activity activity) {
					currentActivity = activity;
				}

				@Override
				public void onActivityPaused(@NonNull Activity activity) {
					if (currentActivity == activity) {
						currentActivity = null;
					}
				}

				@Override
				public void onActivityCreated(@NonNull Activity activity, Bundle savedInstanceState) {
					currentActivity = activity;
				}

				@Override
				public void onActivityStarted(@NonNull Activity activity) {
					currentActivity = activity;
				}

				@Override
				public void onActivityStopped(@NonNull Activity activity) {
				}

				@Override
				public void onActivitySaveInstanceState(@NonNull Activity activity, Bundle outState) {
				}

				@Override
				public void onActivityDestroyed(@NonNull Activity activity) {
					if (currentActivity == activity) {
						currentActivity = null;
					}
				}
			});
		}
		MobileAds.initialize(appContext, status -> {
			sdkReady = true;
			loadInterstitial();
		});
	}

	public static void requestAd(String op, int seq) {
		init();
		pendingSeq = seq;
		pendingOp = op == null ? "" : op;
		pendingResult = "";
		if (!sdkReady) {
			pendingResult = "failed";
			return;
		}
		if ("interstitial".equals(pendingOp)) {
			showInterstitial();
		} else if ("rewarded".equals(pendingOp)) {
			showRewarded();
		} else {
			pendingResult = "failed";
		}
	}

	public static String pollResult(int seq) {
		if (seq != pendingSeq) {
			return "";
		}
		return pendingResult == null ? "" : pendingResult;
	}

	// ────────────────────────── 内部 ──────────────────────────

	private static Context currentApplication() {
		try {
			Class<?> at = Class.forName("android.app.ActivityThread");
			Object thread = at.getMethod("currentActivityThread").invoke(null);
			if (thread == null) {
				return null;
			}
			Object app = at.getMethod("getApplication").invoke(thread);
			return app instanceof Context ? (Context) app : null;
		} catch (Throwable t) {
			Log.w(TAG, "currentApplication failed: " + t);
			return null;
		}
	}

	private static void loadInterstitial() {
		if (interstitial != null || interstitialLoading || appContext == null) {
			return;
		}
		interstitialLoading = true;
		InterstitialAd.load(appContext, UNIT_INTERSTITIAL, new AdRequest.Builder().build(),
				new InterstitialAdLoadCallback() {
					@Override
					public void onAdLoaded(@NonNull InterstitialAd ad) {
						interstitialLoading = false;
						interstitial = ad;
						ad.setFullScreenContentCallback(new FullScreenContentCallback() {
							@Override
							public void onAdDismissedFullScreenContent() {
								interstitial = null;
								if ("interstitial".equals(pendingOp)) {
									pendingResult = "closed";
								}
								loadInterstitial();
							}

							@Override
							public void onAdFailedToShowFullScreenContent(@NonNull AdError error) {
								interstitial = null;
								if ("interstitial".equals(pendingOp)) {
									pendingResult = "failed";
								}
							}
						});
					}

					@Override
					public void onAdFailedToLoad(@NonNull LoadAdError error) {
						interstitialLoading = false;
						Log.w(TAG, "interstitial load failed: " + error.getMessage());
						if ("interstitial".equals(pendingOp)) {
							pendingResult = "failed";
						}
					}
				});
	}

	private static void showInterstitial() {
		final Activity act = currentActivity;
		final InterstitialAd ad = interstitial;
		if (act == null || ad == null) {
			pendingResult = "failed";
			return;
		}
		act.runOnUiThread(() -> ad.show(act));
	}

	private static void showRewarded() {
		if (currentActivity == null) {
			pendingResult = "failed";
			return;
		}
		if (rewarded != null) {
			presentRewarded(rewarded);
			return;
		}
		if (rewardedLoading) {
			return;
		}
		rewardedLoading = true;
		RewardedAd.load(appContext, UNIT_REWARDED, new AdRequest.Builder().build(),
				new RewardedAdLoadCallback() {
					@Override
					public void onAdLoaded(@NonNull RewardedAd ad) {
						rewardedLoading = false;
						rewarded = ad;
						presentRewarded(ad);
					}

					@Override
					public void onAdFailedToLoad(@NonNull LoadAdError error) {
						rewardedLoading = false;
						Log.w(TAG, "rewarded load failed: " + error.getMessage());
						if ("rewarded".equals(pendingOp)) {
							pendingResult = "failed";
						}
					}
				});
	}

	private static void presentRewarded(RewardedAd ad) {
		final Activity act = currentActivity;
		if (act == null) {
			pendingResult = "failed";
			return;
		}
		final boolean[] earned = {false};
		ad.setFullScreenContentCallback(new FullScreenContentCallback() {
			@Override
			public void onAdDismissedFullScreenContent() {
				rewarded = null;
				if ("rewarded".equals(pendingOp) && !earned[0]) {
					// 没拿到奖励回调就关掉 = 没看完，不发奖（与源端一致）
					pendingResult = "skipped";
				}
			}

			@Override
			public void onAdFailedToShowFullScreenContent(@NonNull AdError error) {
				rewarded = null;
				if ("rewarded".equals(pendingOp)) {
					pendingResult = "failed";
				}
			}
		});
		act.runOnUiThread(() -> ad.show(act, item -> {
			earned[0] = true;
			if ("rewarded".equals(pendingOp)) {
				pendingResult = "rewarded";
			}
		}));
	}
}