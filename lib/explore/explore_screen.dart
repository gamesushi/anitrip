import 'dart:async';

import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../content/content_mode.dart';
import '../content/content_mode_switcher.dart';
import '../content/kdrama_home.dart';
import '../data/anitabi_client.dart';
import '../data/pilgrimage_repository.dart';
import '../l10n/app_localizations.dart';
import '../plan/pilgrimage_models.dart';
import '../plan/pilgrimage_plan_controller.dart';
import '../plan/station_name_resolver.dart';
import '../utils/search_text.dart';
import '../widgets/image_load_limiter.dart';
import '../widgets/snackbar_helper.dart';
import 'curated_collections.dart';
import 'explore_work_item.dart';
import 'poster_resolver.dart';
import 'work_importer.dart';
import 'widgets/explore_search_bar.dart';
import 'widgets/horizontal_work_list.dart';
import 'widgets/localized_title.dart';
import 'widgets/search_work_tile.dart';
import 'widgets/work_section_header.dart';
import 'widgets/featured_carousel.dart';
import '../favorites/favorites_store.dart';

/// Explore tab: search bar + "我的作品" (local) + "热门作品" (anitabi catalog by
/// point count) + curated collections. See ANIMAP_REDESIGN_PLAN.md Phase 1.
class ExploreScreen extends StatefulWidget {
  const ExploreScreen({
    required this.controller,
    required this.onOpenSearch,
    required this.onOpenWork,
    required this.onPlanCreated,
    required this.onPlanUpdated,
    this.searchRequest,
    this.anitabiClient,
    this.onOpenMap,
    super.key,
  });

  final PilgrimagePlanController controller;

  /// Invoked when the search bar is tapped (routes to the existing add/search
  /// flow in AppShell).
  final VoidCallback onOpenSearch;

  /// Optional external signal (e.g. from the map tab) requesting that the
  /// in-app search overlay open. When it flips to `true` the screen opens
  /// search and resets the signal.
  final ValueNotifier<bool>? searchRequest;

  /// Invoked after a new per-work plan is created & imported, so AppShell can
  /// reload the active plan and switch to the Plan tab.
  final Future<void> Function() onPlanCreated;

  /// Invoked when the active plan changed underneath (e.g. background area
  /// renaming) — reloads the controller without switching tabs.
  final Future<void> Function() onPlanUpdated;

  final AnitabiClient? anitabiClient;

  /// 韩剧首页的地区入口：切到地图页。
  final VoidCallback? onOpenMap;

  /// Invoked when a work card is tapped. Receives the tapped item (which may
  /// carry a [ExploreWorkItem.planId]) so the shell can switch to the owning
  /// plan before opening the map.
  final Future<void> Function(ExploreWorkItem item) onOpenWork;

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen>
    with AutomaticKeepAliveClientMixin {
  static const int _hotWorksLimit = 20;
  static const int _collectionLimit = 12;
  static const int _searchDebounceMs = 300;

  late final AnitabiClient _anitabiClient;
  final PosterResolver _posterResolver = PosterResolver();
  final StationNameResolver _stationResolver = StationNameResolver();
  // Caps simultaneous cover downloads so iOS's per-host connection pool and the
  // image CDN don't drop requests (which previously left some covers stuck on
  // the placeholder tile). Mirrors the map's thumbnail limiter.
  final ImageLoadLimiter _posterLoadLimiter = ImageLoadLimiter(6);
  WorkImporter? _workImporter;
  bool _isImporting = false;
  late Future<List<ExploreWorkItem>> _catalogFuture;

  /// True once a catalog load has failed. Lets search mode tell "目录加载失败"
  /// apart from "无匹配结果" so the user gets a retry instead of a silent
  /// empty list (the old behaviour masked the network failure behind
  /// `exploreEmpty`).
  bool _catalogLoadFailed = false;

  /// All of the user's plans, loaded once (and on pull-to-refresh). "我的作品"
  /// aggregates works across every plan instead of only the active one, because
  /// each imported work lives in its own per-work plan.
  List<PilgrimagePlan>? _allPlans;

  // --- In-app search state ---
  final TextEditingController _searchController = TextEditingController();
  bool _isSearching = false;
  String _searchQuery = '';
  List<ExploreWorkItem> _searchResults = const [];
  Timer? _searchTimer;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _anitabiClient = widget.anitabiClient ?? AnitabiClient();
    _catalogFuture = _fetchCatalog();
    widget.searchRequest?.addListener(_onSearchRequested);
    contentModeController.addListener(_onContentModeChanged);
    _loadAllPlans();
  }

