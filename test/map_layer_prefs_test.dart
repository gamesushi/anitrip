import 'package:anitrip/map/map_layer_prefs.dart';
import 'package:anitrip/map/map_layers_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Memory implements MapLayerPrefsStore {
  String? value;
  bool fail = false;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String contents) async {
    if (fail) throw StateError('disk full');
    value = contents;
  }
}

void main() {
  test('switches survive a save and load', () async {
    final store = _Memory();
    expect(await loadMapLayerPrefs(store), const MapLayerPrefs());
    const prefs = MapLayerPrefs(
      thumbnails: true,
      routes: true,
      hideCompleted: true,
      gpsTrack: false,
    );
    await saveMapLayerPrefs(prefs, store);
    expect(await loadMapLayerPrefs(store), prefs);
  });

  test('a damaged file or value falls back to the defaults', () async {
    final store = _Memory()..value = '{not json';
    expect(await loadMapLayerPrefs(store), const MapLayerPrefs());
    store.value = '{"routes": true, "thumbnails": "yes"}';
    expect(await loadMapLayerPrefs(store), const MapLayerPrefs(routes: true));
  });

  test('a failed save does not throw', () async {
    final store = _Memory()..fail = true;
    await saveMapLayerPrefs(const MapLayerPrefs(routes: true), store);
    expect(store.value, isNull);
  });

  testWidgets('the panel flips a switch and shows the new value', (
    tester,
  ) async {
    var routes = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showMapLayersPanel(
              context,
              title: 'Layers',
              buildToggles: () => [
                MapLayerToggle(
                  id: 'routes',
                  label: 'Routes',
                  icon: Icons.route,
                  value: routes,
                  onChanged: (v) => routes = v,
                ),
              ],
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('map-layer-toggle-routes'));
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    await tester.tap(toggle);
    await tester.pump();
    expect(routes, isTrue);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
  });
}
