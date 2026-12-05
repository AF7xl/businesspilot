import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/app_theme.dart';

class BusinessOnboardingPage extends StatefulWidget {
  const BusinessOnboardingPage({super.key, required this.onCreated});
  final VoidCallback onCreated;

  @override
  State<BusinessOnboardingPage> createState() => _BusinessOnboardingPageState();
}

class _BusinessOnboardingPageState extends State<BusinessOnboardingPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  String _industry = 'retail';
  String _currency = 'AED';
  String _country = 'AE';
  String _timezone = 'Asia/Dubai';
  bool _saving = false;
  String? _error;

  static const _industries = {
    'retail': 'Retail / shop',
    'restaurant': 'Restaurant / café',
    'ecommerce': 'E-commerce',
    'services': 'Services',
    'other': 'Other',
  };
  static const _currencies = ['AED', 'USD', 'INR', 'SAR', 'GBP', 'EUR'];
  static const _countries = {
    'AE': 'United Arab Emirates',
    'IN': 'India',
    'SA': 'Saudi Arabia',
    'US': 'United States',
    'GB': 'United Kingdom',
    'OTHER': 'Other / not listed',
  };
  static const _timezones = {
    'Asia/Dubai': 'Dubai (UTC+04)',
    'Asia/Kolkata': 'India (UTC+05:30)',
    'Asia/Riyadh': 'Riyadh (UTC+03)',
    'Europe/London': 'London',
    'America/New_York': 'New York',
    'UTC': 'UTC',
  };

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) {
      setState(() => _error = 'Your session expired. Please sign in again.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Supabase.instance.client.from('businesses').insert({
        'owner_id': user.id,
        'name': _name.text.trim(),
        'industry': _industry,
        'currency': _currency,
        'country_code': _country == 'OTHER' ? null : _country,
        'timezone': _timezone,
      });
      if (mounted) widget.onCreated();
    } on PostgrestException catch (error) {
      if (mounted) setState(() => _error = 'Unable to save your business: ${error.message}');
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save your business. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _dropdown({
    required String title,
    required String value,
    required Map<String, String> options,
    required ValueChanged<String> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 9),
        DropdownButtonFormField<String>(
          key: ValueKey('$title-$value'),
          value: value,
          isExpanded: true,
          decoration: const InputDecoration(),
          items: options.entries.map((e) => DropdownMenuItem<String>(
            value: e.key,
            child: Text(
              e.value,
              overflow: TextOverflow.ellipsis,
            ),
          )).toList(),
          onChanged: _saving
              ? null
              : (newValue) {
            if (newValue != null) {
              setState(() => onChanged(newValue));
            }
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 650;
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: narrow ? 20 : 32,
                vertical: narrow ? 24 : 44,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 790),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 42, height: 42,
                            decoration: BoxDecoration(color: AppColors.blue, borderRadius: BorderRadius.circular(12)),
                            child: const Icon(Icons.insights_rounded, color: Colors.white),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(child: Text('BusinessPilot', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 21, color: AppColors.navy))),
                          TextButton(
                            onPressed: _saving ? null : () => Supabase.instance.client.auth.signOut(),
                            child: const Text('Sign out'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 36),
                      const Text('LET\'S GET YOU SET UP', style: TextStyle(color: AppColors.blue, letterSpacing: 1.3, fontSize: 12, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Text('Create your business workspace', style: TextStyle(
                        color: AppColors.navy,
                        fontSize: narrow ? 27 : 34,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.7,
                      )),
                      const SizedBox(height: 10),
                      const Text('Tell us a little about your business. You can connect a POS system once your workspace is ready.',
                        style: TextStyle(color: AppColors.muted, fontSize: 15, height: 1.5)),
                      const SizedBox(height: 27),
                      Container(
                        padding: EdgeInsets.all(narrow ? 22 : 34),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(color: AppColors.border),
                          borderRadius: BorderRadius.circular(22),
                          boxShadow: const [BoxShadow(color: Color(0x0A0F172A), blurRadius: 30, offset: Offset(0, 12))],
                        ),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Row(children: [
                                Icon(Icons.storefront_outlined, color: AppColors.blue),
                                SizedBox(width: 10),
                                Expanded(child: Text('Business details', style: TextStyle(color: AppColors.navy, fontSize: 19, fontWeight: FontWeight.w800))),
                              ]),
                              const SizedBox(height: 7),
                              const Text('We\'ll use these details to personalize your workspace.', style: TextStyle(color: AppColors.muted)),
                              const SizedBox(height: 28),
                              const Text('Business name', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                              const SizedBox(height: 9),
                              TextFormField(
                                controller: _name,
                                enabled: !_saving,
                                maxLength: 120,
                                textCapitalization: TextCapitalization.words,
                                decoration: const InputDecoration(hintText: 'e.g. Al Noor Trading', prefixIcon: Icon(Icons.business_outlined), counterText: ''),
                                validator: (value) {
                                  final length = value?.trim().length ?? 0;
                                  return length < 2 || length > 120 ? 'Enter a business name (2–120 characters)' : null;
                                },
                              ),
                              const SizedBox(height: 22),
                              _dropdown(title: 'Business industry', value: _industry, options: _industries,
                                onChanged: (v) => _industry = v),
                              const SizedBox(height: 22),
                              if (narrow) ...[
                                _dropdown(title: 'Currency', value: _currency,
                                  options: {for (final c in _currencies) c: c}, onChanged: (v) => _currency = v),
                                const SizedBox(height: 22),
                                _dropdown(title: 'Country', value: _country, options: _countries,
                                  onChanged: (v) => _country = v),
                              ] else Row(children: [
                                Expanded(child: _dropdown(title: 'Currency', value: _currency,
                                  options: {for (final c in _currencies) c: c}, onChanged: (v) => _currency = v)),
                                const SizedBox(width: 18),
                                Expanded(child: _dropdown(title: 'Country', value: _country,
                                  options: _countries, onChanged: (v) => _country = v)),
                              ]),
                              const SizedBox(height: 22),
                              _dropdown(title: 'Business time zone', value: _timezone, options: _timezones,
                                onChanged: (v) => _timezone = v),
                              if (_error != null) ...[
                                const SizedBox(height: 22),
                                Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(12)),
                                  child: Text(_error!, style: const TextStyle(color: Color(0xFF991B1B))),
                                ),
                              ],
                              const SizedBox(height: 28),
                              FilledButton.icon(
                                onPressed: _saving ? null : _create,
                                icon: _saving
                                  ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                  : const Icon(Icons.arrow_forward_rounded),
                                label: Text(_saving ? 'Creating workspace...' : 'Create business workspace'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(Icons.lock_outline, color: AppColors.muted, size: 16),
                        SizedBox(width: 7),
                        Flexible(child: Text('Your business records will be protected with account-based access rules.',
                          style: TextStyle(color: AppColors.muted, fontSize: 12), textAlign: TextAlign.center)),
                      ]),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
