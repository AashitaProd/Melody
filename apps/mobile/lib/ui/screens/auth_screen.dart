import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../state/app_store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/theme_toggle.dart';

/// Email + password sign in / sign up. Guests can use the app without it;
/// signing in keeps songs, takes and the voice profile on the account.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.signUp = false});

  /// Start on "Create account" instead of "Sign in".
  final bool signUp;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  late bool _signUp = widget.signUp;
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _showPassword = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _busy = true);
    final store = AppScope.read(context);
    try {
      if (_signUp) {
        await store.signUp(
          email: _email.text.trim(),
          password: _password.text,
          displayName: _name.text.trim().isEmpty ? null : _name.text.trim(),
        );
      } else {
        await store.signIn(email: _email.text.trim(), password: _password.text);
      }
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.of(context).popUntil((r) => r.isFirst);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            _signUp ? 'Welcome to Melody, ${store.userName}!' : 'Signed in as ${store.email ?? store.userName}',
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      setState(() {
        _busy = false;
        _error = e.userMessage;
      });
    }
  }

  void _setMode(bool signUp) {
    if (_busy || signUp == _signUp) return;
    setState(() {
      _signUp = signUp;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        title: const AppLogo(byline: true),
        centerTitle: false,
        actions: const [
          ThemeModeToggle(),
          SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.xl),
            children: [
              Text(_signUp ? 'Create your account' : 'Welcome back', style: context.text.headlineMedium),
              const SizedBox(height: 6),
              Text(
                _signUp
                    ? 'Keep your songs, takes and voice profile on any device.'
                    : 'Sign in to pick up your songs and coach plan.',
                style: context.text.bodyMedium?.copyWith(color: c.textMuted),
              ),
              const SizedBox(height: AppSpacing.xl),
              SegmentedControl<bool>(
                segments: const [Segment(false, 'Sign in'), Segment(true, 'Create account')],
                selected: _signUp,
                onChanged: _busy ? null : _setMode,
              ),
              const SizedBox(height: AppSpacing.xl),
              if (_signUp) ...[
                const _FieldLabel('Your name', optional: true),
                TextFormField(
                  controller: _name,
                  enabled: !_busy,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.name],
                  validator: (v) => (v ?? '').trim().length > 60 ? 'Keep it under 60 characters.' : null,
                ),
                const SizedBox(height: AppSpacing.lg),
              ],
              const _FieldLabel('Email'),
              TextFormField(
                controller: _email,
                enabled: !_busy,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(hintText: 'you@example.com'),
                validator: (v) {
                  final t = (v ?? '').trim();
                  if (t.isEmpty) return 'Enter your email.';
                  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)) return 'Enter a valid email address.';
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.lg),
              const _FieldLabel('Password'),
              TextFormField(
                controller: _password,
                enabled: !_busy,
                obscureText: !_showPassword,
                textInputAction: TextInputAction.done,
                autofillHints: [_signUp ? AutofillHints.newPassword : AutofillHints.password],
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  helperText: _signUp ? 'At least 8 characters.' : null,
                  helperStyle: TextStyle(color: c.textFaint),
                  suffixIcon: IconButton(
                    tooltip: _showPassword ? 'Hide password' : 'Show password',
                    icon: Icon(
                      _showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                      size: 20,
                      color: c.textFaint,
                    ),
                    onPressed: () => setState(() => _showPassword = !_showPassword),
                  ),
                ),
                validator: (v) {
                  final t = v ?? '';
                  if (t.isEmpty) return 'Enter your password.';
                  if (_signUp && t.length < 8) return 'Use at least 8 characters.';
                  return null;
                },
              ),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.lg),
                Notice(tone: NoticeTone.error, child: Text(_error!)),
              ],
              const SizedBox(height: AppSpacing.xl),
              PrimaryButton(
                label: _signUp ? 'Create account' : 'Sign in',
                icon: _signUp ? Icons.person_add_alt_outlined : Icons.login_rounded,
                busy: _busy,
                onPressed: _busy ? null : _submit,
              ),
              const SizedBox(height: AppSpacing.xxl),
              Container(
                padding: const EdgeInsets.only(top: AppSpacing.lg),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.separator, width: 0.5)),
                ),
                child: Text(
                  'No account needed to try it. You can keep using Melody as a guest.',
                  style: context.text.bodySmall?.copyWith(color: c.textMuted, height: 1.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Field label above an input (web: label + input stacked).
class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.label, {this.optional = false});

  final String label;
  final bool optional;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Text.rich(
        TextSpan(
          text: label,
          style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
          children: [
            if (optional)
              TextSpan(
                text: ' (optional)',
                style: TextStyle(color: c.textFaint, fontWeight: FontWeight.w400),
              ),
          ],
        ),
      ),
    );
  }
}
