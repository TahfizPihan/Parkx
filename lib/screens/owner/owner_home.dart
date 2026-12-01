import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/format.dart';
import '../../core/stats.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/app_state.dart';
import '../../services/repository.dart';
import '../../widgets/common.dart';
import '../shared/profile_tab.dart';
import 'add_spot_screen.dart';

class OwnerHome extends StatefulWidget {
  const OwnerHome({super.key});

  @override
  State<OwnerHome> createState() => _OwnerHomeState();
}

class _OwnerHomeState extends State<OwnerHome> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [
          _Dashboard(),
          _MySpots(),
          _OwnerBookings(),
          ProfileTab(accent: Brand.owner),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined), label: 'Dashboard'),
          NavigationDestination(
              icon: Icon(Icons.local_parking), label: 'My spots'),
          NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined), label: 'Bookings'),
          NavigationDestination(
              icon: Icon(Icons.person_outline), label: 'Profile'),
        ],
      ),
    );
  }
}

// ───────────────────────── Dashboard ─────────────────────────

class _Dashboard extends StatefulWidget {
  const _Dashboard();

  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  late final Stream<List<Booking>> _bookings;
  late final Stream<List<ParkingSpot>> _spots;

  @override
  void initState() {
    super.initState();
    final uid = context.read<AppState>().profile!.id;
    final repo = context.read<Repository>();
    _bookings = repo.ownerBookings(uid);
    _spots = repo.ownerSpots(uid);
  }

  @override
  Widget build(BuildContext context) {
    final name = context.watch<AppState>().profile?.name.split(' ').first ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(name.isEmpty ? 'Dashboard' : 'Hi, $name')),
      body: StreamBody<List<ParkingSpot>>(
        stream: _spots,
        builder: (context, spots) => StreamBody<List<Booking>>(
          stream: _bookings,
          builder: (context, bookings) {
            final now = DateTime.now();
            final todayRevenue = bookings
                .where((b) =>
                    b.status != BookingStatus.cancelled &&
                    isSameDay(b.createdAt, now))
                .fold<double>(0, (s, b) => s + b.totalAmount);
            final active = bookings.where((b) => b.isConfirmed).length;
            final live = spots.where((s) => s.status == SpotStatus.approved).length;
            final pending =
                spots.where((s) => s.status == SpotStatus.pending).length;

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                StatGrid(children: [
                  StatCard(
                      label: 'Total earnings',
                      value: money(totalRevenue(bookings)),
                      icon: Icons.account_balance_wallet_outlined,
                      color: Brand.owner),
                  StatCard(
                      label: 'Earned today',
                      value: money(todayRevenue),
                      icon: Icons.today_outlined,
                      color: Brand.ok),
                  StatCard(
                      label: 'Active bookings',
                      value: '$active',
                      icon: Icons.directions_car_outlined),
                  StatCard(
                      label: 'Live spots',
                      value: '$live',
                      icon: Icons.local_parking,
                      color: Brand.amber,
                      hint: pending > 0 ? '$pending awaiting approval' : null),
                ]),
                const SectionTitle('Last 7 days'),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Brand.line),
                  ),
                  child: BarChart(
                    values: revenueByDay(bookings),
                    labels: lastDayLabels(),
                    color: Brand.owner,
                  ),
                ),
                if (spots.isEmpty) ...[
                  const SizedBox(height: 24),
                  const EmptyState(
                    icon: Icons.add_location_alt_outlined,
                    title: 'Add your first parking space',
                    subtitle:
                        'Open the My spots tab and tap "Add spot". An admin approves it before drivers can see it.',
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

// ───────────────────────── My spots ─────────────────────────

class _MySpots extends StatefulWidget {
  const _MySpots();

  @override
  State<_MySpots> createState() => _MySpotsState();
}

class _MySpotsState extends State<_MySpots> {
  late final Stream<List<ParkingSpot>> _spots;

  @override
  void initState() {
    super.initState();
    final uid = context.read<AppState>().profile!.id;
    _spots = context.read<Repository>().ownerSpots(uid);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My parking spots')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const AddSpotScreen()),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Add spot'),
      ),
      body: StreamBody<List<ParkingSpot>>(
        stream: _spots,
        builder: (context, spots) {
          if (spots.isEmpty) {
            return const EmptyState(
              icon: Icons.local_parking_outlined,
              title: 'No spots yet',
              subtitle: 'Tap "Add spot" to list your first parking space.',
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
            itemCount: spots.length,
            itemBuilder: (_, i) => _OwnerSpotCard(spot: spots[i]),
          );
        },
      ),
    );
  }
}

class _OwnerSpotCard extends StatelessWidget {
  const _OwnerSpotCard({required this.spot});

