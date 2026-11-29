// 原生平台（Android / iOS）空实现占位（已由 ad_service_admob.dart 替代）。
//
// 保留此文件仅为兼容旧引用；正常编译时由 ad_service_factory.dart
// 条件导入 ad_service_admob.dart，不会使用本文件。
library;

import 'ad_service.dart';

/// 平台工厂函数：空实现（仅兼容旧引用）。
AdService createPlatformAdService() => NoOpAdService();
