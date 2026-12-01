import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/theme.dart';

/// OpenStreetMap raster tiles. Fine for an MVP/demo; for heavy production
/// traffic switch to a paid tile provider (the URL is the only change).
const osmTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const osmUserAgent = 'com.parkx.parkx';

Widget osmTileLayer() =>
    TileLayer(urlTemplate: osmTileUrl, userAgentPackageName: osmUserAgent);

Widget osmAttribution() => RichAttributionWidget(
      attributions: [TextSourceAttribution('OpenStreetMap contributors')],
    );

/// Blue dot for the user's own position.
Marker myLocationMarker(LatLng point) => Marker(
      point: point,
      width: 26,
      height: 26,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF2563EB),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
        ),
      ),
    );

/// Price bubble used for parking spots on the map.
Marker priceMarker({
  required LatLng point,
  required String label,
  required bool available,
  required bool selected,
  required VoidCallback onTap,
}) {
  final color = available ? Brand.primary : Brand.muted;
  return Marker(
    point: point,
    width: 74,
    height: 46,
    alignment: Alignment.topCenter,
    child: GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: selected ? Brand.ink : color,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white, width: 1.5),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 5)],
            ),
            child: Text(label,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700)),
          ),
          Icon(Icons.arrow_drop_down,
              size: 18, color: selected ? Brand.ink : color),
        ],
      ),
    ),
  );
}
