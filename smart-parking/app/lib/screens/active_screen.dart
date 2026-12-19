import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../core/billing.dart';
import '../core/format.dart';
import '../state/session.dart';
import 'common.dart';
import 'pay_screen.dart';

/// Shows the booking: first the arrival countdown, then the running meter after check-in.
class ActiveScreen extends StatefulWidget {
  const ActiveScreen({super.key, required this.bookingId});
  final String bookingId;

  @override
  State<ActiveScreen> createState() => _ActiveScreenState();
}

class _ActiveScreenState extends State<ActiveScreen> {
  Booking? _b;
  String? _error;
  bool _busy = false;
  Timer? _tick;
  Timer? _sync;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _now = DateTime.now()));
    _sync = Timer.periodic(const Duration(seconds: 30), (_) => _load()); // picks up expiry or changes from another phone
  }

  @override
  void dispose() {
    _tick?.cancel();
    _sync?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await context.read<Session>().api.get('/bookings/${widget.bookingId}');
      if (mounted) setState(() { _b = Booking.fromJson(r); _error = null; });
    } catch (e) {
      if (mounted && _b == null) setState(() => _error = errorText(e));
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _arrived() => _run(() async {
        var perm = await Geolocator.checkPermission();
        if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
        if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
          throw ApiException(0, 'location', 'Allow location access so we can confirm you are at the lot.');
        }
        final p = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)),
        );
        final r = await context.read<Session>().api.post('/bookings/${widget.bookingId}/check-in', {'lat': p.latitude, 'lng': p.longitude});
        if (mounted) setState(() => _b = Booking.fromJson(r));
      });

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this booking?'),
        content: Text(_b!.type == 'instant'
            ? 'Your slot will be released. You will not be charged.'
            : 'Free until 30 minutes before your arrival time (and always within 5 minutes of booking). Later than that, a Tk 20 fee applies.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep it')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cancel booking')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      final r = await context.read<Session>().api.post('/bookings/${widget.bookingId}/cancel');
      final b = Booking.fromJson(r);
      if (!mounted) return;
      if (b.amountDue > 0) {
        await Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => PayScreen(booking: b)));
      } else {
        Navigator.of(context).pop();
      }
    });
  }

  Future<void> _checkout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Check out?'),
        content: const Text('The meter stops now and you pay the bill.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not yet')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Check out')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      final r = await context.read<Session>().api.post('/bookings/${widget.bookingId}/checkout');
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => PayScreen(booking: Booking.fromJson(r))));
    });
  }

  Future<void> _navigate() async {
    final b = _b!;
    await launchUrl(Uri.parse('geo:${b.lotLat},${b.lotLng}?q=${b.lotLat},${b.lotLng}(${Uri.encodeComponent(b.lotName)})'));
  }

  @override
  Widget build(BuildContext context) {
    final b = _b;
    return Scaffold(
      appBar: AppBar(title: const Text('Your parking')),
      body: b == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
          : ListView(padding: const EdgeInsets.all(16), children: [_body(b)]),
    );
  }

  Widget _body(Booking b) {
    final serverNow = _now.add(b.clockOffset);

    if (b.isActive) {
      final secs = serverNow.difference(b.checkedInAt!).inSeconds;
      final bill = billAmount(secs, ratePerBlock: b.ratePerBlock, blockMinutes: b.blockMinutes);
      return Column(children: [
        Panel(
          child: Column(children: [
            const Text('Parking time', style: TextStyle(color: Colors.black54)),
            Text(hms(secs), style: const TextStyle(fontSize: 52, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
            const Divider(height: 28),
            const Text('Current bill', style: TextStyle(color: Colors.black54)),
            Text(taka(bill), style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800, color: Color(0xFF0F766E))),
            Text('${taka(b.ratePerBlock)} per ${b.blockMinutes} min, rounded up', style: const TextStyle(color: Colors.black54, fontSize: 12.5)),
          ]),
        ),
        _details(b),
        const SizedBox(height: 8),
        BigButton(label: 'Checkout', onPressed: _checkout, busy: _busy),
      ]);
    }

    if (b.isHeld) {
      final left = b.holdExpiresAt.difference(serverNow).inSeconds;
      final expired = left <= 0;
      return Column(children: [
        Panel(
          child: Column(children: [
            Text(expired ? 'Arrival window ended' : 'Arrive within', style: const TextStyle(color: Colors.black54)),
            Text(expired ? '00:00' : '${two(left ~/ 60)}:${two(left % 60)}', style: const TextStyle(fontSize: 52, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(expired ? 'Your slot is being released. You will not be charged.' : 'No charge until you check in at the lot.',
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)),
          ]),
        ),
        _details(b),
        const SizedBox(height: 8),
        BigButton(label: 'I have arrived', onPressed: expired ? null : _arrived, busy: _busy),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: _navigate, icon: const Icon(Icons.navigation_outlined), label: const Text('Open in Maps')),
        TextButton(onPressed: _busy ? null : _cancel, child: const Text('Cancel booking')),
      ]);
    }

    // finished, cancelled, expired, or waiting for payment
    return Column(children: [
      Panel(child: Column(children: [
        Icon(b.paid || b.status == 'expired' || b.status == 'cancelled' ? Icons.check_circle_outline : Icons.info_outline, size: 48, color: const Color(0xFF0F766E)),
        const SizedBox(height: 8),
        Text(b.status.replaceAll('_', ' ').toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        if (b.amountDue > 0 && !b.paid) Text('${taka(b.amountDue)} due', style: const TextStyle(fontSize: 22)),
      ])),
      _details(b),
      if (b.amountDue > 0 && !b.paid)
        BigButton(label: 'Pay ${taka(b.amountDue)}', onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => PayScreen(booking: b)))),
    ]);
  }

  Widget _details(Booking b) => Panel(
        child: Column(children: [
          _row('Slot number', b.slot, bold: true),
          _row('Parking location', b.lotName),
          _row(b.isActive ? 'Start time' : 'Arrival time', dateTime(b.checkedInAt ?? b.holdExpiresAt.subtract(const Duration(minutes: 15)))),
        ]),
      );

  Widget _row(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Text(k, style: const TextStyle(color: Colors.black54)),
          const Spacer(),
          Flexible(child: Text(v, textAlign: TextAlign.right, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500, fontSize: bold ? 20 : 14))),
        ]),
      );
}
