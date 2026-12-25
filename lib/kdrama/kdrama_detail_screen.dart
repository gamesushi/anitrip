import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../l10n/app_localizations.dart';
import 'drama.dart';
import 'tmdb_client.dart';

/// 韩剧作品详情：海报、三种语言名称、年份、简介、演员、取景地数量。
class KDramaDetailScreen extends StatefulWidget {
  const KDramaDetailScreen({required this.drama, this.client, super.key});

  /// 搜索结果里带来的基本信息，进页面后再补全详情。
  final Drama drama;
  final TmdbClient? client;

  @override
  State<KDramaDetailScreen> createState() => _KDramaDetailScreenState();
}

class _KDramaDetailScreenState extends State<KDramaDetailScreen> {
  late Drama _drama = widget.drama;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _loadDetail(tmdbLanguageFor(Localizations.localeOf(context)));
  }

  Future<void> _loadDetail(String language) async {
    final client = widget.client ?? TmdbClient();
    try {
      final full = await client.detail(widget.drama.tmdbId, language: language);
      if (mounted) setState(() => _drama = full);
    } catch (_) {
      // 补全失败就继续显示搜索结果里已有的信息。
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final drama = _drama;
    final poster = tmdbImageUrl(drama.posterPath);
    const body = TextStyle(color: AppColors.textPrimary, fontSize: 14);
    const heading = TextStyle(
      color: AppColors.textPrimary,
      fontSize: 16,
      fontWeight: FontWeight.w700,
    );
    final names = drama.displayNames;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(drama.name)),
      body: ListView(
        key: const ValueKey('kdrama-detail'),
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (poster != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    poster,
                    width: 120,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        const SizedBox(width: 120, height: 180),
                  ),
                ),
              if (poster != null) const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < names.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          names[i],
                          style: i == 0
                              ? const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                )
                              : body,
                        ),
                      ),
                    if (drama.year != null) Text('${drama.year}', style: body),
                    const SizedBox(height: 8),
                    // 取景地数据在 Phase 3 接入，现在都是 0。
                    Text(
                      l10n.kdramaSpotsCount(0),
                      key: const ValueKey('kdrama-spots-count'),
                      style: body,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (drama.overview.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(l10n.kdramaOverviewTitle, style: heading),
            const SizedBox(height: 6),
            Text(drama.overview, style: body),
          ],
          if (drama.cast.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(l10n.kdramaCastTitle, style: heading),
            const SizedBox(height: 6),
            for (final member in drama.cast)
              Text(
                member.character.isEmpty
                    ? member.name
                    : '${member.name}  ·  ${member.character}',
                style: body,
              ),
          ],
          const SizedBox(height: 24),
          Text(
            l10n.kdramaTmdbCredit,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
          ),
        ],
      ),
    );
  }
}
