import 'dart:async';

import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../l10n/app_localizations.dart';
import 'favorites_store.dart';

/// A heart that adds or removes one favourite. Give it either [work] or
/// [point].
class FavoriteButton extends StatefulWidget {
  const FavoriteButton({
    this.work,
    this.point,
    this.store,
    this.size = 22,
    this.onDark = false,
    super.key,
  }) : assert((work == null) != (point == null));

  final FavoriteWork? work;
  final FavoritePoint? point;
  final FavoritesStore? store;
  final double size;

  /// Drawn on a photo: white heart on a dark disc.
  final bool onDark;

  @override
  State<FavoriteButton> createState() => _FavoriteButtonState();
}

class _FavoriteButtonState extends State<FavoriteButton> {
  late final FavoritesStore _store = widget.store ?? FavoritesStore.instance;

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    unawaited(_store.ensureLoaded());
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool get _on {
    final work = widget.work;
    return work != null
        ? _store.hasWork(work.key)
        : _store.hasPoint(widget.point!.pointId);
  }

  Future<void> _toggle() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final l10n = AppLocalizations.of(context)!;
    final work = widget.work;
    final added = work != null
        ? await _store.toggleWork(work)
        : await _store.togglePoint(widget.point!);
    messenger
      ?..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(added ? l10n.favoriteAdded : l10n.favoriteRemoved),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final on = _on;
    final icon = Icon(
      on ? Icons.favorite : Icons.favorite_border,
      size: widget.size,
      color: on
          ? AppColors.accent
          : (widget.onDark ? Colors.white : AppColors.textSecondary),
    );
    final button = IconButton(
      key: const ValueKey('favorite-button'),
      tooltip: on ? l10n.favoriteRemove : l10n.favoriteAdd,
      onPressed: _toggle,
      visualDensity: VisualDensity.compact,
      padding: widget.onDark ? EdgeInsets.zero : null,
      constraints: widget.onDark
          ? BoxConstraints.tightFor(
              width: widget.size + 14,
              height: widget.size + 14,
            )
          : null,
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        transitionBuilder: (child, animation) =>
            ScaleTransition(scale: animation, child: child),
        child: KeyedSubtree(key: ValueKey(on), child: icon),
      ),
    );
    if (!widget.onDark) return button;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        shape: BoxShape.circle,
      ),
      child: button,
    );
  }
}
