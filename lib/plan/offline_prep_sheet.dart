import 'dart:async';

import '../settings/extra_prefs.dart';
import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../data/pilgrimage_repository.dart';
import '../l10n/app_localizations.dart';
import '../map/offline_tile_cache.dart';
import '../map/route_leg_cache.dart';
import '../map/valhalla_route_client.dart';
import 'offline_prep.dart';
import 'pilgrimage_models.dart';
import 'pilgrimage_plan_controller.dart';
import 'plan_group_utils.dart';

/// One row per ordered group: what it still needs to work offline, and a
/// button that downloads it.
class OfflinePrepSheet extends StatefulWidget {
  const OfflinePrepSheet({
    required this.controller,
    required this.settings,
    required this.repository,
    this.legCache,
    this.routeClient,
    super.key,
  });

  final PilgrimagePlanController controller;
  final AppSettings settings;
  final PilgrimageRepository repository;
  final RouteLegCache? legCache;
  final ValhallaRouteClient? routeClient;

  static Future<void> show(
    BuildContext context, {
    required PilgrimagePlanController controller,
    required AppSettings settings,
    required PilgrimageRepository repository,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.8,
        child: OfflinePrepSheet(
          controller: controller,
          settings: settings,
          repository: repository,
        ),
      ),
    );
  }

  @override
  State<OfflinePrepSheet> createState() => _OfflinePrepSheetState();
}

class _OfflinePrepSheetState extends State<OfflinePrepSheet> {
  late final RouteLegCache _legs = widget.legCache ?? RouteLegCache.instance;
  late final ValhallaRouteClient _client =
      widget.routeClient ??
      ValhallaRouteClient(
        language: valhallaLanguageFor(Localizations.localeOf(context)),
      );
  String? _runningGroupId;
  OfflinePrepProgress? _progress;
  bool _cancelled = false;
  final Map<String, OfflinePrepResult> _results = {};

  @override
  void initState() {
    super.initState();
    _legs.addListener(_refresh);
    widget.controller.addListener(_refresh);
    unawaited(_legs.ensureLoaded());
  }

  @override
  void dispose() {
    _cancelled = true;
    _legs.removeListener(_refresh);
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _prepare(List<PlanGroupBucket> groups, int index) async {
    if (_runningGroupId != null) return;
    final group = groups[index];
    setState(() {
      _runningGroupId = group.id;
      _progress = null;
    });
    try {
      final result = await prepareGroupOffline(
        plan: widget.controller.plan,
        groups: groups,
        groupIndex: index,
        settings: widget.settings,
        repository: widget.repository,
        onPlanUpdated: widget.controller.replacePlan,
        routeClient: _client,
        legCache: _legs,
        isCancelled: () => _cancelled,
        onProgress: (progress) {
          if (mounted) setState(() => _progress = progress);
        },
      );
      if (mounted) setState(() => _results[group.id] = result);
    } finally {
      if (mounted) {
        setState(() {
          _runningGroupId = null;
          _progress = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final groups = planGroupBuckets(
      context,
      widget.controller.plan,
      widget.controller.completedPointIds,
    );
    final statuses = offlineStatusesFor(
      groups: groups,
      legCache: _legs,
      settings: widget.settings,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Text(
          l10n.offlinePrepTitle,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          l10n.offlinePrepIntro(Uri.parse(ExtraPrefs.instance.valhallaUrlOrDefault).host),
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 12),
        if (statuses.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(l10n.offlinePrepNoGroups, textAlign: TextAlign.center),
          ),
        for (final status in statuses)
          _GroupRow(
            key: ValueKey('offline-prep-${status.group.id}'),
            status: status,
            running: _runningGroupId == status.group.id,
            busy: _runningGroupId != null,
            progress: _runningGroupId == status.group.id ? _progress : null,
            result: _results[status.group.id],
            onPrepare: () => _prepare(groups, groups.indexOf(status.group)),
          ),
      ],
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({
    required this.status,
    required this.running,
    required this.busy,
    required this.progress,
    required this.result,
    required this.onPrepare,
    super.key,
  });

  final GroupOfflineStatus status;
  final bool running;
  final bool busy;
  final OfflinePrepProgress? progress;
  final OfflinePrepResult? result;
  final VoidCallback onPrepare;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final lines = <String>[
      status.referencesMissing == 0
          ? l10n.offlinePrepRefsReady
          : l10n.offlinePrepRefsMissing(status.referencesMissing),
      if (!status.routesSupported)
        l10n.offlinePrepRoutesUnsupported
      else if (status.legsTotal == 0)
        l10n.offlinePrepRoutesNone
      else if (status.legsMissing == 0)
        l10n.offlinePrepRoutesReady
      else
        l10n.offlinePrepRoutesMissing(status.legsMissing, status.legsTotal),
      switch (status.mapState) {
        OfflineMapState.notAllowed => l10n.offlinePrepMapNotAllowed,
        OfflineMapState.tooLarge => l10n.offlinePrepMapTooLarge,
        OfflineMapState.available => l10n.offlinePrepMapTiles(
          status.tiles,
          formatCacheSize(status.estimatedMapBytes),
        ),
      },
    ];
    final result = this.result;
    final progress = this.progress;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  status.ready ? Icons.offline_pin : Icons.cloud_download,
                  color: status.ready ? Colors.green : AppColors.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    status.group.name,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                FilledButton.tonal(
                  key: const ValueKey('offline-prep-run'),
                  onPressed: busy ? null : onPrepare,
                  child: running
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l10n.offlinePrepRun),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final line in lines)
              Text(
                line,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
              ),
            if (progress != null) ...[
              const SizedBox(height: 6),
              Text(switch (progress.step) {
                OfflinePrepStep.references => l10n.offlinePrepStepRefs(
                  progress.done,
                  progress.total,
                ),
                OfflinePrepStep.routes => l10n.offlinePrepStepRoutes,
                OfflinePrepStep.map => l10n.offlinePrepStepMap(
                  progress.done,
                  progress.total,
                ),
              }, style: const TextStyle(fontSize: 13)),
            ],
            if (result != null && progress == null) ...[
              const SizedBox(height: 6),
              Text(
                result.complete
                    ? l10n.offlinePrepDone
                    : l10n.offlinePrepPartial,
                key: const ValueKey('offline-prep-result'),
                style: TextStyle(
                  fontSize: 13,
                  color: result.complete ? Colors.green : Colors.orange,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
