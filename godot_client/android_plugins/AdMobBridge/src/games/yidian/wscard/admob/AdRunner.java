package games.yidian.wscard.admob;

import android.app.Activity;
import android.app.Application;
import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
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
import com.google.android.gms.ads.rewardedinterstitial.RewardedInterstitialAd;
import com.google.android.gms.ads.rewardedinterstitial.RewardedInterstitialAdLoadCallback;
import com.google.android.gms.ads.AdListener;
import com.google.android.gms.ads.AdSize;
import com.google.android.gms.ads.AdView;
import com.google.android.gms.ads.appopen.AppOpenAd;
import com.google.android.gms.ads.nativead.NativeAd;
import com.google.android.gms.ads.nativead.NativeAdOptions;
import com.google.android.gms.ads.AdLoader;
import com.google.android.gms.ads.identifier.AdvertisingIdClient;

/**
 * AdMob 广告（Android 侧），由 GDScript 用 JavaClassWrapper 直接调用。
 *
 * 为什么不用 GodotPlugin：Godot 4 的 Android 插件要在导出时把 gdap 写进 assets 并
 * 由 GodotPluginRegistry 装载，链路里任何一环没对齐，插件就是静默不生效。而
 * JavaClassWrapper 是引擎自带的 JNI 反射入口，只要类在 dex 里就能调，不需要注册。
 * 所以这里做成一个纯静态工具类，jar 由 build.gradle 直接编进包。
 *
 * 广告位与源端 Flutter 版一致：
 *   插屏（对局前/结算后）  and_wscard_insert = ca-app-pub-8497428839827677/5061457541（真机确认：新 Interstitial 位）
 *   激励（战后翻倍）        and_wscard_reward = ca-app-pub-8497428839827677/9793640552（实际格式 Rewarded Interstitial）
 *   注：and_wscard_high 9905321196 实为 Native 原生广告（不可当插屏）；and_wscard_line 4732885569 为 Banner。
 *
 * GDScript 用法（scripts/net/ad_service.gd）：
 *   var cls = JavaClassWrapper.wrap("games.yidian.wscard.admob.AdRunner")
 *   cls.init()                       // 启动时 warmup，预加载插屏
 *   cls.requestAd("rewarded", seq)
 *   cls.pollResult(seq)  → "" | "rewarded" | "skipped" | "closed" | "failed"
 *
 * 2026-12-26 修复（导致「客户端上没有广告」的根因）：
 *  1. init() 以前只在第一次点广告时调用；此刻 Activity 早已 resumed，刚注册的
 *     ActivityLifecycleCallbacks 不会补发 onActivityResumed，currentActivity 恒为 null；
 *     且 MobileAds.initialize 是异步的，requestAd 立刻因 !sdkReady 写 failed。
 *     → 第一次（乃至之后每次）请求都直接失败。现在：启动即 warmup；resolveActivity()
 *       通过 Godot 的公开 API (Godot.Companion.getInstance(ctx).getActivity()) 立刻拿到
 *       Activity；未初始化完的请求挂起，SDK ready 后再继续，不再立刻失败。
 *  2. 插屏预加载完成时若正有等待中的插屏请求，立即展示；失败/关闭后自动补载。
 */
public final class AdRunner {
	private static final String TAG = "AdRunner";

	private static final String UNIT_INTERSTITIAL = "ca-app-pub-8497428839827677/5061457541";
	private static final String UNIT_REWARDED = "ca-app-pub-8497428839827677/9793640552";
	// 历史位：high 实为 Native，line 为 Banner，当前 UI 未用；仅保留给格式探测/后续原生位。
	private static final String UNIT_NATIVE_HIGH = "ca-app-pub-8497428839827677/9905321196";
	// Google 官方测试广告位（仅 debuggable 构建使用；正式包永远用上面的真实广告位）。
	// 真机实测：仓库里 Flutter 配置的 9905321196 / 9793640552 在 AdMob 后台被判定
	// "Ad unit doesn't match format"，DEBUG 构建先用测试位验证完整展示/奖励链路。
	private static final String TEST_UNIT_INTERSTITIAL = "ca-app-pub-3940256099942544/1033173712";
	/** 调试：读取当前 Android 广告标识符 GAID/AAID（仅打日志，不落盘、不上传）。 */
	public static void logAdvertisingId() {
		new Thread(() -> {
			try {
				AdvertisingIdClient.Info info = AdvertisingIdClient.getAdvertisingIdInfo(appContext);
				if (info == null) { Log.w(TAG, "GAID info=null"); return; }
				Log.i(TAG, "GAID id=" + info.getId() + " limitAdTracking=" + info.isLimitAdTrackingEnabled());
			} catch (Throwable t) {
				Log.w(TAG, "GAID read failed: " + t);
			}
		}, "zg-gaid").start();
	}

