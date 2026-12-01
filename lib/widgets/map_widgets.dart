import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/theme.dart';

/// Carto Positron: a low-contrast, light map that fits ParkX's calm green theme.
/// Please review CARTO's usage terms before production/high-volume use.
const osmTileUrl = 'https://{s}.basemaps.cartocdn.com/light_all/{z}/{x}/{y}{r}.png';
const osmUserAgent = 'com.parkx.parkx';

Widget osmTileLayer() => TileLayer(
      urlTemplate: osmTileUrl,
      subdomains: const ['a', 'b', 'c', 'd'],
      userAgentPackageName: osmUserAgent,
    );

Widget osmAttribution() => RichAttributionWidget(
      attributions: [
        TextSourceAttribution('© OpenStreetMap contributors'),
        TextSourceAttribution('© CARTO'),
      ],
    );

Marker myLocationMarker(LatLng point) => Marker(
      point: point,
      width: 26,
      height: 26,
      child: Container(
        decoration: BoxDecoration(
          color: Brand.primary,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Color(0x332D5149), blurRadius: 7)],
        ),
      ),
    );

Marker priceMarker({
  required LatLng point,
  required String label,
  required bool available,
  required bool selected,
  required VoidCallback onTap,
}) {
  final color = available ? Brand.primary : Brand.muted;
  final markerColor = selected ? Brand.ink : color;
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
              color: markerColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white, width: 1.5),
              boxShadow: const [BoxShadow(color: Color(0x332D5149), blurRadius: 5)],
            ),
            child: Text(label, style: const TextStyle(
                color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
          Icon(Icons.arrow_drop_down, size: 18, color: markerColor),
        ],
      ),
    ),
  );
}
