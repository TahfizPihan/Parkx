import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/theme.dart';
import 'screens/auth/login_screen.dart';
import 'screens/root_gate.dart';
import 'screens/setup_required.dart';
import 'services/app_state.dart';
import 'services/firebase_config.dart';
import 'services/repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (!FirebaseConfig.isConfigured) {
    runApp(const SetupRequiredApp());
    return;
  }

  await Firebase.initializeApp(options: FirebaseConfig.options);
  runApp(const ParkXApp());
}

class ParkXApp extends StatelessWidget {
  const ParkXApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<Repository>(create: (_) => Repository()),
        ChangeNotifierProvider<AppState>(
          create: (ctx) => AppState(ctx.read<Repository>()),
        ),
      ],
      child: MaterialApp(
        title: 'ParkX',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: const RootGate(),
        routes: {LoginScreen.routeName: (_) => const LoginScreen()},
      ),
    );
  }
}
