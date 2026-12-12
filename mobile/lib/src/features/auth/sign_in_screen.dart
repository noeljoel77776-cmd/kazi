import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n.dart';
import '../../core/social_sign_in.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/language_toggle.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _phone = TextEditingController();
  final _name = TextEditingController();
  final _code = TextEditingController();

  bool _codeStep = false;
  bool _busy = false;
  String? _devCode;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  String get _normalisedPhone {
    final digits = _phone.text.replaceAll(RegExp(r'\D'), '');
    return '+255${digits.replaceFirst(RegExp(r'^(255)?0?'), '')}';
  }

  /// Runs a provider's flow and exchanges the token it returns for a session.
  Future<void> _social(String provider) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = provider == 'apple'
          ? await SocialSignIn.apple()
          : await SocialSignIn.google();
      await ref
          .read(sessionProvider.notifier)
          .signInWithProvider(
            provider: provider,
            idToken: result.idToken,
            fullName: result.fullName,
          );
    } on SocialSignInCancelled {
      // Backing out is not an error, and saying so would imply it went wrong.
    } on SocialSignInFailure catch (e) {
      setState(() => _error = e.message);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dev = await ref
          .read(apiProvider)
          .startPhone(_normalisedPhone, fullName: _name.text.trim());
      setState(() {
        _devCode = dev;
        _codeStep = true;
      });
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .signIn(_normalisedPhone, _code.text.trim());
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'KAZI',
                    style: display(40, weight: 800, color: c.brand, height: 1),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: c.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const Spacer(),
                  const LanguageToggle(),
                ],
              ),
              const SizedBox(height: 28),
              _StepBar(step: _codeStep ? 2 : 1),
              const SizedBox(height: 24),
              Text(
                _codeStep ? S.otpTitle(lang) : S.phoneTitle(lang),
                style: display(27, weight: 700, color: c.ink),
              ),
              const SizedBox(height: 8),
              Text(
                _codeStep
                    ? '${S.otpSentTo(lang)} $_normalisedPhone'
                    : S.phoneBody(lang),
                style: sans(14.5, color: c.ink2, height: 1.6),
              ),
              const SizedBox(height: 24),

              if (!_codeStep) ...[
                Text(
                  S.phoneLabel(lang),
                  style: sans(13, weight: 700, color: c.ink),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumberNational],
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: sans(17, weight: 600, color: c.ink),
                  decoration: InputDecoration(
                    hintText: '712 345 678',
                    prefixIcon: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 8, 16),
                      child: Text(
                        '+255',
                        style: sans(16, weight: 700, color: c.ink2),
                      ),
                    ),
                    prefixIconConstraints: const BoxConstraints(minWidth: 0),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 18),
                Text(
                  S.yourName(lang),
                  style: sans(13, weight: 700, color: c.ink),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  style: sans(15, weight: 500, color: c.ink),
                  decoration: const InputDecoration(hintText: 'Fatma Hamad'),
                ),
              ] else ...[
                if (_devCode != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: c.accent),
                    ),
                    child: Text(
                      '${S.devCode(lang)} $_devCode',
                      style: sans(13, weight: 600, color: c.accentInk),
                    ),
                  ),
                TextField(
                  controller: _code,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  textAlign: TextAlign.center,
                  style: sans(
                    32,
                    weight: 800,
                    color: c.ink,
                  ).copyWith(letterSpacing: 12),
                  decoration: const InputDecoration(hintText: '0000'),
                  onChanged: (_) => setState(() {}),
                ),
              ],

              if (_error != null) ErrorNote(_error!),
              const SizedBox(height: 24),

              FilledButton(
                onPressed: _busy
                    ? null
                    : _codeStep
                    ? (_code.text.length == 4 ? _verify : null)
                    : (_phone.text.replaceAll(RegExp(r'\D'), '').length >= 9
                          ? _sendCode
                          : null),
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : Text(_codeStep ? S.verify(lang) : S.sendCode(lang)),
              ),

              if (_codeStep) ...[
                const SizedBox(height: 6),
                // Centred under the button it belongs to; left-aligned it sat
                // a button-padding in from the edge everything else shares.
                Center(
                  child: TextButton(
                    onPressed: () => setState(() {
                      _codeStep = false;
                      _error = null;
                    }),
                    child: Text(
                      S.back(lang),
                      style: sans(14, weight: 700, color: c.ink2),
                    ),
                  ),
                ),
              ],

              // Offered on the phone step only: part-way through entering a
              // code is the wrong moment to be shown another way in.
              if (!_codeStep) ...[
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(child: Divider(color: c.line)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        const TP('or', 'au')(lang),
                        style: sans(12.5, weight: 600, color: c.ink3),
                      ),
                    ),
                    Expanded(child: Divider(color: c.line)),
                  ],
                ),
                const SizedBox(height: 16),

                if (SocialSignIn.appleAvailable) ...[
                  _SocialButton(
                    icon: Icons.apple,
                    label: const TP('Continue with Apple', 'Endelea na Apple')(
                      lang,
                    ),
                    // Apple asks for its button in black on a light background
                    // and white on a dark one.
                    background: context.isDark ? Colors.white : Colors.black,
                    foreground: context.isDark ? Colors.black : Colors.white,
                    onPressed: _busy ? null : () => _social('apple'),
                  ),
                  const SizedBox(height: 10),
                ],

                _SocialButton(
                  icon: Icons.account_circle_outlined,
                  label: const TP('Continue with Google', 'Endelea na Google')(
                    lang,
                  ),
                  background: c.surface,
                  foreground: c.ink,
                  border: c.line,
                  onPressed: _busy ? null : () => _social('google'),
                ),
              ],

              const SizedBox(height: 32),
              Text(
                S.terms(lang),
                textAlign: TextAlign.center,
                style: sans(11.5, color: c.ink3, height: 1.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepBar extends StatelessWidget {
  const _StepBar({required this.step});
  final int step;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Row(
      children: List.generate(3, (i) {
        return Expanded(
          child: Container(
            height: 4,
            margin: EdgeInsets.only(right: i < 2 ? 6 : 0),
            decoration: BoxDecoration(
              color: i < step ? c.brand : c.line,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        );
      }),
    );
  }
}

/// A full-width provider button.
///
/// Apple and Google each publish rules for how their button may look; these
/// follow the shape and contrast but use system glyphs rather than the
/// official marks, which have to be added from each provider's brand kit
/// before the app is submitted.
class _SocialButton extends StatelessWidget {
  const _SocialButton({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onPressed,
    this.border,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final Color? border;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 54,
      child: FilledButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 21, color: foreground),
        label: Text(label, style: sans(15.5, weight: 700, color: foreground)),
        style: FilledButton.styleFrom(
          backgroundColor: background,
          disabledBackgroundColor: background.withValues(alpha: 0.5),
          minimumSize: const Size.fromHeight(54),
          side: border == null ? null : BorderSide(color: border!, width: 1.5),
        ),
      ),
    );
  }
}
