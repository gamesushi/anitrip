import 'dart:convert';
import 'dart:typed_data';

import '../map/route_leg_cache.dart';
import 'package:archive/archive.dart';

import '../app_version.dart';
import '../data/anitabi_image_url.dart';
import '../data/image_bytes.dart';
import '../plan/pilgrimage_models.dart';
import '../plan/reference_image_status.dart';
import 'plan_export_asset_stub.dart'
    if (dart.library.io) 'plan_export_asset_io.dart';
import 'plan_export_zip_source.dart';
import 'plan_package.dart';
import 'plan_transfer_background.dart';
import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';

enum PlanExportV2Mode { planOnly, planWithRecords }

class PlanExportV2Options {
  const PlanExportV2Options({
    required this.mode,
    required this.includeFullReferenceCache,
  });

  final PlanExportV2Mode mode;
  final bool includeFullReferenceCache;

  bool get includeRecords => mode == PlanExportV2Mode.planWithRecords;

  String get exportMode => switch (mode) {
    PlanExportV2Mode.planOnly => 'plan_only',
    PlanExportV2Mode.planWithRecords => 'plan_with_records',
  };
}

class PlanExportV2Result {
  const PlanExportV2Result({
    required this.bytes,
    required this.fileName,
    required this.warnings,
    required this.warningCounts,
  });

  final List<int> bytes;
  final String fileName;
  final List<String> warnings;
  final Map<String, int> warningCounts;
}

typedef ExportNetworkBytesReader = Future<List<int>?> Function(String url);

const anitripExportPackageFormat = 'anitrip_export_package';
const anitripExportPackageMimeType = 'application/vnd.anitrip.plan+zip';
const anitripExportSchemaVersion = 2;

enum PlanExportWarningType {
  thumbnailMissing('thumbnailMissing'),
  fullReferenceDownloadFailed('fullReferenceDownloadFailed'),
  fullReferenceMissing('fullReferenceMissing'),
  userReferenceMissing('userReferenceMissing'),
  visitPhotoMissing('visitPhotoMissing'),
  gradedPhotoMissing('gradedPhotoMissing'),
  deletedDuringExport('deletedDuringExport');

  const PlanExportWarningType(this.key);

  final String key;
}

/// Walking legs inside a package, in [encodeRouteLegs] format.
const planPackageRouteLegsFile = 'route_legs.json';

Future<PlanExportV2Result> buildPlanExportV2Package({
  required PilgrimagePlan plan,
  required List<PilgrimageVisitRecord> visitRecords,
  required PlanExportV2Options options,
  BuildContext? context,
  DateTime? exportedAt,
  ExportNetworkBytesReader? networkBytesReader,
  PlanTransferCancellation? cancellation,
  List<CachedRouteLeg> routeLegs = const [],
}) async {
  final l10n = context == null
      ? lookupAppLocalizations(const Locale('zh'))
      : AppLocalizations.of(context)!;
  final spool = PlanExportAssetSpool();
  try {
    return await _buildPlanExportV2Package(
      plan: plan,
      visitRecords: visitRecords,
      options: options,
      l10n: l10n,
      exportedAt: exportedAt,
      networkBytesReader: networkBytesReader,
      cancellation: cancellation,
      spool: spool,
      routeLegs: routeLegs,
    );
  } finally {
    // The worker has read every spooled file once encoding finished or was
    // cancelled.
    await spool.dispose();
  }
}

