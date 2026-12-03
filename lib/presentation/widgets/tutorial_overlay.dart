import 'package:flutter/material.dart';
import '../../l10n/locale_service.dart';

/// 首启欢迎卡：一屏讲完「怎么玩」，点任意处或按钮即关闭。
/// 旧版 5 步强制「下一步」在新用户看到牌桌之前就要点 5 次，流失明显，故收敛为一步。
class TutorialOverlay extends StatefulWidget {
  const TutorialOverlay({super.key, required this.onComplete});
  final VoidCallback onComplete;
  @override
  State<TutorialOverlay> createState() => _TutorialOverlayState();
}

class _TutorialOverlayState extends State<TutorialOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  )..forward();

  static const _gold = Color(0xFFD4A017);
  static const _parchment = Color(0xFFE8D5B7);
  static const _ink = Color(0xFF241611);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fade = CurvedAnimation(parent: _c, curve: Curves.easeOut);
    final rise = Tween<Offset>(begin: const Offset(0, .06), end: Offset.zero)
        .animate(CurvedAnimation(parent: _c, curve: Curves.easeOutCubic));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onComplete,
      child: ColoredBox(
        color: Colors.black.withAlpha(184),
        child: Center(
          child: FadeTransition(
            opacity: fade,
            child: SlideTransition(
              position: rise,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF3B2618), Color(0xFF241611)],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: _gold.withAlpha(90)),
                      boxShadow: const [
                        BoxShadow(color: Color(0x99000000), blurRadius: 40, offset: Offset(0, 18)),
                      ],
                    ),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('戰',
                          style: TextStyle(
                            fontSize: 40,
                            height: 1,
                            fontWeight: FontWeight.w900,
                            color: _gold.withAlpha(210),
                          )),
                      const SizedBox(height: 14),
                      Text(
                        LocaleService.I.t('tutorial.welcome'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 19,
                          height: 1.3,
                          fontWeight: FontWeight.w800,
                          color: _parchment,
                          letterSpacing: .5,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        LocaleService.I.t('tutorial.welcome_desc'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.5,
                          color: _parchment.withAlpha(180),
                        ),
                      ),
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton(
                          onPressed: widget.onComplete,
                          style: FilledButton.styleFrom(
                            backgroundColor: _gold,
                            foregroundColor: _ink,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Text(
                            LocaleService.I.t('tutorial.start'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
