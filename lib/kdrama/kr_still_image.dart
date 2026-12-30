import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_theme.dart';
import '../data/web_image_proxy.dart';
import '../widgets/reference_image_provider.dart';
import '../l10n/app_localizations.dart';
import '../widgets/image_viewer_screen.dart';
import 'kr_stills.dart';

/// A location citation is separate from image attribution and camera eligibility.
class KrGuideLink extends StatelessWidget {
  const KrGuideLink(this.guide, {super.key});
  final KrLocationGuide guide;

  Future<void> _open(BuildContext context) async {
    try {
      final url = Localizations.localeOf(context).languageCode == 'zh'
          ? guide.urlZh ?? guide.url
          : guide.url;
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {
      // The device may lack a browser.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.msgUnableToOpenLink),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final language = Localizations.localeOf(context).languageCode;
    final description = guide.description(language);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (description.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              description,
              style: const TextStyle(
                fontSize: 13,
                height: 1.5,
                letterSpacing: 0,
              ),
            ),
          ),
        TextButton.icon(
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            alignment: Alignment.centerLeft,
          ),
          icon: const Icon(Icons.open_in_new, size: 16),
          label: Text(
            guide.publisher(language),
            style: const TextStyle(fontSize: 13, letterSpacing: 0),
          ),
          onPressed: () => _open(context),
        ),
      ],
    );
  }
}

/// Keep the entire composition visible in both place sheets and work details.
class KrFramePreview extends StatelessWidget {
  const KrFramePreview({required this.frame, super.key});

  final KrStill frame;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 16 / 9,
    child: KrStillImage(still: frame, large: true, showCredit: true),
  );
}

class KrStillImage extends StatelessWidget {
  const KrStillImage({
    required this.still,
    this.width = 112,
    this.height = 72,
    this.showLabel = true,
    this.large = false,
    this.showCredit = false,
    super.key,
  });

  final KrStill still;
  final double width;
  final double height;
  final bool showLabel;
  final bool large;
  final bool showCredit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final page = switch (still) {
      KrFrame(:final locationPage) => locationPage,
      KrPlacePhoto(:final attributionPage) => attributionPage,
      _ => null,
    };
    final label = switch (still) {
      KrPlacePhoto(:final subject?) when large =>
        '${l10n.krPlacePhoto} · $subject',
      KrPlacePhoto() => l10n.krPlacePhoto,
      KrFrame(pendingReview: true) => l10n.kdramaStillsTitle,
      KrFrame() when still.episode == null || page != null =>
        l10n.krShotReference,
      _ => switch (still.kind) {
        KrImageKind.episode => l10n.kdramaEpisodeStill(still.episode!),
        KrImageKind.series => l10n.kdramaStillsTitle,
        KrImageKind.poster => l10n.kdramaPoster,
      },
    };
    final credit = still.source;
    // FlyHoneyStars prints the site and filming location along the bottom edge.
    final hasCaption = credit == 'FlyHoneyStars';
    final fit = still.poster || still is KrFrame || still is KrPlacePhoto
        ? BoxFit.contain
        : BoxFit.cover;
    const missing = Icon(Icons.image_outlined, color: AppColors.textSecondary);
    final hasPreview = large && still.original != still.thumbnail;
    Widget thumbnail() => Image.network(
      webImageProxy(still.thumbnail),
      fit: fit,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => missing,
    );
    return Semantics(
      button: true,
      label: '$label · $credit',
      child: GestureDetector(
        onTap: () => ImageViewerScreen.show(context, imageUrl: still.original),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(large ? 14 : 8),
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: AppColors.surfaceMuted),
                Image(
                  image: referenceImageProvider(
                    webImageProxy(large ? still.original : still.thumbnail),
                  ),
                  fit: fit,
                  excludeFromSemantics: true,
                  // Reuse the map thumbnail while this exact frame downloads.
                  frameBuilder: hasPreview
                      ? (_, child, frame, _) =>
                            frame == null ? thumbnail() : child
                      : null,
                  errorBuilder: (_, _, _) => hasPreview ? thumbnail() : missing,
                ),
                if (showCredit)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(5),
                        color: Colors.black54,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        child: GestureDetector(
                          onTap: page == null
                              ? null
                              : () => launchUrl(
                                  page,
                                  mode: LaunchMode.externalApplication,
                                ),
                          child: Text(
                            page == null ? credit : '$credit ↗',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (showLabel)
                  Align(
                    alignment: hasCaption
                        ? Alignment.topLeft
                        : Alignment.bottomLeft,
                    child: Container(
                      color: Colors.black.withValues(alpha: 0.68),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: ExcludeSemantics(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: large ? 12 : 10,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class KrStillNote extends StatelessWidget {
  const KrStillNote({required this.sources, super.key});

  final Set<String> sources;

  @override
  Widget build(BuildContext context) => Text(
    '${sources.join(" · ")} · ${AppLocalizations.of(context)!.kdramaStillsNote}',
    style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
  );
}