Future<PlanExportV2Result> _buildPlanExportV2Package({
  required PilgrimagePlan plan,
  required List<PilgrimageVisitRecord> visitRecords,
  required PlanExportV2Options options,
  required AppLocalizations l10n,
  required DateTime? exportedAt,
  required ExportNetworkBytesReader? networkBytesReader,
  required PlanTransferCancellation? cancellation,
  required PlanExportAssetSpool spool,
  required List<CachedRouteLeg> routeLegs,
}) async {
  final exportTime = exportedAt ?? DateTime.now();
  // Only file paths and small generated files live here on native platforms,
  // so keeping the list alive while the worker zips costs no photo memory.
  final entries = <_PlanExportZipEntry>[];
  final readNetworkBytes = networkBytesReader ?? readExportNetworkBytes;
  final records = options.includeRecords
      ? visitRecords
      : const <PilgrimageVisitRecord>[];
  final warnings = <String>[];
  final warningCounts = <String, int>{};
  final assetCounts = <String, int>{
    'thumbnails': 0,
    'userReferenceImages': 0,
    'fullReferences': 0,
    'visitPhotos': 0,
    'gradedPhotos': 0,
  };
  final pointAssetRefsById = <String, _PointAssetRefs>{};
  final recordAssetRefsById = <String, _RecordAssetRefs>{};

  void addString(String name, String content) {
    entries.add(
      _PlanExportZipEntry(
        name,
        PlanExportZipSource.bytes(utf8.encode(content)),
      ),
    );
  }

  void addWarning(PlanExportWarningType type, String message) {
    warnings.add(message);
    warningCounts[type.key] = (warningCounts[type.key] ?? 0) + 1;
  }

  Future<void> addSourceAsset({
    required PlanExportZipSource source,
    required String targetPath,
    required String countKey,
  }) async {
    cancellation?.throwIfCancelled();
    final bytes = source.bytes;
    // On native, in-memory images are spooled to disk so that no image bytes
    // are copied into the ZIP worker isolate.
    final held = bytes == null ? source : await spool.hold(bytes);
    entries.add(_PlanExportZipEntry(targetPath, held));
    assetCounts[countKey] = (assetCounts[countKey] ?? 0) + 1;
  }

  Future<String?> addFileAsset({
    required String? sourcePath,
    required String targetPath,
    required String warningLabel,
    required PlanExportWarningType warningType,
    required String countKey,
    String? missingSourceDescription,
  }) async {
    final normalizedPath = sourcePath?.trim();
    if (normalizedPath == null || normalizedPath.isEmpty) {
      final description = missingSourceDescription?.trim();
      if (description != null && description.isNotEmpty) {
        addWarning(
          warningType,
          '$warningLabel missing local cache: $description',
        );
      }
      return null;
    }
    final source = await readExportAssetSource(normalizedPath);
    if (source == null) {
      addWarning(warningType, '$warningLabel missing: $normalizedPath');
      return null;
    }
    await addSourceAsset(
      source: source,
      targetPath: targetPath,
      countKey: countKey,
    );
    return targetPath;
  }

  Future<String?> addLocalAsset({
    required String? sourcePath,
    required String targetPath,
    required String warningLabel,
    required PlanExportWarningType warningType,
    required String countKey,
    String? missingSourceDescription,
  }) async {
    final normalizedPath = sourcePath?.trim();
    if (normalizedPath == null || normalizedPath.isEmpty) {
      final description = missingSourceDescription?.trim();
      if (description != null && description.isNotEmpty) {
        addWarning(
          warningType,
          '$warningLabel missing local cache: $description',
        );
      }
      return null;
    }
    final source = await readExportAssetSource(normalizedPath);
    if (source == null) {
      addWarning(warningType, '$warningLabel missing: $normalizedPath');
      return null;
    }
    await addSourceAsset(
      source: source,
      targetPath: targetPath,
      countKey: countKey,
    );
    return targetPath;
  }

  Future<String?> addLocalOrNetworkAsset({
    required String? sourcePath,
    required String? sourceUrl,
    required String targetPath,
    required String warningLabel,
    required PlanExportWarningType missingWarningType,
    required PlanExportWarningType downloadFailedWarningType,
    required String countKey,
    String? missingSourceDescription,
  }) async {
    final normalizedPath = sourcePath?.trim();
    if (normalizedPath != null && normalizedPath.isNotEmpty) {
      final localSource = await readExportAssetSource(normalizedPath);
      if (localSource != null) {
        await addSourceAsset(
          source: localSource,
          targetPath: targetPath,
          countKey: countKey,
        );
        return targetPath;
      }
    }

    final normalizedUrl = sourceUrl?.trim();
    if (normalizedUrl != null && normalizedUrl.isNotEmpty) {
      final bytes = await readNetworkBytes(normalizedUrl);
      if (bytes == null || !isSupportedImageBytes(bytes)) {
        addWarning(
          downloadFailedWarningType,
          '$warningLabel download failed: $normalizedUrl',
        );
        return null;
      }
      await addSourceAsset(
        source: PlanExportZipSource.bytes(_asUint8List(bytes)),
        targetPath: targetPath,
        countKey: countKey,
      );
      return targetPath;
    }

    if (normalizedPath != null && normalizedPath.isNotEmpty) {
      addWarning(missingWarningType, '$warningLabel missing: $normalizedPath');
      return null;
    }

    final description = missingSourceDescription?.trim();
    if (description != null && description.isNotEmpty) {
      addWarning(
        missingWarningType,
        '$warningLabel missing local cache: $description',
      );
      return null;
    }

    return null;
  }

  for (final point in plan.points) {
    final isLocalUpload = isLocalUploadedReference(point);
    final pointAssetRefs = _PointAssetRefs();
    pointAssetRefs.referenceThumbnailAsset = await addLocalAsset(
      sourcePath: point.referenceThumbnailPath,
      targetPath: 'assets/thumbnails/${_assetName(point.id, 'thumbnail.jpg')}',
      warningLabel: 'thumbnail',
      warningType: PlanExportWarningType.thumbnailMissing,
      countKey: 'thumbnails',
      missingSourceDescription: _missingThumbnailDescription(point),
    );
    if (isLocalUpload) {
      pointAssetRefs.userReferenceAsset = await addFileAsset(
        sourcePath: point.referenceFullImagePath,
        targetPath:
            'assets/user_references/${_assetName(point.id, 'reference.jpg')}',
        warningLabel: 'user reference',
        warningType: PlanExportWarningType.userReferenceMissing,
        countKey: 'userReferenceImages',
        missingSourceDescription: point.name,
      );
    } else if (options.includeFullReferenceCache &&
        hasRemoteReferenceImage(point)) {
      pointAssetRefs.referenceFullReferenceAsset = await addLocalOrNetworkAsset(
        sourcePath: point.referenceFullImagePath,
        sourceUrl: anitabiFullResolutionImageUrl(point.referenceImageUrl),
        targetPath:
            'assets/full_references/${_assetName(point.id, 'reference.jpg')}',
        warningLabel: 'full reference',
        missingWarningType: PlanExportWarningType.fullReferenceMissing,
        downloadFailedWarningType:
            PlanExportWarningType.fullReferenceDownloadFailed,
        countKey: 'fullReferences',
      );
    }
    if (pointAssetRefs.hasAny) {
      pointAssetRefsById[point.id] = pointAssetRefs;
    }
  }

  if (options.includeRecords) {
    for (final record in records) {
      final recordAssetRefs = _RecordAssetRefs();
      recordAssetRefs.visitPhotoAsset = await addFileAsset(
        sourcePath: record.photoPath,
        targetPath: 'assets/visit_photos/${_assetName(record.id, 'photo.jpg')}',
        warningLabel: 'visit photo',
        warningType: PlanExportWarningType.visitPhotoMissing,
        countKey: 'visitPhotos',
      );
      recordAssetRefs.gradedPhotoAsset = await addFileAsset(
        sourcePath: record.gradedPhotoPath,
        targetPath:
            'assets/graded_photos/${_assetName(record.id, 'graded.jpg')}',
        warningLabel: 'graded photo',
        warningType: PlanExportWarningType.gradedPhotoMissing,
        countKey: 'gradedPhotos',
      );
      if (recordAssetRefs.hasAny) {
        recordAssetRefsById[record.id] = recordAssetRefs;
      }
    }
  }

  addString(
    'manifest.json',
    _prettyJson(
      _manifestJson(
        plan: plan,
        records: records,
        options: options,
        exportedAt: exportTime,
        warnings: warnings,
        warningCounts: warningCounts,
        assetCounts: assetCounts,
        routeLegCount: routeLegs.length,
      ),
    ),
  );
  if (routeLegs.isNotEmpty) {
    // Walking paths between the plan's stops, so the importer can navigate
    // offline without fetching them again.
    addString(planPackageRouteLegsFile, encodeRouteLegs(routeLegs));
  }
  addString(
    'plan.json',
    _prettyJson(
      _planJson(
        plan: plan,
        records: records,
        options: options,
        pointAssetRefsById: pointAssetRefsById,
        recordAssetRefsById: recordAssetRefsById,
      ),
    ),
  );
  addString('points.csv', _pointsCsv(plan, visitRecords, l10n));
  if (options.includeRecords) {
    addString('records.csv', _recordsCsv(plan, records, l10n));
  }

  final encoded = await _encodePlanExportZip(entries, cancellation);
  if (encoded.skipped.isNotEmpty) {
    // Deleted between collecting assets and zipping them; the package is
    // still usable, the importer treats them as missing.
    for (final name in encoded.skipped) {
      warnings.add('asset deleted during export: $name');
    }
    warningCounts[PlanExportWarningType.deletedDuringExport.key] =
        encoded.skipped.length;
  }

  return PlanExportV2Result(
    bytes: encoded.bytes,
    fileName: suggestPlanExportV2FileName(plan: plan, exportedAt: exportTime),
    warnings: List.unmodifiable(warnings),
    warningCounts: Map.unmodifiable(warningCounts),
  );
}

