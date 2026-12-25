import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_driver/driver_extension.dart';
import 'package:image/image.dart' as img;
import 'package:anitrip/camera_reference/photo_location_widgets.dart';
import 'package:anitrip/camera_reference/visit_record_confirmation_screen.dart';
import 'package:anitrip/data/sample_pilgrimage_repository.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:anitrip/plan/pilgrimage_plan_controller.dart';
import 'package:anitrip/records/photo_exif_location_io.dart';
import 'package:anitrip/settings/extra_prefs.dart';

/// The iOS Simulator has no camera, so this stands in for the shutter: it
/// makes a JPEG like the camera's and runs the real flow from there (first
/// capture question, real location, confirm page, save).
///
/// Driver commands: `photoPath` returns the last photo's path, `photoGps`
/// the location read back from its EXIF, `resetPrefs` forgets the answer.
String? _lastPhoto;

void main() {
  enableFlutterDriverExtension(
    handler: (message) async {
      switch (message) {
        case 'photoPath':
          return _lastPhoto ?? '';
        case 'photoGps':
          final path = _lastPhoto;
          if (path == null) return 'none';
          final at = await readPhotoLocation(path);
          return at == null
              ? 'none'
              : jsonEncode({'lat': at.latitude, 'lng': at.longitude});
        case 'resetPrefs':
          await ExtraPrefs.instance.ensureLoaded();
          await ExtraPrefs.instance.setPhotoLocationStrategy(0);
          return 'ok';
      }
      return 'unknown';
    },
  );
  runApp(const _Harness());
}

class _Harness extends StatelessWidget {
  const _Harness();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: const _ShootPage(),
    );
  }
}

class _ShootPage extends StatefulWidget {
  const _ShootPage();

  @override
  State<_ShootPage> createState() => _ShootPageState();
}

class _ShootPageState extends State<_ShootPage> {
  final _repository = SamplePilgrimageRepository(visitRecords: const []);
  PilgrimagePlanController? _controller;

  Future<void> _shoot() async {
    final plan = await _repository.loadActivePlan();
    final controller = _controller ??= PilgrimagePlanController(
      plan: plan,
      visitRepository: _repository,
    );
    final image = img.Image(width: 640, height: 480);
    img.fill(image, color: img.ColorRgb8(70, 130, 200));
    final file = File(
      '${Directory.systemTemp.path}/sim_shot_'
      '${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
    await file.writeAsBytes(img.encodeJpg(image));
    _lastPhoto = file.path;
    if (!mounted) return;
    final strategy = await photoLocationStrategyForCapture(context);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VisitRecordConfirmationScreen(
          point: plan.points.first,
          controller: controller,
          photoPath: file.path,
          referenceMode: '叠加',
          photoLocationStrategy: strategy,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('拍照写位置测试')),
      body: Center(
        child: FilledButton.icon(
          key: const ValueKey('sim-shutter'),
          onPressed: _shoot,
          icon: const Icon(Icons.camera_alt_outlined),
          label: const Text('模拟按快门'),
        ),
      ),
    );
  }
}
