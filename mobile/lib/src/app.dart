import 'core/lifecycle.dart';
import 'state/alerts.dart';
import 'state/push.dart';
import 'state/realtime.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme.dart';
import 'router.dart';
import 'state/providers.dart';
import 'widgets/request_alert.dart';

class KaziApp extends ConsumerStatefulWidget {
  const KaziApp({super.key});

  @override
  ConsumerState<KaziApp> createState() => _KaziAppState();
}

class _KaziAppState extends ConsumerState<KaziApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Polls pause while the app is hidden and resume the moment it is back.
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) =>
          appForeground.value = state == AppLifecycleState.resumed,
    );
    // Preferences are local-first, so they load before the first frame settles.
    WidgetsBinding.instance.addPostFrameCallback((_) => loadPreferences(ref));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The live-updates socket lives as long as the app does.
    ref.watch(realtimeProvider);
    // Phone push for when the app is closed (a no-op without Firebase set up).
    ref.watch(pushProvider);
    // System notifications for news arriving while the app is running.
    ref.watch(alertsProvider);
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'KAZI',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ref.watch(themeModeProvider),
      routerConfig: router,
      // Above every screen: a job request must be seen wherever the worker is.
      builder: (context, child) => Stack(
        children: [child ?? const SizedBox.shrink(), const RequestAlert()],
      ),
    );
  }
}