	/** 单发探测：新的 and_wscard_insert（5061457541）是否确实是 Interstitial 格式。只发 1 个请求。 */
	public static void probeInsert() {
		init();
		MAIN.post(() -> {
			final String unit = UNIT_INTERSTITIAL;
			Log.i(TAG, "PROBE insert interstitial -> " + unit);
			InterstitialAd.load(appContext, unit, new AdRequest.Builder().build(), new InterstitialAdLoadCallback() {
				@Override public void onAdLoaded(@NonNull InterstitialAd ad) { Log.i(TAG, "PROBE insert interstitial OK"); }
				@Override public void onAdFailedToLoad(@NonNull LoadAdError e) { Log.w(TAG, "PROBE insert interstitial FAIL : " + e.getMessage()); }
			});
		});
	}

	// 调试用：探测同一广告位 ID 在 AdMob 后台究竟是哪种格式（真机日志回执）
	public static void probeFormats() {
		init();
		MAIN.post(() -> {
			final String[] tails = {"9905321196", "9793640552", "4732885569"};
			// 追加交叉格式探测：Rewarded / Interstitial
			for (final String tail : tails) {
				final String unitR = "ca-app-pub-8497428839827677/" + tail;
				RewardedAd.load(appContext, unitR, new AdRequest.Builder().build(), new RewardedAdLoadCallback() {
					@Override public void onAdLoaded(@NonNull RewardedAd ad) { Log.i(TAG, "PROBE rewarded OK " + tail); }
					@Override public void onAdFailedToLoad(@NonNull LoadAdError e) { Log.w(TAG, "PROBE rewarded FAIL " + tail + " : " + e.getMessage()); }
				});
				InterstitialAd.load(appContext, unitR, new AdRequest.Builder().build(), new InterstitialAdLoadCallback() {
					@Override public void onAdLoaded(@NonNull InterstitialAd ad) { Log.i(TAG, "PROBE interstitial OK " + tail); }
					@Override public void onAdFailedToLoad(@NonNull LoadAdError e) { Log.w(TAG, "PROBE interstitial FAIL " + tail + " : " + e.getMessage()); }
				});
				AppOpenAd.load(appContext, unitR, new AdRequest.Builder().build(), new AppOpenAd.AppOpenAdLoadCallback() {
					@Override public void onAdLoaded(@NonNull AppOpenAd ad) { Log.i(TAG, "PROBE appopen OK " + tail); }
					@Override public void onAdFailedToLoad(@NonNull LoadAdError e) { Log.w(TAG, "PROBE appopen FAIL " + tail + " : " + e.getMessage()); }
				});
				if ("9905321196".equals(tail)) {
					new AdLoader.Builder(appContext, unitR)
						.forNativeAd(new NativeAd.OnNativeAdLoadedListener() {
							@Override public void onNativeAdLoaded(@NonNull NativeAd ad) { Log.i(TAG, "PROBE native OK " + tail); }
						})
						.withAdListener(new AdListener() {
							@Override public void onAdFailedToLoad(@NonNull LoadAdError e) { Log.w(TAG, "PROBE native FAIL " + tail + " : " + e.getMessage()); }
						})
						.build().loadAd(new AdRequest.Builder().build());
				}
			}
			for (final String tail : tails) {
				final String unit = "ca-app-pub-8497428839827677/" + tail;
				RewardedInterstitialAd.load(appContext, unit, new AdRequest.Builder().build(),
					new RewardedInterstitialAdLoadCallback() {
						@Override public void onAdLoaded(@NonNull RewardedInterstitialAd ad) { Log.i(TAG, "PROBE rewarded_interstitial OK " + tail); }
						@Override public void onAdFailedToLoad(@NonNull LoadAdError e) { Log.w(TAG, "PROBE rewarded_interstitial FAIL " + tail + " : " + e.getMessage()); }
					});
				try {
					AdView v = new AdView(appContext);
					v.setAdUnitId(unit);
					v.setAdSize(AdSize.BANNER);
					v.setAdListener(new AdListener() {
						@Override public void onAdLoaded() { Log.i(TAG, "PROBE banner OK " + tail); }
						@Override public void onAdFailedToLoad(@NonNull LoadAdError e) { Log.w(TAG, "PROBE banner FAIL " + tail + " : " + e.getMessage()); }
					});
					v.loadAd(new AdRequest.Builder().build());
				} catch (Throwable t) { Log.w(TAG, "PROBE banner EX " + tail + " : " + t); }
			}
		});
	}
	private static final String TEST_UNIT_REWARDED = "ca-app-pub-3940256099942544/5224354917";

