import 'package:flutter/material.dart';

import '../../app_theme.dart';
import '../../content/content_mode_switcher.dart';
import '../../l10n/app_localizations.dart';
import 'explore_search_bar.dart';

/// Keep the search affordance and the mode switch stationary across catalogs.
class ExploreHeader extends StatelessWidget {
  const ExploreHeader({
    required this.hint,
    required this.tagline,
    required this.onSearch,
    super.key,
  });

  final String hint;
  final String tagline;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ExploreSearchBar(hintText: hint, onTap: onSearch),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ContentModeSwitcher(),
            const SizedBox(height: 8),
            Text(
              AppLocalizations.of(context)!.tabExplore,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: 0,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              tagline,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
                letterSpacing: 0,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
