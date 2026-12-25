import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_theme.dart';

/// The user's position on a map: a dot, with an arrow once the heading is known.
class CurrentLocationMarker extends StatelessWidget {
  const CurrentLocationMarker({this.heading, super.key});

  /// Direction of travel in degrees from north; null shows a plain dot.
  final double? heading;

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: AppColors.accent,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
      ),
    );
    final angle = heading;
    return Center(
      child: angle == null
          ? dot
          : Transform.rotate(
              key: const ValueKey('current-location-heading'),
              angle: angle * math.pi / 180,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    top: -4,
                    child: Icon(
                      Icons.navigation,
                      size: 18,
                      color: AppColors.accent,
                      shadows: const [
                        Shadow(color: Colors.white, blurRadius: 3),
                      ],
                    ),
                  ),
                  dot,
                ],
              ),
            ),
    );
  }
}