/// 公开的、不含资源字节的 plan 投影，输出与 .sjhplan 里 `plan.json` 相同的结构。
///
/// 分享链接功能只需要计划结构（点位 / 分组 / 打卡进度），不需要任何打包进
/// 来的图片字节，因此这里传入空的 asset 引用映射。返回结果等同于常规导出包
/// 里的 `plan` 字段（去掉 `assets/*` 引用）。
Map<String, Object?> buildPlanV2Json({
  required PilgrimagePlan plan,
  required List<PilgrimageVisitRecord> records,
  required PlanExportV2Options options,
}) {
  return _planJson(
    plan: plan,
    records: records,
    options: options,
    pointAssetRefsById: const {},
    recordAssetRefsById: const {},
  );
}

String suggestPlanExportV2FileName({
  required PilgrimagePlan plan,
  required DateTime exportedAt,
}) {
  return '${_safeFileName(plan.name, fallback: 'anitrip_plan')}_${_timestamp(exportedAt)}.$seichiPlanFileExtension';
}

Map<String, Object?> _manifestJson({
  required PilgrimagePlan plan,
  required List<PilgrimageVisitRecord> records,
  required PlanExportV2Options options,
  required DateTime exportedAt,
  required List<String> warnings,
  required Map<String, int> warningCounts,
  required Map<String, int> assetCounts,
  int routeLegCount = 0,
}) {
  return {
    'format': anitripExportPackageFormat,
    'container': 'zip',
    'schemaVersion': anitripExportSchemaVersion,
    'appName': 'anitrip',
    'appVersion': anitripAppVersion,
    'exportedAt': exportedAt.toIso8601String(),
    'exportMode': options.exportMode,
    'packageId': 'anitrip-export-${_timestamp(exportedAt)}',
    'planId': plan.id,
    'planName': plan.name,
    'includedContent': {
      'plan': true,
      'works': true,
      'groups': true,
      'points': true,
      'pointCompletion': true,
      'thumbnails': true,
      'userReferenceImages': true,
      'fullReferenceCache': options.includeFullReferenceCache,
      'visitRecords': options.includeRecords,
      'visitPhotos': options.includeRecords,
      'gradedPhotos': options.includeRecords,
      'colorGradingParams': options.includeRecords,
      'routeLegs': routeLegCount > 0,
    },
    'counts': {
      'works': plan.works.length,
      'groups': plan.groups.length,
      'points': plan.points.length,
      'visitRecords': records.length,
      'routeLegs': routeLegCount,
    },
    'assetCounts': assetCounts,
    'warningCounts': warningCounts,
    'warnings': warnings,
  };
}

