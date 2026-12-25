import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:anitrip/data/sample_pilgrimage_repository.dart';
import 'package:anitrip/plan_transfer/plan_export_spool_sweep_io.dart';
import 'package:anitrip/plan_transfer/plan_export_v2.dart';
import 'package:anitrip/plan_transfer/plan_import_file_io.dart';
import 'package:anitrip/plan_transfer/plan_import_package.dart';
import 'package:anitrip/plan_transfer/plan_transfer_background.dart';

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

/// The same plan with 5 MiB of noise added, so it is big enough for the
/// worker isolate path.
Future<Uint8List> _bigPlanBytes() async {
  final archive = ZipDecoder().decodeBytes(await _planBytes());
  final random = Random(1);
  final noise = Uint8List(5 * 1024 * 1024);
  for (var i = 0; i < noise.length; i++) {
    noise[i] = random.nextInt(256);
  }
  archive.addFile(ArchiveFile.bytes('padding.bin', noise));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

int _slowSum() {
  var sum = 0;
  for (var i = 0; i < 1 << 40; i++) {
    sum += i;
  }
  return sum;
}

int _fail() => throw const FormatException('bad plan');

void main() {
  test('a task runs in the worker and returns its value', () async {
    expect(await runPlanTransferTask(() => 6 * 7), 42);
  });

  test('a worker error reaches the caller', () async {
    await expectLater(
      runPlanTransferTask(_fail),
      throwsA(isA<FormatException>()),
    );
  });

  test('cancelling stops a long task right away', () async {
    final cancellation = PlanTransferCancellation();
    final run = runPlanTransferTask(_slowSum, cancellation: cancellation);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    cancellation.cancel();
    await expectLater(
      run.timeout(const Duration(seconds: 5)),
      throwsA(isA<PlanTransferCancelledException>()),
    );
  });

  test('a cancelled task never starts', () async {
    final cancellation = PlanTransferCancellation()..cancel();
    await expectLater(
      runPlanTransferTask(() => 1, cancellation: cancellation),
      throwsA(isA<PlanTransferCancelledException>()),
    );
  });

  test('small and big packages both read back the plan', () async {
    final small = await readPlanImportPackageInBackground(
      await _planBytes(),
      sourceName: 'a.sjhplan',
    );
    final big = await readPlanImportPackageInBackground(
      await _bigPlanBytes(),
      sourceName: 'b.sjhplan',
    );
    expect(small.package.plan.name, samplePilgrimagePlan.name);
    expect(big.package.plan.name, samplePilgrimagePlan.name);
  });

  test('a package file is read in the worker from its path', () async {
    final dir = await Directory.systemTemp.createTemp('anitrip_p11_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'uji.sjhplan'));
    await file.writeAsBytes(await _bigPlanBytes());
    expect(canReadPlanImportFromPath(file.path), isTrue);
    final package = await readPlanImportPackageFromPath(file.path);
    expect(package.package.plan.name, samplePilgrimagePlan.name);
  });

  test('the startup sweep removes only old export folders', () async {
    final root = await Directory.systemTemp.createTemp('anitrip_sweep_');
    addTearDown(() => root.delete(recursive: true));
    final spool = await Directory(
      p.join(root.path, '${planExportSpoolPrefix}1'),
    ).create();
    final other = await Directory(p.join(root.path, 'other')).create();
    // A fresh folder is kept; with a zero max age it counts as stale.
    await sweepStaleExportSpools(maxAge: const Duration(days: 1), root: root);
    expect(spool.existsSync(), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await sweepStaleExportSpools(maxAge: Duration.zero, root: root);
    expect(spool.existsSync(), isFalse);
    expect(other.existsSync(), isTrue);
  });
}
