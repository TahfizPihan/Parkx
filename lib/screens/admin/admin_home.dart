import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../services/app_state.dart';
import '../../services/repository.dart';
import '../../widgets/common.dart';
import '../shared/profile_tab.dart';

class AdminHome extends StatefulWidget {
  const AdminHome({super.key});

  @override
  State<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends State<AdminHome> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [
          _Overview(),
          _Listings(),
          _Users(),
          _Disputes(),
          ProfileTab(accent: Brand.admin),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.insights_outlined), label: 'Overview'),
          NavigationDestination(
              icon: Icon(Icons.local_parking), label: 'Listings'),
          NavigationDestination(
              icon: Icon(Icons.people_outline), label: 'Users'),
          NavigationDestination(
              icon: Icon(Icons.flag_outlined), label: 'Disputes'),
          NavigationDestination(
              icon: Icon(Icons.person_outline), label: 'Profile'),
        ],
      ),
    );
  }
}

// ───────────────────────── Overview ─────────────────────────

class _Overview extends StatefulWidget {
  const _Overview();

  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  late Future<AdminStats> _stats;

  @override
  void initState() {
    super.initState();
    _stats = context.read<Repository>().loadAdminStats();
  }

  void _reload() {
    setState(() => _stats = context.read<Repository>().loadAdminStats());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Platform overview'),
        actions: [
          IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: _reload),
        ],
      ),
      body: FutureBuilder<AdminStats>(
        future: _stats,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) return ErrorView(error: snap.error!);
          final s = snap.data!;
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                StatGrid(children: [
                  StatCard(
                      label: 'Total revenue',
                      value: money(s.revenue),
                      icon: Icons.account_balance_wallet_outlined,
                      color: Brand.admin),
                  StatCard(
                      label: 'Bookings',
                      value: '${s.totalBookings}',
                      icon: Icons.receipt_long_outlined,
                      hint: '${s.activeBookings} active'),
                  StatCard(
                      label: 'Drivers',
                      value: '${s.drivers}',
                      icon: Icons.directions_car_outlined,
                      color: Brand.owner),
                  StatCard(
                      label: 'Owners',
                      value: '${s.owners}',
                      icon: Icons.storefront_outlined,
                      color: Brand.owner),
                  StatCard(
                      label: 'Live listings',
                      value: '${s.liveSpots}',
                      icon: Icons.local_parking,
                      color: Brand.ok,
                      hint: s.pendingSpots > 0
                          ? '${s.pendingSpots} pending review'
                          : null),
                  StatCard(
                      label: 'Open disputes',
                      value: '${s.openDisputes}',
                      icon: Icons.flag_outlined,
                      color: s.openDisputes > 0 ? Brand.danger : Brand.muted),
                ]),
                const SectionTitle('Revenue, last 7 days'),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Brand.line),
                  ),
                  child: BarChart(
                    values: s.revenueLast7Days,
                    labels: s.dayLabels,
                    color: Brand.admin,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Completed ${s.completedBookings} · Cancelled ${s.cancelledBookings} · '
                  'Active users (7 days) ${s.activeUsers7d}. Based on the latest 1,000 bookings.',
                  style: const TextStyle(fontSize: 12, color: Brand.muted),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ───────────────────────── Listings ─────────────────────────

class _Listings extends StatefulWidget {
  const _Listings();

  @override
  State<_Listings> createState() => _ListingsState();
}

class _ListingsState extends State<_Listings> {
  late final Stream<List<ParkingSpot>> _spots;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _spots = context.read<Repository>().allSpots();
  }

  Future<void> _setStatus(ParkingSpot s, String status) async {
    final repo = context.read<Repository>();
    try {
      await repo.setSpotStatus(s.id, status);
      if (mounted) showMessage(context, '${s.name}: $status');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    const filters = <String, String>{
      'all': 'All',
      SpotStatus.pending: 'Pending',
      SpotStatus.approved: 'Approved',
      SpotStatus.rejected: 'Rejected',
      SpotStatus.suspended: 'Suspended',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Parking listings')),
      body: StreamBody<List<ParkingSpot>>(
        stream: _spots,
        builder: (context, all) {
          final list =
              all.where((s) => _filter == 'all' || s.status == _filter).toList();
          return Column(
            children: [
              SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  children: [
                    for (final e in filters.entries)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(e.value),
                          selected: _filter == e.key,
                          onSelected: (_) => setState(() => _filter = e.key),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: list.isEmpty
                    ? const EmptyState(
                        icon: Icons.local_parking_outlined,
                        title: 'Nothing here',
                        subtitle: 'No listings match this filter.')
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        itemCount: list.length,
                        itemBuilder: (_, i) => _listingCard(list[i]),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _listingCard(ParkingSpot s) {
    final actions = <Widget>[];
    if (s.status != SpotStatus.approved) {
      actions.add(FilledButton(
        onPressed: () => _setStatus(s, SpotStatus.approved),
        style: FilledButton.styleFrom(backgroundColor: Brand.ok),
        child: const Text('Approve'),
      ));
    }
    if (s.status == SpotStatus.pending) {
      actions.add(OutlinedButton(
        onPressed: () => _setStatus(s, SpotStatus.rejected),
        style: OutlinedButton.styleFrom(foregroundColor: Brand.danger),
        child: const Text('Reject'),
      ));
    }
    if (s.status == SpotStatus.approved) {
      actions.add(OutlinedButton(
        onPressed: () => _setStatus(s, SpotStatus.suspended),
        style: OutlinedButton.styleFrom(foregroundColor: Brand.danger),
        child: const Text('Suspend'),
      ));
    }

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
                child: Text(s.name,
                    style: const TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w700)),
              ),
              StatusChip(s.status),
            ],
          ),
          const SizedBox(height: 2),
          Text(s.address,
              style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              InfoPill(Icons.person_outline, s.ownerName),
              InfoPill(Icons.payments_outlined, '${money(s.pricePerHour)} / h'),
              InfoPill(Icons.event_seat_outlined, '${s.totalSlots} slots'),
            ],
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
        ],
      ),
    );
  }
}

// ───────────────────────── Users ─────────────────────────

class _Users extends StatefulWidget {
  const _Users();

  @override
  State<_Users> createState() => _UsersState();
}

class _UsersState extends State<_Users> {
  late final Stream<List<UserProfile>> _users;

  @override
  void initState() {
    super.initState();
    _users = context.read<Repository>().allUsers();
  }

  Future<void> _toggle(UserProfile u, bool active) async {
    final repo = context.read<Repository>();
    try {
      await repo.setUserActive(u.id, active);
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = context.watch<AppState>().profile?.id;
    return Scaffold(
      appBar: AppBar(title: const Text('Users')),
      body: StreamBody<List<UserProfile>>(
        stream: _users,
        builder: (context, list) {
          if (list.isEmpty) {
            return const EmptyState(
                icon: Icons.people_outline, title: 'No users yet');
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            itemBuilder: (_, i) {
              final u = list[i];
              final isAdmin = u.role == Roles.admin;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Brand.line),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: tint(Brand.admin, 0.12),
                      child: Text(
                          u.name.isEmpty ? '?' : u.name[0].toUpperCase(),
                          style: const TextStyle(
                              color: Brand.admin, fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(u.name.isEmpty ? u.email : u.name,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${u.roleLabel} · ${u.email}',
                              style: const TextStyle(
                                  fontSize: 12, color: Brand.muted)),
                        ],
                      ),
                    ),
                    if (isAdmin || u.id == me)
                      const Padding(
                        padding: EdgeInsets.only(right: 8),
                        child: Text('-', style: TextStyle(color: Brand.muted)),
                      )
                    else
                      Switch(
                        value: u.isActive,
                        onChanged: (v) => _toggle(u, v),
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

// ───────────────────────── Disputes ─────────────────────────

class _Disputes extends StatefulWidget {
  const _Disputes();

  @override
  State<_Disputes> createState() => _DisputesState();
}

class _DisputesState extends State<_Disputes> {
  late final Stream<List<Dispute>> _disputes;

  @override
  void initState() {
    super.initState();
    _disputes = context.read<Repository>().allDisputes();
  }

  Future<void> _update(Dispute d, String status) async {
    final repo = context.read<Repository>();
    final note = TextEditingController(text: d.adminNote);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(status == DisputeStatus.resolved
            ? 'Resolve dispute'
            : 'Move to review'),
        content: TextField(
          controller: note,
          maxLines: 3,
          decoration: inputDeco('Note for the record'),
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
    final text = note.text.trim();
    note.dispose();
    if (ok != true) return;
    try {
      await repo.updateDispute(d.id, status: status, note: text);
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Disputes')),
      body: StreamBody<List<Dispute>>(
        stream: _disputes,
        builder: (context, list) {
          if (list.isEmpty) {
            return const EmptyState(
              icon: Icons.flag_outlined,
              title: 'No disputes',
              subtitle: 'Problems reported by drivers will show up here.',
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            itemBuilder: (_, i) {
              final d = list[i];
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
                          child: Text('${d.userName} · ${d.spotName}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700)),
                        ),
                        StatusChip(d.status),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(fmtDateTime(d.createdAt),
                        style:
                            const TextStyle(fontSize: 12, color: Brand.muted)),
                    const SizedBox(height: 8),
                    Text(d.message),
                    if (d.adminNote.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text('Note: ${d.adminNote}',
                          style: const TextStyle(
                              fontSize: 12.5, color: Brand.muted)),
                    ],
                    if (d.status != DisputeStatus.resolved) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (d.status == DisputeStatus.open)
                            OutlinedButton(
                              onPressed: () =>
                                  _update(d, DisputeStatus.inReview),
                              child: const Text('Start review'),
                            ),
                          FilledButton(
                            onPressed: () => _update(d, DisputeStatus.resolved),
                            style: FilledButton.styleFrom(
                                backgroundColor: Brand.ok),
                            child: const Text('Resolve'),
                          ),
                        ],
                      ),
                    ],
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