String? _missingThumbnailDescription(PilgrimagePoint point) {
  final localThumbnailPath = point.referenceThumbnailPath?.trim();
  if (localThumbnailPath != null && localThumbnailPath.isNotEmpty) {
    return localThumbnailPath;
  }
  if (hasRemoteReferenceImage(point)) {
    return anitabiThumbnailImageUrl(point.referenceImageUrl);
  }
  if (isLocalUploadedReference(point)) {
    return point.name;
  }
  return null;
}

Map<String, Object?> _planJson({
  required PilgrimagePlan plan,
  required List<PilgrimageVisitRecord> records,
  required PlanExportV2Options options,
  required Map<String, _PointAssetRefs> pointAssetRefsById,
  required Map<String, _RecordAssetRefs> recordAssetRefsById,
}) {
  return {
    'schemaVersion': anitripExportSchemaVersion,
    'exportMode': options.exportMode,
    'plan': {
      'id': plan.id,
      'name': plan.name,
      'area': plan.area,
      'memo': plan.memo,
      'contentType': plan.contentType,
      'createdAt': plan.createdAt.toIso8601String(),
      'updatedAt': plan.updatedAt.toIso8601String(),
      'currentPointId': plan.currentPointId,
      'currentGroupId': plan.currentGroupId,
      'completedPointIds': plan.completedPointIds.toList()..sort(),
      'works': plan.works.map(_workJson).toList(),
      'groups': plan.groups.map(_groupJson).toList(),
      'points': plan.points
          .map((point) => _pointJson(point, pointAssetRefsById[point.id]))
          .toList(),
    },
    if (options.includeRecords)
      'visitRecords': records
          .map(
            (record) =>
                _visitRecordJson(record, recordAssetRefsById[record.id]),
          )
          .toList(),
  };
}

