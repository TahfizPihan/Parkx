import 'package:flutter/material.dart';

import '../core/theme.dart';

/// The ParkX parking-pin/parking-bay mark, used consistently in the app UI.
class ParkXMark extends StatelessWidget {
  const ParkXMark({super.key, this.size = 48});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Brand.primary,
          borderRadius: BorderRadius.circular(size * .29),
          boxShadow: [
            BoxShadow(
              color: Brand.primary.withAlpha(35),
              blurRadius: size * .28,
              offset: Offset(0, size * .08),
            ),
          ],
        ),
        child: Icon(
          Icons.local_parking_rounded,
          color: const Color(0xFFF7FBF8),
          size: size * .63,
        ),
      );
}
