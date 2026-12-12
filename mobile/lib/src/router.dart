import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'features/account/notifications_screen.dart';
import 'features/account/account_screen.dart';
import 'features/auth/register_screen.dart';
import 'features/auth/sign_in_screen.dart';
import 'features/auth/staff_screen.dart';
import 'features/home/home_screen.dart';
import 'features/jobs/job_detail_screen.dart';
import 'features/jobs/jobs_screen.dart';
import 'features/jobs/messages_screen.dart';
import 'features/jobs/new_job_screen.dart';
import 'features/jobs/team_request_screen.dart';
import 'features/shell.dart';
import 'features/workers/worker_detail_screen.dart';
import 'features/work/earnings_screen.dart';
import 'features/account/plan_screen.dart';
import 'features/account/spending_screen.dart';
import 'features/work/work_screen.dart';
import 'features/workers/workers_screen.dart';
import 'core/theme.dart';
import 'widgets/registration_status.dart';
import 'state/providers.dart';

/// The app's top navigator, for things shown above every screen (the job
/// request alert opens its sheet here).
final rootNavigatorKey = GlobalKey<NavigatorState>();
final _rootKey = rootNavigatorKey;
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

      // Staff run KAZI from the web console; they never hire or work, so the
      // marketplace screens are not theirs.
      final user = session.user!;
      final here = state.matchedLocation;
      if (user.isStaff) return here == '/staff' ? null : '/staff';

      // A new or rejected account registers before anything else. Pending
      // accounts may look around; the API refuses them anything that hires
      // or works, and the home screen says why.
      if (user.mustRegister) return here == '/register' ? null : '/register';
      if (const {'/register', '/staff'}.contains(here) || signingIn) return '/';
      // Workers take jobs; they do not post them (the API refuses it too), so
      // the posting form is never theirs — not even from an old link.
      if (user.isWorker && (here == '/jobs/new' || here == '/team-requests/new')) {
        return '/jobs';
      }
      return null;
    },
    refreshListenable: _SessionListenable(ref),
    routes: [
      GoRoute(
        path: '/signin',
        pageBuilder: (_, __) => _tab(const SignInScreen()),
      ),
      GoRoute(
        path: '/register',
        pageBuilder: (_, __) => _tab(const RegisterScreen()),
      ),
      GoRoute(
        path: '/staff',
        pageBuilder: (_, __) => _tab(const StaffScreen()),
      ),
      ShellRoute(
        navigatorKey: _shellKey,
        builder: (context, state, child) =>
            AppShell(state: state, child: child),
        routes: [
          GoRoute(path: '/', pageBuilder: (_, __) => _tab(const HomeScreen())),
          GoRoute(
            path: '/jobs',
            pageBuilder: (_, __) => _tab(const JobsScreen()),
          ),
          GoRoute(
            path: '/workers',
            pageBuilder: (_, __) => _tab(const WorkersScreen()),
          ),
          GoRoute(
            path: '/account',
            pageBuilder: (_, __) => _tab(const AccountScreen()),
          ),
        ],
      ),
      GoRoute(
        path: '/work',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, __) =>
            _pushed(context, _approved(ref, const WorkScreen())),
      ),
      GoRoute(
        path: '/earnings',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, __) => _pushed(context, const EarningsScreen()),
      ),
      GoRoute(
        path: '/plan',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, __) => _pushed(context, const PlanScreen()),
      ),
      GoRoute(
        path: '/spending',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, __) => _pushed(context, const SpendingScreen()),
      ),
      GoRoute(
        path: '/notifications',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, __) =>
            _pushed(context, const NotificationsScreen()),
      ),
      GoRoute(
        path: '/messages',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, __) => _pushed(context, const MessagesScreen()),
      ),
      GoRoute(
        path: '/team-requests/new',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, __) =>
            _pushed(context, _approved(ref, const TeamRequestScreen())),
      ),
      GoRoute(
        path: '/team-requests/:id',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, state) => _pushed(
          context,
          TeamDetailScreen(id: state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/jobs/new',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, __) =>
            _pushed(context, _approved(ref, const NewJobScreen())),
      ),
      GoRoute(
        path: '/jobs/:id',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, state) => _pushed(
          context,
          JobDetailScreen(jobId: state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/workers/:id',
        parentNavigatorKey: _rootKey,
        pageBuilder: (context, state) => _pushed(
          context,
          WorkerDetailScreen(workerId: state.pathParameters['id']!),
        ),
      ),
    ],
  );
});

/// [screen] for an approved account; for one still being reviewed, a page
/// that says so instead of a form the server would refuse.
Widget _approved(Ref ref, Widget screen) =>
    (ref.read(sessionProvider).user?.isVerified ?? false)
    ? screen
    : const AwaitingApprovalScreen();

/// A pushed screen.
///
/// On iOS, the system page: it slides in from the right and the edge swipe
/// takes it back, tracking the finger 1:1 and finishing at the finger's speed.
/// People reach for that swipe without thinking; a custom transition that
/// drops it makes every screen feel like a trap.
///
/// Elsewhere it rises a little as it fades in. With Reduce Motion on, either
/// becomes a plain cross-fade: still a change the eye can follow, no travel.
Page<void> _pushed(BuildContext context, Widget child) {
  final reduce = context.reduceMotion;
  if (!reduce && Theme.of(context).platform == TargetPlatform.iOS) {
    return CupertinoPage<void>(child: child);
  }
  return CustomTransitionPage<void>(
    child: child,
    transitionDuration: KaziMotion.slow,
    reverseTransitionDuration: KaziMotion.base,
    transitionsBuilder: (context, animation, _, child) {
      final eased = CurvedAnimation(parent: animation, curve: KaziMotion.enter);
      if (reduce) return FadeTransition(opacity: eased, child: child);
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
}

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
