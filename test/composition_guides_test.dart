import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anitrip/camera_reference/composition_guides.dart';
import 'package:anitrip/data/local_json_store.dart';
import 'package:anitrip/settings/extra_prefs.dart';

void main() {
  test('mode cycles off -> grid -> grid+diagonals -> off', () {
    var m = CompositionGuideMode.off;
    m = m.next;
    expect((m.showsGrid, m.showsDiagonals), (true, false));
    m = m.next;
    expect((m.showsGrid, m.showsDiagonals), (true, true));
    expect(m.next, CompositionGuideMode.off);
  });

  testWidgets('overlay draws only when a guide is on', (tester) async {
    compositionGuideMode.value = CompositionGuideMode.off;
    await tester.pumpWidget(
      const MaterialApp(
        home: SizedBox(
          width: 200,
          height: 100,
          child: CompositionGuideOverlay(),
        ),
      ),
    );
    const key = ValueKey('camera-composition-guides');
    expect(find.byKey(key), findsNothing);
    compositionGuideMode.value = CompositionGuideMode.grid;
    await tester.pump();
    expect(find.byKey(key), findsOneWidget);
    compositionGuideMode.value = CompositionGuideMode.off;
  });

  test('the guide mode is remembered across restarts', () async {
    final disk = MemoryJsonStore();
    await restoreCompositionGuide(ExtraPrefs(store: disk));
    compositionGuideMode.value = CompositionGuideMode.gridAndDiagonals;
    await Future<void>.delayed(Duration.zero);
    compositionGuideMode.value = CompositionGuideMode.off;
    await restoreCompositionGuide(
      ExtraPrefs(store: MemoryJsonStore(disk.value)),
    );
    expect(compositionGuideMode.value, CompositionGuideMode.gridAndDiagonals);
    compositionGuideMode.value = CompositionGuideMode.off;
  });
}
