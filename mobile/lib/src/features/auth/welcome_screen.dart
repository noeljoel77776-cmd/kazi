import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// The one question asked after a first sign-in: why are you here?
///
/// Signing in and signing up are the same action in this app — a phone number
/// is the identity — so there is no separate sign-up form to put this on. It
/// is asked once, recorded on the account, and never asked again.
///
/// Only the two sides of the marketplace are offered. Agent and administrator
/// are granted by an administrator, never chosen: a role you can pick for
/// yourself is not a permission.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _choose(String intent) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).chooseIntent(intent);
      await ref.read(sessionProvider.notifier).restore();
      if (!mounted) return;
      // Choosing to work does not make anyone a worker; it takes them to the
      // screen where they say what they do.
      context.go(intent == 'work' ? '/work' : '/');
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
    final name = ref.watch(sessionProvider).user?.fullName.split(' ').first;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 20),
              Text(
                name == null
                    ? const TP('Welcome to KAZI', 'Karibu KAZI')(lang)
                    : TP('Welcome, $name', 'Karibu, $name')(lang),
                style: display(30, weight: 700, color: c.ink),
              ),
              const SizedBox(height: 8),
              Text(
                const TP(
                  'What brings you here? You can do both later — this just '
                      'decides where we start.',
                  'Umekuja kwa ajili ya nini? Unaweza kufanya vyote baadaye — '
                      'hii inaamua tu tuanzie wapi.',
                )(lang),
                style: sans(14.5, color: c.ink2, height: 1.5),
              ),
              const SizedBox(height: 28),

              _Choice(
                icon: Icons.person_search_rounded,
                title: const TP('I need something done', 'Nahitaji kazi ifanyike')(lang),
                body: const TP(
                  'Post a job and pick from workers near you.',
                  'Tuma kazi na uchague kutoka wafanyakazi wa karibu.',
                )(lang),
                onTap: _busy ? null : () => _choose('hire'),
              ),
              const SizedBox(height: 12),
              _Choice(
                icon: Icons.handyman_rounded,
                title: const TP('I want to work', 'Nataka kufanya kazi')(lang),
                body: const TP(
                  'Offer your skills and get paid for jobs nearby.',
                  'Toa ujuzi wako upate malipo kwa kazi za karibu.',
                )(lang),
                onTap: _busy ? null : () => _choose('work'),
              ),

              if (_error != null) ...[
                const SizedBox(height: 16),
                ErrorNote(_error!),
              ],
              const Spacer(),
              if (_busy) const Center(child: CircularProgressIndicator()),
            ],
          ),
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String body;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return KaziCard(
      onTap: onTap,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.brandSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, size: 23, color: c.brand),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: sans(15.5, weight: 700, color: c.ink)),
                const SizedBox(height: 3),
                Text(body, style: sans(13, color: c.ink2, height: 1.4)),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, size: 22, color: c.ink3),
        ],
      ),
    );
  }
}
