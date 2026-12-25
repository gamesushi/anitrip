import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

/// Metric scale bar for a [FlutterMap]; goes in its `children`. Dark lines
/// with a light halo, so it reads over both light and dark tiles.
class MapScaleBar extends StatelessWidget {
  const MapScaleBar({
    this.alignment = Alignment.bottomLeft,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 0, 16),
    super.key,
  });

  final Alignment alignment;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Scalebar(
        key: const ValueKey('map-scale-bar'),
        alignment: alignment,
        padding: padding,
        length: ScalebarLength.s,
        lineColor: const Color(0xFF3A3F45),
        strokeWidth: 2,
        lineHeight: 4,
        textStyle: const TextStyle(
          color: Color(0xFF3A3F45),
          fontSize: 11,
          fontWeight: FontWeight.w700,
          shadows: [
            Shadow(color: Colors.white, blurRadius: 3),
            Shadow(color: Colors.white, blurRadius: 3),
          ],
        ),
      ),
    );
  }
}
