import 'dart:async';

import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../kdrama/drama.dart';
import '../kdrama/kdrama_detail_screen.dart';
import '../kdrama/kr_spots_controller.dart';
import '../kdrama/tmdb_client.dart';
import '../l10n/app_localizations.dart';
import '../settings/legal_document_screen.dart';
import '../settings/legal_documents.dart';

/// 韩剧板块的探索页首页：搜索、搜索结果、地区入口。
class KDramaHome extends StatefulWidget {
  const KDramaHome({required this.onOpenMap, this.client, super.key});

  /// 点地区时，切到地图页。
  final VoidCallback onOpenMap;

  /// 测试时换成假的客户端。
  final TmdbClient? client;

  @override
  State<KDramaHome> createState() => _KDramaHomeState();
}

enum _SearchState { idle, loading, done, failed }

class _KDramaHomeState extends State<KDramaHome> {
  late final TmdbClient _client = widget.client ?? TmdbClient();
  final _controller = TextEditingController();
  Timer? _debounce;
  int _requestId = 0;
  _SearchState _state = _SearchState.idle;
  List<Drama> _results = const [];

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    if (text.trim().isEmpty) {
      _requestId++;
      setState(() {
        _state = _SearchState.idle;
        _results = const [];
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(text));
  }

  Future<void> _search(String text) async {
    final id = ++_requestId;
    final language = tmdbLanguageFor(Localizations.localeOf(context));
    setState(() => _state = _SearchState.loading);
    try {
      final results = await _client.search(text, language: language);
      if (!mounted || id != _requestId) return;
      setState(() {
        _results = results;
        _state = _SearchState.done;
      });
    } catch (_) {
      if (!mounted || id != _requestId) return;
      setState(() {
        _results = const [];
        _state = _SearchState.failed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final regions = [
      l10n.regionSeoul,
      l10n.regionBusan,
      l10n.regionIncheon,
      l10n.regionGangwon,
      l10n.regionGyeonggi,
      l10n.regionJeju,
    ];
    const titleStyle = TextStyle(
      color: AppColors.textPrimary,
      fontSize: 16,
      fontWeight: FontWeight.w700,
    );
    return Padding(
      key: const ValueKey('kdrama-home'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.kdramaHeroTitle,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.kdramaHeroSubtitle,
            style: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('kdrama-search-field'),
            controller: _controller,
            onChanged: _onChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: l10n.kdramaSearchHint,
              prefixIcon: const Icon(Icons.search),
              isDense: true,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          if (!_client.isConfigured)
            _Notice(l10n.kdramaTokenMissing)
          else
            _buildResults(l10n),
          const SizedBox(height: 20),
          Text(l10n.kdramaRegionsTitle, style: titleStyle),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final name in regions)
                ActionChip(label: Text(name), onPressed: widget.onOpenMap),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            l10n.kdramaTmdbCredit,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
          ),
          TextButton(
            key: const ValueKey('kdrama-data-sources'),
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () =>
                LegalDocumentScreen.open(context, LegalDocument.dataSources),
            child: Text(
              LegalDocumentContent.title(
                LegalDocument.dataSources,
                Localizations.localeOf(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResults(AppLocalizations l10n) {
    switch (_state) {
      case _SearchState.idle:
        return Text(
          l10n.kdramaComingSoon,
          style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
        );
      case _SearchState.loading:
        return const Padding(
          padding: EdgeInsets.all(12),
          child: Center(child: CircularProgressIndicator()),
        );
      case _SearchState.failed:
        return _Notice(l10n.kdramaSearchFailed);
      case _SearchState.done:
        if (_results.isEmpty) return _Notice(l10n.kdramaNoResults);
        return Column(
          children: [
            for (final drama in _results)
              _DramaTile(
                drama: drama,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (detailContext) => KDramaDetailScreen(
                      drama: drama,
                      client: _client,
                      onViewOnMap: () {
                        krSpotsController.filterDrama(drama.tmdbId);
                        Navigator.of(detailContext).pop();
                        widget.onOpenMap();
                      },
                    ),
                  ),
                ),
              ),
          ],
        );
    }
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      text,
      style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
    ),
  );
}

class _DramaTile extends StatelessWidget {
  const _DramaTile({required this.drama, required this.onTap});
  final Drama drama;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final poster = tmdbImageUrl(drama.posterPath, size: 'w185');
    final subtitle = [
      if (drama.originalName.isNotEmpty && drama.originalName != drama.name)
        drama.originalName,
      if (drama.year != null) '${drama.year}',
    ].join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
      leading: SizedBox(
        width: 46,
        height: 68,
        child: poster == null
            ? const ColoredBox(
                color: AppColors.surface,
                child: Icon(Icons.movie_outlined),
              )
            : Image.network(
                poster,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
              ),
      ),
      title: Text(drama.name),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
    );
  }
}
