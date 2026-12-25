import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../l10n/app_localizations.dart';

/// 韩剧板块的探索页首页（Phase 1：结构和地区入口，作品和地点数据在后续阶段接入）。
class KDramaHome extends StatelessWidget {
  const KDramaHome({required this.onOpenMap, super.key});

  /// 点地区或"在地图查看"时，切到地图页。
  final VoidCallback onOpenMap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final regions = [
      l10n.regionSeoul,
      l10n.regionBusan,
      l10n.regionIncheon,
      l10n.regionGangwon,
      l10n.regionGyeonggi,
      l10n.regionJeju,
    ];
    return Padding(
      key: const ValueKey('kdrama-home'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.kdramaHeroTitle,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.kdramaHeroSubtitle,
            style: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
          ),
          const SizedBox(height: 12),
          Text(
            l10n.kdramaComingSoon,
            style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
          ),
          const SizedBox(height: 20),
          Text(
            l10n.kdramaRegionsTitle,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final name in regions)
                ActionChip(label: Text(name), onPressed: onOpenMap),
            ],
          ),
        ],
      ),
    );
  }
}
