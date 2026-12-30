import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../l10n/app_localizations.dart';
import '../plan/pilgrimage_models.dart';

class MapPointMarker extends StatelessWidget {
  const MapPointMarker({
    required this.selected,
    required this.status,
    required this.onTap,
    this.sequenceNumber,
    this.color,
    this.tooltip,
    super.key,
  });

  final String? tooltip;
  final bool selected;
  final VisitStatus status;
  final VoidCallback onTap;
  final int? sequenceNumber;

  /// Work colour used when several works share the map; null keeps the theme
  /// accent.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final markerColors = switch (status) {
      VisitStatus.current => (color ?? AppColors.accent, Colors.white),
      VisitStatus.completed => (
        AppColors.surfaceMuted,
        AppColors.textSecondary,
      ),
      VisitStatus.pending => (AppColors.surface, color ?? AppColors.accentDark),
    };

    if (sequenceNumber != null) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: markerColors.$1,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? AppColors.warning : Colors.white,
              width: selected ? 3 : 2,
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Text(
            '$sequenceNumber',
            style: TextStyle(
              color: markerColors.$2,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );
    }

    return IconButton(
      tooltip: tooltip ?? AppLocalizations.of(context)!.tooltipPoint,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: markerColors.$1,
        foregroundColor: markerColors.$2,
        side: BorderSide(
          color: selected
              ? AppColors.warning
              : (status == VisitStatus.pending && color != null
                    ? color!
                    : AppColors.border),
          width: selected ? 2 : 1,
        ),
      ),
      icon: Icon(
        status == VisitStatus.completed ? Icons.check : Icons.place,
        size: 24,
      ),
    );
  }
}
