import 'package:anitrip/account/account_controller.dart';
import 'package:anitrip/account/account_screen.dart';
import 'package:anitrip/account/session_store.dart';
import 'package:anitrip/account/supabase_api.dart';
import 'package:anitrip/data/local_json_store.dart';
import 'package:anitrip/data/sample_pilgrimage_repository.dart';
import 'package:anitrip/favorites/favorites_screen.dart';
import 'package:anitrip/favorites/favorites_store.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:anitrip/plan/pilgrimage_models.dart';
import 'package:anitrip/plan/pilgrimage_plan_controller.dart';
import 'package:anitrip/submissions/submission_store.dart';
import 'package:anitrip/submissions/submit_spot_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

Widget _app(Widget home) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('zh'),
  home: home,
);

void main() {
  testWidgets('favorites list, open and swipe away', (tester) async {
    final store = FavoritesStore(store: MemoryJsonStore());
    await store.togglePoint(
      FavoritePoint(
        pointId: 'p1',
        name: '宇治桥',
        workTitle: '吹响吧！上低音号',
        position: const LatLng(34.89, 135.80),
        addedAt: DateTime(2026),
      ),
    );
    FavoritePoint? opened;
    await tester.pumpWidget(
      _app(FavoritesScreen(store: store, onOpenPoint: (p) => opened = p)),
    );
    await tester.pumpAndSettle();
    expect(find.text('还没有收藏作品。在探索页点作品封面上的 ♡ 收藏。'), findsOneWidget);
    await tester.tap(find.text('地点 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('宇治桥'));
    expect(opened?.pointId, 'p1');
    await tester.drag(find.text('宇治桥'), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(store.hasPoint('p1'), isFalse);
  });

  testWidgets('unconfigured account says so; submissions still open', (
    tester,
  ) async {
    final account = AccountController(
      api: SupabaseApi(const BackendConfig(url: '', anonKey: '')),
      sessionStore: MemorySessionStore(),
      legacyStore: MemoryJsonStore(),
      installMarkerStore: MemoryJsonStore('1'),
      favorites: FavoritesStore(store: MemoryJsonStore()),
    );
    final controller = PilgrimagePlanController(plan: samplePilgrimagePlan);
    await tester.pumpWidget(
      _app(
        AccountScreen(
          controller: controller,
          settings: const AppSettings(),
          account: account,
          submissions: SubmissionStore(
            store: MemoryJsonStore(),
            account: account,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey('account-not-configured')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('account-my-submissions')),
      findsOneWidget,
    );
  });

  testWidgets('a submission needs a name and a work, then is queued', (
    tester,
  ) async {
    final account = AccountController(
      api: SupabaseApi(const BackendConfig(url: '', anonKey: '')),
      sessionStore: MemorySessionStore(),
      legacyStore: MemoryJsonStore(),
      installMarkerStore: MemoryJsonStore('1'),
      favorites: FavoritesStore(store: MemoryJsonStore()),
    );
    final store = SubmissionStore(store: MemoryJsonStore(), account: account);
    await tester.pumpWidget(
      _app(
        SubmitSpotScreen(
          settings: const AppSettings(
            mapTileProvider: MapTileProvider.openStreetMap,
          ),
          works: samplePilgrimagePlan.works,
          initialPosition: const LatLng(34.89, 135.80),
          store: store,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('submit-send')));
    await tester.pump();
    expect(find.text('必填'), findsNWidgets(2));

    await tester.enterText(find.byKey(const ValueKey('submit-name')), '新地点');
    await tester.tap(find.byType(ActionChip).first);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('submit-send')));
    await tester.pumpAndSettle();
    expect(store.items.single.name, '新地点');
    expect(
      store.items.single.workTitle,
      samplePilgrimagePlan.works.first.title,
    );
    expect(store.items.single.status, SubmissionStatus.queued);
    expect(store.items.single.position.latitude, closeTo(34.89, 1e-6));
  });
}
