import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../state/session.dart';
import 'common.dart';

/// Phone number -> 6-digit code. New phone numbers also enter name, plate and driving licence once.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phone = TextEditingController();
  final _name = TextEditingController();
  final _plate = TextEditingController();
  final _license = TextEditingController();
  final _code = TextEditingController();

  bool _needsSignup = false;
  bool _codeSent = false;
  bool _busy = false;
  String? _devCode;

  @override
  void dispose() {
    for (final c in [_phone, _name, _plate, _license, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    final session = context.read<Session>();
    setState(() => _busy = true);
    try {
      final signup = _needsSignup
          ? {
              'full_name': _name.text.trim(),
              'plate_number': _plate.text.trim(),
              'driving_license': _license.text.trim(),
            }
          : null;
      final dev = await session.requestOtp(_phone.text.trim(), signup: signup);
      setState(() {
        _codeSent = true;
        _devCode = kDebugMode ? dev : null;
      });
    } on ApiException catch (e) {
      if (e.code == 'signup_required') {
        setState(() => _needsSignup = true);
        toast(context, e.message);
      } else {
        toast(context, e.message, error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final session = context.read<Session>();
    setState(() => _busy = true);
    try {
      await session.verifyOtp(_phone.text.trim(), _code.text.trim());
    } catch (e) {
      if (mounted) toast(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 32),
            const Icon(Icons.local_parking, size: 56, color: Color(0xFF0F766E)),
            const SizedBox(height: 12),
            const Text('Smart Parking', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              _codeSent ? 'Enter the 6-digit code sent to your phone.' : 'Find, book and pay for parking in Dhaka.',
              style: const TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 28),
            if (!_codeSent) ...[
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Mobile number', hintText: '01712345678', prefixIcon: Icon(Icons.phone_outlined)),
              ),
              if (_needsSignup) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Full name', prefixIcon: Icon(Icons.person_outline)),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _plate,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                      labelText: 'Vehicle license plate', hintText: 'DHAKA METRO GA 11-1234', prefixIcon: Icon(Icons.directions_car_outlined)),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _license,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Driving license number', prefixIcon: Icon(Icons.badge_outlined)),
                ),
              ],
              const SizedBox(height: 20),
              BigButton(label: _needsSignup ? 'Sign up and send code' : 'Send code', onPressed: _send, busy: _busy),
            ] else ...[
              TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                maxLength: 6,
                style: const TextStyle(fontSize: 24, letterSpacing: 8),
                decoration: const InputDecoration(labelText: 'Code', counterText: ''),
              ),
              if (_devCode != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Development code: $_devCode', style: const TextStyle(color: Colors.orange)),
                ),
              const SizedBox(height: 20),
              BigButton(label: 'Log in', onPressed: _verify, busy: _busy),
              TextButton(
                onPressed: _busy ? null : () => setState(() { _codeSent = false; _code.clear(); }),
                child: const Text('Use a different number or send a new code'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
