// iOS 内购（StoreKit）原生桥。
//
// 为什么不用 Godot 插件：Godot 4 的 iOS 插件必须是 GDExtension（.xcframework，
// 依赖 godot-cpp 编译），本机无法获取 godot-cpp，插件产物做不出来。但 SKPaymentQueue
// 本身不需要引擎参与——它只是「发一次请求、拿一张收据」。所以这里走原生编译进
// App target（由 tools/patch_ios_project.py 注入，和 ATTHelper.m 同一套机制），
// 用文件做 IPC，GDScript 侧 scripts/net/storekit_bridge.gd 读写同一目录。
//
// 目录：<App容器>/Documents/zg_sk/
//   请求 req.json   {"op":"buy","sku":"gems_100","seq":12,"player":"odID"}
//            {"op":"restore","seq":13}
//   回执 res.json   {"seq":12,"op":"buy","status":"purchased",
//                    "productId":"gems_100","transactionId":"2000000123",
//                    "receipt":"<base64 app receipt>","quantity":1}
//            status 另有 failed（带 error）、cancelled
//   restore 每条历史交易写一行进 restore.json（JSON 数组，原子覆盖），
//   结束写 {"op":"restore","status":"done"}。
//
// 收据必须由服务端校验后再发钻石（POST /api/balance/verify-iap，transactionId 幂等），
// 客户端不做任何「本地加钻石」的动作。
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <StoreKit/StoreKit.h>

static NSString *const kWSStoreKitDir = @"zg_sk";

@interface WSStoreKitBridge : NSObject <SKPaymentTransactionObserver, SKProductsRequestDelegate>
@property(nonatomic, strong) NSTimer *pump;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *pending;
@property(nonatomic, strong) NSMutableArray *restored;
@property(nonatomic, assign) BOOL restoring;
@property(nonatomic, strong) SKProductsRequest *productsRequest;
@property(nonatomic, copy) NSString *buySku;
@property(nonatomic, strong) NSNumber *buySeq;
@end

@implementation WSStoreKitBridge

+ (instancetype)shared {
    static WSStoreKitBridge *one = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        one = [WSStoreKitBridge new];
        one.pending = [NSMutableDictionary dictionary];
        one.restored = [NSMutableArray array];
    });
    return one;
}

// App 一启动就挂上交易观察者：崩溃/超时后未完成的老交易会在下次启动被重新投递，
// 这条路径和源端 in_app_purchase 的「重新交付」语义一致。
+ (void)load {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [[SKPaymentQueue defaultQueue] addTransactionObserver:[WSStoreKitBridge shared]];
        WSStoreKitBridge *b = [WSStoreKitBridge shared];
        b.pump = [NSTimer scheduledTimerWithTimeInterval:0.4
                                                 target:b
                                               selector:@selector(pumpRequests:)
                                               userInfo:nil
                                                repeats:YES];
    });
}

+ (NSString *)dir {
    NSArray *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *base = docs.count > 0 ? docs[0] : NSTemporaryDirectory();
    NSString *dir = [base stringByAppendingPathComponent:kWSStoreKitDir];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    return dir;
}

+ (NSString *)path:(NSString *)name {
    return [[self dir] stringByAppendingPathComponent:name];
}

#pragma mark - 文件读写

static NSDictionary *WSReadJSON(NSString *path) {
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (data.length == 0) return nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [obj isKindOfClass:[NSDictionary class]] ? obj : nil;
}

static void WSWriteJSON(NSString *path, id obj) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:obj options:0 error:nil];
    if (!data) return;
    NSString *tmp = [path stringByAppendingString:@".tmp"];
    if ([data writeToFile:tmp atomically:YES]) {
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
        [[NSFileManager defaultManager] moveItemAtPath:tmp toPath:path error:nil];
    }
}

#pragma mark - 请求泵

- (void)pumpRequests:(NSTimer *)timer {
    NSString *reqPath = [WSStoreKitBridge path:@"req.json"];
    NSDictionary *req = WSReadJSON(reqPath);
    if (!req) return;
    // 先删再处理：同一条请求绝不会被执行两次（重复购买是真实扣款）
    [[NSFileManager defaultManager] removeItemAtPath:reqPath error:nil];

    NSString *op = req[@"op"] ?: @"";
    NSNumber *seq = req[@"seq"] ?: @0;
    if ([op isEqualToString:@"buy"]) {
        NSString *player = req[@"player"];
        if ([player isKindOfClass:[NSString class]] && player.length > 0) {
            WSWriteJSON([WSStoreKitBridge path:@"last_player.json"], @{@"player": player});
        }
        [self startBuy:req[@"sku"] seq:seq player:player];
    } else if ([op isEqualToString:@"restore"]) {
        [self startRestore:seq];
    }
}

- (void)startBuy:(NSString *)sku seq:(NSNumber *)seq player:(NSString *)player {
    if (sku.length == 0) {
        [self reply:@{@"seq": seq, @"op": @"buy", @"status": @"failed", @"error": @"empty sku"}];
        return;
    }
    if (![SKPaymentQueue canMakePayments]) {
        [self reply:@{@"seq": seq, @"op": @"buy", @"status": @"failed", @"error": @"payments disabled"}];
        return;
    }
    NSString *key = [NSString stringWithFormat:@"%@", seq];
    self.pending[key] = seq;
    self.buySku = sku;
    self.buySeq = seq;

    // 先查商品再下单：商品在 App Store Connect 里没配好时能明确报错，
    // 而不是发一个必然失败、且错误信息含糊的 payment。
    self.productsRequest = [[SKProductsRequest alloc]
            initWithProductIdentifiers:[NSSet setWithObject:sku]];
    self.productsRequest.delegate = self;
    [self.productsRequest start];
}

