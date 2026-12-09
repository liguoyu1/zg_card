import 'package:shared_preferences/shared_preferences.dart';

/// 中途退出的冷却惩罚。
///
/// 为什么要有：PK 对局中途一走了之，对手会一直卡在牌桌上等一个永远不来的人。
/// 冷启动期本来真人就少，一个人退出就能把另一个人的整局体验毁掉。
///
/// 规则（只在 PK/联机对局生效，单人打 AI 退出不罚——那是自己的时间）：
/// - 第 n 次连续中途退出 → 下次进入 PK 需等 `5s × n`，上限 60s；
/// - 打完一局（无论胜负）或距上次退出超过 24 小时 → 计数归零；
/// - 计数存本地。这不是反作弊，只是让「随手退」有点成本；
///   真要绕开清缓存即可，为它加服务端校验不值得。
class AbandonPenalty {
  AbandonPenalty._();

  static const String _kCount = 'pk_abandon_count';
  static const String _kLastAt = 'pk_abandon_last_at';

  /// 每次加罚的基准秒数
  static const int stepSeconds = 5;

  /// 单次冷却上限，避免长期玩家被罚到不想再玩
  static const int maxSeconds = 60;

  /// 超过这个间隔视为「已经翻篇」，计数清零
  static const Duration decay = Duration(hours: 24);

  /// 记录一次中途退出，返回本次产生的冷却时长。
  static Future<Duration> recordAbandon() async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final lastAt = prefs.getInt(_kLastAt);
    var count = prefs.getInt(_kCount) ?? 0;

    // 距上次退出太久 → 当作重新开始
    if (lastAt != null && now.difference(DateTime.fromMillisecondsSinceEpoch(lastAt)) > decay) {
      count = 0;
    }
    count += 1;
    await prefs.setInt(_kCount, count);
    await prefs.setInt(_kLastAt, now.millisecondsSinceEpoch);
    return Duration(seconds: _secondsFor(count));
  }

  /// 打完一局就一笔勾销。
  static Future<void> clearOnFinish() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kCount);
    await prefs.remove(_kLastAt);
  }

  /// 当前是否还在冷却，以及剩余时长。
  static Future<Duration> remainingCooldown() async {
    final prefs = await SharedPreferences.getInstance();
    final count = prefs.getInt(_kCount) ?? 0;
    final lastAt = prefs.getInt(_kLastAt);
    if (count <= 0 || lastAt == null) return Duration.zero;

    final last = DateTime.fromMillisecondsSinceEpoch(lastAt);
    if (DateTime.now().difference(last) > decay) return Duration.zero;

    final until = last.add(Duration(seconds: _secondsFor(count)));
    final left = until.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  /// 当前连续退出次数（给界面显示「再退就要多等 X 秒」）
  static Future<int> consecutiveAbandons() async {
    final prefs = await SharedPreferences.getInstance();
    final lastAt = prefs.getInt(_kLastAt);
    if (lastAt != null &&
        DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(lastAt)) > decay) {
      return 0;
    }
    return prefs.getInt(_kCount) ?? 0;
  }

  /// 如果现在退出，下次要等多少秒（用于退出确认弹窗里如实告知代价）。
  static Future<int> secondsIfAbandonNow() async {
    final count = await consecutiveAbandons();
    return _secondsFor(count + 1);
  }

  static int _secondsFor(int count) {
    final s = count * stepSeconds;
    return s > maxSeconds ? maxSeconds : s;
  }
}