	private static boolean debuggableBuild() {
		try {
			return appContext != null
					&& (appContext.getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0;
		} catch (Throwable t) {
			return false;
		}
	}

	private static String unitInterstitial() {
		return debuggableBuild() ? TEST_UNIT_INTERSTITIAL : UNIT_INTERSTITIAL;
	}

	private static String unitRewarded() {
		return debuggableBuild() ? TEST_UNIT_REWARDED : UNIT_REWARDED;
	}

	// 跨线程可见性：MobileAds.initialize / 加载回调在别的线程写，GDScript 主线程读。
	// 之前 sdkReady 是普通 boolean，主线程可能永远读不到 true → resumePending 直接返回，
	// GDScript 轮询 90s 拿不到结果（真机实测：预加载日志有，点击后没有任何请求）。
	private static volatile InterstitialAd interstitial;
	private static volatile RewardedAd rewarded;
	private static volatile boolean interstitialLoading;
	private static volatile boolean rewardedLoading;
	private static volatile boolean sdkReady;
	private static volatile boolean initialized;

	private static Context appContext;
	private static volatile Activity currentActivity;

	private static volatile int pendingSeq;
	private static volatile String pendingOp = "";
	private static volatile String pendingResult = "";
	private static int activityRetries = 0;

	private static final Handler MAIN = new Handler(Looper.getMainLooper());

	private AdRunner() {
	}

	/** 启动时调一次：拿 Activity、注册生命周期回调、初始化 SDK 并预载插屏。可重复调用。 */
	public static synchronized void init() {
		if (initialized) {
			if (pendingOp.length() > 0 && sdkReady && pendingResult.isEmpty()) {
				MAIN.post(AdRunner::resumePending);
			}
			return;
		}
		initialized = true;
		appContext = currentApplication();
		if (appContext == null) {
			initialized = false;
			Log.w(TAG, "no application context yet");
			return;
		}
		if (appContext instanceof Application) {
			((Application) appContext).registerActivityLifecycleCallbacks(new Application.ActivityLifecycleCallbacks() {
				@Override
				public void onActivityResumed(@NonNull Activity activity) {
					currentActivity = activity;
					if (sdkReady && pendingOp.length() > 0 && pendingResult.isEmpty()) {
						MAIN.post(AdRunner::resumePending);
					}
				}

				@Override
				public void onActivityPaused(@NonNull Activity activity) {
					// 只清掉同一个 Activity；广告展示期间系统可能先 pause 再开新 Activity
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
		// 关键：init 是在 Godot 主循环里被调用的，Activity 已经 resumed；只靠回调会永远拿不到。
		currentActivity = resolveActivity();
		// AdMob 的 initialize / load / show 全部必须在 Android 主线程(UI Looper)调用。
		// GDScript 的 JavaClassWrapper 调用发生在 Godot 线程：真机实测在 Godot 线程直接
		// 调 RewardedAd.load 时 SDK 既不给成功也不给失败回调（等 46s+ 无反应）。
		MAIN.post(() -> MobileAds.initialize(appContext, status -> {
			sdkReady = true;
			loadInterstitial();
			resumePending();
		}));
	}

	public static void requestAd(String op, int seq) {
		Log.i(TAG, "requestAd op=" + op + " seq=" + seq + " sdkReady=" + sdkReady + " initialized=" + initialized);
		init();
		pendingSeq = seq;
		pendingOp = op == null ? "" : op;
		pendingResult = "";
		activityRetries = 0;
		if (!"rewarded".equals(pendingOp) && !"interstitial".equals(pendingOp)) {
			pendingResult = "failed";
			return;
		}
		if (currentActivity == null) {
			currentActivity = resolveActivity();
		}
		if (sdkReady) {
			// 必须切回 UI 线程再加载/展示（见 init() 里的说明）
			MAIN.post(AdRunner::resumePending);
		}
		// 未 ready：不写 failed，挂起等 MobileAds.initialize 回调里的 resumePending()
	}

	public static String pollResult(int seq) {
		if (seq != pendingSeq) {
			return "";
		}
		return pendingResult == null ? "" : pendingResult;
	}

	/** SDK ready / Activity 到位后，真正去加载或展示等待中的那次请求。 */
	private static void resumePending() {
		Log.i(TAG, "resumePending op=" + pendingOp + " sdkReady=" + sdkReady + " hasActivity=" + (currentActivity != null) + " result=" + pendingResult);
		if (!sdkReady || pendingOp.isEmpty() || !pendingResult.isEmpty()) {
			return;
		}
		if (currentActivity == null) {
			currentActivity = resolveActivity();
		}
		if (currentActivity == null) {
			if (activityRetries++ < 24) {
				MAIN.postDelayed(AdRunner::resumePending, 250);
			} else {
				Log.w(TAG, "activity unavailable, giving up pending " + pendingOp);
				pendingResult = "failed";
			}
			return;
		}
		if ("rewarded".equals(pendingOp)) {
			showRewarded();
		} else if ("interstitial".equals(pendingOp)) {
			if (interstitial != null) {
				showInterstitial();
			} else {
				// 还没加载好：loadInterstitial 完成后 onAdLoaded 会自动接上等待中的请求
				loadInterstitial();
			}
		}
	}

	// ────────────────────────── 工具 ──────────────────────────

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

	/**
	 * 立刻拿到前台 Activity。
	 * 首选 Godot 的公开 API：Godot.Companion.getInstance(context).getActivity()，
	 * 不依赖 onActivityResumed 回调是否已经发生过，也不受 Android 9+ 隐藏 API 限制。
	 */
	private static Activity resolveActivity() {
		if (currentActivity != null && !currentActivity.isFinishing()) {
			return currentActivity;
		}
		try {
			Class<?> godotCls = Class.forName("org.godotengine.godot.Godot");
			Object companion = godotCls.getField("Companion").get(null);
			Object godot = companion.getClass().getMethod("getInstance", Context.class).invoke(companion, appContext);
			if (godot != null) {
				Object a = godotCls.getMethod("getActivity").invoke(godot);
				if (a instanceof Activity && !((Activity) a).isFinishing()) {
					currentActivity = (Activity) a;
					return currentActivity;
				}
			}
		} catch (Throwable t) {
			Log.w(TAG, "resolveActivity(godot) failed: " + t);
		}
		try {
			Class<?> at = Class.forName("android.app.ActivityThread");
			Object thread = at.getMethod("currentActivityThread").invoke(null);
			java.lang.reflect.Field f = at.getDeclaredField("mActivities");
			f.setAccessible(true);
			Object m = f.get(thread);
			if (m instanceof java.util.Map) {
				for (Object rec : ((java.util.Map<?, ?>) m).values()) {
					java.lang.reflect.Field af = rec.getClass().getDeclaredField("activity");
					af.setAccessible(true);
					Object a = af.get(rec);
					if (a instanceof Activity && !((Activity) a).isFinishing()) {
						currentActivity = (Activity) a;
						return currentActivity;
					}
				}
			}
		} catch (Throwable t) {
			Log.w(TAG, "resolveActivity(reflect) failed: " + t);
		}
		return null;
	}

	// ────────────────────────── 插屏 ──────────────────────────

	private static void loadInterstitial() {
		if (interstitial != null || interstitialLoading || appContext == null) {
			return;
		}
		interstitialLoading = true;
		Log.i(TAG, "calling InterstitialAd.load unit=" + unitInterstitial() + " debuggable=" + debuggableBuild());
		InterstitialAd.load(appContext, unitInterstitial(), new AdRequest.Builder().build(),
				new InterstitialAdLoadCallback() {
					@Override
					public void onAdLoaded(@NonNull InterstitialAd ad) {
						interstitialLoading = false;
						interstitial = ad;
						ad.setFullScreenContentCallback(new FullScreenContentCallback() {
							@Override
							public void onAdDismissedFullScreenContent() {
								interstitial = null;
								if ("interstitial".equals(pendingOp) && pendingResult.isEmpty()) {
									pendingResult = "closed";
								}
								loadInterstitial();
							}

							@Override
							public void onAdFailedToShowFullScreenContent(@NonNull AdError error) {
								interstitial = null;
								if ("interstitial".equals(pendingOp) && pendingResult.isEmpty()) {
									pendingResult = "failed";
								}
								loadInterstitial();
							}
						});
						// 有等待中的插屏请求 → 加载完成立即展示
						if ("interstitial".equals(pendingOp) && pendingResult.isEmpty()) {
							if (currentActivity == null) {
								currentActivity = resolveActivity();
							}
							if (currentActivity != null) {
								showInterstitial();
							}
						}
					}

					@Override
					public void onAdFailedToLoad(@NonNull LoadAdError error) {
						interstitialLoading = false;
						Log.w(TAG, "interstitial load failed: " + error.getMessage());
						if ("interstitial".equals(pendingOp) && pendingResult.isEmpty()) {
							pendingResult = "failed";
						}
					}
				});
	}

	private static void showInterstitial() {
		final Activity act = currentActivity;
		final InterstitialAd ad = interstitial;
		if (act == null || ad == null) {
			if ("interstitial".equals(pendingOp) && pendingResult.isEmpty()) {
				pendingResult = "failed";
			}
			return;
		}
		try {
			act.runOnUiThread(() -> ad.show(act));
		} catch (Throwable t) {
			Log.w(TAG, "showInterstitial failed: " + t);
			if ("interstitial".equals(pendingOp) && pendingResult.isEmpty()) {
				pendingResult = "failed";
			}
		}
	}

	// ────────────────────────── 激励 ──────────────────────────

	private static void showRewarded() {
		Log.i(TAG, "showRewarded enter loading=" + rewardedLoading + " cached=" + (rewarded != null) + " act=" + (currentActivity != null));
		if (currentActivity == null) {
			currentActivity = resolveActivity();
		}
		if (currentActivity == null) {
			if (activityRetries++ < 24) {
				MAIN.postDelayed(AdRunner::resumePending, 250);
			} else if ("rewarded".equals(pendingOp) && pendingResult.isEmpty()) {
				pendingResult = "failed";
			}
			return;
		}
		if (rewarded != null) {
			presentRewarded(rewarded);
			return;
		}
		if (rewardedLoading) {
			return; // 加载回调里会展示
		}
		if (!debuggableBuild()) {
			showRewardedInterstitial();
			return;
		}
		rewardedLoading = true;
		Log.i(TAG, "calling RewardedAd.load unit=" + unitRewarded() + " debuggable=" + debuggableBuild());
		RewardedAd.load(appContext, unitRewarded(), new AdRequest.Builder().build(),
				new RewardedAdLoadCallback() {
					@Override
					public void onAdLoaded(@NonNull RewardedAd ad) {
						Log.i(TAG, "rewarded onAdLoaded pendingOp=" + pendingOp);
						rewardedLoading = false;
						if ("rewarded".equals(pendingOp) && pendingResult.isEmpty()) {
							rewarded = ad;
							presentRewarded(ad);
						}
					}

					@Override
					public void onAdFailedToLoad(@NonNull LoadAdError error) {
						rewardedLoading = false;
						Log.w(TAG, "rewarded load failed: " + error.getMessage());
						if ("rewarded".equals(pendingOp) && pendingResult.isEmpty()) {
							pendingResult = "failed";
						}
					}
				});
	}

	/** 正式包：and_wscard_reward 在 AdMob 实际是 Rewarded Interstitial（真机探测确认），
	 *  必须用 RewardedInterstitialAd 加载/展示，奖励回调也是 onUserEarnedReward。 */
	private static void showRewardedInterstitial() {
		rewardedLoading = true;
		Log.i(TAG, "calling RewardedInterstitialAd.load unit=" + UNIT_REWARDED);
		RewardedInterstitialAd.load(appContext, UNIT_REWARDED, new AdRequest.Builder().build(),
				new RewardedInterstitialAdLoadCallback() {
					@Override
					public void onAdLoaded(@NonNull final RewardedInterstitialAd ad) {
						rewardedLoading = false;
						Log.i(TAG, "rewardedInterstitial onAdLoaded");
						if (!"rewarded".equals(pendingOp) || !pendingResult.isEmpty()) {
							return;
						}
						final Activity act = currentActivity;
						if (act == null) {
							pendingResult = "failed";
							return;
						}
						final boolean[] earned = {false};
						ad.setFullScreenContentCallback(new FullScreenContentCallback() {
							@Override
							public void onAdDismissedFullScreenContent() {
								Log.i(TAG, "rewardedInterstitial dismissed earned=" + earned[0]);
								if ("rewarded".equals(pendingOp) && pendingResult.isEmpty() && !earned[0]) {
									pendingResult = "skipped";
								}
							}

							@Override
							public void onAdFailedToShowFullScreenContent(@NonNull AdError error) {
								Log.w(TAG, "rewardedInterstitial show failed: " + error.getMessage());
								if ("rewarded".equals(pendingOp) && pendingResult.isEmpty()) {
									pendingResult = "failed";
								}
							}
						});
						Log.i(TAG, "presentRewardedInterstitial");
						try {
							act.runOnUiThread(() -> ad.show(act, item -> {
								Log.i(TAG, "rewardedInterstitial user earned");
								earned[0] = true;
								if ("rewarded".equals(pendingOp)) {
									pendingResult = "rewarded";
								}
							}));
						} catch (Throwable t) {
							Log.w(TAG, "presentRewardedInterstitial failed: " + t);
							if ("rewarded".equals(pendingOp) && pendingResult.isEmpty()) {
								pendingResult = "failed";
							}
						}
					}

					@Override
					public void onAdFailedToLoad(@NonNull LoadAdError error) {
						rewardedLoading = false;
						Log.w(TAG, "rewardedInterstitial load failed: " + error.getMessage());
						if ("rewarded".equals(pendingOp) && pendingResult.isEmpty()) {
							pendingResult = "failed";
						}
					}
				});
	}

	private static void presentRewarded(RewardedAd ad) {
		final Activity act = currentActivity;
		if (act == null) {
			if ("rewarded".equals(pendingOp) && pendingResult.isEmpty()) {
				pendingResult = "failed";
			}
			return;
		}
		final boolean[] earned = {false};
		ad.setFullScreenContentCallback(new FullScreenContentCallback() {
			@Override
			public void onAdDismissedFullScreenContent() {
				Log.i(TAG, "rewarded dismissed earned=" + earned[0] + " result=" + pendingResult);
				rewarded = null;
				if ("rewarded".equals(pendingOp) && !earned[0] && pendingResult.isEmpty()) {
					// 没拿到奖励回调就关掉 = 没看完，不发奖（与源端一致）
					pendingResult = "skipped";
				}
			}

			@Override
			public void onAdFailedToShowFullScreenContent(@NonNull AdError error) {
				rewarded = null;
				if ("rewarded".equals(pendingOp) && pendingResult.isEmpty()) {
					pendingResult = "failed";
				}
			}
		});
		try {
			Log.i(TAG, "presentRewarded showing on UI thread");
			act.runOnUiThread(() -> ad.show(act, item -> {
				Log.i(TAG, "rewarded user earned");
				earned[0] = true;
				if ("rewarded".equals(pendingOp)) {
					pendingResult = "rewarded";
				}
			}));
		} catch (Throwable t) {
			Log.w(TAG, "presentRewarded failed: " + t);
			rewarded = null;
			if ("rewarded".equals(pendingOp) && pendingResult.isEmpty()) {
				pendingResult = "failed";
			}
		}
	}
}
