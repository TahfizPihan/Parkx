import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/models.dart';
import '../core/format.dart';
import '../state/session.dart';
import 'active_screen.dart';
import 'common.dart';
import 'pay_screen.dart';
import 'receipt_screen.dart';

/// Notifications (booking confirmed, expiring, payment received) and booking history.
class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Activity'),
          bottom: const TabBar(tabs: [Tab(text: 'Notifications'), Tab(text: 'Bookings')]),
        ),
        body: const TabBarView(children: [_Notifications(), _History()]),
      ),
    );
  }
}

class _Notifications extends StatefulWidget {
  const _Notifications();

  @override
  State<_Notifications> createState() => _NotificationsState();
}

class _NotificationsState extends State<_Notifications> {
  late Future<List<dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<dynamic>> _load() async {
    final api = context.read<Session>().api;
    final r = await api.get('/notifications');
    api.post('/notifications/read').catchError((_) => <String, dynamic>{});
    return r['notifications'] as List;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<dynamic>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snap.hasError) return Center(child: Text(errorText(snap.error!)));
        final list = snap.data!;
        if (list.isEmpty) return const Center(child: Text('No notifications yet.'));
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: list.length,
          itemBuilder: (_, i) {
            final n = Map<String, dynamic>.from(list[i] as Map);
            return Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(n['title'] as String, style: const TextStyle(fontWeight: FontWeight.w700))),
                  Text(dateTime(DateTime.parse(n['created_at'] as String)), style: const TextStyle(fontSize: 12, color: Colors.black54)),
                ]),
                const SizedBox(height: 4),
                Text(n['body'] as String),
              ]),
            );
          },
        );
      },
    );
  }
}

class _History extends StatefulWidget {
  const _History();

  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  late Future<List<Booking>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<Booking>> _load() async {
    final r = await context.read<Session>().api.get('/bookings');
    return (r['bookings'] as List).map((e) => Booking.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<void> _open(Booking b) async {
    final nav = Navigator.of(context);
    final api = context.read<Session>().api;
    if (b.isHeld || b.isActive) {
      nav.push(MaterialPageRoute(builder: (_) => ActiveScreen(bookingId: b.id)));
    } else if (b.amountDue > 0 && !b.paid) {
      nav.push(MaterialPageRoute(builder: (_) => PayScreen(booking: b)));
    } else if (b.paid) {
      try {
        final r = await api.get('/bookings/${b.id}/receipt');
        nav.push(MaterialPageRoute(builder: (_) => ReceiptScreen(receipt: r)));
      } catch (e) {
        if (mounted) toast(context, errorText(e), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Booking>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snap.hasError) return Center(child: Text(errorText(snap.error!)));
        final list = snap.data!;
        if (list.isEmpty) return const Center(child: Text('No bookings yet.'));
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: list.length,
          itemBuilder: (_, i) {
            final b = list[i];
            return Panel(
              padding: EdgeInsets.zero,
              child: ListTile(
                title: Text(b.lotName, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('Slot ${b.slot} · ${b.status.replaceAll('_', ' ')}${b.amountDue > 0 ? ' · ${taka(b.amountDue)}${b.paid ? ' paid' : ' due'}' : ''}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(b),
              ),
            );
          },
        );
      },
    );
  }
}
