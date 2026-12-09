import 'dart:convert';

import 'package:web/web.dart' as web;

const String _key = '__zg_pending_ev';

/// 取走 index.html 预置的事件并清空（避免重复上报）。
Future<List<Map<String, Object?>>> takePendingEvents() async {
  try {
    final raw = web.window.localStorage.getItem(_key);
    if (raw == null || raw.isEmpty) return const [];
    web.window.localStorage.removeItem(_key);
    final list = jsonDecode(raw);
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((m) => Map<String, Object?>.from(m))
        .toList();
  } catch (_) {
    return const [];
  }
}

void markBooted() {
  try {
    (web.window as dynamic).__zgAppBooted = true;
  } catch (_) {
    // index.html 未定义该字段时静默
  }
}
