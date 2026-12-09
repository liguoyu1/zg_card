import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// 轻量 i18n 服务 — 字符串 Map 方案
/// 加载 assets/l10n/{locale}.json 并通过 t() 方法提供键值查找
class LocaleService {
  LocaleService._();
  static final LocaleService I = LocaleService._();

  String _localeCode = 'en';
  Map<String, dynamic>? _data;
  Map<String, dynamic>? _enData;

  /// 语言变更通知（重建整个 Widget 树）
  final ValueNotifier<int> localeVersion = ValueNotifier(0);

  /// 本次运行中缺失过的 key（去重）。用于把「翻译缺口」暴露成埋点，
  /// 而不是让玩家在界面上看到 key 名还查不出原因。
  final Set<String> _missingKeys = <String>{};
  Set<String> get missingKeys => Set.unmodifiable(_missingKeys);

  /// 当前使用的 locale code
  String get localeCode => _localeCode;

  /// 是否已初始化
  bool get isInitialized => _data != null;

  /// 初始化：加载指定语言的 JSON；缺失 key 一律回退英文（en）
  Future<void> init({String localeCode = 'en'}) async {
    _localeCode = localeCode;
    try {
      _enData ??= json.decode(
              await rootBundle.loadString('assets/l10n/en.json'))
          as Map<String, dynamic>;
    } catch (_) {}
    try {
      final jsonStr =
          await rootBundle.loadString('assets/l10n/$localeCode.json');
      _data = json.decode(jsonStr) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('LocaleService: 加载 $localeCode.json 失败 ($e)，回退 en');
      _data = _enData ?? {};
    }
    // 数据加载完成后通知 UI 刷新
    localeVersion.value++;
  }

  /// 通过 key 获取字符串，支持 {param} 插值
  /// 优先查找 exact key，再按父级 key 降级查找
  /// e.g. t('adventure.title') → _data['adventure']['title']
  ///
  /// **绝不把 key 本身显示给玩家**：缺文案时退到 [fallback]，再退到
  /// 把 key 末段人话化（`matchmaking.searching` → `Searching`）。
  /// 早先这里返回 `'⚠$key'`，玩家会看到 `matchmaking.searching` 这种
  /// 长得像变量名的字符串，比显示英文更伤观感。
  String t(String key, {Map<String, String>? args, String? fallback}) {
    if (_data == null) {
      _missingKeys.add(key);
      return _placeholderFor(key, fallback);
    }

    // 尝试点号路径
    final parts = key.split('.');
    dynamic current = _data!;
    for (final p in parts) {
      if (current is Map<String, dynamic>) {
        current = current[p];
      } else {
        current = null;
        break;
      }
    }

    String? result;
    if (current is String) {
      result = current;
    } else if (current == null) {
      // 扁平 key 优先；缺失回退英文（en）
      result = (_data![key] as String?) ?? (_enData?[key] as String?);
    } else {
      result = _enData?[key] as String?;
    }
    if (result == null || result.isEmpty) {
      _missingKeys.add(key);
      return _placeholderFor(key, fallback);
    }

    // 插值替换（text 为非空局部量，避免可空类型在循环里失去类型提升）
    var text = result;
    if (args != null && args.isNotEmpty) {
      for (final e in args.entries) {
        final ph = '{${e.key}}';
        final v = e.value;
        final sb = StringBuffer();
        int i = 0;
        while (i < text.length) {
          if (i + ph.length <= text.length &&
              text.substring(i, i + ph.length) == ph) {
            sb.write(v);
            i += ph.length;
          } else {
            sb.write(text[i]);
            i++;
          }
        }
        text = sb.toString();
      }
    }

    return text;
  }

  /// 缺失文案的兜底：优先用调用方给的 [fallback]，否则把 key 末段人话化。
  /// 目的只有一个——玩家永远不该在界面上看到 `matchmaking.searching` 这种东西。
  static String _placeholderFor(String key, String? fallback) {
    if (fallback != null && fallback.isNotEmpty) return fallback;
    final last = key.split('.').last;
    final words = last.split('_').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '';
    return words
        .map((w) => w[0].toUpperCase() + (w.length > 1 ? w.substring(1) : ''))
        .join(' ');
  }
}
