import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/models.dart';
import '../state/session.dart';
import 'active_screen.dart';
import 'common.dart';
import 'lots_screen.dart';
import 'activity_screen.dart';

/// The two main options after login, plus a banner for a booking already in progress.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Booking? _current;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final r = await context.read<Session>().api.get('/bookings/current');
      if (!mounted) return;
      setState(() {
        _current = r['booking'] == null ? null : Booking.fromJson(Map<String, dynamic>.from(r['booking'] as Map));
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    return Scaffold(
      appBar: AppBar(
        title: Text(s.firstName.isEmpty ? 'Smart Parking' : 'Hi, ${s.firstName}'),
        actions: [
          IconButton(
            tooltip: 'Notifications and history',
            icon: const Icon(Icons.notifications_none),
            onPressed: () => _open(const ActivityScreen()),
          ),
          IconButton(tooltip: 'Log out', icon: const Icon(Icons.logout), onPressed: s.logout),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_loading) const LinearProgressIndicator(),
            if (_current != null)
              Panel(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.timer_outlined, color: Color(0xFF0F766E), size: 32),
                  title: Text(_current!.isActive ? 'You are parked' : 'Slot ${_current!.slot} is reserved for you'),
                  subtitle: Text(_current!.lotName),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(ActiveScreen(bookingId: _current!.id)),
                ),
              ),
            const SizedBox(height: 8),
            _OptionCard(
              icon: Icons.bolt,
              title: 'Instant Booking',
              subtitle: 'Park now. Your slot is held for 15 minutes while you arrive.',
              onTap: () => _open(const LotsScreen(mode: 'instant')),
            ),
            _OptionCard(
              icon: Icons.event_available,
              title: 'Pre-Booking',
              subtitle: 'Choose an arrival time in the next 2 hours and reserve a slot.',
              onTap: () => _open(const LotsScreen(mode: 'prebook')),
            ),
            const SizedBox(height: 8),
            const Text('Rate: Tk 20 per 30 minutes, rounded up to the next 30 minutes. The meter starts when you check in.',
                style: TextStyle(color: Colors.black54, fontSize: 12.5)),
          ],
        ),
      ),
    );
  }
}

class _OptionCard extends StatelessWidget {
  const _OptionCard({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFE2E8F0))),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              CircleAvatar(radius: 28, backgroundColor: const Color(0xFFE6F4F1), child: Icon(icon, color: const Color(0xFF0F766E), size: 30)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(subtitle, style: const TextStyle(color: Colors.black54)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
