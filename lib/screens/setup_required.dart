import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Shown instead of crashing when the app was built without Firebase values.
class SetupRequiredApp extends StatelessWidget {
  const SetupRequiredApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Icon(Icons.settings_suggest_outlined,
                    size: 48, color: Brand.amber),
                SizedBox(height: 16),
                Text('Firebase is not configured',
                    style:
                        TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                SizedBox(height: 10),
                Text(
                  'This build has no Firebase settings. Build it with the '
                  'FIREBASE_API_KEY, FIREBASE_APP_ID, FIREBASE_PROJECT_ID and '
                  'FIREBASE_MESSAGING_SENDER_ID values, either with '
                  '--dart-define-from-file=env.json locally or through the '
                  'GitHub Actions secrets. The README explains where to find '
                  'each value.',
                  style: TextStyle(color: Brand.muted, height: 1.4),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