Map<String, Object?> _workJson(PilgrimageWork work) {
  return {
    'id': work.id,
    'bangumiId': work.bangumiId,
    'bangumiSubjectType': work.bangumiSubjectType?.name,
    'title': work.title,
    'subtitle': work.subtitle,
    'city': work.city,
    'source': work.source.name,
  };
}

Map<String, Object?> _groupJson(PilgrimagePlanGroup group) {
  return {
    'id': group.id,
    'name': group.name,
    'orderIndex': group.orderIndex,
    'orderMode': group.orderMode.name,
    'anchorName': group.anchorName,
    'anchorLatitude': group.anchorLatitude,
    'anchorLongitude': group.anchorLongitude,
    'anchorPointId': group.anchorPointId,
    'note': group.note,
    'createdAt': group.createdAt.toIso8601String(),
  };
}

Map<String, Object?> _pointJson(
  PilgrimagePoint point,
  _PointAssetRefs? assetRefs,
) {
  return {
    'id': point.id,
    'workId': point.work.id,
    'name': point.name,
    'subtitle': point.subtitle,
    'latitude': point.position.latitude,
    'longitude': point.position.longitude,
    'episodeLabel': point.episodeLabel,
    'referenceLabel': point.referenceLabel,
    'source': point.source.name,
    'sourceId': point.sourceId,
    'referenceImageUrl': isLocalUploadedReference(point)
        ? null
        : point.referenceImageUrl,
    'referenceThumbnailPath': point.referenceThumbnailPath,
    'referenceFullImagePath': point.referenceFullImagePath,
    'referenceThumbnailAsset': assetRefs?.referenceThumbnailAsset,
    'referenceFullReferenceAsset': assetRefs?.referenceFullReferenceAsset,
    'userReferenceAsset': assetRefs?.userReferenceAsset,
    'sourceUrl': point.sourceUrl,
    'note': point.note,
    'groupId': point.groupId,
    'groupOrderIndex': point.groupOrderIndex,
  };
}

