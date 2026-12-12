import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

/// What an administrator or agent sees in the app.
///
/// Staff run KAZI; they never hire or work on it, and the API refuses them if
/// they try. Their tools are in the web console, so the app says so rather
/// than showing a marketplace they cannot use.
class StaffScreen extends ConsumerWidget {
  const StaffScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final user = ref.watch(sessionProvider).user;
    final admin = user?.isAdmin ?? false;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              KaziPill(admin ? 'ADMIN' : 'AGENT', icon: Icons.shield_rounded),
              const SizedBox(height: 18),
              Text(
                TP(
                  'Hi ${user?.fullName.split(' ').first ?? ''}',
                  'Habari ${user?.fullName.split(' ').first ?? ''}',
                )(lang),
                style: display(30, weight: 700, color: c.ink),
              ),
              const SizedBox(height: 10),
              Text(
                const TP(
                  'This is a KAZI staff account. Staff run KAZI and cannot hire or work on it, '
                      'so the app has nothing for you to do here.',
                  'Hii ni akaunti ya mfanyakazi wa KAZI. Wafanyakazi huendesha KAZI na hawawezi '
                      'kuajiri wala kufanya kazi, kwa hiyo hakuna cha kufanya kwenye programu hii.',
                )(lang),
                style: sans(14.5, color: c.ink2, height: 1.5),
              ),
              const SizedBox(height: 22),
              KaziCard(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    Icon(
                      Icons.desktop_windows_rounded,
                      color: c.brand,
                      size: 26,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            admin
                                ? const TP(
                                    'Use the admin console',
                                    'Tumia ukurasa wa uongozi',
                                  )(lang)
                                : const TP(
                                    'Use the agent console',
                                    'Tumia ukurasa wa afisa',
                                  )(lang),
                            style: sans(15.5, weight: 800, color: c.ink),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            const TP(
                              'Sign in on the KAZI website with your staff email.',
                              'Ingia kwenye tovuti ya KAZI kwa barua pepe yako ya kazi.',
                            )(lang),
                            style: sans(13, color: c.ink2, height: 1.4),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: () => ref.read(sessionProvider.notifier).signOut(),
                child: Text(const TP('Sign out', 'Toka')(lang)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
