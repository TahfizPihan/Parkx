import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/app_state.dart';
import '../../services/repository.dart';
import '../../widgets/common.dart';

class BookingsTab extends StatefulWidget {
  const BookingsTab({super.key});

  @override
  State<BookingsTab> createState() => _BookingsTabState();
}

class _BookingsTabState extends State<BookingsTab> {
  late final Stream<List<Booking>> _bookings;

  @override
  void initState() {
    super.initState();
    final uid = context.read<AppState>().profile!.id;
    _bookings = context.read<Repository>().userBookings(uid);
  }

  Future<void> _cancel(Booking b) async {
    final repo = context.read<Repository>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this booking?'),
        content: Text('${b.spotName} - ${fmtDateTime(b.startTime)}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep it')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: Brand.danger),
              child: const Text('Cancel booking')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await repo.cancelBooking(b);
      if (mounted) showMessage(context, 'Booking cancelled.');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  Future<void> _report(Booking b) async {
    final repo = context.read<Repository>();
    final driver = context.read<AppState>().profile!;
    final text = TextEditingController();
    final send = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Report a problem'),
        content: TextField(
          controller: text,
          maxLines: 4,
          decoration: inputDeco('What went wrong?'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Send')),
        ],
      ),
    );
    final message = text.text.trim();
    text.dispose();
    if (send != true) return;
    if (message.length < 5) {
      if (mounted) {
        showMessage(context, 'Please describe the problem a little more.',
            error: true);
      }
      return;
    }
    try {
      await repo.createDispute(driver: driver, booking: b, message: message);
      if (mounted) showMessage(context, 'Thanks - our team will review it.');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My bookings')),
      body: StreamBody<List<Booking>>(
        stream: _bookings,
        builder: (context, list) {
          if (list.isEmpty) {
            return const EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'No bookings yet',
              subtitle: 'Find a spot and book it - it will show up here.',
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            itemBuilder: (_, i) => _BookingCard(
              booking: list[i],
              onCancel: () => _cancel(list[i]),
              onReport: () => _report(list[i]),
            ),
          );
        },
      ),
    );
  }
}

class _BookingCard extends StatelessWidget {
  const _BookingCard({
    required this.booking,
    required this.onCancel,
    required this.onReport,
  });

  final Booking booking;
  final VoidCallback onCancel;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    final b = booking;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Brand.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(b.spotName,
                    style: const TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w700)),
              ),
              StatusChip(b.status),
            ],
          ),
          const SizedBox(height: 2),
          Text(b.spotAddress,
              style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              InfoPill(Icons.schedule,
                  '${fmtDateTime(b.startTime)} - ${fmtTime(b.endTime)}'),
              InfoPill(Icons.timelapse, '${b.durationHours} h'),
              InfoPill(Icons.payments_outlined, b.paymentMethod),
              if (b.vehicleNumber.isNotEmpty)
                InfoPill(Icons.directions_car_outlined, b.vehicleNumber),
            ],
          ),
          const Divider(height: 22),
          Row(
            children: [
              Text(money(b.totalAmount),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(width: 8),
              StatusChip(b.paymentStatus),
              const Spacer(),
              TextButton(onPressed: onReport, child: const Text('Report')),
              if (b.isConfirmed)
                TextButton(
                  onPressed: onCancel,
                  style: TextButton.styleFrom(foregroundColor: Brand.danger),
                  child: const Text('Cancel'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
