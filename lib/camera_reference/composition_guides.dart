import 'package:flutter/material.dart';

import '../settings/extra_prefs.dart';

/// Which composition lines the camera shows over the preview.
enum CompositionGuideMode {
  off,
  grid,
  gridAndDiagonals;

  CompositionGuideMode get next =>
      CompositionGuideMode.values[(index + 1) %
          CompositionGuideMode.values.length];

  bool get showsGrid => this != off;
  bool get showsDiagonals => this == gridAndDiagonals;
}

/// Current guide mode, shared by every camera layout. Call
/// [restoreCompositionGuide] once at start-up to load and remember it.
final ValueNotifier<CompositionGuideMode> compositionGuideMode = ValueNotifier(
  CompositionGuideMode.off,
);

VoidCallback? _saveGuide;

/// Loads the last guide mode from [prefs] and saves every later change.
Future<void> restoreCompositionGuide([ExtraPrefs? prefs]) async {
  final store = prefs ?? ExtraPrefs.instance;
  await store.ensureLoaded();
  final index = store.compositionGuide;
  compositionGuideMode.value = index < CompositionGuideMode.values.length
      ? CompositionGuideMode.values[index]
      : CompositionGuideMode.off;
  final previous = _saveGuide;
  if (previous != null) compositionGuideMode.removeListener(previous);
  void save() => store.setCompositionGuide(compositionGuideMode.value.index);
  _saveGuide = save;
  compositionGuideMode.addListener(save);
}

/// Draws the guides over its parent; never takes touches.
class CompositionGuideOverlay extends StatelessWidget {
  const CompositionGuideOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ValueListenableBuilder<CompositionGuideMode>(
        valueListenable: compositionGuideMode,
        builder: (context, mode, _) {
          if (mode == CompositionGuideMode.off) return const SizedBox.expand();
          return CustomPaint(
            key: const ValueKey('camera-composition-guides'),
            size: Size.infinite,
            painter: CompositionGuidePainter(
              grid: mode.showsGrid,
              diagonals: mode.showsDiagonals,
            ),
          );
        },
      ),
    );
  }
}

class CompositionGuidePainter extends CustomPainter {
  const CompositionGuidePainter({required this.grid, required this.diagonals});

  final bool grid;
  final bool diagonals;

  @override
  void paint(Canvas canvas, Size size) {
    // A soft dark line under the white one keeps the guides visible on
    // bright skies and snow.
    final shadow = Paint()
      ..color = const Color(0x55000000)
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke;
    final line = Paint()
      ..color = const Color(0xCCFFFFFF)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;

    void draw(Offset a, Offset b) {
      canvas.drawLine(a, b, shadow);
      canvas.drawLine(a, b, line);
    }

    if (grid) {
      for (var i = 1; i <= 2; i++) {
        final x = size.width * i / 3;
        final y = size.height * i / 3;
        draw(Offset(x, 0), Offset(x, size.height));
        draw(Offset(0, y), Offset(size.width, y));
      }
    }
    if (diagonals) {
      draw(Offset.zero, Offset(size.width, size.height));
      draw(Offset(size.width, 0), Offset(0, size.height));
    }
  }

  @override
  bool shouldRepaint(CompositionGuidePainter old) =>
      old.grid != grid || old.diagonals != diagonals;
}