  void _onContentModeChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadAllPlans() async {
    final repository = widget.controller.repository;
    if (repository == null) {
      return;
    }
    final plans = await repository.loadPlans();
    if (!mounted) {
      return;
    }
    setState(() => _allPlans = plans);
  }

  @override
  void dispose() {
    widget.searchRequest?.removeListener(_onSearchRequested);
    contentModeController.removeListener(_onContentModeChanged);
    _searchTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// Opens the in-app search overlay when [searchRequest] is signalled from
  /// outside (e.g. the map tab's search bar).
  void _onSearchRequested() {
    if (widget.searchRequest?.value == true) {
      widget.searchRequest?.value = false;
      _startSearch();
    }
  }

  /// Explore's core workflow change: tapping a not-yet-added work imports it
  /// (work + all its anitabi points) in one step; an already-added work opens
  /// on the map.
  void _onWorkTap(ExploreWorkItem item) {
    final repository = widget.controller.repository;
    if (_isInPlan(item) ||
        !WorkImporter.canImport(item) ||
        repository == null) {
      widget.onOpenWork(item);
      return;
    }
    _showAddWorkSheet(item);
  }

  Future<void> _showAddWorkSheet(ExploreWorkItem item) async {
    final l10n = AppLocalizations.of(context)!;
    final count = item.pointCount ?? 0;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (context) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LocalizedTitle(
                  item: item,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0,
                  ),
                ),
                if (count > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    l10n.exploreAddWorkPoints(count),
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                      letterSpacing: 0,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).pop(true),
                  icon: const Icon(Icons.add_location_alt_outlined, size: 20),
                  label: Text(l10n.exploreAddToPlan),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (confirmed == true) {
      await _performImport(item);
    }
  }

