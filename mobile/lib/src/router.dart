import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'features/account/account_screen.dart';
import 'features/auth/sign_in_screen.dart';
import 'features/home/home_screen.dart';
import 'features/jobs/job_detail_screen.dart';
import 'features/jobs/jobs_screen.dart';
import 'features/jobs/new_job_screen.dart';
import 'features/shell.dart';
import 'features/workers/worker_detail_screen.dart';
import 'features/workers/workers_screen.dart';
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
      if (signingIn) return '/';
      return null;
    },
    refreshListenable: _SessionListenable(ref),
    routes: [
      GoRoute(path: '/signin', builder: (_, __) => const SignInScreen()),
      ShellRoute(
        navigatorKey: _shellKey,
        builder: (context, state, child) => AppShell(state: state, child: child),
        routes: [
          GoRoute(path: '/', builder: (_, __) => const HomeScreen()),
          GoRoute(path: '/jobs', builder: (_, __) => const JobsScreen()),
          GoRoute(path: '/workers', builder: (_, __) => const WorkersScreen()),
          GoRoute(path: '/account', builder: (_, __) => const AccountScreen()),
        ],
      ),
      GoRoute(
        path: '/jobs/new',
        parentNavigatorKey: _rootKey,
        builder: (_, __) => const NewJobScreen(),
      ),
      GoRoute(
        path: '/jobs/:id',
        parentNavigatorKey: _rootKey,
        builder: (_, state) => JobDetailScreen(jobId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/workers/:id',
        parentNavigatorKey: _rootKey,
        builder: (_, state) => WorkerDetailScreen(workerId: state.pathParameters['id']!),
      ),
    ],
  );
});

/// Bridges the session provider to go_router's refresh mechanism.
class _SessionListenable extends ChangeNotifier {
  _SessionListenable(Ref ref) {
    ref.listen(sessionProvider, (_, __) => notifyListeners());
  }
}
