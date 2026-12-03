import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 打击特效类型：决定配色与形态
enum ImpactKind { damage, heal, spell, hero }

/// 命中瞬间特效：白闪 + 扩散环 + 火星溅射 + 斩击线。
/// 纯 CustomPainter 绘制，单次 380ms，播放完由父级移除。
class ImpactFx extends StatefulWidget {
  const ImpactFx({
    super.key,
    required this.kind,
    this.size = 72,
    this.slashAngle = -0.6,
  });

  final ImpactKind kind;
  final double size;

  /// 斩击线角度（弧度），默认斜向右上
  final double slashAngle;

  @override
  State<ImpactFx> createState() => _ImpactFxState();
}

class _ImpactFxState extends State<ImpactFx>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Color get _color => switch (widget.kind) {
        ImpactKind.damage => const Color(0xFFFF5A3C),
        ImpactKind.heal => const Color(0xFF6BE39B),
        ImpactKind.spell => const Color(0xFFD4A017),
        ImpactKind.hero => const Color(0xFFFFD34D),
      };

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) => CustomPaint(
            painter: _ImpactPainter(
              t: Curves.easeOutCubic.transform(_c.value),
              color: _color,
              slashAngle: widget.slashAngle,
            ),
          ),
        ),
      ),
    );
  }
}

class _ImpactPainter extends CustomPainter {
  _ImpactPainter({
    required this.t,
    required this.color,
    required this.slashAngle,
  });

  final double t;
  final Color color;
  final double slashAngle;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final maxR = size.width * 0.5;
    final fade = (1 - t).clamp(0.0, 1.0);

    // 1. 中心白闪（前 35% 时间内快速衰减）
    final flash = (1 - t / 0.35).clamp(0.0, 1.0);
    if (flash > 0) {
      canvas.drawCircle(
        c,
        size.width * 0.26 * (0.6 + 0.4 * flash),
        Paint()
          ..color = Colors.white.withAlpha((235 * flash).round())
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.width * 0.1),
      );
    }

    // 2. 扩散环
    canvas.drawCircle(
      c,
      maxR * (0.25 + 0.75 * t),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6 * fade
        ..color = color.withAlpha((200 * fade).round()),
    );

    // 3. 斩击线：沿 slashAngle 方向的一道快速划过
    if (t < 0.55) {
      final streak = t / 0.55;
      final len = maxR * (0.9 + 0.6 * streak);
      final half = Offset(math.cos(slashAngle), math.sin(slashAngle)) * len;
      canvas.drawLine(
        c - half,
        c + half,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 8 * (1 - streak) + 1.5
          ..shader = LinearGradient(colors: [
            color.withAlpha(0),
            Colors.white.withAlpha((235 * (1 - streak)).round()),
            color.withAlpha(0),
          ]).createShader(Rect.fromCenter(center: c, width: len * 2, height: 8)),
      );
    }

    // 4. 火星溅射：8 条沿圆外扩的短线
    final sparkPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.5 * fade
      ..color = color.withAlpha((180 * fade).round());
    for (var i = 0; i < 8; i++) {
      final a = slashAngle + i * math.pi / 4;
      final d = Offset(math.cos(a), math.sin(a));
      final start = c + d * (maxR * (0.5 + 0.55 * t));
      final end = start + d * (maxR * 0.22 * (1 - t));
      canvas.drawLine(start, end, sparkPaint);
    }
  }

  @override
  bool shouldRepaint(_ImpactPainter old) =>
      old.t != t || old.color != color || old.slashAngle != slashAngle;
}
