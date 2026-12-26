import 'dart:io';

import 'package:anitrip/l10n/app_localizations.dart';
import 'package:anitrip/settings/data_sources_text.dart';
import 'package:anitrip/settings/legal_document_screen.dart';
import 'package:anitrip/settings/legal_documents.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('中英文都包含 TMDB 要求的声明、数据集来源和删除联系方式', () {
    for (final text in [DataSourcesText.zh, DataSourcesText.en]) {
      expect(text, contains('TMDB'));
      expect(text, contains('data.go.kr/data/15111405'));
      expect(text, contains('OpenStreetMap'));
      expect(text, contains('mailto:'));
    }
    expect(DataSourcesText.en, contains('not endorsed or certified by TMDB'));
    expect(DataSourcesText.zh, contains('未经 TMDB 认可或认证'));
  });

  test('标题、公开地址', () {
    expect(
      LegalDocumentContent.title(LegalDocument.dataSources, const Locale('zh')),
      '数据来源与版权',
    );
    expect(
      LegalDocumentContent.title(LegalDocument.dataSources, const Locale('en')),
      'Data Sources & Copyright',
    );
    expect(
      LegalDocumentContent.publicUrl(LegalDocument.dataSources),
      'https://gamesushi.github.io/anitrip/data_sources.html',
    );
  });

  test('公开网页由同一份内容生成，没有过期', () {
    final page = File('docs/legal/data_sources.html').readAsStringSync();
    expect(page, contains('not endorsed or certified by TMDB'));
    expect(page, contains('未经 TMDB 认可或认证'));
    expect(page, contains(DataSourcesText.updated));
  });

  testWidgets('页面能打开并显示内容', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const LegalDocumentScreen(document: LegalDocument.dataSources),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('数据来源与版权'), findsWidgets);
    expect(find.textContaining('未经 TMDB 认可或认证'), findsOneWidget);
  });

  test('隐私政策写明韩剧搜索会发给 TMDB，且不再说“没有账户/没有服务器”', () {
    for (final locale in const [Locale('zh'), Locale('en')]) {
      final text = LegalDocumentContent.markdown(
        LegalDocument.privacyPolicy,
        locale,
      );
      expect(text, contains('TMDB'));
      expect(text, contains('Supabase'));
      expect(text, isNot(contains('没有账户')));
      expect(text, isNot(contains('no accounts, no servers')));
      expect(text, isNot(contains('we have no servers')));
    }
    final page = File('docs/legal/privacy_policy.html').readAsStringSync();
    expect(page, contains('TMDB'));
    expect(page, isNot(contains('没有账户')));
    expect(page, isNot(contains('no accounts, no servers')));
    expect(page, contains('2026-12-27'));
  });
}
