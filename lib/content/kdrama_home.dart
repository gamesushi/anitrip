import 'dart:async';

import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../data/web_image_proxy.dart';
import '../widgets/reference_image_provider.dart';
import '../explore/explore_work_item.dart';
import '../explore/widgets/explore_header.dart';
import '../explore/widgets/explore_search_bar.dart';
import '../explore/widgets/featured_carousel.dart';
import '../explore/widgets/horizontal_work_list.dart';
import '../explore/widgets/work_section_header.dart';
import '../favorites/favorites_store.dart';
import '../kdrama/drama.dart';
import '../kdrama/kdrama_detail_screen.dart';
import '../kdrama/kr_explore_catalog.dart';
import '../kdrama/kr_map_layer.dart';
import '../kdrama/kr_plan_points.dart';
import '../kdrama/kr_spots.dart';
import '../kdrama/kr_spots_controller.dart';
import '../kdrama/tmdb_client.dart';
import '../l10n/app_localizations.dart';
import '../plan/pilgrimage_models.dart';
import '../plan/pilgrimage_plan_controller.dart';
import '../settings/legal_document_screen.dart';
import '../settings/legal_documents.dart';
import '../widgets/image_load_limiter.dart';

/// 韩剧板块的探索页首页：搜索、搜索结果、地区入口。
class KDramaHome extends StatefulWidget {
  const KDramaHome({
    required this.onOpenMap,
    this.client,
    this.planController,
    this.plans = const [],
    this.searchRequest,
    this.onRefresh,
    super.key,
  });
  final PilgrimagePlanController? planController;
  final List<PilgrimagePlan> plans;
  final ValueNotifier<bool>? searchRequest;
  final Future<void> Function()? onRefresh;

  /// 点地区时，切到地图页。
  final VoidCallback onOpenMap;

  /// 测试时换成假的客户端。
  final TmdbClient? client;

  @override
  State<KDramaHome> createState() => _KDramaHomeState();
}

enum _SearchState { idle, loading, done, failed }

class _KDramaHomeState extends State<KDramaHome> {
  late final TmdbClient _client = widget.client ?? TmdbClient();
  final _controller = TextEditingController();
  final _limiter = ImageLoadLimiter(5);
  final _catalog = KrExploreCatalog.load();
  bool _searching = false;
  Timer? _debounce;
  int _requestId = 0;
  _SearchState _state = _SearchState.idle;
  List<Drama> _results = const [];

  @override
  void initState() {
    super.initState();
    widget.searchRequest?.addListener(_requested);
  }

