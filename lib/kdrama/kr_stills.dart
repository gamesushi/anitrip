import 'dart:convert';

import 'package:flutter/services.dart';

import '../data/reference_panel.dart';
import 'tmdb_client.dart';

export '../data/reference_panel.dart' show krLocationPreview;

enum KrImageKind { episode, series, poster }

class KrStill {
  const KrStill(this.path, {this.episode, this.poster = false});

  final String path;
  final int? episode;
  final bool poster;

  KrImageKind get kind => episode != null
      ? KrImageKind.episode
      : poster
      ? KrImageKind.poster
      : KrImageKind.series;

  String get source {
    final recap = ReferencePanel.recapSource(path);
    if (recap != null) return recap;
    if (path.startsWith('https://koreatravelart.wordpress.com/')) {
      return 'korea.travel.art';
    }
    if (path.startsWith('https://lilytogo.com/')) return 'LilyToGo';
    if (path.startsWith(
      'https://kdramamap.com/wp-content/uploads/kdramamap/scenes/',
    )) {
      return 'KDramaMap';
    }
    if (path.startsWith('https://traveltodrama.com/wp-content/uploads/')) {
      return 'Travel to Drama';
    }
    if (path.startsWith('https://filme-p.com/media/thumbnail/')) {
      return 'Filme-P';
    }
    if (path.startsWith('https://i0.wp.com/www.flyhoneystars.com/')) {
      return 'FlyHoneyStars';
    }
    if (path.startsWith('https://cf.creatrip.com/original/blog/')) {
      return 'Creatrip';
    }
    if (path.startsWith('https://kasioda.com/wp-content/uploads/')) {
      return 'K Village MODULY';
    }
    if (path.startsWith('https://static.tvmaze.com/')) return 'TVmaze';
    if (path.startsWith('https://i.ytimg.com/')) return 'YouTube';
    if (path.startsWith('https://')) return externalSource;
    return 'TMDB';
  }

  String get externalSource => Uri.parse(path).host;

  String get original =>
      source != 'TMDB' ? path : tmdbImageUrl(path, size: 'original')!;
  String get thumbnail => source != 'TMDB'
      ? path
      : tmdbImageUrl(path, size: poster ? 'w342' : 'w300')!;
}

/// Real-world location photograph. Never a camera reference.
class KrPlacePhoto extends KrStill {
  const KrPlacePhoto(super.path, {this.subject});
  final String? subject;

  // The file page carries the photographer's credit and license.
  Uri? get attributionPage {
    final uri = Uri.parse(path);
    if (uri.host != 'thumb.wikimedia.org') return null;
    final parts = uri.pathSegments;
    if (parts.length != 7) return null;
    return Uri(
      scheme: 'https',
      host: 'commons.wikimedia.org',
      pathSegments: ['wiki', 'File:${parts[5]}'],
    );
  }

  @override
  String get source => switch (Uri.parse(path).host) {
    'thumb.wikimedia.org' => 'Wikimedia Commons',
    'tong.visitkorea.or.kr' => 'VISITKOREA',
    'koreandramalocation.com' => 'Korean Drama Location',
    'stat.ameba.jp' => 'Ameblo',
    _ => super.source,
  };
}

/// Scene image for a specific drama and location.
class KrFrame extends KrStill {
  const KrFrame(
    super.path, {
    super.episode,
    required this.zh,
    required this.en,
    this.locationPage,
    this.pendingReview = false,
  });

  final bool pendingReview;
  final Uri? locationPage;
  @override
  String get externalSource => locationPage?.host ?? super.externalSource;

  final String zh;
  final String en;

  String hint(String language) => language == 'zh' ? zh : en;
}

class KrLocationGuide {
  const KrLocationGuide(
    this.url,
    this.urlZh,
    this.publishers,
    this.zh,
    this.en,
  );
  final Uri url;
  final Uri? urlZh;
  final List<String> publishers;
  final String zh;
  final String en;

  String publisher(String language) =>
      language == 'zh' ? publishers.first : publishers.last;
  String description(String language) => language == 'zh' ? zh : en;
}

class KrStillIndex {
  KrStillIndex(
    this._entries, [
    this.placeNames = const {},
    this.previewLocations = krLocationPreview,
  ]);

  final bool previewLocations;

  final Map<String, String> placeNames;

  final Map<String, dynamic> _entries;
  static KrStillIndex? _cached;
  static Future<KrStillIndex>? _bundle;

  static Future<KrStillIndex> load() async {
    if (_cached != null) return _cached!;
    return _cached = await (_bundle ??= _read());
  }

  static Future<KrStillIndex> _read() async {
    try {
      final data = await rootBundle.loadString('assets/kr_stills.json');
      Map<String, String> names = const {};
      try {
        final places = await rootBundle.loadString(
          'tools/data/place_names_zh.json',
        );
        names = (jsonDecode(places) as Map).cast<String, String>();
      } catch (_) {
        // Keep the database names and camera frames available independently.
      }
      return KrStillIndex(jsonDecode(data) as Map<String, dynamic>, names);
    } catch (_) {
      // Missing artwork must never hide a location.
      return KrStillIndex(const {});
    }
  }

