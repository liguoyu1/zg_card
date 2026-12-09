import 'analytics_pending_stub.dart'
    if (dart.library.js_interop) 'analytics_pending_web.dart' as impl;

/// 读取 index.html 在 Dart 启动前埋下的预置事件（如 `web_load` 加载耗时）。
///
/// 这些事件发生在 Dart 跑起来之前，只能先写进 localStorage，
/// 由 Dart 启动后取走并合并进首批上报。原生端返回空表。
Future<List<Map<String, Object?>>> takePendingEvents() => impl.takePendingEvents();

/// 标记「Dart 已经跑起来」，供 index.html 的超时兜底判断（web_stuck）。
void markAppBooted() => impl.markBooted();