  @override
  void didUpdateWidget(KDramaHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchRequest != oldWidget.searchRequest) {
      oldWidget.searchRequest?.removeListener(_requested);
      widget.searchRequest?.addListener(_requested);
    }
  }

  @override
  void dispose() {
    widget.searchRequest?.removeListener(_requested);
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    _requestId++;
    if (text.trim().isEmpty) {
      setState(() {
        _state = _SearchState.idle;
        _results = const [];
      });
      return;
    }
    setState(() => _state = _SearchState.loading);
    _debounce = Timer(
      const Duration(milliseconds: 350),
      () => _search(text.trim()),
    );
  }

  Future<void> _search(String text) async {
    final id = _requestId;
    final locale = Localizations.localeOf(context);
    var results = <Drama>[];
    var failed = false;
    if (_client.isConfigured) {
      try {
        results = await _client.search(text, language: tmdbLanguageFor(locale));
      } catch (_) {
        failed = true;
      }
    }
    if (!mounted || id != _requestId) return;
    if (results.isEmpty) {
      try {
        final catalog = await _catalog;
        results = catalog.works.values
            .where(
              (item) => item.searchableText.toLowerCase().contains(
                text.toLowerCase(),
              ),
            )
            .take(30)
            .map((item) => catalog.drama(item, locale.languageCode))
            .toList();
      } catch (_) {
        failed = true;
      }
    }
    if (!mounted || id != _requestId) return;
    setState(() {
      _results = results;
      _state = failed ? _SearchState.failed : _SearchState.done;
    });
  }

  void _openDrama(Drama drama, {KrSpot? featuredScene}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (detailContext) => KDramaDetailScreen(
          drama: drama,
          featuredScene: featuredScene,
          client: _client,
          planController: widget.planController,
          onViewOnMap: () {
            krSpotsController
              ..filterFrames(false)
              ..filterRegion(null)
              ..filterDrama(drama.tmdbId);
            Navigator.of(detailContext).pop();
            widget.onOpenMap();
          },
        ),
      ),
    );
  }

  void _openSearch() => setState(() => _searching = true);

  void _requested() {
    if (widget.searchRequest?.value == true) {
      widget.searchRequest!.value = false;
      _openSearch();
    }
  }

  void _closeSearch() {
    _controller.clear();
    _onChanged('');
    setState(() => _searching = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (_searching) {
      return Column(
        children: [
          ExploreSearchBar(
            key: const ValueKey('kdrama-search-field'),
            hintText: l10n.kdramaSearchHint,
            onTap: _openSearch,
            isActive: true,
            queryController: _controller,
            onQueryChanged: _onChanged,
            onClear: () => _onChanged(''),
            onClose: _closeSearch,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [_buildResults(l10n)],
            ),
          ),
        ],
      );
    }
    return RefreshIndicator(
      color: AppColors.accent,
      onRefresh: () async {
        await widget.onRefresh?.call();
        if (krSpotsController.loaded) await krSpotsController.load(force: true);
      },
      child: ListView(
        key: const ValueKey('kdrama-home'),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          ExploreHeader(
            hint: l10n.kdramaSearchHint,
            tagline: l10n.kdramaHeroSubtitle,
            onSearch: _openSearch,
          ),
          FutureBuilder<KrExploreCatalog>(
            future: _catalog,
            builder: (context, snapshot) {
              final catalog = snapshot.data;
              if (catalog == null) {
                return SizedBox(
                  height: FeaturedCarousel.height + 32,
                  child: Center(
                    child: snapshot.hasError
                        ? Text(l10n.exploreLoadError)
                        : const CircularProgressIndicator(),
                  ),
                );
              }
              return ListenableBuilder(
                listenable: Listenable.merge([
                  FavoritesStore.instance,
                  widget.planController,
                ]),
                builder: (context, _) => _shelves(catalog, l10n),
              );
            },
          ),
          _footer(l10n),
          const SizedBox(height: 88),
        ],
      ),
    );
  }

  Widget _shelves(KrExploreCatalog catalog, AppLocalizations l10n) {
    final language = Localizations.localeOf(context).languageCode;
    final active = widget.planController?.plan;
    final mine = <String>{
      for (final plan in [
        ?active,
        ...widget.plans.where((p) => p.id != active?.id),
      ])
        if (plan.isKDrama)
          for (final p in plan.points) p.work.id,
    };
    final favorites = [
      for (final f in FavoritesStore.instance.works)
        if (f.key.startsWith('work:kr-tmdb-')) f.key.substring(5),
    ];
    void open(ExploreWorkItem item) =>
        _openDrama(catalog.drama(item, language));
    List<Widget> shelf(String title, Iterable<ExploreWorkItem> items) {
      if (items.isEmpty) return const [];
      return [
        WorkSectionHeader(title: title),
        HorizontalWorkList(
          items: items.toList(),
          onWorkTap: open,
          imageLoadLimiter: _limiter,
          pointLabelBuilder: (w) => l10n.explorePointCount(w.pointCount!),
        ),
      ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        if (catalog.featured.isNotEmpty)
          FeaturedCarousel(
            items: catalog.featured.map(catalog.feature).toList(),
            imageLoadLimiter: _limiter,
            onWorkTap: (item) {
              final drama = catalog.drama(item, language);
              _openDrama(
                drama,
                featuredScene: catalog.featured.firstWhere(
                  (spot) =>
                      spot.dramaTmdbId == drama.tmdbId &&
                      spot.still!.original == item.imageUrl,
                ),
              );
            },
          ),
        ...shelf(
          l10n.exploreMyWorks,
          mine.map((id) => catalog.works[id]).nonNulls,
        ),
        ...shelf(
          l10n.exploreFavorites,
          favorites.map((id) => catalog.works[id]).nonNulls,
        ),
        ...shelf(l10n.exploreHotWorks, catalog.popular),
        if (widget.planController case final controller?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: _SceneStrip(
              scenes: catalog.reviewed,
              controller: controller,
              onOpenMap: widget.onOpenMap,
            ),
          ),
      ],
    );
  }

  Widget _footer(AppLocalizations l10n) {
    final regions = {
      '서울특별시': l10n.regionSeoul,
      '부산광역시': l10n.regionBusan,
      '인천광역시': l10n.regionIncheon,
      '강원특별자치도': l10n.regionGangwon,
      '경기도': l10n.regionGyeonggi,
      '제주특별자치도': l10n.regionJeju,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        WorkSectionHeader(title: l10n.kdramaRegionsTitle),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final region in regions.entries)
                ActionChip(
                  label: Text(region.value),
                  onPressed: () {
                    krSpotsController
                      ..filterFrames(false)
                      ..filterDrama(null)
                      ..filterRegion(region.key);
                    widget.onOpenMap();
                  },
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: Text(
            l10n.kdramaTmdbCredit,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 11,
            ),
          ),
        ),
        TextButton(
          key: const ValueKey('kdrama-data-sources'),
          onPressed: () =>
              LegalDocumentScreen.open(context, LegalDocument.dataSources),
          child: Text(
            LegalDocumentContent.title(
              LegalDocument.dataSources,
              Localizations.localeOf(context),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildResults(AppLocalizations l10n) {
    if (_state == _SearchState.idle) return const SizedBox.shrink();
    if (_state == _SearchState.loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_results.isEmpty) {
      return _Notice(
        !_client.isConfigured
            ? l10n.kdramaTokenMissing
            : _state == _SearchState.failed
            ? l10n.kdramaSearchFailed
            : l10n.kdramaNoResults,
      );
    }
    return Column(
      children: [
        for (final drama in _results)
          _DramaTile(drama: drama, onTap: () => _openDrama(drama)),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      text,
      style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
    ),
  );
}

class _DramaTile extends StatelessWidget {
  const _DramaTile({required this.drama, required this.onTap});
  final Drama drama;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final poster = tmdbImageUrl(drama.posterPath, size: 'w185');
    final subtitle = [
      if (drama.originalName.isNotEmpty && drama.originalName != drama.name)
        drama.originalName,
      if (drama.year != null) '${drama.year}',
    ].join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
      leading: SizedBox(
        width: 46,
        height: 68,
        child: poster == null
            ? const ColoredBox(
                color: AppColors.surface,
                child: Icon(Icons.movie_outlined),
              )
            : Image.network(
                webImageProxy(poster),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
              ),
      ),
      title: Text(drama.name),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
    );
  }
}

class _SceneStrip extends StatelessWidget {
  const _SceneStrip({
    required this.controller,
    required this.onOpenMap,
    required this.scenes,
  });
  final List<KrSpot> scenes;

  final PilgrimagePlanController controller;
  final VoidCallback onOpenMap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (scenes.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.krMatchShot,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () {
                krSpotsController
                  ..filterRegion(null)
                  ..filterDrama(null)
                  ..filterFrames(true);
                onOpenMap();
              },
              icon: const Icon(Icons.map_outlined, size: 18),
              label: Text(l10n.krViewOnMap),
            ),
          ],
        ),
        SizedBox(
          height: 144,
          child: ListView.separated(
            key: const ValueKey('kr-frames'),
            scrollDirection: Axis.horizontal,
            itemCount: scenes.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final scene = scenes[index];
              final ep = scene.episodeNumber;
              return Semantics(
                button: true,
                child: GestureDetector(
                  onTap: () => showKrPlaceSheet(
                    context,
                    KrPlace([scene]),
                    planController: controller,
                    onAddToPlan: (place) async {
                      try {
                        return await saveKrScene(
                              controller,
                              krPlaceToPoint(place),
                            ) !=
                            null;
                      } catch (_) {
                        return false;
                      }
                    },
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 256,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image(
                            image: referenceImageProvider(
                              webImageProxy(scene.still!.thumbnail),
                            ),
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const ColoredBox(color: AppColors.surfaceMuted),
                          ),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.transparent, Color(0xDC000000)],
                                stops: [0.38, 1],
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: 10,
                            left: 12,
                            right: 12,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  scene.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  [
                                    scene.dramaTitle,
                                    if (ep != null) l10n.kdramaEpisodeShort(ep),
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
