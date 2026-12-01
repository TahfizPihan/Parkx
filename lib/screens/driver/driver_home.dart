import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/app_state.dart';
import '../../services/location_service.dart';
import '../../services/repository.dart';
import '../../widgets/common.dart';
import '../../widgets/map_widgets.dart';
import '../shared/profile_tab.dart';
import 'bookings_tab.dart';
import 'spot_detail.dart';

class DriverHome extends StatefulWidget {
  const DriverHome({super.key});

  @override
  State<DriverHome> createState() => _DriverHomeState();
}

class _DriverHomeState extends State<DriverHome> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [ExploreTab(), BookingsTab(), ProfileTab()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.search), label: 'Find parking'),
          NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined), label: 'Bookings'),
          NavigationDestination(
              icon: Icon(Icons.person_outline), label: 'Profile'),
        ],
      ),
    );
  }
}

class ExploreTab extends StatefulWidget {
  const ExploreTab({super.key});

  @override
  State<ExploreTab> createState() => _ExploreTabState();
}

class _ExploreTabState extends State<ExploreTab> {
  late final Stream<List<ParkingSpot>> _spots;
  final _mapController = MapController();

  LatLng _me = dhakaCenter;
  bool _hasLocation = false;
  bool _mapView = false;
  String _query = '';
  ParkingSpot? _selected;

  @override
  void initState() {
    super.initState();
    _spots = context.read<Repository>().approvedSpots();
    _locate();
  }

  Future<void> _locate() async {
    final pos = await currentLocationOrNull();
    if (!mounted) return;
    if (pos == null) {
      showMessage(context,
          'Location unavailable - showing parking around central Dhaka.');
      return;
    }
    setState(() {
      _me = pos;
      _hasLocation = true;
    });
    if (_mapView) _mapController.move(pos, 14);
  }

  double _distance(ParkingSpot s) =>
      distanceKm(_me.latitude, _me.longitude, s.lat, s.lng);

  void _open(ParkingSpot spot) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SpotDetailScreen(spot: spot, distanceKm: _distance(spot)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final name = context.watch<AppState>().profile?.name.split(' ').first ?? '';

    return Scaffold(
      appBar: AppBar(
        title: Text(name.isEmpty ? 'Find parking' : 'Hi, $name'),
        actions: [
          IconButton(
            tooltip: 'Use my location',
            icon: Icon(_hasLocation ? Icons.my_location : Icons.location_searching),
            onPressed: _locate,
          ),
          IconButton(
            tooltip: _mapView ? 'Show list' : 'Show map',
            icon: Icon(_mapView ? Icons.view_list_outlined : Icons.map_outlined),
            onPressed: () => setState(() {
              _mapView = !_mapView;
              _selected = null;
            }),
          ),
        ],
      ),
      body: StreamBody<List<ParkingSpot>>(
        stream: _spots,
        builder: (context, all) {
          final q = _query.trim().toLowerCase();
          final spots = all
              .where((s) =>
                  q.isEmpty ||
                  s.name.toLowerCase().contains(q) ||
                  s.address.toLowerCase().contains(q))
              .toList()
            ..sort((a, b) => _distance(a).compareTo(_distance(b)));

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  decoration: inputDeco('Search by name or area',
                      icon: Icons.search),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              Expanded(
                child: _mapView ? _map(spots) : _list(spots, all.isEmpty),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _list(List<ParkingSpot> spots, bool noneExist) {
    if (spots.isEmpty) {
      return EmptyState(
        icon: Icons.local_parking_outlined,
        title: noneExist ? 'No parking listed yet' : 'No matches',
        subtitle: noneExist
            ? 'Parking owners are adding spaces. Check back soon.'
            : 'Try a different name or area.',
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      itemCount: spots.length,
      itemBuilder: (_, i) => SpotCard(
        spot: spots[i],
        distance: _distance(spots[i]),
        onTap: () => _open(spots[i]),
      ),
    );
  }

  Widget _map(List<ParkingSpot> spots) {
    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: _me,
            initialZoom: 13,
            onTap: (_, __) => setState(() => _selected = null),
          ),
          children: [
            osmTileLayer(),
            MarkerLayer(markers: [
              for (final s in spots)
                priceMarker(
                  point: LatLng(s.lat, s.lng),
                  label: money(s.pricePerHour),
                  available: s.bookable,
                  selected: _selected?.id == s.id,
                  onTap: () => setState(() => _selected = s),
                ),
              if (_hasLocation) myLocationMarker(_me),
            ]),
            osmAttribution(),
          ],
        ),
        if (_selected != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: SpotCard(
              spot: _selected!,
              distance: _distance(_selected!),
              onTap: () => _open(_selected!),
            ),
          ),
      ],
    );
  }
}
