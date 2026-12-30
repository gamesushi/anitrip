import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../camera_reference/camerawesome_reference_screen.dart';
import '../data/user_reference_image_stub.dart'
    if (dart.library.io) '../data/user_reference_image_io.dart';
import '../l10n/app_localizations.dart';
import '../plan/pilgrimage_plan_controller.dart';
import '../plan/reference_image_status.dart';
import 'kr_plan_points.dart';
import 'kr_spots.dart';
import 'kr_spots_controller.dart';

/// Keep the selected scene (including non-featured scenes) attached to the
/// reference, plan point, camera and resulting visit record.
class KrSceneCamera extends StatefulWidget {
  const KrSceneCamera({
    required this.scene,
    required this.controller,
    this.prominent = false,
    super.key,
  });
  final KrSpot scene;
  final bool prominent;
  final PilgrimagePlanController controller;

  @override
  State<KrSceneCamera> createState() => _KrSceneCameraState();
}

class _KrSceneCameraState extends State<KrSceneCamera> {
  bool _busy = false;

  Future<void> _shoot() async {
    final controller = widget.controller;
    final plan = controller.plan;
    final l10n = AppLocalizations.of(context)!;
    final candidate = krPlaceToPoint(KrPlace([widget.scene]));
    var point = krSavedScene(plan, candidate) ?? candidate;
    setState(() => _busy = true);
    Uint8List? webReference;
    var error = l10n.krAddToPlanFailed;
    try {
      if (!plan.isKDrama || controller.repository == null) {
        throw StateError('No plan');
      }
      if (!hasAnyReferenceImage(point)) {
        error = l10n.msgSaveReferenceImageFailed;
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
        );
        if (picked == null || !mounted || controller.plan.id != plan.id) return;
        if (kIsWeb) {
          webReference = await picked.readAsBytes();
          if (webReference.isEmpty) throw StateError('Empty image');
        } else {
          final stored = await storeUserReferenceImage(
            sourcePath: picked.path,
            pointId: point.id,
          );
          if (stored == null) throw StateError('No image');
          if (!mounted || controller.plan.id != plan.id) return;
          point = point.copyWith(
            referenceImageUrl: null,
            referenceThumbnailPath: stored.thumbnailPath,
            referenceFullImagePath: stored.fullImagePath,
          );
          if (krSavedScene(controller.plan, point) != null) {
            await controller.updatePoint(point);
          }
        }
      }
      error = l10n.krAddToPlanFailed;
      if (!mounted || controller.plan.id != plan.id) return;
      final saved = await saveKrScene(controller, point);
      if (saved == null) throw StateError('Scene not saved');
      final settings = await controller.repository!.loadAppSettings();
      if (!mounted || controller.plan.id != plan.id) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CamerawesomeReferenceScreen(
            point: saved,
            initialReferenceBytes: webReference,
            controller: controller,
            settings: settings,
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final candidate = krPlaceToPoint(KrPlace([widget.scene]));
    final existing = krSavedScene(widget.controller.plan, candidate);
    final ready = hasAnyReferenceImage(existing ?? candidate);
    final key = ValueKey('kr-camera-${candidate.id}');
    final icon = Icon(
      ready ? Icons.photo_camera_outlined : Icons.add_photo_alternate_outlined,
      size: 18,
    );
    final label = Text(ready ? l10n.krMatchShot : l10n.krPickShot);
    if (widget.prominent) {
      return FilledButton.icon(
        key: key,
        onPressed: _busy ? null : _shoot,
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        icon: icon,
        label: label,
      );
    }
    return TextButton.icon(
      key: key,
      onPressed: _busy ? null : _shoot,
      icon: icon,
      label: label,
    );
  }
}
