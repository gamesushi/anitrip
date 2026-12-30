import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';

import '../app_theme.dart';
import '../explore/widgets/explore_search_bar.dart';
import '../map/map_point_marker.dart';
import '../map/map_spots.dart';
import '../map/map_work_widgets.dart';
import '../plan/pilgrimage_models.dart';
import '../l10n/app_localizations.dart';
import '../map/map_marker_clustering.dart';
import '../map/thumbnail_viewport_selection.dart';
import '../widgets/image_load_limiter.dart';
import '../widgets/map_thumbnail_marker.dart';
import '../plan/pilgrimage_plan_controller.dart';
import 'kr_scene_camera.dart';
import 'kr_navigation.dart';
import 'kr_spots.dart';
import 'kr_spots_controller.dart';
import 'kr_still_image.dart';
import 'kr_stills.dart';

/// 地图上的韩剧取景地标记（放进 FlutterMap 的 children）。
/// 附近的合并成数字，点数字放大，点单个标记弹出详情。
/// 把一个地点加进当前的韩剧计划；返回 true 表示加上了（已在计划里也算）。
typedef KrAddToPlan = Future<bool> Function(KrPlace place);

class KrSpotLayer extends StatefulWidget {
  const KrSpotLayer({
    required this.controller,
    this.onAddToPlan,
    this.planController,
    this.showThumbnails = false,
    this.thumbnailLimit = 40,
    this.imageLoadLimiter,
    super.key,
  });

  final bool showThumbnails;
  final int thumbnailLimit;
  final ImageLoadLimiter? imageLoadLimiter;

  final KrSpotsController controller;

  /// 地点弹窗里的「加入计划」；为空就不显示按钮。
  final KrAddToPlan? onAddToPlan;
  final PilgrimagePlanController? planController;

  @override
  State<KrSpotLayer> createState() => _KrSpotLayerState();
}

