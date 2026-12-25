import 'package:anitrip/data/sample_pilgrimage_repository.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:anitrip/plan/pilgrimage_models.dart';
import 'package:anitrip/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the data-source page opens and checks the route address', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1206, 2622);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: SettingsScreen(
          settings: const AppSettings(),
          repository: SamplePilgrimageRepository(),
          onChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('数据源设置'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final field = find.byKey(const ValueKey('routing-service-url'));
    await tester.scrollUntilVisible(field, 300);
    await tester.enterText(field, 'ftp://bad');
    await tester.tap(find.byKey(const ValueKey('routing-service-save')));
    await tester.pump();
    expect(find.text('请输入以 http:// 或 https:// 开头的完整地址'), findsOneWidget);
  });
}
