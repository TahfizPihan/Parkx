import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api_client.dart';
import '../api/models.dart';
import '../core/format.dart';
import '../state/session.dart';
import 'common.dart';
import 'receipt_screen.dart';

/// bKash, Nagad or card. In the starter the server simulates the payment; with a real gateway the server
/// returns a redirect URL, the gateway page opens, and this screen waits for the result.
class PayScreen extends StatefulWidget {
  const PayScreen({super.key, required this.booking});
  final Booking booking;

  @override
  State<PayScreen> createState() => _PayScreenState();
}

class _PayScreenState extends State<PayScreen> {
  static const _methods = [
    _Method('bkash', 'bKash', Icons.phone_android),
    _Method('nagad', 'Nagad', Icons.phone_android),
    _Method('card', 'Credit / debit card', Icons.credit_card),
  ];

  String _method = 'bkash';
  bool _busy = false;
  bool _waiting = false;

  void _showReceipt(Map<String, dynamic> receipt) {
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => ReceiptScreen(receipt: receipt)));
  }

  Future<void> _pay() async {
    final api = context.read<Session>().api;
    setState(() => _busy = true);
    try {
      final r = await api.post('/payments', {'booking_id': widget.booking.id, 'method': _method});
      if (!mounted) return;
      if (r['status'] == 'succeeded') {
        _showReceipt(Map<String, dynamic>.from(r['receipt'] as Map));
      } else if (r['status'] == 'redirect') {
        await launchUrl(Uri.parse(r['redirect_url'] as String), mode: LaunchMode.externalApplication);
        await _waitForResult(r['payment_id'] as String);
      }
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() { _busy = false; _waiting = false; });
    }
  }

  // The gateway tells our server when the payment is done; we poll the server for the answer (up to 3 minutes).
  Future<void> _waitForResult(String paymentId) async {
    final api = context.read<Session>().api;
    setState(() => _waiting = true);
    for (var i = 0; i < 60 && mounted; i++) {
      await Future<void>.delayed(const Duration(seconds: 3));
      final p = await api.get('/payments/$paymentId');
      if (p['status'] == 'succeeded') {
        if (mounted) _showReceipt(Map<String, dynamic>.from(p['receipt'] as Map));
        return;
      }
      if (p['status'] == 'failed') {
        if (mounted) toast(context, 'Payment was not completed. You have not been charged.', error: true);
        return;
      }
    }
    if (mounted) toast(context, 'Still waiting for the payment. Check your bookings in a moment.');
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    return Scaffold(
      appBar: AppBar(title: const Text('Payment')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Panel(
          child: Column(children: [
            Text(b.checkedInAt != null ? 'Parking at ${b.lotName}' : 'Cancellation fee, ${b.lotName}', style: const TextStyle(color: Colors.black54)),
            const SizedBox(height: 4),
            Text(taka(b.amountDue), style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800)),
          ]),
        ),
        const SectionLabel('Pay with'),
        for (final m in _methods)
          Panel(
            padding: EdgeInsets.zero,
            child: RadioListTile<String>(
              value: m.id,
              groupValue: _method,
              onChanged: _busy ? null : (v) => setState(() => _method = v!),
              title: Text(m.label),
              secondary: Icon(m.icon),
            ),
          ),
        const SizedBox(height: 4),
        const Text('Payments are simulated in this version: no real money moves.', style: TextStyle(fontSize: 12, color: Colors.black54)),
        const SizedBox(height: 16),
        BigButton(label: _waiting ? 'Waiting for payment...' : 'Pay ${taka(b.amountDue)}', onPressed: _pay, busy: _busy),
      ]),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
      );
}

class _Method {
  const _Method(this.id, this.label, this.icon);
  final String id, label;
  final IconData icon;
}
