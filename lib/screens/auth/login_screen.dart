import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../services/app_state.dart';
import '../../widgets/common.dart';
import '../../widgets/parkx_mark.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  static const routeName = '/login';

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _nid = TextEditingController();
  final _license = TextEditingController();
  final _ownerProof = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  bool _register = false;
  bool _hidePassword = true;
  bool _busy = false;
  String _role = Roles.driver;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final note = context.read<AppState>().takeNotice();
      if (note != null) showMessage(context, note, error: true);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _nid.dispose();
    _license.dispose();
    _ownerProof.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final app = context.read<AppState>();
    setState(() => _busy = true);
    try {
      if (_register) {
        await app.register(
          name: _name.text,
          phone: _phone.text,
          email: _email.text,
          password: _password.text,
          role: _role,
          nidNumber: _nid.text,
          drivingLicenseNumber: _license.text,
          ownerProofDescription: _role == Roles.owner ? _ownerProof.text : '',
        );
      } else {
        await app.signIn(_email.text, _password.text);
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _requiredIdentity(String? value, {required int minLength}) {
    final text = (value ?? '').trim();
    return text.length < minLength ? 'Enter valid information' : null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        const ParkXMark(size: 48),
                        const SizedBox(width: 12),
                        const Text('ParkX', style: TextStyle(
                            fontSize: 28, fontWeight: FontWeight.w800,
                            color: Brand.ink)),
                      ]),
                      const SizedBox(height: 28),
                      Text(_register ? 'Create your account' : 'Welcome back',
                          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(
                        _register
                            ? 'Find parking in Dhaka, or earn from your space.'
                            : 'Sign in to find or manage parking.',
                        style: const TextStyle(color: Brand.muted),
                      ),
                      const SizedBox(height: 22),
                      if (_register) ...[
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: Roles.driver,
                                icon: Icon(Icons.directions_car_outlined), label: Text('Driver')),
                            ButtonSegment(value: Roles.owner,
                                icon: Icon(Icons.storefront_outlined), label: Text('Parking owner')),
                          ],
                          selected: {_role},
                          onSelectionChanged: (s) => setState(() => _role = s.first),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _name,
                          textCapitalization: TextCapitalization.words,
                          decoration: inputDeco('Full name', icon: Icons.person_outline),
                          validator: (v) => (v == null || v.trim().length < 2) ? 'Enter your name' : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          decoration: inputDeco('Mobile number', icon: Icons.phone_outlined, hint: '01XXXXXXXXX'),
                          validator: (v) {
                            final digits = (v ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                            return digits.length < 10 ? 'Enter a valid mobile number' : null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _nid,
                          keyboardType: TextInputType.number,
                          decoration: inputDeco('National ID (NID) number', icon: Icons.badge_outlined),
                          validator: (v) => _requiredIdentity(v, minLength: 10),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _license,
                          textCapitalization: TextCapitalization.characters,
                          decoration: inputDeco('Driving licence number', icon: Icons.drive_eta_outlined),
                          validator: (v) => _requiredIdentity(v, minLength: 5),
                        ),
                        if (_role == Roles.owner) ...[
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _ownerProof,
                            minLines: 2,
                            maxLines: 4,
                            decoration: inputDeco('Parking-space ownership/authorization proof',
                                icon: Icons.verified_user_outlined,
                                hint: 'Describe your ownership or authorization evidence'),
                            validator: (v) => _requiredIdentity(v, minLength: 8),
                          ),
                        ],
                        const SizedBox(height: 10),
                        const Text(
                          'Identity details are submitted for manual review. Do not enter these details unless you trust the app operator; they are stored in Firebase and visible to authorized administrators.',
                          style: TextStyle(color: Brand.muted, fontSize: 12),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        decoration: inputDeco('Email', icon: Icons.mail_outline),
                        validator: (v) {
                          final t = (v ?? '').trim();
                          return (t.contains('@') && t.contains('.')) ? null : 'Enter a valid email';
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        obscureText: _hidePassword,
                        decoration: inputDeco('Password', icon: Icons.lock_outline).copyWith(
                          suffixIcon: IconButton(
                            icon: Icon(_hidePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                            onPressed: () => setState(() => _hidePassword = !_hidePassword),
                          ),
                        ),
                        validator: (v) => (v == null || v.length < 6) ? 'At least 6 characters' : null,
                      ),
                      const SizedBox(height: 22),
                      FilledButton(
                        onPressed: _busy ? null : _submit,
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                        child: _busy
                            ? const SizedBox(width: 22, height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                            : Text(_register ? 'Create account' : 'Sign in'),
                      ),
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: _busy ? null : () => setState(() => _register = !_register),
                        child: Text(_register ? 'Already have an account? Sign in' : 'New here? Create an account'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