  Future<void> _performImport(ExploreWorkItem item) async {
    if (_isImporting) {
      return;
    }
    final repository = widget.controller.repository;
    if (repository == null) {
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final importer = _workImporter ??= WorkImporter(
      anitabiClient: _anitabiClient,
    );

    setState(() => _isImporting = true);
    messenger.showReplacingSnackBar(
      SnackBar(content: Text(l10n.exploreImporting)),
    );
    try {
      // Each added work becomes its own plan named "<work> 巡礼".
      final newPlan = await repository.createPlan(
        name: l10n.planNameForWork(item.title),
        area: item.city ?? '',
      );
      final result = await importer.importWork(
        repository: repository,
        planId: newPlan.id,
        currentPlan: newPlan,
        item: item,
        autoPartition: true,
        // Fast fallback names; transit-hub names resolve in the background.
        fallbackAreaName: (index) => l10n.partitionGroupName(index + 1),
      );
      if (!mounted) {
        return;
      }
      // createPlan already made it active; reload it into AppShell's controller
      // and switch to the Plan tab.
      await widget.onPlanCreated();
      if (!mounted) {
        return;
      }
      // Refresh the aggregated "我的作品" list so the newly imported work shows
      // up immediately (the active-plan-only view would have missed it).
      unawaited(_loadAllPlans());
      // Resolve transit-hub names and rename areas in the background, retrying
      // on Overpass failures — never blocks the import.
      if (result.createdAreas.isNotEmpty) {
        unawaited(
          _nameAreasInBackground(repository, newPlan.id, result.createdAreas),
        );
      }
      final added = result.addedPointCount;
      final areas = result.areaCount;
      messenger.showReplacingSnackBar(
        SnackBar(
          content: Text(
            added == 0
                ? l10n.exploreImportNoPoints
                : areas > 0
                ? l10n.exploreImportWithAreas(added, areas)
                : l10n.exploreImportSuccess(added),
          ),
          action: added > 0
              ? SnackBarAction(
                  label: l10n.exploreViewOnMap,
                  onPressed: () => widget.onOpenWork(item),
                )
              : null,
        ),
      );
    } catch (_) {
      if (mounted) {
        messenger.showReplacingSnackBar(
          SnackBar(content: Text(l10n.exploreImportFailed)),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  /// Resolves nearby transit-hub names for [areas] and renames the groups,
  /// retrying areas that fail (Overpass 504/timeout) a few times with backoff.
  /// Areas that never resolve keep their "片区 N" fallback name.
  Future<void> _nameAreasInBackground(
    PilgrimageRepository repository,
    String planId,
    List<ImportedArea> areas,
  ) async {
    if (!mounted) {
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    const backoffs = [Duration(seconds: 5), Duration(seconds: 12)];
    const maxAttempts = 3;

    var pending = List<ImportedArea>.of(areas);
    for (var attempt = 0; attempt < maxAttempts && pending.isNotEmpty; attempt += 1) {
      final resolved = await Future.wait([
        for (final area in pending)
          _stationResolver
              .nearestStation(area.centroid)
              .then((station) => (area, station)),
      ]);

      final stillPending = <ImportedArea>[];
      var renamedAny = false;
      for (final (area, station) in resolved) {
        if (station != null && station.isNotEmpty) {
          try {
            await repository.renamePlanGroup(
              planId: planId,
              groupId: area.groupId,
              name: l10n.partitionAreaNearStation(station),
            );
            renamedAny = true;
          } catch (_) {
            stillPending.add(area);
          }
        } else {
          stillPending.add(area);
        }
      }
      if (renamedAny && mounted) {
        await widget.onPlanUpdated();
      }
      pending = stillPending;
      if (pending.isNotEmpty && attempt < backoffs.length) {
        await Future<void>.delayed(backoffs[attempt]);
      }
    }
  }

  /// Loads the anitabi catalog and tracks success/failure in [_catalogLoadFailed]
  /// so both the catalog section and search mode can react to a network failure
  /// (now bounded by the request timeout) rather than hanging forever.
  Future<List<ExploreWorkItem>> _fetchCatalog() async {
    try {
      final works = await _anitabiClient.listWorks();
      final items =
          works.map(ExploreWorkItem.fromAnitabi).toList(growable: false);
      if (mounted) {
        setState(() => _catalogLoadFailed = false);
      }
      return items;
    } catch (error) {
      if (mounted) {
        setState(() => _catalogLoadFailed = true);
      }
      rethrow;
    }
  }

  Future<void> _refresh() async {
    _anitabiClient.clearStaticCache();
    final future = _fetchCatalog();
    setState(() {
      _catalogFuture = future;
      _catalogLoadFailed = false;
    });
    await future;
    await _loadAllPlans();
  }

  /// Works the user has imported, aggregated across ALL plans (each imported
  /// work lives in its own per-work plan, so the active plan alone only ever
  /// shows the most recently added work). Deduplicated by Bangumi id; point
  /// counts are summed per work. While plans are still loading this falls back
  /// to the active plan so the section never flickers away.
  List<ExploreWorkItem> _localWorks() {
    final plans = _allPlans ?? [widget.controller.plan];
    final workByKey = <String, (PilgrimageWork, String)>{};
    final pointCounts = <String, int>{};
    for (final plan in plans) {
      final counts = <String, int>{};
      for (final point in plan.points) {
        counts.update(point.work.id, (value) => value + 1, ifAbsent: () => 1);
      }
      for (final work in plan.works) {
        // Key by Bangumi id when available (so the same work imported into
        // multiple plans collapses to one card); fall back to the work's own
        // id for Bangumi-less works so they aren't dropped.
        final key = work.bangumiId?.toString() ?? work.id;
        pointCounts[key] = (pointCounts[key] ?? 0) + (counts[work.id] ?? 0);
        workByKey.putIfAbsent(key, () => (work, plan.id));
      }
    }
    return workByKey.entries
        .map(
          (entry) => ExploreWorkItem.fromLocal(
            entry.value.$1,
            pointCount: pointCounts[entry.key] ?? 0,
            planId: entry.value.$2,
          ),
        )
        .toList(growable: false);
  }

  /// Whether [item] is already imported. A local work carries its owning
  /// [ExploreWorkItem.planId], so it's treated as imported immediately. For
  /// catalog items (no planId) we match by Bangumi id across ALL plans, not
  /// just the active one — so tapping a work added to a different plan opens
  /// it instead of re-triggering the import sheet.
  bool _isInPlan(ExploreWorkItem item) {
    if (item.planId != null) {
      return true;
    }
    final bangumiId = item.bangumiId;
    if (bangumiId == null) {
      return false;
    }
    final plans = _allPlans ?? [widget.controller.plan];
    return plans.any(
      (plan) => plan.works.any((work) => work.bangumiId == bangumiId),
    );
  }

  String? _pointLabel(ExploreWorkItem item) {
    final count = item.pointCount;
    if (count == null || count <= 0) {
      return null;
    }
    return AppLocalizations.of(context)!.explorePointCount(count);
  }

  // ── In-app search ────────────────────────────────────────────────

  void _startSearch() {
    setState(() {
      _isSearching = true;
      _searchQuery = '';
      _searchResults = const [];
    });
  }

  void _exitSearch() {
    _searchTimer?.cancel();
    setState(() {
      _isSearching = false;
      _searchQuery = '';
      _searchResults = const [];
    });
    _searchController.clear();
  }

  /// Clears the query text and results but keeps the search overlay open, so
  /// the user can keep searching without being bounced back to Explore.
  void _clearSearchQuery() {
    _searchTimer?.cancel();
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _searchResults = const [];
    });
  }

  void _onSearchQueryChanged(String query) {
    _searchTimer?.cancel();
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _searchQuery = '';
        _searchResults = const [];
      });
      return;
    }
    // Debounce so rapid typing doesn't re-filter on every keystroke.
    _searchTimer = Timer(
      const Duration(milliseconds: _searchDebounceMs),
      () => _performSearch(trimmed),
    );
  }

  Future<void> _performSearch(String query) async {
    if (!mounted) {
      return;
    }
    // Record the query up front so a catalog failure still renders a
    // "目录加载失败" state (with retry) instead of an empty search box.
    setState(() => _searchQuery = query);
    try {
      final catalog = await _catalogFuture;
      if (!mounted) return;

      final tokens = SearchText.tokens(query);
      final haystacks = <ExploreWorkItem, String>{
        for (final item in catalog)
          item: SearchText.normalizedHaystack([
            item.searchableText,
            item.city,
          ]),
      };

      bool hitTest(String haystack) => SearchText.matchesAll(haystack, tokens);
      var results = catalog
          .where((item) => hitTest(haystacks[item]!))
          .toList(growable: true);

      // Fallback: Latin-script users often only know the romanised title, and
      // the catalog stores Japanese names. Retry the same query folded to kana.
      if (results.isEmpty && SearchText.isLatinOnly(query)) {
        final kana = SearchText.romajiToKana(query);
        if (kana != null && kana.isNotEmpty) {
          final kanaTokens = SearchText.tokens(kana);
          results = catalog
              .where((item) => SearchText.matchesAll(
                    haystacks[item]!,
                    kanaTokens,
                  ))
              .toList(growable: true);
        }
      }

      // Sort: exact title match first, then prefix, then substring.
      final lower = SearchText.normalize(query);
      results.sort((a, b) {
        final aTitle = haystacks[a]!;
        final bTitle = haystacks[b]!;
        final aExact = aTitle == lower ? 0 : aTitle.startsWith(lower) ? 1 : 2;
        final bExact = bTitle == lower ? 0 : bTitle.startsWith(lower) ? 1 : 2;
        if (aExact != bExact) return aExact.compareTo(bExact);
        return aTitle.compareTo(bTitle);
      });

      if (_isSearching && mounted) {
        setState(() {
          _searchResults = results;
        });
      }
    } catch (_) {
      // Catalog load failed — flag it so search mode shows a retry instead of a
      // silent "no results" (the old behaviour hid the network failure).
      if (mounted) {
        setState(() => _catalogLoadFailed = true);
      }
    }
  }

  /// Reloads the catalog (e.g. after a network failure) and re-runs the current
  /// search query once it's back. Used by the retry button in both the catalog
  /// section and search mode.
  Future<void> _retryCatalogAndSearch() async {
    final query = _searchQuery;
    if (!mounted) {
      return;
    }
    setState(() {
      _catalogLoadFailed = false;
      _catalogFuture = _fetchCatalog();
    });
    try {
      await _catalogFuture;
      if (!mounted) {
        return;
      }
      if (query.isNotEmpty) {
        await _performSearch(query);
      }
    } catch (_) {
      // _fetchCatalog already flagged the failure and the UI reflects it.
    }
  }

  /// Builds the vertical search-result list (or empty / loading / error states).
  Widget _buildSearchResults(AppLocalizations l10n) {
    // Show nothing while the query is empty (user hasn't typed yet).
    if (_searchQuery.isEmpty) {
      return const SizedBox.shrink();
    }

    // Catalog couldn't load, so there is nothing to match against. Offer a
    // retry that reloads the catalog and re-runs the current query — this is
    // the "目录加载失败" case, distinct from "无匹配结果" below.
    if (_catalogLoadFailed) {
      return Center(
        child: _CatalogError(
          message: l10n.exploreLoadError,
          onRetry: _retryCatalogAndSearch,
        ),
      );
    }

    // Still waiting for the debounced filter to run.
    if (_searchResults.isEmpty) {
      if (_searchTimer?.isActive ?? false) {
        return const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            l10n.exploreEmpty,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 14,
              letterSpacing: 0,
            ),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _searchResults.length,
      separatorBuilder: (_, _) => const Divider(
        height: 1,
        indent: 72, // Align with text start after poster
        color: AppColors.surface,
      ),
      itemBuilder: (context, index) {
        final item = _searchResults[index];
        return SearchWorkTile(
          item: item,
          posterResolver: _posterResolver,
          onTap: () => _onWorkTap(item),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = AppLocalizations.of(context)!;
    final localWorks = _localWorks();

    // ── Search mode: full-screen results ────────────────────────────
    if (_isSearching) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              ExploreSearchBar(
                hintText: l10n.exploreSearchHint,
                onTap: _startSearch,
                isActive: true,
                queryController: _searchController,
                onQueryChanged: _onSearchQueryChanged,
                onClear: _clearSearchQuery,
                onClose: _exitSearch,
              ),
              Expanded(child: _buildSearchResults(l10n)),
            ],
          ),
        ),
      );
    }

