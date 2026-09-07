import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme.dart';
import 'router.dart';
import 'state/providers.dart';

class KaziApp extends ConsumerStatefulWidget {
  const KaziApp({super.key});

  @override
  ConsumerState<KaziApp> createState() => _KaziAppState();
}

class _KaziAppState extends ConsumerState<KaziApp> {
  @override
  void initState() {
    super.initState();
    // Preferences are local-first, so they load before the first frame settles.
    WidgetsBinding.instance.addPostFrameCallback((_) => loadPreferences(ref));
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'KAZI',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ref.watch(themeModeProvider),
      routerConfig: router,
    );
  }
}