- (void)productsRequest:(SKProductsRequest *)request
     didReceiveResponse:(SKProductsResponse *)response {
    SKProduct *product = response.products.count > 0 ? response.products[0] : nil;
    if (!product) {
        [self reply:@{@"seq": self.buySeq ?: @0,
                      @"op": @"buy",
                      @"status": @"failed",
                      @"productId": self.buySku ?: @"",
                      @"error": @"product not found in App Store Connect"}];
        return;
    }
    SKMutablePayment *pay = [SKMutablePayment paymentWithProduct:product];
    pay.quantity = 1;
    NSString *player = WSReadJSON([WSStoreKitBridge path:@"last_player.json"])[@"player"];
    if ([player isKindOfClass:[NSString class]] && [player length] > 0) {
        pay.applicationUsername = player;
    }
    [[SKPaymentQueue defaultQueue] addPayment:pay];
}

- (void)request:(SKRequest *)request didFailWithError:(NSError *)error {
    [self reply:@{@"seq": self.buySeq ?: @0,
                  @"op": @"buy",
                  @"status": @"failed",
                  @"productId": self.buySku ?: @"",
                  @"error": error.localizedDescription ?: @"product request failed"}];
}

- (void)startRestore:(NSNumber *)seq {
    self.restoring = YES;
    [self.restored removeAllObjects];
    WSWriteJSON([WSStoreKitBridge path:@"restore.json"], @[]);
    self.pending[[NSString stringWithFormat:@"restore-%@", seq]] = seq;
    [[SKPaymentQueue defaultQueue] restoreCompletedTransactions];
}

- (void)reply:(NSDictionary *)payload {
    WSWriteJSON([WSStoreKitBridge path:@"res.json"], payload);
}

#pragma mark - 收据

// App 收据（verifyReceipt 需要整包收据，不是单笔 transactionReceipt）
+ (NSString *)appReceiptBase64 {
    NSURL *url = [[NSBundle mainBundle] appStoreReceiptURL];
    NSData *data = url ? [NSData dataWithContentsOfURL:url] : nil;
    if (data.length == 0) return @"";
    return [data base64EncodedStringWithOptions:0];
}

#pragma mark - SKPaymentTransactionObserver

- (void)paymentQueue:(SKPaymentQueue *)queue
 updatedTransactions:(NSArray<SKPaymentTransaction *> *)transactions {
    for (SKPaymentTransaction *t in transactions) {
        switch (t.transactionState) {
            case SKPaymentTransactionStatePurchased:
            case SKPaymentTransactionStateRestored: {
                NSString *productId = t.payment.productIdentifier ?: @"";
                NSString *txId = t.transactionIdentifier ?: @"";
                NSString *receipt = [WSStoreKitBridge appReceiptBase64];
                if (self.restoring) {
                    [self.restored addObject:@{@"productId": productId,
                                              @"transactionId": txId,
                                              @"receipt": receipt}];
                    WSWriteJSON([WSStoreKitBridge path:@"restore.json"], self.restored);
                } else {
                    [self reply:@{@"seq": [self takeSeq],
                                  @"op": @"buy",
                                  @"status": receipt.length > 0 ? @"purchased" : @"no_receipt",
                                  @"productId": productId,
                                  @"transactionId": txId,
                                  @"receipt": receipt}];
                }
                // 校验由服务端做，本地只负责把交易结掉，避免无限重投
                [queue finishTransaction:t];
                break;
            }
            case SKPaymentTransactionStateFailed: {
                NSString *err = t.error.localizedDescription ?: @"unknown";
                BOOL cancelled = (t.error.code == SKErrorPaymentCancelled);
                if (self.restoring) {
                    self.restoring = NO;
                    [self reply:@{@"op": @"restore", @"status": @"failed", @"error": err}];
                } else {
                    [self reply:@{@"seq": [self takeSeq],
                                  @"op": @"buy",
                                  @"status": cancelled ? @"cancelled" : @"failed",
                                  @"error": err}];
                }
                [queue finishTransaction:t];
                break;
            }
            case SKPaymentTransactionStateDeferred:
                // 家长审批等：不结束交易，也不回执，等系统后续回调
                break;
            default:
                break;
        }
    }
}

- (void)paymentQueueRestoreCompletedTransactionsFinished:(SKPaymentQueue *)queue {
    self.restoring = NO;
    WSWriteJSON([WSStoreKitBridge path:@"restore.json"], self.restored ?: @[]);
    [self reply:@{@"op": @"restore", @"status": @"done", @"count": @(self.restored.count)}];
}

- (void)paymentQueue:(SKPaymentQueue *)queue
 restoreCompletedTransactionsFailedWithError:(NSError *)error {
    self.restoring = NO;
    [self reply:@{@"op": @"restore",
                  @"status": @"failed",
                  @"error": error.localizedDescription ?: @"restore failed"}];
}

// 取走当前等待中的请求序号（只有一笔在飞，取最老的）
- (NSNumber *)takeSeq {
    NSNumber *found = @0;
    for (NSString *key in self.pending.allKeys) {
        if ([key hasPrefix:@"restore-"]) continue;
        found = self.pending[key];
        [self.pending removeObjectForKey:key];
        break;
    }
    return found;
}

@end