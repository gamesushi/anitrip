import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_theme.dart';
import '../../l10n/app_localizations.dart';
import '../../widgets/image_load_limiter.dart';
import '../explore_work_item.dart';
import '../poster_resolver.dart';
import 'localized_title.dart';
import 'work_card.dart';

/// Large swipeable cards for a few featured works at the top of Explore.
/// Pages turn by themselves every few seconds until the user touches them.
class FeaturedCarousel extends StatefulWidget {
  const FeaturedCarousel({
    required this.items,
    required this.onWorkTap,
    this.posterResolver,
    this.imageLoadLimiter,
    this.autoAdvance = const Duration(seconds: 6),
    super.key,
  });

  final List<ExploreWorkItem> items;
  final ValueChanged<ExploreWorkItem> onWorkTap;
  final PosterResolver? posterResolver;
  final ImageLoadLimiter? imageLoadLimiter;

  /// Zero turns auto-advance off.
  final Duration autoAdvance;

  static const height = 196.0;

  @override
  State<FeaturedCarousel> createState() => _FeaturedCarouselState();
}

class _FeaturedCarouselState extends State<FeaturedCarousel> {
  final _controller = PageController(viewportFraction: 0.9);
  Timer? _timer;
  int _page = 0;
  bool _userTouched = false;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  void _arm() {
    _timer?.cancel();
    if (widget.autoAdvance == Duration.zero ||
        _userTouched ||
        widget.items.length < 2) {
      return;
    }
    _timer = Timer.periodic(widget.autoAdvance, (_) {
      if (!mounted || !_controller.hasClients) return;
      // Respect the system "reduce motion" setting: jump instead of slide.
      final next = (_page + 1) % widget.items.length;
      if (MediaQuery.of(context).disableAnimations) {
        _controller.jumpToPage(next);
      } else {
        _controller.animateToPage(
          next,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      children: [
        SizedBox(
          height: FeaturedCarousel.height,
          child: Listener(
            onPointerDown: (_) {
              _userTouched = true;
              _timer?.cancel();
            },
            child: PageView.builder(
              key: const ValueKey('explore-featured'),
              controller: _controller,
              itemCount: widget.items.length,
              onPageChanged: (page) => setState(() => _page = page),
              itemBuilder: (context, index) {
                final item = widget.items[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: _FeaturedCard(
                    item: item,
                    label: l10n.exploreFeaturedLabel,
                    pointLabel: item.pointCount == null
                        ? null
                        : l10n.exploreFeaturedPoints(item.pointCount!),
                    posterResolver: widget.posterResolver,
                    imageLoadLimiter: widget.imageLoadLimiter,
                    onTap: () => widget.onWorkTap(item),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < widget.items.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _page ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == _page ? AppColors.accent : AppColors.border,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _FeaturedCard extends StatelessWidget {
  const _FeaturedCard({
    required this.item,
    required this.label,
    required this.onTap,
    this.pointLabel,
    this.posterResolver,
    this.imageLoadLimiter,
  });

  final ExploreWorkItem item;
  final String label;
  final String? pointLabel;
  final PosterResolver? posterResolver;
  final ImageLoadLimiter? imageLoadLimiter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      color: AppColors.surfaceMuted,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            WorkPoster(
              item: item,
              posterResolver: posterResolver,
              imageLoadLimiter: imageLoadLimiter,
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00000000), Color(0xCC000000)],
                  stops: [0.35, 1],
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 14,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      child: Text(
                        label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  LocalizedTitle(
                    item: item,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0,
                    ),
                  ),
                  if (pointLabel != null || item.city != null)
                    Text(
                      [?pointLabel, ?item.city].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xDDFFFFFF),
                        fontSize: 13,
                        letterSpacing: 0,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
