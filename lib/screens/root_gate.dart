import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/constants.dart';
import '../services/app_state.dart';
import 'admin/admin_home.dart';
import 'auth/login_screen.dart';
import 'driver/driver_home.dart';
import 'owner/owner_home.dart';

/// Chooses the right app (driver / owner / admin / login) from auth state.
class RootGate extends StatelessWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();

    if (app.initializing) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (app.firebaseUser == null) return const LoginScreen();

    final profile = app.profile;
    if (profile == null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 20),
                const Text('Setting up your account...'),
                const SizedBox(height: 20),
                TextButton(
                  onPressed: app.signOut,
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    switch (profile.role) {
      case Roles.admin:
        return const AdminHome();
      case Roles.owner:
        return const OwnerHome();
      default:
        return const DriverHome();
    }
  }
}
