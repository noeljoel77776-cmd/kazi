import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/i18n.dart';
import '../core/theme.dart';
import '../state/providers.dart';

/// Bottom navigation wrapper for the four top-level destinations.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.state, required this.child});

  final GoRouterState state;
  final Widget child;

  static const _tabs = ['/', '/jobs', '/workers', '/account'];

  int get _index {
    final location = state.matchedLocation;
    final i = _tabs.indexWhere(
      (t) => t == '/' ? location == '/' : location.startsWith(t),
    );
    return i < 0 ? 0 : i;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);

    // Watched, not read: the publisher only runs while something is listening,
    // and the shell is alive for exactly as long as the app is in use. It does
    // nothing unless this account is a worker with a job in progress.
    ref.watch(workerLocationPublisherProvider);

    return Scaffold(
      body: child,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: c.line))),
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (i) => context.go(_tabs[i]),
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon: const Icon(Icons.home_rounded),
              label: S.home(lang),
            ),
            NavigationDestination(
              icon: const Icon(Icons.work_outline_rounded),
              selectedIcon: const Icon(Icons.work_rounded),
              label: S.jobsTab(lang),
            ),
            NavigationDestination(
              icon: const Icon(Icons.people_outline_rounded),
              selectedIcon: const Icon(Icons.people_rounded),
              label: S.workers(lang),
            ),
            NavigationDestination(
              icon: const Icon(Icons.person_outline_rounded),
              selectedIcon: const Icon(Icons.person_rounded),
              label: S.account(lang),
            ),
          ],
        ),
      ),
    );
  }
}
