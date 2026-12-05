import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/theme/app_theme.dart';
import 'features/auth/auth_page.dart';
import 'features/business/business_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const url = String.fromEnvironment('SUPABASE_URL');
  const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  if (url.isEmpty || key.isEmpty) {
    throw StateError('Missing Supabase configuration. Use --dart-define-from-file=config/dev.json');
  }

  await Supabase.initialize(url: url, publishableKey: key);
  runApp(const BusinessPilotApp());
}

class BusinessPilotApp extends StatefulWidget {
  const BusinessPilotApp({super.key});

  @override
  State<BusinessPilotApp> createState() => _BusinessPilotAppState();
}

class _BusinessPilotAppState extends State<BusinessPilotApp> {
  late final StreamSubscription<AuthState> _authSubscription;
  String? _userId = Supabase.instance.client.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen(
      (event) {
        if (mounted) {
          setState(() => _userId = event.session?.user.id);
        }
      },
      onError: (Object error) => debugPrint('Auth state change error: $error'),
    );
  }

  @override
  void dispose() {
    _authSubscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BusinessPilot',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: _userId == null
          ? const AuthPage()
          : BusinessGate(key: ValueKey(_userId)),
    );
  }
}
