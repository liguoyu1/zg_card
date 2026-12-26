//
// AdMobBridge.m —— Godot iOS 侧的 AdMob 广告桥（原生编进 App target，文件 IPC）
//
// 为什么不是 GDExtension：Godot 4 的 iOS 插件必须是 GDExtension（要 godot-cpp 编
// xcframework），本机拿不到 godot-cpp。这里和 StoreKitBridge.m 同一套办法：原生代码
// 直接编进 App target，用 Documents/zg_ads/ 下的 JSON 文件与 GDScript 通话。
//
// 广告位与源端 Flutter 版一一对应（ad_service_admob.dart）：
//   插屏（对局开始前）：ios_wscard_insert = ca-app-pub-8497428839827677/8065702867（新 Interstitial 位；旧 high 实为 Native）
//   激励（战后翻倍）  ：ios_wscard_reward = ca-app-pub-8497428839827677/6764152533
//
// 文件协议：
//   req.json  ← GDScript 写：{"op":"preload_interstitial"|"interstitial"|"rewarded","seq":N}
//   res.json  → 原生写：
//      {"seq":N,"op":"preload_interstitial","status":"ready"|"failed","error":"..."}
//      {"seq":N,"op":"interstitial","status":"closed"|"failed","error":"..."}
//      {"seq":N,"op":"rewarded","status":"rewarded"|"skipped"|"failed","error":"..."}
// 请求文件读完即删（防止重复拉起同一次广告），与 StoreKitBridge 同一约定。
//

#import <Foundation/Foundation.h>
#import <GoogleMobileAds/GoogleMobileAds.h>
#import <UIKit/UIKit.h>

static NSString *const kWSAdDir = @"zg_ads";
static NSString *const kWSAdUnitInterstitial = @"ca-app-pub-8497428839827677/8065702867";
static NSString *const kWSAdUnitRewarded = @"ca-app-pub-8497428839827677/6764152533";

@interface WSAdMobBridge : NSObject <GADFullScreenContentDelegate>
@end

@implementation WSAdMobBridge {
	GADInterstitialAd *_interstitial;
	GADRewardedAd *_rewarded;
	BOOL _interstitialLoading;
	BOOL _rewardedLoading;
	NSTimer *_poller;
	NSTimeInterval _lastPoll;
	BOOL _sdkReady;
	// 正在展示的广告（dismiss 回调里据此回执并区分插屏/激励）
	NSNumber *_interstitialSeq;
	NSNumber *_rewardedSeq;
	BOOL _rewardedEarned;
}

+ (void)load {
	// 延迟 1.2s 起来：等 App 完成启动、rootViewController 就位再初始化 SDK
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
	               dispatch_get_main_queue(), ^{
		[[WSAdMobBridge shared] start];
	});
}

+ (instancetype)shared {
	static WSAdMobBridge *s = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		s = [[WSAdMobBridge alloc] init];
	});
	return s;
}

- (void)start {
	NSString *dir = [self dir];
	if (dir.length == 0) {
		return;
	}
	// 清掉上一次崩溃遗留的请求，避免"启动就弹广告"
	[[NSFileManager defaultManager] removeItemAtPath:[dir stringByAppendingPathComponent:@"req.json"]
											   error:nil];

	[GADMobileAds.sharedInstance startWithCompletionHandler:^(GADInitializationStatus *_Nonnull status) {
		_sdkReady = YES;
		// 与源端一致：启动即预载插屏
		[self loadInterstitial];
	}];

	_poller = [NSTimer scheduledTimerWithTimeInterval:0.4
											   target:self
											 selector:@selector(poll)
											 userInfo:nil
											  repeats:YES];
}

- (NSString *)dir {
	NSArray *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
	if (docs.count == 0) {
		return @"";
	}
	NSString *dir = [docs[0] stringByAppendingPathComponent:kWSAdDir];
	[[NSFileManager defaultManager] createDirectoryAtPath:dir
							  withIntermediateDirectories:YES
											   attributes:nil
													error:nil];
	return dir;
}

- (void)poll {
	// 文件时间戳节流，避免 0.4s 一次同步读盘
	NSString *path = [[self dir] stringByAppendingPathComponent:@"req.json"];
	if (path.length == 0) {
		return;
	}
	NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
	if (attrs == nil) {
		return;
	}
	NSTimeInterval mtime = [attrs[NSFileModificationDate] timeIntervalSince1970];
	if (mtime <= _lastPoll) {
		return;
	}
	_lastPoll = mtime;

	NSData *data = [NSData dataWithContentsOfFile:path];
	[[NSFileManager defaultManager] removeItemAtPath:path error:nil];
	if (data.length == 0) {
		return;
	}
	NSDictionary *req = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
	if (![req isKindOfClass:[NSDictionary class]]) {
		return;
	}
	NSString *op = req[@"op"];
	NSNumber *seq = req[@"seq"] ?: @(0);

	if ([op isEqualToString:@"preload_interstitial"]) {
		if (_interstitial != nil) {
			[self reply:@{@"seq": seq, @"op": op, @"status": @"ready"}];
		} else {
			[self loadInterstitial];
			[self reply:@{@"seq": seq, @"op": op, @"status": _interstitialLoading ? @"ready" : @"failed",
						  @"error": _interstitialLoading ? @"" : @"load not started"}];
		}
		return;
	}
	if ([op isEqualToString:@"interstitial"]) {
		[self showInterstitialWithSeq:seq];
		return;
	}
	if ([op isEqualToString:@"rewarded"]) {
		[self showRewardedWithSeq:seq];
		return;
	}
	[self reply:@{@"seq": seq, @"op": op ?: @"", @"status": @"failed", @"error": @"unknown op"}];
}

