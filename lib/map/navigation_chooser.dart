import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../plan/pilgrimage_models.dart';
import '../plan/plan_group_utils.dart';
import 'in_app_navigation_screen.dart';

/// The stops from [point] to the end of its group, in plan order, leaving
/// out visited ones (except [point] itself). Empty when the point has no
/// group or is the group's only stop left.
List<PilgrimagePoint> groupStopsFrom(
  PilgrimagePoint point,
  PilgrimagePlan? plan,
) {
  final groupId = point.groupId;
  if (plan == null || groupId == null) return const [];
  final ordered = sortPointsByPlanOrder(
    plan.points.where((p) => p.groupId == groupId),
  );
  final start = ordered.indexWhere((p) => p.id == point.id);
  if (start < 0) return const [];
  final stops = [
    for (final p in ordered.skip(start))
      if (p.id == point.id || !plan.completedPointIds.contains(p.id)) p,
  ];
  return stops.length > 1 ? stops : const [];
}

/// Asks how to navigate to [point]: in the app, through its group in order
/// (when [plan] gives one), or with another map app.
Future<void> chooseNavigation(
  BuildContext context, {
  required PilgrimagePoint point,
  required AppSettings settings,
  required Future<void> Function() openExternal,
  PilgrimagePlan? plan,
  ValueChanged<PilgrimagePoint>? onArrive,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final groupStops = groupStopsFrom(point, plan);
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            key: const ValueKey('navigate-in-app'),
            leading: const Icon(Icons.directions_walk),
            title: Text(l10n.navSheetInApp),
            onTap: () => Navigator.of(context).pop('one'),
          ),
          if (groupStops.isNotEmpty)
            ListTile(
              key: const ValueKey('navigate-group'),
              leading: const Icon(Icons.route),
              title: Text(l10n.navSheetGroup(groupStops.length)),
              onTap: () => Navigator.of(context).pop('group'),
            ),
          ListTile(
            key: const ValueKey('navigate-external'),
            leading: const Icon(Icons.open_in_new),
            title: Text(l10n.navSheetExternal),
            onTap: () => Navigator.of(context).pop('external'),
          ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'external') {
    await openExternal();
    return;
  }
  await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => InAppNavigationScreen(
        point: point,
        stops: choice == 'group' ? groupStops : null,
        settings: settings,
        onArrive: onArrive,
        onOpenExternal: openExternal,
      ),
    ),
  );
}
