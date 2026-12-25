import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

import '../app_theme.dart';
import '../camera_reference/camera_storage_stub.dart'
    if (dart.library.io) '../camera_reference/camera_storage_io.dart'
    as camera_storage;
import '../l10n/app_localizations.dart';
import '../map/map_scale_bar.dart';
import '../map/map_tile_config.dart';
import '../plan/pilgrimage_models.dart';
import '../records/visit_record_photo_stub.dart'
    if (dart.library.io) '../records/visit_record_photo_io.dart';
import 'submission_store.dart';

/// Form for proposing a spot that is not on the map yet: what it is, which
/// work, where (drag the map under the pin), and an optional photo.
class SubmitSpotScreen extends StatefulWidget {
  const SubmitSpotScreen({
    required this.settings,
    required this.works,
    required this.initialPosition,
    this.store,
    this.pickPhoto,
    this.copyPhoto = camera_storage.copyVisitRecordPhoto,
    super.key,
  });

  final AppSettings settings;

  /// Works the user already has, offered as quick choices.
  final List<PilgrimageWork> works;
  final LatLng initialPosition;
  final SubmissionStore? store;
  final Future<String?> Function()? pickPhoto;
  final Future<String> Function(String path) copyPhoto;

  @override
  State<SubmitSpotScreen> createState() => _SubmitSpotScreenState();
}

class _SubmitSpotScreenState extends State<SubmitSpotScreen> {
  late final SubmissionStore _store = widget.store ?? SubmissionStore.instance;
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _work = TextEditingController();
  final _episode = TextEditingController();
  final _note = TextEditingController();
  final _map = MapController();
  late LatLng _position = widget.initialPosition;
  int? _bangumiId;
  String? _photo;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _work.dispose();
    _episode.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _choosePhoto() async {
    final picker =
        widget.pickPhoto ??
        () async => (await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 2048,
          imageQuality: 85,
        ))?.path;
    final path = await picker();
    if (path != null && mounted) setState(() => _photo = path);
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false) || _saving) return;
    final l10n = AppLocalizations.of(context)!;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    String? photo;
    try {
      if (_photo != null) photo = await widget.copyPhoto(_photo!);
    } catch (_) {
      photo = null;
    }
    String? text(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    await _store.add(
      Submission(
        id: newSubmissionId(),
        name: _name.text.trim(),
        workTitle: _work.text.trim(),
        bangumiId: _bangumiId,
        position: _position,
        episode: text(_episode),
        note: text(_note),
        photoPath: photo,
        createdAt: DateTime.now(),
      ),
    );
    final sent = await _store.sendQueued();
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text(sent > 0 ? l10n.submitSent : l10n.submitQueued)),
    );
    navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    String? required(String? v) =>
        (v == null || v.trim().isEmpty) ? l10n.submitRequired : null;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(l10n.submitTitle)),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
          children: [
            Text(
              l10n.submitIntro,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            TextFormField(
              key: const ValueKey('submit-name'),
              controller: _name,
              validator: required,
              maxLength: 60,
              decoration: InputDecoration(
                labelText: l10n.submitName,
                border: const OutlineInputBorder(),
              ),
            ),
            TextFormField(
              key: const ValueKey('submit-work'),
              controller: _work,
              validator: required,
              maxLength: 80,
              onChanged: (_) => _bangumiId = null,
              decoration: InputDecoration(
                labelText: l10n.submitWork,
                border: const OutlineInputBorder(),
              ),
            ),
            if (widget.works.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final work in widget.works.take(8))
                    ActionChip(
                      label: Text(work.title),
                      onPressed: () => setState(() {
                        _work.text = work.title;
                        _bangumiId = work.bangumiId;
                      }),
                    ),
                ],
              ),
            const SizedBox(height: 16),
            Text(
              l10n.submitLocation,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 220,
                child: Stack(
                  children: [
                    FlutterMap(
                      mapController: _map,
                      options: MapOptions(
                        initialCenter: widget.initialPosition,
                        initialZoom: 17,
                        maxZoom: 21,
                        interactionOptions: const InteractionOptions(
                          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                        ),
                        onPositionChanged: (camera, _) =>
                            setState(() => _position = camera.center),
                      ),
                      children: [
                        configuredMapTileLayer(widget.settings),
                        const MapScaleBar(),
                      ],
                    ),
                    const IgnorePointer(
                      child: Center(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: 36),
                          child: Icon(
                            Icons.location_on,
                            size: 40,
                            color: Colors.redAccent,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${l10n.submitDragHint}  '
                '${_position.latitude.toStringAsFixed(5)}, '
                '${_position.longitude.toStringAsFixed(5)}',
                key: const ValueKey('submit-coordinates'),
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _episode,
              maxLength: 40,
              decoration: InputDecoration(
                labelText: l10n.submitEpisode,
                border: const OutlineInputBorder(),
              ),
            ),
            TextFormField(
              controller: _note,
              maxLength: 300,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: l10n.submitNote,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _choosePhoto,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(
                _photo == null ? l10n.submitAddPhoto : l10n.submitChangePhoto,
              ),
            ),
            if (_photo != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    height: 160,
                    child: VisitRecordPhoto(path: _photo),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              l10n.submitLicense,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            key: const ValueKey('submit-send'),
            onPressed: _saving ? null : _submit,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.submitSend),
          ),
        ),
      ),
    );
  }
}
