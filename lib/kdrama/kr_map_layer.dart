import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';

import '../app_theme.dart';
import '../l10n/app_localizations.dart';
import '../map/map_marker_clustering.dart';
import 'kr_navigation.dart';
import 'kr_spots_controller.dart';

/// 地图上的韩剧取景地标记（放进 FlutterMap 的 children）。
/// 附近的合并成数字，点数字放大，点单个标记弹出详情。
/// 把一个地点加进当前的韩剧计划；返回 true 表示加上了（已在计划里也算）。
typedef KrAddToPlan = Future<bool> Function(KrPlace place);

class KrSpotLayer extends StatefulWidget {
  const KrSpotLayer({required this.controller, this.onAddToPlan, super.key});

  final KrSpotsController controller;

  /// 地点弹窗里的「加入计划」；为空就不显示按钮。
  final KrAddToPlan? onAddToPlan;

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
    final mapController = MapController.maybeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || mapController == null) return;
      try {
        if (places.length == 1) {
          mapController.move(places.single.position, 15);
        } else {
          mapController.fitCamera(
            CameraFit.coordinates(
              coordinates: [for (final p in places) p.position],
              padding: const EdgeInsets.fromLTRB(48, 160, 48, 120),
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
      radiusPixels: camera.zoom >= mapClusterMaxZoom
          ? 1
          : mapClusterRadiusPixels,
    );
    return MarkerLayer(
      markers: [
        for (final cluster in clusters)
          Marker(
            point: cluster.position,
            width: 44,
            height: 44,
            child: cluster.isCluster
                ? _ClusterBadge(
                    count: cluster.items.length,
                    onTap: () => MapController.maybeOf(context)?.move(
                      cluster.position,
                      (camera.zoom + 2).clamp(4, 18).toDouble(),
                    ),
                  )
                : _PlacePin(
                    key: ValueKey('kr-pin-${cluster.items.single.id}'),
                    onTap: () => showKrPlaceSheet(
                      context,
                      cluster.items.single,
                      onAddToPlan: widget.onAddToPlan,
                    ),
                  ),
          ),
      ],
    );
  }
}

class _ClusterBadge extends StatelessWidget {
  const _ClusterBadge({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      decoration: BoxDecoration(
        color: AppColors.accent,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        '$count',
        style: TextStyle(
          color: AppColors.onAccent,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}

class _PlacePin extends StatelessWidget {
  const _PlacePin({required this.onTap, super.key});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Icon(Icons.location_on, size: 40, color: AppColors.accent),
  );
}

/// 地图顶部的筛选条：按剧、按地区，以及"规划路线"。
class KrFilterBar extends StatelessWidget {
  const KrFilterBar({required this.controller, super.key});

  final KrSpotsController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.loaded &&
            controller.places.isEmpty &&
            controller.dramaFilter == null &&
            controller.regionFilter == null) {
          return Material(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(l10n.krNoSpotsOnMap),
            ),
          );
        }
        final dramas = controller.dramas;
        final places = controller.places;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              PopupMenuButton<int?>(
                key: const ValueKey('kr-filter-drama'),
                onSelected: controller.filterDrama,
                itemBuilder: (_) => [
                  PopupMenuItem<int?>(
                    value: null,
                    child: Text(l10n.krAllDramas),
                  ),
                  for (final e in dramas.entries)
                    PopupMenuItem<int?>(value: e.key, child: Text(e.value)),
                ],
                child: _FilterChipBox(
                  icon: Icons.movie_outlined,
                  label: dramas[controller.dramaFilter] ?? l10n.krAllDramas,
                ),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<String?>(
                key: const ValueKey('kr-filter-region'),
                onSelected: controller.filterRegion,
                itemBuilder: (_) => [
                  PopupMenuItem<String?>(
                    value: null,
                    child: Text(l10n.krAllRegions),
                  ),
                  for (final r in controller.regions)
                    PopupMenuItem<String?>(value: r, child: Text(r)),
                ],
                child: _FilterChipBox(
                  icon: Icons.place_outlined,
                  label: controller.regionFilter ?? l10n.krAllRegions,
                ),
              ),
              if (places.length >= 2) ...[
                const SizedBox(width: 8),
                GestureDetector(
                  key: const ValueKey('kr-plan-route'),
                  onTap: () => showKrRouteSheet(context, places),
                  child: _FilterChipBox(
                    icon: Icons.alt_route,
                    label: l10n.krRouteButton,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _FilterChipBox extends StatelessWidget {
  const _FilterChipBox({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.accent),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: AppColors.textPrimary),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(color: AppColors.textPrimary)),
      ],
    ),
  );
}

/// 地点详情：名称、所属剧和集数、地址（可复制）、三个导航入口。
Future<void> showKrPlaceSheet(
  BuildContext context,
  KrPlace place, {
  KrAddToPlan? onAddToPlan,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => KrPlaceSheet(place: place, onAddToPlan: onAddToPlan),
  );
}

class KrPlaceSheet extends StatelessWidget {
  const KrPlaceSheet({required this.place, this.onAddToPlan, super.key});
  final KrPlace place;
  final KrAddToPlan? onAddToPlan;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final spot = place.first;
    final address = spot.addressKo;
    // NAVER / Kakao 用韩文名更容易搜到。
    final navName = spot.nameKo.isNotEmpty ? spot.nameKo : place.name;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              place.name,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            if (spot.nameKo.isNotEmpty || spot.nameEn.isNotEmpty)
              Text(
                [
                  spot.nameKo,
                  spot.nameEn,
                ].where((e) => e.isNotEmpty).join(' · '),
              ),
            if (spot.area.isNotEmpty) Text(spot.area),
            const SizedBox(height: 8),
            for (final scene in place.scenes)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  [
                    scene.dramaTitle,
                    if (scene.episodeNumber != null)
                      l10n.kdramaEpisodeShort(scene.episodeNumber!),
                    if (scene.sceneTitle.isNotEmpty) scene.sceneTitle,
                  ].where((e) => e.isNotEmpty).join(' · '),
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
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  key: const ValueKey('kr-nav-naver'),
                  onPressed: () => openNaver(place.position, navName),
                  child: Text(l10n.krNavNaver),
                ),
                FilledButton(
                  key: const ValueKey('kr-nav-kakao'),
                  onPressed: () => openKakao(place.position, navName),
                  child: Text(l10n.krNavKakao),
                ),
                OutlinedButton(
                  key: const ValueKey('kr-nav-google'),
                  onPressed: () => openGoogleWalk(place.position),
                  child: Text(l10n.krNavGoogle),
                ),
              ],
            ),
            if (onAddToPlan != null) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                key: const ValueKey('kr-add-to-plan'),
                icon: const Icon(Icons.playlist_add),
                label: Text(l10n.krAddToPlan),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final navigator = Navigator.of(context);
                  final ok = await onAddToPlan!(place);
                  navigator.pop();
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        ok ? l10n.krAddedToPlan : l10n.krAddToPlanFailed,
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 路线：按直线距离排好顺序的地点列表，一键在 Google 地图打开整条路线，
/// 也可以单独导航到第一站。
Future<void> showKrRouteSheet(BuildContext context, List<KrPlace> places) {
  final ordered = orderByNearest<KrPlace>(places, (p) => p.position);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => KrRouteSheet(ordered: ordered),
  );
}

class KrRouteSheet extends StatelessWidget {
  const KrRouteSheet({required this.ordered, super.key});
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
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (var i = 0; i < ordered.length; i++)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        radius: 12,
                        child: Text('${i + 1}'),
                      ),
                      title: Text(ordered[i].name),
                      subtitle: Text(ordered[i].dramaTitles.join(' · ')),
                    ),
                ],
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
