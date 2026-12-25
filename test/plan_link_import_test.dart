import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:anitrip/data/public_http.dart';
import 'package:anitrip/data/sample_pilgrimage_repository.dart';
import 'package:anitrip/l10n/app_localizations.dart';
import 'package:anitrip/plan/pilgrimage_models.dart';
import 'package:anitrip/plan_transfer/plan_export_v2.dart';
import 'package:anitrip/plan_transfer/plan_link.dart';
import 'package:anitrip/plan_transfer/plan_link_import_screen.dart';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Matcher _fails(PlanLinkError error) =>
    throwsA(isA<PlanLinkException>().having((e) => e.error, 'error', error));

Future<Uint8List> _planBytes() async {
  final result = await buildPlanExportV2Package(
    plan: samplePilgrimagePlan,
    visitRecords: const [],
    options: const PlanExportV2Options(
      mode: PlanExportV2Mode.planOnly,
      includeFullReferenceCache: false,
    ),
    networkBytesReader: (_) async => null,
  );
  return Uint8List.fromList(result.bytes);
}

Uint8List _zipOf(Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach(
    (name, bytes) => archive.addFile(ArchiveFile.bytes(name, bytes)),
  );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// Lets the real (mock) network finish, then draws the result. A spinning
/// progress bar would keep pumpAndSettle from ever settling.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('parse', () {
    test('release downloads and raw files are files', () {
      final link = PlanLink.parse(
        'github.com/o/r/releases/download/v1/uji%20trip.sjhplan',
      );
      expect(link, isA<PlanFileLink>());
      expect((link as PlanFileLink).fileName, 'uji trip.sjhplan');
      expect(
        PlanLink.parse('https://github.com/o/r/releases/latest/download/a.zip'),
        isA<PlanFileLink>(),
      );
    });

    test('a blob page is fetched as the raw file', () {
      final link =
          PlanLink.parse('https://github.com/o/r/blob/main/p/a.sjhplan')
              as PlanFileLink;
      expect(link.uri.host, 'raw.githubusercontent.com');
      expect(link.uri.path, '/o/r/main/p/a.sjhplan');
    });

    test('repositories and release pages go through the GitHub API', () {
      final latest =
          PlanLink.parse('https://github.com/o/r.git') as GitHubReleaseLink;
      expect(latest.apiUri.path, '/repos/o/r/releases/latest');
      final tagged =
          PlanLink.parse('https://github.com/o/r/releases/tag/v1.2')
              as GitHubReleaseLink;
      expect(tagged.apiUri.path, '/repos/o/r/releases/tags/v1.2');
    });

    test('refuses empty, plain http and local addresses', () {
      expect(() => PlanLink.parse('  '), _fails(PlanLinkError.empty));
      expect(
        () => PlanLink.parse('http://example.com/a.sjhplan'),
        _fails(PlanLinkError.notHttps),
      );
      for (final host in [
        'localhost',
        '127.0.0.1',
        '192.168.1.5',
        '10.0.0.1',
        '[::1]',
        'nas.local',
        '2130706433',
      ]) {
        expect(
          () => PlanLink.parse('https://$host/a.sjhplan'),
          _fails(PlanLinkError.notPublic),
          reason: host,
        );
      }
      expect(isLocalOrPrivateHost('example.com'), isFalse);
    });
  });

  test('release assets keep plans and zips, plans first', () {
    final release = parseGitHubRelease(
      jsonEncode({
        'name': '',
        'tag_name': 'v2',
        'assets': [
          {
            'name': 'readme.txt',
            'browser_download_url': 'https://x/r',
            'size': 1,
          },
          {'name': 'all.zip', 'browser_download_url': 'https://x/z', 'size': 9},
          {
            'name': 'b.sjhplan',
            'browser_download_url': 'https://x/b',
            'size': 5,
          },
          {'name': 'bad.sjhplan', 'browser_download_url': 'http://x/b'},
        ],
      }),
    );
    expect(release.releaseName, 'v2');
    expect(release.assets.map((a) => a.name), ['b.sjhplan', 'all.zip']);
  });

  group('plans in a download', () {
    test('a plan package is used as is', () async {
      final bytes = await _planBytes();
      expect(plansInDownload('a.sjhplan', bytes).single.bytes, bytes);
    });

    test('plans inside a plain zip are listed', () async {
      final plan = await _planBytes();
      final plans = plansInDownload(
        'all.zip',
        _zipOf({
          'trip/a.sjhplan': plan,
          'trip/b.sjhplan': plan,
          'x.txt': [1],
        }),
      );
      expect(plans.map((p) => p.fileName), ['a.sjhplan', 'b.sjhplan']);
    });

    test('a zip with no plan is refused', () {
      expect(
        () => plansInDownload(
          'x.zip',
          _zipOf({
            'x.txt': [1],
          }),
        ),
        _fails(PlanLinkError.notAPlan),
      );
    });
  });

  group('download', () {
    test('redirects into the local network are refused', () async {
      final service = PlanLinkService(
        clientFactory: () => MockClient(
          (_) async => http.Response(
            '',
            302,
            headers: {'location': 'https://192.168.0.2/a.sjhplan'},
          ),
        ),
      );
      await expectLater(
        service.download(Uri.parse('https://example.com/a.sjhplan')),
        _fails(PlanLinkError.notPublic),
      );
    });

    test('a 404 and a missing release are told apart', () async {
      final service = PlanLinkService(
        clientFactory: () => MockClient((_) async => http.Response('', 404)),
      );
      await expectLater(
        service.download(Uri.parse('https://example.com/a.sjhplan')),
        _fails(PlanLinkError.notFound),
      );
      await expectLater(
        service.fetchRelease(const GitHubReleaseLink(owner: 'o', repo: 'r')),
        _fails(PlanLinkError.releaseNotFound),
      );
    });
  });

  testWidgets('a release with two files asks, downloads and previews', (
    tester,
  ) async {
    final plan = await _planBytes();
    final asked = <String>[];
    final service = PlanLinkService(
      clientFactory: () => MockClient((request) async {
        asked.add(request.url.toString());
        if (request.url.host == 'api.github.com') {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'name': '宇治巡礼',
                'assets': [
                  {
                    'name': 'uji.sjhplan',
                    'browser_download_url':
                        'https://cdn.example.com/uji.sjhplan',
                    'size': plan.length,
                  },
                  {
                    'name': 'extra.zip',
                    'browser_download_url': 'https://cdn.example.com/extra.zip',
                    'size': 10,
                  },
                ],
              }),
            ),
            200,
          );
        }
        return http.Response.bytes(plan, 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: PlanLinkImportScreen(
          repository: SamplePilgrimageRepository(),
          service: service,
          initialLink: 'github.com/o/r',
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('「宇治巡礼」有多个文件，选一个导入'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('plan-link-asset-uji.sjhplan')));
    await _settle(tester);
    expect(asked.last, 'https://cdn.example.com/uji.sjhplan');
    // The import preview opened with the downloaded plan.
    expect(find.textContaining(samplePilgrimagePlan.name), findsWidgets);
    expect(
      find.byType(PlanLinkImportScreen, skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('errors are explained under the field', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: PlanLinkImportScreen(
          repository: SamplePilgrimageRepository(),
          service: PlanLinkService(
            clientFactory: () =>
                MockClient((_) async => http.Response('', 500)),
          ),
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('plan-link-input')),
      'http://example.com/a',
    );
    await tester.tap(find.byKey(const ValueKey('plan-link-go')));
    await _settle(tester);
    expect(find.text('只支持 https:// 开头的链接'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('plan-link-input')),
      'https://example.com/a.sjhplan',
    );
    await tester.tap(find.byKey(const ValueKey('plan-link-go')));
    await _settle(tester);
    expect(find.text('下载失败（HTTP 500）'), findsOneWidget);
  });
}
