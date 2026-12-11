// iOS 跟踪授权（ATT）请求。
//
// Godot 引擎的 iOS 模板里没有任何 ATTrackingManager 相关代码（已验证导出产物
// 的 libgodot.a 里 ATTrackingManager / NSUserTrackingUsageDescription 都是 0 命中），
// 所以必须自己在原生侧补。缺这一步的后果：系统永远不弹授权框、IDFA 恒为 0，
// App Store Connect 的「用于跟踪的数据」声明也过不了审核。
//
// 做法：本文件直接编译进 App target（由 tools/patch_ios_att.py 注入），
// 通过 +load 注册 UIApplicationDidBecomeActiveNotification，在 App 真正进入前台
// 后延迟一小段时间请求一次，避免冷启动阶段抢在首帧前弹窗导致黑屏观感。
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#if __has_include(<AppTrackingTransparency/AppTrackingTransparency.h>)
#import <AppTrackingTransparency/AppTrackingTransparency.h>
#define WS_HAS_ATT 1
#else
#define WS_HAS_ATT 0
#endif

@interface WSATTHelper : NSObject
@end

@implementation WSATTHelper

+ (void)load {
    [[NSNotificationCenter defaultCenter]
        addObserverForName:UIApplicationDidBecomeActiveNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(__unused NSNotification *note) {
                    [WSATTHelper requestTrackingOnce];
                }];
}

+ (void)requestTrackingOnce {
#if WS_HAS_ATT
    if (@available(iOS 14, *)) {
        static BOOL requested = NO;
        if (requested) {
            return;
        }
        requested = YES;
        // 让首帧先渲染完，再弹系统授权框
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [ATTrackingManager
                requestTrackingAuthorizationWithCompletionHandler:^(
                    ATTrackingManagerAuthorizationStatus status) {
                    NSLog(@"[ATT] authorization status = %ld", (long)status);
                }];
        });
    }
#endif
}

@end