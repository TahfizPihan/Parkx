import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/app_state.dart';
import '../../services/repository.dart';
import '../../widgets/common.dart';

class SpotDetailScreen extends StatefulWidget {
  const SpotDetailScreen({super.key, required this.spot, this.distanceKm});

  final ParkingSpot spot;
  final double? distanceKm;

  @override
  State<SpotDetailScreen> createState() => _SpotDetailScreenState();
}

class _SpotDetailScreenState extends State<SpotDetailScreen> {
  int _hours = 1;
  String _method = PayMethod.bkash;
  final _vehicle = TextEditingController();
  bool _busy = false;

  ParkingSpot get spot => widget.spot;
  int get _total => spot.pricePerHour.round() * _hours;

  @override
  void dispose() {
    _vehicle.dispose();
    super.dispose();
  }

  Future<void> _book() async {
    final driver = context.read<AppState>().profile;
    if (driver == null) return;
    final repo = context.read<Repository>();
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _busy = true);
    try {
      await repo.createBooking(
        driver: driver,
        spot: spot,
        hours: _hours,
        method: _method,
        vehicleNumber: _vehicle.text.trim(),
      );
      navigator.pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(
              'Booked ${spot.name} for $_hours h - ${money(_total)} (${_method == PayMethod.cash ? 'pay cash at the lot' : 'paid with $_method'})'),
        ));
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canBook = spot.bookable;

    return Scaffold(
      appBar: AppBar(title: Text(spot.name)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(spot.address,
                    style: const TextStyle(color: Brand.muted)),
              ),
              if (widget.distanceKm != null)
                InfoPill(Icons.near_me_outlined, distanceLabel(widget.distanceKm!)),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tint(canBook ? Brand.ok : Brand.danger, 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(canBook ? Icons.check_circle : Icons.block,
                    color: canBook ? Brand.ok : Brand.danger),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    canBook
                        ? '${spot.availableSlots} of ${spot.totalSlots} slots free right now'
                        : (spot.isOpen
                            ? 'This lot is full right now'
                            : 'The owner has closed this lot'),
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: canBook ? Brand.ok : Brand.danger),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          StatGrid(children: [
            StatCard(
                label: 'Price per hour',
                value: money(spot.pricePerHour),
                icon: Icons.payments_outlined),
            StatCard(
                label: 'Total slots',
                value: '${spot.totalSlots}',
                icon: Icons.event_seat_outlined,
                color: Brand.owner),
          ]),
          if (spot.amenities.isNotEmpty) ...[
            const SectionTitle('Amenities'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in spot.amenities)
                  Chip(
                    label: Text(a),
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: Brand.line),
                  ),
              ],
            ),
          ],
          const SectionTitle('How long?'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final h in durationOptions)
                ChoiceChip(
                  label: Text('$h h'),
                  selected: _hours == h,
                  onSelected: (_) => setState(() => _hours = h),
                ),
            ],
          ),
          const SectionTitle('Payment method'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in PayMethod.all)
                ChoiceChip(
                  label: Text(m),
                  selected: _method == m,
                  onSelected: (_) => setState(() => _method = m),
                ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Payments are simulated in this version - no real money moves. '
            'Cash is settled with the owner at the lot.',
            style: TextStyle(fontSize: 12, color: Brand.muted),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _vehicle,
            textCapitalization: TextCapitalization.characters,
            decoration: inputDeco('Vehicle number (optional)',
                icon: Icons.directions_car_outlined,
                hint: 'DHAKA METRO GA 11-1234'),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Brand.line)),
          ),
          child: Row(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Total',
                      style: TextStyle(fontSize: 12, color: Brand.muted)),
                  Text(money(_total),
                      style: const TextStyle(
                          fontSize: 24, fontWeight: FontWeight.w800)),
                ],
              ),
              const SizedBox(width: 20),
              Expanded(
                child: FilledButton(
                  onPressed: (canBook && !_busy) ? _book : null,
                  style: FilledButton.styleFrom(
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
                      : Text(canBook ? 'Book now' : 'Unavailable'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
