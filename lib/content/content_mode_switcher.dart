import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../l10n/app_localizations.dart';
import 'content_mode.dart';

String contentModeLabel(AppLocalizations l10n, ContentMode mode) =>
    switch (mode) {
      ContentMode.anime => l10n.modeAnime,
      ContentMode.kDrama => l10n.modeKDrama,
    };

/// 动漫 / 韩剧 两段切换。放在探索页和地图页顶部。
class ContentModeSwitcher extends StatelessWidget {
  const ContentModeSwitcher({this.controller, super.key});

  final ContentModeController? controller;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final modeController = controller ?? contentModeController;
    return ValueListenableBuilder<ContentMode>(
      valueListenable: modeController,
      builder: (context, current, _) {
        return SegmentedButton<ContentMode>(
          key: const ValueKey('content-mode-switcher'),
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            selectedBackgroundColor: AppColors.accent,
            selectedForegroundColor: AppColors.onAccent,
            foregroundColor: AppColors.textPrimary,
          ),
          segments: [
            for (final mode in ContentMode.values)
              ButtonSegment<ContentMode>(
                value: mode,
                label: Text(contentModeLabel(l10n, mode)),
              ),
          ],
          selected: {current},
          onSelectionChanged: (selection) =>
              modeController.select(selection.first),
        );
      },
    );
  }
}
