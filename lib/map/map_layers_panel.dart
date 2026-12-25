import 'package:flutter/material.dart';

import '../app_theme.dart';

/// One switch in the map's layers panel.
class MapLayerToggle {
  const MapLayerToggle({
    required this.id,
    required this.label,
    required this.icon,
    required this.value,
    required this.onChanged,
    this.description,
  });

  /// Stable id, used for the switch key (`map-layer-toggle-<id>`).
  final String id;
  final String label;
  final IconData icon;
  final bool value;
  final String? description;
  final ValueChanged<bool> onChanged;
}

/// Opens the layers panel as a bottom sheet. [buildToggles] is called on
/// every rebuild, so the switches show the live values.
Future<void> showMapLayersPanel(
  BuildContext context, {
  required String title,
  required List<MapLayerToggle> Function() buildToggles,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setSheetState) => MapLayersPanel(
        title: title,
        toggles: [
          for (final toggle in buildToggles())
            MapLayerToggle(
              id: toggle.id,
              label: toggle.label,
              icon: toggle.icon,
              value: toggle.value,
              description: toggle.description,
              onChanged: (value) {
                toggle.onChanged(value);
                setSheetState(() {});
              },
            ),
        ],
      ),
    ),
  );
}

class MapLayersPanel extends StatelessWidget {
  const MapLayersPanel({required this.title, required this.toggles, super.key});

  final String title;
  final List<MapLayerToggle> toggles;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          for (final toggle in toggles)
            SwitchListTile(
              key: ValueKey('map-layer-toggle-${toggle.id}'),
              secondary: Icon(toggle.icon, color: AppColors.textSecondary),
              title: Text(toggle.label),
              subtitle: toggle.description == null
                  ? null
                  : Text(toggle.description!),
              value: toggle.value,
              onChanged: toggle.onChanged,
            ),
        ],
      ),
    );
  }
}
