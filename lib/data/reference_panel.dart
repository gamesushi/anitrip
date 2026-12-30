import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Public builds do not fetch third-party location previews.
const krLocationPreview =
    !kIsWeb &&
    bool.fromEnvironment('KR_LOCATION_PREVIEW', defaultValue: !kReleaseMode);

/// A reviewed panel of a multi-frame location guide. The fragment travels
/// with the plan and cache key, but is never sent to the publisher.
class ReferencePanel {
  const ReferencePanel._(this.x, this.y, this.width, this.height, this.digest);

  final int x, y, width, height;
  final String digest;

  static String? recapSource(String url) {
    if (url.startsWith('https://image.idntimes.com/post/')) return 'IDN Times';
    if (url.startsWith('https://img.kversal.com/drama-places/')) {
      return 'Kversal';
    }
    if (url.startsWith('https://lynnjourney.com/wp-content/uploads/')) {
      return 'Lynn Journey';
    }
    if (_verdict.hasMatch(url)) return 'The Fangirl Verdict';
    if (url.startsWith(
      'https://kjtamusings.wordpress.com/wp-content/uploads/',
    )) {
      return 'kjtamusings';
    }
    if (_current.hasMatch(url)) return 'DramaCurrent';
    return null;
  }

  static final _verdict = RegExp(
    r'^https://(?:i[0-2]\.wp\.com/)?thefangirlverdict\.com/wp-content/uploads/',
  );

  static final _current = RegExp(
    r'^https://(?:i[0-2]\.wp\.com/)?dramacurrent\.com/wp-content/uploads/',
  );

  // Some hosts also serve older, standalone photos. Only route their
  // signed frame URLs through the crop and digest checks.
  static const _comparisonHosts = {
    'stat.ameba.jp',
    'blogger.googleusercontent.com',
    'img.judyer.com',
    'archidrama.wordpress.com',
    'thumbnews.nateimg.co.kr',
    'image.starnewskorea.com',
    'cf.creatrip.com',
    'pimg.1px.tw',
    'dramachroniclesblog.wordpress.com',
    'i0.wp.com',
    'blog-imgs-140.fc2.com',
    'live.staticflickr.com',
    'koreandramalocation.com',
    'www.hellokpop.com',
    'www.mcst.go.kr',
    'sukimamalife.com',
    'paekhyangha.com',
    'image.xportsnews.com',
    'file.osen.co.kr',
    'www.wandeehouse.com',
    'img2.sbs.co.kr',
    'judyer.com',
  };

  static bool isGuide(String url) =>
      (url.startsWith('https://') &&
          url.contains('#xywh=') &&
          _comparisonHosts.contains(Uri.tryParse(url)?.host)) ||
      recapSource(url) != null ||
      url.startsWith(
        'https://koreatravelart.wordpress.com/wp-content/uploads/',
      ) ||
      url.startsWith('https://lilytogo.com/wp-content/uploads/pixnet/');

  static final _format = RegExp(
    r'^xywh=pixel:(\d{1,5}),(\d{1,5}),(\d{1,5}),(\d{1,5})&sha256=([a-f0-9]{64})$',
  );

  static ReferencePanel? parse(Uri uri) {
    if (!isGuide(uri.toString())) return null;
    final match = _format.firstMatch(uri.fragment);
    if (match == null) return null;
    return ReferencePanel._(
      int.parse(match[1]!),
      int.parse(match[2]!),
      int.parse(match[3]!),
      int.parse(match[4]!),
      match[5]!,
    );
  }

  Uint8List? _extract(Uint8List bytes) {
    if (sha256.convert(bytes).toString() != digest) return null;
    final decoder = img.findDecoderForData(bytes);
    final info = decoder?.startDecode(bytes);
    if (info == null ||
        info.width * info.height > 16000000 ||
        width == 0 ||
        height == 0 ||
        x + width > info.width ||
        y + height > info.height) {
      return null;
    }
    final image = decoder?.decodeFrame(0);
    if (image == null) return null;
    final whole = x == 0 && y == 0 && width == image.width && height == image.height;
    final panel = whole
        ? image
        : img.copyCrop(image, x: x, y: y, width: width, height: height);
    return img.encodePng(panel, level: 1);
  }

  Future<Uint8List?> extract(Uint8List bytes) => compute(_extract, bytes);
}
