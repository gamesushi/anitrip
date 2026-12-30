import 'dart:convert';

import 'package:flutter/services.dart';

import '../explore/explore_work_item.dart';
import 'drama.dart';
import 'kr_spots.dart';
import 'kr_stills.dart';
import 'tmdb_client.dart';

/// Small, bundled discovery index. Never wait for the paginated map query.
class KrExploreCatalog {
  KrExploreCatalog._(this.works, this.reviewed, this._index);

  final Map<String, ExploreWorkItem> works;
  final List<KrSpot> reviewed;
  final KrStillIndex _index;

  static KrExploreCatalog? _cached;
  static Future<KrExploreCatalog> load() async => _cached ??= await _read();

  static Future<KrExploreCatalog> _read() async {
    final data = jsonDecode(
      await rootBundle.loadString('assets/kr_explore.json'),
    );
    final index = await KrStillIndex.load();
    final works = <String, ExploreWorkItem>{};
    for (final entry in (data['works'] as Map<String, dynamic>).entries) {
      final id = int.parse(entry.key);
      final d = entry.value;
      final key = 'kr-tmdb-$id';
      works[key] = ExploreWorkItem(
        workId: key,
        title: d['name'],
        titleZh: d['name'],
        titleOriginal: d['original'],
        subtitle: d['slug'].toString().replaceAll('-', ' '),
        pointCount: d['count'],
        imageUrl:
            tmdbImageUrl(index.poster(id), size: 'w342') ??
            index.gallery(id).firstOrNull?.thumbnail,
      );
    }
    final reviewed = <KrSpot>[];
    for (final row in data['reviewed'] as List) {
      final spot = KrSpot.fromSceneRow(row, index: index);
      if (spot != null && spot.still != null) reviewed.add(spot);
    }
    return KrExploreCatalog._(works, reviewed, index);
  }

  late final popular =
      (works.values.toList()
            ..sort((a, b) => b.pointCount!.compareTo(a.pointCount!)))
          .take(20)
          .toList();

  // Each featured backdrop is a reviewed photo at the named location.
  late final featured = [
    for (final (id, slug) in const [
      (93846, 'kr-95cfd803c589'),
      (83941, 'kr-7e793ef19393'),
      (129888, 'kr-762057bfb187'),
      (68349, 'kr-70a31e6c8363'),
      (62267, 'kr-7665998514c8'),
    ])
      ...reviewed.where((s) => s.dramaTmdbId == id && s.slug == slug).take(1),
  ];

  ExploreWorkItem feature(KrSpot spot) {
    final item = works['kr-tmdb-${spot.dramaTmdbId}']!;
    return ExploreWorkItem(
      title: item.title,
      titleZh: item.titleZh,
      titleOriginal: item.titleOriginal,
      workId: item.workId,
      pointCount: item.pointCount,
      city: spot.name,
      imageUrl: spot.still!.original,
    );
  }

  Drama drama(ExploreWorkItem work, String language) {
    final id = int.parse(work.workId!.substring('kr-tmdb-'.length));
    return Drama(
      tmdbId: id,
      name: work.displayTitle(language),
      nameZh: work.title,
      nameKo: work.titleOriginal ?? '',
      originalName: work.titleOriginal ?? '',
      posterPath: _index.poster(id),
    );
  }
}
