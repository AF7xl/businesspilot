import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/app_theme.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _login = true;
  bool _loading = false;
  bool _obscure = true;
  String? _feedback;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _toggleMode() {
    setState(() {
      _login = !_login;
      _feedback = null;
      _formKey.currentState?.reset();
      _password.clear();
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _feedback = null;
    });

    try {
      final auth = Supabase.instance.client.auth;
      if (_login) {
        await auth.signInWithPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
      } else {
        final response = await auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
        );
        if (!mounted) return;
        if (response.session == null) {
          setState(() {
            _login = true;
            _password.clear();
            _feedback = 'Check your email to finish creating your account.';
          });
        }
      }
    } on AuthException catch (error) {
      if (mounted) setState(() => _feedback = error.message);
    } catch (_) {
      if (mounted) setState(() => _feedback = 'We couldn’t connect. Check your internet and try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final desktop = constraints.maxWidth >= 960;
          return Row(
            children: [
              if (desktop) const Expanded(flex: 11, child: _BrandPanel()),
              Expanded(
                flex: 10,
                child: Container(
                  color: AppColors.canvas,
                  child: Center(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.symmetric(
                        horizontal: desktop ? 52 : 24,
                        vertical: 36,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 430),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (!desktop) ...[
                                const _Logo(dark: true),
                                const SizedBox(height: 45),
                              ],
                              Text(
                                _login ? 'Welcome to BusinessPilot' : 'Your business starts here',
                                style: const TextStyle(
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.navy,
                                  letterSpacing: -0.7,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _login
                                    ? 'A clear view of your business, in one beautiful workspace.'
                                    : 'Create your workspace and start with the data you already have.',
                                style: const TextStyle(fontSize: 15, color: AppColors.muted),
                              ),
                              const SizedBox(height: 34),
                              const Text('Email address', style: TextStyle(fontWeight: FontWeight.w600)),
                              const SizedBox(height: 9),
                              TextFormField(
                                controller: _email,
                                enabled: !_loading,
                                textInputAction: TextInputAction.next,
                                keyboardType: TextInputType.emailAddress,
                                autofillHints: const [AutofillHints.email],
                                decoration: const InputDecoration(
                                  hintText: 'you@example.com',
                                  prefixIcon: Icon(Icons.mail_outline_rounded),
                                ),
                                validator: (value) {
                                  final email = value?.trim() ?? '';
                                  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
                                    return 'Enter a valid email address';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 20),
                              const Text('Password', style: TextStyle(fontWeight: FontWeight.w600)),
                              const SizedBox(height: 9),
                              TextFormField(
                                controller: _password,
                                enabled: !_loading,
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) { if (!_loading) _submit(); },
                                obscureText: _obscure,
                                autofillHints: [_login ? AutofillHints.password : AutofillHints.newPassword],
                                decoration: InputDecoration(
                                  hintText: _login ? 'Enter your password' : 'At least 8 characters',
                                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                                  suffixIcon: IconButton(
                                    tooltip: _obscure ? 'Show password' : 'Hide password',
                                    onPressed: () => setState(() => _obscure = !_obscure),
                                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                  ),
                                ),
                                validator: (value) => (value?.length ?? 0) < 8
                                    ? 'Password must be at least 8 characters'
                                    : null,
                              ),
                              if (_feedback != null) ...[
                                const SizedBox(height: 18),
                                Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: AppColors.softBlue,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(_feedback!, style: const TextStyle(fontSize: 13, color: AppColors.navy)),
                                ),
                              ],
                              const SizedBox(height: 26),
                              FilledButton(
                                onPressed: _loading ? null : _submit,
                                child: _loading
                                    ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(_login ? 'Sign in' : 'Create account'),
                                          const SizedBox(width: 10),
                                          const Icon(Icons.arrow_forward_rounded, size: 19),
                                        ],
                                      ),
                              ),
                              const SizedBox(height: 23),
                              Wrap(
                                alignment:WrapAlignment.center,
                                crossAxisAlignment:WrapCrossAlignment.center,
                                spacing:4,
                                children: [
                                  Text(_login ? 'New to BusinessPilot?' : 'Already have an account?',
                                    style: const TextStyle(color: AppColors.muted)),
                                  TextButton(
                                    onPressed: _loading ? null : _toggleMode,
                                    child: Text(_login ? 'Create account' : 'Sign in'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 26),
                              const Divider(color: AppColors.border),
                              const SizedBox(height: 12),
                              const Text(
                                'Your data belongs to your business. Only authorized access is permitted.',
                                style: TextStyle(fontSize: 12, color: AppColors.muted, height: 1.5),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({required this.dark});
  final bool dark;
  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: dark ? AppColors.blue : Colors.white.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(11),
          ),
          child: const Icon(Icons.insights_rounded, color: Colors.white, size: 24),
        ),
        const SizedBox(width: 12),
        Flexible(child:Text(
          'BusinessPilot',
          maxLines:1,
          overflow:TextOverflow.ellipsis,
          style: TextStyle(
            color: dark ? AppColors.navy : Colors.white,
            fontSize: 21,
            letterSpacing: -0.6,
            fontWeight: FontWeight.w800,
          ),
        )),
      ],
    );
  }
}


class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF10282B),
            Color(0xFF1F4945),
            Color(0xFF35695E),
          ],
        ),
      ),
      padding: const EdgeInsets.all(32),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment:
                MainAxisAlignment.spaceBetween,
                children: [
                  const _Logo(dark: false),

                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 28,
                    ),
                    child: Column(
                      crossAxisAlignment:
                      CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'See the big picture.\n'
                              'Grow with confidence.',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 37,
                            height: 1.2,
                            letterSpacing: -1,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Understand your money, spot problems early, '
                              'and know what to do next. Simple from day one.',
                          style: TextStyle(
                            color: Colors.white.withValues(
                              alpha: 0.80,
                            ),
                            fontSize: 16,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 24),

                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(
                              alpha: 0.09,
                            ),
                            border: Border.all(
                              color: Colors.white.withValues(
                                alpha: 0.20,
                              ),
                            ),
                            borderRadius:
                            BorderRadius.circular(20),
                          ),
                          child: const Column(
                            crossAxisAlignment:
                            CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.analytics_outlined,
                                    color: Colors.white,
                                  ),
                                  SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      'A clearer view of your business',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight:
                                        FontWeight.w700,
                                        fontSize: 17,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 18),
                              _FeatureItem(
                                icon: Icons
                                    .stacked_line_chart_rounded,
                                label:
                                'See how your business is doing',
                              ),
                              SizedBox(height: 12),
                              _FeatureItem(
                                icon: Icons.hub_outlined,
                                label: 'Add a file or connect your system',
                              ),
                              SizedBox(height: 12),
                              _FeatureItem(
                                icon:
                                Icons.auto_awesome_outlined,
                                label:
                                'Know what to check next',
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  Text(
                    'BusinessPilot · Clarity for every business',
                    style: TextStyle(
                      color: Colors.white.withValues(
                        alpha: 0.65,
                      ),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}


class _FeatureItem extends StatelessWidget {
  const _FeatureItem({required this.icon, required this.label});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: const Color(0xFFE9D5AE), size: 20),
        const SizedBox(width: 12),
        Expanded(child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 14))),
      ],
    );
  }
}
