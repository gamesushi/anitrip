import 'dart:async';

import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../config/bangumi_config.dart';
import '../l10n/app_localizations.dart';
import 'favorite_import_sheet.dart';
import 'favorites_store.dart';

/// Favourite works and spots in two tabs. Swipe a row to remove it.
class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({
    this.store,
    this.onOpenWork,
    this.onOpenPoint,
    super.key,
  });

  final FavoritesStore? store;
  final ValueChanged<FavoriteWork>? onOpenWork;
  final ValueChanged<FavoritePoint>? onOpenPoint;

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  late final FavoritesStore _store = widget.store ?? FavoritesStore.instance;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    unawaited(_store.ensureLoaded());
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final works = _store.works;
    final points = _store.points;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(l10n.profileFavorites),
          actions: [
            IconButton(
              key: const ValueKey('favorites-import'),
              tooltip: l10n.favoriteImportTitle,
              icon: const Icon(Icons.download_outlined),
              onPressed: () => FavoriteImportSheet.show(context, _store),
            ),
          ],
          bottom: TabBar(
            labelColor: AppColors.accent,
            indicatorColor: AppColors.accent,
            unselectedLabelColor: AppColors.textSecondary,
            tabs: [
              Tab(text: l10n.favoritesTabWorks(works.length)),
              Tab(text: l10n.favoritesTabPoints(points.length)),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            works.isEmpty
                ? _Empty(text: l10n.favoritesEmptyWorks)
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      for (final work in works)
                        _Row(
                          key: ValueKey('fav-work-${work.key}'),
                          dismissKey: 'w-${work.key}',
                          imageUrl:
                              work.imageUrl ??
                              (work.bangumiId == null
                                  ? null
                                  : '${BangumiConfig.apiBaseUrl}/v0/subjects/'
                                        '${work.bangumiId}/image?type=common'),
                          title: work.title,
                          subtitle: work.city,
                          fallbackIcon: Icons.movie_outlined,
                          onTap: widget.onOpenWork == null
                              ? null
                              : () => widget.onOpenWork!(work),
                          onRemove: () => _store.removeWork(work.key),
                        ),
                    ],
                  ),
            points.isEmpty
                ? _Empty(text: l10n.favoritesEmptyPoints)
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      for (final point in points)
                        _Row(
                          key: ValueKey('fav-point-${point.pointId}'),
                          dismissKey: 'p-${point.pointId}',
                          imageUrl: point.imageUrl,
                          title: point.name,
                          subtitle: [
                            point.workTitle,
                            if (point.episode != null) point.episode!,
                          ].join(' · '),
                          fallbackIcon: Icons.place_outlined,
                          onTap: widget.onOpenPoint == null
                              ? null
                              : () => widget.onOpenPoint!(point),
                          onRemove: () => _store.removePoint(point.pointId),
                        ),
                    ],
                  ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.dismissKey,
    required this.title,
    required this.fallbackIcon,
    required this.onRemove,
    this.imageUrl,
    this.subtitle,
    this.onTap,
    super.key,
  });

  final String dismissKey;
  final String title;
  final String? subtitle;
  final String? imageUrl;
  final IconData fallbackIcon;
  final VoidCallback? onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final image = imageUrl;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Dismissible(
        key: ValueKey(dismissKey),
        direction: DismissDirection.endToStart,
        onDismissed: (_) => onRemove(),
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          decoration: BoxDecoration(
            color: Colors.redAccent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.delete_outline, color: Colors.white),
        ),
        child: Material(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Row(
              children: [
                SizedBox(
                  width: 72,
                  height: 72,
                  child: image == null
                      ? ColoredBox(
                          color: AppColors.surfaceMuted,
                          child: Icon(fallbackIcon, color: AppColors.accent),
                        )
                      : Image.network(
                          image,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: AppColors.surfaceMuted,
                            child: Icon(fallbackIcon, color: AppColors.accent),
                          ),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.textSecondary),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.favorite_border,
              size: 48,
              color: AppColors.accent.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