    // ── K-Drama mode: 韩剧首页 ────────────────────────────────────
    if (contentModeController.value == ContentMode.kDrama) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          bottom: false,
          child: ListView(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ContentModeSwitcher(),
                ),
              ),
              KDramaHome(onOpenMap: widget.onOpenMap ?? () {}),
            ],
          ),
        ),
      );
    }

    // ── Normal mode: catalog + collections ────────────────────────
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          color: AppColors.accent,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: ExploreSearchBar(
                  hintText: l10n.exploreSearchHint,
                  onTap: _startSearch,
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const ContentModeSwitcher(),
                      const SizedBox(height: 8),
                      Text(
                        l10n.tabExplore,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.exploreTagline,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 14,
                          letterSpacing: 0,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: FutureBuilder<List<ExploreWorkItem>>(
                  future: _catalogFuture,
                  builder: (context, snapshot) {
                    final featured = featuredWorks(snapshot.data ?? const []);
                    if (featured.isEmpty) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: FeaturedCarousel(
                        items: featured,
                        posterResolver: _posterResolver,
                        imageLoadLimiter: _posterLoadLimiter,
                        onWorkTap: _onWorkTap,
                      ),
                    );
                  },
                ),
              ),
              if (localWorks.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: WorkSectionHeader(title: l10n.exploreMyWorks),
                ),
                SliverToBoxAdapter(
                  child: HorizontalWorkList(
                    items: localWorks,
                    pointLabelBuilder: _pointLabel,
                    posterResolver: _posterResolver,
                    imageLoadLimiter: _posterLoadLimiter,
                    onWorkTap: _onWorkTap,
                  ),
                ),
              ],
              SliverToBoxAdapter(
                child: ListenableBuilder(
                  listenable: FavoritesStore.instance,
                  builder: (context, _) {
                    final favorites = [
                      for (final work in FavoritesStore.instance.works)
                        ExploreWorkItem(
                          title: work.title,
                          bangumiId: work.bangumiId,
                          imageUrl: work.imageUrl,
                          city: work.city,
                          workId: work.bangumiId == null &&
                                  work.key.startsWith('work:')
                              ? work.key.substring(5)
                              : null,
                        ),
                    ];
                    if (favorites.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        WorkSectionHeader(title: l10n.exploreFavorites),
                        HorizontalWorkList(
                          items: favorites,
                          posterResolver: _posterResolver,
                          imageLoadLimiter: _posterLoadLimiter,
                          onWorkTap: _onWorkTap,
                        ),
                      ],
                    );
                  },
                ),
              ),
              SliverToBoxAdapter(
                child: FutureBuilder<List<ExploreWorkItem>>(
                  future: _catalogFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const _CatalogSkeleton();
                    }
                    if (snapshot.hasError) {
                      return _CatalogPlaceholder(
                        child: _CatalogError(
                          message: l10n.exploreLoadError,
                          onRetry: _refresh,
                        ),
                      );
                    }
                    final catalog = snapshot.data ?? const [];
                    if (catalog.isEmpty) {
                      return _CatalogPlaceholder(
                        child: _CatalogMessage(text: l10n.exploreEmpty),
                      );
                    }
                    return _CatalogSections(
                      catalog: catalog,
                      hotTitle: l10n.exploreHotWorks,
                      hotLimit: _hotWorksLimit,
                      collectionLimit: _collectionLimit,
                      pointLabelBuilder: _pointLabel,
                      posterResolver: _posterResolver,
                      imageLoadLimiter: _posterLoadLimiter,
                      onWorkTap: _onWorkTap,
                    );
                  },
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 88)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The works with the most spots that have a cover, for the carousel.
List<ExploreWorkItem> featuredWorks(List<ExploreWorkItem> catalog) {
  final withCovers = [
    for (final item in catalog)
      if (item.imageUrl?.isNotEmpty == true) item,
  ]..sort((a, b) => (b.pointCount ?? 0).compareTo(a.pointCount ?? 0));
  return withCovers.take(5).toList(growable: false);
}

