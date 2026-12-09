import 'l10n_text_loader_stub.dart'
    if (dart.library.js_interop) 'l10n_text_loader_web.dart' as impl;

/// 读取 l10n 文案。
///
/// web 端会附加构建号绕开 nginx 的 immutable 缓存（否则老用户可能一直
/// 读到旧文案，新代码引用的新 key 会显示成 key 名）；原生端直接读包内资源。
Future<String> loadL10nText(String path) => impl.loadL10nText(path);