Map<String, Object?> _visitRecordJson(
  PilgrimageVisitRecord record,
  _RecordAssetRefs? assetRefs,
) {
  return {
    'id': record.id,
    'planId': record.planId,
    'pointId': record.pointId,
    'workId': record.workId,
    'workTitle': record.workTitle,
    'workSubtitle': record.workSubtitle,
    'pointName': record.pointName,
    'pointSubtitle': record.pointSubtitle,
    'photoPath': record.photoPath,
    'originalPhotoPath': record.originalPhotoPath,
    'gradedPhotoPath': record.gradedPhotoPath,
    'colorGradingMode': record.colorGradingMode,
    'colorGradingParamsJson': record.colorGradingParamsJson,
    'colorGradingIntensity': record.colorGradingIntensity,
    'referenceImagePath': record.referenceImagePath,
    'referenceImageUrl': record.referenceImageUrl,
    'visitPhotoAsset': assetRefs?.visitPhotoAsset,
    'gradedPhotoAsset': assetRefs?.gradedPhotoAsset,
    'referenceMode': record.referenceMode,
    'capturedAt': record.capturedAt.toIso8601String(),
  };
}

class _PointAssetRefs {
  String? referenceThumbnailAsset;
  String? referenceFullReferenceAsset;
  String? userReferenceAsset;

  bool get hasAny =>
      referenceThumbnailAsset != null ||
      referenceFullReferenceAsset != null ||
      userReferenceAsset != null;
}

class _RecordAssetRefs {
  String? visitPhotoAsset;
  String? gradedPhotoAsset;

  bool get hasAny => visitPhotoAsset != null || gradedPhotoAsset != null;
}

String _pointsCsv(
  PilgrimagePlan plan,
  List<PilgrimageVisitRecord> visitRecords,
  AppLocalizations l10n,
) {
  final recordCounts = <String, int>{};
  for (final record in visitRecords) {
    recordCounts[record.pointId] = (recordCounts[record.pointId] ?? 0) + 1;
  }
  final lines = <List<Object?>>[
    [
      l10n.csvHeaderWork,
      l10n.csvHeaderArea,
      l10n.csvHeaderPointName,
      l10n.csvHeaderSubtitle,
      l10n.csvHeaderLatitude,
      l10n.csvHeaderLongitude,
      l10n.csvHeaderEpisodeScene,
      l10n.csvHeaderSource,
      l10n.csvHeaderSourceId,
      l10n.csvHeaderRefImageUrl,
      l10n.csvHeaderCompleted,
      l10n.csvHeaderRecordCount,
    ],
    for (final point in plan.points)
      [
        point.work.title,
        _groupName(plan, point.groupId, l10n),
        point.name,
        point.subtitle,
        point.position.latitude,
        point.position.longitude,
        point.displayEpisodeLabel,
        point.source.name,
        point.sourceId,
        isLocalUploadedReference(point) ? null : point.referenceImageUrl,
        plan.completedPointIds.contains(point.id) ? l10n.yes : l10n.no,
        recordCounts[point.id] ?? 0,
      ],
  ];
  return _csv(lines);
}

String _recordsCsv(
  PilgrimagePlan plan,
  List<PilgrimageVisitRecord> records,
  AppLocalizations l10n,
) {
  final pointById = {for (final point in plan.points) point.id: point};
  final lines = <List<Object?>>[
    [
      l10n.csvHeaderWork,
      l10n.csvHeaderArea,
      l10n.csvHeaderPointName,
      l10n.csvHeaderRecordId,
      l10n.csvHeaderCapturedAt,
      l10n.csvHeaderRefMode,
      l10n.csvHeaderColorGraded,
      l10n.csvHeaderPhotoFile,
      l10n.csvHeaderGradedPhotoFile,
    ],
    for (final record in records)
      [
        pointById[record.pointId]?.work.title ??
            record.displayWorkTitleSnapshot,
        _groupName(plan, pointById[record.pointId]?.groupId, l10n),
        pointById[record.pointId]?.name ?? record.displayPointNameSnapshot,
        record.id,
        record.capturedAt.toIso8601String(),
        record.referenceMode,
        record.hasColorGrading ? l10n.yes : l10n.no,
        _fileName(record.photoPath),
        record.gradedPhotoPath == null
            ? ''
            : _fileName(record.gradedPhotoPath!),
      ],
  ];
  return _csv(lines);
}

String _groupName(PilgrimagePlan plan, String? groupId, AppLocalizations l10n) {
  if (groupId == null) {
    return l10n.labelUngrouped;
  }
  return plan.groups.where((group) => group.id == groupId).firstOrNull?.name ??
      l10n.labelUnknownArea;
}

