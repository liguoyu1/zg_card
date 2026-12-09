/// 原生端：不接自建 Web 统计。
///
/// 原生端的留存看 Play Console / App Store Connect，自有设备台账走
/// `DeviceReportService`（/api/device-report）。三者口径不混。
Future<void> sendBatch({
  required String endpoint,
  required String? clientId,
  required String? accountId,
  required String? locale,
  required String platform,
  required List<Map<String, Object?>> events,
}) async {}

void installUnloadFlush(void Function() flush) {}
