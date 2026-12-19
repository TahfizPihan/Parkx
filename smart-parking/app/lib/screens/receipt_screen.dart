import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import 'common.dart';

/// Digital receipt: a frozen copy of the booking and payment, issued by the server.
class ReceiptScreen extends StatelessWidget {
  const ReceiptScreen({super.key, required this.receipt});
  final Map<String, dynamic> receipt;

  @override
  Widget build(BuildContext context) {
    final d = Map<String, dynamic>.from(receipt['data'] as Map);
    DateTime? t(String k) => d[k] == null ? null : DateTime.parse(d[k] as String);
    final fee = d['kind'] == 'cancellation_fee';

    final rows = <_Row>[
      _Row('Receipt no.', receipt['receipt_no'] as String),
      _Row('Date', dateTime(DateTime.parse(receipt['issued_at'] as String))),
      _Row('Customer', d['customer'] as String),
      _Row('Vehicle', d['plate'] as String),
      _Row('Location', d['lot'] as String),
      _Row('Slot', d['slot'] as String),
      if (!fee && t('check_in') != null) _Row('Check-in', dateTime(t('check_in')!)),
      if (!fee && t('check_out') != null) _Row('Check-out', dateTime(t('check_out')!)),
      if (!fee && d['parked_minutes'] != null) _Row('Duration', '${d['parked_minutes']} min'),
      if (!fee) _Row('Rate', '${taka(d['rate_per_block'] as int)} per ${d['block_minutes']} min'),
      _Row('Paid with', d['method_label'] as String),
      if (d['transaction_ref'] != null) _Row('Transaction', d['transaction_ref'] as String),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Receipt'), actions: [
        IconButton(
          tooltip: 'Copy receipt',
          icon: const Icon(Icons.copy),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: [for (final r in rows) '${r.label}: ${r.value}', 'Total: ${taka(d['amount'] as int)}'].join('\n')));
            toast(context, 'Receipt copied.');
          },
        ),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Icon(Icons.check_circle, size: 64, color: Color(0xFF0F766E)),
        const SizedBox(height: 8),
        const Center(child: Text('Payment successful', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
        const SizedBox(height: 16),
        Panel(
          child: Column(children: [
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.label, style: const TextStyle(color: Colors.black54)),
                  const SizedBox(width: 16),
                  Expanded(child: Text(r.value, textAlign: TextAlign.right)),
                ]),
              ),
            const Divider(height: 24),
            Row(children: [
              const Text_Row('Total', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const Spacer(),
              Text(taka(d['amount'] as int), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            ]),
          ]),
        ),
        BigButton(label: 'Done', onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst)),
      ]),
    );
  }
}

class _Row {
  const _Row(this.label, this.value);
  final String label, value;
}
