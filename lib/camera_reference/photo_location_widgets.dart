import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../l10n/app_localizations.dart';
import '../settings/extra_prefs.dart';
import 'photo_location.dart';

/// The strategy to use for the next photo. When the user was never asked,
/// asks once with [PhotoLocationChoiceSheet] and remembers the answer.
/// Dismissing the sheet counts as "don't record" for this photo only.
Future<PhotoLocationStrategy> photoLocationStrategyForCapture(
  BuildContext context, {
  ExtraPrefs? prefs,
}) async {
  final store = prefs ?? ExtraPrefs.instance;
  await store.ensureLoaded();
  final current = photoLocationStrategyFromIndex(store.photoLocationStrategy);
  if (current != PhotoLocationStrategy.askOnFirstCapture) return current;
  if (!context.mounted) return PhotoLocationStrategy.disabled;
  final chosen = await showModalBottomSheet<PhotoLocationStrategy>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const PhotoLocationChoiceSheet(),
  );
  if (chosen == null) return PhotoLocationStrategy.disabled;
  await store.setPhotoLocationStrategy(chosen.index);
  return chosen;
}

String photoLocationStrategyLabel(
  AppLocalizations l10n,
  PhotoLocationStrategy strategy,
) => switch (strategy) {
  PhotoLocationStrategy.askOnFirstCapture => l10n.photoLocationAskTitle,
  PhotoLocationStrategy.disabled => l10n.photoLocationOffTitle,
  PhotoLocationStrategy.useRecentLocation => l10n.photoLocationRecentTitle,
  PhotoLocationStrategy.waitOnConfirmation => l10n.photoLocationConfirmTitle,
};

class PhotoLocationChoiceSheet extends StatelessWidget {
  const PhotoLocationChoiceSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    void choose(PhotoLocationStrategy strategy) =>
        Navigator.of(context).pop(strategy);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          key: const ValueKey('photo-location-choice-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.photoLocationChoiceTitle,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.photoLocationChoiceHint,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            _ChoiceTile(
              key: const ValueKey('photo-location-choice-confirm'),
              icon: Icons.my_location,
              title: l10n.photoLocationConfirmTitle,
              subtitle: l10n.photoLocationConfirmDesc,
              badge: l10n.photoLocationRecommended,
              onTap: () => choose(PhotoLocationStrategy.waitOnConfirmation),
            ),
            const SizedBox(height: 10),
            _ChoiceTile(
              key: const ValueKey('photo-location-choice-recent'),
              icon: Icons.history,
              title: l10n.photoLocationRecentTitle,
              subtitle: l10n.photoLocationRecentDesc,
              onTap: () => choose(PhotoLocationStrategy.useRecentLocation),
            ),
            const SizedBox(height: 10),
            _ChoiceTile(
              key: const ValueKey('photo-location-choice-disabled'),
              icon: Icons.location_off_outlined,
              title: l10n.photoLocationOffTitle,
              onTap: () => choose(PhotoLocationStrategy.disabled),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.badge,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: AppColors.textPrimary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (badge != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.08),
                              border: Border.all(
                                color: AppColors.accent.withValues(alpha: 0.42),
                              ),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              badge!,
                              style: TextStyle(
                                color: AppColors.accentDark,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One line on the confirm page: locating, ready, or why there is none.
class PhotoLocationStatusPanel extends StatelessWidget {
  const PhotoLocationStatusPanel({
    required this.label,
    required this.loading,
    this.onSkip,
    this.onRetry,
    super.key,
  });

  final String label;
  final bool loading;
  final VoidCallback? onSkip;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      key: const ValueKey('photo-location-status'),
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      constraints: const BoxConstraints(minHeight: 48),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          if (loading)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            const Icon(
              Icons.location_on_outlined,
              size: 20,
              color: AppColors.textSecondary,
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              key: const ValueKey('photo-location-label'),
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: Text(l10n.photoLocationRetry)),
          if (onSkip != null)
            OutlinedButton(
              key: const ValueKey('photo-location-skip'),
              onPressed: onSkip,
              child: Text(l10n.photoLocationSkip),
            ),
        ],
      ),
    );
  }
}
