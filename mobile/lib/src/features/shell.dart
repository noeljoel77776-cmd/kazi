import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    final isWorker = ref.watch(sessionProvider).user?.isWorker ?? false;

    // Watched, not read: the publisher only runs while something is listening,
    // and the shell is alive for exactly as long as the app is in use. It does
    // nothing unless this account is a worker with a job in progress.
    ref.watch(workerLocationPublisherProvider);

    // A translucent material, not an opaque strip: content scrolls under it
    // and shows through, so the bar reads as a layer floating over the page.
    // With Increase Contrast on it turns solid, because legibility over
    // moving content is the first thing a translucent surface gives up.
    final solid = MediaQuery.highContrastOf(context);
    final bar = c.surface.withValues(alpha: solid ? 1 : 0.78);

    return Scaffold(
      body: child,
      extendBody: true,
      bottomNavigationBar: ClipRect(
        child: BackdropFilter(
          filter: solid
              ? ImageFilter.blur()
              : ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: bar,
              // A hairline where the material meets the page, lighter than a
              // divider: the edge of the glass, not a wall.
              border: Border(
                top: BorderSide(
                  color: c.line.withValues(alpha: solid ? 1 : 0.6),
                  width: 0.5,
                ),
              ),
            ),
            child: NavigationBar(
              backgroundColor: Colors.transparent,
              selectedIndex: _index,
              onDestinationSelected: (i) {
                if (i != _index) HapticFeedback.selectionClick();
                context.go(_tabs[i]);
              },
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
                  // A worker's third tab is the map of work, not a list of
                  // other workers.
                  icon: Icon(
                    isWorker
                        ? Icons.map_outlined
                        : Icons.people_outline_rounded,
                  ),
                  selectedIcon: Icon(
                    isWorker ? Icons.map_rounded : Icons.people_rounded,
                  ),
                  label: isWorker
                      ? const TP('Map', 'Ramani')(lang)
                      : S.workers(lang),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.person_outline_rounded),
                  selectedIcon: const Icon(Icons.person_rounded),
                  label: S.account(lang),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
