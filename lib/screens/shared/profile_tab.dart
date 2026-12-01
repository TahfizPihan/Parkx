import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/app_state.dart';
import '../../services/repository.dart';
import '../../widgets/common.dart';

/// Profile + sign out. Used as the last tab of every role.
class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key, this.accent = Brand.primary});

  final Color accent;

  Future<void> _edit(BuildContext context) async {
    final app = context.read<AppState>();
    final repo = context.read<Repository>();
    final p = app.profile!;
    final name = TextEditingController(text: p.name);
    final phone = TextEditingController(text: p.phone);

    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit profile'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: name, decoration: inputDeco('Full name')),
            const SizedBox(height: 12),
            TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: inputDeco('Mobile number')),
          ],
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

    if (save == true && name.text.trim().length >= 2) {
      try {
        await repo.updateOwnProfile(p.id,
            name: name.text.trim(), phone: phone.text.trim());
      } catch (e) {
        if (context.mounted) showMessage(context, errorText(e), error: true);
      }
    }
    name.dispose();
    phone.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final p = app.profile;
    if (p == null) return const SizedBox.shrink();

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: Column(
              children: [
                CircleAvatar(
                  radius: 38,
                  backgroundColor: accent,
                  child: Text(
                    p.name.isEmpty ? '?' : p.name[0].toUpperCase(),
                    style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                        color: Colors.white),
                  ),
                ),
                const SizedBox(height: 12),
                Text(p.name,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: tint(accent, 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(p.roleLabel,
                      style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _row(Icons.mail_outline, 'Email', p.email),
          _row(Icons.phone_outlined, 'Mobile', p.phone.isEmpty ? '-' : p.phone),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () => _edit(context),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit profile'),
            style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48)),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: app.signOut,
            icon: const Icon(Icons.logout),
            label: const Text('Sign out'),
            style: FilledButton.styleFrom(
              backgroundColor: Brand.danger,
              minimumSize: const Size.fromHeight(48),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(IconData icon, String label, String value) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Brand.line),
      ),
      child: Row(
        children: [
          Icon(icon, color: Brand.muted),
          const SizedBox(width: 12),
          Text(label, style: const TextStyle(color: Brand.muted)),
          const Spacer(),
          Flexible(
            child: Text(value,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
