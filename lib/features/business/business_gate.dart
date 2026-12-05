import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/app_theme.dart';
import '../home/home_page.dart';
import 'business_onboarding_page.dart';

/// Checks for an existing business before deciding whether onboarding is needed.
class BusinessGate extends StatefulWidget {
  const BusinessGate({super.key});

  @override
  State<BusinessGate> createState() => _BusinessGateState();
}

class _BusinessGateState extends State<BusinessGate> {
  late Future<Map<String, dynamic>?> _businessFuture;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _businessFuture = Supabase.instance.client
        .from('businesses')
        .select('id, name, industry, currency, country_code, timezone')
        .order('created_at', ascending: true)
        .limit(1)
        .maybeSingle();
  }

  void _onCreated() {
    setState(_reload);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>?>(
      future: _businessFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off_rounded, color: AppColors.blue, size: 50),
                      const SizedBox(height: 16),
                      const Text('We couldn\'t load your workspace',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22)),
                      const SizedBox(height: 12),
                      const Text('Check your connection and try again. If this continues, verify the businesses table and its RLS policies.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.muted)),
                      const SizedBox(height: 20),
                      FilledButton(onPressed: () => setState(_reload), child: const Text('Try again')),
                      TextButton(
                        onPressed: () => Supabase.instance.client.auth.signOut(),
                        child: const Text('Sign out'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final business = snapshot.data;
        if (business == null) {
          return BusinessOnboardingPage(onCreated: _onCreated);
        }
        return HomePage(business: business);
      },
    );
  }
}
