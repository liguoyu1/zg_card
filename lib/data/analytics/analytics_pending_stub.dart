/// 原生端没有预置事件（白屏时长由商店侧的启动指标衡量）。
Future<List<Map<String, Object?>>> takePendingEvents() async =>
    const <Map<String, Object?>>[];

void markBooted() {}
