import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../l10n/app_localizations.dart';
import 'favorite_import.dart';
import 'favorites_store.dart';

/// Asks for a Bangumi or AniList user name and which lists to bring in,
/// then adds those works to the favourites.
class FavoriteImportSheet extends StatefulWidget {
  const FavoriteImportSheet({required this.store, this.importer, super.key});

  final FavoritesStore store;
  final FavoriteImporter? importer;

  static Future<int?> show(BuildContext context, FavoritesStore store) {
    return showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FavoriteImportSheet(store: store),
      ),
    );
  }

  @override
  State<FavoriteImportSheet> createState() => _FavoriteImportSheetState();
}

class _FavoriteImportSheetState extends State<FavoriteImportSheet> {
  late final FavoriteImporter _importer = widget.importer ?? FavoriteImporter();
  final _user = TextEditingController();
  var _source = FavoriteSource.bangumi;
  final Set<FavoriteList> _lists = {FavoriteList.wish, FavoriteList.done};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _user.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    final l10n = AppLocalizations.of(context)!;
    if (_user.text.trim().isEmpty || _lists.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final works = await _importer.fetch(
        source: _source,
        userName: _user.text,
        lists: _lists,
      );
      final added = await addImportedFavorites(widget.store, works);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.favoriteImportDone(added, works.length))),
      );
      Navigator.of(context).pop(added);
    } on FavoriteImportException catch (e) {
      setState(
        () => _error = switch (e.kind) {
          'notFound' => l10n.favoriteImportNotFound,
          'network' => l10n.accountOffline,
          _ => l10n.favoriteImportFailed,
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final listLabels = {
      FavoriteList.wish: l10n.favoriteImportWish,
      FavoriteList.watching: l10n.favoriteImportWatching,
      FavoriteList.done: l10n.favoriteImportDoneList,
    };
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.favoriteImportTitle,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.favoriteImportIntro,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            SegmentedButton<FavoriteSource>(
              segments: const [
                ButtonSegment(
                  value: FavoriteSource.bangumi,
                  label: Text('Bangumi'),
                ),
                ButtonSegment(
                  value: FavoriteSource.anilist,
                  label: Text('AniList'),
                ),
              ],
              selected: {_source},
              onSelectionChanged: (v) => setState(() => _source = v.single),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('favorite-import-user'),
              controller: _user,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.favoriteImportUser,
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => _import(),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final list in FavoriteList.values)
                  FilterChip(
                    label: Text(listLabels[list]!),
                    selected: _lists.contains(list),
                    onSelected: (on) => setState(
                      () => on ? _lists.add(list) : _lists.remove(list),
                    ),
                  ),
              ],
            ),
            if (_source == FavoriteSource.anilist)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  l10n.favoriteImportAnilistNote,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('favorite-import-run'),
              onPressed: _busy ? null : _import,
              child: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.favoriteImportRun),
            ),
          ],
        ),
      ),
    );
  }
}
