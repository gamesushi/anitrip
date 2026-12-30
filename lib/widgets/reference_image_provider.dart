import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../data/anitabi_image_fetcher.dart';
import '../data/reference_panel.dart';

ImageProvider referenceImageProvider(String url) =>
    ReferencePanel.isGuide(url) ? _PanelImage(url) : NetworkImage(url);

/// Share Flutter's decoded image cache between place cards and the camera.
/// Offline downloads and the full-screen viewer use the same byte loader.
class _PanelImage extends ImageProvider<_PanelImage> {
  const _PanelImage(this.url);
  final String url;

  @override
  Future<_PanelImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _PanelImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final data = await fetchAnitabiImageBytes(url);
    if (data == null) throw StateError('Reference panel unavailable');
    final bytes = data is Uint8List ? data : Uint8List.fromList(data);
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) => other is _PanelImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
