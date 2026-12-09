// Web 端埋点传输：用 sendBeacon，页面关闭也不会丢。
//
// 为什么不复用 analytics_sink_stub 里的空实现：原生端不接自建统计
// （商店侧用 Play Console / App Store Connect，口径不混）。
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// 发送一批事件。
///
/// 优先 `navigator.sendBeacon`（不阻塞、页面卸载也能发）；
/// 不可用（旧浏览器/被策略禁用）时退回 `fetch(keepalive)`。
Future<void> sendBatch({
  required String endpoint,
  required String? clientId,
  required String? accountId,
  required String? locale,
  required String platform,
  required List<Map<String, Object?>> events,
}) async {
  if (events.isEmpty) return;
  final body = jsonEncode({
    'clientId': clientId,
    'accountId': accountId,
    'locale': locale,
    'platform': platform,
    'events': events,
  });

  try {
    final nav = globalContext.getProperty<JSObject?>('navigator'.toJS);
    final beacon = nav?.getProperty<JSFunction?>('sendBeacon'.toJS);
    if (beacon != null) {
      // sendBeacon 的第二个参数必须是 Blob（带 JSON type），
      // 否则服务端拿到的 Content-Type 是 text/plain，JSON 解析会失败。
      final blobCtor = globalContext.getProperty<JSFunction?>('Blob'.toJS);
      if (blobCtor != null) {
        final blob = blobCtor.callAsConstructor<JSObject>(
          (<JSAny>[body.toJS]).toJS,
          {'type': 'application/json'}.jsify(),
        );
        beacon.callAsFunction(nav, endpoint.toJS, blob);
        return;
      }
    }
  } catch (_) {
    // 落到 fetch 兜底
  }

  try {
    final fetchFn = globalContext.getProperty<JSFunction?>('fetch'.toJS);
    if (fetchFn == null) return;
    final init = {
      'method': 'POST',
      'headers': {'Content-Type': 'application/json'},
      'body': body,
      'keepalive': true,
    }.jsify();
    fetchFn.callAsFunction(globalContext, endpoint.toJS, init);
  } catch (_) {
    // 静默丢弃
  }
}

/// 页面被隐藏/卸载时把队列发出去。
///
/// 用 `visibilitychange` + `pagehide`：前者在移动端切后台时一定触发，
/// 后者覆盖 iOS Safari 上用户直接关闭页面的情况。
void installUnloadFlush(void Function() flush) {
  try {
    final handler = ((JSAny? _) {
      try {
        flush();
      } catch (_) {}
    }).toJS;

    final doc = globalContext.getProperty<JSObject?>('document'.toJS);
    globalContext.callMethod('addEventListener'.toJS, 'pagehide'.toJS, handler);

    // visibilitychange 只在切到 hidden 时才 flush（切回来时空队列也无害）
    final isHidden = ((JSAny? _) {
      try {
        final vis = doc?.getProperty<JSAny?>('visibilityState'.toJS);
        if (vis != null && vis.dartify() == 'hidden') flush();
      } catch (_) {}
    }).toJS;
    doc?.callMethod('addEventListener'.toJS, 'visibilitychange'.toJS, isHidden);
  } catch (_) {}
}