class _CatalogSections extends StatelessWidget {
  const _CatalogSections({
    required this.catalog,
    required this.hotTitle,
    required this.hotLimit,
    required this.collectionLimit,
    required this.pointLabelBuilder,
    required this.posterResolver,
    required this.imageLoadLimiter,
    required this.onWorkTap,
  });

  final List<ExploreWorkItem> catalog;
  final String hotTitle;
  final int hotLimit;
  final int collectionLimit;
  final String? Function(ExploreWorkItem item) pointLabelBuilder;
  final PosterResolver posterResolver;
  final ImageLoadLimiter imageLoadLimiter;
  final ValueChanged<ExploreWorkItem> onWorkTap;

  @override
  Widget build(BuildContext context) {
    final hot = [...catalog]
      ..sort((a, b) => (b.pointCount ?? 0).compareTo(a.pointCount ?? 0));
    final hotWorks = hot.take(hotLimit).toList(growable: false);

    final sections = <Widget>[
      WorkSectionHeader(title: hotTitle),
      HorizontalWorkList(
        items: hotWorks,
        pointLabelBuilder: pointLabelBuilder,
        posterResolver: posterResolver,
        imageLoadLimiter: imageLoadLimiter,
        onWorkTap: onWorkTap,
      ),
    ];

    for (final collection in kCuratedCollections) {
      final matches = catalog
          .where(collection.matches)
          .take(collectionLimit)
          .toList(growable: false);
      if (matches.isEmpty) {
        continue;
      }
      sections
        ..add(WorkSectionHeader(title: collection.localizedTitle(context)))
        ..add(
          HorizontalWorkList(
            items: matches,
            pointLabelBuilder: pointLabelBuilder,
            posterResolver: posterResolver,
            imageLoadLimiter: imageLoadLimiter,
            onWorkTap: onWorkTap,
          ),
        );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: sections,
    );
  }
}

class _CatalogPlaceholder extends StatelessWidget {
  const _CatalogPlaceholder({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 220,
      child: Center(child: child),
    );
  }
}

class _CatalogSkeleton extends StatelessWidget {
  const _CatalogSkeleton();

  @override
  Widget build(BuildContext context) {
    final card = Container(
      width: 132,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
    );
    return Padding(
      key: const Key('catalog_skeleton'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section header placeholder.
          Container(
            width: 120,
            height: 18,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(height: 12),
          // Horizontal row of placeholder cards.
          SizedBox(
            height: 176,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: 4,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, _) => card,
            ),
          ),
        ],
      ),
    );
  }
}

class _CatalogMessage extends StatelessWidget {
  const _CatalogMessage({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: AppColors.textSecondary,
        fontSize: 14,
        letterSpacing: 0,
      ),
    );
  }
}

class _CatalogError extends StatelessWidget {
  const _CatalogError({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _CatalogMessage(text: message),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh, size: 18),
          label: Text(AppLocalizations.of(context)!.btnRetry),
        ),
      ],
    );
  }
}