- (void)reply:(NSDictionary *)dict {
	NSString *path = [[self dir] stringByAppendingPathComponent:@"res.json"];
	NSData *data = [NSJSONSerialization dataWithJSONObject:dict options:0 error:nil];
	if (data == nil) {
		return;
	}
	// 原子写：GDScript 侧轮询时不会读到半截文件
	[data writeToFile:path atomically:YES];
}

#pragma mark - 插屏

- (void)loadInterstitial {
	if (_interstitial != nil || _interstitialLoading || !_sdkReady) {
		return;
	}
	_interstitialLoading = YES;
	__weak WSAdMobBridge *weakSelf = self;
	[GADInterstitialAd loadWithAdUnitID:kWSAdUnitInterstitial
								request:[GADRequest request]
					  completionHandler:^(GADInterstitialAd *ad, NSError *error) {
		WSAdMobBridge *self_ = weakSelf;
		if (self_ == nil) {
			return;
		}
		self_->_interstitialLoading = NO;
		if (error != nil || ad == nil) {
			return;
		}
		self_->_interstitial = ad;
		ad.fullScreenContentDelegate = (id<GADFullScreenContentDelegate>)self_;
	}];
}

- (void)showInterstitialWithSeq:(NSNumber *)seq {
	if (_interstitial == nil) {
		[self reply:@{@"seq": seq, @"op": @"interstitial", @"status": @"failed",
					  @"error": @"not ready"}];
		return;
	}
	GADInterstitialAd *ad = _interstitial;
	_interstitial = nil;
	_interstitialSeq = seq;
	ad.fullScreenContentDelegate = self;
	[ad presentFromRootViewController:[self rootViewController]];
}

#pragma mark - 激励

- (void)showRewardedWithSeq:(NSNumber *)seq {
	__weak WSAdMobBridge *weakSelf = self;
	void (^present)(GADRewardedAd *) = ^(GADRewardedAd *ad) {
		WSAdMobBridge *self_ = weakSelf;
		if (self_ == nil || ad == nil) {
			[weakSelf reply:@{@"seq": seq, @"op": @"rewarded", @"status": @"failed",
							  @"error": @"not ready"}];
			return;
		}
		self_->_rewardedSeq = seq;
		self_->_rewardedEarned = NO;
		ad.fullScreenContentDelegate = self_;
		[ad presentFromRootViewController:[self_ rootViewController]
				   userDidEarnRewardHandler:^{
			// 只有这里被调到才算"看完了"——与源端一致，没走这里一律不发奖
			WSAdMobBridge *s = weakSelf;
			if (s == nil) {
				return;
			}
			s->_rewardedEarned = YES;
			[s reply:@{@"seq": seq, @"op": @"rewarded", @"status": @"rewarded"}];
		}];
	};

	if (_rewarded != nil) {
		GADRewardedAd *ad = _rewarded;
		_rewarded = nil;
		present(ad);
		return;
	}
	_rewardedLoading = YES;
	[GADRewardedAd loadWithAdUnitID:kWSAdUnitRewarded
							request:[GADRequest request]
				  completionHandler:^(GADRewardedAd *ad, NSError *error) {
		WSAdMobBridge *self_ = weakSelf;
		if (self_ == nil) {
			return;
		}
		self_->_rewardedLoading = NO;
		if (error != nil || ad == nil) {
			[weakSelf reply:@{@"seq": seq, @"op": @"rewarded", @"status": @"failed",
							  @"error": error.localizedDescription ?: @"load failed"}];
			return;
		}
		present(ad);
	}];
}

#pragma mark - GADFullScreenContentDelegate

- (void)adDidDismissFullScreenContent:(id<GADFullScreenPresentingAd>)ad {
	if (_rewardedSeq != nil) {
		if (!_rewardedEarned) {
			[self reply:@{@"seq": _rewardedSeq, @"op": @"rewarded", @"status": @"skipped"}];
		}
		_rewardedSeq = nil;
		_rewardedEarned = NO;
		return;
	}
	if (_interstitialSeq != nil) {
		[self reply:@{@"seq": _interstitialSeq, @"op": @"interstitial", @"status": @"closed"}];
		_interstitialSeq = nil;
		[self loadInterstitial];
	}
}

- (void)ad:(id<GADFullScreenPresentingAd>)ad didFailToPresentFullScreenContentWithError:(NSError *)error {
	if (_rewardedSeq != nil) {
		[self reply:@{@"seq": _rewardedSeq, @"op": @"rewarded", @"status": @"failed",
					  @"error": error.localizedDescription ?: @"present failed"}];
		_rewardedSeq = nil;
		return;
	}
	if (_interstitialSeq != nil) {
		[self reply:@{@"seq": _interstitialSeq, @"op": @"interstitial", @"status": @"failed",
					  @"error": error.localizedDescription ?: @"present failed"}];
		_interstitialSeq = nil;
	}
}

#pragma mark - 工具

- (UIViewController *)rootViewController {
	UIWindow *keyWindow = nil;
	for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
		if (![scene isKindOfClass:[UIWindowScene class]]) {
			continue;
		}
		for (UIWindow *w in ((UIWindowScene *)scene).windows) {
			if (w.isKeyWindow) {
				keyWindow = w;
				break;
			}
		}
		if (keyWindow != nil) {
			break;
		}
	}
	if (keyWindow == nil) {
		// 极早期场景还没连上时的兜底（UIApplication.windows 在 iOS15 起废弃）
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
		keyWindow = UIApplication.sharedApplication.windows.firstObject;
#pragma clang diagnostic pop
	}
	UIViewController *vc = keyWindow.rootViewController;
	while (vc.presentedViewController != nil) {
		vc = vc.presentedViewController;
	}
	return vc;
}

@end