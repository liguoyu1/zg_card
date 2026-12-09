import 'package:flutter/services.dart' show rootBundle;

/// 原生端：直接走 Flutter 资源系统（APK/IPA 内的资源随包更新，不存在缓存问题）。
Future<String> loadL10nText(String path) => rootBundle.loadString(path);
