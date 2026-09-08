import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/i18n.dart';
import '../../core/location.dart';
import '../../core/theme.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../widgets/common.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.kazi;
    final lang = ref.watch(langProvider);
    final user = ref.watch(sessionProvider).user;
    final addresses = ref.watch(addressesProvider).valueOrNull ?? const <Address>[];
    final methods = ref.watch(paymentMethodsProvider).valueOrNull ?? const <PaymentMethod>[];
    final notes = ref.watch(notificationsProvider).valueOrNull ?? const <AppNotification>[];
    final location = ref.watch(customerLocationProvider);

    if (user == null) return const SizedBox.shrink();

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(addressesProvider);
            ref.invalidate(paymentMethodsProvider);
            ref.invalidate(notificationsProvider);
            ref.invalidate(customerLocationProvider);
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
            children: [
              // Profile header — the person, not a form.
              Row(
                children: [
                  Container(
                    width: 66,
                    height: 66,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.brandSoft,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      user.initials,
                      style: display(24, weight: 800, color: c.brand),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.fullName,
                          style: display(24, weight: 700, color: c.ink),
                        ),
                        const SizedBox(height: 4),
                        Text(user.phone, style: sans(13.5, weight: 500, color: c.ink2)),
                        if (user.phoneVerified) ...[
                          const SizedBox(height: 8),
                          KaziPill(S.phoneVerified(lang), icon: Icons.check_rounded),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),

              // Where we search from — the thing the whole product depends on.
              SettingsGroup(
                title: const TP('Your location', 'Eneo lako')(lang),
                children: [
                  location.when(
                    loading: () => SettingsRow(
                      icon: Icons.my_location_rounded,
                      label: const TP('Finding you…', 'Tunakutafuta…')(lang),
                      last: true,
                    ),
                    error: (_, __) => SettingsRow(
                      icon: Icons.location_off_rounded,
                      label: const TP('Location unavailable', 'Eneo halipatikani')(lang),
                      tone: c.danger,
                      last: true,
                    ),
                    data: (resolved) => SettingsRow(
                      icon: resolved.isDevice
                          ? Icons.my_location_rounded
                          : Icons.location_on_outlined,
                      label: switch (resolved.source) {
                        LocationSource.device =>
                          const TP('Using your phone', 'Inatumia simu yako')(lang),
                        LocationSource.savedAddress =>
                          const TP('Using a saved address', 'Inatumia anwani')(lang),
                        LocationSource.fallback =>
                          const TP('Using Dar es Salaam', 'Inatumia Dar es Salaam')(lang),
                      },
                      value:
                          '${resolved.coords.lat.toStringAsFixed(4)}, ${resolved.coords.lng.toStringAsFixed(4)}',
                      trailing: TextButton(
                        onPressed: () => ref.invalidate(customerLocationProvider),
                        child: Text(
                          const TP('Refresh', 'Onyesha upya')(lang),
                          style: sans(13, weight: 700, color: c.brand),
                        ),
                      ),
                      last: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              SettingsGroup(
                title: const TP('Preferences', 'Mapendeleo')(lang),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(S.language(lang), style: sans(13, weight: 700, color: c.ink2)),
                        const SizedBox(height: 10),
                        KaziSegmented<Lang>(
                          options: const [(Lang.en, 'English'), (Lang.sw, 'Kiswahili')],
                          selected: lang,
                          onChanged: (next) => persistLang(ref, next),
                        ),
                        const SizedBox(height: 20),
                        Text(S.appearance(lang), style: sans(13, weight: 700, color: c.ink2)),
                        const SizedBox(height: 10),
                        KaziSegmented<ThemeMode>(
                          options: [
                            (ThemeMode.light, const TP('Light', 'Mwanga')(lang)),
                            (ThemeMode.dark, const TP('Dark', 'Giza')(lang)),
                            (ThemeMode.system, const TP('Auto', 'Otomatiki')(lang)),
                          ],
                          selected: ref.watch(themeModeProvider),
                          onChanged: (next) => persistThemeMode(ref, next),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // The supply side of the marketplace starts here. Shown to
              // everyone: a customer today is a plausible worker tomorrow, and
              // hiding it behind the worker role made it unreachable for
              // exactly the people who needed it.
              SettingsGroup(
                title: const TP('Working', 'Kufanya kazi')(lang),
                children: [
                  Consumer(
                    builder: (_, r, __) {
                      final me = r.watch(myWorkerProfileProvider).valueOrNull;
                      return SettingsRow(
                        icon: Icons.handyman_outlined,
                        label: me == null
                            ? const TP('Work on KAZI', 'Fanya kazi KAZI')(lang)
                            : const TP('Your work profile', 'Wasifu wa kazi')(lang),
                        value: me == null
                            ? const TP(
                                'Offer your skills and get paid',
                                'Toa ujuzi wako upate malipo',
                              )(lang)
                            : me.skills.map((s) => s.name(lang == Lang.sw)).join(' · '),
                        onTap: () => context.push('/work'),
                        last: true,
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 22),

              SettingsGroup(
                title: S.savedLocations(lang),
                children: [
                  for (var i = 0; i < addresses.length; i++)
                    SettingsRow(
                      icon: Icons.location_on_outlined,
                      label: addresses[i].label,
                      value: addresses[i].line1,
                      trailing: addresses[i].isDefault
                          ? KaziPill(S.defaultLabel(lang))
                          : null,
                    ),
                  SettingsRow(
                    icon: Icons.add_rounded,
                    label: const TP('Add a location', 'Ongeza eneo')(lang),
                    onTap: () => _addAddress(context, ref, addresses.isEmpty),
                    last: true,
                  ),
                ],
              ),
              const SizedBox(height: 22),

              SettingsGroup(
                title: S.paymentMethod(lang),
                children: [
                  for (final m in methods)
                    SettingsRow(
                      icon: Icons.smartphone_rounded,
                      label: m.label,
                      value: m.maskedRef,
                      trailing: m.isDefault ? KaziPill(S.defaultLabel(lang)) : null,
                    ),
                  SettingsRow(
                    icon: Icons.add_rounded,
                    label: const TP('Add mobile money', 'Ongeza pesa ya simu')(lang),
                    onTap: () => _addPayment(context, ref, methods.isEmpty),
                    last: true,
                  ),
                ],
              ),

              if (notes.isNotEmpty) ...[
                const SizedBox(height: 22),
                SettingsGroup(
                  title: S.notifications(lang),
                  children: [
                    for (var i = 0; i < notes.take(5).length; i++)
                      SettingsRow(
                        icon: Icons.notifications_none_rounded,
                        label: notes[i].title,
                        value: notes[i].body,
                        last: i == notes.take(5).length - 1,
                      ),
                  ],
                ),
              ],

              const SizedBox(height: 22),
              SettingsGroup(
                children: [
                  SettingsRow(
                    icon: Icons.logout_rounded,
                    label: S.logOut(lang),
                    tone: c.danger,
                    onTap: () => ref.read(sessionProvider.notifier).signOut(),
                    last: true,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Adds a saved place, defaulting its coordinates to where the phone is now.
  Future<void> _addAddress(BuildContext context, WidgetRef ref, bool makeDefault) async {
    final lang = ref.read(langProvider);
    final label = TextEditingController(text: 'Home');
    final line1 = TextEditingController();

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _Sheet(
        title: const TP('Add a location', 'Ongeza eneo')(lang),
        action: const TP('Save location', 'Hifadhi eneo')(lang),
        onAction: () => Navigator.of(sheetContext).pop(true),
        children: [
          TextField(
            controller: label,
            decoration: InputDecoration(
              hintText: const TP('Label, e.g. Home', 'Jina, mfano Nyumbani')(lang),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: line1,
            decoration: const InputDecoration(hintText: 'Mikocheni B, Plot 412'),
          ),
          const SizedBox(height: 8),
          Text(
            const TP(
              'We use your current position for this pin.',
              'Tunatumia eneo lako la sasa kwa alama hii.',
            )(lang),
            style: sans(12, color: context.kazi.ink3, height: 1.5),
          ),
        ],
      ),
    );

    if (saved != true || line1.text.trim().isEmpty) return;

    final position = await deviceLocation() ?? darCentre;
    try {
      await ref.read(apiProvider).createAddress(
            label: label.text.trim(),
            line1: line1.text.trim(),
            lat: position.lat,
            lng: position.lng,
            isDefault: makeDefault,
          );
      ref.invalidate(addressesProvider);
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _addPayment(BuildContext context, WidgetRef ref, bool makeDefault) async {
    final lang = ref.read(langProvider);
    final msisdn = TextEditingController();

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _Sheet(
        title: const TP('Add mobile money', 'Ongeza pesa ya simu')(lang),
        action: S.save(lang),
        onAction: () => Navigator.of(sheetContext).pop(true),
        children: [
          TextField(
            controller: msisdn,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(hintText: '0712 345 678'),
          ),
          const SizedBox(height: 8),
          Text(
            const TP(
              'Only the last three digits are stored. You confirm each payment on your phone.',
              'Tarakimu tatu za mwisho pekee huhifadhiwa. Unathibitisha kila malipo kwenye simu yako.',
            )(lang),
            style: sans(12, color: context.kazi.ink3, height: 1.5),
          ),
        ],
      ),
    );

    if (saved != true) return;
    if (msisdn.text.replaceAll(RegExp(r'\D'), '').length < 9) return;

    try {
      await ref.read(apiProvider).addPaymentMethod(msisdn.text, isDefault: makeDefault);
      ref.invalidate(paymentMethodsProvider);
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }
}

/// Bottom sheet shell: a grabber, a title, the fields, and one action.
class _Sheet extends StatelessWidget {
  const _Sheet({
    required this.title,
    required this.action,
    required this.onAction,
    required this.children,
  });

  final String title;
  final String action;
  final VoidCallback onAction;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.kazi;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: c.line,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(title, style: display(20, weight: 700, color: c.ink)),
            const SizedBox(height: 18),
            ...children,
            const SizedBox(height: 22),
            FilledButton(onPressed: onAction, child: Text(action)),
          ],
        ),
      ),
    );
  }
}