class _KrSpotLayerState extends State<KrSpotLayer> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
    // 不能在构建过程中通知监听者，所以等这一帧画完再开始读。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.controller.load();
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 筛选或数据变了：把镜头对准现在的地点。
  void _fitIfNeeded(List<KrPlace> places) {
    final controller = widget.controller;
    if (!controller.needsFit || places.isEmpty) return;
    controller.needsFit = false;
    final target = controller.focusTarget;
    controller.focusTarget = null;
    final mapController = MapController.maybeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || mapController == null) return;
      try {
        if (target != null) {
          mapController.move(target.position, 17);
        } else if (places.length == 1) {
          mapController.move(places.single.position, 15);
        } else {
          mapController.fitCamera(
            CameraFit.coordinates(
              coordinates: [for (final p in places) p.position],
              padding: const EdgeInsets.fromLTRB(48, 228, 64, 72),
              maxZoom: 15,
            ),
          );
        }
      } catch (_) {
        // 地图还没就绪，下次变化再对准。
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final places = widget.controller.places;
    _fitIfNeeded(places);
    final camera = MapCamera.of(context);
    final clusters = clusterMapMarkers<KrPlace>(
      items: places,
      positionOf: (p) => p.position,
      camera: camera,
      keepSeparate: (place) => camera.zoom >= mapClusterMaxZoom,
      radiusPixels: mapClusterRadiusPixels,
    );
    final bounds = camera.visibleBounds;
    final visible = clusters.where((c) => bounds.contains(c.position)).toList();
    final thumbnails = widget.showThumbnails || widget.controller.framesOnly;
    final ids = selectNearestThumbnailIds<KrPlace>(
      items: visible
          .where((c) => !c.isCluster)
          .map((c) => c.items.single)
          .where(
            (p) => p.featured.still != null || p.featured.placePhoto != null,
          ),
      positionOf: (p) => p.position,
      idOf: (p) => p.id,
      center: camera.center,
      threshold: thumbnails ? widget.thumbnailLimit.clamp(0, 200) : 0,
    );
    return MarkerLayer(
      markers: [
        for (final cluster in visible)
          if (cluster.isCluster)
            Marker(
              point: cluster.position,
              width: mapClusterBadgeDiameter,
              height: mapClusterBadgeDiameter,
              child: MapMarkerClusterBadge(
                count: cluster.items.length,
                semanticLabel: AppLocalizations.of(
                  context,
                )!.mapClusterSemantics(cluster.items.length, 0),
                onTap: () => MapController.maybeOf(
                  context,
                )?.move(cluster.position, nextClusterZoom(camera)),
              ),
            )
          else
            _marker(
              cluster.items.single,
              ids.contains(cluster.items.single.id),
            ),
      ],
    );
  }

  Marker _marker(KrPlace place, bool preview) {
    void open() => showKrPlaceSheet(
      context,
      place,
      onAddToPlan: widget.onAddToPlan,
      planController: widget.planController,
    );
    final thumbnails = widget.showThumbnails || widget.controller.framesOnly;
    final color = mapColorForWorkKey('kr-tmdb-${place.featured.dramaTmdbId}');
    final key = ValueKey('kr-pin-${place.id}');
    return Marker(
      point: place.position,
      width: preview
          ? 84
          : thumbnails
          ? 24
          : 44,
      height: preview
          ? 82
          : thumbnails
          ? 24
          : 44,
      alignment: preview ? Alignment.topCenter : Alignment.center,
      child: thumbnails
          ? MapThumbnailMarker(
              key: key,
              selected: false,
              imported: false,
              showThumbnail: preview,
              imageLoadLimiter: widget.imageLoadLimiter,
              imageUrl: preview ? place.featured.preview?.thumbnail : null,
              markerColor: color,
              tooltip: place.name,
              onTap: open,
            )
          : Stack(
              key: key,
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: MapPointMarker(
                    selected: false,
                    status: VisitStatus.pending,
                    tooltip: place.name,
                    color: color,
                    onTap: open,
                  ),
                ),
                if (place.featured.still != null)
                  Positioned(
                    right: -5,
                    top: -5,
                    child: IgnorePointer(
                      child: CircleAvatar(
                        radius: 10,
                        backgroundColor: AppColors.accent,
                        child: Icon(
                          Icons.photo_camera,
                          size: 13,
                          color: AppColors.onAccent,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class KrFilterBar extends StatelessWidget {
  const KrFilterBar({
    required this.controller,
    this.planController,
    this.onAddToPlan,
    super.key,
  });
  final KrSpotsController controller;
  final PilgrimagePlanController? planController;
  final KrAddToPlan? onAddToPlan;

  Future<void> _pick(BuildContext context, {bool search = false}) async {
    final selection = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _KrMapPicker(controller: controller, search: search),
    );
    if (!context.mounted || selection == null) return;
    if (selection is KrPlace) {
      controller.focus(selection);
      await showKrPlaceSheet(
        context,
        selection,
        planController: planController,
        onAddToPlan: onAddToPlan,
      );
    } else if (selection is int) {
      if (search || selection == -1) controller.filterRegion(null);
      controller.filterDrama(selection == -1 ? null : selection);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final dramas = controller.dramas;
        final places = controller.places;
        final filtered =
            controller.dramaFilter != null ||
            controller.regionFilter != null ||
            controller.framesOnly;
        final title = [
          if (dramas[controller.dramaFilter] case final name?)
            name
          else if (controller.regionFilter == null && !controller.framesOnly)
            l10n.krAllDramas,
          ?controller.regionFilter,
          if (controller.framesOnly &&
              controller.dramaFilter == null &&
              controller.regionFilter == null)
            l10n.krMatchShot,
        ].join(' · ');
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExploreSearchBar(
              hintText: l10n.exploreSearchHint,
              onTap: () => _pick(context, search: true),
              padding: EdgeInsets.zero,
            ),
            const SizedBox(height: 8),
            MapWorkFilterBar(
              key: const ValueKey('kr-filter-drama'),
              label: controller.loading && dramas.isEmpty
                  ? l10n.krAllDramas
                  : '$title (${filtered ? places.length : dramas.length})',
              onTap: () => _pick(context),
              onClear: filtered ? controller.showAll : null,
              actions: [
                PopupMenuButton<String>(
                  key: const ValueKey('kr-filter-region'),
                  tooltip: controller.regionFilter ?? l10n.krAllRegions,
                  padding: EdgeInsets.zero,
                  onSelected: (name) =>
                      controller.filterRegion(name.isEmpty ? null : name),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: '', child: Text(l10n.krAllRegions)),
                    for (final region in controller.regions)
                      PopupMenuItem(value: region, child: Text(region)),
                  ],
                  child: _FilterIcon(
                    icon: Icons.place_outlined,
                    active: controller.regionFilter != null,
                  ),
                ),
                _FilterIcon(
                  key: const ValueKey('kr-frames-only'),
                  icon: controller.framesOnly
                      ? Icons.photo_camera
                      : Icons.photo_camera_outlined,
                  active: controller.framesOnly,
                  tooltip: l10n.krFramesOnly,
                  onTap: () => controller.filterFrames(!controller.framesOnly),
                ),
                if (places.length >= 2)
                  _FilterIcon(
                    key: const ValueKey('kr-plan-route'),
                    icon: Icons.alt_route,
                    tooltip: l10n.krRouteButton,
                    onTap: () => showKrRouteSheet(
                      context,
                      places,
                      planController: planController,
                    ),
                  ),
              ],
            ),
            if (controller.loading)
              const LinearProgressIndicator(minHeight: 2)
            else if (places.isEmpty)
              Material(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: !controller.loaded
                      ? TextButton(
                          onPressed: () => controller.load(force: true),
                          child: Text(l10n.btnRetry),
                        )
                      : Text(
                          controller.framesOnly
                              ? l10n.krNoMatchingFrames
                              : filtered
                              ? l10n.exploreEmpty
                              : l10n.krNoSpotsOnMap,
                        ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _FilterIcon extends StatelessWidget {
  const _FilterIcon({
    required this.icon,
    this.active = false,
    this.tooltip,
    this.onTap,
    super.key,
  });
  final IconData icon;
  final bool active;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final child = SizedBox.square(
      dimension: 38,
      child: Icon(
        icon,
        size: 20,
        color: active ? AppColors.accent : AppColors.textPrimary,
      ),
    );
    if (onTap == null) return child;
    return Tooltip(
      message: tooltip!,
      child: InkResponse(onTap: onTap, radius: 19, child: child),
    );
  }
}

class _KrMapPicker extends StatefulWidget {
  const _KrMapPicker({required this.controller, required this.search});
  final KrSpotsController controller;
  final bool search;

  @override
  State<_KrMapPicker> createState() => _KrMapPickerState();
}

class _KrMapPickerState extends State<_KrMapPicker> {
  String query = '';

  Widget _preview(KrFrame frame) => IgnorePointer(
    child: KrStillImage(still: frame, width: 68, height: 40, showLabel: false),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final c = widget.controller;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: .9,
        child: Column(
          children: [
            ExploreSearchBar(
              hintText: widget.search
                  ? l10n.exploreSearchHint
                  : l10n.kdramaSearchHint,
              isActive: true,
              onTap: () {},
              onQueryChanged: (s) =>
                  setState(() => query = s.trim().toLowerCase()),
              onClear: () => setState(() => query = ''),
              onClose: () => Navigator.pop(context),
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: c,
                builder: (context, _) {
                  if (c.loading && c.dramas.isEmpty) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final previews = c.framesOnly
                      ? c.framePreviews(search: widget.search)
                      : null;
                  final works = c.dramas.entries
                      .where(
                        (e) =>
                            (previews == null || previews.containsKey(e.key)) &&
                            e.value.toLowerCase().contains(query),
                      )
                      .toList();
                  final results = widget.search && query.isNotEmpty
                      ? c.searchPlaces(query)
                      : const <KrPlace>[];
                  if (query.isNotEmpty && works.isEmpty && results.isEmpty) {
                    return Center(child: Text(l10n.exploreEmpty));
                  }
                  return ListView.builder(
                    itemCount:
                        works.length + results.length + (query.isEmpty ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (query.isEmpty && i == 0) {
                        return ListTile(
                          title: Text(l10n.krAllDramas),
                          leading: const Icon(Icons.movie_filter_outlined),
                          onTap: () => Navigator.pop(context, -1),
                        );
                      }
                      if (i < results.length) {
                        final place = results[i];
                        return ListTile(
                          title: Text(place.name),
                          subtitle: Text(
                            place.dramaTitles.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          leading: place.featured.still == null
                              ? const Icon(Icons.place_outlined)
                              : _preview(place.featured.still!),
                          onTap: () => Navigator.pop(context, place),
                        );
                      }
                      final drama =
                          works[i - results.length - (query.isEmpty ? 1 : 0)];
                      return ListTile(
                        title: Text(drama.value),
                        leading: previews == null
                            ? const Icon(Icons.movie_outlined)
                            : _preview(previews[drama.key]!),
                        selected: c.dramaFilter == drama.key,
                        onTap: () => Navigator.pop(context, drama.key),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showKrPlaceSheet(
  BuildContext context,
  KrPlace place, {
  KrAddToPlan? onAddToPlan,
  PilgrimagePlanController? planController,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => KrPlaceSheet(
      place: place,
      onAddToPlan: onAddToPlan,
      planController: planController,
    ),
  );
}

class KrPlaceSheet extends StatelessWidget {
  const KrPlaceSheet({
    required this.place,
    this.onAddToPlan,
    this.planController,
    super.key,
  });
  final KrPlace place;
  final KrAddToPlan? onAddToPlan;
  final PilgrimagePlanController? planController;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spot = place.featured;
    final others = place.scenes.where((s) => s != spot).toList();
    final address = spot.addressKo;
    // NAVER / Kakao 用韩文名更容易搜到。
    final navName = spot.nameKo.isNotEmpty ? spot.nameKo : place.name;
    return SafeArea(
      child: ListView.builder(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        itemCount: others.length + 1,
        itemBuilder: (context, index) {
          if (index > 0) {
            return _SceneRow(
              scene: others[index - 1],
              controller: planController,
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                place.name,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                [
                  if (spot.nameKo != place.name) spot.nameKo,
                  spot.nameEn,
                  spot.area,
                ].where((e) => e.isNotEmpty).join(' · '),
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              _SceneRow(
                scene: spot,
                controller: planController,
                featured: true,
              ),
              if (planController != null || onAddToPlan != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (planController != null)
                      Expanded(
                        child: KrSceneCamera(
                          scene: spot,
                          controller: planController!,
                          prominent: true,
                        ),
                      ),
                    if (planController != null && onAddToPlan != null)
                      const SizedBox(width: 8),
                    if (onAddToPlan != null)
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          key: const ValueKey('kr-add-to-plan'),
                          icon: const Icon(Icons.playlist_add),
                          label: Text(l10n.krAddToPlan),
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            final navigator = Navigator.of(context);
                            final ok = await onAddToPlan!(place);
                            if (!context.mounted) return;
                            navigator.pop();
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  ok
                                      ? l10n.krAddedToPlan
                                      : l10n.krAddToPlanFailed,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
              ],
              if (planController != null)
                Text(
                  l10n.krShotPlanNote,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              if (address.isNotEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(address),
                  trailing: IconButton(
                    tooltip: l10n.krCopyAddress,
                    icon: const Icon(Icons.copy),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: address));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(l10n.krAddressCopied)),
                        );
                      }
                    },
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final (key, name, open) in [
                    (
                      'naver',
                      l10n.krNavNaver,
                      () => openNaver(place.position, navName),
                    ),
                    (
                      'kakao',
                      l10n.krNavKakao,
                      () => openKakao(place.position, navName),
                    ),
                    (
                      'google',
                      l10n.krNavGoogle,
                      () => openGoogleWalk(place.position),
                    ),
                  ]) ...[
                    if (key != 'naver') const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        key: ValueKey('kr-nav-$key'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: open,
                        child: Text(name, textAlign: TextAlign.center),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SceneRow extends StatelessWidget {
  const _SceneRow({
    required this.scene,
    this.controller,
    this.featured = false,
  });
  final PilgrimagePlanController? controller;
  final KrSpot scene;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final image = scene.preview;
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          [
            scene.dramaTitle,
            if (scene.episodeNumber != null)
              l10n.kdramaEpisodeShort(scene.episodeNumber!),
            if (scene.sceneTitle != scene.nameKo &&
                scene.sceneTitle != scene.name)
              scene.sceneTitle,
          ].where((s) => s.isNotEmpty).join(' · '),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: featured ? 17 : 14,
            letterSpacing: 0,
          ),
        ),
        if (image != null) ...[
          const SizedBox(height: 4),
          Text(
            image is KrFrame
                ? image.hint(Localizations.localeOf(context).languageCode)
                : image is KrPlacePhoto
                ? l10n.krPlacePhoto
                : l10n.krArtworkOnly,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
              letterSpacing: 0,
            ),
          ),
        ],
        if (scene.guide case final guide?) KrGuideLink(guide),
        if (!featured && controller != null)
          KrSceneCamera(
            scene: scene,
            controller: controller!,
            prominent: image is KrFrame,
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child:
          featured ||
              image is KrFrame ||
              image is KrPlacePhoto ||
              scene.guide != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (image != null &&
                    (image is KrFrame || image is KrPlacePhoto)) ...[
                  KrFramePreview(
                    key: ValueKey('kr-hero-${scene.slug}'),
                    frame: image,
                  ),
                  const SizedBox(height: 10),
                ],
                info,
                if (scene.artwork.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 132,
                    child: ListView.separated(
                      key: ValueKey('kr-artwork-${scene.slug}'),
                      scrollDirection: Axis.horizontal,
                      itemCount: scene.artwork.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, i) => KrStillImage(
                        width: 234,
                        height: 132,
                        still: scene.artwork[i],
                        showCredit: true,
                      ),
                    ),
                  ),
                ],
              ],
            )
          : Row(
              children: [
                if (image != null) ...[
                  KrStillImage(still: image, showCredit: true),
                  const SizedBox(width: 12),
                ],
                Expanded(child: info),
              ],
            ),
    );
  }
}

/// 路线：按直线距离排好顺序的地点列表，一键在 Google 地图打开整条路线，
/// 也可以单独导航到第一站。
Future<void> showKrRouteSheet(
  BuildContext context,
  List<KrPlace> places, {
  PilgrimagePlanController? planController,
}) {
  final ordered = orderByNearest<KrPlace>(places, (p) => p.position);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) =>
        KrRouteSheet(ordered: ordered, planController: planController),
  );
}

class KrRouteSheet extends StatelessWidget {
  const KrRouteSheet({required this.ordered, this.planController, super.key});
  final PilgrimagePlanController? planController;
  final List<KrPlace> ordered;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final first = ordered.first;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.krRouteButton,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            Text(l10n.krRouteNote, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: ordered.length,
                itemBuilder: (context, i) {
                  final place = ordered[i];
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(radius: 12, child: Text('${i + 1}')),
                    title: Text(place.name),
                    subtitle: Text(
                      place.dramaTitles.join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: place.featured.still == null
                        ? null
                        : KrStillImage(
                            still: place.featured.still!,
                            width: 80,
                            height: 48,
                          ),
                    onTap: () => showKrPlaceSheet(
                      context,
                      place,
                      planController: planController,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  key: const ValueKey('kr-route-google'),
                  onPressed: () =>
                      openGoogleRoute([for (final p in ordered) p.position]),
                  child: Text(l10n.krNavGoogle),
                ),
                OutlinedButton(
                  key: const ValueKey('kr-route-naver-first'),
                  onPressed: () => openNaver(
                    first.position,
                    first.first.nameKo.isNotEmpty
                        ? first.first.nameKo
                        : first.name,
                  ),
                  child: Text(l10n.krNavNaver),
                ),
                OutlinedButton(
                  key: const ValueKey('kr-route-kakao-first'),
                  onPressed: () => openKakao(
                    first.position,
                    first.first.nameKo.isNotEmpty
                        ? first.first.nameKo
                        : first.name,
                  ),
                  child: Text(l10n.krNavKakao),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
