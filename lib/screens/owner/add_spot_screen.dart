import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../services/app_state.dart';
import '../../services/location_service.dart';
import '../../services/repository.dart';
import '../../widgets/common.dart';
import '../../widgets/map_widgets.dart';

class AddSpotScreen extends StatefulWidget {
  const AddSpotScreen({super.key});

  @override
  State<AddSpotScreen> createState() => _AddSpotScreenState();
}

class _AddSpotScreenState extends State<AddSpotScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _price = TextEditingController();
  final _slots = TextEditingController();
  final _mapController = MapController();
  final _amenities = <String>{};

  LatLng _center = dhakaCenter;
  LatLng? _pin;
  bool _busy = false;
  bool _pinError = false;

  @override
  void initState() {
    super.initState();
    _useMyLocation(silent: true);
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _price.dispose();
    _slots.dispose();
    super.dispose();
  }

  Future<void> _useMyLocation({bool silent = false}) async {
    final pos = await currentLocationOrNull();
    if (!mounted) return;
    if (pos == null) {
      if (!silent) {
        showMessage(context, 'Location unavailable. Tap the map to place the pin.');
      }
      return;
    }
    setState(() {
      _center = pos;
      if (!silent) {
        _pin = pos;
        _pinError = false;
      }
    });
    _mapController.move(pos, 16);
  }

  Future<void> _submit() async {
    final okForm = _formKey.currentState!.validate();
    if (_pin == null) setState(() => _pinError = true);
    if (!okForm || _pin == null) return;

    final owner = context.read<AppState>().profile!;
    final repo = context.read<Repository>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _busy = true);
    try {
      await repo.addSpot(
        owner: owner,
        name: _name.text.trim(),
        address: _address.text.trim(),
        lat: _pin!.latitude,
        lng: _pin!.longitude,
        pricePerHour: int.parse(_price.text.trim()),
        totalSlots: int.parse(_slots.text.trim()),
        amenities: _amenities.toList(),
      );
      navigator.pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
            content: Text('Submitted. An admin will review your listing.')));
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add parking spot')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tint(Brand.primary, 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline, color: Brand.primary, size: 20),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'New listings are reviewed by an admin before drivers can see them.',
                      style: TextStyle(fontSize: 12.5, color: Brand.primary),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: inputDeco('Spot name',
                  icon: Icons.local_parking, hint: 'e.g. Gulshan Parking Hub'),
              validator: (v) => (v == null || v.trim().length < 3)
                  ? 'Enter a name (3+ characters)'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _address,
              maxLines: 2,
              decoration: inputDeco('Address / landmark',
                  icon: Icons.location_on_outlined),
              validator: (v) => (v == null || v.trim().length < 5)
                  ? 'Enter the address'
                  : null,
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _price,
                    keyboardType: TextInputType.number,
                    decoration: inputDeco('Price / hour (৳)'),
                    validator: (v) {
                      final n = int.tryParse((v ?? '').trim());
                      return (n == null || n < 1 || n > 100000)
                          ? '1 - 100000'
                          : null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _slots,
                    keyboardType: TextInputType.number,
                    decoration: inputDeco('Total slots'),
                    validator: (v) {
                      final n = int.tryParse((v ?? '').trim());
                      return (n == null || n < 1 || n > 1000)
                          ? '1 - 1000'
                          : null;
                    },
                  ),
                ),
              ],
            ),
            const SectionTitle('Amenities'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in amenityOptions)
                  FilterChip(
                    label: Text(a),
                    selected: _amenities.contains(a),
                    onSelected: (on) => setState(() {
                      if (on) {
                        _amenities.add(a);
                      } else {
                        _amenities.remove(a);
                      }
                    }),
                  ),
              ],
            ),
            SectionTitle(
              'Pin the location',
              trailing: TextButton.icon(
                onPressed: () => _useMyLocation(),
                icon: const Icon(Icons.my_location, size: 18),
                label: const Text('Use my location'),
              ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                height: 260,
                child: FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: _center,
                    initialZoom: 14,
                    onTap: (_, point) => setState(() {
                      _pin = point;
                      _pinError = false;
                    }),
                  ),
                  children: [
                    osmTileLayer(),
                    if (_pin != null)
                      MarkerLayer(markers: [
                        Marker(
                          point: _pin!,
                          width: 44,
                          height: 44,
                          alignment: Alignment.topCenter,
                          child: const Icon(Icons.location_pin,
                              size: 44, color: Brand.danger),
                        ),
                      ]),
                    osmAttribution(),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _pin == null
                  ? (_pinError
                      ? 'Tap the map to drop the pin.'
                      : 'Tap the map to drop a pin on your parking entrance.')
                  : 'Pin set: ${_pin!.latitude.toStringAsFixed(5)}, ${_pin!.longitude.toStringAsFixed(5)}',
              style: TextStyle(
                  fontSize: 12.5,
                  color: _pinError && _pin == null ? Brand.danger : Brand.muted),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: Brand.primary,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: _busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.4, color: Colors.white))
                  : const Text('Submit for review'),
            ),
          ],
        ),
      ),
    );
  }
}