  int? knownEpisode(int? tmdbId, String slug) =>
      (_entries['$tmdbId']?['knownEpisodes'] as Map?)?[slug] as int?;

  KrPlacePhoto? placePhoto(int? tmdbId, String slug) {
    if (!previewLocations || tmdbId == null || slug.isEmpty) return null;
    final path = (_entries['$tmdbId']?['placePhotos'] as Map?)?[slug];
    if (path is! String) return null;
    const sources = [
      'https://tong.visitkorea.or.kr/cms/resource/',
      'https://tong.visitkorea.or.kr/cms/resource_photo/',
      'https://thumb.wikimedia.org/wikipedia/commons/thumb/',
      'https://koreandramalocation.com/wp-content/uploads/',
      'https://kasioda.com/wp-content/uploads/',
      'https://stat.ameba.jp/user_images/',
    ];
    if (!sources.any(path.startsWith)) return null;
    final names = _entries['$tmdbId']?['placePhotoNames'] as Map?;
    return KrPlacePhoto(path, subject: names?[slug] as String?);
  }

  KrFrame? lookup(int? tmdbId, int? episode, String slug) {
    if (tmdbId == null || slug.isEmpty) return null;
    final entry = _entries['$tmdbId'] as Map?;
    final frame = (entry?['frames'] as Map?)?['${episode ?? '-'}:$slug'];
    if (frame is! Map) return null;
    final page = frame['locationPage'] as String?;
    if (page != null && !previewLocations) return null;
    return KrFrame(
      frame['path'],
      locationPage: page == null ? null : Uri.parse(page),
      episode: episode,
      pendingReview: frame['pendingReview'] == true,
      zh: frame['zh'],
      en: frame['en'],
    );
  }

  KrLocationGuide? guide(int? tmdbId, int? episode, String slug) {
    final entry = _entries['$tmdbId'] as Map?;
    final g = (entry?['guides'] as Map?)?['${episode ?? '-'}:$slug'];
    if (g is! Map) return null;
    return KrLocationGuide(
      Uri.parse(g['url']),
      g['urlZh'] == null ? null : Uri.parse(g['urlZh']),
      (g['publisher'] as List).cast<String>(),
      g['zh'],
      g['en'],
    );
  }

  Iterable<Map<String, dynamic>> extraScenes(int id) =>
      ((_entries['$id'] as Map?)?['extraScenes'] as List? ?? const [])
          .cast<Map<String, dynamic>>();

  String? poster(int tmdbId) => (_entries['$tmdbId'] as Map?)?['poster'];

  // Cache across locations from the same episode. These images are strictly
  // for browsing the work and never serve as a camera reference.
  final _artwork = <(int, int?), List<KrStill>>{};

  List<KrStill> artwork(int? tmdbId, int? episode) {
    if (tmdbId == null) return const [];
    return _artwork.putIfAbsent((tmdbId, episode), () {
      final entry = _entries['$tmdbId'] as Map?;
      if (entry == null) return const [];
      final reserved = <String>{
        for (final frame in (entry['frames'] as Map? ?? const {}).values) ...[
          frame['path'],
          ...?(frame['aliases'] as List?)?.cast<String>(),
        ],
      };
      final path = (entry['episodes'] as Map?)?['$episode'];
      return List.unmodifiable([
        if (path is String && reserved.add(path))
          KrStill(path, episode: episode),
        if (episode != null)
          for (final still
              in (entry['episodeStills'] as Map?)?['$episode'] as List? ??
                  const [])
            if (reserved.add(still)) KrStill(still, episode: episode),
        for (final still in entry['stills'] as List? ?? const [])
          if (reserved.add(still)) KrStill(still),
      ]);
    });
  }

  /// Work gallery and legacy artwork detection.
  List<KrStill> gallery(int? tmdbId) {
    final entry = _entries['$tmdbId'] as Map?;
    return [
      for (final path in entry?['stills'] as List? ?? const []) KrStill(path),
      for (final e in (entry?['episodes'] as Map? ?? const {}).entries)
        KrStill(e.value, episode: int.tryParse(e.key)),
      for (final e in (entry?['episodeStills'] as Map? ?? const {}).entries)
        for (final path in e.value as List)
          KrStill(path, episode: int.tryParse(e.key)),
    ];
  }

  bool isCatalogImage(int id, String url) {
    final entry = _entries['$id'] as Map?;
    if (entry == null) return false;
    final path = url.startsWith('${TmdbConfig.imageBaseUrl}/original/')
        ? url.substring('${TmdbConfig.imageBaseUrl}/original'.length)
        : url;
    return (entry['frames'] as Map?)?.values.any((f) => f['path'] == path) ==
            true ||
        entry['poster'] == path ||
        (entry['stills'] as List?)?.contains(path) == true ||
        (entry['episodes'] as Map?)?.containsValue(path) == true ||
        (entry['episodeStills'] as Map?)?.values.any(
              (images) => (images as List).contains(path),
            ) ==
            true;
  }
}
