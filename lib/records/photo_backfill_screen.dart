import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

import '../app_theme.dart';
import '../camera_reference/camera_storage_stub.dart'
    if (dart.library.io) '../camera_reference/camera_storage_io.dart'
    as camera_storage;
import '../camera_reference/gallery_capture_time_stub.dart'
    if (dart.library.io) '../camera_reference/gallery_capture_time_io.dart';
import '../l10n/app_localizations.dart';
import '../plan/pilgrimage_models.dart';
import '../plan/pilgrimage_plan_controller.dart';
import 'photo_backfill.dart';
import 'photo_exif_location_stub.dart'
    if (dart.library.io) 'photo_exif_location_io.dart'
    as exif_location;
import 'visit_record_photo_stub.dart'
    if (dart.library.io) 'visit_record_photo_io.dart';

typedef PhotoPicker = Future<List<String>> Function();

Future<List<String>> _pickFromGallery() async {
  // A quality below 100 makes iOS hand back a JPEG (not HEIC) with its
  // metadata, so the location can be read.
  final picked = await ImagePicker().pickMultiImage(imageQuality: 95);
  return [for (final file in picked) file.path];
}

/// Check in at several points at once from photos taken earlier. Each
/// photo's EXIF location picks the nearest point; the user can change or
/// skip any of them before saving.
class PhotoBackfillScreen extends StatefulWidget {
  const PhotoBackfillScreen({
    required this.controller,
    this.pickPhotos = _pickFromGallery,
    this.readLocation = exif_location.readPhotoLocation,
    this.readCaptureTime = readGalleryCaptureTime,
    this.copyPhoto = camera_storage.copyVisitRecordPhoto,
    super.key,
  });

  final PilgrimagePlanController controller;
  final PhotoPicker pickPhotos;
  final Future<LatLng?> Function(String path) readLocation;
  final Future<DateTime?> Function(String path) readCaptureTime;
  final Future<String> Function(String path) copyPhoto;

  @override
  State<PhotoBackfillScreen> createState() => _PhotoBackfillScreenState();
}

class _PhotoBackfillScreenState extends State<PhotoBackfillScreen> {
  List<BackfillItem> _items = const [];
  bool _reading = false;
  bool _saving = false;
  bool _markComplete = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_pick());
    });
  }

  Future<void> _pick() async {
    final paths = await widget.pickPhotos();
    if (!mounted || paths.isEmpty) return;
    setState(() => _reading = true);
    final points = widget.controller.points;
    final items = <BackfillItem>[];
    for (final path in paths) {
      final location = await widget.readLocation(path);
      final time = await widget.readCaptureTime(path);
      items.add(
        BackfillItem(
          path: path,
          location: location,
          capturedAt: time,
          match: location == null ? null : nearestPoint(location, points),
        ),
      );
    }
    if (!mounted) return;
    setState(() {
      _items = [..._items, ...items];
      _reading = false;
    });
  }

  Future<void> _choosePoint(BackfillItem item) async {
    final l10n = AppLocalizations.of(context)!;
    final points = pointsForPicker(widget.controller.points, item.location);
    final chosen = await showModalBottomSheet<PilgrimagePoint>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => FractionallySizedBox(
        heightFactor: 0.7,
        child: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                l10n.backfillChoosePoint,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            for (final point in points)
              ListTile(
                title: Text(point.name),
                subtitle: Text(point.work.title),
                trailing: point.id == item.point?.id
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.of(context).pop(point),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      item.point = chosen;
      item.selected = true;
    });
  }

  Future<void> _save() async {
    final ready = _items.where((i) => i.ready).toList(growable: false);
    if (ready.isEmpty || _saving) return;
    final l10n = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    var saved = 0;
    for (final item in ready) {
      final point = item.point!;
      try {
        final photoPath = await widget.copyPhoto(item.path);
        final record = await widget.controller.createVisitRecord(
          point: point,
          photoPath: photoPath,
          referenceImagePath: point.referenceFullImagePath,
          referenceImageUrl: point.referenceFullImagePath == null
              ? point.referenceImageUrl
              : null,
          referenceMode: 'backfill',
          capturedAt: item.capturedAt,
        );
        if (record == null) continue;
        saved++;
        if (_markComplete &&
            widget.controller.statusFor(point) != VisitStatus.completed) {
          widget.controller.completePoint(point);
        }
      } catch (_) {
        // Skip this photo; the others are still saved.
      }
    }
    if (!mounted) return;
    setState(() => _saving = false);
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.backfillSaved(saved, ready.length))),
    );
    if (saved > 0) navigator.pop(saved);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ready = _items.where((i) => i.ready).length;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.backfillTitle),
        actions: [
          IconButton(
            tooltip: l10n.backfillAddPhotos,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            onPressed: _reading || _saving ? null : _pick,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          Text(
            l10n.backfillIntro,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.backfillMarkComplete),
            value: _markComplete,
            onChanged: (v) => setState(() => _markComplete = v),
          ),
          if (_reading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (!_reading && _items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: FilledButton.tonalIcon(
                onPressed: _pick,
                icon: const Icon(Icons.photo_library_outlined),
                label: Text(l10n.backfillAddPhotos),
              ),
            ),
          for (final item in _items)
            _BackfillRow(
              key: ValueKey('backfill-${item.path}'),
              item: item,
              onToggle: (v) => setState(() => item.selected = v),
              onChoosePoint: () => _choosePoint(item),
            ),
        ],
      ),
      bottomNavigationBar: _items.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  key: const ValueKey('backfill-save'),
                  onPressed: ready == 0 || _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l10n.backfillSave(ready)),
                ),
              ),
            ),
    );
  }
}

class _BackfillRow extends StatelessWidget {
  const _BackfillRow({
    required this.item,
    required this.onToggle,
    required this.onChoosePoint,
    super.key,
  });

  final BackfillItem item;
  final ValueChanged<bool> onToggle;
  final VoidCallback onChoosePoint;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final point = item.point;
    final match = item.match;
    final String detail;
    if (point != null && match != null && match.point.id == point.id) {
      detail = l10n.backfillMatched(match.meters.round());
    } else if (point != null) {
      detail = l10n.backfillChosen;
    } else if (item.location == null) {
      detail = l10n.backfillNoLocation;
    } else {
      detail = l10n.backfillNoNearby;
    }
    final time = item.capturedAt;
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                width: 64,
                height: 64,
                child: VisitRecordPhoto(path: item.path),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: InkWell(
                onTap: onChoosePoint,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      point?.name ?? l10n.backfillChoosePoint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: point == null ? AppColors.accent : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    if (time != null)
                      Text(
                        MaterialLocalizations.of(context).formatShortDate(time),
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Checkbox(
              value: item.ready,
              onChanged: point == null ? null : (v) => onToggle(v ?? false),
            ),
          ],
        ),
      ),
    );
  }
}
