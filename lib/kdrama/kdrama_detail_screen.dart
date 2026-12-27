import 'dart:async';

import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../l10n/app_localizations.dart';
import '../widgets/image_viewer_screen.dart';
import 'drama.dart';
import 'kr_spots.dart';
import 'tmdb_client.dart';

/// 韩剧作品详情：海报、三种语言名称、年份、简介、演员、取景地数量。
class KDramaDetailScreen extends StatefulWidget {
  const KDramaDetailScreen({
    required this.drama,
    this.client,
    this.spots,
    this.onViewOnMap,
    super.key,
  });

  /// 搜索结果里带来的基本信息，进页面后再补全详情。
  final Drama drama;
  final TmdbClient? client;

  /// 取景地来源；测试时换成假的。
  final KrSpotRepository? spots;

  /// 点“在地图查看”：调用方负责切到地图页。没有就不显示按钮。
  final VoidCallback? onViewOnMap;

  @override
  State<KDramaDetailScreen> createState() => _KDramaDetailScreenState();
}

class _KDramaDetailScreenState extends State<KDramaDetailScreen> {
  late Drama _drama = widget.drama;
  bool _loaded = false;
  List<KrSpot> _spots = const [];
  bool _spotsLoaded = false;

  /// 集数 → 这一集的截图（TMDB）。
  Map<int, String> _episodeStills = const {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _loadDetail(tmdbLanguageFor(Localizations.localeOf(context)));
    _loadSpots();
  }

  Future<void> _loadSpots() async {
    final repository = widget.spots ?? KrSpotRepository();
    try {
      final spots = await repository.spotsForDrama(widget.drama.tmdbId);
      if (mounted) setState(() => _spots = spots);
      if (spots.any((s) => s.episodeNumber != null)) {
        unawaited(_loadEpisodeStills());
      }
    } catch (_) {
      // 读不到就当作还没有取景地。
    } finally {
      if (mounted) setState(() => _spotsLoaded = true);
    }
  }

  /// 只读第 1 季：绝大多数韩剧只有一季，取景地数据里也没有季数。
  Future<void> _loadEpisodeStills() async {
    final client = widget.client ?? TmdbClient();
    try {
      final stills = await client.episodeStills(
        widget.drama.tmdbId,
        language: tmdbLanguageFor(Localizations.localeOf(context)),
      );
      if (mounted) setState(() => _episodeStills = stills);
    } catch (_) {
      // 没有截图就不显示。
    }
  }

  Future<void> _loadDetail(String language) async {
    final client = widget.client ?? TmdbClient();
    try {
      final full = await client.detail(widget.drama.tmdbId, language: language);
      if (mounted) setState(() => _drama = full);
    } catch (_) {
      // 补全失败就继续显示搜索结果里已有的信息。
    }
  }

  String? _episodeStillFor(KrSpot spot) {
    final n = spot.episodeNumber;
    return n == null ? null : _episodeStills[n];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final drama = _drama;
    final poster = tmdbImageUrl(drama.posterPath);
    const body = TextStyle(color: AppColors.textPrimary, fontSize: 14);
    const heading = TextStyle(
      color: AppColors.textPrimary,
      fontSize: 16,
      fontWeight: FontWeight.w700,
    );
    final names = drama.displayNames;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(drama.name)),
      body: ListView(
        key: const ValueKey('kdrama-detail'),
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (poster != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    poster,
                    width: 120,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        const SizedBox(width: 120, height: 180),
                  ),
                ),
              if (poster != null) const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < names.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          names[i],
                          style: i == 0
                              ? const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                )
                              : body,
                        ),
                      ),
                    if (drama.year != null) Text('${drama.year}', style: body),
                    const SizedBox(height: 8),
                    Text(
                      l10n.kdramaSpotsCount(_spots.length),
                      key: const ValueKey('kdrama-spots-count'),
                      style: body,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (drama.stills.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(l10n.kdramaStillsTitle, style: heading),
            const SizedBox(height: 8),
            SizedBox(
              height: 110,
              child: ListView.separated(
                key: const ValueKey('kdrama-stills'),
                scrollDirection: Axis.horizontal,
                itemCount: drama.stills.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final path = drama.stills[index];
                  return _StillImage(
                    key: ValueKey('kdrama-still-$index'),
                    url: tmdbImageUrl(path, size: 'w300')!,
                    width: 196,
                    height: 110,
                    onTap: () => ImageViewerScreen.show(
                      context,
                      imageUrl: tmdbImageUrl(path, size: 'original'),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 20),
          Text(l10n.kdramaSpotsTitle, style: heading),
          const SizedBox(height: 6),
          if (widget.onViewOnMap != null && _spots.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const ValueKey('kdrama-view-on-map'),
                onPressed: widget.onViewOnMap,
                icon: const Icon(Icons.map_outlined),
                label: Text(l10n.krViewOnMap),
              ),
            ),
          if (_spotsLoaded && _spots.isEmpty)
            Text(l10n.kdramaSpotsEmpty, style: body)
          else
            for (final spot in _spots)
              ListTile(
                key: ValueKey('kdrama-spot-${spot.slug}'),
                contentPadding: EdgeInsets.zero,
                leading: _episodeStillFor(spot) == null
                    ? null
                    : _StillImage(
                        url: tmdbImageUrl(
                          _episodeStillFor(spot),
                          size: 'w185',
                        )!,
                        width: 72,
                        height: 44,
                        label: l10n.kdramaEpisodeStill(spot.episodeNumber!),
                        onTap: () => ImageViewerScreen.show(
                          context,
                          imageUrl: tmdbImageUrl(
                            _episodeStillFor(spot),
                            size: 'original',
                          ),
                        ),
                      ),
                title: Text(spot.name),
                subtitle: Text(
                  [
                    if (spot.episodeNumber != null)
                      l10n.kdramaEpisodeShort(spot.episodeNumber!),
                    if (spot.nameKo.isNotEmpty) spot.nameKo,
                    if (spot.area.isNotEmpty) spot.area,
                  ].join(' · '),
                ),
              ),
          if (_episodeStills.isNotEmpty &&
              _spots.any((s) => _episodeStillFor(s) != null))
            Text(
              l10n.kdramaStillsNote,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11,
              ),
            ),
          if (drama.overview.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(l10n.kdramaOverviewTitle, style: heading),
            const SizedBox(height: 6),
            Text(drama.overview, style: body),
          ],
          if (drama.cast.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(l10n.kdramaCastTitle, style: heading),
            const SizedBox(height: 6),
            for (final member in drama.cast)
              Text(
                member.character.isEmpty
                    ? member.name
                    : '${member.name}  ·  ${member.character}',
                style: body,
              ),
          ],
          const SizedBox(height: 24),
          Text(
            l10n.kdramaTmdbCredit,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

/// 一张 TMDB 图片：圆角、点开看大图；有 [label] 时在图上标出（例如"第 3 集画面"）。
class _StillImage extends StatelessWidget {
  const _StillImage({
    required this.url,
    required this.width,
    required this.height,
    required this.onTap,
    this.label,
    super.key,
  });

  final String url;
  final double width;
  final double height;
  final VoidCallback onTap;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.network(
                  url,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      const ColoredBox(color: AppColors.surface),
                ),
                if (label != null)
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: Container(
                      color: Colors.black54,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 1,
                      ),
                      child: Text(
                        label!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 8,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
