import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../domain/models/card.dart' as domain;
import '../../l10n/locale_service.dart';
import 'hand_card.dart';

/// 「发现」三选一弹窗：从 3 张候选里选一张加入手牌
class DiscoverDialog extends StatelessWidget {
  const DiscoverDialog({super.key, required this.options});
  final List<domain.Card> options;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF3B2618), Color(0xFF1B120C)],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppTheme.goldAccent.withAlpha(160), width: 1.4),
          boxShadow: const [
            BoxShadow(color: Color(0xCC000000), blurRadius: 28, offset: Offset(0, 12)),
          ],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.auto_awesome, color: AppTheme.goldBright, size: 20),
            const SizedBox(width: 8),
            Text(
              LocaleService.I.t('game.discover_title', fallback: '发现'),
              style: const TextStyle(
                  color: AppTheme.goldBright, fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: 2),
            ),
          ]),
          const SizedBox(height: 6),
          Text(
            LocaleService.I.t('game.discover_hint', fallback: '选择一张加入手牌'),
            style: TextStyle(color: AppTheme.textMuted.withAlpha(220), fontSize: 12.5),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final c in options)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).pop(c.id),
                      child: SizedBox(
                        width: 96,
                        height: 148,
                        child: HandCard(
                          card: c,
                          cardState: HandCardState.playable,
                          canAfford: true,
                          onTap: () => Navigator.of(context).pop(c.id),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ]),
      ),
    ));
  }
}
