import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../data/web_image_proxy.dart';
import '../l10n/app_localizations.dart';
import 'drama.dart';
import '../plan/pilgrimage_plan_controller.dart';
import 'kr_scene_camera.dart';
import 'kr_spots.dart';
import 'kr_still_image.dart';
import 'kr_stills.dart';
import 'tmdb_client.dart';

/// 韩剧作品详情：海报、三种语言名称、年份、简介、演员、取景地数量。
class KDramaDetailScreen extends StatefulWidget {
  const KDramaDetailScreen({
    required this.drama,
    this.client,
    this.featuredScene,
    this.spots,
    this.onViewOnMap,
    this.planController,
    super.key,
  });

  /// 搜索结果里带来的基本信息，进页面后再补全详情。
  final Drama drama;
  final TmdbClient? client;

  /// Keep the tapped carousel scene first while the rest of the work loads.
  final KrSpot? featuredScene;

  /// 取景地来源；测试时换成假的。
  final KrSpotRepository? spots;

  /// 点“在地图查看”：调用方负责切到地图页。没有就不显示按钮。
  final VoidCallback? onViewOnMap;
  final PilgrimagePlanController? planController;

  @override
  State<KDramaDetailScreen> createState() => _KDramaDetailScreenState();
}

class _KDramaDetailScreenState extends State<KDramaDetailScreen> {
  late Drama _drama = widget.drama;
  bool _loaded = false;
  late List<KrSpot> _spots = [?widget.featuredScene];
  bool _spotsLoaded = false;

  List<KrStill> _gallery = const [];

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
      final index = await KrStillIndex.load();
      if (!mounted) return;
      setState(
        () => _gallery = index.gallery(krSceneDramaId(widget.drama.tmdbId)),
      );
      final rows = await repository.spotsForDrama(widget.drama.tmdbId);
      if (!mounted || rows.isEmpty) return;
      // Keep episode order within each group and the tapped scene first.
      final spots = [
        ...rows.where((s) => s.still != null),
        ...rows.where((s) => s.still == null && s.guide != null),
        ...rows.where((s) => s.still == null && s.guide == null),
      ];
      final featured = widget.featuredScene;
      if (featured == null) {
        setState(() => _spots = spots);
      } else {
        bool matches(KrSpot s) =>
            s.slug == featured.slug &&
            s.dramaTmdbId == featured.dramaTmdbId &&
            s.episodeNumber == featured.episodeNumber;
        setState(
          () => _spots = [
            spots.firstWhere(matches, orElse: () => featured),
            ...spots.where((s) => !matches(s)),
          ],
        );
      }
    } catch (_) {
      // 读不到就当作还没有取景地。
    } finally {
      if (mounted) setState(() => _spotsLoaded = true);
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
    final gallery = <String, KrStill>{
      for (final path in drama.stills) path: KrStill(path),
      for (final still in _gallery) still.path: still,
    }.values.toList();
    final sources = _spots.map((s) => s.still?.source).nonNulls.toSet();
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
                    webImageProxy(poster),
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
                      l10n.kdramaSpotsCount(
                        _spots.map((s) => s.locationId).toSet().length,
                      ),
                      key: const ValueKey('kdrama-spots-count'),
                      style: body,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (gallery.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(l10n.kdramaStillsTitle, style: heading),
            const SizedBox(height: 8),
            SizedBox(
              height: 110,
              child: ListView.separated(
                key: const ValueKey('kdrama-stills'),
                scrollDirection: Axis.horizontal,
                itemCount: gallery.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  return KrStillImage(
                    key: ValueKey('kdrama-still-$index'),
                    still: gallery[index],
                    width: 196,
                    height: 110,
                    showLabel:
                        gallery[index].source != "TMDB" ||
                        gallery[index].episode != null,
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
          else ...[
            if (widget.planController != null && _spots.isNotEmpty)
              Text(l10n.krShotPlanNote, style: const TextStyle(fontSize: 12)),
            if (sources.isNotEmpty) KrStillNote(sources: sources),
            for (final spot in _spots)
              Padding(
                key: ValueKey('kdrama-spot-${spot.slug}-${spot.episodeNumber}'),
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (spot.still ?? spot.placePhoto case final image?) ...[
                      KrFramePreview(frame: image),
                      const SizedBox(height: 10),
                    ],
                    Text(spot.name, style: heading),
                    Text(
                      [
                        if (spot.episodeNumber != null)
                          l10n.kdramaEpisodeShort(spot.episodeNumber!),
                        if (spot.nameKo.isNotEmpty && spot.nameKo != spot.name)
                          spot.nameKo,
                        if (spot.area.isNotEmpty) spot.area,
                      ].join(' · '),
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    if (spot.still case final still?) ...[
                      const SizedBox(height: 4),
                      Text(
                        still.hint(
                          Localizations.localeOf(context).languageCode,
                        ),
                        style: const TextStyle(fontSize: 13, height: 1.5),
                      ),
                      const SizedBox(height: 6),
                    ],
                    if (spot.guide case final guide?) KrGuideLink(guide),
                    if (widget.planController != null)
                      KrSceneCamera(
                        scene: spot,
                        controller: widget.planController!,
                        prominent: spot.still != null,
                      ),
                  ],
                ),
              ),
          ],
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
