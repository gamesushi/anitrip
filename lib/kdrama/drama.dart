import 'package:flutter/foundation.dart';

/// 一部韩剧（来自 TMDB）。
@immutable
class Drama {
  const Drama({
    required this.tmdbId,
    required this.name,
    this.originalName = '',
    this.nameZh = '',
    this.nameKo = '',
    this.nameEn = '',
    this.overview = '',
    this.posterPath,
    this.backdropPath,
    this.firstAirDate,
    this.cast = const [],
    this.stills = const [],
    this.updatedAt,
  });

  final int tmdbId;

  /// 按当前语言取到的名称。
  final String name;
  final String originalName;

  /// 三种语言的名称，没有就是空串。
  final String nameZh;
  final String nameKo;
  final String nameEn;
  final String overview;
  final String? posterPath;
  final String? backdropPath;
  final DateTime? firstAirDate;
  final List<CastMember> cast;

  /// 剧照（TMDB 的 backdrops）：图片路径，按评分从高到低。
  final List<String> stills;

  /// 从 TMDB 取这份数据的时间。
  final DateTime? updatedAt;

  int? get year => firstAirDate?.year;

  /// 页面链接用的短名：`goblin`、`crash-landing-on-you`。没有英文名时用 TMDB id。
  String get slug {
    final base = (nameEn.isNotEmpty ? nameEn : originalName)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return base.isEmpty ? 'tmdb-$tmdbId' : base;
  }

  /// 详情页里的三行名称（中文、韩文、英文），去掉空的和重复的。
  List<String> get displayNames {
    final seen = <String>{};
    return [
      nameZh,
      nameKo,
      nameEn,
      name,
    ].where((n) => n.isNotEmpty && seen.add(n)).toList(growable: false);
  }
}

@immutable
class CastMember {
  const CastMember({required this.name, this.character = '', this.photoPath});

  final String name;
  final String character;
  final String? photoPath;
}
