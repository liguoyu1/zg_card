import Flutter
import UIKit
import AppTrackingTransparency

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var attRequested = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// ATT 授权：必须在 App 处于 active 状态时请求，否则系统不会弹窗。
  /// 仅在 notDetermined 时请求一次（用户答复后系统不再弹）。
  override func applicationDidBecomeActive(_ application: UIApplication) {
    super.applicationDidBecomeActive(application)
    guard #available(iOS 14, *) else { return }
    guard !attRequested, ATTrackingManager.trackingAuthorizationStatus == .notDetermined else { return }
    attRequested = true
    // 稍作延迟，避免与启动动画/Dart 首帧争抢，系统要求 App 已在前台
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
      ATTrackingManager.requestTrackingAuthorization { _ in }
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
