import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/services.dart' show rootBundle;

/// Web 端：为 l10n 请求附加构建号，绕开 immutable 缓存。
///
/// 背景：nginx 对 /assets/ 统一下发 `Cache-Control: public, max-age=31536000,
/// immutable`（图片、字体这类内容不变的文件受益很大）。但 l10n 的文件名是
/// 固定的 zh.json / en.json，内容却随版本增删 key——老用户浏览器会一直用旧
/// 文案，新代码引用了新 key（如 matchmaking.searching_hint）就读不到，界面上
/// 直接显示成 key 名，看着像变量名，而且换设备才复现，极难排查。
///
/// 这里在 URL 上附加 `?b=<BUILD_ID>`：
///   - 同一次构建内命中浏览器缓存，不重复下载；
///   - 换版本必然重新拉取，不会再出现「新代码 + 旧文案」。
///
/// BUILD_ID 由构建命令注入（`--dart-define=BUILD_ID=...`）。未注入时退回
/// rootBundle，行为与原生端一致。
Future<String> loadL10nText(String path) async {
  const buildId = String.fromEnvironment('BUILD_ID');
  if (buildId.isNotEmpty) {
    try {
      final fetchFn = globalContext.getProperty<JSFunction?>('fetch'.toJS);
      if (fetchFn != null) {
        // 注意路径：Flutter 资源的 key 是 `assets/l10n/zh.json`，但构建产物里
        // 真实文件在 `assets/assets/l10n/zh.json`（Flutter 会给资源树再加一层
        // `assets/` 前缀）。少这一层就是 404，界面会退化成占位文案。
        final url = 'assets/$path?b=$buildId';
        final respAny = fetchFn.callAsFunction(globalContext, url.toJS);
        final resp = await (respAny as JSPromise<JSAny?>).toDart;
        if (resp != null) {
          final textAny =
              (resp as JSObject).callMethod<JSAny?>('text'.toJS);
          final textJs = await (textAny as JSPromise<JSAny?>).toDart;
          if (textJs is JSString) {
            final text = textJs.toDart;
            // 404 时 body 是 HTML 错误页，不能当 JSON 用
            if (text.isNotEmpty && text.trimLeft().startsWith('{')) {
              return text;
            }
          }
        }
      }
    } catch (_) {
      // 网络/跨域异常：退回资源系统，至少还能加载到已打包的那份
    }
  }
  return rootBundle.loadString(path);
}