  final ParkingSpot spot;

  Future<void> _run(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (context.mounted) showMessage(context, errorText(e), error: true);
    }
  }

  Future<void> _editPrice(BuildContext context) async {
    final repo = context.read<Repository>();
    final ctrl = TextEditingController(text: spot.pricePerHour.round().toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Price per hour'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: inputDeco('Price in taka', icon: Icons.payments_outlined),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    final price = int.tryParse(ctrl.text.trim());
    ctrl.dispose();
    if (ok != true || !context.mounted) return;
    if (price == null || price < 1 || price > 100000) {
      showMessage(context, 'Enter a price between ৳1 and ৳100,000.',
          error: true);
      return;
    }
    await _run(context, () => repo.setSpotPrice(spot.id, price));
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.read<Repository>();
    final approved = spot.status == SpotStatus.approved;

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
                child: Text(spot.name,
                    style: const TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w700)),
              ),
              StatusChip(spot.status),
            ],
          ),
          const SizedBox(height: 2),
          Text(spot.address,
              style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
          if (!approved) ...[
            const SizedBox(height: 8),
            Text(
              spot.status == SpotStatus.pending
                  ? 'Waiting for admin approval. Drivers cannot see it yet.'
                  : 'This listing is not visible to drivers.',
              style: const TextStyle(fontSize: 12, color: Brand.amber),
            ),
          ],
          const Divider(height: 22),
          Row(
            children: [
              const Text('Free slots', style: TextStyle(color: Brand.muted)),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: spot.availableSlots > 0
                    ? () => _run(context,
                        () => repo.setAvailableSlots(spot.id, spot.availableSlots - 1))
                    : null,
              ),
              Text('${spot.availableSlots} / ${spot.totalSlots}',
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 15)),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add_circle_outline),
                onPressed: spot.availableSlots < spot.totalSlots
                    ? () => _run(context,
                        () => repo.setAvailableSlots(spot.id, spot.availableSlots + 1))
                    : null,
              ),
            ],
          ),
          Row(
            children: [
              const Text('Price', style: TextStyle(color: Brand.muted)),
              const Spacer(),
              Text('${money(spot.pricePerHour)} / hour',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.edit_outlined, size: 20),
                onPressed: () => _editPrice(context),
              ),
            ],
          ),
          Row(
            children: [
              const Text('Open for bookings',
                  style: TextStyle(color: Brand.muted)),
              const Spacer(),
              Switch(
                value: spot.isOpen,
                onChanged: (v) =>
                    _run(context, () => repo.setSpotOpen(spot.id, v)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Bookings ─────────────────────────

class _OwnerBookings extends StatefulWidget {
  const _OwnerBookings();

  @override
  State<_OwnerBookings> createState() => _OwnerBookingsState();
}

class _OwnerBookingsState extends State<_OwnerBookings> {
  late final Stream<List<Booking>> _bookings;

  @override
  void initState() {
    super.initState();
    final uid = context.read<AppState>().profile!.id;
    _bookings = context.read<Repository>().ownerBookings(uid);
  }

  Future<void> _complete(Booking b) async {
    final repo = context.read<Repository>();
    try {
      await repo.completeBooking(b);
      if (mounted) {
        showMessage(
            context,
            b.paymentStatus == PayStatus.cashDue
                ? 'Completed - remember to collect ${money(b.totalAmount)} cash.'
                : 'Booking completed.');
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bookings')),
      body: StreamBody<List<Booking>>(
        stream: _bookings,
        builder: (context, list) {
          if (list.isEmpty) {
            return const EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'No bookings yet',
              subtitle: 'Bookings for your spots will appear here.',
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            itemBuilder: (_, i) {
              final b = list[i];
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
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: tint(Brand.owner, 0.12),
                          child: Text(
                              b.userName.isEmpty
                                  ? '?'
                                  : b.userName[0].toUpperCase(),
                              style: const TextStyle(
                                  color: Brand.owner,
                                  fontWeight: FontWeight.w700)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(b.userName,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                              Text(b.userPhone,
                                  style: const TextStyle(
                                      fontSize: 12.5, color: Brand.muted)),
                            ],
                          ),
                        ),
                        StatusChip(b.status),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 14,
                      runSpacing: 6,
                      children: [
                        InfoPill(Icons.local_parking, b.spotName),
                        InfoPill(Icons.schedule,
                            '${fmtDateTime(b.startTime)} · ${b.durationHours} h'),
                        if (b.vehicleNumber.isNotEmpty)
                          InfoPill(
                              Icons.directions_car_outlined, b.vehicleNumber),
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
                        if (b.isConfirmed)
                          FilledButton(
                            onPressed: () => _complete(b),
                            child: const Text('Mark completed'),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
