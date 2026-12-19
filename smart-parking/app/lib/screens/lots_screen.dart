import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../core/config.dart';
import '../core/format.dart';
import '../state/session.dart';
import 'active_screen.dart';
import 'common.dart';
import 'pay_screen.dart';

/// Nearby parking on a list or an OpenStreetMap map. Tapping a lot reserves one free slot for you.
class LotsScreen extends StatefulWidget {
  const LotsScreen({super.key, required this.mode});
  final String mode; // 'instant' | 'prebook'

  @override
  State<LotsScreen> createState() => _LotsScreenState();
}

class _LotsScreenState extends State<LotsScreen> {
  final _map = MapController();
  LatLng _me = const LatLng(defaultLat, defaultLng);
  bool _hasGps = false;
  bool _mapView = false;
  bool _loading = true;
  bool _booking = false;
  String? _error;
  List<Lot> _lots = [];
  Lot? _selected;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)),
      );
      _me = LatLng(p.latitude, p.longitude);
      _hasGps = true;
    } catch (_) {/* fall back to central Dhaka */}
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    await _locate();
    try {
      final r = await context.read<Session>().api.get('/lots', query: {'lat': '${_me.latitude}', 'lng': '${_me.longitude}'});
      if (!mounted) return;
      setState(() {
        _lots = (r['lots'] as List).map((e) => Lot.fromJson(Map<String, dynamic>.from(e as Map))).toList();
        _loading = false;
      });
      if (!_hasGps) toast(context, 'Location is off, showing parking around central Dhaka.');
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = errorText(e); });
    }
  }

  Future<DateTime?> _pickArrival() async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(DateTime.now().add(const Duration(minutes: 30))),
      helpText: 'When will you arrive? (within 2 hours)',
    );
    if (t == null) return null;
    final now = DateTime.now();
    var when = DateTime(now.year, now.month, now.day, t.hour, t.minute);
    if (when.isBefore(now)) when = when.add(const Duration(days: 1));
    return when;
  }

  Future<void> _book(Lot lot) async {
    final session = context.read<Session>();
    DateTime? arrival;
    if (widget.mode == 'prebook') {
      arrival = await _pickArrival();
      if (arrival == null) return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(lot.name),
        content: Text(widget.mode == 'instant'
            ? 'One free slot will be locked for you now. Arrive within 15 minutes and tap "I have arrived". If you do not, it is released and you pay nothing.'
            : 'A slot will be locked for you until 15 minutes after ${clock(arrival!)}. Cancelling less than 30 minutes before arrival, or not showing up, costs Tk 20.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lock my slot')),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _booking = true);
    try {
      final r = await session.api.post('/bookings', {
        'lot_id': lot.id,
        'type': widget.mode,
        if (arrival != null) 'arrival_time': arrival.toUtc().toIso8601String(),
      });
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => ActiveScreen(bookingId: r['id'] as String)),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'already_booked' && e.extra['booking_id'] != null) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => ActiveScreen(bookingId: e.extra['booking_id'] as String)),
        );
      } else if (e.code == 'dues_outstanding') {
        await _payDues(e.message);
      } else {
        toast(context, e.message, error: true);
        if (e.code == 'lot_full') _load();
      }
    } finally {
      if (mounted) setState(() => _booking = false);
    }
  }

  Future<void> _payDues(String message) async {
    final r = await context.read<Session>().api.get('/bookings/dues');
    final list = (r['bookings'] as List);
    if (list.isEmpty || !mounted) return;
    final b = Booking.fromJson(Map<String, dynamic>.from(list.first as Map));
    final pay = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Payment due'),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Later')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Pay now')),
        ],
      ),
    );
    if (pay == true && mounted) {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PayScreen(booking: b)));
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.mode == 'instant' ? 'Instant Booking' : 'Pre-Booking';
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            tooltip: _mapView ? 'Show list' : 'Show map',
            icon: Icon(_mapView ? Icons.view_list : Icons.map_outlined),
            onPressed: () => setState(() { _mapView = !_mapView; _selected = null; }),
          ),
          IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: _load),
        ],
        bottom: _booking ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator()) : null,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : _lots.isEmpty
                  ? const Center(child: Text('No parking lots near you yet.'))
                  : (_mapView ? _mapBody() : _listBody()),
    );
  }

  Widget _listBody() => ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _lots.length,
        itemBuilder: (_, i) => _LotCard(lot: _lots[i], onTap: _booking ? null : () => _book(_lots[i])),
      );

  Widget _mapBody() => Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(initialCenter: _me, initialZoom: 13, onTap: (_, __) => setState(() => _selected = null)),
            children: [
              TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: tileUserAgent),
              MarkerLayer(markers: [
                for (final l in _lots)
                  Marker(
                    point: LatLng(l.lat, l.lng),
                    width: 64,
                    height: 40,
                    child: GestureDetector(
                      onTap: () => setState(() => _selected = l),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: l.availableSlots > 0 ? const Color(0xFF0F766E) : Colors.red.shade700,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.white, width: _selected?.id == l.id ? 3 : 1.5),
                        ),
                        child: Text('${l.availableSlots} free', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                if (_hasGps)
                  Marker(point: _me, width: 22, height: 22, child: const DecoratedBox(decoration: BoxDecoration(color: Colors.blue, shape: BoxShape.circle, border: Border.fromBorderSide(BorderSide(color: Colors.white, width: 3))))),
              ]),
              const RichAttributionWidget(attributions: [TextSourceAttribution('© OpenStreetMap contributors')]),
            ],
          ),
          if (_selected != null)
            Positioned(left: 12, right: 12, bottom: 12, child: _LotCard(lot: _selected!, onTap: _booking ? null : () => _book(_selected!))),
        ],
      );
}

class _LotCard extends StatelessWidget {
  const _LotCard({required this.lot, required this.onTap});
  final Lot lot;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final full = lot.availableSlots == 0;
    return Panel(
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: full ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(lot.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    if (lot.address.isNotEmpty) Text(lot.address, style: const TextStyle(color: Colors.black54, fontSize: 12.5)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 14, runSpacing: 4, children: [
                      if (lot.distanceM != null) _Info(Icons.near_me_outlined, distance(lot.distanceM)),
                      _Info(Icons.event_seat_outlined, '${lot.totalSlots} total'),
                      _Info(Icons.payments_outlined, '${taka(lot.ratePerBlock)} / ${lot.blockMinutes} min'),
                    ]),
                  ],
                ),
              ),
              Column(
                children: [
                  Text('${lot.availableSlots}', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: full ? Colors.red.shade700 : const Color(0xFF0F766E))),
                  Text(full ? 'full' : 'free', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 15, color: Colors.black54),
        const SizedBox(width: 4),
        Text(text, style: const TextStyle(fontSize: 12.5)),
      ]);
}