String _prettyJson(Object? value) {
  return const JsonEncoder.withIndent('  ').convert(value);
}

String _csv(List<List<Object?>> rows) {
  return rows.map((row) => row.map(_csvCell).join(',')).join('\n');
}

String _csvCell(Object? value) {
  final text = (value ?? '').toString();
  if (!text.contains(',') &&
      !text.contains('"') &&
      !text.contains('\n') &&
      !text.contains('\r')) {
    return text;
  }
  return '"${text.replaceAll('"', '""')}"';
}

String _fileName(String path) {
  return path.split(RegExp(r'[\\/]')).last;
}

String _assetName(String id, String fallback) {
  final safeId = _safeFileName(id, fallback: 'asset');
  final extension = fallback.contains('.') ? fallback.split('.').last : 'bin';
  return '$safeId.$extension';
}

String _safeFileName(String value, {required String fallback}) {
  final safe = value
      .replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');
  return safe.isEmpty ? fallback : safe;
}

String _timestamp(DateTime value) {
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  return '${value.year}${twoDigits(value.month)}${twoDigits(value.day)}_'
      '${twoDigits(value.hour)}${twoDigits(value.minute)}${twoDigits(value.second)}';
}

class _PlanExportZipEntry {
  const _PlanExportZipEntry(this.name, this.source);

  final String name;
  final PlanExportZipSource source;
}

const _inlineExportLimit = 4 * 1024 * 1024;

Uint8List _asUint8List(List<int> bytes) =>
    bytes is Uint8List ? bytes : Uint8List.fromList(bytes);

// Deflating hundreds of MiB of photos must not block the UI isolate. On
// native the entries only name files, so the spawn message stays small and
// the worker reads each photo from disk while it zips.
Future<({List<int> bytes, List<String> skipped})> _encodePlanExportZip(
  List<_PlanExportZipEntry> entries,
  PlanTransferCancellation? cancellation,
) async {
  // A small package zips faster than a worker spawns, so it stays inline.
  // (Widget tests also run on a fake clock a real worker never wakes.)
  var total = 0;
  for (final entry in entries) {
    total +=
        entry.source.bytes?.length ??
        exportZipSourceFileLength(entry.source.filePath!);
  }
  if (total < _inlineExportLimit) {
    cancellation?.throwIfCancelled();
    final result = _encodeZipEntries(entries);
    cancellation?.throwIfCancelled();
    return result;
  }
  return runPlanTransferTask(
    () => _encodeZipEntries(entries),
    cancellation: cancellation,
  );
}

({List<int> bytes, List<String> skipped}) _encodeZipEntries(
  List<_PlanExportZipEntry> entries,
) {
  // Size the output once: growing by doubling would briefly hold the ZIP two
  // or three times over. Deflate barely shrinks photos and can grow
  // incompressible data slightly, hence the per-entry slack.
  var capacity = 64 * 1024;
  for (final entry in entries) {
    final size =
        entry.source.bytes?.length ??
        exportZipSourceFileLength(entry.source.filePath!);
    capacity += size + (size >> 10) + 256 + 2 * utf8.encode(entry.name).length;
  }
  final output = OutputMemoryStream(size: capacity);
  final encoder = ZipEncoder()..startEncode(output);
  final skipped = <String>[];
  for (final entry in entries) {
    // Read one file at a time; its bytes are released after it is written.
    final List<int> bytes;
    try {
      bytes =
          entry.source.bytes ?? readExportZipSourceFile(entry.source.filePath!);
    } on Object {
      // Only a file deleted after it was collected is skipped; any other
      // read failure (permissions, I/O) still fails the export loudly.
      final path = entry.source.filePath;
      if (path == null || exportZipSourceFileExists(path)) {
        rethrow;
      }
      skipped.add(entry.name);
      continue;
    }
    encoder.add(ArchiveFile.bytes(entry.name, bytes));
  }
  encoder.endEncode(comment: null);
  return (bytes: output.getBytes(), skipped: skipped);
}
