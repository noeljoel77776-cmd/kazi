import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'features/account/account_screen.dart';
import 'features/auth/sign_in_screen.dart';
import 'features/auth/welcome_screen.dart';
import 'features/home/home_screen.dart';
import 'features/jobs/job_detail_screen.dart';
import 'features/jobs/jobs_screen.dart';
import 'features/jobs/new_job_screen.dart';
import 'features/shell.dart';
import 'features/workers/worker_detail_screen.dart';
import 'features/work/work_screen.dart';
import 'features/workers/workers_screen.dart';
import 'core/theme.dart';
import 'state/providers.dart';

final _rootKey = GlobalKey<NavigatorState>();
final _shellKey = GlobalKey<NavigatorState>();

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: '/',
    // Anything outside sign-in needs an account; the redirect keeps that in one
    // place rather than guarding every screen.
    redirect: (context, state) {
      final session = ref.read(sessionProvider);
      if (session.loading) return null;

      final signingIn = state.matchedLocation == '/signin';
      if (!session.signedIn) return signingIn ? null : '/signin';

      // Asked once, after the first sign-in, and unskippable — but only for
      // the two sides of the marketplace. Staff accounts are created by an
      // administrator and are already answered, so this never traps them.
      final welcoming = state.matchedLocation == '/welcome';
      if (session.user?.needsOnboarding ?? false) {
        return welcoming ? null : '/welcome';
      }
      if (welcoming || signingIn) return '/';
      return null;
    },
    refreshListenable: _SessionListenable(ref),
    routes: [
      GoRoute(path: '/signin', pageBuilder: (_, __) => _tab(const SignInScreen())),
      GoRoute(path: '/welcome', pageBuilder: (_, __) => _tab(const WelcomeScreen())),
      ShellRoute(
        navigatorKey: _shellKey,
        builder: (context, state, child) => AppShell(state: state, child: child),
        routes: [
          GoRoute(path: '/', pageBuilder: (_, __) => _tab(const HomeScreen())),
          GoRoute(path: '/jobs', pageBuilder: (_, __) => _tab(const JobsScreen())),
          GoRoute(path: '/workers', pageBuilder: (_, __) => _tab(const WorkersScreen())),
          GoRoute(path: '/account', pageBuilder: (_, __) => _tab(const AccountScreen())),
        ],
      ),
      GoRoute(
        path: '/work',
        parentNavigatorKey: _rootKey,
        pageBuilder: (_, __) => _pushed(const WorkScreen()),
      ),
      GoRoute(
        path: '/jobs/new',
        parentNavigatorKey: _rootKey,
        pageBuilder: (_, __) => _pushed(const NewJobScreen()),
      ),
      GoRoute(
        path: '/jobs/:id',
        parentNavigatorKey: _rootKey,
        pageBuilder: (_, state) =>
            _pushed(JobDetailScreen(jobId: state.pathParameters['id']!)),
      ),
      GoRoute(
        path: '/workers/:id',
        parentNavigatorKey: _rootKey,
        pageBuilder: (_, state) =>
            _pushed(WorkerDetailScreen(workerId: state.pathParameters['id']!)),
      ),
    ],
  );
});

/// A pushed screen: rises a little as it fades in, and the one behind it holds
/// still. Enough to say "this is on top of that" without the delay of a full
/// slide.
CustomTransitionPage<void> _pushed(Widget child) => CustomTransitionPage<void>(
      child: child,
      transitionDuration: KaziMotion.slow,
      reverseTransitionDuration: KaziMotion.base,
      transitionsBuilder: (context, animation, _, child) {
        if (context.reduceMotion) return child;
        final eased = CurvedAnimation(parent: animation, curve: KaziMotion.enter);
        return FadeTransition(
          opacity: eased,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.035),
              end: Offset.zero,
            ).animate(eased),
            child: child,
          ),
        );
      },
    );

/// A tab: a plain cross-fade. Tabs are siblings, so sliding between them would
/// imply a hierarchy that is not there.
CustomTransitionPage<void> _tab(Widget child) => CustomTransitionPage<void>(
      child: child,
      transitionDuration: KaziMotion.base,
      reverseTransitionDuration: KaziMotion.base,
      transitionsBuilder: (context, animation, _, child) => context.reduceMotion
          ? child
          : FadeTransition(opacity: animation, child: child),
    );

/// Bridges the session provider to go_router's refresh mechanism.
class _SessionListenable extends ChangeNotifier {
  _SessionListenable(Ref ref) {
    ref.listen(sessionProvider, (_, __) => notifyListeners());
  }
}
